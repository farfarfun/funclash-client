"""Validate the unsigned HarmonyOS package on the runner."""
import json
from pathlib import Path
from shutil import copyfile
from zipfile import ZipFile

root = Path(__file__).parent
resources = root / 'entry/src/main/resources'
locales = [json.loads((resources / locale / 'element/string.json').read_text())['string']
           for locale in ('base', 'en', 'ja', 'ru')]
for strings in locales:
    assert [s['name'] for s in strings] == [s['name'] for s in locales[0]]
    assert all(s['value'] for s in strings)

package, = (root / 'entry/build').rglob('*-unsigned.hap')
with ZipFile(package) as archive:
    assert archive.testzip() is None
    module = json.loads(archive.read('module.json'))
    assert module['app']['bundleName'] == 'com.farfarfun.funclash'
    assert module['app']['targetAPIVersion'] == 260000026
    assert module['app']['minAPIVersion'] == 50000012
    assert module['module']['mainElement'] == 'EntryAbility'
    assert [p['name'] for p in module['module']['requestPermissions']] == ['ohos.permission.INTERNET']
    for file in ('index.html', 'LICENSE', 'main.dart.js', 'canvaskit/canvaskit.wasm'):
        assert archive.getinfo('resources/rawfile/panel/' + file).file_size > 0
    assert archive.getinfo('ets/modules.abc').file_size > 0
    assert not any(n.lower().endswith(('.p12', '.p7b', '.key', '.map', '.dart', '.rs')) for n in archive.namelist())
bundle, = (root / "build/outputs").rglob("*.app")
with ZipFile(bundle) as archive:
    assert archive.testzip() is None
    hap, = (name for name in archive.namelist() if name.endswith(".hap"))
    assert archive.read(hap) == package.read_bytes()
out = Path('dist')
out.mkdir(exist_ok=True)
copyfile(package, out / f"FunClash-{module['app']['versionName']}-harmony-panel-unsigned.hap")
