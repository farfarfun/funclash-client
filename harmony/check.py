"""Validate the unsigned HarmonyOS package on the runner."""
import json
import struct
import sys
from pathlib import Path
from io import BytesIO
from zipfile import ZipFile

mode = sys.argv[1] if len(sys.argv) > 1 else 'panel'
assert mode in ('local', 'panel')
root = Path(__file__).parent
resources = root / 'entry/src/main/resources'
locales = [json.loads((resources / locale / 'element/string.json').read_text())['string']
           for locale in ('base', 'en', 'ja', 'ru')]
for strings in locales:
    assert [s['name'] for s in strings] == [s['name'] for s in locales[0]]
    assert all(s['value'] for s in strings)

bundle, = (root / "build/outputs").rglob("*.app")
with ZipFile(bundle) as archive:
    assert archive.testzip() is None
    hap, = (name for name in archive.namelist() if name.endswith(".hap"))
    package = archive.read(hap)
with ZipFile(BytesIO(package)) as archive:
    assert archive.testzip() is None
    module = json.loads(archive.read('module.json'))
    assert module['app']['bundleName'] == 'com.farfarfun.funclash'
    assert module['app']['targetAPIVersion'] == 260000026
    assert module['app']['minAPIVersion'] == 50000012
    assert module['module']['mainElement'] == 'EntryAbility'
    ability, = module['module']['abilities']
    assert module['app']['icon'] == ability['icon'] == '$media:icon'
    media = 'resources/base/media/'
    source = json.loads((root / 'AppScope' / media / 'icon.json').read_text())['layered-image']
    layers = json.loads(archive.read(media + 'icon.json'))['layered-image']
    assert layers['background'] and layers['foreground'] and layers['background'] != layers['foreground'], layers
    for role in ('background', 'foreground'):
        assert source[role] == '$media:' + role
        png = archive.read(media + role + '.png')
        assert png.startswith(b'\x89PNG\r\n\x1a\n')
        size = struct.unpack('>II', png[16:24])
        assert size == (1024, 1024), (role, size)
    permissions = ['ohos.permission.INTERNET']
    if mode == 'local':
        permissions.append('ohos.permission.GET_NETWORK_INFO')
    assert sorted(p['name'] for p in module['module']['requestPermissions']) == sorted(permissions)
    extensions = module['module'].get('extensionAbilities', [])
    if mode == 'local':
        vpn, = extensions
        assert vpn['type'] == 'vpn' and vpn['name'] == 'FunClashVpn'
        assert not vpn.get('exported', False)
    else:
        assert not extensions
    for file in ('index.html', 'LICENSE', 'main.dart.js', 'canvaskit/canvaskit.wasm', 'funclash-api.wasm', 'funclash-worker.js'):
        assert archive.getinfo('resources/rawfile/panel/' + file).file_size > 0
    native = {n for n in archive.namelist() if n.endswith('.so')}
    expected = {'libs/arm64-v8a/libfunclash.so', 'libs/arm64-v8a/libfunclash_api.so'}
    assert native == (expected if mode == 'local' else set()), native
    for name in native:
        with archive.open(name) as library:
            header = library.read(20)
            assert header[:6] == b'\x7fELF\x02\x01' and header[18:20] == b'\xb7\x00'
    assert archive.getinfo('ets/modules.abc').file_size > 0
    blocked = ('.c', '.h', '.cpp', '.cs', '.java', '.rs', '.py', '.go', '.ets', '.ts', '.dart',
               '.p12', '.p7b', '.key', '.map', '.symbols', '.debug')
    panel = 'resources/rawfile/panel/'
    version = json.loads(archive.read(panel + 'version.json'))
    assert version['version'] == module['app']['versionName']
    assert version['build_number'] == str(module['app']['versionCode'])
    scripts = {'funclash-worker.js', 'main.dart.js', 'flutter.js', 'flutter_bootstrap.js', 'flutter_service_worker.js',
               'canvaskit/canvaskit.js', 'canvaskit/chromium/canvaskit.js',
               'canvaskit/webparagraph/canvaskit.js', 'canvaskit/skwasm.js',
               'canvaskit/skwasm_heavy.js', 'canvaskit/wimp.js'}
    for name in archive.namelist():
        assert not name.lower().endswith(blocked), name
        if name.lower().endswith(('.js', '.mjs', '.cjs')):
            assert name.startswith(panel) and name[len(panel):] in scripts, name
            assert b'sourceMappingURL=data:' not in archive.read(name), name
out = Path('dist')
out.mkdir(exist_ok=True)
(out / f"FunClash-{module['app']['versionName']}-harmony-{mode}-unsigned.hap").write_bytes(package)
