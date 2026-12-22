import json

import pytest
from conftest import harness_server

from hx import worker


class Clock:
    t = 1000.0

    def __call__(self):
        return self.t


@pytest.fixture(autouse=True)
def tmp_data(tmp_path, monkeypatch):
    monkeypatch.setenv("HX_DATA_DIR", str(tmp_path))
    ran = []
    monkeypatch.setitem(worker.HANDLERS, "cheap", (lambda p: ran.append(("cheap", p)) or "ok", False))
    monkeypatch.setitem(worker.HANDLERS, "gpu", (lambda p: ran.append(("gpu", p)) or "ok", True))
    monkeypatch.setitem(worker.HANDLERS, "boom", (lambda p: 1 / 0, False))
    return ran


def test_priority_then_fifo_and_retry_then_fail(tmp_data, fake_gpu):
    a = worker.enqueue("cheap", {"n": 1})
    worker.enqueue("cheap", {"n": 2}, priority=5)
    worker.enqueue("boom")
    con = worker.connect()
    life = worker.Lifecycle(broker=fake_gpu[0])
    while worker.tick(con, life, log=lambda m: None):
        pass
    assert [p["n"] for _, p in tmp_data] == [2, 1] and a == 1
    row = con.execute("SELECT status, attempts, result FROM job WHERE kind = 'boom'").fetchone()
    assert (row["status"], row["attempts"]) == ("failed", worker.MAX_ATTEMPTS) and "ZeroDivision" in row["result"]


def test_unknown_kind_fails_once(fake_gpu):
    worker.enqueue("nope")
    con = worker.connect()
    worker.tick(con, worker.Lifecycle(broker=fake_gpu[0]), log=lambda m: None)
    assert worker.counts(con) == {"failed": 1}


def test_local_job_waits_for_vram_then_starts(tmp_data, fake_gpu):
    b, be = fake_gpu
    be.extra = 4000  # something else holds the card
    worker.enqueue("gpu")
    con = worker.connect()
    msgs = []
    life = worker.Lifecycle(broker=b)
    assert not worker.tick(con, life, log=msgs.append) and be.log == []
    assert "not enough free VRAM" in msgs[0]
    be.extra = 0
    assert worker.tick(con, life, log=lambda m: None) and be.log == ["start"] and tmp_data == [("gpu", {})]
    assert b.leases() == [], "the lease ends with the job"


def test_idle_stop_only_if_the_harness_started_it_on_demand(fake_gpu):
    b, be = fake_gpu
    clock = Clock()
    b.clock = clock
    life = worker.Lifecycle(broker=b)
    assert life.ensure() is None and be.log == ["start"]
    life.done()
    clock.t += worker.IDLE_STOP_S - 1
    assert not life.maybe_stop()
    clock.t += 2
    assert life.maybe_stop() and be.log == ["start", "stop"]
    harness_server(b, idle_stop=False, last_used=1.0)  # hx llm start: kept up
    clock.t += 10_000
    assert not life.maybe_stop() and be.up["text"]


def test_another_process_lease_holds_local_jobs(tmp_data, fake_gpu):
    from conftest import fake_profiles

    from hx import gpu
    b, be = fake_gpu
    worker.enqueue("gpu")
    other = gpu.Broker(backend=be, profiles=fake_profiles(), log=lambda m: None, pid=2000)
    held = other.acquire("text", "hx delegate")
    con = worker.connect()
    msgs = []
    assert not worker.tick(con, worker.Lifecycle(broker=b), log=msgs.append)
    assert "hx delegate" in msgs[0], "the log says who holds it"
    other.release(held)
    assert worker.tick(con, worker.Lifecycle(broker=b), log=lambda m: None)


def test_recover_running_jobs():
    worker.enqueue("cheap")
    con = worker.connect()
    worker.claim(con, allow_local=False)
    assert worker.recover(con) == 1 and worker.counts(con) == {"pending": 1}


def test_pending_job_per_session_is_deduped():
    a = worker.enqueue("cheap", {"session_id": "s1"})
    assert worker.enqueue("cheap", {"session_id": "s1"}) == a
    assert worker.enqueue("cheap", {"session_id": "s2"}) != a


def test_model_started_by_delegate_is_idled_from_its_last_use(fake_gpu):
    b, be = fake_gpu
    clock = Clock()
    b.clock = clock
    life = worker.Lifecycle(broker=b)
    clock.t += 5000  # worker has been up a long time before anything is started
    harness_server(b, idle_stop=True, last_used=clock.t)  # hx delegate started it just now
    assert not life.maybe_stop() and be.log == []
    clock.t += worker.IDLE_STOP_S + 1
    assert life.maybe_stop() and be.log == ["stop"]


def _ledger_with(tmp_path, last_call: dict):
    """A ledger whose sessions had their last call at the given UTC datetimes."""
    from hx import ledger
    con = ledger.connect(tmp_path / "l.duckdb")
    for sid, ts in last_call.items():
        ledger.upsert(con, "session", [{"session_id": sid, "client": "claude-code"}])
        ledger.upsert(con, "call", [{"call_id": f"c{sid}", "session_id": sid, "ts": ts, "client": "claude-code"}])
    return con


