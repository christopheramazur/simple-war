"""hx experiment: weighted cohort experiments (sw-vh75.1; designs in config/experiments.toml).

  hx experiment list                          experiments, cohorts, weights and shares, sessions so far
  hx experiment show <id>                     one experiment's effective settings and where each came from
  hx experiment assign [--session S] [--client C] [--hook]
                                              this session's cohorts (rolls what is missing; --hook reads the
                                              session id from a client hook's JSON on stdin and prints nothing)
  hx experiment set <id|global> [--weight COHORT=N ...] [--status running|paused|concluded]
                                [--default C] [--force C | --unforce] [--clear]
                                              change an experiment or every experiment (experiments.overrides.toml)
  hx experiment report [<id>] [--since 30d]   cohorts compared on session metrics, tags and ratings
  hx experiment evaluate [--since 7d | --from D [--to D]] [--model M] [--limit N] [--session S] [--force] [--dry-run]
                                              a model rates finished sessions, blind to cohorts (hx/evaluate.py):
                                              M = text (local, default) | provider/alias | claude:<model>[:<effort>]
  hx experiment schedule [off|daily|weekly|<N>d] [--model M] [--limit N]
                                              how often the worker runs evaluate on its own (no argument: show)
  hx experiment rate <good|ok|bad> [note ...] [--session S]
                                              your own rating (default: the most recent session)

HX_EXP="rtk=off" forces cohorts for one session ("*=default" serves every default). Forced, paused and
not-enrolled sessions are logged but only rolled sessions are compared.
"""

from __future__ import annotations

import json
import re
import statistics
import sys
from datetime import datetime, timedelta

from hx import experiment as ex
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Weighted cohort experiments: list | show | assign | set | report | evaluate | schedule | rate"


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    sub.add_parser("list", help="experiments, cohorts, weights and shares")
    s = sub.add_parser("show", help="one experiment's effective settings")
    s.add_argument("id")
    a = sub.add_parser("assign", help="this session's cohorts (idempotent)")
    a.add_argument("--session")
    a.add_argument("--client", default=None, help="claude-code | opencode | codex | cursor | ...")
    a.add_argument("--hook", action="store_true", help="read session_id from hook JSON on stdin; print nothing")
    a.add_argument("--quiet", action="store_true")
    t = sub.add_parser("set", help="change an experiment (or 'global') in experiments.overrides.toml")
    t.add_argument("id", help="experiment id, or 'global'")
    t.add_argument("--weight", action="append", default=[], metavar="COHORT=N")
    t.add_argument("--status", choices=ex.STATUSES)
    t.add_argument("--default")
    g = t.add_mutually_exclusive_group()
    g.add_argument("--force", metavar="COHORT", help="serve this cohort to every session")
    g.add_argument("--unforce", action="store_true")
    t.add_argument("--clear", action="store_true", help="drop every override of this target first")
    r = sub.add_parser("report", help="compare cohorts")
    r.add_argument("id", nargs="?")
    r.add_argument("--since", default="30d", help="30d | 7d | 24h | all | YYYY-MM-DD")
    v = sub.add_parser("evaluate", help="a model rates finished sessions (blind to cohorts)")
    v.add_argument("--since", default=None, help="7d | 24h | all | YYYY-MM-DD (default: 7d)")
    v.add_argument("--from", dest="from_", default=None, help="YYYY-MM-DD, start of a date range")
    v.add_argument("--to", default=None, help="YYYY-MM-DD, end of the range (exclusive)")
    v.add_argument("--model", default=None, help="text (local) | provider/alias | claude:<model>[:<effort>]")
    v.add_argument("--limit", type=int, default=None)
    v.add_argument("--session", help="rate this session only")
    v.add_argument("--force", action="store_true", help="rate again sessions this rater already rated")
    v.add_argument("--dry-run", action="store_true", help="list what would be rated; call no model")
    sc = sub.add_parser("schedule", help="how often the worker runs evaluate")
    sc.add_argument("every", nargs="?", help="off | daily | weekly | <N>d")
    sc.add_argument("--model")
    sc.add_argument("--limit", type=int)
    sc.add_argument("--fallback", help="rater to use when the local model can't get the GPU (e.g. gemini/flash); 'none' clears")
    rt = sub.add_parser("rate", help="your own rating of a session")
    rt.add_argument("rating", nargs="?", choices=["good", "ok", "bad"])
    rt.add_argument("note", nargs="*")
    rt.add_argument("--session")
    rt.add_argument("--hook", action="store_true",
                    help="UserPromptSubmit hook: a 'rate: good|ok|bad [note]' prompt is logged and blocked")


