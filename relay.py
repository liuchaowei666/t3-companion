"""Read-only T3 event monitor. Network requests require --send.

Huawei Push Kit v3 on HarmonyOS 5+ requires a service-account JWT.
Set HUAWEI_PROJECT_ID, HUAWEI_DEVICE_TOKEN and either HUAWEI_JWT or
--jwt-file (preferred; reopen an access-restricted file on each attempt).
Use one --state-file per database, mode and worker. Delivery is at least
once. Never include credential values in command lines or log output.
"""
import argparse
import base64
import binascii
from contextlib import closing
import hashlib
import http.client
import json
import math
import os
from pathlib import Path
import random
import re
import sqlite3
import sys
import tempfile
import time
import urllib.error
import urllib.request

DB = Path.home() / '.t3/userdata/statev2.sqlite'
RUN_TITLES = {'completed': '任务已完成', 'failed': '任务失败'}
INPUT_TITLE = '需要你的输入'
PENDING_TITLE = '有请求等待处理'
TITLES = {*RUN_TITLES.values(), INPUT_TITLE, PENDING_TITLE}
TEST_TITLE = 'T3 Code 测试提醒'
MAX_SEEN = 2048
BATCH = 256


def notice(event, data):
    if not isinstance(data, dict):
        return None
    status = data.get('status')
    if event == 'run.updated' and isinstance(status, str):
        return RUN_TITLES.get(status)
    if event == 'runtime-request.updated' and status == 'pending':
        return INPUT_TITLE if data.get('kind') == 'user_input' else PENDING_TITLE
    return None


def extract_thread_id(data):
    if isinstance(data, dict):
        for field in ('threadId', 'thread_id'):
            value = data.get(field)
            if isinstance(value, str) and re.fullmatch(r'[A-Za-z0-9_-][A-Za-z0-9_.:-]{0,127}', value):
                return value
    return None


class RelayError(Exception):
    """Only fixed, non-sensitive messages are suitable for the console."""


class RelayAuthError(RelayError):
    """Push Kit rejected credentials or authorization."""


def jwt_expiry_status(token, now=None):
    """Classify JWT exp locally from the base64url payload; never returns the token."""
    try:
        if not isinstance(token, str):
            return 'unknown'
        parts = token.split('.')
        if len(parts) != 3 or not parts[0] or not parts[1] or not parts[2]:
            return 'unknown'
        payload = parts[1]
        if not re.fullmatch(r'[A-Za-z0-9_-]+={0,2}', payload):
            return 'unknown'
        decoded = base64.urlsafe_b64decode((payload + '=' * (-len(payload) % 4)).encode('ascii'))
        data = json.loads(decoded.decode('utf-8'))
        if not isinstance(data, dict):
            return 'unknown'
        exp = data.get('exp')
        if isinstance(exp, bool) or not isinstance(exp, (int, float)) or not math.isfinite(exp):
            return 'unknown'
        current = time.time() if now is None else now
        if exp <= current:
            return 'expired'
        if exp - current <= 86400:
            return 'expiring_soon'
        return 'valid'
    except (ValueError, TypeError, UnicodeError, binascii.Error, OverflowError, RecursionError):
        return 'unknown'


def push_category(value=None):
    category = (os.environ.get('HUAWEI_PUSH_CATEGORY', '') if value is None else value).strip()
    if category and not re.fullmatch(r'[A-Za-z0-9_]+', category):
        raise RelayError('Invalid Push Kit category.')
    return category


def build_push_body(title, thread_id=None, category=None, *, preview=False, badge=None):
    if title == TEST_TITLE:
        notification = {'title': TEST_TITLE, 'body': '通知测试，请确认已收到提醒。', 'clickAction': {'type': 3}}
    elif title in TITLES:
        action = {'type': 3}
        if extract_thread_id({'threadId': thread_id}):
            action['data'] = {'threadId': thread_id}
        notification = {'title': 'T3 Code', 'body': title, 'clickAction': action}
    else:
        raise RelayError('Unknown notification type.')
    if badge is not None:
        if type(badge) is not int or not 0 <= badge <= 2147483647:
            raise RelayError('Invalid badge count.')
        notification['badge'] = {'setNum': badge}
    category = push_category(category)
    if category:
        notification['category'] = category
    device = '[REDACTED]' if preview else os.environ.get('HUAWEI_DEVICE_TOKEN', '').strip()
    if not device:
        raise RelayError('Missing HUAWEI_DEVICE_TOKEN.')
    return {
        'payload': {'notification': notification},
        'target': {'token': [device]},
    }


