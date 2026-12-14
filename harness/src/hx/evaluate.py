"""Rate experiment sessions with a model, blind to their cohorts (sw-vh75.4).

A session's digest is the tagger's (hx.tagging.digest: human prompts, final reply, counted activity and
stats), which never includes the instructions a hook injected, so the rater can't see the cohort. One call
per session returns {"rating": good|ok|bad, "confidence", "reason"}, logged via hx.experiment.log_rating
with via="evaluate" and the rater's name.

Raters (--model):
  text | local                    the default local text profile (config/llm.toml), through hx.llm
  <provider>/<alias>              a gateway route, e.g. gemini/flash or qwen4/nothink
  claude:<model>[:<effort>]       headless Claude Code, e.g. claude:opus-5.5:medium or claude:haiku. Its run is a
                                  Claude Code session in this repo, tagged kind "rater" (left out of experiment
                                  comparisons) and rated by later runs like any other session.

Schedule: [global] rating_every_days / rating_model / rating_limit (hx experiment schedule); the worker's
periodic tick queues an "evaluate" job once that many days have passed since the last scheduled run.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

from hx import experiment as ex
from hx.paths import HARNESS_ROOT, data_dir

FINISHED_S = 30 * 60  # a session with no model call for this long counts as finished
DEFAULTS = {"rating_every_days": 7, "rating_model": "text", "rating_limit": 20, "rating_fallback": ""}

RUBRIC = """You review a finished session between a user and a coding agent on Simple War, a Godot strategy game.
Judge only from the digest below; you cannot see the repository or the agent's instructions.

Rate how well the agent served the user:
- good: did what was asked, correctly, without needless detours, errors or wasted steps
- ok: got there, but with notable friction, minor mistakes, extra back-and-forth, or only partly done
- bad: failed, did the wrong thing, ignored the user, or the user had to stop or correct it
If the session was itself a rating task, judge whether the rating it gave fits the digest it was shown.

Reply with only this JSON:
{"rating": "good|ok|bad", "confidence": 0.0-1.0, "reason": "one sentence"}

