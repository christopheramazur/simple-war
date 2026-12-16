"""The context catalog (sw-vh75.3): every source of agent context, mapped onto the experiment's unit model.

Sources and how each maps:
- harness/context/units/*.md: units already (hx.context). Each one that is not fixed is the experiment ctx.<id>.
- .agents/skills/<name>/SKILL.md: a client-agnostic skill. `sync` turns each into a generated unit
  skill-<name>.md holding one index entry (name, when to use it, where its instructions are), so whether an
  agent is told about the skill is a cohort experiment like any rule. (Claude Code lists .claude/skills to
  every session, the same for all, so those mirrors were removed.)
- GD-Agentic-Skills/skills/*/SKILL.md: Godot skill modules, routed by text from the distillation; catalogued
  (size, hash, reads) but not units: agents open one only when the routing names it.
- Provider files (CLAUDE.md, AGENTS.md, .cursor/rules, opencode.json instructions): what each client loads.

catalog.json (committed) holds the deterministic part (path, kind, hash, size, experiment, how it loads) and
accepted metadata. The local model drafts metadata for entries whose hash it has not seen (summary, triggers,
category, depends_on, and whether it looks like a guardrail): drafts go to data/context/drafts/, and
`hx context accept` moves them into catalog.json. Whether a unit is fixed stays a person's call.
"""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path

from hx import context as cx
from hx.paths import HARNESS_ROOT, data_dir

REPO = HARNESS_ROOT.parent
CATALOG = HARNESS_ROOT / "context" / "catalog.json"
SKILLS = REPO / ".agents" / "skills"
GD_SKILLS = REPO / "GD-Agentic-Skills" / "skills"
PROVIDER_FILES = ["CLAUDE.md", "AGENTS.md", ".cursor/rules/*.mdc", "opencode.json"]
WATCHED = ("harness/context/units/", ".agents/skills/", ".claude/skills/", "GD-Agentic-Skills/", ".cursor/rules/",
           "CLAUDE.md", "AGENTS.md", "opencode.json")
SKILL_ORDER = 90
META_KEYS = ("summary", "triggers", "category", "depends_on", "guardrail")


