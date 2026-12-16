"""Behaviour experiments (sw-ydt3): cohort params, launch = "env" experiments, effects, the budget hook."""

import json
import os
import subprocess
import sys
import textwrap
from pathlib import Path

import pytest

from hx import autopilot as ap
from hx import experiment as ex
from hx import ledger, quota
from hx.commands.ingest import _import_experiments

from test_ab import BASH

BUDGET_HOOK = Path(__file__).resolve().parents[1] / "bin" / "budget-hook"

DESIGN = """
[global]
status = "running"

[experiment.budget]
default = "off"
clients = ["claude-code"]
cohorts = [{ id = "off", weight = 50 }, { id = "on", weight = 50, first = 1000, step = 500 }]

[experiment.compact]
launch = "env"
default = "default"
cohorts = [{ id = "default", weight = 0 }, { id = "small", weight = 1, env = { CLAUDE_CODE_AUTO_COMPACT_WINDOW = "120000" } }]
"""


@pytest.fixture
def cfg(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.delenv("HX_EXP", raising=False)
    c = tmp_path / "experiments.toml"
    c.write_text(DESIGN, encoding="utf-8")
    monkeypatch.setattr(ex, "CONFIG", c)
    monkeypatch.setattr(ex, "OVERRIDES", tmp_path / "experiments.overrides.toml")
    from hx import context
    monkeypatch.setattr(context, "UNITS", tmp_path / "no-units")
    return c


def test_cohort_params_go_into_the_session_state(cfg):
    ex.assign("s1", "claude-code", env={"budget": "on"})
    state = ex.read_state("s1")
    assert state["cohorts"]["budget"] == "on"
    assert ex.params("s1", "budget") == {"first": 1000, "step": 500}
    ex.assign("s2", "claude-code", env={"budget": "off"})
    assert ex.params("s2", "budget") == {}  # a cohort without extra fields stores none


def test_launch_env_experiments_enrol_only_launched_sessions(cfg):
    assert ex.assign("hook", "claude-code")["compact"] == "default"  # a hook's assign: not enrolled
    row = [json.loads(x) for x in (ex.raw_dir() / "assignments.jsonl").read_text().splitlines()
           if json.loads(x)["experiment"] == "compact"][0]
    assert row["reason"] == ex.NOT_ENROLLED and ex.launch_env("hook") == {}
    assert ex.assign("ap", "claude-code", launcher="autopilot")["compact"] == "small"
    assert ex.launch_env("ap") == {"CLAUDE_CODE_AUTO_COMPACT_WINDOW": "120000"}
    # the SessionStart hook later finds the launch roll and keeps it
    assert ex.assign("ap", "claude-code")["compact"] == "small"


def test_launch_must_be_env(cfg):
    cfg.write_text(DESIGN.replace('launch = "env"', 'launch = "later"'), encoding="utf-8")
    with pytest.raises(ValueError, match="launch"):
        ex.load()


def test_effects_are_ingested_as_events(cfg, tmp_path):
    ex.log_effect("s1", "budget", "on", "nudge", agent_id="a1", value=160000, detail="level=0")
    con = ledger.connect(tmp_path / "l.duckdb")
    _import_experiments(con)
    _import_experiments(con)  # idempotent
    assert con.execute("SELECT agent_id, kind, value, detail FROM event").fetchall() == [
        ("a1", "exp_effect", 160000.0, "budget:on:nudge level=0")]


# ---------------------------------------------------------------- the budget hook

def _transcript(path: Path, prompt_tokens: int) -> None:
    usage = {"input_tokens": 3, "cache_creation_input_tokens": 100, "cache_read_input_tokens": prompt_tokens - 103}
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as f:
        f.write(json.dumps({"type": "assistant", "message": {"usage": usage}}) + "\n")


def _hook(data: Path, payload: dict, **extra_env) -> str:
    env = {k: v for k, v in os.environ.items() if k != "HX_EXP"}
    env.update(HX_DATA_DIR=str(data), **extra_env)
    p = subprocess.run([BASH, str(BUDGET_HOOK)], input=json.dumps(payload), capture_output=True, text=True, env=env)
    assert p.returncode == 0, p.stderr
    return p.stdout


@pytest.mark.skipif(not BASH, reason="needs Git Bash")
def test_budget_hook_nudges_once_per_level(cfg, tmp_path):
    data = tmp_path / "data"
    ex.assign("sB", "claude-code", env={"budget": "on"})  # first = 1000, step = 500
    main, sub = tmp_path / "t" / "sB.jsonl", tmp_path / "t" / "sB" / "subagents" / "agent-a9.jsonl"
    payload = {"session_id": "sB", "transcript_path": str(main), "tool_name": "Bash"}

    _transcript(main, 900)
    assert _hook(data, payload) == ""                      # under `first`
    _transcript(main, 1200)
    out = json.loads(_hook(data, payload))                 # crosses `first`: level 0
    ctx = out["hookSpecificOutput"]["additionalContext"]
    assert out["hookSpecificOutput"]["hookEventName"] == "PostToolUse" and "conversation's context" in ctx
    assert _hook(data, payload) == ""                      # same level: once only
    _transcript(main, 1600)
    assert "Context budget" in _hook(data, payload)        # next step: level 1

    # a subagent is measured on its own transcript and told to return to its parent
    _transcript(sub, 1100)
    out = _hook(data, {**payload, "agent_id": "a9", "agent_type": "general-purpose"})
    assert "return your report to the parent" in out

    rows = [json.loads(x) for x in (data / "raw" / "experiment" / "effects.jsonl").read_text().splitlines()]
    assert [(r["agent_id"], r["value"], r["detail"]) for r in rows] == [
        (None, 1200, "level=0"), (None, 1600, "level=1"), ("a9", 1100, "level=0 agent_type=general-purpose")]


@pytest.mark.skipif(not BASH, reason="needs Git Bash")
def test_budget_hook_leaves_off_and_unassigned_sessions_alone(cfg, tmp_path):
    data = tmp_path / "data"
    t = tmp_path / "t" / "s.jsonl"
    _transcript(t, 200000)  # past the 150k default that a cohort without params falls back to
    ex.assign("sOff", "claude-code", env={"budget": "off"})
    assert _hook(data, {"session_id": "sOff", "transcript_path": str(t)}) == ""
    assert _hook(data, {"session_id": "nobody", "transcript_path": str(t)}) == ""   # never rolls mid-session
    assert _hook(data, {"session_id": "sOff", "transcript_path": str(t)}, HX_EXP="budget=on") != ""  # forced
    assert _hook(data, {"no": "session"}) == ""


# ---------------------------------------------------------------- autopilot launch

def test_autopilot_launch_passes_session_id_and_cohort_env(cfg, tmp_path, monkeypatch):
    monkeypatch.setattr(ap, "STATE", tmp_path / "state")
    monkeypatch.setattr(quota, "log_path", lambda provider="claude-pro": tmp_path / "quota.jsonl")
    script = tmp_path / "fake_claude.py"
    script.write_text(textwrap.dedent("""
        import json, os, sys
        sys.stdin.read()
        print(json.dumps({"type": "result", "num_turns": 1, "total_cost_usd": 0, "result":
              "RESULT: done - " + os.environ.get("CLAUDE_CODE_AUTO_COMPACT_WINDOW", "unset") + " " + sys.argv[1]}))
    """), encoding="utf-8")
    seen = {}

    def cmd(cl, sid=None):
        seen["sid"] = sid
        return [sys.executable, str(script), sid or "none"]

    monkeypatch.setattr(ap, "claude_cmd", cmd)
    C = {"claude": {"model": "sonnet", "permission_mode": "auto", "max_turns": 5, "timeout_s": 60},
         "limits": {"five_hour_stop_pct": 85}}
    out = ap.run_claude(C, "p", tmp_path, tmp_path / "log.jsonl", lambda: False)
    assert out["session_id"] == seen["sid"] and out["summary"] == f"120000 {seen['sid']}"
    assert ex.read_state(seen["sid"])["cohorts"]["compact"] == "small"


def test_claude_cmd_adds_the_session_id():
    cl = {"model": "sonnet", "permission_mode": "auto", "max_turns": 5}
    assert "--session-id" not in ap.claude_cmd(cl)
    cmd = ap.claude_cmd(cl, "abc")
    assert cmd[cmd.index("--session-id") + 1] == "abc"


def test_cache_reads_metric_columns():
    from hx.commands.experiment import compare
    e = ex.Experiment(id="budget", cohorts=[ex.Cohort("off", 1), ex.Cohort("on", 1)], default="off", metric="cache_reads")
    rows = [("a", "off", "d"), ("b", "off", "d"), ("c", "on", "d")]
    m = {"a": {"cache_read": 1000, "prompts": 2, "responses": 4, "tool_calls": 4, "peak_prompt": 300, "p90_prompt": 250},
         "b": {"cache_read": 9000, "prompts": 1, "responses": 2, "tool_calls": 4, "peak_prompt": 900, "p90_prompt": 800},
         "c": {"cache_read": 100, "prompts": 0, "responses": 1, "tool_calls": 1, "peak_prompt": 50, "p90_prompt": 50}}
    off, on = compare(e, rows, m, {}, {}, {"a": 2})
    assert off["cr/prompt_p50"] == 4750 and off["tools/resp"] == 1.33 and off["peak_p50"] == 600 and off["acted"] == "50%"
    assert on["cr/prompt_p50"] is None and on["acted"] == "0%"  # no human prompt: no per-prompt figure
