import base64
import io
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import call, patch
from urllib.error import HTTPError, URLError

import relay


class RelayTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.dict(os.environ, {
            'HUAWEI_PROJECT_ID': '123', 'HUAWEI_DEVICE_TOKEN': 'device-fixture',
            'HUAWEI_JWT': 'env-fixture',
            'HUAWEI_PUSH_CATEGORY': '',
        }))
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.output = self.enterContext(patch('sys.stdout', new_callable=io.StringIO))
        self.sleep = self.enterContext(patch('relay.time.sleep'))
        self.open = self.enterContext(patch('relay.urllib.request.build_opener')).return_value.open

    def test_four_notices_and_ignored_events(self):
        for event, data, title in [
            ('run.updated', {'status': 'completed'}, '任务已完成'),
            ('run.updated', {'status': 'failed'}, '任务失败'),
            ('runtime-request.updated', {'status': 'pending', 'kind': 'user_input'}, '需要你的输入'),
            ('runtime-request.updated', {'status': 'pending', 'kind': 'approval'}, '有请求等待处理'),
            ('runtime-request.updated', {'status': 'resolved'}, None),
            ('run.updated', {'status': 'running'}, None),
            ('run.updated', {'status': []}, None),
            ('run.updated', None, None),
            ('other', {'status': 'failed'}, None),
        ]:
            with self.subTest(event=event, data=data):
                self.assertEqual(relay.notice(event, data), title)

    def test_thread_ids(self):
        self.assertEqual(relay.extract_thread_id({'threadId': 't-1', 'thread_id': 't2'}), 't-1')
        self.assertEqual(relay.extract_thread_id({'thread_id': 'x' * 128}), 'x' * 128)
        for invalid in (None, '', 42, [], 'x' * 129, 'cat file', '../file', 'abc\n'):
            self.assertIsNone(relay.extract_thread_id({'threadId': invalid}))

    def test_only_fixed_status_and_opaque_thread_are_sent(self):
        event = dict(status='failed', threadId='thread-1', command='private', message='private')
        body = relay.build_push_body(relay.notice('run.updated', event), relay.extract_thread_id(event))
        self.assertEqual(body, {
            'payload': {'notification': {'title': 'T3 Code', 'body': '任务失败',
                                         'clickAction': {'type': 3, 'data': {'threadId': 'thread-1'}}}},
            'target': {'token': ['device-fixture']},
        })
        with self.assertRaises(relay.RelayError):
            relay.build_push_body(event['message'])
        self.assertNotIn('data', relay.build_push_body('任务失败')['payload']['notification']['clickAction'])

    def test_category_omission_environment_and_override(self):
        for value in ['', '   ']:
            os.environ['HUAWEI_PUSH_CATEGORY'] = value
            self.assertNotIn('category', relay.build_push_body('任务失败')['payload']['notification'])
        os.environ['HUAWEI_PUSH_CATEGORY'] = ' WORK '
        self.assertEqual(relay.build_push_body('任务失败')['payload']['notification']['category'], 'WORK')
        self.assertEqual(relay.build_push_body('任务失败', category='IM')['payload']['notification']['category'], 'IM')
        with self.assertRaisesRegex(relay.RelayError, '^Invalid Push Kit category.$'):
            relay.build_push_body('任务失败', category='private.fixture')

    def test_test_push_preview_no_credentials_db_or_network(self):
        for configured in (True, False):
            if not configured:
                for key in ('HUAWEI_DEVICE_TOKEN', 'HUAWEI_JWT', 'HUAWEI_PROJECT_ID'):
                    del os.environ[key]
            self.output.seek(0)
            self.output.truncate()
            with patch('sys.argv', ['relay.py', '--test-push', '--category', 'WORK',
                                    '--jwt-file', str(self.root / 'absent')]), \
                    patch('relay.connect_readonly') as connect, patch('relay.authorization') as auth:
                relay.main()
            connect.assert_not_called()
            auth.assert_not_called()
            self.open.assert_not_called()
            preview = json.loads(self.output.getvalue())
            self.assertEqual(preview['target'], {'token': ['[REDACTED]']})
            notice = preview['payload']['notification']
            self.assertEqual(notice['title'], 'T3 Code 测试提醒')
            self.assertEqual(notice['category'], 'WORK')
            self.assertEqual(notice['clickAction'], {'type': 3})
            self.assertNotIn('fixture', self.output.getvalue())

    def test_test_push_send_once_without_checkpoint_or_private_output(self):
        state = self.root / 'untouched'
        self.open.return_value = io.BytesIO(b'{"code":"80000000"}')
        os.environ['HUAWEI_PUSH_CATEGORY'] = 'WORK'
        with patch('sys.argv', ['relay.py', '--test-push', '--send', '--state-file', str(state),
                                '--category', 'IM']), patch('relay.connect_readonly') as connect:
            relay.main()
        connect.assert_not_called()
        self.assertFalse(state.exists())
        self.open.assert_called_once()
        sent = json.loads(self.open.call_args.args[0].data)
        self.assertEqual(sent, relay.build_push_body(relay.TEST_TITLE, category='IM'))
        self.assertNotIn('fixture', self.output.getvalue())
        self.assertNotIn('threadId', json.dumps(sent))

    def test_test_push_no_retry_on_ambiguous_delivery(self):
        self.open.side_effect = TimeoutError('private')
        with patch('sys.argv', ['relay.py', '--test-push', '--send']), \
                self.assertRaises(relay.RelayError) as error:
            relay.main()
        self.open.assert_called_once()
        self.sleep.assert_not_called()
        self.assertNotIn('private', str(error.exception))
        self.assertEqual(self.output.getvalue(), '')

    def test_transient_errors_backoff_and_environment_auth(self):
        self.open.side_effect = [URLError('private'), HTTPError('', 429, '', {}, None),
                                 io.BytesIO(b'{"code":"80000000"}')]
        with patch('relay.random.uniform', side_effect=[1.25, 3.5]) as jitter:
            relay.push('任务已完成')
        self.assertEqual(jitter.call_args_list, [call(1, 2), call(2, 4)])
        self.assertEqual(self.sleep.call_args_list, [call(1.25), call(3.5)])
        self.assertEqual(self.open.call_args.args[0].get_header('Authorization'), 'Bearer env-fixture')

    def test_safe_failure_and_retry_limit(self):
        self.open.side_effect = [TimeoutError('private'), io.BytesIO(b'bad'),
                                 io.BytesIO(b'{"code":"private"}')]
        with self.assertRaises(relay.RelayError) as caught:
            relay.push('任务失败')
        self.assertNotIn('private', str(caught.exception))
        self.assertEqual(self.open.call_count, 3)
        self.assertEqual(self.sleep.call_count, 2)

    def test_rejected_auth_is_redacted_and_no_redirect(self):
        self.assertIsNone(relay.NoRedirect().redirect_request(None))
        self.open.side_effect = HTTPError('', 401, 'private', {}, None)
        with self.assertRaises(relay.RelayError) as caught:
            relay.push('任务失败')
        self.assertNotIn('private', str(caught.exception))
        self.sleep.assert_not_called()

    def test_auth_rejections_are_distinct_actionable_and_never_retried(self):
        for code in (401, 403):
            with self.subTest(code=code):
                self.open.reset_mock()
                self.sleep.reset_mock()
                self.open.side_effect = HTTPError('', code, 'private', {}, None)
                with self.assertRaises(relay.RelayAuthError) as caught:
                    relay.push('任务失败')
                self.assertEqual(self.open.call_count, 1)
                self.sleep.assert_not_called()
                message = str(caught.exception)
                self.assertIn('authentication', message.lower())
                self.assertIn('JWT', message)
                self.assertNotIn('private', message)

    def test_http_retry_budget_and_jitter_cap(self):
        for code in (429, 500, 503, 599):
            with self.subTest(code=code), patch('relay.random.uniform', return_value=1) as jitter:
                self.open.reset_mock()
                self.sleep.reset_mock()
                self.open.side_effect = [HTTPError('', code, 'private', {}, None) for _ in range(5)]
                with self.assertRaisesRegex(relay.RelayError, '^Push Kit delivery unconfirmed[.]$'):
                    relay.push(relay.TEST_TITLE, max_retries=5)
                self.assertEqual(self.open.call_count, 5)
                self.assertEqual(self.sleep.call_count, 4)
                self.assertEqual(jitter.call_args_list, [call(1, 2), call(2, 4), call(4, 8), call(4, 8)])

    def test_monitor_stops_on_rejection_or_exhaustion_and_flushes_skipped_rows(self):
        self.make_db()
        self.db.execute("INSERT INTO orchestration_events VALUES (1, 'ignored', NULL)")
        self.add_run('private')
        for code, attempts in ((401, 1), (403, 1), (503, 3)):
            with self.subTest(code=code):
                self.open.reset_mock()
                self.sleep.reset_mock()
                relay.Checkpoint(self.path, self.source, True, 0)
                self.open.side_effect = [HTTPError('', code, 'private', {}, None) for _ in range(attempts)]
                error = relay.RelayAuthError if attempts == 1 else relay.RelayError
                with patch('sys.argv', ['relay.py', '--send', '--db', str(self.source),
                                        '--state-file', str(self.path)]), self.assertRaises(error) as caught:
                    relay.main()
                self.assertNotIn('private', str(caught.exception) + self.output.getvalue())
                self.assertEqual(self.open.call_count, attempts)
                self.assertEqual(self.sleep.call_count, attempts - 1)
                self.assertEqual(relay.Checkpoint(self.path, self.source, True, 2).cursor, 1)
                self.path.unlink()

    def test_interrupt_during_delivery_flushes_only_completed_rows(self):
        self.make_db()
        relay.Checkpoint(self.path, self.source, True, 0)
        self.db.execute("INSERT INTO orchestration_events VALUES (1, 'ignored', NULL)")
        self.add_run('private')
        self.open.side_effect = KeyboardInterrupt
        with patch('sys.argv', ['relay.py', '--send', '--db', str(self.source),
                                '--state-file', str(self.path)]), self.assertRaises(KeyboardInterrupt):
            relay.main()
        state = relay.Checkpoint(self.path, self.source, True, 2)
        self.assertEqual(state.cursor, 1)
        self.assertFalse(state.seen)

    def test_file_overrides_environment_and_rotates_between_attempts(self):
        path = self.root / 'auth'
        path.write_text('first\n', encoding='utf8')
        def rotate(req, timeout):
            if self.open.call_count == 1:
                path.write_text('second', encoding='utf8')
                raise TimeoutError()
            return io.BytesIO(b'{"code":80000000}')
        self.open.side_effect = rotate
        relay.push('任务失败', jwt_file=path)
        self.assertEqual([c.args[0].get_header('Authorization') for c in self.open.call_args_list],
                         ['Bearer first', 'Bearer second'])
        path.write_text('invalid\nprivate', encoding='utf8')
        with self.assertRaises(relay.RelayError):
            relay.push('任务失败', jwt_file=path)
        path.unlink()
        with self.assertRaises(relay.RelayError):
            relay.push('任务失败', jwt_file=path)
        self.assertEqual(self.open.call_count, 2)

    def make_db(self):
        self.source = self.root / 'events.sqlite'
        self.path = self.root / 'relay.json'
        db = sqlite3.connect(self.source)
        self.addCleanup(db.close)
        db.execute('CREATE TABLE orchestration_events(sequence INTEGER PRIMARY KEY, event_type, payload_json)')
        self.db = db
        return db

    def add_run(self, ident):
        self.db.execute("INSERT INTO orchestration_events(event_type,payload_json) VALUES ('run.updated',?)",
                        (json.dumps(dict(status='completed', id=ident, message='private', threadId='thread-1')),))
        self.db.commit()

    def test_restart_resumes_backlog_skips_duplicates_and_keeps_failed_event(self):
        db = self.make_db()
        self.add_run('historic')
        state = relay.Checkpoint(self.path, self.source, True, 1)
        self.add_run('one')
        self.add_run('two')
        with patch('relay.push', side_effect=[None, relay.RelayError('failed')]):
            with self.assertRaises(relay.RelayError):
                relay.process_batch(db, state)
        self.assertEqual(state.cursor, 2)
        self.add_run('one')
        db.execute("INSERT INTO orchestration_events(event_type,payload_json) VALUES('run.updated','{')")
        db.commit()
        resumed = relay.Checkpoint(self.path, self.source, True, 5)
        self.assertEqual(resumed.cursor, 2)
        with patch('relay.push') as push:
            relay.process_batch(db, resumed)
            push.assert_called_once_with('任务已完成', 'thread-1', jwt_file=None, category=None, badge=None)
        done = relay.Checkpoint(self.path, self.source, True, 5)
        self.assertEqual(done.cursor, 5)
        self.assertEqual(relay.process_batch(db, done), 0)
        for value in ['private', 'thread-1', 'device-fixture', 'env-fixture']:
            self.assertNotIn(value, self.path.read_text() + self.output.getvalue())

    def test_first_failure_keeps_baseline_and_dry_run_is_isolated(self):
        db = self.make_db()
        state = relay.Checkpoint(self.path, self.source, True, 0)
        self.add_run('first')
        with patch('relay.push', side_effect=relay.RelayError('failed')):
            with self.assertRaises(relay.RelayError):
                relay.process_batch(db, state)
        self.assertEqual(relay.Checkpoint(self.path, self.source, True, 1).cursor, 0)
        with self.assertRaises(relay.RelayError):
            relay.Checkpoint(self.path, self.source, False, 1)
        relay.process_batch(db, relay.Checkpoint(None, self.source, False, 0))
        self.open.assert_not_called()

    def test_dedupe_fallback_uses_sequence_when_id_is_missing(self):
        db = self.make_db()
        for _ in range(2):
            db.execute("INSERT INTO orchestration_events(event_type,payload_json) VALUES ('run.updated',?)",
                       (json.dumps(dict(status='completed', threadId='thread-1')),))
        db.commit()
        state = relay.Checkpoint(None, self.source, True, 0)
        with patch('relay.push') as push:
            self.assertEqual(relay.process_batch(db, state), 2)
            self.assertEqual(push.call_count, 2)
            push.assert_has_calls([call('任务已完成', 'thread-1', jwt_file=None, category=None, badge=None)] * 2)
        self.assertEqual(state.cursor, 2)

    def test_badge_omission_clear_and_invalid_counts(self):
        body = relay.build_push_body(relay.TEST_TITLE, preview=True)
        self.assertNotIn('badge', body['payload']['notification'])
        for count in (0, 1, 125):
            body = relay.build_push_body(relay.TEST_TITLE, preview=True, badge=count)
            self.assertEqual(body['payload']['notification']['badge'], {'setNum': count})
        for invalid in (-1, True, 1.5, '2', 2147483648):
            with self.assertRaises(relay.RelayError):
                relay.build_push_body(relay.TEST_TITLE, preview=True, badge=invalid)

    def test_badge_cli_preview_never_sends(self):
        with patch('sys.argv', ['relay.py', '--test-push', '--badge', '3']):
            relay.main()
        self.open.assert_not_called()
        self.assertEqual(json.loads(self.output.getvalue())['payload']['notification']['badge'], {'setNum': 3})

    def test_badge_event_delivery(self):
        db = self.make_db()
        self.add_run('one')
        self.open.return_value = io.BytesIO(b'{"code":"80000000"}')
        relay.process_batch(db, relay.Checkpoint(None, self.source, True, 0), badge=7)
        sent = json.loads(self.open.call_args.args[0].data)
        self.assertEqual(sent['payload']['notification']['badge'], {'setNum': 7})

    def test_category_reaches_regular_event_delivery(self):
        db = self.make_db()
        self.add_run('one')
        self.open.return_value = io.BytesIO(b'{"code":"80000000"}')
        relay.process_batch(db, relay.Checkpoint(None, self.source, True, 0), category='WORK')
        sent = json.loads(self.open.call_args.args[0].data)
        self.assertEqual(sent['payload']['notification']['category'], 'WORK')
        self.assertNotIn('private', json.dumps(sent))

    def test_corrupt_state_or_wrong_db_never_resets_cursor(self):
        self.make_db()
        relay.Checkpoint(self.path, self.source, False, 9)
        for source, latest in [(self.source, 8), (self.root / 'other', 10)]:
            with self.assertRaises(relay.RelayError):
                relay.Checkpoint(self.path, source, False, latest)
        self.path.write_text('{', encoding='utf8')
        with self.assertRaises(relay.RelayError):
            relay.Checkpoint(self.path, self.source, False, 10)

    def test_failed_atomic_replace_preserves_previous_file(self):
        self.make_db()
        state = relay.Checkpoint(self.path, self.source, False, 0)
        state.cursor = 1
        before = set(self.root.iterdir())
        with patch('relay.os.replace', side_effect=OSError()) as replace:
            with self.assertRaises(OSError):
                state.save()
        tmp, destination = replace.call_args.args
        self.assertEqual(Path(tmp).parent, self.path.parent)
        self.assertEqual(destination, self.path)
        self.assertEqual(set(self.root.iterdir()), before)
        self.assertEqual(relay.Checkpoint(self.path, self.source, False, 1).cursor, 0)

    def test_check_validates_state_without_loading_credentials_or_writing(self):
        self.make_db()
        relay.Checkpoint(self.path, self.source, True, 0)
        self.add_run('private')
        fixture = self.root / 'private-auth'
        fixture.write_bytes(b'private')
        with patch('sys.argv', ['relay.py', '--check', '--db', str(self.source),
                                '--state-file', str(self.path), '--jwt-file', str(fixture)]), \
                patch('relay.Checkpoint.save') as save, patch.object(Path, 'read_text', autospec=True,
                                                                    side_effect=Path.read_text) as read:
            self.assertEqual(relay.main(), 0)
            self.assertIn('Saved cursor: 0\nUnread lag: 1\nState file: VALID', self.output.getvalue())
            self.path.write_bytes(b'{"private":')
            self.assertEqual(relay.main(), 1)
            self.assertEqual(self.path.read_bytes(), b'{"private":')
            self.assertIn('State file: INVALID', self.output.getvalue())
            self.assertNotIn('private', self.output.getvalue())
            self.assertEqual([item.args[0] for item in read.call_args_list], [self.path, self.path])
            save.assert_not_called()
            self.open.assert_not_called()

    def test_cli_does_not_echo_invalid_arguments_or_non_numeric_sequences(self):
        with patch('sys.argv', ['relay.py', '--private-fixture']), \
                patch('sys.stderr', new_callable=io.StringIO) as errors, self.assertRaises(SystemExit):
            relay.main()
        self.assertNotIn('private-fixture', errors.getvalue())
        source = self.root / 'malformed.sqlite'
        db = sqlite3.connect(source)
        self.addCleanup(db.close)
        db.execute('CREATE TABLE orchestration_events(sequence, event_type, payload_json)')
        db.execute("INSERT INTO orchestration_events VALUES('private-fixture', NULL, NULL)")
        db.commit()
        with patch('sys.argv', ['relay.py', '--check', '--db', str(source)]), \
                self.assertRaisesRegex(relay.RelayError, 'Invalid event sequence'):
            relay.main()
        self.assertEqual(self.output.getvalue(), '')

    def test_monitor_connection_is_read_only(self):
        self.make_db()
        db = relay.connect_readonly(self.source)
        self.addCleanup(db.close)
        with self.assertRaises(sqlite3.OperationalError):
            db.execute('DROP TABLE orchestration_events')

    def status(self, *options, expected=0):
        self.output.seek(0)
        self.output.truncate()
        with patch('sys.argv', ['relay.py', '--status', '--db', str(self.source), *map(str, options)]), \
                patch('relay.push') as push, patch('relay.Checkpoint.save') as save, \
                patch('sys.stderr', new_callable=io.StringIO) as errors:
            self.assertEqual(relay.main(), expected)
            push.assert_not_called()
            save.assert_not_called()
            self.open.assert_not_called()
            self.assertEqual(errors.getvalue(), '')
        return self.output.getvalue()

    def test_status_counts_rows_across_sequence_gaps_without_sending_or_writing(self):
        db = self.make_db()
        self.add_run('first')
        relay.Checkpoint(self.path, self.source, True, 1)
        before = self.path.read_bytes()
        db.executemany('INSERT INTO orchestration_events VALUES (?, ?, ?)',
                       [(3, 'ignored', 'private'), (9, 'run.updated', 'private')])
        db.commit()
        with patch.dict(os.environ, {'HUAWEI_PUSH_CATEGORY': 'private-category'}):
            result = self.status('--state-file', self.path, '--send')
        self.assertEqual(result.splitlines(), [
            'DB readable: YES', 'Latest sequence: 9', 'Saved cursor: 1', 'Unread lag: 2',
            'State file: VALID',
            'HUAWEI_PROJECT_ID: YES', 'HUAWEI_DEVICE_TOKEN: YES',
            'HUAWEI_JWT/--jwt-file: YES', 'JWT expiry: unknown', 'HUAWEI_PUSH_CATEGORY: YES'])
        self.assertEqual(self.path.read_bytes(), before)
        self.assertIn('Unread lag: 2', self.status('--state-file', self.path))

    def test_status_empty_db_missing_state_and_blank_environment(self):
        self.make_db()
        with patch.dict(os.environ, {'HUAWEI_JWT': '  '}, clear=True):
            result = self.status('--state-file', self.path)
        self.assertEqual(result.splitlines(), [
            'DB readable: YES', 'Latest sequence: 0', 'Saved cursor: N/A', 'Unread lag: N/A',
            'State file: MISSING',
            'HUAWEI_PROJECT_ID: NO', 'HUAWEI_DEVICE_TOKEN: NO',
            'HUAWEI_JWT/--jwt-file: NO', 'JWT expiry: unknown', 'HUAWEI_PUSH_CATEGORY: NO'])
        self.assertFalse(self.path.exists())
        relay.Checkpoint(self.path, self.source, False, 0)
        self.assertIn('Saved cursor: 0\nUnread lag: 0', self.status('--state-file', self.path))

    def test_status_jwt_file_overrides_environment_and_never_echoes_token(self):
        self.make_db()
        path = self.root / 'private-file'
        with patch.object(Path, 'read_text', side_effect=AssertionError('unexpected file read')):
            self.assertIn('HUAWEI_JWT/--jwt-file: NO\nJWT expiry: unknown',
                          self.status('--jwt-file', path))
            path.touch()
            self.assertIn('HUAWEI_JWT/--jwt-file: NO\nJWT expiry: unknown',
                          self.status('--jwt-file', path))
        path.write_bytes(b'private-fixture')
        result = self.status('--jwt-file', path)
        self.assertIn('HUAWEI_JWT/--jwt-file: YES\nJWT expiry: unknown', result)
        self.assertNotIn('private', result)
        self.assertIn('Saved cursor: INVALID', self.status('--jwt-file', path, '--state-file', path, expected=1))

    @staticmethod
    def jwt(token_payload, header=None, signature='sig'):
        def part(value):
            raw = json.dumps(value).encode('utf-8') if not isinstance(value, (bytes, str)) else (
                value if isinstance(value, bytes) else value.encode('utf-8'))
            return base64.urlsafe_b64encode(raw).decode('ascii').rstrip('=')
        return part(header or {'alg': 'RS256', 'typ': 'JWT'}) + '.' + part(token_payload) + '.' + signature

    def test_status_reports_jwt_expiry_states_without_printing_token(self):
        self.make_db()
        now = 1_800_000_000
        cases = [
            ('valid', self.jwt({'exp': now + 86401})),
            ('expiring_soon', self.jwt({'exp': now + 86400})),
            ('expiring_soon', self.jwt({'exp': now + 3600})),
            ('expired', self.jwt({'exp': now - 1})),
            ('expired', self.jwt({'exp': now})),
            ('unknown', 'private-fixture'),
            ('unknown', self.jwt({'sub': 'private-subject'})),
            ('unknown', self.jwt({'exp': 'private-exp'})),
            ('unknown', self.jwt({'exp': 10 ** 400})),
            ('unknown', 'header.private+payload.signature'),
            ('unknown', 'a.private!payload.c'),
        ]
        with patch('relay.time.time', return_value=now):
            for expected, token in cases:
                with self.subTest(expected=expected):
                    with patch.dict(os.environ, {'HUAWEI_JWT': token}):
                        result = self.status()
                    self.assertIn('HUAWEI_JWT/--jwt-file: YES\nJWT expiry: ' + expected, result)
                    self.assertNotIn(token, result)
                    self.assertNotIn('private', result.split('\n', 2)[0])
        path = self.root / 'rotating-jwt'
        path.write_text(self.jwt({'exp': now + 120}), encoding='utf-8')
        with patch('relay.time.time', return_value=now):
            result = self.status('--jwt-file', path)
        self.assertIn('HUAWEI_JWT/--jwt-file: YES\nJWT expiry: expiring_soon', result)
        self.assertNotIn(path.read_text(encoding='utf-8'), result)

    def test_status_missing_or_malformed_db_is_redacted(self):
        self.source = self.root / 'private-database'
        result = self.status(expected=1)
        self.assertFalse(self.source.exists())
        self.assertIn('DB readable: NO\nLatest sequence: N/A', result)
        self.assertNotIn('private', result)
        self.source.write_bytes(b'private-content')
        self.assertEqual(self.status(expected=1), result)

    def test_status_rejects_invalid_state_without_echo_or_reset(self):
        self.make_db()
        for payload in ('private', '{"cursor":"private"}', '{"cursor":true}'):
            self.path.write_text(payload, encoding='utf-8')
            result = self.status('--state-file', self.path, expected=1)
            self.assertIn('Saved cursor: INVALID\nUnread lag: N/A', result)
            self.assertNotIn('private', result)
            self.assertEqual(self.path.read_text(encoding='utf-8'), payload)

    def test_status_ahead_of_database_has_no_negative_lag(self):
        self.make_db()
        relay.Checkpoint(self.path, self.source, False, 4)
        result = self.status('--state-file', self.path, expected=1)
        self.assertIn('Latest sequence: 0\nSaved cursor: 4\nUnread lag: N/A', result)
        self.assertIn('State file: AHEAD OF DATABASE', result)