def authorization(jwt_file):
    # Reopen on every attempt so an external issuer can rotate by atomic rename.
    try:
        value = (jwt_file.read_text(encoding='utf-8-sig') if jwt_file is not None
                 else os.environ.get('HUAWEI_JWT', '')).strip()
    except (OSError, UnicodeError):
        raise RelayError('Cannot read JWT file.') from None
    if not re.fullmatch(r'[!-~]+', value):
        raise RelayError('Missing or invalid Push Kit authorization.')
    return 'Bearer ' + value


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # Never forward the Authorization header to a redirect.


def push(title, thread_id=None, max_retries=3, jwt_file=None, category=None, *, badge=None):
    project = os.environ.get('HUAWEI_PROJECT_ID', '')
    if not re.fullmatch(r'[0-9]+', project):
        raise RelayError('Invalid HUAWEI_PROJECT_ID.')
    url = f'https://push-api.cloud.huawei.com/v3/{project}/messages:send'
    payload = json.dumps(build_push_body(title, thread_id, category, badge=badge)).encode('utf-8')
    opener = urllib.request.build_opener(NoRedirect)
    for attempt in range(max_retries):
        headers = {'Content-Type': 'application/json', 'push-type': '0',
                   'Authorization': authorization(jwt_file)}
        try:
            req = urllib.request.Request(url, data=payload, headers=headers)
            with opener.open(req, timeout=10) as response:
                result = json.load(response)
            if isinstance(result, dict) and str(result.get('code')) == '80000000':
                return
        except urllib.error.HTTPError as exc:
            code = exc.code
            exc.close()
            if code in (401, 403):
                raise RelayAuthError(
                    'Push Kit authentication failed (HTTP 401/403). Check HUAWEI_PROJECT_ID, '
                    'HUAWEI_DEVICE_TOKEN and HUAWEI_JWT/--jwt-file, then refresh the JWT if expired.'
                ) from None
            if code not in (408, 429) and not 500 <= code < 600:
                raise RelayError('Push Kit rejected the request. Check credentials and configuration.') from None
        except (OSError, http.client.HTTPException, ValueError):
            pass
        if attempt + 1 < max_retries:
            ceiling = 2 ** min(attempt + 1, 3)
            time.sleep(random.uniform(ceiling / 2, ceiling))
    raise RelayError('Push Kit delivery unconfirmed.')


def connect_readonly(db_path: Path):
    return sqlite3.connect(db_path.resolve().as_uri() + '?mode=ro', uri=True)


def latest_sequence(db):
    db.execute('SELECT sequence,event_type,payload_json FROM orchestration_events LIMIT 0')
    latest = db.execute('SELECT coalesce(max(sequence),0) FROM orchestration_events').fetchone()[0]
    if type(latest) is not int or latest < 0:
        raise RelayError('Invalid event sequence.')
    return latest


def read_checkpoint(path, source):
    """Validate existing state without creating a baseline or changing the file."""
    try:
        state = json.loads(path.read_text(encoding='utf-8'))
    except (ValueError, RecursionError):
        raise RelayError('Invalid relay state file. Restore a valid checkpoint before restarting.') from None
    if (not isinstance(state, dict) or type(state.get('version')) is not int or state['version'] != 1
            or state.get('source') != source or type(state.get('send')) is not bool
            or type(state.get('cursor')) is not int or not 0 <= state['cursor'] <= 2**63 - 1
            or not isinstance(state.get('seen'), list) or len(state['seen']) > MAX_SEEN
            or any(not isinstance(key, str) or not re.fullmatch('[0-9a-f]{64}', key)
                   for key in state['seen'])):
        raise RelayError('Invalid state or database/delivery mode mismatch.')
    return state