def run(args) -> Result:
    return {"list": _list, "show": _show, "assign": _assign, "set": _set, "report": _report,
            "evaluate": _evaluate, "schedule": _schedule, "rate": _rate}[args.action](args)


# ---------------------------------------------------------------- list / show

def _counts() -> dict[tuple[str, str], int]:
    out: dict[tuple[str, str], int] = {}
    f = ex.raw_dir() / "assignments.jsonl"
    for line in f.read_text(encoding="utf-8").splitlines() if f.exists() else []:
        try:
            x = json.loads(line)
        except ValueError:
            continue
        if x.get("reason") == ex.ROLLED:
            k = (x["experiment"], x["cohort"])
            out[k] = out.get(k, 0) + 1
    return out


def _list(args) -> Result:
    r = Result("experiment list")
    glob, exps = ex.load()
    counts = _counts()
    r.data["global_status"] = glob["status"]
    rows = []
    for e in exps.values():
        for c in e.cohorts:
            rows.append({"experiment": e.id, "status": e.status if not e.force else f"forced:{e.force}",
                         "cohort": c.id + (" *" if c.id == e.default else ""), "weight": c.weight,
                         "share": f"{e.share(c.id):.0%}", "sessions": counts.get((e.id, c.id), 0)})
    r.tables["cohorts"] = rows
    if glob["status"] == "paused":
        r.checks.append(Check("global", WARN, "every experiment is paused (hx experiment set global --status running)"))
    r.checks.append(Check("experiments", OK, f"{len(exps)} defined; * marks the default cohort"))
    return r


def _show(args) -> Result:
    r = Result(f"experiment show {args.id}")
    glob, exps = ex.load()
    e = exps.get(args.id)
    if not e:
        r.checks.append(Check("experiment", FAIL, f"no experiment {args.id!r} ({', '.join(exps) or 'none defined'})"))
        return r
    r.data.update({"description": e.description, "varies": e.varies, "status": e.status, "force": e.force,
                   "default": e.default, "clients": e.clients or "all", "metric": e.metric or "general",
                   "design": e.sha(), "total_weight": e.total, "overridden": sorted(e.sources) or "nothing",
                   "global_status": glob["status"]})
    r.tables["cohorts"] = [{"cohort": c.id, "weight": c.weight, "share": f"{e.share(c.id):.1%}",
                            **{k: v for k, v in c.extra.items()}} for c in e.cohorts]
    return r


# ---------------------------------------------------------------- assign

def _assign(args) -> Result:
    r = Result("experiment assign")
    sid, client = args.session, args.client
    if args.hook:
        try:
            hook = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace") or "{}")
        except ValueError:
            hook = {}
        sid = sid or hook.get("session_id") or hook.get("conversation_id") or hook.get("sessionID")
    if not sid:
        r.checks.append(Check("session", FAIL, "no session id (--session, or --hook with session_id on stdin)"))
        return r
    try:
        cohorts = ex.assign(sid, client)
    except Exception as e:  # a hook must never break the session
        r.checks.append(Check("assign", WARN if args.hook else FAIL, repr(e)))
        if args.hook:
            r.exit_override = 0
        return r
    if args.hook or args.quiet:
        r.raw = ""
        return r
    r.data.update({"session": sid, "cohorts": cohorts})
    return r


# ---------------------------------------------------------------- set

def _parse_weights(items: list[str]) -> dict[str, float]:
    out = {}
    for it in items:
        k, _, v = it.partition("=")
        if not k or not v:
            raise ValueError(f"--weight takes COHORT=N, got {it!r}")
        out[k] = float(v)
    return out


