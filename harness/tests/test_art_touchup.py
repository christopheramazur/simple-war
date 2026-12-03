"""hx art touchup: arguments and steps (no GPU), and the picture checks when numpy, Pillow and scipy are installed."""

import json
import sys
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
    monkeypatch.setattr(art, "engine", lambda cmd: (log.append(cmd[2]), (0, ['SUMMARY {"worst": []}']))[1])
    d = tmp_path / "skins" / "human-first"
    d.mkdir(parents=True)
    (d / "job.json").write_text('{"subject": "human"}')
    (d / "result.json").write_text("[]")
    return d, log


def verb(*argv):
    return art.run(build_parser().parse_args(["art", "touchup", *argv]))


def test_draws_then_measures_and_bonsai_is_off_only_for_the_gpu(setup):
    d, log = setup
    assert verb("human-first", "helmet", "plain green").exit_code == 0
    assert log == ["stop", "draw", "start", "judge"]
    t = json.loads((d / "touchup" / "helmet-1" / "job.json").read_text())
    assert t["text"] == "plain green" and t["tries"] == 3
    log.clear()
    verb("human-first", "helmet", "plain green", "--bonsai")
    assert log == ["stop", "draw", "start", "stop", "judge", "start"] and (d / "touchup" / "helmet-2").exists()


def test_keep_undo_and_check(setup):
    d, log = setup
    assert verb("human-first", "--keep", "helmet-1").exit_code == 2 and not log
    (d / "touchup" / "helmet-1").mkdir(parents=True)
    (d / "touchup" / "helmet-1" / "judged.json").write_text("{}")
    assert verb("human-first", "--keep", "helmet-1", "body_east=2").exit_code == 0 and log == ["keep", "finish"]
    log.clear()
    assert verb("human-first", "--undo").exit_code == 0 and log == ["undo", "finish"]
    log.clear()
    assert verb("human-first", "--check").exit_code == 0 and log == ["check"]


@pytest.mark.parametrize("argv", [("ship-a", "helmet", "x"), ("human-first", "wing", "x"), ("human-first", "helmet"), ("../x", "helmet", "x"),
                                  ("human-first", "helmet", "x", "--tries", "0")])
def test_refusals(setup, argv):
    assert verb(*argv).exit_code == 2 and not setup[1]


def engine():
    for m in ("numpy", "PIL", "scipy"):
        pytest.importorskip(m)
    sys.path.insert(0, str(Path(art.TOUCH_ENGINE).parent))
    import touchup
    return touchup


def test_measure_finds_holes_and_no_change():
    t = engine()
    import numpy as np
    from PIL import Image
    a = np.full((200, 200, 3), (90, 80, 60), np.uint8)
    a[::7] = (120, 110, 90)
    mask = np.zeros((200, 200), bool)
    mask[40:160, 40:160] = True
    b = a.copy()
    b[80:120, 80:120] = (52, 222, 64)
    before = Image.fromarray(a)
    assert t.measure(before, before, mask)["why"] == "no change"
    assert "holes" in t.measure(before, Image.fromarray(b), mask)["why"]
    c = a.copy()
    c[mask] = np.clip(c[mask].astype(int) + 15, 0, 255)
    assert t.measure(before, Image.fromarray(c), mask)["ok"]


def test_combine_changes_views_only_when_it_helps():
    t = engine()
    cost = {(0, 0): 5, (1, 0): 4, (0, 1): 6, (1, 1): 1}
    best, c = t.combine({"a": [0, 1], "b": [0, 1]}, lambda now: cost[now["a"], now["b"]], {"a": 0, "b": 0})
    assert best == {"a": 1, "b": 1} and c == 1


def test_window_holds_the_part_and_stays_inside():
    t = engine()
    import numpy as np
    m = np.zeros((1024, 1024), bool)
    m[10:60, 980:1020] = True
    x, y, n = t.window(m)
    assert n >= 256 and 0 <= y <= 10 and x <= 980 and x + n <= 1024


def test_tune_prefers_sides_that_agree_and_keeps_picks(tmp_path, monkeypatch):
    t = engine()
    from PIL import Image
    (tmp_path / "draw").mkdir()
    for n in (1, 2):
        for v in ("body_east", "body_south"):
            Image.new("RGB", (4, 4), (n, 0, 0)).save(tmp_path / "draw" / f"{v}_{n}_raw.png")
    # sides agree only when both use painting 2
    monkeypatch.setattr(t, "agreement", lambda d, job, now: [
        {"part": "p", "differs": 0 if all(im.getpixel((0, 0))[0] == 2 for im in now.values()) else .5 if now["body_east"].getpixel((0, 0))[0] == 1 else .2, "pixels": 100}])

    def report():
        return [[{"view": v, "try": n, "ok": True, "score": 1} for n in (1, 2)] for v in ("body_east", "body_south")]
    r = report()
    assert t.total(t.tune(tmp_path, {}, r, {})) == 0 and [x[0]["try"] for x in r] == [2, 2]
    r = report()
    t.tune(tmp_path, {}, r, {"body_east": 1})
    assert r[0][0]["try"] == 1
