"""Weighted cohort experiments (sw-vh75.1; design in config/experiments.toml).

Each running experiment puts a session in one cohort, with chance weight / total weight. The pick is
made once per session (the first hook that asks) and kept in data/experiment/sessions/<id>.json, which
hooks read cheaply; every pick is also appended to data/raw/experiment/assignments.jsonl, the durable
record that ingest loads into the ledger table exp_assignment. Ratings go to ratings.jsonl -> exp_rating.
"""

from __future__ import annotations

import hashlib
import json
import os
import secrets
import time
import tomllib
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

from hx.paths import HARNESS_ROOT, data_dir

CONFIG = HARNESS_ROOT / "config" / "experiments.toml"
OVERRIDES = HARNESS_ROOT / "config" / "experiments.overrides.toml"
STATUSES = ("running", "paused", "concluded")
# reasons an assignment can carry; only "rolled" sessions are compared in reports
ROLLED, FORCED, ENV, PAUSED, CONCLUDED, NOT_ENROLLED = "rolled", "forced", "env", "paused", "concluded", "not-enrolled"
# launch = "env" (sw-ydt3.4): the cohort sets environment variables read at process start, so only a session hx
# launches itself (autopilot) can take part; it rolls before the launch and passes the cohort's `env`.


@dataclass
class Cohort:
    id: str
    weight: float
    extra: dict = field(default_factory=dict)  # anything else in the cohort table (e.g. a context file)


@dataclass
class Experiment:
    id: str
    cohorts: list[Cohort]
    default: str
    status: str = "running"
    force: str | None = None
    clients: list[str] | None = None
    description: str = ""
    varies: str = ""
    metric: str = ""
    legacy: dict | None = None
    launch: str = ""  # "env": only sessions hx launches (assign(..., launcher=...)) are enrolled
    models: list[str] | None = None  # only sessions launched on one of these models (assign(..., model=...)) are enrolled
    sources: dict = field(default_factory=dict)  # setting -> where it came from (file / overrides)

    @property
    def total(self) -> float:
        return sum(c.weight for c in self.cohorts)

    def share(self, cohort: str) -> float:
        t = self.total
        return next((c.weight / t for c in self.cohorts if c.id == cohort), 0.0) if t else 0.0

    def cohort(self, cid: str) -> Cohort | None:
        return next((c for c in self.cohorts if c.id == cid), None)

    def sha(self) -> str:
        """Identity of the design: cohorts and weights. A weight change starts a new comparison."""
        key = json.dumps([[c.id, c.weight] for c in self.cohorts])
        return hashlib.sha256(key.encode()).hexdigest()[:10]


# ---------------------------------------------------------------- config

def _read(path: Path) -> dict:
    return tomllib.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def load(config: Path | None = None, overrides: Path | None = None) -> tuple[dict, dict[str, Experiment]]:
    """Effective (global settings, experiments) after applying the overrides file."""
    from hx import context  # context units are experiments too (sw-vh75.2)

    base, over = _read(config or CONFIG), _read(overrides or OVERRIDES)
    glob = {"status": "running", "min_sessions": 10, **base.get("global", {}), **over.get("global", {})}
    designs = dict(base.get("experiment", {}))
    for eid, d in context.experiment_designs(context.load_units(), base.get("context", {})).items():
        designs.setdefault(eid, d)  # an explicit [experiment."ctx.<id>"] in the file wins
    exps = {}
    for eid, d in designs.items():
        o = over.get("experiment", {}).get(eid, {})
        weights = o.get("weights", {})
        cohorts = []
        for c in d.get("cohorts", []):
            extra = {k: v for k, v in c.items() if k not in ("id", "weight")}
            cohorts.append(Cohort(c["id"], float(weights.get(c["id"], c.get("weight", 0))), extra))
        sources = {k: "overrides" for k in o}
        e = Experiment(
            id=eid, cohorts=cohorts, default=o.get("default", d.get("default", cohorts[0].id if cohorts else "")),
            status=o.get("status", d.get("status", "running")), force=o.get("force", d.get("force")),
            clients=d.get("clients"), description=d.get("description", ""), varies=d.get("varies", ""),
            metric=d.get("metric", ""), legacy=d.get("legacy"), launch=d.get("launch", ""), models=d.get("models"),
            sources=sources)
        _validate(e)
        exps[eid] = e
    return glob, exps


