"""bin/hx must run this checkout's hx even when the shell points at another checkout (sw-5fqy)."""

import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from hx import __version__

SHIM = Path(__file__).resolve().parents[1] / "bin" / "hx"


def _bash() -> str | None:
    # On Windows, plain `bash` can resolve to WSL's launcher; the shim is Git Bash script.
    if sys.platform == "win32":
        git = shutil.which("git")
        if git is None:
            return None
        # git.exe sits in <install>/ucrt64/bin or <install>/cmd; Git for Windows keeps bash.exe in <install>/bin.
        for root in Path(git).resolve().parents:
            candidate = root / "bin" / "bash.exe"
            if candidate.is_file():
                return str(candidate)
        return None
    return shutil.which("bash")


@pytest.mark.skipif(_bash() is None or shutil.which("uv") is None, reason="needs Git Bash and uv")
def test_shim_ignores_foreign_pythonpath_and_venv(tmp_path, monkeypatch):
    # Stand-in for another checkout's hx package, as an autopilot worktree inherits from main.
    foreign = tmp_path / "foreign_src" / "hx"
    foreign.mkdir(parents=True)
    (foreign / "__init__.py").write_text('__version__ = "0.0.0-foreign"\n', encoding="utf-8")
    monkeypatch.setenv("PYTHONPATH", str(foreign.parent))
    monkeypatch.setenv("VIRTUAL_ENV", str(tmp_path / "foreign_venv"))

    r = subprocess.run([_bash(), str(SHIM), "--version"], capture_output=True, text=True, timeout=300)

    assert r.returncode == 0, r.stderr
    assert r.stdout.strip() == f"hx {__version__}"
