"""hx art skin: arguments, job file, Bonsai hand-over (no GPU), and the painting check when numpy and Pillow are installed."""

import json
import sys
import tomllib
from pathlib import Path

import pytest

from hx import localmodel, worker
from hx.cli import build_parser
from hx.commands import art


@pytest.fixture
def setup(tmp_path, monkeypatch):
    log = []
    monkeypatch.setattr(art, "config", lambda: {"root": str(tmp_path), "python": "py"})
    monkeypatch.setattr(worker, "delegate_lock", lambda: tmp_path / "lock")
    monkeypatch.setattr(art, "bonsai_busy", lambda: False)
    monkeypatch.setattr(art, "free_mib", lambda: 12000)
    monkeypatch.setattr(localmodel, "alive", lambda *a, **k: True)
    monkeypatch.setattr(localmodel, "stop", lambda *a: log.append("stop"))
    monkeypatch.setattr(localmodel, "start", lambda *a: (log.append("start"), (True, ""))[1])

    def fake(cmd):
        log.append(cmd[2])
        return 0, ['SUMMARY {"bad_views": [], "used": {}}']
    monkeypatch.setattr(art, "engine", fake)
    return tmp_path, log


def verb(*argv):
    return art.run(build_parser().parse_args(["art", "skin", *argv]))


def test_bonsai_is_off_only_while_painting(setup):
    root, log = setup
    assert verb("tank", "snow", "white paint", "--tries", "3").exit_code == 0
    assert log == ["views", "stop", "paint", "start", "finish"]
    job = json.loads((root / "skins" / "tank-snow" / "job.json").read_text())
    assert job["text"] == "white paint" and job["tries"] == 3 and job["subject"] == "tank"


def test_again_adds_tries_and_use_skips_the_gpu(setup):
    root, log = setup
    verb("tank", "snow")
    assert verb("tank", "snow", "other words").exit_code == 2
    verb("tank", "snow", "--tries", "4")
    assert json.loads((root / "skins" / "tank-snow" / "job.json").read_text())["tries"] == 4
    log.clear()
    assert verb("tank", "snow", "--use", "body_east=2").exit_code == 0 and log == ["finish"]


@pytest.mark.parametrize("argv", [("ship", "a"), ("tank", "Bad Name"), ("tank", "a", "--tries", "0"), ("tank", "a", "--use", "body_east=1"),
                                  ("tank", "a", "--use", "east")])
def test_refusals(setup, argv):
    root, log = setup
    assert verb(*argv).exit_code == 2 and not log


def test_dry_run_writes_nothing(setup):
    root, log = setup
    assert verb("human", "a", "--dry-run").exit_code == 0 and not log and not (root / "skins").exists()


def test_bad_views_fail(setup, monkeypatch):
    monkeypatch.setattr(art, "engine", lambda cmd: (0, ['SUMMARY {"bad_views": ["body_east"], "used": {}}']))
    r = verb("tank", "snow")
    assert r.exit_code == 1 and "body_east" in r.checks[-1].detail


def test_subjects_are_complete():
    for s in tomllib.loads(art.SKINS.read_text(encoding="utf-8")).values():
        for part in [s, *[v for v in s.values() if isinstance(v, dict)]]:
            assert {"noun", "text", "scale", "mid", "match"} <= set(part)


def test_check_prefers_the_matching_painting():
    np = pytest.importorskip("numpy")
    pytest.importorskip("PIL")
    sys.path.insert(0, str(Path(art.SKIN_ENGINE).parent))
    import skin
    src = np.zeros((256, 256, 4), np.uint8)
    src[60:200, 90:160] = (120, 100, 80, 255)
    src[60:120, 90:160, :3] = 40
    good = np.full((256, 256, 3), (90, 200, 95), np.uint8)
    good[60:200, 90:160] = (130, 90, 70)
    good[60:120, 90:160] = 45
    arm = good.copy()
    arm[90:140, 160:230] = (130, 90, 70)
    a, b = skin.score(good, src), skin.score(arm, src)
    assert a[0] > .99 and a[1] > .9 and b[0] < .8
