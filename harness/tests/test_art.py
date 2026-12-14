"""hx art: argument checks and the Bonsai hand-over (no GPU), plus the engine's checks when numpy and Pillow are installed."""

import sys
from pathlib import Path

import pytest
from conftest import art_gpu

from hx import gpu
from hx.cli import build_parser
from hx.commands import art


@pytest.fixture
def setup(tmp_path, monkeypatch):
    (tmp_path / "chars" / "rust").mkdir(parents=True)
    (tmp_path / "chars" / "rust" / "base.png").write_bytes(b"x")
    log = []
    monkeypatch.setattr(art, "config", lambda: {"root": str(tmp_path), "python": "py"})
    art_gpu(monkeypatch, tmp_path, log)

    def fake(cmd):
        log.append(cmd)
        return 0, ['SUMMARY {"images": 3, "failed_poses": []}']
    monkeypatch.setattr(art, "engine", fake)
    return tmp_path, log


def verb(*argv):
    return art.run(build_parser().parse_args(["art", *argv]))


def test_walk_stops_and_restores_bonsai(setup):
    root, log = setup
    r = verb("walk", "rust", "--tries", "2")
    assert r.exit_code == 0 and r.data["images"] == 3
    assert log[0] == "stop" and log[2] == "start"
    assert log[1][2:] == ["walk", "rust", "--tries", "2", "--rounds", "2"]
    assert gpu.broker().leases() == []


def test_bonsai_restored_when_the_engine_crashes(setup, monkeypatch):
    root, log = setup

    def boom(cmd):
        raise RuntimeError("x")
    monkeypatch.setattr(art, "engine", boom)
    with pytest.raises(RuntimeError):
        verb("walk", "rust")
    assert log == ["stop", "start"] and gpu.broker().leases() == []


def test_bonsai_left_off_if_it_was_off(setup, monkeypatch):
    _, log = setup
    gpu.broker().backend.up["text"] = False
    assert verb("walk", "rust").exit_code == 0
    assert "stop" not in log and "start" not in log


def test_refuses_when_busy_or_locked(setup, monkeypatch):
    from conftest import fake_profiles
    root, log = setup
    b = gpu.broker()
    b.backend.up["text"] = False  # another art run holds the card (it stopped Qwen4)
    other = gpu.Broker(backend=b.backend, profiles=fake_profiles(), log=lambda m: None, pid=2000)
    held = other.acquire("comfy", "hx art concept", exclusive=True, mode="reserve")
    r = verb("walk", "rust")
    assert r.exit_code == 1 and "hx art concept" in r.checks[0].detail, "says who holds the GPU"
    other.release(held)
    b.backend.up["text"] = b.backend.busy_["text"] = True  # Qwen4 back, answering a request
    r = verb("walk", "rust")
    assert r.exit_code == 1 and "answering a request" in r.checks[0].detail
    assert log == []
    assert b.leases() == []


def test_low_gpu_memory_refuses_and_restores(setup, monkeypatch):
    _, log = setup
    gpu.broker().backend.extra = 1500  # another program holds 1.5 GB: comfy doesn't fit even with Qwen4 stopped
    r = verb("walk", "rust")
    assert r.exit_code == 1 and "not enough free VRAM" in r.checks[0].detail
    assert log == ["stop", "start"]


@pytest.mark.parametrize("argv", [["walk", "nobody"], ["walk", "../rust"], ["new", "rust", "red armor"], ["join", "rust"],
                                  ["new", "b", "red", "--from", "nobody"], ["walk", "rust", "--tries", "0"]])
def test_bad_requests_exit_2_without_touching_bonsai(setup, argv):
    _, log = setup
    assert verb(*argv).exit_code == 2 and log == []


def test_join_needs_no_gpu_and_checks_picks(setup):
    root, log = setup
    (root / "chars" / "rust" / "walk").mkdir()
    (root / "chars" / "rust" / "walk" / "result.json").write_text("[]")
    assert verb("join", "rust", "passA=1003").exit_code == 0
    assert log == [["py", str(art.ENGINE), "join", "rust", "passA=1003"]]
    assert verb("join", "rust", "sideways=3").exit_code == 2


def test_failed_pose_is_reported(setup, monkeypatch):
    monkeypatch.setattr(art, "engine", lambda cmd: (1, ['SUMMARY {"failed_poses": ["passB"]}']))
    r = verb("walk", "rust")
    assert r.exit_code == 1 and any("passB" in c.detail for c in r.checks)


# ---------------- engine (runs under a Python with numpy and Pillow; see harness/README.md) ----------------

@pytest.fixture
def walk(monkeypatch):
    pytest.importorskip("numpy")
    pytest.importorskip("PIL")
    monkeypatch.syspath_prepend(str(Path(art.ENGINE).parent))
    monkeypatch.setattr(sys, "dont_write_bytecode", True)
    import walk
    return walk


def figure(np):
    """A sprite whose legs match their labels: a bright near leg, a darker far leg, a body joining them."""
    a = np.zeros((256, 256, 4), np.uint8)
    lab = np.zeros((256, 256), np.uint8)
    lab[160:237, 100:120], lab[160:237, 130:150] = 2, 1
    a[lab == 2] = (180, 110, 30, 255)
    a[lab == 1] = (90, 55, 15, 255)
    a[100:166, 100:150] = (180, 110, 30, 255)
    return a, lab


def test_measure_accepts_and_rejects(walk):
    import numpy as np
    a, lab = figure(np)
    assert walk.measure(a, lab)["ok"]
    b = a.copy()
    b[lab == 1] = (10, 10, 10, 255)
    assert "nearly black" in walk.measure(b, lab)["why"]
    b = a.copy()
    b[lab == 1] = (180, 110, 30, 255)
    same = walk.measure(b, lab)
    assert same["ok"] and same["score"] < walk.measure(a, lab)["score"]  # recolour sets the final shades
    b[lab == 1] = (230, 160, 60, 255)
    assert "brighter" in walk.measure(b, lab)["why"]
    b = a.copy()
    b[lab == 1] = 0
    assert "missing" in walk.measure(b, lab)["why"]
    b = a.copy()
    b[10:15, 10:15] = 255
    assert "loose" in walk.measure(b, lab)["why"]


@pytest.mark.parametrize("bottom", [233, 236, 239])
def test_planted_foot_lands_on_the_ground_line(walk, bottom):
    import numpy as np
    f = np.zeros((256, 256, 4), np.uint8)
    f[100:bottom + 1, 100:120] = 255
    out = walk.ground_feet(f, np.ones((256, 256), bool))
    assert out.shape == f.shape and np.where(out[..., 3])[0].max() == walk.GROUND
    assert (out[:walk.SHIN_ROW] == f[:walk.SHIN_ROW]).all()


def test_planted_feet_move_back_at_walking_speed(walk):
    for hip, order in ((walk.HIP_NEAR, 0), (walk.HIP_FAR, 1)):
        front, mid, back = (walk.toe(hip, p)[0] / 4 for p in (walk.FRONT, walk.PLANTED, walk.BACK))
        assert abs(front - mid - walk.stride()) < 4 and abs(mid - back - walk.stride()) < 4
