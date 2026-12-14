"""Background job queue and local-model lifecycle (DESIGN.md §7, Q33; sw-lbm.16).

Jobs come from client hooks (Claude Code SessionEnd, the OpenCode plugin) via `hx worker enqueue`
and are run by `hx worker run` (a detached loop started with `hx worker start`).

- Queue: SQLite at data/worker/queue.sqlite. Not the DuckDB ledger: DuckDB locks its file
  across processes, and hooks enqueue while the worker or `hx ingest` hold it.
- Local model (the text profile in config/llm.toml; Qwen4 since sw-0rao): a job with needs_local holds a GPU lease
  (hx.gpu) on it, which starts it when there's room, and waits otherwise. The worker stops it after 10 idle minutes,
  but only if the harness started it on demand (not `hx llm start`, not outside the harness).
- `hx delegate` jumps the queue: while another process leases the text model (or anything leases the whole card,
  as an hx art run does), the worker takes no local jobs.
"""

from __future__ import annotations

import json
import sqlite3
import time
from collections.abc import Callable
from datetime import datetime, timezone
from pathlib import Path

from hx import paths

IDLE_STOP_S = 600
IDLE_EXIT_S = 900   # the worker exits after this long with nothing to do; tick or a hook restarts it
POLL_S = 5
MAX_ATTEMPTS = 3

SCHEMA = """
CREATE TABLE IF NOT EXISTS job (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  payload TEXT NOT NULL DEFAULT '{}',
  needs_local INTEGER NOT NULL DEFAULT 0,
  priority INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending',   -- pending | running | waiting (for the GPU) | done | failed
  attempts INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  started_at TEXT,
  finished_at TEXT,
  result TEXT
);
CREATE INDEX IF NOT EXISTS job_next ON job (status, priority DESC, id);
"""


def state_dir() -> Path:
    d = paths.data_dir() / "worker"
    d.mkdir(parents=True, exist_ok=True)
    return d


def _now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


GPU_RETRY_S = 120             # a job waiting for the GPU is tried again this often (sw-nqkg)
GPU_WAIT_MAX_S = 24 * 3600    # ... and given up after waiting this long


def connect() -> sqlite3.Connection:
    con = sqlite3.connect(state_dir() / "queue.sqlite", timeout=10, isolation_level=None)
    con.row_factory = sqlite3.Row
    con.executescript(SCHEMA)
    try:  # added with sw-nqkg: when a job waiting for the GPU may be tried again
        con.execute("ALTER TABLE job ADD COLUMN not_before TEXT")
    except sqlite3.OperationalError:
        pass
    return con


def gpu_refusal(e: BaseException) -> bool:
    """The GPU broker said no for now (busy, leased, short of VRAM): wait, don't fail."""
    from hx import gpu
    text = str(e)
    return isinstance(e, gpu.Refused) or text.startswith("gpu:") or "gpu: " in text or "not enough free VRAM" in text


# ---------------- handlers ----------------

Handler = Callable[[dict], str]
HANDLERS: dict[str, tuple[Handler, bool]] = {}  # kind -> (fn(payload) -> result text, needs_local)


def handler(kind: str, needs_local: bool = False):
    def deco(fn: Handler) -> Handler:
        HANDLERS[kind] = (fn, needs_local)
        return fn
    return deco


@handler("ingest")
def _ingest(payload: dict) -> str:
    import argparse

    from hx.commands import ingest
    r = ingest.run(argparse.Namespace(rebuild=False))
    if r.exit_code:
        raise RuntimeError("; ".join(f"{c.name}: {c.detail}" for c in r.checks if c.status == "fail"))
    return ", ".join(f"{k} {v}" for k, v in r.data.items())[:500]


@handler("session_end")
def _session_end(payload: dict) -> str:
    """A client session finished: refresh the ledger. Per-session follow-ups (tagging, sw-lbm.17;
    mining, sw-lbm.18) register their own handlers and get enqueued from here."""
    out = _ingest(payload)
    for kind in FOLLOW_UPS:
        enqueue(kind, payload)
    return out


FOLLOW_UPS: list[str] = ["tag_session", "mine", "reflect"]  # job kinds enqueued after every session_end


@handler("mine")
def _mine(payload: dict) -> str:
    """Mine repeated commands into hx verb candidates (DESIGN.md §5); throttled inside mining.run."""
    from hx import ledger, mining
    con = ledger.read_only()
    try:
        out = mining.run(con)
    finally:
        con.close()
    return out.get("skipped") or f"{out['candidates']} candidates, filed {[f['issue'] for f in out['filed']]}"


@handler("reflect")
def _reflect(payload: dict) -> str:
    """Weekly reflection, proposals only (DESIGN.md §9); throttled inside reflection.run."""
    from hx import ledger, reflection
    con = ledger.read_only()
    try:
        out = reflection.run(con)
    finally:
        con.close()
    return out.get("skipped") or f"filed {[p['issue'] for p in out['proposals'] if p.get('issue')]}"


