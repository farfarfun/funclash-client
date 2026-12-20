"""Check the disposable SAFE_MODE build on GitHub-hosted desktop runners."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


def launch(executable, data):
    with subprocess.Popen([str(executable)], stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL) as app:
        try:
            for _ in range(90):
                if data.is_dir() or app.poll() is not None:
                    break
                time.sleep(1)
            time.sleep(12)
            if app.poll() is not None:
                raise SystemExit(f'Application exited during startup ({app.returncode})')
        finally:
            if app.poll() is None:
                app.terminate()
                try:
                    app.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    app.kill()


if os.getenv('GITHUB_ACTIONS') != 'true' or os.getenv('SMOKE_RUNNER') != 'github-hosted':
    raise SystemExit('Disposable GitHub runner required')
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    if sys.platform == 'win32':
        source = Path('build/windows/x64/runner/Release')
        binary = 'FunClash.exe'
        data = Path(os.environ['APPDATA']) / 'farfarfun/FunClash'
    elif sys.platform == 'darwin':
        source = Path('build/macos/Build/Products/Release/FunClash.app')
        binary = 'Contents/MacOS/FunClash'
        data = Path.home() / 'Library/Application Support/com.farfarfun.funclash'
    else:
        source = Path('build/linux') / os.environ['TARGET'][6:] / 'release/bundle'
        binary = 'FunClash'
        data = Path(os.getenv('XDG_DATA_HOME', Path.home() / '.local/share')) / 'com.farfarfun.funclash'
        dependencies = subprocess.check_output(['ldd', source / binary], text=True)
        if 'not found' in dependencies:
            raise SystemExit('Missing Linux desktop dependencies')
    install = root / 'FunClash.app'
    shutil.copytree(source, install, symlinks=True)
    launch(install / binary, data)
    if not data.is_dir():
        raise SystemExit('Application support directory was not initialized')
    fixture = data / 'upgrade-fixture.yaml'
    fixture.write_text('proxies: []')
    print('First launch passed')
    shutil.rmtree(install)
    shutil.copytree(source, install, symlinks=True)
    launch(install / binary, data)
    shutil.rmtree(install)
    if fixture.read_text() != 'proxies: []':
        raise SystemExit('Data changed when replacing the application')
    print('Relaunch and data retention after replacement and removal passed')