def _set(args) -> Result:
    r = Result(f"experiment set {args.id}")
    glob, exps = ex.load()
    if args.id != "global" and args.id not in exps:
        r.checks.append(Check("experiment", FAIL, f"no experiment {args.id!r} ({', '.join(exps)})"))
        return r
    changes: dict = {}
    try:
        if args.weight:
            if args.id == "global":
                raise ValueError("weights belong to an experiment, not global")
            changes["weights"] = _parse_weights(args.weight)
    except ValueError as e:
        r.checks.append(Check("weights", FAIL, str(e)))
        return r
    if args.status:
        changes["status"] = args.status
    if args.default:
        changes["default"] = args.default
    if args.force:
        changes["force"] = args.force
    if args.unforce:
        changes["force"] = None
    if not changes and not args.clear:
        r.checks.append(Check("set", FAIL, "nothing to change (--weight, --status, --default, --force, --unforce, --clear)"))
        return r
    before = ex.OVERRIDES.read_text(encoding="utf-8") if ex.OVERRIDES.exists() else None
    ex.set_override(args.id, changes, clear=args.clear)
    try:
        glob, exps = ex.load()  # validate the result; undo on error
    except ValueError as e:
        if before is None:
            ex.OVERRIDES.unlink(missing_ok=True)
        else:
            ex.OVERRIDES.write_text(before, encoding="utf-8")
        r.checks.append(Check("set", FAIL, f"not saved: {e}"))
        return r
    if args.id == "global":
        r.data["global"] = glob
    else:
        e = exps[args.id]
        r.data.update({"status": e.status, "force": e.force, "default": e.default, "design": e.sha()})
        r.tables["cohorts"] = [{"cohort": c.id, "weight": c.weight, "share": f"{e.share(c.id):.1%}"} for c in e.cohorts]
    r.checks.append(Check("saved", OK, f"{ex.OVERRIDES.name}; applies to sessions that start from now (commit it to share)"))
    return r


# ---------------------------------------------------------------- report

def _since(s: str) -> datetime | None:
    if s == "all":
        return None
    if s[-1:] in "dh" and s[:-1].isdigit():
        return datetime.now() - timedelta(**{"days" if s[-1] == "d" else "hours": int(s[:-1])})
    return datetime.fromisoformat(s)


def members(con, e: ex.Experiment, since: datetime | None) -> list[tuple[str, str, str]]:
    """(session_id, cohort, design) of rolled sessions, plus the legacy log this experiment continues."""
    rows = con.execute("""SELECT session_id, cohort, design FROM exp_assignment
                          WHERE experiment = ? AND reason = 'rolled' AND coalesce(kind, 'work') <> 'rater'
                            AND (? IS NULL OR ts >= ?)""",
                       [e.id, since, since]).fetchall()
    seen = {s for s, _, _ in rows}
    if e.legacy and e.legacy.get("event"):
        names = e.legacy.get("cohorts", {})
        for sid, val in con.execute("""SELECT session_id, value FROM event WHERE kind = ?
                                       AND detail IS DISTINCT FROM 'forced' AND (? IS NULL OR ts >= ?)""",
                                    [e.legacy["event"], since, since]).fetchall():
            cohort = names.get(str(int(val)))
            if cohort and sid not in seen:
                rows.append((sid, cohort, "legacy"))
    return rows


def session_metrics(con, ids: list[str]) -> dict[str, dict]:
    if not ids:
        return {}
    vals = ",".join("(?)" for _ in ids)
    q = f"""
    WITH s(session_id) AS (VALUES {vals}),
    k AS (SELECT session_id, input_tokens + cache_read_tokens + cache_write_5m_tokens + cache_write_1h_tokens prompt,
                 output_tokens, cache_read_tokens, est_usd
          FROM call WHERE source IS DISTINCT FROM 'gateway-dup'),
    c AS (SELECT session_id, sum(prompt) tin, sum(output_tokens) tout, sum(est_usd) usd, sum(cache_read_tokens) cr,
                 count(*) responses, max(prompt) peak, quantile_cont(prompt, 0.9) p90
          FROM k GROUP BY 1),
    t AS (SELECT u.session_id, count(*) calls,
                 count(*) FILTER (WHERE r.is_error OR r.denied IS NOT NULL) errs,
                 count(*) FILTER (WHERE u.tool = 'Bash') bash_calls,
                 coalesce(sum(r.result_chars) FILTER (WHERE u.tool = 'Bash'), 0) / 4 bash_tokens
          FROM tool_use u LEFT JOIN tool_result r USING (tool_use_id) GROUP BY 1),
    ev AS (SELECT session_id, count(*) FILTER (WHERE kind = 'interrupt') interrupts,
                  count(*) FILTER (WHERE kind = 'prompt') prompts FROM event GROUP BY 1)
    SELECT s.session_id, c.tin, c.tout, c.usd, t.calls, t.errs, t.bash_calls, t.bash_tokens, ev.interrupts, ev.prompts,
           c.cr, c.responses, c.peak, c.p90
    FROM s LEFT JOIN c USING (session_id) LEFT JOIN t USING (session_id) LEFT JOIN ev USING (session_id)"""
    cols = ["tokens_in", "tokens_out", "usd", "tool_calls", "tool_errors", "bash_calls", "bash_tokens", "interrupts", "prompts",
            "cache_read", "responses", "peak_prompt", "p90_prompt"]
    return {row[0]: dict(zip(cols, row[1:])) for row in con.execute(q, ids).fetchall()}


