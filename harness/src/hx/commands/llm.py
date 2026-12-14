"""hx llm: the local GPU servers and who holds the card (DESIGN.md §7, sw-vh75.7; replaces hx bonsai).

  hx llm profiles                       every profile in config/llm.toml: kind, port, VRAM need, running?
  hx llm status [PROFILE]               running servers, who started them, leases, VRAM, GPU processes
  hx llm lease                          live leases (stale ones, whose process is gone, are released)
  hx llm start [PROFILE] [--ctx N]      start and keep it up (the worker won't stop it when idle)
  hx llm stop [PROFILE] [--force]       stop it, unless another process leases it
  hx llm probe [--sizes ...] [--apply]  find the largest context that fits at full speed (provider profiles)

PROFILE defaults to the text profile (providers.toml `local_model`); a provider id (qwen4, bonsai) works too.
"""

from __future__ import annotations

import argparse
import sys

from hx import gpu
from hx.output import FAIL, OK, WARN, Check, Result

HELP = "Local GPU servers (config/llm.toml profiles): profiles | status | lease | start | stop | probe"
ACTIONS = ("profiles", "status", "lease", "start", "stop", "probe")


def add_args(p) -> None:
    sub = p.add_subparsers(dest="action", required=True, metavar="<action>")
    for name in ACTIONS:
        sp = sub.add_parser(name)
        sp.add_argument("--json", action="store_true", default=argparse.SUPPRESS)
        sp.add_argument("-v", "--verbose", action="store_true", default=argparse.SUPPRESS)
        if name in ("status", "start", "stop", "probe"):
            sp.add_argument("profile", nargs="?", help="profile name or local provider id (default: the text profile)")
            sp.add_argument("--provider", help=argparse.SUPPRESS)  # hx bonsai's flag; same as PROFILE
        if name == "start":
            sp.add_argument("--ctx", type=int, help="override the configured context size (provider profiles)")
        if name == "stop":
            sp.add_argument("--force", action="store_true", help="also when the harness didn't start it")
        if name == "probe":
            sp.add_argument("--sizes", default="200k,160k,128k,96k,64k,32k", help="context sizes to try, largest first")
            sp.add_argument("--fill", type=float, default=0.9, help="fraction of each context to fill (default 0.9)")
            sp.add_argument("--apply", action="store_true", help="write the chosen ctx to config/providers.toml")


def _size(s: str) -> int:
    s = s.strip().lower()
    return int(s[:-1]) * 1024 if s.endswith("k") else int(s)


def _name(args) -> str | None:
    return getattr(args, "profile", None) or getattr(args, "provider", None)


def run(args, broker: gpu.Broker | None = None) -> Result:
    b = broker or gpu.broker()
    r = Result(f"llm {args.action}")
    try:
        p = b.profile(_name(args)) if args.action in ("status", "start", "stop", "probe") and _name(args) else None
    except KeyError as e:
        r.checks.append(Check("profile", FAIL, str(e.args[0])))
        return r
    try:
        return ACTION[args.action](args, b, p, r)
    except gpu.Refused as e:
        r.checks.append(Check("gpu", FAIL, e.reason))
        return r


def _profiles(args, b: gpu.Broker, p, r: Result) -> Result:
    snap = {row["profile"]: row for row in b.snapshot()["profiles"]}
    r.tables["profiles"] = [{"profile": q.name, "kind": q.kind, "serves": q.provider or (q.model or "") or "-",
                             "url": q.url or "-", "shared": "yes" if q.shared else "no",
                             "launched_by": q.launched_by if q.is_server else "-",
                             "need_mib": snap[q.name]["need_mib"], "need_from": snap[q.name]["need_from"].split(" ")[0],
                             "running": "yes" if snap[q.name]["running"] else "no"} for q in b.profiles.values()]
    r.data["config"] = "harness/config/llm.toml"
    r.data["default_text"] = gpu.default_text()
    return r