@handler("evaluate")
def _evaluate(payload: dict) -> str:
    """Scheduled experiment ratings (sw-vh75.4): the configured rater over sessions since the last run."""
    from hx import evaluate, ledger
    if payload.get("source") == "periodic" and not evaluate.due():
        return "not due"
    cfg = evaluate.settings()
    queued = "model" in payload  # an hx experiment evaluate the GPU turned away, queued to run when it frees
    since = datetime.fromisoformat(payload["since"]) if payload.get("since") else (None if queued else evaluate.scheduled_window())
    until = datetime.fromisoformat(payload["until"]) if payload.get("until") else None
    con = ledger.read_only()
    try:
        rows = evaluate.run(con, payload.get("model") or cfg["rating_model"], since, until,
                            int(payload.get("limit") or cfg["rating_limit"]),
                            fallback=None if queued else (cfg["rating_fallback"] or None))
    finally:
        con.close()
    gpu_failed = [x for x in rows if x["status"] == "failed" and "gpu:" in str(x.get("reason", ""))]
    if rows and len(gpu_failed) == len(rows):
        raise RuntimeError(f"gpu: every rating was turned away ({gpu_failed[0]['reason'][:200]})")
    if not queued:
        evaluate.mark_run()
    return f"{sum(1 for x in rows if x['status'] == 'rated')} rated, {sum(1 for x in rows if x['status'] == 'failed')} failed"


@handler("catalog_draft")
def _catalog_draft(payload: dict) -> str:
    """The local model drafts metadata for new or changed context-catalog entries (sw-vh75.3); queued by the
    post-commit hook. A person accepts drafts with hx context accept."""
    from hx import catalog, llm
    cat = catalog.build()
    todo = catalog.needs_draft(cat)[:int(payload.get("limit", 10))]
    ids = [e["id"] for e in cat["entries"] if e["kind"] != "gd-skill"]

    def call(prompt: str) -> str:
        reply = llm.call(None, [{"role": "user", "content": prompt}], purpose="hx worker catalog_draft",
                         max_tokens=600, temperature=0.0)
        if reply.error:
            raise RuntimeError(reply.error)
        return reply.text

    done = 0
    for e in todo:
        catalog.draft(e, ids, call)  # an error fails the job; the worker retries it
        done += 1
    return f"drafted {done}; {len(catalog.needs_draft(cat)) - done} left"


@handler("do_resume")
def _do_resume(payload: dict) -> str:
    """Continue an hx do run that stopped for the GPU (sw-nqkg)."""
    from hx import recipes
    run = recipes.load_run(payload["run"])
    ok, msg = recipes.execute(run, recipes.load()[run["recipe"]])
    if not ok:
        raise RuntimeError(msg)  # "gpu: ..." in it -> the job waits again
    return msg


@handler("tag_session")
def _tag_session(payload: dict) -> str:
    """Tag a finished session (DESIGN.md §3); session_end ran ingest first, so the raw copy exists.
    The delegate call starts or falls back from the local model by itself."""
    from hx import tagging
    sid = payload.get("session_id")
    if not sid:
        return "skipped: no session id"
    tp = payload.get("transcript_path")
    if tp and not Path(tp).exists() and tagging.find_raw(sid) is None:
        return "skipped: the session wrote no transcript"  # opened and closed empty; nothing to tag
    rows = tagging.tag_session(sid)
    return "; ".join(f"{r['role']} {r.get('kind')}/{r.get('outcome')} {r.get('problem') or ''}".strip()
                     for r in rows) or "already tagged"


# ---------------- periodic follow-ups ----------------

PERIODIC_S = 6 * 3600       # how often a tick may enqueue follow-ups
IDLE_TAG_S = 12 * 3600      # a session with no call for this long is treated as finished
TAG_PER_TICK = 5            # cap on tagging jobs per tick (each one is a model call)


def periodic(con=None, now: float | None = None, force: bool = False) -> list[int]:
    """Enqueue the session_end follow-ups on a clock as well, for sessions that never end (sw-55p).

    Throttled by a marker file, so the Stop hook can call it after every turn. mine and reflect throttle
    themselves; tagging takes untagged sessions idle for IDLE_TAG_S, never a live one. Returns job ids."""
    now = time.time() if now is None else now
    marker = state_dir() / "periodic.last"
    try:
        last = float(marker.read_text())
    except (OSError, ValueError):
        last = 0.0
    if not force and now - last < PERIODIC_S:
        return []
    marker.write_text(str(now))
    ids = [enqueue("mine", {"source": "periodic"}), enqueue("reflect", {"source": "periodic"})]
    try:
        from hx import evaluate
        if evaluate.due(now):
            ids.append(enqueue("evaluate", {"source": "periodic"}))
    except Exception:  # a broken experiments config must not stop the other follow-ups
        pass
    for sid in idle_untagged(con, now)[:TAG_PER_TICK]:
        ids.append(enqueue("tag_session", {"session_id": sid, "source": "periodic"}))
    return ids


