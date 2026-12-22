import sys
from pathlib import Path

# Force pytest to exercise THIS checkout's hx package, even when PYTHONPATH or
# a copied venv's editable install points at another checkout (swarm worktrees).
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

import subprocess

import pytest

from hx import paths

PROJECT = """config_version=5

[application]

config/name="t"
run/main_scene="res://src/main.tscn"
config/features=PackedStringArray("4.7", "Forward Plus")

[autoload]

Bus="*res://bus.gd"
Ecs="*uid://abc"
"""


@pytest.fixture
def fake_repo(tmp_path, monkeypatch):
    """A tiny git repo shaped like the game repo, with HX_REPO_ROOT pointing at it."""
    (tmp_path / "project.godot").write_text(PROJECT)
    (tmp_path / "Godot_v4.7.2-stable_win64.exe").write_bytes(b"")
    (tmp_path / "Godot_v4.7.2-stable_win64_console.exe").write_bytes(b"")
    subprocess.run(["git", "init", "-q", "-b", "main"], cwd=tmp_path, check=True)
    monkeypatch.setenv("HX_REPO_ROOT", str(tmp_path))
    paths.repo_root.cache_clear()
    yield tmp_path
    paths.repo_root.cache_clear()


@pytest.fixture(autouse=True)
def no_real_opencode_db(tmp_path_factory, monkeypatch):
    """Ingest exports OpenCode sessions; tests must never read the user's real opencode.db."""
    monkeypatch.setenv("HX_OPENCODE_DB", str(tmp_path_factory.getbasetemp() / "no-opencode.db"))


class FakeGPU:
    """hx.gpu.Backend on no GPU: servers by profile name, VRAM in MiB, live pids; logs "start"/"stop" into `log`."""

    def __init__(self, log=None, total=12288, base=600):
        self.up: dict[str, bool] = {}
        self.busy_: dict[str, bool] = {}
        self.need: dict[str, int] = {"text": 10000, "vision": 11000, "comfy": 10500, "blender-job": 1000}
        self.use: dict[str, int] = {"text": 10000, "vision": 10800, "comfy": 10000}
        self.total, self.base, self.extra = total, base, 0
        self.dead: set[int] = set()
        self.log = [] if log is None else log
        self.fail_start: set[str] = set()

    def healthy(self, p):
        return self.up.get(p.name, False)

    def busy(self, p):
        return self.busy_.get(p.name, False)

    def start(self, p, ctx=None, overrides=None):
        if p.name in self.fail_start:
            return False, "boom", None
        self.up[p.name] = True
        self.log.append("start" + (f" {overrides}" if overrides else ""))
        return True, "ok", 4242

    def stop(self, p, server_pid):
        self.up[p.name] = False
        self.log.append("stop")
        return "stopped"

    def vram(self):
        return self.base + self.extra + sum(self.use.get(n, 0) for n, u in self.up.items() if u), self.total

    def need_mib(self, p, overrides=None):
        need = self.need.get(p.name, 1000)
        if overrides:  # like the real estimate: mib_per_step less per layer moved off the GPU
            from hx.gpu import scale_base
            need -= abs(int(next(iter(overrides.values()))) - scale_base(p)) * int(p.scale.get("mib_per_step", 400))
        return need, "test"

    def gpu_apps(self):
        return []

    def pid_alive(self, pid, ctime=None):
        return pid not in self.dead


def fake_profiles():
    from hx.gpu import Profile
    return {"text": Profile("text", provider="qwen4", api="openai", shared=True, port=8081, ctx=65536),
            "vision": Profile("vision", api="openai", launched_by="engine", port=8091),
            "comfy": Profile("comfy", launched_by="engine", port=8190, health="/system_stats"),
            "blender-job": Profile("blender-job", kind="job")}


@pytest.fixture
def fake_gpu(tmp_path, monkeypatch):
    """A broker on FakeGPU with state in a temp data dir, installed as hx.gpu.broker(). Returns (broker, backend)."""
    from hx import gpu
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    be = FakeGPU()
    b = gpu.Broker(backend=be, profiles=fake_profiles(), log=lambda m: None)
    monkeypatch.setattr(gpu, "_default", b)
    return b, be


def harness_server(b, name="text", idle_stop=True, last_used=None):
    """Mark a fake server as up and started by the harness."""
    import time
    b.backend.up[name] = True
    b._write_record(b.profiles[name], {"server_pid": 4242, "started_by": "test", "by_pid": 1, "started_at": time.time(),
                                       "idle_stop": idle_stop, "last_used": last_used or time.time()})


def art_gpu(monkeypatch, tmp_path, log, text_up=True):
    """hx art tests: a fake broker (hx.gpu.broker()) whose backend logs "stop"/"start" into the test's log, with the
    text model up and started by hand through the harness (so an art run may stop it and must restore it)."""
    from hx import gpu
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    be = FakeGPU(log=log)
    b = gpu.Broker(backend=be, profiles=fake_profiles(), log=lambda m: None)
    monkeypatch.setattr(gpu, "_default", b)
    if text_up:
        harness_server(b, idle_stop=False)
    return b, be