def _status(args, b: gpu.Broker, p, r: Result) -> Result:
    snap = b.snapshot()
    r.data["vram"] = f"{snap['vram_used_mib']} of {snap['vram_total_mib']} MiB used"
    rows = [x for x in snap["profiles"] if (p is None and (x["running"] or x["leases"])) or (p and x["profile"] == p.name)]
    r.tables["servers"] = [{"profile": x["profile"], "url": x["url"] or "-", "running": "yes" if x["running"] else "no",
                            "busy": "yes" if x["busy"] else "no", "started_by": x["started_by"] or "-",
                            "idle_stop": "yes" if x["idle_stop"] else "no", "leases": "; ".join(x["leases"]) or "-"} for x in rows]
    if snap["gpu_apps"]:
        r.tables["gpu_processes"] = [{"pid": str(a["pid"]), "name": a["name"], "mib": a["mib"]} for a in snap["gpu_apps"]]
    if p is not None:
        x = rows[0]
        r.data["url"] = (p.url + "/v1") if p.url and p.api == "openai" else p.url
        if p.provider:
            from hx import providers
            r.data["configured_ctx"] = providers.load()[p.provider].server.get("ctx")
        r.checks.append(Check("running", OK if x["running"] else WARN, "" if x["running"] else f"not running; hx llm start {p.name}"))
    elif not rows:
        r.checks.append(Check("running", WARN, f"no profile is running; hx llm start starts {gpu.default_text()}"))
    return r


def _lease(args, b: gpu.Broker, p, r: Result) -> Result:
    now = b.clock()
    rows = [{"lease": le.id, "profile": le.profile, "purpose": le.purpose, "pid": str(le.pid),
             "exclusive": "yes" if le.exclusive else "no", "since": gpu._ago(le.since, now)} for le in b.leases()]
    if rows:
        r.tables["leases"] = rows
    else:
        r.data["leases"] = "none: nobody holds the GPU through the broker"
    return r


def _start(args, b: gpu.Broker, p, r: Result) -> Result:
    p = p or b.profile(None)
    action = b.start(p.name, ctx=getattr(args, "ctx", None))
    r.data["url"] = (p.url + "/v1") if p.api == "openai" else p.url
    r.checks.append(Check("server", OK, "already running" if action == "running" else "started"))
    return r


def _stop(args, b: gpu.Broker, p, r: Result) -> Result:
    p = p or b.profile(None)
    r.data["result"] = b.stop(p.name, force=args.force)
    return r


def _probe(args, b: gpu.Broker, p, r: Result) -> Result:
    from hx import localmodel
    p = p or b.profile(None)
    if not p.provider:
        r.checks.append(Check("probe", FAIL, f"{p.name} is not a providers.toml server; probe tunes those only"))
        return r
    if b.backend.healthy(p):
        r.checks.append(Check("probe", FAIL, f"{p.name} is already running; hx llm stop {p.name} first"))
        return r
    with b.lease(p.name, "hx llm probe", exclusive=True, mode="reserve"):
        results = []
        for size in [_size(s) for s in args.sizes.split(",")]:
            print(f"probing ctx {size} ...", file=sys.stderr, flush=True)
            res = localmodel.probe_one(p.provider, size, args.fill)
            print(f"  loaded={res.loaded} fill_ok={res.fill_ok} gen={res.gen_tps} t/s "
                  f"prefill={res.prefill_tps} t/s vram={res.vram_mib} MiB {res.error or ''}"[:220], file=sys.stderr, flush=True)
            results.append(res)
    chosen = localmodel.choose(results)
    out = localmodel.save_probe(p.provider, results, chosen)
    r.tables["probe"] = [{"ctx": x.ctx, "loaded": x.loaded, "filled": x.fill_ok, "filled_tokens": x.filled_tokens,
                          "gen_tps": x.gen_tps, "prefill_tps": x.prefill_tps, "vram_mib": x.vram_mib, "secs": x.seconds} for x in results]
    r.data.update({"chosen_ctx": chosen, "saved": str(out)})
    if chosen and args.apply:
        localmodel.apply_ctx(p.provider, chosen)
        r.data["applied"] = "config/providers.toml"
    r.checks.append(Check("fit", OK if chosen else FAIL, "" if chosen else "no size loaded and filled"))
    return r


ACTION = {"profiles": _profiles, "status": _status, "lease": _lease, "start": _start, "stop": _stop, "probe": _probe}