def idle_untagged(con=None, now: float | None = None) -> list[str]:
    """Untagged sessions whose last call is at least IDLE_TAG_S old, most recent first."""
    from hx import ledger, tagging
    now = time.time() if now is None else now
    own = con is None
    con = con or ledger.read_only()
    try:
        last = dict(con.execute("SELECT session_id, epoch(max(ts)) FROM call GROUP BY 1").fetchall())
        untagged = set(tagging.untagged_sessions(con))
    finally:
        if own:
            con.close()
    queued = _queued_tag_ids()
    idle = [s for s in untagged if s in last and now - last[s] >= IDLE_TAG_S and s not in queued]
    return sorted(idle, key=lambda s: -last[s])


def _queued_tag_ids() -> set[str]:
    """Sessions with a tag job waiting, running, or failed for good (not retried every tick)."""
    con = connect()
    try:
        return {r[0] for r in con.execute("SELECT json_extract(payload, '$.session_id') FROM job "
                                          "WHERE kind = 'tag_session' AND status IN ('pending', 'running', 'failed')")}
    finally:
        con.close()


# ---------------- queue ----------------

def enqueue(kind: str, payload: dict | None = None, priority: int = 0) -> int:
    """Job id. A pending job of the same kind for the same session is reused (OpenCode fires per turn)."""
    needs_local = HANDLERS.get(kind, (None, False))[1]
    con = connect()
    try:
        sid = (payload or {}).get("session_id")
        if sid:
            dup = con.execute("SELECT id FROM job WHERE status = 'pending' AND kind = ? "
                              "AND json_extract(payload, '$.session_id') = ?", (kind, sid)).fetchone()
            if dup:
                return dup["id"]
        cur = con.execute("INSERT INTO job (kind, payload, needs_local, priority, created_at) VALUES (?, ?, ?, ?, ?)",
                          (kind, json.dumps(payload or {}), int(needs_local), priority, _now()))
        return cur.lastrowid
    finally:
        con.close()


def claim(con: sqlite3.Connection, allow_local: bool) -> sqlite3.Row | None:
    """Take the next pending job (atomic across processes)."""
    con.execute("BEGIN IMMEDIATE")
    try:
        row = con.execute(
            "SELECT * FROM job WHERE (status = 'pending' OR (status = 'waiting' AND coalesce(not_before, '') <= ?))"
            + ("" if allow_local else " AND needs_local = 0")
            + " ORDER BY priority DESC, id LIMIT 1", (_now(),)).fetchone()
        if row:
            con.execute("UPDATE job SET status = 'running', started_at = ?, attempts = attempts + 1 WHERE id = ?",
                        (_now(), row["id"]))
        con.execute("COMMIT")
        return row
    except Exception:
        con.execute("ROLLBACK")
        raise


def execute(con: sqlite3.Connection, row: sqlite3.Row) -> bool:
    fn = HANDLERS.get(row["kind"], (None, False))[0]
    try:
        if fn is None:
            raise KeyError(f"no handler for job kind {row['kind']!r}")
        result, status = fn(json.loads(row["payload"])), "done"
    except Exception as e:
        result = f"{type(e).__name__}: {e}"[:500]
        if fn is not None and gpu_refusal(e):
            # The GPU is busy or short: wait for it without using up an attempt (sw-nqkg).
            age = time.time() - datetime.fromisoformat(row["created_at"]).timestamp()
            if age < GPU_WAIT_MAX_S:
                retry = datetime.fromtimestamp(time.time() + GPU_RETRY_S, timezone.utc).isoformat(timespec="seconds")
                con.execute("UPDATE job SET status = 'waiting', attempts = attempts - 1, not_before = ?, result = ? "
                            "WHERE id = ?", (retry, "waiting for the GPU: " + result, row["id"]))
                return False
            result = f"gave up after waiting {age / 3600:.0f} h for the GPU: {result}"[:500]
            status = "failed"
        else:
            # row was read before claim() bumped attempts
            status = "failed" if fn is None or row["attempts"] + 1 >= MAX_ATTEMPTS else "pending"
    con.execute("UPDATE job SET status = ?, finished_at = ?, result = ? WHERE id = ?",
                (status, _now(), result, row["id"]))
    return status == "done"


def waiting(con: sqlite3.Connection) -> list[sqlite3.Row]:
    return con.execute("SELECT id, kind, not_before, result FROM job WHERE status = 'waiting' ORDER BY id").fetchall()


