"""hx context: agent instructions as context units (sw-vh75.2; harness/context/units/).

  hx context units                         every unit: order, fixed or its cohorts, size
  hx context build [--check]               write AGENTS.md, the default build (--check: exit 1 if stale)
  hx context show [--session S] [--units]  a session's build (its cohorts), or the default build
  hx context emit --part I/N [--event SessionStart|SubagentStart] [--client C]
                                           hook: read the hook's JSON on stdin, assign the session's cohorts,
                                           print part I of its build as additionalContext (nothing if there
                                           is no part I). A failure falls back to the default build.
"""

from __future__ import annotations

import json
import sys

from hx import context as cx
from hx import experiment as ex
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Context units: units | build [--check] | show [--session S] | emit --part I/N (hook)"
SKIP_SUBAGENTS = ("Explore", "Plan")  # built-in types that never loaded CLAUDE.md / AGENTS.md


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    sub.add_parser("units", help="every unit, its cohorts and size")
    b = sub.add_parser("build", help="write AGENTS.md (the default build)")
    b.add_argument("--check", action="store_true", help="only check that AGENTS.md is current")
    s = sub.add_parser("show", help="a session's build, or the default")
    s.add_argument("--session")
    s.add_argument("--units", action="store_true", help="list units and cohorts only, not the text")
    e = sub.add_parser("emit", help="hook: part I of N of this session's build")
    e.add_argument("--part", required=True, help="I/N, e.g. 1/4")
    e.add_argument("--event", default="SessionStart", choices=["SessionStart", "SubagentStart"])
    e.add_argument("--client", default="claude-code")


def run(args) -> Result:
    return {"units": _units, "build": _build, "show": _show, "emit": _emit}[args.action](args)


def _units(args) -> Result:
    r = Result("context units")
    _, exps = ex.load()
    rows = []
    for u in cx.load_units():
        e = exps.get(u.experiment)
        cohorts = "fixed: " + u.reason if u.fixed else ", ".join(
            f"{c.id} {e.share(c.id):.0%}" for c in e.cohorts) if e else "?"
        rows.append({"unit": u.id, "order": int(u.order), "chars": len(u.body),
                     "alt": "yes" if u.alt is not None else "", "cohorts": cohorts})
    r.tables["units"] = rows
    total = sum(x["chars"] for x in rows)
    r.data["default_build_chars"] = total
    r.data["hook_parts_needed"] = len(cx.parts([u.body for u in cx.load_units()]))
    return r


def _build(args) -> Result:
    r = Result("context build")
    text = cx.default_build()
    current = cx.AGENTS.read_text(encoding="utf-8") if cx.AGENTS.exists() else ""
    if args.check:
        ok = current.replace("\r\n", "\n") == text
        r.checks.append(Check("AGENTS.md", OK if ok else FAIL,
                              "current" if ok else "stale: run hx context build (units changed)"))
        return r
    cx.AGENTS.write_text(text, encoding="utf-8", newline="\n")
    r.checks.append(Check("AGENTS.md", OK, f"written, {len(text):,} characters"))
    return r


def _show(args) -> Result:
    r = Result("context show")
    units = cx.load_units()
    cohorts = ex.read_state(args.session).get("cohorts") if args.session else None
    if args.session and not cohorts:
        r.checks.append(Check("session", WARN, "no cohorts assigned to this session; showing the default build"))
    built = cx.compile_units(units, cohorts, dynamic=bool(args.session))
    r.tables["units"] = [{"unit": u.id, "cohort": c, "chars": len(t)} for u, c, t in built]
    texts = [t for _, _, t in built if t]
    r.data["chars"] = sum(len(t) for t in texts)
    r.data["hook_parts"] = len(cx.parts(texts))
    if not args.units:
        r.raw = "\n\n".join(texts) + "\n"
    return r


def session_parts(session_id: str | None, client: str, dynamic: bool = True) -> list[str]:
    """The session's build in hook-sized parts. The N part hooks run at once: the first to get the lock
    builds (running command units such as bd prime once) and caches it for a minute; the rest reuse it."""
    import time
    units = cx.load_units()
    if not session_id:
        return cx.parts([t for _, _, t in cx.compile_units(units, None, dynamic) if t])
    cache = ex.state_path(session_id).with_suffix(f".build{'' if dynamic else '-sub'}.json")
    with ex._Lock(cache.with_suffix(".lock"), stale_s=90):
        try:
            if time.time() - cache.stat().st_mtime < 60:
                return json.loads(cache.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            pass
        cohorts = ex.assign(session_id, client)
        chunks = cx.parts([t for _, _, t in cx.compile_units(units, cohorts, dynamic) if t])
        cache.write_text(json.dumps(chunks), encoding="utf-8")
        return chunks


def _emit(args) -> Result:
    r = Result("context emit")
    r.exit_override = 0  # a hook never fails the session
    i, n = (int(x) for x in args.part.split("/"))
    try:
        hook = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace") or "{}")
    except ValueError:
        hook = {}
    if args.event == "SubagentStart" and hook.get("agent_type") in SKIP_SUBAGENTS:
        r.raw = ""
        return r
    sid = hook.get("session_id")
    try:
        chunks = session_parts(sid, args.client, dynamic=args.event == "SessionStart")
    except Exception as e:  # fall back to the default build rather than an empty session
        _log_error(sid, repr(e))
        chunks = cx.parts([t for _, _, t in cx.compile_units(cx.load_units()) if t])
    if len(chunks) > n and i == n:  # more parts than hooks: the last hook carries the rest, persisted if over
        chunks = chunks[:n - 1] + ["\n\n".join(chunks[n - 1:])]
        _log_error(sid, f"build needs {len(chunks)} parts but only {n} hooks are wired")
    if i > len(chunks):
        r.raw = ""
        return r
    text = cx.header(i, min(len(chunks), n)) + chunks[i - 1]
    r.raw = json.dumps({"hookSpecificOutput": {"hookEventName": args.event, "additionalContext": text}},
                       ensure_ascii=False)
    return r


def _log_error(session_id, error: str) -> None:
    ex._append(ex.raw_dir() / "errors.jsonl", {"ts": ex.now_iso(), "session_id": session_id,
                                                "where": "context emit", "error": error})
