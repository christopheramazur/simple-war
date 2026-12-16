"""Session tagging (DESIGN.md §3, Q13; sw-lbm.17).

After a session ends, the worker builds a short digest (the human prompts from the raw transcript plus
ledger metrics) and has the routed tagger model (Bonsai, via hx delegate) assign kind / area /
complexity / outcome with a confidence. Friction is computed from the metrics, never judged.
A deterministic share of sessions is re-tagged by a stronger model; agreement measures the tagger.

Tags are raw records in data/raw/tags/<YYYYMM>.jsonl (the ledger stays derived); query them
with DuckDB read_json and join to the ledger on session_id.
"""

from __future__ import annotations

import hashlib
import json
import re
import tomllib
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

from hx import paths
from hx.paths import HARNESS_ROOT

TAXONOMY_FILE = HARNESS_ROOT / "config" / "taxonomy.toml"
PROMPT_CHARS = 600
MAX_PROMPTS = 6
REPLY_CHARS = 800


def taxonomy(path: Path | None = None) -> dict:
    return tomllib.loads((path or TAXONOMY_FILE).read_text(encoding="utf-8"))


def tags_dir() -> Path:
    return paths.data_dir() / "raw" / "tags"


def tagged_ids() -> set[tuple[str, str]]:
    """(session_id, role) pairs already tagged."""
    out = set()
    for f in tags_dir().glob("*.jsonl") if tags_dir().exists() else []:
        for line in f.read_text(encoding="utf-8").splitlines():
            if line.strip():
                r = json.loads(line)
                if r.get("valid"):
                    out.add((r["session_id"], r["role"]))
    return out


def is_audited(session_id: str, share: float) -> bool:
    h = int(hashlib.sha256(session_id.encode()).hexdigest()[:8], 16)
    return h % 1000 < share * 1000


# ---------------- digest ----------------

def _opencode_messages(raw_file: Path) -> list[dict]:
    rows = [json.loads(line) for line in raw_file.read_text(encoding="utf-8").splitlines() if line.strip()]
    return [r for r in rows if r.get("kind") == "message"]


def _is_opencode(raw_file: Path) -> bool:
    return raw_file.parent.name == "opencode"


def human_prompts(raw_file: Path) -> list[str]:
    if _is_opencode(raw_file):
        return [m["data"]["text"].strip() for m in _opencode_messages(raw_file)
                if m["type"] == "user" and (m["data"].get("text") or "").strip()]
    out = []
    for line in raw_file.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            r = json.loads(line)
        except ValueError:
            continue
        # Headless runs (claude -p, the autopilot) write user records with no origin; those are human prompts too.
        # Sub-agent prompts (isSidechain) are written by the parent agent, not the person.
        if (r.get("type") != "user" or r.get("isMeta") or r.get("isSidechain")
                or (r.get("origin") or {}).get("kind") not in (None, "human")):
            continue
        content = (r.get("message") or {}).get("content")
        if isinstance(content, list):
            content = "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
        if content and content.strip():
            out.append(content.strip())
    return out


PROBE_PROMPT = "reply with the single word ok."


def is_probe(raw_file: Path) -> bool:
    """A harness probe (sw-jljn): one human prompt, 'Reply with the single word ok.', started by the harness to
    check that a model answers. Not a person's session: never tagged, and left out of the accuracy count."""
    prompts = human_prompts(raw_file)
    return len(prompts) == 1 and prompts[0].strip().lower() == PROBE_PROMPT


def last_reply(raw_file: Path) -> str:
    """The final assistant text in the transcript: what the outcome is judged on."""
    if _is_opencode(raw_file):
        texts = ["\n".join(b.get("text", "") for b in m["data"].get("content") or [] if b.get("type") == "text")
                 for m in _opencode_messages(raw_file) if m["type"] == "assistant"]
        return next((x.strip() for x in reversed(texts) if x.strip()), "")
    last = ""
    for line in raw_file.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            r = json.loads(line)
        except ValueError:
            continue
        if r.get("type") == "assistant" and not r.get("isSidechain"):
            content = (r.get("message") or {}).get("content") or []
            text = "\n".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")
            if text.strip():
                last = text.strip()
    return last