def effects(con, experiment: str, ids: list[str]) -> dict[str, int]:
    """Effects a hook of `experiment` applied, per session (event exp_effect, detail '<experiment>:<cohort>:<effect>').
    A `fallback` (the effect could not be applied, e.g. no GPU for a local-model session) does not count."""
    if not ids:
        return {}
    return dict(con.execute(f"""SELECT session_id, count(*) FROM event WHERE kind = 'exp_effect'
                               AND starts_with(detail, ?) AND split_part(detail, ':', 3) NOT LIKE 'fallback%'
                               AND session_id IN ({",".join("?" for _ in ids)})
                               GROUP BY 1""", [experiment + ":", *ids]).fetchall())


def _per_prompt(x: dict):
    """Cache reads per human prompt: what one request costs in re-read context (sw-ydt3.1)."""
    return (x.get("cache_read") or 0) / x["prompts"] if x.get("prompts") else None


def _tags() -> dict[str, dict]:
    from hx import tagging
    out = {}
    for row in tagging.read_rows():
        if row.get("role", "tagger") != "audit":
            out[row["session_id"]] = row
    return out


def _ratings(con, ids: list[str]) -> dict[str, dict[str, str]]:
    """Latest rating per session, kept apart by who gave it: 'human' or 'model'."""
    out: dict[str, dict[str, str]] = {}
    for sid, rating, via in con.execute("SELECT session_id, rating, via FROM exp_rating ORDER BY ts").fetchall():
        out.setdefault(sid, {})["model" if via == "evaluate" else "human"] = rating
    return out


def _med(xs):
    xs = [x for x in xs if x is not None]
    return round(statistics.median(xs)) if xs else None


def _pct(n, d):
    return f"{100 * n / d:.0f}%" if d else "-"


def compare(e: ex.Experiment, rows: list[tuple[str, str, str]], m: dict, tags: dict, ratings: dict,
            fx: dict[str, int] | None = None) -> list[dict]:
    fx = fx or {}
    out = []
    for c in e.cohorts:
        ids = [s for s, coh, _ in rows if coh == c.id]
        ms = [m.get(s, {}) for s in ids]
        tg = [tags[s] for s in ids if s in tags]
        hum = [ratings[s]["human"] for s in ids if "human" in ratings.get(s, {})]
        mod = [ratings[s]["model"] for s in ids if "model" in ratings.get(s, {})]
        calls = sum(x.get("tool_calls") or 0 for x in ms)
        row = {"cohort": c.id + (" *" if c.id == e.default else ""), "sessions": len(ids),
               "tokens_in_p50": _med(x.get("tokens_in") for x in ms), "tokens_out_p50": _med(x.get("tokens_out") for x in ms),
               "usd_mean": round(statistics.mean([x.get("usd") or 0 for x in ms]), 3) if ms else None,
               "tool_err": _pct(sum(x.get("tool_errors") or 0 for x in ms), calls),
               "interrupted": _pct(sum(1 for x in ms if x.get("interrupts")), len(ms)),
               "completed": _pct(sum(1 for t in tg if t.get("outcome") == "completed"), len(tg)),
               "friction": round(statistics.mean([t["friction"]["score"] for t in tg if isinstance(t.get("friction"), dict)]), 3) if tg else None,
               "rated": f"{len(hum)}/{len(mod)}",
               "good_h/m": f"{_pct(hum.count('good'), len(hum))}/{_pct(mod.count('good'), len(mod))}",
               "cr/prompt_p50": _med(_per_prompt(x) for x in ms)}
        if e.metric == "bash_tokens":
            bc = sum(x.get("bash_calls") or 0 for x in ms)
            row["bash_tok/call"] = round(sum(x.get("bash_tokens") or 0 for x in ms) / bc, 1) if bc else None
        if e.metric == "cache_reads":  # sw-ydt3.1: medians over sessions, so one huge session cannot carry a cohort
            resp = sum(x.get("responses") or 0 for x in ms)
            row["p90_prompt_p50"] = _med(x.get("p90_prompt") for x in ms)
            row["peak_p50"] = _med(x.get("peak_prompt") for x in ms)
            row["tools/resp"] = round(calls / resp, 2) if resp else None
            row["acted"] = _pct(sum(1 for s in ids if fx.get(s)), len(ids))
        out.append(row)
    return out


