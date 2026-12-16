from datetime import datetime, timedelta, timezone

import pytest

from hx import evaluate as ev
from hx import experiment as ex
from hx import ledger
from hx.commands.ingest import _import_experiments


@pytest.fixture
def con(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.delenv("HX_SESSION_KIND", raising=False)
    c = ledger.connect(tmp_path / "l.duckdb")
    utcnow = datetime.now(timezone.utc).replace(tzinfo=None)  # the ledger stores naive UTC
    old = utcnow - timedelta(hours=5)
    for sid, kind in (("w1", None), ("r1", "rater"), ("live", None)):
        if kind:
            monkeypatch.setenv("HX_SESSION_KIND", kind)
        ex._append(ex.raw_dir() / "assignments.jsonl", {"ts": ex.now_iso(), "session_id": sid, "experiment": "rtk",
                                                         "cohort": "on", "reason": "rolled", "kind": kind or "work"})
        monkeypatch.delenv("HX_SESSION_KIND", raising=False)
        last = utcnow if sid == "live" else old
        c.execute("INSERT INTO call (call_id, session_id, ts) VALUES (?, ?, ?)", [sid + "c", sid, last])
    _import_experiments(c)
    return c


def test_candidates_finished_unrated_work_first(con):
    got = [c["session_id"] for c in ev.candidates(con, None, None, "claude:haiku", 10)]
    assert got == ["w1", "r1"]  # live is not finished; raters come last
    ex.log_rating("w1", "good", via="evaluate", rater="claude:haiku")
    _import_experiments(con)
    assert [c["session_id"] for c in ev.candidates(con, None, None, "claude:haiku", 10)] == ["r1"]
    assert [c["session_id"] for c in ev.candidates(con, None, None, "text", 10)] == ["w1", "r1"]  # another rater


def test_parse_rater_and_verdict():
    assert ev.parse_rater("claude:opus-5.5:medium") == {"kind": "claude", "model": "claude-opus-5-5",
                                                         "effort": "medium", "name": "claude:opus-5.5:medium"}
    assert ev.parse_rater("text")["target"] is None and ev.parse_rater("gemini/flash")["target"] == "gemini/flash"
    assert ev.verdict('noise {"rating": "OK", "confidence": 0.7, "reason": "x"} tail')["rating"] == "ok"
    assert ev.verdict('{"rating": "great"}') is None


def test_run_logs_ratings_and_falls_back_on_gpu(con, monkeypatch):
    monkeypatch.setattr(ev, "digest", lambda c, sid: f"digest of {sid}")

    def call(rater, prompt, rated):
        if rater["kind"] == "llm":
            raise RuntimeError("gpu: not enough free VRAM")
        return '{"rating": "bad", "confidence": 0.9, "reason": "r"}', "rater-session"

    monkeypatch.setattr(ev, "call_llm", lambda r, p: call(r, p, None))
    monkeypatch.setattr(ev, "call_claude", call)  # never the real CLI in tests
    assert [r["status"] for r in ev.run(con, "text", None, None, 5)] == ["failed", "failed"]  # no fallback
    rows = ev.run(con, "text", None, None, 5, fallback="claude:haiku")
    assert [r["status"] for r in rows] == ["rated", "rated"] and rows[0]["via_fallback"] == "claude:haiku"
    lines = (ex.raw_dir() / "ratings.jsonl").read_text().splitlines()
    assert len(lines) == 2 and '"rater_session": "rater-session"' in lines[0]


def test_schedule_due(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path))
    monkeypatch.setattr(ev, "settings", lambda: {**ev.DEFAULTS, "rating_every_days": 7})
    assert ev.due(1_000_000)
    ev.mark_run(1_000_000)
    assert not ev.due(1_000_000 + 6 * 86400) and ev.due(1_000_000 + 7 * 86400)
    monkeypatch.setattr(ev, "settings", lambda: {**ev.DEFAULTS, "rating_every_days": 0})
    assert not ev.due(10**10)
