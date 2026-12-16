"""Hand a task to the cheapest model the routing table trusts with it (DESIGN.md §7, sw-lbm.15).

Lookup in config/routing.toml (written by `hx bench route --write`):
  1. the exact route "<level>/<task_class>/<size>";
  2. the same class at the next larger size (a model trusted with more output is trusted with less);
  3. otherwise level-wide: targets that are `auto` on every route of that level.
Candidates are tried in table order (auto before review, cheapest tier first). A candidate is
skipped when it can't serve right now (local server down and no VRAM, gateway 429 budget/quota,
connection error) and the next one is tried: fallback lives here, not in LiteLLM (DESIGN.md §4).
No candidate left = escalate: the caller does the task itself.
"""

from __future__ import annotations

import json
import re
import time
import tomllib
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from hx import paths, providers
from hx.bench import adapters
from hx.bench.routing import ROUTING_FILE

SIZES = ["s", "m", "l"]
MAX_TOKENS = 16384
SYSTEM = "You are a precise assistant. Do exactly what the task asks and output only the result."
RETRIES_429 = 3  # extra tries on an upstream 429 before the next candidate (sw-etl)
BACKOFF_429 = (2.0, 5.0, 10.0)  # seconds, used when the 429 carries no Retry-After
# Our own gate's refusals that won't clear within a call's wait: monthly budget, free-tier day caps (gateway/budget.py)
GATE_REFUSAL = re.compile(r"monthly budget|free-tier (?:rpd|tpd)", re.I)


@dataclass
class Outcome:
    route: str | None = None
    match: str = "none"  # exact | larger-size | level | none
    verdict: str = "no"
    target: str | None = None
    model: str | None = None
    text: str = ""
    needs_review: bool = False
    tried: list[dict] = field(default_factory=list)
    input_tokens: int | None = None
    output_tokens: int | None = None
    latency_s: float = 0.0

    @property
    def escalate(self) -> bool:
        return self.target is None


def guess_size(text: str) -> str:
    """Suite sizes by prompt tokens (~4 chars each): s < 400, m < 1500, else l."""
    tokens = len(text) // 4
    return "s" if tokens < 400 else "m" if tokens < 1500 else "l"


def load_table(path: Path | None = None) -> dict:
    p = path or ROUTING_FILE
    return tomllib.loads(p.read_text(encoding="utf-8")) if p.exists() else {}


def lookup(table: dict, level: str, task_class: str | None, size: str) -> tuple[str | None, str, list[dict]]:
    """(route key, match kind, candidates usable for handoff in try order)."""
    routes = table.get("route", {})
    usable = lambda r: [c for c in r.get("candidates", []) if c.get("verdict") in ("auto", "review")]  # noqa: E731
    if task_class:
        for s in SIZES[SIZES.index(size):]:
            key = f"{level}/{task_class}/{s}"
            if key in routes and usable(routes[key]):
                return key, "exact" if s == size else "larger-size", usable(routes[key])
    level_routes = [r for r in routes.values() if r.get("level") == level]
    if not level_routes:
        return None, "none", []
    # Targets trusted (auto) on every route of the level; order by tier, then slowest p50 seen.
    stats: dict[str, list[dict]] = {}
    for r in level_routes:
        for c in r.get("candidates", []):
            stats.setdefault(c["target"], []).append(c)
    everywhere = [cs for cs in stats.values()
                  if len(cs) == len(level_routes) and all(c["verdict"] == "auto" for c in cs)]
    cands = [{**cs[0], "pass_rate": min(c["pass_rate"] for c in cs),
              "p50_s": max((c.get("p50_s") or 0) for c in cs)} for cs in everywhere]
    cands.sort(key=lambda c: (c.get("tier", 9), c["p50_s"]))
    return (f"{level}/*", "level", cands) if cands else (None, "none", [])


def pin(table: dict, cands: list[dict], route: str | None, match: str, level: str,
        model: str) -> tuple[str | None, str, list[dict]]:
    """Keep only `model`: from the looked-up candidates, else its best usable entry on any route of
    the level, else on any route (the caller chose the model and reviews its work)."""
    hit = [c for c in cands if c["model"] == model]
    if hit:
        return route, match, hit
    routes = table.get("route", {})
    for want_level in (True, False):
        for key, r in routes.items():
            if want_level and r.get("level") != level:
                continue
            for c in r.get("candidates", []):
                if c["model"] == model and c.get("verdict") in ("auto", "review"):
                    return key, "pinned", [c]
    return None, "none", []