def _report(args) -> Result:
    from hx import ledger
    r = Result("experiment report")
    glob, exps = ex.load()
    targets = [exps[args.id]] if args.id in exps else list(exps.values()) if not args.id else []
    if not targets:
        r.checks.append(Check("experiment", FAIL, f"no experiment {args.id!r}"))
        return r
    since = _since(args.since)
    con = ledger.read_only()
    try:
        tags = _tags()
        for e in targets:
            rows = members(con, e, since)
            m = session_metrics(con, [s for s, _, _ in rows])
            ratings = _ratings(con, [s for s, _, _ in rows])
            fx = effects(con, e.id, [s for s, _, _ in rows]) if e.metric == "cache_reads" else {}
            r.tables[e.id] = compare(e, rows, m, tags, ratings, fx)
            low = min((sum(1 for _, coh, _ in rows if coh == c.id) for c in e.cohorts if c.weight > 0), default=0)
            need = glob["min_sessions"]
            status = OK if low >= need else WARN
            detail = (f"comparable: every cohort has >= {need} sessions" if low >= need
                      else f"collecting: smallest cohort has {low} of {need} sessions")
            designs = sorted({d for _, _, d in rows})
            if len(designs) > 1:
                detail += f"; {len(designs)} designs pooled ({', '.join(designs)})"
            r.checks.append(Check(e.id, status, detail))
    finally:
        con.close()
    r.data["since"] = args.since
    r.data["columns"] = ("* = default cohort; rated = human/model; good_h/m = good share by humans/models; "
                         "cr/prompt_p50 = median cache reads per human prompt; cache_reads experiments add the median "
                         "session p90 and peak prompt, tool calls per model response and the share of sessions the "
                         "experiment's hook acted in")
    return r


# ---------------------------------------------------------------- evaluate / schedule / rate

def _evaluate(args) -> Result:
    from hx import evaluate, ledger
    r = Result("experiment evaluate")
    cfg = evaluate.settings()
    rater = args.model or cfg["rating_model"]
    limit = args.limit or int(cfg["rating_limit"])
    if args.from_:
        since, until = datetime.fromisoformat(args.from_), datetime.fromisoformat(args.to) if args.to else None
    else:
        since, until = _since(args.since or "7d"), None
    con = ledger.read_only()
    try:
        rows = evaluate.run(con, rater, since, until, limit, force=args.force, session=args.session,
                            dry_run=args.dry_run, log=lambda m: print(m, file=sys.stderr),
                            fallback=None if args.model else (cfg["rating_fallback"] or None))
    finally:
        con.close()
    r.data.update({"rater": rater, "window": f"{since or 'all'} .. {until or 'now'}"})
    r.tables["sessions"] = [{"session": x["session_id"][:14], "kind": x["kind"], "status": x["status"],
                             "rating": x.get("rating", ""), "conf": x.get("confidence", ""),
                             "reason": str(x.get("reason", x.get("digest_chars", "")))[:90]} for x in rows]
    failed = sum(1 for x in rows if x["status"] == "failed")
    rated = sum(1 for x in rows if x["status"] == "rated")
    gpu_turned = [x for x in rows if x["status"] == "failed" and "gpu:" in str(x.get("reason", ""))]
    if gpu_turned and not args.dry_run:
        from hx import worker
        job = worker.enqueue("evaluate", {"model": rater, "since": since.isoformat() if since else None,
                                          "until": until.isoformat() if until else None, "limit": limit})
        worker.start_background()
        r.checks.append(Check("queued", OK, f"{len(gpu_turned)} rating(s) waited on a busy GPU: queued as job {job}, "
                                            "run when it frees (hx worker status)"))
    r.checks.append(Check("evaluate", WARN if failed else OK,
                          f"{rated} rated, {failed} failed, {len(rows) - rated - failed} other"
                          + ("" if rows else " (nothing finished and unrated in the window)")
                          + ("; run hx ingest to load the ratings into the ledger" if rated else "")))
    return r


