"""Cache and compaction settings per client and local server (sw-vh75.6; values in config/settings.toml).

These settings move model performance a lot: a cold prompt cache re-reads the whole context, and a compaction
throws most of it away. This module knows which knobs each client really reads, so `hx settings` can show,
change and apply them in one place.

- claude-code: environment variables Claude Code 2.1.316 reads (names checked against its binary on
  2026-12-14). `apply` writes them into the "env" block of .claude/settings.json, so every Claude Code session
  started in this repo after that uses them (headless runs too). Claude Code reads them at start-up, so a
  value can't change inside a running session.
- llama.<name>: llama-server flags (b13007's --help), for the provider id (e.g. qwen4: the text model) or a
  GPU profile in config/llm.toml (e.g. vision). They are merged into the launch command whenever hx starts
  that server (a value replaces the flag's value in providers.toml / llm.toml); restart a running server
  (hx llm stop / start) to use them.
An empty value ("") or unset leaves the client's own default.
"""

from __future__ import annotations

import json
import tomllib
from dataclasses import dataclass
from pathlib import Path

from hx.paths import HARNESS_ROOT

FILE = HARNESS_ROOT / "config" / "settings.toml"
CLAUDE_SETTINGS = HARNESS_ROOT.parent / ".claude" / "settings.json"


@dataclass(frozen=True)
class Knob:
    key: str
    target: str        # env var (claude-code) or flag (llama)
    kind: str          # str | int | bool | choice
    help: str
    choices: tuple = ()
    off_flag: str = ""  # llama bool: the flag for false


CLAUDE = [
    Knob("prompt_cache_ttl", "CLAUDE_CODE_PROMPT_CACHE_TTL", "choice",
         "main conversation's prompt cache: 5m or 1h. Unset: 1h on a Claude subscription within its limits, "
         "5m on an API key. A 1h write costs more but survives longer breaks", ("5m", "1h")),
    Knob("subagent_prompt_cache_ttl", "CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL", "choice",
         "subagents, background and helper requests: 5m or 1h (unset: 5m unless enable_1h_cache)", ("5m", "1h")),
    Knob("enable_1h_cache", "ENABLE_PROMPT_CACHING_1H", "bool", "1h cache for everything that has no TTL set"),
    Knob("force_5m_cache", "FORCE_PROMPT_CACHING_5M", "bool", "force the 5-minute cache everywhere"),
    Knob("disable_prompt_caching", "DISABLE_PROMPT_CACHING", "bool",
         "no prompt caching at all (every turn re-reads the whole context; only for measuring)"),
    Knob("autocompact_pct", "CLAUDE_AUTOCOMPACT_PCT_OVERRIDE", "int",
         "auto-compact when the context is this % full (Claude Code's own default when unset)"),
    Knob("auto_compact_window", "CLAUDE_CODE_AUTO_COMPACT_WINDOW", "int",
         "context size in tokens that auto-compact counts against (lower = compact earlier)"),
    Knob("disable_auto_compact", "DISABLE_AUTO_COMPACT", "bool", "no automatic compaction (/compact still works)"),
    Knob("disable_compact", "DISABLE_COMPACT", "bool", "no compaction at all, not even /compact"),
]

LLAMA = [
    Knob("ctx", "-c", "int", "context size in tokens (overrides providers.toml ctx and hx llm probe's choice)"),
    Knob("cache_type_k", "--cache-type-k", "choice", "KV cache type for K: f16 (best), q8_0, q4_0 (smallest)",
         ("f16", "bf16", "q8_0", "q5_1", "q5_0", "q4_1", "q4_0", "iq4_nl")),
    Knob("cache_type_v", "--cache-type-v", "choice", "KV cache type for V (quantised V needs flash attention)",
         ("f16", "bf16", "q8_0", "q5_1", "q5_0", "q4_1", "q4_0", "iq4_nl")),
    Knob("cache_prompt", "--cache-prompt", "bool", "reuse a request's prompt prefix from the last one (default on)",
         off_flag="--no-cache-prompt"),
    Knob("cache_ram", "--cache-ram", "int", "MiB of RAM for cached prompts across requests (default 8192, 0 off)"),
    Knob("cache_reuse", "--cache-reuse", "int", "min chunk (tokens) to reuse from the cache by KV shifting (0 off)"),
    Knob("context_shift", "--context-shift", "bool", "drop old tokens instead of failing when the context fills",
         off_flag="--no-context-shift"),
    Knob("ctx_checkpoints", "--ctx-checkpoints", "int", "context checkpoints kept per slot (SWA/hybrid models)"),
    Knob("keep", "--keep", "int", "tokens of the initial prompt kept on a context shift (-1 = all)"),
    Knob("kv_unified", "--kv-unified", "bool", "one KV buffer shared by all slots", off_flag="--no-kv-unified"),
    Knob("parallel", "-np", "int", "server slots (each gets ctx / slots unless kv_unified)"),
]
CLIENTS = {"claude-code": CLAUDE}