def test_periodic_tags_idle_sessions_only_and_is_throttled(tmp_path):
    from datetime import datetime, timezone
    utc = lambda h: datetime(2026, 11, 17, h)  # the ledger stores naive UTC
    now = datetime(2026, 11, 17, 23, tzinfo=timezone.utc).timestamp()
    con = _ledger_with(tmp_path, {"old": utc(1), "older": utc(0), "live": utc(22)})
    ids = worker.periodic(con, now)
    q = worker.connect()
    jobs = [(r["kind"], json.loads(r["payload"]).get("session_id")) for r in
            q.execute("SELECT kind, payload FROM job WHERE id IN (%s) ORDER BY id" % ",".join(map(str, ids)))]
    assert jobs == [("mine", None), ("reflect", None), ("evaluate", None), ("tag_session", "old"), ("tag_session", "older")]
    assert worker.periodic(con, now + 60) == [], "throttled for PERIODIC_S"
    # A session already queued (or failed for good) is not picked again.
    assert worker.idle_untagged(con, now) == []


def test_tag_job_skips_a_session_that_wrote_no_transcript(tmp_path):
    out = worker.HANDLERS["tag_session"][0]({"session_id": "ghost", "transcript_path": str(tmp_path / "ghost.jsonl")})
    assert out.startswith("skipped")


def test_worker_exits_when_idle_and_stops_what_it_started(monkeypatch, fake_gpu):
    from hx.gateway import process
    b, be = fake_gpu
    clock = Clock()
    life = worker.Lifecycle(broker=b)
    assert life.ensure() is None and be.up["text"]  # the worker started the model
    stopped = []
    monkeypatch.setattr(process, "STARTED_HERE", True)
    monkeypatch.setattr(process, "stop", lambda: stopped.append(1) or "stopped")

    def sleep(s):
        clock.t += s
    worker.loop(log=lambda m: None, idle_exit_s=60, clock=clock, sleep=sleep, life=life)
    assert clock.t - 1000.0 >= 60, "it waited out the idle time, then returned"
    assert not be.up["text"] and be.log == ["start", "stop"] and stopped == [1]
    assert b.record(b.profiles["text"]) is None and b.leases() == []


def test_worker_leaves_a_model_it_did_not_start(monkeypatch, fake_gpu):
    from hx.gateway import process
    b, be = fake_gpu
    be.up["text"] = True  # running, no record: outside the harness
    monkeypatch.setattr(process, "STARTED_HERE", False)
    monkeypatch.setattr(process, "stop", lambda: pytest.fail("gateway was not ours"))
    worker.loop(once=True, log=lambda m: None, life=worker.Lifecycle(broker=b))
    assert be.up["text"] and be.log == []


# ---------------------------------------------------------------- waiting for the GPU (sw-nqkg)

def test_a_job_the_gpu_turns_away_waits_without_using_attempts(monkeypatch):
    from hx import gpu
    calls = []

    def busy(payload):
        calls.append(1)
        if len(calls) < 4:
            raise gpu.Refused("vram", "not enough free VRAM for text: 9000 MiB free, needs 10297")
        return "ran"

    monkeypatch.setitem(worker.HANDLERS, "needs_gpu", (busy, False))
    jid = worker.enqueue("needs_gpu")
    con = worker.connect()
    for _ in range(3):  # turned away three times: more than MAX_ATTEMPTS, yet still waiting
        row = worker.claim(con, allow_local=True)
        assert row is not None and not worker.execute(con, row)
        r = con.execute("SELECT status, attempts, not_before, result FROM job WHERE id = ?", (jid,)).fetchone()
        assert r["status"] == "waiting" and r["attempts"] == 0 and r["result"].startswith("waiting for the GPU")
        assert worker.claim(con, allow_local=True) is None  # not before its retry time
        con.execute("UPDATE job SET not_before = '2000-01-01' WHERE id = ?", (jid,))
    assert [w["id"] for w in worker.waiting(con)] == [jid]
    assert worker.execute(con, worker.claim(con, allow_local=True))
    assert con.execute("SELECT status FROM job WHERE id = ?", (jid,)).fetchone()[0] == "done"


def test_waiting_gives_up_after_a_day(monkeypatch):
    monkeypatch.setitem(worker.HANDLERS, "needs_gpu", (lambda p: (_ for _ in ()).throw(RuntimeError("gpu: busy")), False))
    jid = worker.enqueue("needs_gpu")
    con = worker.connect()
    con.execute("UPDATE job SET created_at = '2000-01-01T00:00:00+00:00' WHERE id = ?", (jid,))
    worker.execute(con, worker.claim(con, allow_local=True))
    r = con.execute("SELECT status, result FROM job WHERE id = ?", (jid,)).fetchone()
    assert r["status"] == "failed" and "gave up after waiting" in r["result"]
