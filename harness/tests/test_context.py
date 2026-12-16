import json
import sys
from types import SimpleNamespace

import pytest

from hx import context as cx
from hx import experiment as ex
from hx.commands import context as cmd


def unit(folder, uid, order, body, fixed=False, reason="", extra=""):
    fm = f'id = "{uid}"\norder = {order}\nfixed = {"true" if fixed else "false"}\n'
    if reason:
        fm += f'reason = "{reason}"\n'
    (folder / f"{uid}.md").write_text(f"+++\n{fm}{extra}+++\n{body}\n", encoding="utf-8")


@pytest.fixture
def units(tmp_path, monkeypatch):
    d = tmp_path / "units"
    d.mkdir()
    unit(d, "head", 0, "# Title", fixed=True, reason="guardrail")
    unit(d, "rules", 10, "## Rules\n- be kind")
    (d / "rules.alt.md").write_text("## Rules\n- be brief\n", encoding="utf-8")
    unit(d, "tools", 20, "## Tools\n- hx", extra="weights = { blank = 0 }\n")
    monkeypatch.setattr(cx, "UNITS", d)
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.delenv("HX_EXP", raising=False)
    c = tmp_path / "experiments.toml"
    c.write_text('[context]\nweights = { default = 50, alt = 50, blank = 5 }\n', encoding="utf-8")
    monkeypatch.setattr(ex, "CONFIG", c)
    monkeypatch.setattr(ex, "OVERRIDES", tmp_path / "o.toml")
    return d


def test_units_become_experiments(units):
    _, exps = ex.load()
    assert "ctx.head" not in exps  # fixed
    assert [c.id for c in exps["ctx.rules"].cohorts] == ["default", "alt", "blank"]
    assert exps["ctx.rules"].total == 105
    assert {c.id: c.weight for c in exps["ctx.tools"].cohorts} == {"default": 50, "blank": 0}  # no alt file


def test_fixed_needs_reason_and_ids_are_unique(tmp_path):
    unit(tmp_path, "a", 0, "x", fixed=True)
    with pytest.raises(ValueError, match="reason"):
        cx.load_units(tmp_path)


def test_compile_cohorts(units):
    us = cx.load_units()
    built = {u.id: (c, t) for u, c, t in cx.compile_units(us, {"ctx.rules": "alt", "ctx.tools": "blank"})}
    assert built["head"] == ("fixed", "# Title")
    assert built["rules"][1] == "## Rules\n- be brief" and built["tools"] == ("blank", "")
    assert cx.default_build(us).startswith("# Title\n\n<!-- Generated")


def test_parts_respect_the_budget_and_keep_every_line():
    texts = ["a" * 50, "b" * 60, "\n".join(["c" * 30] * 10)]
    ps = cx.parts(texts, budget=120)
    assert all(len(p) <= 120 for p in ps)
    joined = "\n".join(ps)
    assert joined.count("a") == 50 and joined.count("b") == 60 and joined.count("c") == 300


def test_command_unit(units):
    unit(units, "dyn", 30, "", extra=f'command = [{json.dumps(sys.executable)}, "-c", "print(\\"{{\\\\\\"x\\\\\\": {{\\\\\\"y\\\\\\": \\\\\\"hello\\\\\\"}}}}\\")"]\njson_path = "x.y"\n')
    us = cx.load_units()
    assert "hello" not in cx.default_build(us)  # never in AGENTS.md
    built = {u.id: t for u, _, t in cx.compile_units(us, {}, dynamic=True)}
    assert built["dyn"] == "hello"


def emit(capsys, monkeypatch, payload, part="1/3", event="SessionStart"):
    monkeypatch.setattr("sys.stdin", SimpleNamespace(buffer=SimpleNamespace(read=lambda: json.dumps(payload).encode())))
    r = cmd._emit(SimpleNamespace(part=part, event=event, client="claude-code"))
    return json.loads(r.raw)["hookSpecificOutput"]["additionalContext"] if r.raw else ""


def test_emit_session_parts_and_subagents(units, capsys, monkeypatch):
    monkeypatch.setenv("HX_EXP", "*=default")
    text = emit(capsys, monkeypatch, {"session_id": "s1"})
    assert "part 1 of 1" in text and "- be kind" in text and "## Tools" in text
    assert emit(capsys, monkeypatch, {"session_id": "s1"}, part="2/3") == ""
    assert emit(capsys, monkeypatch, {"session_id": "s1", "agent_type": "Explore"}, event="SubagentStart") == ""
    assert "- be kind" in emit(capsys, monkeypatch, {"session_id": "s1", "agent_type": "general-purpose"}, event="SubagentStart")


def test_emit_falls_back_to_the_default_build(units, capsys, monkeypatch):
    def boom(*a, **k):
        raise RuntimeError("no")
    monkeypatch.setattr(ex, "assign", boom)
    assert "- be kind" in emit(capsys, monkeypatch, {"session_id": "s2"})
    assert "no" in (ex.raw_dir() / "errors.jsonl").read_text()


def test_agents_md_is_current():
    assert (cx.AGENTS.read_text(encoding="utf-8").replace("\r\n", "\n") == cx.default_build()), \
        "AGENTS.md is stale: run hx context build"
