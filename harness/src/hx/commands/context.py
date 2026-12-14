"""hx context: agent instructions as context units (sw-vh75.2; harness/context/units/).

  hx context units                         every unit: order, fixed or its cohorts, size
  hx context build [--check]               write AGENTS.md, the default build (--check: exit 1 if stale)
  hx context show [--session S] [--units]  a session's build (its cohorts), or the default build
  hx context emit --part I/N [--event SessionStart|SubagentStart] [--client C]
                                           hook: read the hook's JSON on stdin, assign the session's cohorts,
                                           print part I of its build as additionalContext (nothing if there
                                           is no part I). A failure falls back to the default build.
  hx context sync [--hook]                 skill units from .agents/skills, AGENTS.md and catalog.json, all
                                           regenerated (--hook: the pre-commit hook; stages what it changed)
  hx context catalog [--check] [--kind K]  every context source: kind, size, experiment, how it loads, metadata
  hx context draft [--limit N] [--model M] the local model drafts metadata for new or changed entries
  hx context accept <id ...|all>           move drafts into catalog.json (commit it)
  hx context hooks [--check]               add the pre-/post-commit calls to this checkout's git hooks (idempotent;
                                           the hooks folder is per machine and bd may rewrite it, so rerun after bd)
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

from hx import context as cx
from hx import experiment as ex
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Context units: units | build | show | emit (hook) | sync | catalog | draft | accept"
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
    y = sub.add_parser("sync", help="regenerate skill units, AGENTS.md and catalog.json")
    y.add_argument("--hook", action="store_true", help="pre-commit: only when context files are staged; stage results")
    c = sub.add_parser("catalog", help="every context source")
    c.add_argument("--check", action="store_true", help="exit 1 when catalog.json is stale")
    c.add_argument("--kind", help="rule | skill-index | command | gd-skill | provider-file")
    d = sub.add_parser("draft", help="the local model drafts metadata for new or changed entries")
    d.add_argument("--limit", type=int, default=10)
    d.add_argument("--model", default=None, help="hx.llm target (default: the local text profile)")
    a = sub.add_parser("accept", help="move drafts into catalog.json")
    a.add_argument("ids", nargs="+", help="entry ids, or all")
    h = sub.add_parser("hooks", help="install the context git hooks in this checkout")
    h.add_argument("--check", action="store_true", help="only report whether they are installed")


def run(args) -> Result:
    return {"units": _units, "build": _build, "show": _show, "emit": _emit, "sync": _sync, "catalog": _catalog,
            "draft": _draft, "accept": _accept, "hooks": _hooks}[args.action](args)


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


# ---------------------------------------------------------------- catalog (sw-vh75.3)

def _staged() -> list[str]:
    import subprocess
    out = subprocess.run(["git", "diff", "--cached", "--name-only"], cwd=cx.AGENTS.parent, capture_output=True, text=True)
    return out.stdout.splitlines()


def _sync(args) -> Result:
    import subprocess
    from hx import catalog
    r = Result("context sync")
    if args.hook:
        r.exit_override = 0
        if not any(f.startswith(catalog.WATCHED) for f in _staged()):
            r.raw = ""
            return r
    changed = [str(p) for p in catalog.sync_skill_units()]
    text = cx.default_build()
    old = cx.AGENTS.read_text(encoding="utf-8") if cx.AGENTS.exists() else ""
    if old.replace("\r\n", "\n") != text:
        cx.AGENTS.write_text(text, encoding="utf-8", newline="\n")
        changed.append(str(cx.AGENTS))
    if catalog.write(catalog.build()):
        changed.append(str(catalog.CATALOG))
    if args.hook and changed:
        subprocess.run(["git", "add", "-A", "--", *changed], cwd=cx.AGENTS.parent, check=False)
        print(f"hx context sync: regenerated and staged {len(changed)} file(s)", file=sys.stderr)
    r.data["changed"] = [catalog._rel(Path(p)) for p in changed] or "nothing"
    return r


def _catalog(args) -> Result:
    from hx import catalog
    r = Result("context catalog")
    fresh = catalog.build()
    if args.check:
        ok = catalog.load_catalog().get("entries") == fresh["entries"]
        r.checks.append(Check("catalog.json", OK if ok else FAIL, "current" if ok else "stale: run hx context sync"))
        return r
    rows = []
    for e in fresh["entries"]:
        if args.kind and e["kind"] != args.kind:
            continue
        meta = e.get("meta") or {}
        d = catalog.read_draft(e["id"])
        state = ("accepted" + (" (stale)" if meta.get("stale") else "")) if meta else \
            ("draft" if d and d.get("for_sha") == e["sha"] else "-")
        rows.append({"id": e["id"], "kind": e["kind"], "chars": e["chars"], "experiment": e.get("experiment") or "",
                     "meta": state, "summary": (meta or d or {}).get("summary", "")[:60] if (meta or d) else ""})
    r.tables["entries"] = rows
    kinds = {}
    for e in fresh["entries"]:
        kinds[e["kind"]] = kinds.get(e["kind"], 0) + 1
    r.data["kinds"] = kinds
    r.data["need_drafts"] = len(catalog.needs_draft(fresh))
    return r


def _draft(args) -> Result:
    from hx import catalog, llm
    r = Result("context draft")
    cat = catalog.build()
    todo = catalog.needs_draft(cat)[:args.limit]
    ids = [e["id"] for e in cat["entries"] if e["kind"] != "gd-skill"]

    def call(prompt: str) -> str:
        reply = llm.call(args.model, [{"role": "user", "content": prompt}], purpose="hx context draft",
                         max_tokens=600, temperature=0.0)
        if reply.error:
            raise RuntimeError(reply.error)
        return reply.text

    rows = []
    for e in todo:
        try:
            d = catalog.draft(e, ids, call)
            rows.append({"id": e["id"], "status": "drafted", "category": d.get("category"),
                         "guardrail": d.get("guardrail"), "summary": str(d.get("summary"))[:70]})
        except Exception as ex_:  # keep going; the next run retries
            rows.append({"id": e["id"], "status": "failed", "summary": repr(ex_)[:90]})
            if "gpu:" in repr(ex_):
                break  # the GPU is not available: no point trying the rest now
    r.tables["drafts"] = rows
    if any("gpu:" in x["summary"] for x in rows if x["status"] == "failed") and not args.model:
        from hx import worker
        job = worker.enqueue("catalog_draft", {"limit": args.limit})
        worker.start_background()
        r.checks.append(Check("queued", OK, f"the GPU is busy: drafting is queued (job {job}) and runs when it frees "
                                            "(hx worker status)"))
    left = len(catalog.needs_draft(cat))
    r.checks.append(Check("draft", OK if all(x["status"] == "drafted" for x in rows) else WARN,
                          f"{sum(x['status'] == 'drafted' for x in rows)} drafted; {left} still need one; "
                          "review with hx context catalog, then hx context accept"))
    return r


def _accept(args) -> Result:
    from hx import catalog
    r = Result("context accept")
    done = catalog.accept(None if args.ids == ["all"] else args.ids)
    r.data["accepted"] = done or "nothing (no current draft for those ids)"
    r.checks.append(Check("catalog.json", OK, "updated; commit it"))
    return r


HOOK_LINES = {"pre-commit": 'bash "$(git rev-parse --show-toplevel)/harness/bin/context-pre-commit"  # hx context hooks',
              "post-commit": 'bash "$(git rev-parse --show-toplevel)/harness/bin/context-post-commit"  # hx context hooks'}


def hooks_dir() -> Path:
    import subprocess
    root = cx.AGENTS.parent
    out = subprocess.run(["git", "rev-parse", "--git-path", "hooks"], cwd=root, capture_output=True, text=True).stdout.strip()
    p = Path(out)
    return p if p.is_absolute() else root / p


def install_hooks(folder: Path, check: bool = False) -> dict[str, str]:
    """Append our call to each hook (creating it if missing), leaving the rest (e.g. bd's block) untouched."""
    out = {}
    for name, line in HOOK_LINES.items():
        f = folder / name
        text = f.read_text(encoding="utf-8") if f.exists() else ""
        if line in text:
            out[name] = "installed"
            continue
        if check:
            out[name] = "missing"
            continue
        if not text:
            text = "#!/usr/bin/env sh\n"
        # before a trailing `exit`, if the hook ends with one; else at the end
        lines = text.rstrip("\n").split("\n")
        at = len(lines) - 1 if lines and lines[-1].strip().startswith("exit") else len(lines)
        lines.insert(at, line)
        folder.mkdir(parents=True, exist_ok=True)
        f.write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        try:
            f.chmod(0o755)
        except OSError:
            pass
        out[name] = "added"
    return out


def _hooks(args) -> Result:
    r = Result("context hooks")
    folder = hooks_dir()
    out = install_hooks(folder, check=args.check)
    r.data["hooks_dir"] = str(folder)
    for name, state in out.items():
        r.checks.append(Check(name, FAIL if state == "missing" else OK, state))
    return r