EDIT_TOOLS = {"edit", "multiedit", "write", "notebookedit", "patch", "apply_patch"}  # claude-code and opencode names
SHELL_TOOLS = {"bash", "shell"}
PATH_ROOTS = ("src/", "data/", "harness/", "addons/", "tests/", ".claude/", ".agents/", "AGENTS.md",
              "GD-Agentic-Skills/", "Game Design Document/", "docs/")


def _rel_path(p: str) -> str:
    """Repo-relative spelling of an edited path, so the tagger sees 'harness/...' not 'C:\\Users\\...\\harness\\...'."""
    p = p.replace("\\", "/")
    hits = [(p.find("/" + root) + 1, root) for root in PATH_ROOTS if p.find("/" + root) >= 0]
    if p.startswith(PATH_ROOTS):
        return p
    return p[min(hits)[0]:] if hits else p


def _shell_heads(cmd: str) -> list[str]:
    """First two words of each command in a shell line (cd segments skipped): 'git commit', 'hx godot test'."""
    heads = []
    for seg in re.split(r"&&|\|\||;|\|", cmd or ""):
        words = seg.strip().split()
        if words and words[0] != "cd":
            heads.append(" ".join(words[:2]))
    return heads


def activity(raw_file: Path) -> dict:
    """Facts about what the session did, counted from the transcript (never judged): human turns, assistant
    text replies, files edited, shell command heads. Feeds the digest and the chat-abandoned rule."""
    human = len(human_prompts(raw_file))
    replies = 0
    files: list[str] = []
    cmds: Counter = Counter()

    def tool(name: str, inp: dict) -> None:
        n = (name or "").lower()
        if n in EDIT_TOOLS:
            path = inp.get("file_path") or inp.get("filePath") or inp.get("notebook_path") or inp.get("path")
            if isinstance(path, str) and path and _rel_path(path) not in files:
                files.append(_rel_path(path))
        if n in SHELL_TOOLS and isinstance(inp.get("command"), str):
            cmds.update(_shell_heads(inp["command"]))

    if _is_opencode(raw_file):
        for m in _opencode_messages(raw_file):
            if m["type"] != "assistant":
                continue
            content = m["data"].get("content") or []
            replies += any(b.get("type") == "text" and (b.get("text") or "").strip() for b in content)
            for b in content:
                if b.get("type") == "tool":
                    tool(b.get("name"), (b.get("state") or {}).get("input") or {})
    else:
        for line in raw_file.read_text(encoding="utf-8", errors="replace").splitlines():
            try:
                r = json.loads(line)
            except ValueError:
                continue
            if r.get("type") != "assistant":
                continue
            content = (r.get("message") or {}).get("content") or []
            if not r.get("isSidechain"):
                replies += any(isinstance(b, dict) and b.get("type") == "text" and (b.get("text") or "").strip()
                               for b in content)
            for b in content:
                if isinstance(b, dict) and b.get("type") == "tool_use":
                    tool(b.get("name"), b.get("input") or {})
    return {"human_turns": human, "assistant_replies": replies, "files": files, "commands": dict(cmds.most_common())}


def metrics(con, session_id: str) -> dict:
    q = lambda sql: con.execute(sql, [session_id]).fetchone()  # noqa: E731
    calls, first, last = q("SELECT count(*), min(ts), max(ts) FROM call WHERE session_id = ?")
    tools = con.execute("SELECT tool, count(*) n FROM tool_use WHERE session_id = ? GROUP BY 1 ORDER BY 2 DESC LIMIT 6",
                        [session_id]).fetchall()
    errors, denied = q("SELECT count(*) FILTER (WHERE is_error), count(*) FILTER (WHERE denied IS NOT NULL) "
                       "FROM tool_result WHERE session_id = ?")
    ev = dict(con.execute("SELECT kind, count(*) FROM event WHERE session_id = ? GROUP BY 1", [session_id]).fetchall())
    tasks = [r[0] for r in con.execute("SELECT DISTINCT task_id FROM session_task WHERE session_id = ?", [session_id]).fetchall()]
    n_tools = sum(n for _, n in tools)
    return {
        "calls": calls, "minutes": round((last - first).total_seconds() / 60, 1) if first and last else 0,
        "tools": {t: n for t, n in tools}, "tool_calls": n_tools, "tool_errors": errors, "denied": denied,
        "interrupts": ev.get("interrupt", 0), "api_errors": ev.get("api_error", 0),
        "compactions": ev.get("compaction", 0), "prompts": ev.get("prompt", 0), "tasks": tasks,
    }


