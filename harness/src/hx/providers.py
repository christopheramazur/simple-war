"""Provider roster, budgets and free-tier limits (config/providers.toml; DESIGN.md §4, Q24/Q30/Q37)."""

from __future__ import annotations

import tomllib
from dataclasses import dataclass, field
from pathlib import Path

from hx.paths import HARNESS_ROOT

PROVIDERS_FILE = HARNESS_ROOT / "config" / "providers.toml"
KINDS = {"subscription", "api", "local", "client"}  # client = usable only inside its own CLI


@dataclass
class Provider:
    id: str
    name: str
    kind: str
    # false = kept for the record but skipped everywhere (no longer offered, account closed...).
    enabled: bool = True
    # Can this account be charged at all? "none" = no payment method on file, the provider just refuses
    # past its free quota; list-price costs LiteLLM reports are then tracked as list_usd, not spend.
    # Anything else ("unknown", "card") counts list price against monthly_budget_usd. Setting "none"
    # is the user's call (AGENTS.md §6: budgets and billing).
    billing: str = "unknown"
    keys: list[str] = field(default_factory=list)
    monthly_budget_usd: float = 0.0
    hard_stop: bool = True
    alert_at: list[int] = field(default_factory=lambda: [50, 80, 100])
    trains_on_data: bool | None = None
    limits: dict = field(default_factory=dict)
    reset_tz: str | None = None
    base_url: str | None = None
    litellm_prefix: str | None = None
    cli: str | None = None
    signup_url: str | None = None
    key_url: str | None = None
    steps: list[str] = field(default_factory=list)
    notes: str | None = None
    verified: str | None = None
    # Gateway deployments: [{alias, model, params?}]. alias is served as "<provider>/<alias>".
    models: list[dict] = field(default_factory=list)
    # Local server launch settings (kind = "local"): root, exe, model, ctx, args.
    server: dict = field(default_factory=dict)
    # Extra places to look for `cli` when it isn't on PATH (e.g. a desktop app's bundled CLI).
    cli_paths: list[str] = field(default_factory=list)


def find_cli(p: Provider) -> str | None:
    """The provider's CLI: on PATH, else the first existing entry in cli_paths."""
    import shutil
    if p.cli and (found := shutil.which(p.cli)):
        return found
    for c in p.cli_paths:
        path = Path(c).expanduser()
        if path.exists():
            return str(path)
    return None


def local_model(path: Path | None = None) -> str:
    """The local provider the worker, delegate, hx llm (text profile) and hx art use (top-level `local_model`)."""
    return tomllib.loads((path or PROVIDERS_FILE).read_text(encoding="utf-8")).get("local_model", "bonsai")


def load(path: Path | None = None) -> dict[str, Provider]:
    data = tomllib.loads((path or PROVIDERS_FILE).read_text(encoding="utf-8")).get("provider", {})
    out = {}
    for pid, d in data.items():
        if d.get("kind") not in KINDS:
            raise ValueError(f"provider {pid}: kind must be one of {sorted(KINDS)}")
        if d.get("monthly_budget_usd", 0) < 0:
            raise ValueError(f"provider {pid}: negative budget")
        out[pid] = Provider(id=pid, **d)
    return out