class Checkpoint:
    """One file per event database and delivery mode, owned by a single relay."""

    def __init__(self, path, db_path, send, latest):
        self.path = path
        self.source = str(db_path.resolve())
        self.send = send
        self.cursor = latest
        self.seen = {}
        if path is None:
            return
        try:
            state = read_checkpoint(path, self.source)
        except FileNotFoundError:
            self.save()  # Establish a baseline even if the first push fails.
            return
        if state['send'] is not send or state['cursor'] > latest:
            raise RelayError('Invalid state or database/delivery mode mismatch.')
        self.cursor = state['cursor']
        self.seen = dict.fromkeys(state['seen'])

    def save(self):
        if self.path is None:
            return
        state = dict(version=1, source=self.source, send=self.send,
                     cursor=self.cursor, seen=list(self.seen))
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = tempfile.NamedTemporaryFile('w', dir=self.path.parent, encoding='utf-8', delete=False)
        try:
            with tmp:
                json.dump(state, tmp)
                tmp.flush()
                os.fsync(tmp.fileno())
            os.replace(tmp.name, self.path)
        finally:
            Path(tmp.name).unlink(missing_ok=True)


def process_batch(db, state, jwt_file=None, category=None, *, badge=None):
    rows = db.execute(
        'SELECT sequence,event_type,payload_json FROM orchestration_events '
        'WHERE sequence > ? ORDER BY sequence LIMIT ?', (state.cursor, BATCH)
    ).fetchall()
    saved = state.cursor
    for sequence, event, raw in rows:
        title = None
        if event in ('run.updated', 'runtime-request.updated'):
            try:
                data = json.loads(raw)
            except (TypeError, ValueError):
                data = None
            title = notice(event, data)
        if title:
            thread_id = extract_thread_id(data)
            ident = data.get('id')
            if not isinstance(ident, (str, int)) or isinstance(ident, bool) or not ident:
                ident = sequence
            key = hashlib.sha256(json.dumps([thread_id, ident, title]).encode()).hexdigest()
            if key not in state.seen:
                if state.send:
                    push(title, thread_id, jwt_file=jwt_file, category=category, badge=badge)
                state.seen[key] = None
                if len(state.seen) > MAX_SEEN:
                    del state.seen[next(iter(state.seen))]
                state.cursor = sequence
                state.save()
                saved = sequence
                print(title, flush=True)
        state.cursor = sequence
    if state.cursor != saved:
        state.save()  # Batch irrelevant events and duplicates into a single write.
    return len(rows)


def report_status(args):
    # Inspect either delivery mode. Constructing Checkpoint could write a file.
    cursor = None
    validity = 'NOT CONFIGURED'
    if args.state_file:
        validity = 'MISSING'
        try:
            if args.jwt_file and args.jwt_file.exists() and args.state_file.samefile(args.jwt_file):
                raise RelayError('JWT and state files must be separate.')
            cursor = read_checkpoint(args.state_file, str(args.db.resolve()))['cursor']
            validity = 'VALID'
        except FileNotFoundError:
            pass
        except (OSError, RelayError):
            validity = 'INVALID'

    latest = lag = None
    try:
        with closing(connect_readonly(args.db)) as db:
            db.execute('BEGIN')  # Both queries must see the same snapshot.
            latest = latest_sequence(db)
            if cursor is not None and cursor > latest:
                validity = 'AHEAD OF DATABASE'
            elif cursor is not None:
                lag = db.execute('SELECT count(*) FROM orchestration_events WHERE sequence > ?',
                                 (cursor,)).fetchone()[0]
    except (OSError, sqlite3.Error, RelayError):
        if args.check:
            raise
        latest = None

    def present(name):
        return bool(os.environ.get(name, '').strip())

    def yes_no(value):
        return 'YES' if value else 'NO'

    if args.check:
        print('Connected read-only. Latest sequence:', latest)
    else:
        print('DB readable:', yes_no(latest is not None))
        print('Latest sequence:', latest if latest is not None else 'N/A')
    print('Saved cursor:', cursor if cursor is not None else ('INVALID' if validity == 'INVALID' else 'N/A'))
    print('Unread lag:', lag if lag is not None else 'N/A')
    print('State file:', validity)
    result = int(latest is None or validity in ('INVALID', 'AHEAD OF DATABASE'))
    if args.check:
        return result
    if args.jwt_file:
        try:
            jwt_present = args.jwt_file.is_file() and args.jwt_file.stat().st_size > 0
        except OSError:
            jwt_present = False
    else:
        jwt_present = present('HUAWEI_JWT')
    print('HUAWEI_PROJECT_ID:', yes_no(present('HUAWEI_PROJECT_ID')))
    print('HUAWEI_DEVICE_TOKEN:', yes_no(present('HUAWEI_DEVICE_TOKEN')))
    print('HUAWEI_JWT/--jwt-file:', yes_no(jwt_present))
    expiry = 'unknown'
    if jwt_present:
        try:
            raw_token = (args.jwt_file.read_text(encoding='utf-8-sig') if args.jwt_file
                         else os.environ.get('HUAWEI_JWT', '')).strip()
            expiry = jwt_expiry_status(raw_token)
        except (OSError, UnicodeError):
            expiry = 'unknown'
    print('JWT expiry:', expiry)
    print('HUAWEI_PUSH_CATEGORY:', yes_no(present('HUAWEI_PUSH_CATEGORY')))
    return result


