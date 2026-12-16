"""hx settings: cache and compaction settings for Claude Code and the local llama-servers (sw-vh75.6).

  hx settings show [section]                 every knob: configured value, what is applied now, what it does
  hx settings set <section>.<key> <value>    e.g. claude-code.prompt_cache_ttl 1h, llama.qwen4.cache_type_k q8_0
                                             ("" clears); then apply
  hx settings apply                          Claude Code: write the env block of .claude/settings.json (sessions
                                             started afterwards use it); llama: used at each server's next start

Sections: claude-code, llama.<provider id or GPU profile> (qwen4 = the text model, vision = hx art's).
Values live in harness/config/settings.toml (commit it to share).
"""

from __future__ import annotations

import json

from hx import settings as st
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Cache and compaction settings: show | set <section>.<key> <value> | apply (Claude Code, llama-server)"


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    s = sub.add_parser("show", help="every knob, configured and applied")
    s.add_argument("section", nargs="?")
    t = sub.add_parser("set", help="change one value")
    t.add_argument("name", help="<section>.<key>, e.g. claude-code.prompt_cache_ttl or llama.qwen4.cache_type_k")
    t.add_argument("value", help='the value; "" clears it')
    sub.add_parser("apply", help="write Claude Code's env; llama values apply at the next server start")


def run(args) -> Result:
    return {"show": _show, "set": _set, "apply": _apply}[args.action](args)


def _sections(vals: dict) -> list[str]:
    from hx import gpu
    try:
        names = sorted({p.provider or p.name for p in gpu.load().values() if p.kind == "server"
                        and (p.provider or "llama-server" in " ".join(p.cmd).lower())})
    except Exception:
        names = []
    return ["claude-code"] + sorted({f"llama.{n}" for n in names} | {s for s in vals if s.startswith("llama.")})


def _show(args) -> Result:
    r = Result("settings show")
    vals = st.flat(st.load())
    applied_env = json.loads(st.CLAUDE_SETTINGS.read_text(encoding="utf-8")).get("env", {}) if st.CLAUDE_SETTINGS.exists() else {}
    rows, pending = [], 0
    for sec in _sections(vals):
        if args.section and sec != args.section:
            continue
        for k in st.knobs_for(sec):
            v = vals.get(sec, {}).get(k.key, "")
            if sec == "claude-code":
                want = st.claude_env({k.key: v})[0].get(k.target)
                now = applied_env.get(k.target)
                applied = now if now is not None else "-"
                if want != now:
                    pending += 1
            else:
                applied = "next start"
            rows.append({"setting": f"{sec}.{k.key}", "value": "" if v == "" else v, "applied": applied,
                         "reads": k.target, "what": k.help[:70]})
    r.tables["settings"] = rows
    if pending:
        r.checks.append(Check("claude-code", WARN, f"{pending} value(s) differ from .claude/settings.json: hx settings apply"))
    return r


def _set(args) -> Result:
    r = Result("settings set")
    sec, _, key = args.name.rpartition(".")
    try:
        v = st.set_value(sec, key, args.value)
    except ValueError as e:
        r.checks.append(Check("set", FAIL, str(e)))
        return r
    r.data.update({"setting": args.name, "value": v if v != "" else "(default)"})
    r.checks.append(Check("saved", OK, f"{st.FILE.name}; run hx settings apply" +
                          ("" if sec == "claude-code" else ", then restart the server (hx llm stop/start)")))
    return r


def _apply(args) -> Result:
    r = Result("settings apply")
    out = st.apply_claude()
    r.data["claude-code"] = (f"set {out['set']}" if out["set"] else "") + (f" removed {out['removed']}" if out["removed"] else "") or "unchanged"
    r.checks.append(Check("claude-code", OK, "new Claude Code sessions in this repo use it" if out["set"] or out["removed"]
                          else "nothing to change"))
    r.checks.append(Check("llama", OK, "llama values apply when hx next starts each server (hx llm stop, then start)"))
    return r
