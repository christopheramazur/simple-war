+++
id = "commands-core"
order = 70
fixed = false
+++
## 7. Build & test (Git Bash, from the repo root)
| Do | Command |
|---|---|
| Orient | `harness/bin/hx status` |
| Check toolchain and secrets | `harness/bin/hx doctor` |
| Spend and usage report | `harness/bin/hx report` (`--since all`, `--html --open`); the ledger updates after every turn |
| Open the editor | `./Godot_v4.7.2-stable_win64.exe` |
| Import + script check | `harness/bin/hx godot check` (errors only; `--no-import` to parse scripts only); parse plus a ClassDB lint for calls to methods a natively typed variable lacks, e.g. `to_global` on a `Control`; untyped receivers are still only caught by the test gate). `harness/` and `GD-Agentic-Skills/` carry a `.gdignore` |
| Game tests | `harness/bin/hx godot test` (GUT summary and failures); a subset: `--dir tests/sim`, `--file <script>`, `--select <script name>`, `--test <test name>`; writing tests: see `testing-patterns` |
| Code knowledge graph | `harness/bin/hx graph update` (after `hx graph install` once per machine), then `hx graph def NAME`, `callers NAME [--depth 3]`, `callees`, `explain`, `path A B`, `affected`, `tests`, `outline FILE`, `query "question"` (graphify + GDScript; skill: `.agents/skills/graphify/SKILL.md`) |
| Search with context | `harness/bin/hx find <regex> [path ...] [-C N] [--max N] [--glob '*.gd']` (bounded `file:line: text` plus context; use instead of chaining `grep` and `sed -n`) |
| List and find by name | `harness/bin/hx scan <dir> [--depth N] [--name GLOB]...` (entries plus case-insensitive name matches in one call; replaces `ls && find`) |
| Read a line range plus files | `harness/bin/hx slice <path>:<a>-<b> [--also <path>[:a-b]]...` (numbered lines, bounded; replaces `sed -n a,bp && cat`) |
| Worktree peek | `harness/bin/hx wt-status [path] [--limit N]` (top-level entries plus `git status --short` in one call; replaces `ls dir; git -C dir status --short`) |
| Check some scripts | `harness/bin/hx godot check src/a.gd src/b.gd` (parse only, no import) |
| Run one scene or script headless | `harness/bin/hx godot run <scene.tscn \| script.gd> [--quit-after N] [-- args]` (errors plus the output tail; `--editor` loads editor plugins). Don't call the Godot exe directly |
| Harness tests | `uv run --project harness pytest -q` |
