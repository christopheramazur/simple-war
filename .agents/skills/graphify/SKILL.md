---
name: graphify
description: Answer structural questions about Simple War's code (where is X defined, who calls it, what uses this class, how do A and B connect, what would a change affect) from the code knowledge graph with `hx graph`, before grepping or reading files. Covers GDScript (src/, tests/, addons/simple_war_tools/), the Python harness and the Markdown docs. Not for game design rules (read the GDD) or content data (data/ is not in the graph).
---

# Code knowledge graph (`hx graph`)

[graphify](https://github.com/Graphify-Labs/graphify) parses the repo with tree-sitter into `graphify-out/graph.json`:
classes, functions, signals, enums, calls, `extends`, `preload`, type uses and doc headings, each edge tagged
EXTRACTED (read from the source) or INFERRED (resolved across files by name). graphify has no GDScript support of its
own; `harness/tools/graphify_gd` adds it (an extractor plus a lazy patch, pinned to graphify 0.9.129).

## Setup (once per machine, then per checkout)

    harness/bin/hx graph install      # uv tool: pinned graphify + the GDScript extractor
    harness/bin/hx graph update       # build graphify-out/ (AST only, no LLM, about 15 s)

`graphify-out/` is not committed: each checkout and worktree builds its own. Run `hx graph update` after changing
code you will ask about again; a lookup builds the graph first when it is missing.

## Use it before grep

| Question | Command |
|---|---|
| Where is it defined? | `hx graph def NAME` |
| Who calls it? (callers of callers) | `hx graph callers NAME [--depth 3]` |
| What does it call? | `hx graph callees NAME` |
| What is this class connected to? | `hx graph explain NAME` |
| How do two things connect? | `hx graph path A B` |
| What would changing it touch? | `hx graph affected NAME` |
| Which tests exercise it? | `hx graph tests NAME` |
| Symbols of a file, with lines | `hx graph outline src/api/battle_session.gd` |
| Who preloads or imports a file? | `hx graph importers FILE` |
| The hubs everything goes through | `hx graph god-nodes` |
| A broad question across files | `hx graph query "how does a forced switch reach the arena screen"` |

Read raw files only for the lines these point to. Exit 3 means the name is ambiguous: the output lists the
candidates; repeat with `Class.method` or `FILE:NAME` (e.g. `src/api/event_text.gd:describe`).

## What it does not know

- **Dynamic calls:** `call("name")`, `Callable(self, "x")`, signal connections by string and `get_node` paths.
  An instance call `obj.method()` binds only when the method name is unique in the repo; `Type.static()` on a
  `class_name` binds reliably.
- **Data:** `data/` packages, scenes (`.tscn`) and the GD-Agentic-Skills library are left out (`.graphifyignore`).
- **Engine types** (Node, Vector2, ...) are not nodes.
- **INFERRED edges** are name matches: confirm one before relying on it for a refactor.

## The full graphify pipeline

`hx graph update` is the cheap, code-only build. graphify's own skill (`upstream/UPSTREAM.md`, references beside
it) also runs an LLM pass over docs and images and exports wikis and Obsidian vaults. That pass spends model tokens
through subagents: use it only when asked. Never configure a paid API key for it (AGENTS.md §6: ask first).

## Upgrading graphify

Bump `graphifyy` in `harness/tools/graphify_gd/pyproject.toml` and `PIN` in `harness/src/hx/commands/graph.py`,
run `hx graph install`, then `hx graph doctor` (it fails when a table the patch writes into has moved) and
`uv run --project harness pytest -q harness/tests/test_graphify_gd.py`. Refresh `upstream/` from
`graphify install --project` run in a scratch folder.