def counts(con: sqlite3.Connection) -> dict[str, int]:
    return {r["status"]: r["n"] for r in con.execute("SELECT status, count(*) AS n FROM job GROUP BY status")}


def recover(con: sqlite3.Connection) -> int:
    """Jobs left 'running' by a killed worker go back to pending."""
    return con.execute("UPDATE job SET status = 'pending' WHERE status = 'running'").rowcount


# ---------------- local model lifecycle ----------------

class Lifecycle:
    """Local jobs through the GPU broker (hx.gpu): a lease on the text profile while a local job runs (starting the
    server if needed, never stopping one that is leased, busy or not started by the harness), and an idle stop after
    IDLE_STOP_S for a server the harness started on demand (by this worker, hx delegate or hx.llm)."""

    def __init__(self, profile: str | None = None, broker=None, log=print):
        if broker is None:
            from hx import gpu
            broker = gpu.broker()
        self.broker, self.log = broker, log
        self.profile = broker.profile(profile).name
        self.lease = None

    def others_hold(self) -> str | None:
        """Who else leases the GPU (hx delegate jumps the queue; an hx art run holds the whole card), or None."""
        others = [le for le in self.broker.leases() if le.pid != self.broker.pid and (le.exclusive or le.profile == self.profile)]
        return ", ".join(le.who() for le in others) or None

    def ensure(self) -> str | None:
        """Take the lease (starting the model if needed). None when the model is up, else why it can't be."""
        from hx import gpu
        if self.lease:
            return None
        try:
            self.lease = self.broker.acquire(self.profile, "hx worker", may_stop=True, idle_stop=True)
        except gpu.Refused as e:
            return f"waiting: {e.reason}"
        return None

    def done(self) -> None:
        """A local job finished: release the lease (which restarts the idle clock)."""
        if self.lease:
            self.broker.release(self.lease)
            self.lease = None

    def maybe_stop(self, busy: bool = False) -> bool:
        if busy:
            return False
        return self.broker.stop_if_idle(self.profile, IDLE_STOP_S)

    def shutdown(self) -> None:
        """On worker exit: release, and stop the model if the harness started it on demand and nobody uses it."""
        self.done()
        self.broker.stop_if_idle(self.profile, 0)


def tick(con: sqlite3.Connection, life: Lifecycle, log=print) -> bool:
    """Run at most one job. True if one ran."""
    pending_local = con.execute("SELECT count(*) FROM job WHERE status = 'pending' AND needs_local = 1").fetchone()[0]
    allow_local = False
    if pending_local:
        holder = life.others_hold()
        why = f"waiting: the GPU is in use by {holder}" if holder else life.ensure()
        allow_local = why is None
        if why:
            log(f"local jobs waiting: {why}")
    row = claim(con, allow_local)
    if row is None or not row["needs_local"]:
        life.done()
    if row is None:
        life.maybe_stop()
        return False
    t0 = time.perf_counter()
    try:
        ok = execute(con, row)
    finally:
        if row["needs_local"]:
            life.done()
    log(f"job {row['id']} {row['kind']} {'ok' if ok else 'FAILED'} {time.perf_counter() - t0:.1f}s")
    return True


def loop(once: bool = False, log=print, idle_exit_s: float = IDLE_EXIT_S, clock=time.time, sleep=time.sleep,
         life: Lifecycle | None = None) -> None:
    """Run jobs until the queue has been empty for idle_exit_s (or once drained, with once); then stop
    what this worker started (local model, gateway) and return, so nothing is left running."""
    con = connect()
    n = recover(con)
    if n:
        log(f"recovered {n} interrupted job(s)")
    life = life or Lifecycle()
    (state_dir() / "worker.heartbeat").write_text(_now())
    idle_since = clock()
    try:
        while True:
            ran = tick(con, life, log)
            (state_dir() / "worker.heartbeat").write_text(_now())
            if ran:
                idle_since = clock()
                continue
            if once:
                return
            if waiting(con):  # jobs waiting for the GPU keep the worker up to try them when it frees
                idle_since = clock()
            if clock() - idle_since >= idle_exit_s and not life.others_hold():
                log(f"idle {idle_exit_s:.0f}s, exiting")
                return
            sleep(POLL_S)
    finally:
        _shutdown(life, log)
        con.close()


def _shutdown(life: Lifecycle, log) -> None:
    try:
        life.shutdown()
    except Exception as e:  # never keep the worker alive over a failed stop
        log(f"stopping the local model failed: {e}")
    try:
        from hx.gateway import process
        if process.STARTED_HERE:
            log(f"gateway: {process.stop()}")
    except Exception as e:
        log(f"stopping the gateway failed: {e}")


def start_background() -> None:
    """Start the background worker unless it runs already (what `hx worker start` does)."""
    from types import SimpleNamespace

    from hx.commands import worker as cmd
    cmd._start(SimpleNamespace())