def _validate(e: Experiment) -> None:
    ids = [c.id for c in e.cohorts]
    if not ids:
        raise ValueError(f"experiment {e.id}: no cohorts")
    if len(set(ids)) != len(ids):
        raise ValueError(f"experiment {e.id}: duplicate cohort ids")
    if any(c.weight < 0 for c in e.cohorts) or e.total <= 0:
        raise ValueError(f"experiment {e.id}: weights must be >= 0 with a positive total")
    for name, val in (("default", e.default), ("force", e.force)):
        if val is not None and val not in ids:
            raise ValueError(f"experiment {e.id}: {name} {val!r} is not a cohort ({', '.join(ids)})")
    if e.launch not in ("", "env"):
        raise ValueError(f"experiment {e.id}: launch must be \"env\" or absent")
    if e.status not in STATUSES:
        raise ValueError(f"experiment {e.id}: status must be one of {', '.join(STATUSES)}")


def env_overrides(value: str | None = None) -> dict[str, str]:
    """HX_EXP="rtk=off,ctx.git=blank" -> {experiment: cohort}; "*" applies to every experiment."""
    out = {}
    for part in (value if value is not None else os.environ.get("HX_EXP", "")).split(","):
        if "=" in part:
            k, v = part.split("=", 1)
            out[k.strip()] = v.strip()
    return out


# ---------------------------------------------------------------- picking

def pick(e: Experiment, roll: float | None = None) -> tuple[str, float]:
    """The cohort whose weight range holds the roll; roll is uniform in [0, total)."""
    total = e.total
    if roll is None:
        roll = secrets.randbelow(10**9) / 10**9 * total
    edge = 0.0
    for c in e.cohorts:
        edge += c.weight
        if roll < edge:
            return c.id, roll
    return e.cohorts[-1].id, roll


def decide(e: Experiment, glob: dict, client: str | None, env: dict[str, str],
           launcher: str | None = None, model: str | None = None) -> tuple[str, str, float | None]:
    """(cohort, reason, roll) for one session, before any roll is spent."""
    forced_env = env.get(e.id, env.get("*"))
    if forced_env:
        return (e.default if forced_env == "default" else forced_env), ENV, None
    if e.force:
        return e.force, FORCED, None
    if glob.get("status") == "paused" or e.status == "paused":
        return e.default, PAUSED, None
    if e.status == "concluded":
        return e.default, CONCLUDED, None
    if e.clients and client and client not in e.clients:
        return e.default, NOT_ENROLLED, None
    if e.launch == "env" and not launcher:
        return e.default, NOT_ENROLLED, None
    if e.models and model not in e.models:  # a session on another model (or of unknown model) is never rolled
        return e.default, NOT_ENROLLED, None
    cohort, roll = pick(e)
    return cohort, ROLLED, roll


# ---------------------------------------------------------------- per-session state

def sessions_dir() -> Path:
    return data_dir() / "experiment" / "sessions"


def raw_dir() -> Path:
    return data_dir() / "raw" / "experiment"


def state_path(session_id: str) -> Path:
    safe = "".join(ch for ch in session_id if ch.isalnum() or ch in "-_.")
    return sessions_dir() / f"{safe}.json"


def read_state(session_id: str) -> dict:
    p = state_path(session_id)
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


