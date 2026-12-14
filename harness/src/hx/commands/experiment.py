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

HX_EXP="rtk=off" forces cohorts for one session ("*=default" serves every default). Forced, paused and
not-enrolled sessions are logged but only rolled sessions are compared.
"""

from __future__ import annotations

import json
import statistics
import sys
from datetime import datetime, timedelta

from hx import experiment as ex
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Weighted cohort experiments: list | show | assign | set | report"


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


def run(args) -> Result:
    return {"list": _list, "show": _show, "assign": _assign, "set": _set, "report": _report}[args.action](args)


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
                          WHERE experiment = ? AND reason = 'rolled' AND (? IS NULL OR ts >= ?)""",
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
    c AS (SELECT session_id, sum(input_tokens + cache_read_tokens + cache_write_5m_tokens + cache_write_1h_tokens) tin,
                 sum(output_tokens) tout, sum(est_usd) usd
          FROM call WHERE source IS DISTINCT FROM 'gateway-dup' GROUP BY 1),
    t AS (SELECT u.session_id, count(*) calls,
                 count(*) FILTER (WHERE r.is_error OR r.denied IS NOT NULL) errs,
                 count(*) FILTER (WHERE u.tool = 'Bash') bash_calls,
                 coalesce(sum(r.result_chars) FILTER (WHERE u.tool = 'Bash'), 0) / 4 bash_tokens
          FROM tool_use u LEFT JOIN tool_result r USING (tool_use_id) GROUP BY 1),
    ev AS (SELECT session_id, count(*) FILTER (WHERE kind = 'interrupt') interrupts,
                  count(*) FILTER (WHERE kind = 'prompt') prompts FROM event GROUP BY 1)
    SELECT s.session_id, c.tin, c.tout, c.usd, t.calls, t.errs, t.bash_calls, t.bash_tokens, ev.interrupts, ev.prompts
    FROM s LEFT JOIN c USING (session_id) LEFT JOIN t USING (session_id) LEFT JOIN ev USING (session_id)"""
    cols = ["tokens_in", "tokens_out", "usd", "tool_calls", "tool_errors", "bash_calls", "bash_tokens", "interrupts", "prompts"]
    return {row[0]: dict(zip(cols, row[1:])) for row in con.execute(q, ids).fetchall()}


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


def compare(e: ex.Experiment, rows: list[tuple[str, str, str]], m: dict, tags: dict, ratings: dict) -> list[dict]:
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
               "good_h/m": f"{_pct(hum.count('good'), len(hum))}/{_pct(mod.count('good'), len(mod))}"}
        if e.metric == "bash_tokens":
            bc = sum(x.get("bash_calls") or 0 for x in ms)
            row["bash_tok/call"] = round(sum(x.get("bash_tokens") or 0 for x in ms) / bc, 1) if bc else None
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
            r.tables[e.id] = compare(e, rows, m, tags, ratings)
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
    r.data["columns"] = "* = default cohort; rated = human/model; good_h/m = good share by humans/models"
    return r