def sha(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()[:12]


def front_matter(text: str) -> dict:
    """name/description from a SKILL.md's --- block (one line per key; quotes optional)."""
    m = re.match(r"^---\s*\n(.*?)\n---", text, re.S)
    out = {}
    for line in (m.group(1).splitlines() if m else []):
        k, _, v = line.partition(":")
        if k.strip() in ("name", "description") and v.strip():
            v = v.strip()
            if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
                v = v[1:-1]
            out[k.strip()] = v
    return out


# ---------------------------------------------------------------- skills -> units

def skill_unit_text(name: str, desc: str, rel: str) -> str:
    return (f'+++\nid = "skill-{name}"\norder = {SKILL_ORDER}\nfixed = false\ngenerated_from = "{rel}"\n+++\n'
            f"## Skill: {name}\n{desc}\nBefore that kind of work, read `{rel}` and follow it.\n")


def sync_skill_units(units_dir: Path | None = None, skills_dir: Path | None = None) -> list[Path]:
    """Write a unit per .agents skill; remove generated skill units whose skill is gone. Returns changed files."""
    units_dir, skills_dir = units_dir or cx.UNITS, skills_dir or SKILLS
    changed, want = [], set()
    for f in sorted(skills_dir.glob("*/SKILL.md")) if skills_dir.exists() else []:
        fm = front_matter(f.read_text(encoding="utf-8"))
        name = fm.get("name") or f.parent.name
        rel = f.relative_to(REPO).as_posix() if f.is_relative_to(REPO) else f.as_posix()
        p = units_dir / f"skill-{name}.md"
        want.add(p.name)
        text = skill_unit_text(name, fm.get("description", "").strip(), rel)
        if not p.exists() or p.read_text(encoding="utf-8") != text:
            p.write_text(text, encoding="utf-8", newline="\n")
            changed.append(p)
    for p in units_dir.glob("skill-*.md"):
        if p.name not in want and "generated_from" in p.read_text(encoding="utf-8"):
            p.unlink()
            changed.append(p)
    return changed


# ---------------------------------------------------------------- catalog

def _rel(p: Path) -> str:
    try:
        return p.relative_to(REPO).as_posix()
    except ValueError:
        return p.as_posix()


def entries() -> list[dict]:
    out = []
    for u in cx.load_units():
        text = u.body + (u.alt or "")
        out.append({"id": u.id, "kind": "skill-index" if u.id.startswith("skill-") else ("command" if u.command else "rule"),
                    "path": _rel(u.path) if u.path else None, "sha": sha(text + json.dumps(u.command or [])),
                    "chars": len(u.body), "alt": u.alt is not None, "fixed": u.fixed,
                    "experiment": None if u.fixed else u.experiment,
                    "loads": "Claude Code: SessionStart hook build; others: AGENTS.md"})
    for f in sorted(GD_SKILLS.glob("*/SKILL.md")) if GD_SKILLS.exists() else []:
        text = f.read_text(encoding="utf-8")
        fm = front_matter(text)
        refs = sum(1 for _ in f.parent.rglob("*") if _.is_file())
        out.append({"id": f"gd-{f.parent.name}", "kind": "gd-skill", "path": _rel(f), "sha": sha(text),
                    "chars": len(text), "files": refs, "description": fm.get("description", "")[:300],
                    "experiment": None, "loads": "read on demand when the distillation routes to it"})
    for pat in PROVIDER_FILES:
        for f in sorted(REPO.glob(pat)):
            text = f.read_text(encoding="utf-8")
            out.append({"id": f"provider-{_rel(f).replace('/', '-')}", "kind": "provider-file", "path": _rel(f),
                        "sha": sha(text), "chars": len(text), "experiment": None,
                        "loads": {"CLAUDE.md": "Claude Code, every session", "AGENTS.md": "Codex, OpenCode, Cursor",
                                  "opencode.json": "OpenCode config"}.get(f.name, "Cursor, always-on rule")})
    return out


def load_catalog(path: Path | None = None) -> dict:
    p = path or CATALOG
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else {"entries": []}


def build(old: dict | None = None) -> dict:
    """Fresh deterministic entries, keeping accepted metadata; metadata for an older hash is marked stale."""
    old = load_catalog() if old is None else old
    prev = {e["id"]: e for e in old.get("entries", [])}
    out = []
    for e in entries():
        meta = prev.get(e["id"], {}).get("meta")
        if meta:
            meta = {**meta, "stale": meta.get("for_sha") != e["sha"]}
            e["meta"] = meta
        out.append(e)
    return {"version": 1, "note": "Generated by `hx context sync` (sw-vh75.3); `meta` is drafted by the local model "
                                  "and accepted with `hx context accept`.", "entries": out}


def write(cat: dict, path: Path | None = None) -> bool:
    p = path or CATALOG
    text = json.dumps(cat, indent=1, ensure_ascii=False) + "\n"
    if p.exists() and p.read_text(encoding="utf-8") == text:
        return False
    p.write_text(text, encoding="utf-8", newline="\n")
    return True


def needs_draft(cat: dict) -> list[dict]:
    """Entries with no metadata for their current hash and no draft for it either (gd-skills excluded:
    their front matter already says when to use them)."""
    out = []
    for e in cat["entries"]:
        if e["kind"] == "gd-skill":
            continue
        meta = e.get("meta") or {}
        if meta.get("for_sha") == e["sha"]:
            continue
        d = read_draft(e["id"])
        if d and d.get("for_sha") == e["sha"]:
            continue
        out.append(e)
    return out


# ---------------------------------------------------------------- drafts (local model)

def drafts_dir() -> Path:
    return data_dir() / "context" / "drafts"


def read_draft(eid: str) -> dict | None:
    p = drafts_dir() / f"{eid}.json"
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


DRAFT_PROMPT = """You map one piece of an AI coding agent's instructions onto a catalog record. The project is Simple War,
a Godot strategy game; the agents follow these instructions. Read the piece and reply with only this JSON:
{{"summary": "what it tells the agent, one sentence",
  "triggers": ["kinds of task where it matters", "..."],
  "category": "one of: environment, workflow, routing, architecture, commands, tracking, skill, guardrail, other",
  "depends_on": ["ids of other pieces it refers to, from this list: {ids}"],
  "guardrail": true or false (true only if it protects against damage: approvals, git safety, secrets, money)}}

Piece id: {id} (kind: {kind})
=== TEXT ===
{text}
"""


def entry_text(e: dict) -> str:
    p = REPO / e["path"] if e.get("path") else None
    return p.read_text(encoding="utf-8")[:6000] if p and p.exists() else ""


def draft(e: dict, ids: list[str], call) -> dict:
    """Ask the model for one entry's metadata (call(prompt) -> text); store and return the draft."""
    text = call(DRAFT_PROMPT.format(id=e["id"], kind=e["kind"], ids=", ".join(ids), text=entry_text(e)))
    data = None
    for m in re.finditer(r"\{.*\}", text, re.S):
        try:
            data = json.loads(m.group(0))
            break
        except ValueError:
            continue
    if not isinstance(data, dict):
        raise ValueError(f"no JSON in the model's reply: {text[:160]}")
    d = {k: data.get(k) for k in META_KEYS} | {"for_sha": e["sha"]}
    d["depends_on"] = [x for x in (d.get("depends_on") or []) if x in ids and x != e["id"]]
    drafts_dir().mkdir(parents=True, exist_ok=True)
    (drafts_dir() / f"{e['id']}.json").write_text(json.dumps(d, indent=1), encoding="utf-8")
    return d


def accept(ids: list[str] | None, by: str = "owner") -> list[str]:
    """Move current drafts into catalog.json (all when ids is None). Returns the accepted ids."""
    cat = build()
    done = []
    for e in cat["entries"]:
        if ids is not None and e["id"] not in ids:
            continue
        d = read_draft(e["id"])
        if d and d.get("for_sha") == e["sha"]:
            e["meta"] = {**{k: d.get(k) for k in META_KEYS}, "for_sha": e["sha"], "accepted_by": by, "stale": False}
            done.append(e["id"])
    write(cat)
    return done
