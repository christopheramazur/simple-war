import json
import os
import subprocess
from collections import Counter
from pathlib import Path

import pytest

from hx import experiment as ex
from hx import ledger
from hx.commands.experiment import members
from hx.commands.ingest import _import_experiments

from test_ab import BASH, HOOK

DESIGN = """
[global]
status = "running"
min_sessions = 2

[experiment.fmt]
default = "default"
clients = ["claude-code"]
cohorts = [{ id = "default", weight = 50 }, { id = "alt", weight = 50, file = "x.md" }, { id = "blank", weight = 5 }]

[experiment.rtk]
default = "on"
legacy = { event = "ab_rtk", cohorts = { "1" = "on", "0" = "off" } }
cohorts = [{ id = "on", weight = 50 }, { id = "off", weight = 50 }]
"""


@pytest.fixture
def cfg(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.delenv("HX_EXP", raising=False)
    c, o = tmp_path / "experiments.toml", tmp_path / "experiments.overrides.toml"
    c.write_text(DESIGN, encoding="utf-8")
    monkeypatch.setattr(ex, "CONFIG", c)
    monkeypatch.setattr(ex, "OVERRIDES", o)
    from hx import context
    monkeypatch.setattr(context, "UNITS", tmp_path / "no-units")
    return c, o


def test_weights_are_ranges_over_the_total(cfg):
    _, exps = ex.load()
    e = exps["fmt"]
    assert e.total == 105 and round(e.share("blank"), 4) == round(5 / 105, 4)
    assert ex.pick(e, 0)[0] == "default"
    assert ex.pick(e, 49.99)[0] == "default"
    assert ex.pick(e, 50)[0] == "alt"
    assert ex.pick(e, 100)[0] == "blank" and ex.pick(e, 104.99)[0] == "blank"
    counts = Counter(ex.pick(e)[0] for _ in range(21000))
    assert 700 < counts["blank"] < 1300  # 1000 expected


def test_decide_precedence(cfg):
    glob, exps = ex.load()
    e = exps["fmt"]
    assert ex.decide(e, glob, "claude-code", {"fmt": "blank"})[:2] == ("blank", ex.ENV)
    assert ex.decide(e, glob, "claude-code", {"*": "default"})[:2] == ("default", ex.ENV)
    assert ex.decide(e, glob, "opencode", {})[:2] == ("default", ex.NOT_ENROLLED)
    assert ex.decide(e, {**glob, "status": "paused"}, "claude-code", {})[:2] == ("default", ex.PAUSED)
    e.force = "alt"
    assert ex.decide(e, {**glob, "status": "paused"}, "claude-code", {})[:2] == ("alt", ex.FORCED)
    e.force, e.status = None, "concluded"
    assert ex.decide(e, glob, "claude-code", {})[:2] == ("default", ex.CONCLUDED)
    e.status = "running"
    cohort, reason, roll = ex.decide(e, glob, "claude-code", {})
    assert reason == ex.ROLLED and 0 <= roll < 105


def test_overrides_layer_and_validate(cfg):
    ex.set_override("fmt", {"weights": {"blank": 0}, "status": "paused"})
    ex.set_override("global", {"min_sessions": 5})
    glob, exps = ex.load()
    assert exps["fmt"].total == 100 and exps["fmt"].status == "paused" and glob["min_sessions"] == 5
    assert set(exps["fmt"].sources) == {"weights", "status"}
    ex.set_override("fmt", {"status": None})
    assert ex.load()[1]["fmt"].status == "running"
    ex.set_override("fmt", {"force": "nope"})
    with pytest.raises(ValueError, match="force"):
        ex.load()


def test_assign_rolls_once_and_logs(cfg):
    first = ex.assign("s1", "claude-code")
    again = ex.assign("s1", "claude-code")
    assert first == again and set(first) == {"fmt", "rtk"}
    rows = [json.loads(x) for x in (ex.raw_dir() / "assignments.jsonl").read_text().splitlines()]
    assert len(rows) == 2 and {r["reason"] for r in rows} == {ex.ROLLED}
    assert all(r["design"] and r["total_weight"] for r in rows)
    # an experiment added later is rolled for a running session; the others keep their cohorts
    c, _ = cfg
    c.write_text(DESIGN + '\n[experiment.new]\ncohorts = [{ id = "a", weight = 1 }]\n', encoding="utf-8")
    third = ex.assign("s1", "claude-code")
    assert {k: third[k] for k in first} == first and third["new"] == "a"
    assert len((ex.raw_dir() / "assignments.jsonl").read_text().splitlines()) == 3


def test_ratings_validate(cfg):
    ex.log_rating("s1", "good", via="cli", rater="owner")
    with pytest.raises(ValueError):
        ex.log_rating("s1", "great", via="cli")


def test_ingest_and_legacy_members(cfg, tmp_path):
    ex.assign("s1", "claude-code", env={})
    ex.assign("s2", "claude-code", env={"rtk": "off"})  # forced: logged, not compared
    ex.log_rating("s1", "bad", via="evaluate", model="m")
    con = ledger.connect(tmp_path / "l.duckdb")
    _import_experiments(con)
    assert con.execute("SELECT count(*) FROM exp_assignment").fetchone()[0] == 4
    assert con.execute("SELECT rating, via FROM exp_rating").fetchall() == [("bad", "evaluate")]
    con.execute("INSERT INTO event VALUES ('ab_rtk:old', 'old', NULL, now(), 'ab_rtk', 0, NULL)")
    _, exps = ex.load()
    got = {s: (c, d) for s, c, d in members(con, exps["rtk"], None)}
    assert got["old"] == ("off", "legacy") and "s2" not in got and got["s1"][1] == exps["rtk"].sha()


@pytest.mark.skipif(not BASH, reason="needs Git Bash")
def test_rtk_hook_follows_the_stored_cohort(tmp_path):
    data = tmp_path / "data"
    (data / "experiment" / "sessions").mkdir(parents=True)
    (data / "experiment" / "sessions" / "sY.json").write_text(json.dumps({"cohorts": {"rtk": "off"}}))
    env = {k: v for k, v in os.environ.items() if k not in ("HX_RTK", "HX_EXP")}
    env["HX_DATA_DIR"] = str(data)
    payload = json.dumps({"session_id": "sY", "tool_name": "Bash", "tool_input": {"command": "git status"}})
    p = subprocess.run([BASH, str(HOOK)], input=payload, capture_output=True, text=True, env=env)
    assert p.returncode == 0 and p.stdout == ""  # off cohort: untouched
    rows = [json.loads(x) for x in (data / "raw" / "rtk" / "arms.jsonl").read_text().splitlines()]
    assert rows[0]["rtk"] == 0 and rows[0]["forced"] is False


@pytest.mark.skipif(not BASH, reason="needs Git Bash")
def test_rate_hook_logs_and_blocks_only_rating_prompts(tmp_path):
    hook = Path(__file__).resolve().parents[1] / "bin" / "rate-hook"
    env = {**os.environ, "HX_DATA_DIR": str(tmp_path)}
    run = lambda prompt: subprocess.run([BASH, str(hook)], input=json.dumps({"session_id": "s1", "prompt": prompt}),  # noqa: E731
                                        capture_output=True, text=True, env=env)
    assert run("please rate the units").stdout == ""
    out = run("rate: bad  wrong file")
    assert json.loads(out.stdout)["decision"] == "block"
    row = json.loads((tmp_path / "raw" / "experiment" / "ratings.jsonl").read_text())
    assert (row["rating"], row["via"], row["reason"]) == ("bad", "prompt", "wrong file")