def _call_target(cand: dict, roster: dict[str, providers.Provider]) -> dict:
    """An adapters target for a routing candidate: gateway for api/local, claude CLI for the subscription."""
    p = roster.get(cand.get("provider", ""))
    if p and p.kind == "subscription":
        return {"adapter": "claude-cli", "model": cand["model"]}
    from hx.gateway import process
    return {"adapter": "openai", "base_url": process.base_url() + "/v1", "model": cand["model"],
            "api_key_secret": "HX_GATEWAY_KEY", "params": {"temperature": 0.0, "max_tokens": MAX_TOKENS},
            "retries": 0}  # no adapter-level retry: _call_retrying owns the 429 policy (deadline-capped)


def _ready(cand: dict, roster: dict[str, providers.Provider], start_local: bool) -> str | None:
    """None if the candidate can take a call now (starting servers if allowed), else why not. A local one gets a GPU
    lease (hx.gpu) held in _LEASES until _release after the call."""
    p = roster.get(cand.get("provider", ""))
    if p is None:
        return "provider not in roster"
    if not p.enabled:
        return "provider disabled"
    if p.kind == "subscription":
        return None
    from hx.gateway import process
    if not process.alive():
        ok, msg = process.start()
        if not ok:
            return f"gateway down: {msg}"
    if p.kind == "local" and p.server:
        from hx import gpu
        b = gpu.broker()
        prof = gpu.profile_for_provider(p.id, b.profiles)
        if prof is None:
            return f"no GPU profile serves {p.id} (config/llm.toml)"
        try:
            lease = b.acquire(prof.name, "hx delegate", mode="start" if start_local else "running", idle_stop=True)
        except gpu.Refused as e:  # one stable reason per kind, so fallback_reasons groups instead of splitting on MiB figures
            return {"vram": "skipped_local: vram", "down": "local server not running"}.get(e.code, f"skipped_local: {e.reason}")
        _LEASES[p.id] = lease
        if lease.action == "started":
            _hand_to_worker()
    return None


_LEASES: dict[str, object] = {}  # provider -> the GPU lease _ready took for this call; released after it


def _release(provider: str) -> None:
    lease = _LEASES.pop(provider, None)
    if lease is not None:
        from hx import gpu
        gpu.broker().release(lease)


def _hand_to_worker() -> None:
    """We started the local model (the broker recorded it as stop-when-idle): make sure a worker runs to idle it."""
    import argparse

    from hx.commands import worker as worker_cmd
    worker_cmd.run(argparse.Namespace(action="start"))


def _call_retrying(target: dict, call, system: str, prompt: str, timeout: float, deadline: float) -> adapters.Reply:
    """One candidate's call. An upstream 429 is retried after its Retry-After (else backoff) while the wait
    still ends before `deadline` (the --timeout budget); the next candidate is tried after that."""
    attempt = 0
    while True:
        reply = call(target, system, prompt, timeout)
        if reply.status != 429 or attempt == RETRIES_429 or GATE_REFUSAL.search(reply.body or ""):
            return reply
        wait = reply.retry_after if reply.retry_after is not None else BACKOFF_429[attempt]
        if time.perf_counter() + wait >= deadline:
            return reply
        time.sleep(wait)
        attempt += 1