def friction(m: dict) -> dict:
    """Computed, not judged: share of tool calls that failed plus weighted interruptions."""
    rate = (m["tool_errors"] + m["denied"]) / m["tool_calls"] if m["tool_calls"] else 0.0
    score = round(rate + 0.1 * m["interrupts"] + 0.05 * m["api_errors"] + 0.05 * m["compactions"], 3)
    return {"score": score, "tool_error_rate": round(rate, 3), "interrupts": m["interrupts"],
            "api_errors": m["api_errors"], "compactions": m["compactions"], "denied": m["denied"]}


def digest(prompts: list[str], m: dict, reply: str = "", act: dict | None = None) -> str:
    pick = prompts if len(prompts) <= MAX_PROMPTS else prompts[:MAX_PROMPTS - 1] + prompts[-1:]
    lines = [f"- {p[:PROMPT_CHARS]}" + ("…" if len(p) > PROMPT_CHARS else "") for p in pick]
    out = (f"User prompts ({len(prompts)} total, {len(pick)} shown):\n" + "\n".join(lines) +
           f"\n\nSession stats: {m['minutes']} min, {m['calls']} model calls, tools {m['tools']}, "
           f"{m['tool_errors']} tool errors, {m['interrupts']} interrupts, tasks {m['tasks'] or 'none'}.")
    if act:  # counted facts the tie-break rules refer to (sw-jljn)
        files = act["files"]
        shown = ", ".join(files[:8]) + (f" (+{len(files) - 8} more)" if len(files) > 8 else "")
        out += (f"\nActivity: {act['human_turns']} human turn(s), {act['assistant_replies']} assistant text "
                f"repl(ies), {len(files)} file(s) edited.")
        out += f"\nFiles edited: {shown or 'none'}."
        if act["commands"]:
            out += "\nShell commands: " + ", ".join(f"{c} x{n}" for c, n in list(act["commands"].items())[:8]) + "."
    return out + (f"\n\nFinal assistant reply (end):\n{reply[-REPLY_CHARS:]}" if reply else "")


# Tie-break rules for overlapping kinds (sw-jljn). The facts they test are in the digest's Activity lines.
TIE_BREAKS = (
    "Tie-break rules (use them when two kinds fit):\n"
    "- harness: only if every file edited is agent tooling (harness/, .agents/, .claude/, hooks, AGENTS.md). "
    "Game code or game data (src/, data/, addons/) makes it feature, bugfix or refactor instead.\n"
    "- ops: git, bd, builds, installs, environment, accounts or deploy chores (git log, git status, bd show, "
    "a build or install run) with no code change, even when nothing was edited.\n"
    "- research: reading and investigating (grep, head, cat, searches) with no files edited and no git, bd or "
    "build chores. Any code change makes it feature, bugfix or refactor.\n"
    "- chat: a question or conversation with no files edited and no shell work.\n"
    "- abandoned (outcome): one human turn and no assistant reply that resolves it.\n")


def prompt(tax: dict, dig: str) -> str:
    opts = lambda key: "\n".join(f"  {k}: {v}" for k, v in tax[key].items())  # noqa: E731
    return (
        "Tag this coding-agent session for a game project (Godot game 'Simple War' plus its agent harness).\n\n"
        f"kind (pick one):\n{opts('kind')}\n\noutcome (pick one):\n{opts('outcome')}\n\n"
        f"complexity (1-5):\n{opts('complexity')}\n\n"
        f"{TIE_BREAKS}\n"
        "area: 2-4 words naming the system worked on (e.g. 'benchmark routing', 'combat UI').\n"
        "confidence: 0.0-1.0, how sure you are of kind and outcome.\n\n"
        f"{dig}\n\n"
        'Output only JSON: {"kind": "...", "area": "...", "complexity": N, "outcome": "...", "confidence": X}')


