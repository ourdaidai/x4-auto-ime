"""Exercise real file I/O with the local Lua runtime in isolated directories."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

source = Path("x4_auto_ime/ui/ime.lua").read_text()
test = Path("tests/window.lua").read_text()
with tempfile.TemporaryDirectory() as temp:
    root = Path(temp) / "日志"
    root.mkdir()
    log = root / "x4-auto-ime.log"
    script = root / "test.lua"
    for case in ("disabled", "enabled", "full", "blocked"):
        mod = source if case == "disabled" else source.replace("debugEnabled = false", "debugEnabled = true")
        mod = "local assert = nil\n" + mod
        if case == "full":
            log.write_bytes(b"x" * 65536)
        if case == "blocked":
            log.unlink()
            log.mkdir()
        script.write_text(test.replace('dofile("x4_auto_ime/ui/ime.lua")', 'do\n' + mod + '\nend')
                          .replace("foreground=nil", "foreground=nil\nfor n=1,500 do tick() end")
                          .replace('"test"', '"PRIVATE_SENTINEL"'))
        subprocess.run([sys.executable, "tests/run.py", sys.argv[1], script],
                       env=dict(os.environ, LOCALAPPDATA=str(root)), check=True, stdout=subprocess.DEVNULL)
        if case == "disabled":
            assert not log.exists()
        elif case == "blocked":
            assert log.is_dir()
        else:
            data = log.read_text()
            assert len(data) < 2048 and "installed" in data and "editing IMM" in data
            assert "PRIVATE_SENTINEL" not in data and data.count("background") == 1
        print("PASS: log", case)