def run(prompt: str, level: str, task_class: str | None = None, size: str | None = None,
        system: str = SYSTEM, start_local: bool = True, timeout: float = 900,
        table: dict | None = None, roster: dict | None = None, call=adapters.call,
        model: str | None = None) -> Outcome:
    table = load_table() if table is None else table
    roster = providers.load() if roster is None else roster
    size = size or guess_size(prompt)
    out = Outcome()
    out.route, out.match, cands = lookup(table, level, task_class, size)
    if model:
        out.route, out.match, cands = pin(table, cands, out.route, out.match, level, model)
    t0 = time.perf_counter()
    down: dict[str, str] = {}  # provider -> why it can't serve; checked once per call, not per target
    for c in cands:
        if c["provider"] in down:  # already recorded once for this call; no second skip entry
            continue
        why = _ready(c, roster, start_local)
        if why:
            down[c["provider"]] = why
            out.tried.append({"target": c["target"], "skipped": why})
            continue
        try:  # a local candidate holds its GPU lease (taken in _ready) for the call: the worker keeps off meanwhile
            reply = _call_retrying(_call_target(c, roster), call, system, prompt, timeout, t0 + timeout)
        finally:
            _release(c["provider"])  # also restarts the idle clock of a server the harness started
        if reply.error:
            out.tried.append({"target": c["target"], "error": reply.error[:200]})
            continue
        out.tried.append({"target": c["target"], "ok": True})
        out.target, out.model, out.verdict = c["target"], c["model"], c["verdict"]
        out.needs_review = c["verdict"] == "review"
        out.text, out.input_tokens, out.output_tokens = reply.text, reply.input_tokens, reply.output_tokens
        break
    out.latency_s = round(time.perf_counter() - t0, 2)
    _log(out, level, task_class, size)
    return out


def opencode_models(path: Path | None = None) -> set[str]:
    """Gateway models OpenCode can drive (provider "hx" in the repo's opencode.json)."""
    f = path or paths.repo_root() / "opencode.json"
    try:
        return set(json.loads(f.read_text(encoding="utf-8"))["provider"]["hx"]["models"])
    except (OSError, ValueError, KeyError):
        return set()


def run_agent(prompt: str, level: str, task_class: str | None = None, size: str | None = None,
              start_local: bool = True, timeout: float = 1800, table: dict | None = None,
              roster: dict | None = None, model: str | None = None) -> Outcome:
    """Tool-using handoff: headless `opencode run` on the first routed model OpenCode can drive.
    It edits the working tree; the caller reviews the diff."""
    import subprocess
    table = load_table() if table is None else table
    roster = providers.load() if roster is None else roster
    size = size or guess_size(prompt)
    out = Outcome()
    out.route, out.match, cands = lookup(table, level, task_class, size)
    if model:
        out.route, out.match, cands = pin(table, cands, out.route, out.match, level, model)
    allowed = opencode_models()
    oc = roster.get("opencode-zen")
    exe = providers.find_cli(oc) if oc else None
    t0 = time.perf_counter()
    for c in cands:
        if c["model"] not in allowed:
            out.tried.append({"target": c["target"], "skipped": "not an OpenCode (hx) model"})
            continue
        why = "opencode CLI not found" if not exe else _ready(c, roster, start_local)
        if why:
            out.tried.append({"target": c["target"], "skipped": why})
            continue
        import os

        from hx import keystore
        env = dict(os.environ, HX_GATEWAY_KEY=keystore.get("HX_GATEWAY_KEY") or "")  # opencode.json reads it
        try:
            p = subprocess.run([exe, "run", "--standalone", "--auto", "-m", f"hx/{c['model']}", prompt], capture_output=True,
                               stdin=subprocess.DEVNULL,  # `opencode run` otherwise waits on a piped stdin
                               text=True, encoding="utf-8", errors="replace", timeout=timeout,
                               cwd=paths.repo_root(), env=env)
        finally:
            _release(c["provider"])
        if p.returncode != 0:
            out.tried.append({"target": c["target"], "error": (p.stderr or p.stdout).strip()[-200:]})
            continue
        out.tried.append({"target": c["target"], "ok": True})
        out.target, out.model, out.verdict = c["target"], c["model"], c["verdict"]
        out.needs_review = True  # agent edits are always reviewed
        out.text = p.stdout
        break
    out.latency_s = round(time.perf_counter() - t0, 2)
    _log(out, level, task_class, size)
    return out


def _log(out: Outcome, level: str, task_class: str | None, size: str) -> None:
    """Raw record (data/raw/delegate/<day>.jsonl); the prompt and output text are not kept."""
    d = paths.data_dir() / "raw" / "delegate"
    d.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc)
    row = {"ts": now.isoformat(timespec="seconds"), "level": level, "task_class": task_class, "size": size,
           "route": out.route, "match": out.match, "target": out.target, "model": out.model,
           "verdict": out.verdict, "escalate": out.escalate, "tried": out.tried,
           "input_tokens": out.input_tokens, "output_tokens": out.output_tokens, "latency_s": out.latency_s}
    with (d / f"{now:%Y%m%d}.jsonl").open("a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(row) + "\n")