class _Lock:
    """Per-session lock so two hooks of one session (SessionStart, first Bash call) never both roll."""

    def __init__(self, path: Path, stale_s: float = 10):
        self.path, self.stale_s = path, stale_s

    def __enter__(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        deadline = time.time() + 15
        while True:
            try:
                os.close(os.open(self.path, os.O_CREAT | os.O_EXCL))
                return self
            except FileExistsError:
                try:
                    if time.time() - self.path.stat().st_mtime > self.stale_s:
                        self.path.unlink(missing_ok=True)
                        continue
                except OSError:
                    pass
                if time.time() > deadline:
                    raise TimeoutError(f"lock {self.path}")
                time.sleep(0.02)

    def __exit__(self, *exc):
        self.path.unlink(missing_ok=True)


def _append(path: Path, row: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps(row, ensure_ascii=False) + "\n")


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def assign(session_id: str, client: str | None = None, env: dict[str, str] | None = None,
           glob: dict | None = None, exps: dict[str, Experiment] | None = None,
           launcher: str | None = None, model: str | None = None) -> dict[str, str]:
    """Cohorts for a session, rolling only experiments it has no cohort for yet. Idempotent.

    The state file also keeps each picked cohort's extra fields under `params` (sw-ydt3.2), so a hook reads
    its thresholds with one jq call instead of loading the experiment config."""
    if glob is None or exps is None:
        glob, exps = load()
    env = env_overrides() if env is None else env
    kind = os.environ.get("HX_SESSION_KIND") or "work"  # "rater": a run of hx experiment evaluate
    rates = os.environ.get("HX_RATES")
    p = state_path(session_id)
    with _Lock(p.with_suffix(".lock")):
        state = read_state(session_id)
        cohorts = state.get("cohorts", {})
        params = state.get("params", {})
        new = []
        for e in exps.values():
            if e.id in cohorts:
                continue
            cohort, reason, roll = decide(e, glob, client, env, launcher, model)
            cohorts[e.id] = cohort
            c = e.cohort(cohort)
            if c and c.extra:
                params[e.id] = c.extra
            new.append({"ts": now_iso(), "session_id": session_id, "client": client, "experiment": e.id,
                        "cohort": cohort, "reason": reason, "roll": roll, "total_weight": e.total,
                        "weights": {c.id: c.weight for c in e.cohorts}, "design": e.sha(), "kind": kind,
                        **({"rates": rates} if rates else {}), **({"launcher": launcher} if launcher else {}),
                        **({"model": model} if model else {})})
        if new or not state:
            state = {"session_id": session_id, "client": state.get("client") or client,
                     "kind": state.get("kind") or kind, "created": state.get("created") or now_iso(),
                     "cohorts": cohorts, **({"params": params} if params else {})}
            tmp = p.with_suffix(".tmp")
            tmp.write_text(json.dumps(state, indent=1), encoding="utf-8")
            os.replace(tmp, p)
        for row in new:
            _append(raw_dir() / "assignments.jsonl", row)
    return cohorts


def params(session_id: str, experiment: str) -> dict:
    """The extra fields of a session's cohort of `experiment` ({} when it has none)."""
    return read_state(session_id).get("params", {}).get(experiment, {})


def launch_env(session_id: str) -> dict[str, str]:
    """Environment variables from the session's cohorts of launch = "env" experiments, merged in config order."""
    out: dict[str, str] = {}
    _, exps = load()
    for eid, p in read_state(session_id).get("params", {}).items():
        if eid in exps and exps[eid].launch == "env":
            out.update({k: str(v) for k, v in p.get("env", {}).items()})
    return out


def log_effect(session_id: str, experiment: str, cohort: str, effect: str, *, agent_id: str | None = None,
               value: float | None = None, detail: str = "") -> dict:
    """An effect an experiment applied (a hook's nudge, a denial): raw/experiment/effects.jsonl -> event exp_effect."""
    row = {"ts": now_iso(), "session_id": session_id, "agent_id": agent_id, "experiment": experiment,
           "cohort": cohort, "effect": effect, "value": value, "detail": detail}
    _append(raw_dir() / "effects.jsonl", row)
    return row


def log_rating(session_id: str, rating: str, *, via: str, rater: str | None = None, model: str | None = None,
               confidence: float | None = None, reason: str = "", rater_session: str | None = None) -> dict:
    """A quality rating of a session: by a person (via prompt/cli) or a model (via evaluate)."""
    if rating not in ("good", "ok", "bad"):
        raise ValueError("rating must be good, ok or bad")
    row = {"ts": now_iso(), "session_id": session_id, "rating": rating, "via": via, "rater": rater,
           "model": model, "confidence": confidence, "reason": reason, "rater_session": rater_session}
    _append(raw_dir() / "ratings.jsonl", row)
    return row


# ---------------------------------------------------------------- overrides file (written by hx)

def _toml_value(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v)) if float(v).is_integer() else str(v)
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{json.dumps(str(k))} = {_toml_value(x)}" for k, x in v.items()) + " }"
    return json.dumps(str(v))


def write_overrides(data: dict, path: Path | None = None) -> None:
    lines = ["# Written by `hx experiment set` (sw-vh75.1). Layered over experiments.toml; hand edits are fine.", ""]
    if data.get("global"):
        lines.append("[global]")
        lines += [f"{k} = {_toml_value(v)}" for k, v in data["global"].items()]
        lines.append("")
    for eid, d in sorted(data.get("experiment", {}).items()):
        if not d:
            continue
        lines.append(f"[experiment.{json.dumps(eid) if not eid.replace('_', '').replace('-', '').isalnum() else eid}]")
        lines += [f"{k} = {_toml_value(v)}" for k, v in d.items()]
        lines.append("")
    (path or OVERRIDES).write_text("\n".join(lines), encoding="utf-8")


def set_override(target: str, changes: dict, clear: bool = False, path: Path | None = None) -> dict:
    """Merge `changes` (None values remove a key) into the overrides for `target` ('global' or an id)."""
    path = path or OVERRIDES
    data = _read(path)
    section = data.setdefault("global", {}) if target == "global" else data.setdefault("experiment", {}).setdefault(target, {})
    if clear:
        section.clear()
    for k, v in changes.items():
        if v is None:
            section.pop(k, None)
        elif k == "weights":
            section.setdefault("weights", {}).update(v)
        else:
            section[k] = v
    write_overrides(data, path)
    return section