class RelayParser(argparse.ArgumentParser):
    def error(self, message):
        # argparse's default diagnostic echoes unknown arguments verbatim.
        self.exit(2, 'Invalid arguments. See relay.py --help.\n')


def main():
    parser = RelayParser(description=__doc__, allow_abbrev=False)
    parser.add_argument('--send', action='store_true', help='Send via Huawei Push Kit')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='Check SQLite and optional checkpoint without loading credentials')
    mode.add_argument('--status', action='store_true', help='Report redacted local status without sending or writing')
    mode.add_argument('--test-push', action='store_true', help='Preview one redacted notification or send once with --send, then exit')
    parser.add_argument('--badge', type=int, help='Set a fixed notification badge count (0 clears, omitted leaves unchanged)')
    parser.add_argument('--category', help='Approved Push Kit category (overrides HUAWEI_PUSH_CATEGORY)')
    parser.add_argument('--db', type=Path, default=DB)
    parser.add_argument('--state-file', type=Path, help='Dedicated single-worker checkpoint. Without it, skip backlog at startup.')
    parser.add_argument('--jwt-file', type=Path, help='Rotating raw JWT file, overrides HUAWEI_JWT')
    args = parser.parse_args()
    if args.badge is not None and not 0 <= args.badge <= 2147483647:
        raise RelayError('Invalid badge count.')
    if args.status or args.check:
        return report_status(args)
    if args.test_push:
        if args.send:
            push(TEST_TITLE, max_retries=1, jwt_file=args.jwt_file, category=args.category, badge=args.badge)
            print('Push Kit accepted the test notification.')
        else:
            preview = build_push_body(TEST_TITLE, category=args.category, preview=True, badge=args.badge)
            print(json.dumps(preview, ensure_ascii=False))
        return
    with closing(connect_readonly(args.db)) as db:
        latest = latest_sequence(db)
        category = push_category(args.category)
        if args.state_file and args.jwt_file and args.state_file.resolve() == args.jwt_file.resolve():
            raise RelayError('JWT and state files must be separate.')
        state = Checkpoint(args.state_file, args.db, args.send, latest)
        print('Connected read-only. Starting at', state.cursor, flush=True)
        try:
            while True:
                if process_batch(db, state, args.jwt_file, category, badge=args.badge) < BATCH:
                    time.sleep(2)
        finally:
            # Include skipped rows, never advance past an unconfirmed delivery.
            state.save()


if __name__ == '__main__':
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        pass
    except RelayError as exc:
        sys.exit(str(exc))
    except (OSError, sqlite3.Error):
        sys.exit('Cannot access database or checkpoint. Check paths and permissions.')

