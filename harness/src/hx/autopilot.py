"""hx autopilot: headless Claude Code works the `bd ready` backlog, one bead at a time, inside the plan's limits.

Each bead runs as one `claude -p` session (auto permission mode) in its own worktree on branch
`autopilot/<bead>`. When Claude reports the bead done, the autopilot merges it through the merge gate in hx.repo
(main merged in, tests run on the result, then main fast-forwards and is pushed), and closes the bead. Partial work
stays on the branch for the next attempt; blocked beads are labelled for a person.

Limits: Claude Pro has a 5-hour and a weekly window, shared with the user's own sessions. Readings come from the
status line of interactive sessions (hx.quota) and from the rate-limit events every headless turn streams. A bead
starts only while the 5-hour window is under `five_hour_start_pct` and the weekly window is under a pace line that
spreads `weekly_max_pct` over the week; a running bead is ended (its work kept) when the 5-hour window passes
`five_hour_stop_pct`. Config: harness/config/autopilot.toml, re-read before every bead.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import tomllib
import uuid
from datetime import datetime
from pathlib import Path

from hx import background, clock, quota, repo
from hx.repo import ROOT, file_lock, git

CFG = ROOT / "harness" / "config" / "autopilot.toml"
STATE = ROOT / "harness" / "data" / "autopilot"
WEEK = 7 * 86400
RESULT = re.compile(r"^\s*\**RESULT:?\**:?\s*(done|verified|partial|blocked|escalate)\b[\s\-—–:]*(.*)$", re.I | re.M)
STOPPED, LIMITED, TIMED_OUT = "stopped", "limit", "timeout"
# The API could not be reached: claude exhausted its retries and answered with a synthetic, zero-usage message
# (2026-11-24: 14 beads were each charged two attempts and labelled autopilot-failed during one outage).
API_DOWN = "api_down"
API_DOWN_BACKOFF_S = 900
# main conflicted with the branch after the session: the next run is told to merge main and resolve it first
MERGE_CONFLICT = "merge_conflict"
# The CLI's sign-in expired (2026-11-30: 31 beads charged attempts with "Failed to authenticate"). Only the owner can
# sign in again (`claude`, then /login); the loop waits and resumes by itself once they have.
SIGNED_OUT = "signed_out"
_SIGNED_OUT = re.compile(r"Failed to authenticate|OAuth (session|token) (has )?expired|Please run /login|Invalid API key", re.I)


def cfg() -> dict:
    return tomllib.loads(CFG.read_text(encoding="utf-8"))


def now() -> datetime:
    return clock.now()  # AEST: nothing reads these times back, people read them


def _append(p: Path, text: str) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    with p.open("a", encoding="utf-8", newline="") as f:
        f.write(text)


def log(msg: str) -> None:
    _append(STATE / "autopilot.log", f"{clock.stamp(fmt='%Y-%m-%d %H:%M:%S')} {msg}\n")


def event(kind: str, **kw) -> None:
    _append(STATE / "events.jsonl", json.dumps({"ts": now().isoformat(timespec="seconds"), "kind": kind, **kw}) + "\n")


def events(n: int = 50) -> list[dict]:
    f = STATE / "events.jsonl"
    if not f.exists():
        return []
    out = []
    for line in f.read_text(encoding="utf-8").splitlines()[-n:]:
        try:
            out.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return out


# ---------------------------------------------------------------- plan limits

def readings() -> dict[str, quota.Snapshot]:
    """The newest reading of each window, from any source (status line, headless turns, probes)."""
    latest: dict[str, quota.Snapshot] = {}
    for s in quota.read_tail(quota.log_path()):
        if s.window in quota.WINDOWS and (s.window not in latest or s.ts >= latest[s.window].ts):
            latest[s.window] = s
    return latest


def weekly_cap(lim: dict, resets_at: float, t: float) -> float:
    """The most of the weekly window the autopilot may have used by time t: weekly_max spread over the week."""
    gone = min(1.0, max(0.0, 1 - (resets_at - t) / WEEK))
    return min(float(lim["weekly_max_pct"]), lim["weekly_max_pct"] * gone + lim["weekly_slack_pct"])


def weekly_unblock(lim: dict, pct: float, resets_at: float) -> float:
    """When the pace line rises above `pct` (the window's reset if pct is already at the weekly maximum)."""
    if pct >= lim["weekly_max_pct"]:
        return resets_at
    return resets_at - WEEK * (1 - (pct - lim["weekly_slack_pct"]) / lim["weekly_max_pct"])


def gate(c: dict, latest: dict[str, quota.Snapshot], t: float) -> tuple[str, str, float]:
    """("go" | "wait" | "probe", why, wait until). "probe": no reading recent enough to decide on."""
    lim = c["limits"]
    if any(w not in latest or t - latest[w].ts > lim["reading_max_age_s"] for w in quota.WINDOWS):
        return "probe", "no recent reading of the plan limits", t
    five, week = latest["five_hour"], latest["seven_day"]
    five_pct = 0.0 if t >= five.resets_at else five.used_pct  # a window that reset since the reading is empty
    week_pct = 0.0 if t >= week.resets_at else week.used_pct
    if five_pct >= lim["five_hour_start_pct"]:
        return "wait", f"5-hour window at {five_pct:.0f}% (starts below {lim['five_hour_start_pct']}%)", five.resets_at
    cap = weekly_cap(lim, week.resets_at, t)
    if week_pct >= cap:
        return ("wait", f"weekly window at {week_pct:.0f}%, pace allows {cap:.0f}% by now",
                weekly_unblock(lim, week_pct, week.resets_at))
    return "go", f"5-hour {five_pct:.0f}%, weekly {week_pct:.0f}% (pace cap {cap:.0f}%)", t


def snapshots_from(o: dict, t: float) -> list[quota.Snapshot]:
    """Readings in a stream-json `rate_limit_event` (utilization 0..1 per window)."""
    out = []
    for w, d in ((o.get("rate_limit_info") or {}).get("unifiedWindows") or {}).items():
        if w in quota.WINDOWS and d.get("utilization") is not None and d.get("resetsAt"):
            out.append(quota.Snapshot(ts=t, window=w, used_pct=round(float(d["utilization"]) * 100, 1),
                                      resets_at=float(d["resetsAt"]), session_id="autopilot"))
    return out


def limit_hit(o: dict) -> bool:
    """The API refused a call: a window is spent."""
    info = o.get("rate_limit_info") or {}
    return info.get("status") == "rejected" or any(
        (d or {}).get("status") == "rejected" for d in (info.get("unifiedWindows") or {}).values())


def record(snaps: list[quota.Snapshot]) -> None:
    if snaps:
        quota.record(snaps, quota.read_tail(quota.log_path()))


def claude_exe() -> str:
    exe = shutil.which("claude")
    if exe:
        return exe
    for p in (Path.home() / ".local" / "bin" / "claude.exe", Path.home() / ".local" / "bin" / "claude"):
        if p.exists():
            return str(p)
    raise FileNotFoundError("claude CLI not found on PATH")


# Variables that send headless claude to another endpoint, account or model
# (sw-zzcm). The owner's PowerShell profile points Claude Code at the local
# Bonsai server with these, so an autopilot started from PowerShell ran every
# probe and session on Bonsai: `--model haiku` resolved to the gguf and the
# plan limits could not be read. Autopilot always runs on the Claude plan.
_ROUTING = re.compile(r"^(ANTHROPIC_(BASE_URL|AUTH_TOKEN|API_KEY|MODEL|SMALL_FAST_MODEL|DEFAULT_\w*MODEL\w*|CUSTOM_HEADERS)"
                      r"|CLAUDE_CODE_(USE_BEDROCK|USE_VERTEX|USE_FOUNDRY|DISABLE_UNKNOWN_MODEL_WINDOW_ENFORCEMENT|MAX_OUTPUT_TOKENS))$")
_scrub_logged = False


def _env() -> dict:
    global _scrub_logged
    env = dict(os.environ, HX_AUTOPILOT="1", PYTHONUTF8="1")
    for k in ("HX_REPO_ROOT", "HX_SWARM", "HX_SWARM_ROLE", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT"):
        env.pop(k, None)
    dropped = sorted(k for k in env if _ROUTING.match(k.upper()))
    for k in dropped:
        env.pop(k)
    if dropped and not _scrub_logged:
        _scrub_logged = True
        log("ignoring endpoint and model overrides from the environment (claude runs on the Claude plan): "
            + ", ".join(dropped))
    return env


def _kw() -> dict:
    return {"creationflags": subprocess.CREATE_NO_WINDOW} if sys.platform == "win32" else {}


_probe_signed_out = False


def probe() -> list[quota.Snapshot]:
    """One-word haiku call, outside the repo (no project hooks), to read both windows."""
    try:
        r = subprocess.run([claude_exe(), "-p", "--model", "haiku", "--max-turns", "1", "--output-format",
                            "stream-json", "--verbose"], input="Reply with the single word ok.", cwd=tempfile.gettempdir(),
                           capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180, env=_env(),
                           **_kw())
    except (OSError, subprocess.SubprocessError) as e:
        log(f"probe failed: {e!r}")
        return []
    snaps, error = [], ""
    for line in r.stdout.splitlines():
        try:
            o = json.loads(line)
        except json.JSONDecodeError:
            continue
        if o.get("type") == "rate_limit_event":
            snaps += snapshots_from(o, time.time())
        elif o.get("type") == "result" and o.get("is_error"):
            error = str(o.get("result") or o.get("subtype") or "error")
    global _probe_signed_out
    _probe_signed_out = not snaps and bool(_SIGNED_OUT.search(error))
    if not snaps:  # say why, e.g. an expired sign-in, rather than only "no recent reading"
        log("probe got no plan limits: " + (error or (r.stderr or "").strip()[-200:] or f"exit {r.returncode}")[:300])
    record(snaps)
    return snaps


# ---------------------------------------------------------------- jobs

def job_path(bead: str) -> Path:
    return STATE / "jobs" / f"{bead}.json"


def load_job(bead: str) -> dict | None:
    p = job_path(bead)
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else None


def save_job(j: dict) -> None:
    p = job_path(j["bead"])
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(j, indent=1), encoding="utf-8", newline="")


def jobs() -> list[dict]:
    d = STATE / "jobs"
    return [json.loads(p.read_text(encoding="utf-8")) for p in sorted(d.glob("*.json"))] if d.exists() else []


def pick(c: dict, skip: set[str]) -> dict | None:
    """The next bead: the backlog rules (priority, bugs first, no epics, parents or design interviews), the
    autopilot's own exclusions (hx.repo.pick_ready)."""
    b = c["beads"]
    tried = {j["bead"] for j in jobs() if j.get("attempts", 0) >= b["max_attempts"]}
    busy: list[str] = []  # the swarm, whose workers this once avoided, is retired (sw-vh75.8)
    rules = {"workers": {"refill_exclude_labels": b["exclude_labels"], "refill_exclude_parents": b["exclude_parents"]}}
    ready = repo._bd_json("ready")
    only = set(b.get("include_labels") or [])
    if only:  # a focus: only beads carrying one of these labels
        ready = [x for x in ready if only & set(x.get("labels") or [])]
    return repo.pick_ready(ready, repo._bd_json("list", "--status=open,in_progress,blocked", "--limit", "0"),
                            busy, rules, skip | tried)


def pick_report(c: dict) -> dict:
    """Why `pick()` returns what it returns: the focus filter, the tried set, and a per-bead verdict for every
    ready bead carrying a focus label. Mirrors `pick()` and `repo.pick_ready.ok()` (busy is always empty here,
    so the path-overlap rule never fires). Diagnostic only — `hx autopilot why`."""
    b = c["beads"]
    include = set(b.get("include_labels") or [])
    exclude = set(b.get("exclude_labels") or [])
    bad_parents = set(b.get("exclude_parents") or [])
    max_attempts = b.get("max_attempts", 2)
    job_by_bead = {j["bead"]: j for j in jobs()}
    tried = {bid for bid, j in job_by_bead.items() if j.get("attempts", 0) >= max_attempts}

    ready = repo._bd_json("ready")
    open_beads = repo._bd_json("list", "--status=open,in_progress,blocked", "--limit", "0")
    parents = {x.get("parent") for x in open_beads if x.get("parent")}

    focused = [x for x in ready if include & set(x.get("labels") or [])] if include else list(ready)

    def verdict(x: dict) -> str | None:
        labels = set(x.get("labels") or [])
        if x.get("issue_type") == "epic":
            return "epic"
        if x["id"] in parents:
            return "parent of an open child"
        if x["id"] in tried:
            j = job_by_bead.get(x["id"], {})
            return f"tried (attempts={j.get('attempts')}, outcome={j.get('outcome')})"
        bad = labels & exclude
        if bad:
            return f"excluded label {sorted(bad)}"
        if x.get("parent") in bad_parents:
            return f"parent {x.get('parent')} excluded"
        if (x.get("title") or "").lower().startswith("design interview"):
            return "design interview"
        return None

    rows = []
    for x in sorted(focused, key=lambda z: (z.get("priority", 4), z.get("created_at", ""))):
        rows.append({"bead": x["id"], "priority": x.get("priority"), "labels": x.get("labels") or [],
                     "title": x.get("title", ""), "verdict": verdict(x)})
    picked = next((r["bead"] for r in rows if r["verdict"] is None), None)
    return {"ready": len(ready), "focus_labels": sorted(include), "exclude_labels": sorted(exclude),
            "max_attempts": max_attempts, "tried": len(tried), "focused": len(focused),
            "rows": rows, "picked": picked}


# ---------------------------------------------------------------- one bead

def tier(c: dict, b: dict, j: dict) -> str:
    """"large" (the planning model) for beads labelled large, with a long description, or escalated by an earlier
    attempt (the small model said so, or ran out of time); else "default"."""
    lg = c["claude"].get("large")
    if not lg:
        return "default"
    if j.get("tier") == "large" or set(b.get("labels") or []) & set(lg.get("labels", [])):
        return "large"
    return "large" if len(b.get("description") or "") >= lg.get("min_description_chars", 10**9) else "default"


def session_cfg(c: dict, t: str) -> dict:
    """The config with [claude] resolved for tier `t` ([claude.large] overrides model, effort, turns, timeout)."""
    cl = {k: v for k, v in c["claude"].items() if k != "large"}
    if t == "large":
        cl.update({k: v for k, v in c["claude"].get("large", {}).items() if k in ("model", "effort", "max_turns", "timeout_s")})
    return {**c, "claude": cl}


TIER_RULES = {
    "default": """- If after a first look the bead is too large or long-horizon to finish well in your turns (many files or
  systems, a design to work out, several dependent steps), stop before editing and reply `RESULT: escalate - <why>`;
  a planning model then takes it. Do not escalate work you can finish.""",
    "large": """- You were given this bead because it is large or long-horizon: plan before editing, and coordinate. Hand
  well-scoped, independent pieces to subagents (Agent tool, model "haiku") with exact files and done-criteria, then
  review their diffs and run the tests yourself. Keep the design decisions and the integration for yourself.""",
}


MERGE_FIRST = """
# First: main does not merge cleanly into this branch
The branch is {behind} commit(s) behind main and they conflict in: {files}.
Before anything else, run `git merge main` here and resolve every conflict. Main is the newer truth: keep its
changes and re-apply this bead's intent on top of them (read `git log -p main -- <file>` to see why main changed).
Do not reorder, rewrite or move the branch's own hunks to dodge the conflict, and do not drop main's changes.
`git add` the resolved files, commit the merge, run the tests for those files, then go on with the bead.
"""


def prompt_for(bead: str, show: str, branch: str, wt: Path, j: dict, c: dict, t: str = "default",
               clash: list[str] | None = None) -> str:
    first = ""
    if clash:
        behind = git("rev-list", "--count", "HEAD..main", cwd=wt).stdout.strip() or "?"
        first = MERGE_FIRST.format(behind=behind, files=", ".join(clash[:20]))
    earlier = ""
    if j.get("attempts"):
        earlier = (f"\n- This is attempt {j['attempts'] + 1}. The branch keeps the earlier attempts' commits "
                   f"(`git log main..HEAD`). Last outcome: {j.get('outcome', '?')}. {j.get('detail', '')}".rstrip())
    return f"""You are the hx autopilot: a headless Claude Code run with nobody watching. Nobody can answer a question,
so never ask one. Decide the way AGENTS.md §6 says, and record the decision in the bead notes.

# Your one task: {bead}
{show.strip()}
{first}
# Where you are
- Worktree {wt} on branch {branch}, cut from main. The bead is already claimed for you.{earlier}

# Rules for this run (they override AGENTS.md §2 and §6 where they differ)
- Work only on {bead}, only in this worktree. Do not claim, close or start any other bead, and do not touch the main
  checkout ({ROOT}).
- Commit on this branch with {bead} in every message. Never push, rebase, cherry-pick or switch branches. You may
  `git merge main` into this branch (and must, when told above that it conflicts); after you finish, the autopilot
  merges main in again, runs the tests, and fast-forwards main itself.
- Run the tests that cover your change before you finish: `harness/bin/hx godot check` then `harness/bin/hx godot test`
  for game code, `uv run --project harness pytest -q` for harness code.
- Never run `bd close`. Record decisions and anything left over with `bd update {bead} --append-notes "..."` (never
  --notes, which replaces the notes). File a new bead (`bd create`) for out-of-scope work instead of widening this one.
- If the bead's work is already on main (an earlier attempt or another bead did it), check that with the tests and
  finish with `RESULT: verified`: the autopilot closes the bead. Do not commit something just to have a commit.
- If the bead needs the user (a design decision the GDD and harness/DESIGN.md don't settle, an account, a login),
  append a note saying exactly what is needed and stop.
- You have about {c['claude']['max_turns']} turns. Commit each working step, so a run that is cut off keeps its work.
{TIER_RULES[t] if c["claude"].get("tiered") else ""}

# The last line of your final reply must be exactly one of
RESULT: done - <one sentence: what changed and which tests passed>
RESULT: verified - <one sentence: where on main the work already is (commit or file) and which tests passed>
RESULT: partial - <one sentence: what is left>
RESULT: blocked - <one sentence: what a person must do>""" + ("""
RESULT: escalate - <one sentence: why this needs the planning model>""" if t == "default" and c["claude"].get("tiered") else "") + "\n"


def claude_cmd(cl: dict, session_id: str | None = None) -> list[str]:
    if cl["permission_mode"] == "bypassPermissions":
        raise ValueError("autopilot never runs with bypassPermissions; use auto")
    effort = ["--effort", cl["effort"]] if cl.get("effort") else []
    sid = ["--session-id", session_id] if session_id else []
    return [claude_exe(), "-p", "--model", cl["model"], *effort, "--permission-mode", cl["permission_mode"],
            "--max-turns", str(cl["max_turns"]), *sid, "--output-format", "stream-json", "--verbose"]


def launch_cohorts(model: str | None = None) -> tuple[str | None, dict[str, str]]:
    """(session id, env) for the next headless session (sw-ydt3.4). The id is picked here, so its cohorts are
    rolled before the launch, including launch = "env" experiments (start-up settings such as the auto-compact
    window, which no hook can change later); the SessionStart hook then finds them assigned. A project
    settings.json `env` with the same variable would win over these, so `hx settings apply` must leave them
    unset while such an experiment runs. `model` is the launch model, for experiments limited to some models
    (autopilot-local enrols Haiku-tier sessions only). Any failure launches as before: no id, no extra env."""
    from hx import experiment as ex
    sid = str(uuid.uuid4())
    try:
        ex.assign(sid, "claude-code", launcher="autopilot", model=model)
        return sid, ex.launch_env(sid)
    except Exception as e:  # never let an experiment stop a run
        log(f"experiment cohorts not rolled before launch ({e}); launching without them")
        return None, {}


LOCAL_EXP = "autopilot-local"


def local_model_lease(sid: str | None, stop_flag) -> tuple[object | None, dict[str, str]]:
    """(GPU lease, env) when this session's autopilot-local cohort is `local` (sw-ydt3.9), else (None, {}).

    Only Haiku-tier sessions are enrolled (the experiment's `models`, sw-ydt3.10): the local model stands in for
    Haiku, never for the planning model of large beads.

    The session runs Claude Code against the local llama-server (Anthropic Messages API at /v1/messages). The lease
    is exclusive for the whole session: the server has one slot, so any other request would evict the session's
    cached prefix and cost a full re-read of up to `ctx` tokens at about 170 tokens/s. The broker restarts the server
    when it runs with a smaller context. While the GPU is taken (hx art, another lease) it retries every 30 s for
    `lease_wait_s`, then the session runs on Claude instead (logged as a `fallback` effect, not counted as acted)."""
    from hx import experiment as ex, gpu
    if not sid or ex.read_state(sid).get("cohorts", {}).get(LOCAL_EXP) != "local":
        return None, {}
    prm = ex.params(sid, LOCAL_EXP)
    ctx = int(prm.get("ctx", 100000))
    b = gpu.broker()
    deadline = time.time() + float(prm.get("lease_wait_s", 900))
    while True:
        try:
            le = b.acquire(prm.get("profile"), f"autopilot local session {sid[:8]}", exclusive=True, ctx=ctx,
                           idle_stop=True, restore=True)
            break
        except gpu.Refused as e:
            if time.time() >= deadline or stop_flag():
                log(f"local model not available ({e.reason}); this session runs on Claude")
                ex.log_effect(sid, LOCAL_EXP, "local", "fallback", detail=e.reason[:200])
                return None, {}
            time.sleep(30)
    log(f"session {sid[:8]} runs on the local model ({b.profile(le.profile).url}, ctx {ctx})")
    ex.log_effect(sid, LOCAL_EXP, "local", "local", value=ctx)
    # Claude Code assumes a 200k window for the model name it sends, so compaction is moved inside the server's ctx
    # (this wins over autopilot-compact's window); output is capped so a long reply cannot run past the context.
    return le, {"ANTHROPIC_BASE_URL": b.profile(le.profile).url, "ANTHROPIC_AUTH_TOKEN": "local",
                "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
                "CLAUDE_CODE_AUTO_COMPACT_WINDOW": str(prm.get("compact_window", int(ctx * 0.9))),
                "CLAUDE_CODE_MAX_OUTPUT_TOKENS": str(prm.get("max_output_tokens", 8192))}


def run_claude(c: dict, prompt: str, wt: Path, logf: Path, stop_flag) -> dict:
    """One headless session. Returns {"end": "exit"|stopped|limit|timeout, "rc", "result", "summary", "turns",
    "cost_usd", "session_id", "local"}. Rolls the session's cohorts before launch; a local-model cohort holds its
    GPU lease for the whole session."""
    sid, exp_env = launch_cohorts((c.get("claude") or {}).get("model"))
    lease, local_env = local_model_lease(sid, stop_flag)
    try:
        out = _run_session(c, prompt, wt, logf, stop_flag, sid, {**exp_env, **local_env})
    finally:
        if lease is not None:
            from hx import gpu
            gpu.broker().release(lease)
    out["local"] = lease is not None
    return out


def _run_session(c: dict, prompt: str, wt: Path, logf: Path, stop_flag, sid: str | None, exp_env: dict) -> dict:
    """The headless session itself. Records every rate-limit reading; ends the session when the 5-hour window
    passes the stop line."""
    cl, lim = c["claude"], c["limits"]
    cmd = claude_cmd(cl, sid)
    logf.parent.mkdir(parents=True, exist_ok=True)
    logf.with_suffix(".prompt.md").write_text(prompt, encoding="utf-8", newline="")
    out: dict = {"end": "exit", "rc": None, "result": None, "summary": "", "turns": None, "cost_usd": None,
                 "session_id": sid}
    over = threading.Event()
    p = subprocess.Popen(cmd, cwd=wt, env={**_env(), **exp_env}, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace", **_kw())

    def read() -> None:
        with logf.open("w", encoding="utf-8", newline="") as f:
            for line in p.stdout:
                f.write(line)
                f.flush()
                try:
                    o = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if o.get("type") == "system" and o.get("subtype") == "api_retry":
                    if o.get("attempt", 0) >= o.get("max_retries", 1 << 30):
                        out["api_down"] = True
                elif o.get("type") == "rate_limit_event":
                    snaps = snapshots_from(o, time.time())
                    record(snaps)
                    five = next((s for s in snaps if s.window == "five_hour"), None)
                    if limit_hit(o) or (five and five.used_pct >= lim["five_hour_stop_pct"]):
                        over.set()
                elif o.get("type") == "result":
                    text = str(o.get("result") or "")
                    m = None
                    for m in RESULT.finditer(text):
                        pass
                    out.update(result=m.group(1).lower() if m else None, summary=(m.group(2).strip() if m else text[-300:]),
                               turns=o.get("num_turns"), cost_usd=o.get("total_cost_usd"))
    reader = threading.Thread(target=read, daemon=True)
    reader.start()
    try:
        p.stdin.write(prompt)
        p.stdin.close()
    except OSError:
        pass
    deadline = time.time() + cl["timeout_s"]
    while p.poll() is None:
        end = STOPPED if stop_flag() else LIMITED if over.is_set() else TIMED_OUT if time.time() > deadline else None
        if end:
            out["end"] = end
            background.kill_tree(p.pid)
            break
        time.sleep(2)
    try:
        out["rc"] = p.wait(60)
    except subprocess.TimeoutExpired:
        out["rc"] = -9
    reader.join(30)
    if out["end"] == "exit" and out.pop("api_down", False) and not out["result"] and not out["cost_usd"]:
        out["end"] = API_DOWN
    out.pop("api_down", None)
    if out["end"] == "exit" and not out["result"] and not out["cost_usd"] and _SIGNED_OUT.search(out.get("summary") or ""):
        out["end"] = SIGNED_OUT
    return out


def save_wip(wt: Path, bead: str, why: str) -> bool:
    if not wt.exists() or not git("status", "--porcelain", cwd=wt).stdout.strip():
        return False
    git("add", "-A", cwd=wt)
    return not git("commit", "-q", "--no-verify", "-m", f"WIP({bead}): {why}", "-m",
                   "Saved by hx autopilot; the next attempt continues from here.", cwd=wt).returncode


def conflicts(wt: Path) -> list[str]:
    """Files where main does not merge cleanly into the worktree's branch (empty: it merges, or git can't tell).
    `git merge-tree --write-tree` touches neither the worktree nor the index."""
    r = git("merge-tree", "--write-tree", "--name-only", "--no-messages", "HEAD", "main", cwd=wt)
    if r.returncode != 1:
        return []
    return [ln.strip() for ln in r.stdout.splitlines()[1:] if ln.strip()]


def prepare_worktree(bead: str) -> tuple[Path, str, bool]:
    wt, branch = repo.WT_ROOT / f"ap-{bead}", f"autopilot/{bead}"
    with file_lock("git"):
        if git("rev-parse", "--verify", "-q", branch).returncode:
            if wt.exists():
                git("worktree", "remove", "--force", str(wt))
            r = git("worktree", "add", "-q", "-b", branch, str(wt), "main")
            continued = False
        else:
            r = subprocess.CompletedProcess([], 0, "", "")
            if not wt.exists():
                git("worktree", "prune")
                r = git("worktree", "add", "-q", str(wt), branch)
            continued = True
        if r.returncode:
            raise RuntimeError("worktree add failed: " + r.stderr[-300:])
    repo.fill_gitlinks(wt)
    if continued:
        save_wip(wt, bead, "uncommitted work from the previous attempt")
        # A resumed bead often waited on another bead to land (a dependency, or a blocked "needs X on main"):
        # bring main in so the session starts from it. A conflict is left for the session (and the merge gate).
        with file_lock("git"):
            if repo.merge_main(wt, branch).returncode:
                log(f"{bead}: main does not merge cleanly into {branch}; the session is told to merge it and resolve the conflicts")
    return wt, branch, continued


def _note(bead: str, text: str) -> None:
    repo._bd("update", bead, f"--append-notes=autopilot {clock.stamp()}: {text}")


def run_bead(c: dict, b: dict, stop_flag=lambda: False) -> dict:
    """Claim, run, then merge, return or label. Returns the job record."""
    bead = b["id"]
    j = load_job(bead) or {"bead": bead, "attempts": 0}
    if repo._bd("update", bead, "--claim").returncode:
        event("claim_failed", bead=bead)
        return {**j, "outcome": "claim_failed"}
    show = repo._bd("show", bead).stdout[-6000:]
    wt, branch, clash = Path(), "", []
    try:
        wt, branch, continued = prepare_worktree(bead)
        clash = conflicts(wt) if continued else []
    except RuntimeError as e:
        repo._bd("unclaim", bead)
        event("worktree_failed", bead=bead, error=str(e)[:300])
        return {**j, "outcome": "worktree_failed", "detail": str(e)[:300]}
    stamp = f"{now():%Y%m%d-%H%M%S}"
    j.update(branch=branch, worktree=str(wt), bead_text=show, started=now().isoformat(timespec="seconds"),
             status="running", title=b.get("title", ""))
    save_job(j)
    _state({"current": bead, "since": j["started"]})
    event("start", bead=bead, attempt=j["attempts"] + 1, continued=continued)
    t = tier(c, b, j)
    cs = session_cfg(c, t)
    cs["claude"]["tiered"] = "large" in c["claude"]
    j["tier"], j["model"] = t, cs["claude"]["model"]
    event("tier", bead=bead, tier=t, model=cs["claude"]["model"], effort=cs["claude"].get("effort"))
    t0 = time.time()
    res = run_claude(cs, prompt_for(bead, show, branch, wt, j, cs, t, clash), wt, STATE / "logs" / bead / f"{stamp}.jsonl", stop_flag)
    save_wip(wt, bead, f"autopilot session ended ({res['end']}, rc={res['rc']})")
    commits = int(git("rev-list", "--count", f"main..{branch}").stdout.strip() or 0)
    if res["result"] == "verified" and commits:
        res["result"] = "done"  # it said verified but left commits: those go through the gate like any done work
    if res["result"] is None and res["end"] == "exit" and commits:
        # a clean exit that forgot its RESULT line: gate the commits as partial work and leave the bead open for a
        # look, rather than losing them on the branch (sw-pd2l.11, sw-63wt.13 ran out their attempts as no_result)
        res["result"] = "partial"
        res["summary"] = f"no RESULT line; its {commits} commit(s) went through the gate as partial work. {res['summary'] or ''}".strip()
    if t == "default" and "large" in c["claude"] and (res["result"] == "escalate" or res["end"] == TIMED_OUT):
        j["tier"] = "large"  # the next attempt runs on the planning model
    # not the bead's fault (stop, plan limit) or a hand-up to the planning model: does not use up an attempt
    counts = res["end"] not in (STOPPED, LIMITED, API_DOWN, SIGNED_OUT) and res["result"] != "escalate"
    j.update(attempts=j["attempts"] + (1 if counts else 0), minutes=round((time.time() - t0) / 60),
             turns=res["turns"], cost_usd=res["cost_usd"], commits=commits, end=res["end"], status="idle")
    outcome = res["result"] or (res["end"] if res["end"] != "exit" else "no_result")
    detail = res["summary"]
    # Partial or blocked work is merged too when it passes the gate: it is usually finished except for a piece
    # that waits on another bead, and left on its branch it was lost (19 beads by 2026-11-23). The bead stays open.
    merged = False
    if res["result"] in ("done", "partial", "blocked") and res["end"] == "exit" and commits:
        try:
            names, push_err = repo.merge_branch(branch, wt, c["merge"]["test_timeout_s"], repo.PROTECTED)
            merged = True
            if push_err:
                detail += f" (push failed: {push_err})"
        except ValueError as e:
            outcome, detail = "merge_failed", str(e)[:1200]
            if "does not merge cleanly" in detail:
                outcome = MERGE_CONFLICT
                if not j.get("conflict_retry"):  # main moved under the session: the next run resolves it
                    j["conflict_retry"] = True
                    j["attempts"] -= 1 if counts else 0
    elif res["result"] == "done" and not commits:
        outcome, detail = "no_commits", "reported done but committed nothing"
    if res["result"] == "verified" and res["end"] == "exit":
        # already on main: before sw-zrnl these ran out their attempts as no_commits (10 beads by 2026-12-16)
        repo._bd("close", bead, f"--reason=already on main, verified by hx autopilot: {detail}"[:900])
        outcome, j["status"] = "verified", "merged"
    elif merged and res["result"] == "done":
        repo._bd("close", bead, f"--reason=merged to main by hx autopilot ({', '.join(names) or 'docs only'} green): {detail}"[:900])
        outcome, j["status"] = "merged", "merged"
    elif merged:
        # what is done is on main; what is left needs a look (often a follow-up bead the session filed)
        repo._bd("unclaim", bead)
        outcome = f"merged_{res['result']}"
        repo._bd("update", bead, "--add-label=" + ("autopilot-blocked" if res["result"] == "blocked" else "autopilot-partial"))
    else:
        repo._bd("unclaim", bead)
        if res["result"] == "escalate":
            outcome = "escalated"
        elif outcome == "blocked":
            repo._bd("update", bead, "--add-label=autopilot-blocked")
        elif j["attempts"] >= c["beads"]["max_attempts"]:
            repo._bd("update", bead, "--add-label=autopilot-failed")
            detail += f" (attempt {j['attempts']} of {c['beads']['max_attempts']}: labelled autopilot-failed)"
    j.update(outcome=outcome, detail=detail[:1200], finished=now().isoformat(timespec="seconds"))
    save_job(j)
    _note(bead, f"{outcome} after {j['minutes']} min, {j['turns'] or '?'} turns, {commits} commit(s) on {branch}. {detail}"[:1500])
    event("finish", bead=bead, outcome=outcome, minutes=j["minutes"], turns=j["turns"], commits=commits)
    _state({"current": None, "since": None})
    return j


# ---------------------------------------------------------------- the loop

def _state(update: dict) -> None:
    p = STATE / "state.json"
    s = json.loads(p.read_text(encoding="utf-8")) if p.exists() else {}
    s.update(update)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(s, indent=1), encoding="utf-8", newline="")


def stop_requested() -> bool:
    return (STATE / "STOP").exists()


def drain_requested() -> bool:
    """`stop --after-bead`: let the running bead finish, start no other."""
    return (STATE / "DRAIN").exists()


def _sleep_until(t: float) -> None:
    while time.time() < t and not stop_requested():
        time.sleep(min(5.0, max(0.1, t - time.time())))


def run_loop(once: bool = False, bead: str | None = None) -> list[dict]:
    """Work beads until stopped. `once`: one bead (or none) and return. `bead`: that bead, once."""
    STATE.mkdir(parents=True, exist_ok=True)
    done: list[dict] = []
    skip: set[str] = set()
    last_wait = ""
    log(f"autopilot started (pid {os.getpid()})")
    while not stop_requested() and not drain_requested():
        c = cfg()
        decision, why, until = gate(c, readings(), time.time())
        if decision == "probe":
            probe()
            decision, why, until = gate(c, readings(), time.time())
            if decision == "probe":
                log(f"could not read the plan limits: {why}; trying again in 10 min"
                    + (" (signed out: run `claude` and /login)" if _probe_signed_out else ""))
                if once:
                    break
                _sleep_until(time.time() + 600)
                continue
        if decision == "wait":
            if why != last_wait:
                event("wait", why=why, until=clock.local(until).isoformat(timespec="minutes"))
                log(f"waiting: {why}")
                last_wait = why
            if once:
                break
            _sleep_until(min(until, time.time() + 1800))  # re-check: the user's own use moves the readings too
            continue
        last_wait = ""
        b = {"id": bead, "title": ""} if bead else pick(c, skip)
        if not b:
            if once:
                break
            _sleep_until(time.time() + c["beads"]["idle_s"])
            continue
        j = run_bead(c, b, stop_requested)
        done.append(j)
        if j.get("outcome") in ("claim_failed", "worktree_failed"):
            skip.add(b["id"])
        if once or bead:
            break
        if j.get("outcome") == SIGNED_OUT:
            log(f"the claude CLI is signed out ({b['id']}): run `claude` and /login; trying again in "
                f"{API_DOWN_BACKOFF_S // 60} min")
            _sleep_until(time.time() + API_DOWN_BACKOFF_S)
        if j.get("outcome") == API_DOWN:  # don't churn through the queue while the API is unreachable
            log(f"the API could not be reached ({b['id']}); trying again in {API_DOWN_BACKOFF_S // 60} min")
            _sleep_until(time.time() + API_DOWN_BACKOFF_S)
    if drain_requested():
        (STATE / "DRAIN").unlink(missing_ok=True)
        log("autopilot drained: stopped after the bead")
    log("autopilot stopped")
    return done


# ---------------------------------------------------------------- lifecycle

def _alive(pid: int) -> bool:
    if sys.platform == "win32":
        r = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/NH"], capture_output=True, text=True)
        return str(pid) in r.stdout
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def pid() -> int | None:
    f = STATE / "autopilot.pid"
    if not f.exists():
        return None
    n = int(f.read_text().strip() or 0)
    return n if n and _alive(n) else None


def start() -> int:
    if (n := pid()):
        return n
    (STATE / "STOP").unlink(missing_ok=True)
    (STATE / "DRAIN").unlink(missing_ok=True)
    env = dict(os.environ, PYTHONPATH=str(ROOT / "harness" / "src"), PYTHONUTF8="1")
    proc = background.spawn([sys.executable, "-m", "hx.cli", "autopilot", "run"], ROOT / "harness", env,
                            STATE / "autopilot.out")
    STATE.mkdir(parents=True, exist_ok=True)
    (STATE / "autopilot.pid").write_text(str(proc.pid), encoding="utf-8")
    return proc.pid


def stop(wait_s: float = 120, after_bead: bool = False) -> dict:
    """Asks the loop to stop: a running session is ended, its work kept as a WIP commit, the bead unclaimed.
    `after_bead`: the running bead finishes first and no other starts; returns at once."""
    n = pid()
    STATE.mkdir(parents=True, exist_ok=True)
    if after_bead and n:
        (STATE / "DRAIN").write_text(now().isoformat(), encoding="utf-8")
        return {"was_running": True, "exited": False, "draining": True}
    (STATE / "STOP").write_text(now().isoformat(), encoding="utf-8")
    deadline = time.time() + wait_s
    while n and pid() == n and time.time() < deadline:
        time.sleep(2)
    return {"was_running": n is not None, "exited": pid() != n if n else True}


def status() -> dict:
    c = cfg()
    latest = readings()
    decision, why, until = gate(c, latest, time.time())
    s_file = STATE / "state.json"
    s = json.loads(s_file.read_text(encoding="utf-8")) if s_file.exists() else {}
    return {"pid": pid(), "current": s.get("current"), "since": s.get("since"), "gate": decision, "why": why,
            "readings": {w: {"pct": r.used_pct, "age_min": round((time.time() - r.ts) / 60),
                             "resets": clock.local(r.resets_at).isoformat(timespec="minutes")}
                         for w, r in latest.items()},
            "recent": [{k: j.get(k) for k in ("bead", "outcome", "attempts", "minutes", "turns", "finished")}
                       for j in sorted(jobs(), key=lambda j: j.get("finished") or "", reverse=True)[:8]]}