def _schedule(args) -> Result:
    from hx import evaluate
    r = Result("experiment schedule")
    changes = {}
    if args.every:
        e = args.every.lower()
        days = {"off": 0, "daily": 1, "weekly": 7}.get(e)
        if days is None:
            if not (e.endswith("d") and e[:-1].replace(".", "", 1).isdigit()):
                r.checks.append(Check("schedule", FAIL, "use off, daily, weekly or <N>d"))
                return r
            days = float(e[:-1])
        changes["rating_every_days"] = days
    if args.model:
        changes["rating_model"] = args.model
    if args.limit:
        changes["rating_limit"] = args.limit
    if args.fallback:
        changes["rating_fallback"] = "" if args.fallback == "none" else args.fallback
    if changes:
        ex.set_override("global", changes)
    cfg = evaluate.settings()
    last = evaluate.last_run()
    every = float(cfg["rating_every_days"] or 0)
    r.data.update({"every_days": every or "off", "model": cfg["rating_model"], "limit": cfg["rating_limit"],
                   "fallback": cfg["rating_fallback"] or "none",
                   "last_run": datetime.fromtimestamp(last).isoformat(timespec="minutes") if last else "never",
                   "next": ("off" if not every else "at the next worker tick" if evaluate.due() else
                            datetime.fromtimestamp(last + every * 86400).isoformat(timespec="minutes"))})
    if changes:
        r.checks.append(Check("saved", OK, f"{ex.OVERRIDES.name} [global] (commit it to share)"))
    return r


RATING_PROMPT = re.compile(r"^\s*rate:\s*(good|ok|bad)\b\s*(.*)$", re.I | re.S)


def _rate_hook(args) -> Result:
    r = Result("experiment rate")
    r.exit_override = 0
    try:
        hook = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace") or "{}")
    except ValueError:
        hook = {}
    m = RATING_PROMPT.match(hook.get("prompt") or "")
    sid = hook.get("session_id")
    if not m or not sid:
        r.raw = ""
        return r
    ex.log_rating(sid, m.group(1).lower(), via="prompt", rater="owner", reason=m.group(2).strip())
    msg = f"Logged your rating '{m.group(1).lower()}' for this session (hx experiment); it was not sent to the model."
    r.raw = json.dumps({"decision": "block", "reason": msg})
    return r


def _rate(args) -> Result:
    if args.hook:
        return _rate_hook(args)
    r = Result("experiment rate")
    if not args.rating:
        r.checks.append(Check("rating", FAIL, "give good, ok or bad"))
        return r
    sid = args.session
    if not sid:
        f = ex.raw_dir() / "assignments.jsonl"
        rows = [json.loads(x) for x in f.read_text(encoding="utf-8").splitlines() if x.strip()] if f.exists() else []
        rows = [x for x in rows if x.get("kind", "work") != "rater"]
        if not rows:
            r.checks.append(Check("session", FAIL, "no session has cohorts yet; pass --session"))
            return r
        sid = rows[-1]["session_id"]
    ex.log_rating(sid, args.rating, via="cli", rater="owner", reason=" ".join(args.note))
    r.data.update({"session": sid, "rating": args.rating})
    r.checks.append(Check("rated", OK, "logged; hx ingest loads it into the ledger"))
    return r