def apply_rules(tag: dict, act: dict) -> dict:
    """Deterministic part of the tie-break rules: a chat with one human turn and no assistant reply is abandoned.
    Applied to the tagger only; the audit stays an independent check of it."""
    if tag.get("kind") == "chat" and act["human_turns"] == 1 and act["assistant_replies"] == 0:
        tag = {**tag, "outcome": "abandoned", "rule": "chat-abandoned"}
    return tag


def parse(text: str, tax: dict) -> tuple[dict, str | None]:
    """(tag fields, problem or None)."""
    m = re.search(r"\{.*\}", text or "", re.S)
    if not m:
        return {}, "no JSON object"
    try:
        d = json.loads(m.group(0))
    except ValueError as e:
        return {}, f"bad JSON: {e}"
    tag = {"kind": str(d.get("kind", "")).strip().lower(), "area": str(d.get("area", "")).strip()[:60],
           "complexity": d.get("complexity"), "outcome": str(d.get("outcome", "")).strip().lower(),
           "confidence": d.get("confidence")}
    if tag["kind"] not in tax["kind"]:
        return tag, f"kind {tag['kind']!r} not in taxonomy"
    if tag["outcome"] not in tax["outcome"]:
        return tag, f"outcome {tag['outcome']!r} not in taxonomy"
    try:
        tag["complexity"] = int(tag["complexity"])
        tag["confidence"] = max(0.0, min(1.0, float(tag["confidence"])))
    except (TypeError, ValueError):
        return tag, "complexity/confidence not numbers"
    if not 1 <= tag["complexity"] <= 5:
        return tag, "complexity out of range"
    return tag, None


# ---------------- tagging ----------------