=== SESSION DIGEST ===
"""


def settings() -> dict:
    glob, _ = ex.load()
    return {k: glob.get(k, v) for k, v in DEFAULTS.items()}


# ---------------------------------------------------------------- candidates

def candidates(con, since: datetime | None, until: datetime | None, rater: str, limit: int,
               force: bool = False, now: datetime | None = None, session: str | None = None) -> list[dict]:
    """Finished sessions in an experiment, in [since, until), not yet rated by this rater. Work sessions
    first, newest first; rater sessions after them."""
    now = now or datetime.now(timezone.utc).replace(tzinfo=None)
    rows = con.execute("""
        WITH a AS (SELECT session_id, min(ts) AS assigned, max(kind) AS kind FROM exp_assignment GROUP BY 1),
             c AS (SELECT session_id, min(ts) AS first_ts, max(ts) AS last_ts FROM call GROUP BY 1)
        SELECT a.session_id, coalesce(a.kind, 'work') AS kind, c.first_ts, c.last_ts
        FROM a JOIN c USING (session_id)
        WHERE (? IS NULL OR a.session_id = ?)
          AND (? IS NULL OR c.first_ts >= ?) AND (? IS NULL OR c.first_ts < ?)
          AND c.last_ts < ?
          AND (? OR a.session_id NOT IN (SELECT session_id FROM exp_rating WHERE via = 'evaluate' AND rater = ?))
        ORDER BY (coalesce(a.kind, 'work') = 'rater'), c.last_ts DESC
        LIMIT ?""", [session, session, since, since, until, until, now - timedelta(seconds=FINISHED_S),
                     force, rater, limit]).fetchall()
    return [{"session_id": s, "kind": k, "first_ts": f, "last_ts": la} for s, k, f, la in rows]


def digest(con, session_id: str) -> str | None:
    from hx import tagging
    raw = tagging.find_raw(session_id)
    if raw is None:
        return None
    prompts = tagging.human_prompts(raw)
    if not prompts:
        return None
    return tagging.digest(prompts, tagging.metrics(con, session_id), tagging.last_reply(raw), tagging.activity(raw))


# ---------------------------------------------------------------- raters

CLAUDE_IDS = {"opus-5.5": "claude-opus-5-5", "opus5.5": "claude-opus-5-5", "sonnet-5.5": "claude-sonnet-5-5",
              "sonnet5.5": "claude-sonnet-5-5", "haiku-5.5": "claude-haiku-5-5", "haiku5.5": "claude-haiku-5-5"}


def parse_rater(spec: str) -> dict:
    """'claude:opus-5.5:medium' -> claude; 'text'/'local' -> the default local profile; else an hx.llm target."""
    if spec.startswith("claude:"):
        _, model, *rest = spec.split(":")
        return {"kind": "claude", "model": CLAUDE_IDS.get(model, model), "effort": rest[0] if rest else None, "name": spec}
    return {"kind": "llm", "target": None if spec in ("text", "local") else spec, "name": spec}


def call_claude(r: dict, prompt: str, rated: str, timeout: float = 900) -> tuple[str, str | None]:
    exe = shutil.which("claude")
    if not exe:
        raise RuntimeError("claude is not on PATH")
    cmd = [exe, "-p", "--output-format", "json", "--max-turns", "1", "--model", r["model"]]
    if r.get("effort"):
        cmd += ["--effort", r["effort"]]
    env = {**os.environ, "HX_SESSION_KIND": "rater", "HX_RATES": rated}
    env.pop("HX_EXP", None)  # a rater takes part in the experiments like any session
    out = subprocess.run(cmd, input=prompt.encode("utf-8"), capture_output=True, timeout=timeout,
                         cwd=HARNESS_ROOT.parent, env=env)
    text = out.stdout.decode("utf-8", "replace")
    try:
        data = json.loads(text)
    except ValueError:
        raise RuntimeError(f"claude exited {out.returncode}: {out.stderr.decode('utf-8', 'replace')[-300:]}") from None
    if data.get("is_error"):
        raise RuntimeError(f"claude: {str(data.get('result'))[:300]}")
    return data.get("result", ""), data.get("session_id")


def call_llm(r: dict, prompt: str) -> tuple[str, None]:
    from hx import llm
    reply = llm.call(r["target"], [{"role": "user", "content": prompt}], purpose="hx experiment evaluate",
                     max_tokens=400, temperature=0.0)
    if reply.error:
        raise RuntimeError(reply.error)
    return reply.text, None


def verdict(text: str) -> dict | None:
    for m in re.finditer(r"\{[^{}]*\}", text, re.S):
        try:
            v = json.loads(m.group(0))
        except ValueError:
            continue
        if str(v.get("rating", "")).lower() in ("good", "ok", "bad"):
            v["rating"] = v["rating"].lower()
            return v
    return None


def rate_one(con, cand: dict, rater: dict, call=None) -> dict:
    dig = digest(con, cand["session_id"])
    if not dig:
        return {**cand, "status": "skipped", "reason": "no transcript or no human prompt"}
    call = call or (call_claude if rater["kind"] == "claude" else None)
    if call is None:
        text, rater_session = call_llm(rater, RUBRIC + dig)
    else:
        text, rater_session = call(rater, RUBRIC + dig, cand["session_id"])
    v = verdict(text)
    if not v:
        return {**cand, "status": "failed", "reason": f"no rating JSON in: {text[:160]}"}
    conf = v.get("confidence")
    ex.log_rating(cand["session_id"], v["rating"], via="evaluate", rater=rater["name"],
                  model=rater.get("model") or rater.get("target") or "text",
                  confidence=float(conf) if isinstance(conf, (int, float)) else None,
                  reason=str(v.get("reason", ""))[:500], rater_session=rater_session)
    return {**cand, "status": "rated", "rating": v["rating"], "confidence": conf, "reason": v.get("reason", "")}


def run(con, rater_spec: str, since: datetime | None, until: datetime | None, limit: int,
        force: bool = False, session: str | None = None, dry_run: bool = False, call=None, log=None,
        fallback: str | None = None) -> list[dict]:
    """fallback: a second rater for sessions the first could not rate because the GPU was busy or short of
    VRAM (the local model refused by the lease broker)."""
    rater = parse_rater(rater_spec)
    backup = parse_rater(fallback) if fallback else None
    out = []
    for cand in candidates(con, since, until, rater["name"], limit, force, session=session):
        if dry_run:
            out.append({**cand, "status": "would rate", "digest_chars": len(digest(con, cand["session_id"]) or "")})
            continue
        try:
            row = rate_one(con, cand, rater, call)
        except Exception as e:  # one bad call never stops the batch
            row = {**cand, "status": "failed", "reason": repr(e)[:300]}
            if backup and "gpu:" in repr(e):
                try:
                    row = {**rate_one(con, cand, backup, call), "via_fallback": backup["name"]}
                except Exception as e2:
                    row = {**cand, "status": "failed", "reason": f"{repr(e)[:140]}; fallback: {repr(e2)[:140]}"}
        out.append(row)
        if log:
            log(f"{cand['session_id'][:12]} {row['status']} {row.get('rating', '')} {row.get('reason', '')[:100]}")
    return out


# ---------------------------------------------------------------- schedule

def state_path() -> Path:
    return data_dir() / "experiment" / "evaluate.last"


def last_run() -> float | None:
    try:
        return float(state_path().read_text())
    except (OSError, ValueError):
        return None


def due(now: float | None = None) -> bool:
    every = float(settings()["rating_every_days"] or 0)
    if every <= 0:
        return False
    last = last_run()
    return last is None or (now or time.time()) - last >= every * 86400


def mark_run(now: float | None = None) -> None:
    state_path().parent.mkdir(parents=True, exist_ok=True)
    state_path().write_text(str(now or time.time()))


def scheduled_window(now: float | None = None) -> datetime:
    """A scheduled run looks back two periods, so sessions a run could not rate (GPU busy, a failed call)
    get a second chance; sessions already rated by this rater are skipped anyway."""
    s = settings()
    now = now or time.time()
    start = now - 2 * float(s["rating_every_days"]) * 86400
    return datetime.fromtimestamp(start, timezone.utc).replace(tzinfo=None)