def knobs_for(section: str) -> list[Knob]:
    return CLAUDE if section == "claude-code" else LLAMA if section.startswith("llama.") else []


def load(path: Path | None = None) -> dict[str, dict]:
    p = path or FILE
    return tomllib.loads(p.read_text(encoding="utf-8")) if p.exists() else {}


def flat(data: dict) -> dict[str, dict]:
    """{'claude-code': {...}, 'llama.qwen4': {...}} from the nested TOML."""
    out = {k: v for k, v in data.items() if k != "llama"}
    for name, vals in data.get("llama", {}).items():
        out[f"llama.{name}"] = vals
    return out


def coerce(k: Knob, value: str):
    v = value.strip()
    if v == "":
        return ""
    if k.kind == "bool":
        if v.lower() in ("1", "true", "on", "yes"):
            return True
        if v.lower() in ("0", "false", "off", "no"):
            return False
        raise ValueError(f"{k.key}: true or false")
    if k.kind == "int":
        return int(v)
    if k.kind == "choice" and k.choices and v not in k.choices:
        raise ValueError(f"{k.key}: one of {', '.join(k.choices)}")
    return v


def _toml(v) -> str:
    return json.dumps(v) if isinstance(v, str) else ("true" if v is True else "false" if v is False else str(v))


def write(values: dict[str, dict], path: Path | None = None) -> None:
    """Rewrite settings.toml: every known knob, with its help as a comment, set or not."""
    lines = ["# Cache and compaction settings (sw-vh75.6). Edit here or with `hx settings set`, then",
             "# `hx settings apply`. \"\" leaves the client's own default. See src/hx/settings.py for what each does.", ""]
    sections = ["claude-code"] + sorted(s for s in values if s.startswith("llama."))
    for sec in sections:
        vals = values.get(sec, {})
        head = "[claude-code]  # Claude Code: env vars in .claude/settings.json" if sec == "claude-code" else \
            f"[{sec}]  # llama-server flags for {sec[6:]}, used at its next start"
        lines.append(head)
        for k in knobs_for(sec):
            lines.append(f"{k.key} = {_toml(vals.get(k.key, ''))}  # {k.target}: {k.help}")
        lines.append("")
    (path or FILE).write_text("\n".join(lines), encoding="utf-8", newline="\n")


def set_value(section: str, key: str, value: str, path: Path | None = None) -> object:
    if section != "claude-code" and not section.startswith("llama."):
        raise ValueError("section is claude-code or llama.<provider or profile>")
    k = next((k for k in knobs_for(section) if k.key == key), None)
    if not k:
        raise ValueError(f"no setting {key!r} in {section} ({', '.join(x.key for x in knobs_for(section))})")
    vals = flat(load(path))
    vals.setdefault(section, {})[key] = coerce(k, value)
    write(vals, path)
    return vals[section][key]


# ---------------------------------------------------------------- applying

def claude_env(values: dict) -> tuple[dict[str, str], list[str]]:
    """(env vars to set, env vars to remove) for .claude/settings.json."""
    put, drop = {}, []
    for k in CLAUDE:
        v = values.get(k.key, "")
        if v == "" or v is False:
            drop.append(k.target)
        else:
            put[k.target] = "1" if v is True else str(v)
    return put, drop


def apply_claude(path: Path | None = None, settings_json: Path | None = None) -> dict:
    """Merge the claude-code values into .claude/settings.json "env"; other keys are left alone."""
    sj = settings_json or CLAUDE_SETTINGS
    data = json.loads(sj.read_text(encoding="utf-8"))
    env = data.setdefault("env", {})
    put, drop = claude_env(flat(load(path)).get("claude-code", {}))
    changed = {k: v for k, v in put.items() if env.get(k) != v}
    removed = [k for k in drop if k in env]
    env.update(put)
    for k in removed:
        env.pop(k)
    if changed or removed:
        sj.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8", newline="\n")
    return {"set": changed, "removed": removed}


def llama_args(name: str, cmd: list[str], path: Path | None = None) -> list[str]:
    """The launch command with [llama.<name>] applied: a set value replaces that flag's value (or its on/off
    form) wherever it is, or is appended. Not a llama-server command: returned unchanged."""
    if not cmd or "llama-server" not in Path(str(cmd[0])).name.lower():
        return cmd
    vals = flat(load(path)).get(f"llama.{name}", {})
    out = list(cmd)
    for k in LLAMA:
        v = vals.get(k.key, "")
        if v == "":
            continue
        names = {k.target, k.off_flag} - {""}
        if k.target == "-c":
            names |= {"--ctx-size"}
        if k.target == "-np":
            names |= {"--parallel"}
        i = 0
        while i < len(out):  # drop the existing flag (and its value)
            if out[i] in names:
                takes_value = k.kind != "bool"
                del out[i:i + (2 if takes_value and i + 1 < len(out) else 1)]
                continue
            i += 1
        if k.kind == "bool":
            out.append(k.target if v else k.off_flag)
        else:
            out += [k.target, str(v)]
    return out