def _write(row: dict) -> None:
    d = tags_dir()
    d.mkdir(parents=True, exist_ok=True)
    with (d / f"{datetime.now(timezone.utc):%Y%m}.jsonl").open("a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(row) + "\n")


def find_raw(session_id: str) -> Path | None:
    from hx.importers import claude_code, opencode
    oc = opencode.raw_root() / f"{session_id}.jsonl"
    return oc if oc.exists() else next(claude_code.raw_root().glob(f"*/{session_id}.jsonl"), None)


def tag_session(session_id: str, con=None, tax: dict | None = None, delegate_run=None, audit_call=None,
                force: bool = False) -> list[dict]:
    """Tag one session (and audit it if it's in the audit share). Returns the rows written."""
    from hx import delegate, ledger
    tax = tax or taxonomy()
    done = set() if force else tagged_ids()
    raw = find_raw(session_id)
    if raw is None:
        raise FileNotFoundError(f"no raw transcript for {session_id} (run hx ingest)")
    if is_probe(raw):  # sw-jljn: harness probes are not sessions anyone tags or audits
        return []
    own = con is None
    con = con or ledger.read_only()
    try:
        m = metrics(con, session_id)
    finally:
        if own:
            con.close()
    act = activity(raw)
    dig = digest(human_prompts(raw), m, last_reply(raw), act)
    text = prompt(tax, dig)
    base = {"session_id": session_id, "taxonomy_version": tax["version"], "friction": friction(m),
            "minutes": m["minutes"], "calls": m["calls"], "tasks": m["tasks"]}
    rows = []
    if (session_id, "tagger") not in done:
        out = (delegate_run or delegate.run)(text, tax["tag_level"], tax["tag_class"], None)
        tag, problem = parse(out.text, tax) if not out.escalate else ({}, "escalated: no tagger available")
        if problem is None:
            tag = apply_rules(tag, act)
        rows.append({**base, **tag, "role": "tagger", "model": out.model, "valid": problem is None,
                     "problem": problem, "ts": datetime.now(timezone.utc).isoformat(timespec="seconds")})
    tagger_tag = rows[0] if rows and rows[0]["valid"] else {}
    priority = tagger_tag.get("outcome") == "partial" or base["friction"]["score"] >= tax.get("audit_friction", 0.3)
    if (priority or is_audited(session_id, tax["audit_share"])) and (session_id, "audit") not in done:
        from hx.bench import adapters
        call = audit_call or adapters.call
        reply = call({"adapter": "claude-cli", "model": tax["audit_model"]}, delegate.SYSTEM, text, 300)
        tag, problem = parse(reply.text, tax) if not reply.error else ({}, reply.error[:200])
        rows.append({**base, **tag, "role": "audit", "model": tax["audit_model"], "valid": problem is None,
                     "problem": problem, "ts": datetime.now(timezone.utc).isoformat(timespec="seconds")})
    for r in rows:
        _write(r)
    return rows


def untagged_sessions(con) -> list[str]:
    """Sessions with no tagger row, harness probes excluded (sw-jljn)."""
    done = {sid for sid, role in tagged_ids() if role == "tagger"}
    ids = [r[0] for r in con.execute("SELECT session_id FROM session ORDER BY session_id").fetchall()]
    out = []
    for s in ids:
        if s in done:
            continue
        raw = find_raw(s)
        if raw is None or not is_probe(raw):
            out.append(s)
    return out


UNTAGGED_MIN_CALLS = 20   # a session with more calls than this and no kind tag is a coverage gap
UNTAGGED_GRACE_S = 12 * 3600  # sessions active more recently than this may still be running


def untagged_busy(con, since=None, min_calls: int = UNTAGGED_MIN_CALLS, grace_s: float = UNTAGGED_GRACE_S,
                  now: float | None = None) -> list[dict]:
    """Finished-looking sessions (idle for grace_s) with more than min_calls calls and no valid tagger row.

    This is the loud check for sw-j41: a week of calls with an empty sessions_by_kind means the tag path
    (session_end -> tag_session job -> tags jsonl) is dropping sessions."""
    import time
    now = time.time() if now is None else now
    done = {sid for sid, role in tagged_ids() if role == "tagger"}
    sql = "SELECT session_id, count(*), epoch(max(ts)) FROM call GROUP BY 1"
    args: list = []
    if since is not None:
        sql += " HAVING max(ts) >= ?"
        args = [since.replace(tzinfo=None)]
    return [{"session": sid[:14], "calls": n} for sid, n, last in
            sorted(con.execute(sql, args).fetchall(), key=lambda r: -r[1])
            if n > min_calls and sid not in done and now - last >= grace_s]


MIN_AUDIT_PAIRS = 8  # fewer pairs than this and an agreement figure says little


def probe_session_ids(session_ids) -> set[str]:
    """The harness probe sessions among these ids (their transcripts are read; probes are excluded from accuracy)."""
    out = set()
    for s in set(session_ids):
        raw = find_raw(s)
        if raw is not None and is_probe(raw):
            out.add(s)
    return out


def accuracy(rows: list[dict], exclude: set[str] = frozenset()) -> dict:
    """Agreement between tagger and audit on sessions that have both (valid) tags.

    `exclude` drops sessions (probes, sw-jljn). Adds `insufficient_sample` when pairs < MIN_AUDIT_PAIRS and lists
    the disagreeing sessions."""
    by: dict[str, dict] = {}
    for r in rows:
        if r.get("valid") and r["session_id"] not in exclude:
            by.setdefault(r["session_id"], {})[r["role"]] = r
    pairs = [(v["tagger"], v["audit"]) for v in by.values() if "tagger" in v and "audit" in v]
    if not pairs:
        return {"pairs": 0, "insufficient_sample": True}
    n = len(pairs)
    off = [{"session": t["session_id"][:14], "tagger": [t["kind"], t["outcome"], t["complexity"]],
            "audit": [a["kind"], a["outcome"], a["complexity"]]}
           for t, a in pairs if t["kind"] != a["kind"] or t["outcome"] != a["outcome"]
           or abs(t["complexity"] - a["complexity"]) > 1]
    return {"pairs": n, "insufficient_sample": n < MIN_AUDIT_PAIRS, "disagreements": off,
            "kind_agree": round(sum(t["kind"] == a["kind"] for t, a in pairs) / n, 3),
            "outcome_agree": round(sum(t["outcome"] == a["outcome"] for t, a in pairs) / n, 3),
            "complexity_within_1": round(sum(abs(t["complexity"] - a["complexity"]) <= 1 for t, a in pairs) / n, 3)}


def read_rows() -> list[dict]:
    rows = []
    for f in sorted(tags_dir().glob("*.jsonl")) if tags_dir().exists() else []:
        rows += [json.loads(line) for line in f.read_text(encoding="utf-8").splitlines() if line.strip()]
    return rows
