"""Build a Release APP for DevEco Studio's Testing Only upload. No network publishing."""
import argparse
import io
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'AppScope/app.json5'
OUTPUT = ROOT / 'build/outputs/default'
DEBUG_HAP = ROOT / 'entry/build/default/outputs/default/entry-default-signed.hap'


def verify(package, expected):
    with ZipFile(package) as app:
        summary = json.loads(app.read('pack.info'))['summary']['app']
        entries = [n for n in app.namelist() if n.endswith('.hap')]
        if len(entries) != 1 or app.testzip():
            raise ValueError('Expected a valid single-module APP')
        with ZipFile(io.BytesIO(app.read(entries[0]))) as hap:
            module = json.loads(hap.read('module.json'))
            if hap.testzip() or 'ets/modules.abc' not in hap.namelist():
                raise ValueError('Missing or corrupt ArkTS code')
    if module['app'].get('debug') is not False or 'phone' not in module['module']['deviceTypes']:
        raise ValueError('Expected a Release build with phone support')
    identity = (expected['bundleName'], expected['versionCode'], expected['versionName'])
    if identity != (summary['bundleName'], summary['version']['code'], summary['version']['name']):
        raise ValueError('APP metadata does not match AppScope')
    if identity != tuple(module['app'][key] for key in ('bundleName', 'versionCode', 'versionName')):
        raise ValueError('HAP metadata does not match AppScope')


def build():
    # Hvigor can clear the module output directory when changing build modes.
    with tempfile.TemporaryDirectory() as folder:
        saved = Path(folder) / DEBUG_HAP.name
        if DEBUG_HAP.exists():
            shutil.copy2(DEBUG_HAP, saved)
        try:
            subprocess.run([shutil.which('hvigorw') or 'hvigorw', 'assembleApp', '--mode',
                            'project', '-p', 'product=default', '-p', 'buildMode=release',
                            '--no-daemon'], cwd=ROOT, check=True)
        finally:
            if saved.exists() and not DEBUG_HAP.exists():
                DEBUG_HAP.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(saved, DEBUG_HAP)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--next', action='store_true', help='Increment patch and versionCode for a new upload')
    args = parser.parse_args()
    original = MANIFEST.read_bytes()
    config = json.loads(original)
    app = config['app']
    if args.next:
        major, minor, patch = map(int, app['versionName'].split('.'))
        app['versionName'] = f'{major}.{minor}.{patch + 1}'
        app['versionCode'] += 1
        updated = (json.dumps(config, ensure_ascii=False, separators=(',', ':')) + '\n').encode()
        MANIFEST.write_bytes(updated)
    try:
        build()
        package, = OUTPUT.glob('*-default-unsigned.app')
        verify(package, app)
    except BaseException:
        if args.next and MANIFEST.read_bytes() == updated:
            MANIFEST.write_bytes(original)
        raise
    print(f"Verified {app['bundleName']} {app['versionName']} ({app['versionCode']})")
    print(package)
    print('Unsigned. In DevEco Studio 26+, use Build > Upload Product > Testing Only.')


if __name__ == '__main__':
    main()
