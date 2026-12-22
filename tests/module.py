from pathlib import Path
import os
import subprocess
import sys
import tempfile
import zipfile

game = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    with zipfile.ZipFile('dist/x4-auto-ime.zip') as archive:
        archive.extractall(root / 'extensions')
    script = root / 'extensions/x4_auto_ime/ui/ime.lua'
    script.write_text(script.read_text().replace('debugEnabled = false', 'debugEnabled = true'))
    subprocess.run([sys.executable, Path('tests/run.py').resolve(), game, Path('tests/module.lua').resolve()],
                   cwd=root, env=dict(os.environ, LOCALAPPDATA=str(root)), check=True)
    assert 'native loaded' in (root / 'x4-auto-ime.log').read_text()
