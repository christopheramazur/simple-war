+++
id = "commands-core"
order = 70
fixed = false
+++
## 7. Build & test (Git Bash, from the repo root)
| Do | Command |
|---|---|
| Orient | `hx status` |
| Check toolchain and secrets | `hx doctor` |
| Spend and usage report | `hx report` (`--since all`, `--html --open`); the ledger updates after every turn |
| Open the editor | `./Godot_v4.7.2-stable_win64.exe` |
| Import + script check | `hx godot check` (errors only; `--no-import` to parse scripts only); parse plus a ClassDB lint for calls to methods a natively typed variable lacks, e.g. `to_global` on a `Control`; untyped receivers are still only caught by the test gate). `harness/` and `GD-Agentic-Skills/` carry a `.gdignore` |
| Game tests | `hx godot test` (GUT summary and failures); a subset: `--dir tests/sim`, `--file <script>`, `--select <script name>`, `--test <test name>`; a test that must break for now goes in `tests/quarantine.json` with why and the bead that restores it (still runs and is reported; a listed test that passes again is flagged); writing tests: see `testing-patterns` |
| Code knowledge graph | `hx graph update` (after `hx graph install` once per machine), then `hx graph def NAME`, `callers NAME [--depth 3]`, `callees`, `explain`, `path A B`, `affected`, `tests`, `outline FILE`, `query "question"` (graphify + GDScript; skill: `.agents/skills/graphify/SKILL.md`) |
| Search with context | `hx find <regex> [path ...] [-C N] [--max N] [--glob '*.gd']` (bounded `file:line: text` plus context; use instead of chaining `grep` and `sed -n`) |
| List and find by name | `hx scan <dir> [--depth N] [--name GLOB]...` (entries plus case-insensitive name matches in one call; replaces `ls && find`) |
| Read a line range plus files | `hx slice <path>:<a>-<b> [--also <path>[:a-b]]...` (numbered lines, bounded; replaces `sed -n a,bp && cat`) |
| Worktree peek | `hx wt-status [path] [--limit N]` (top-level entries plus `git status --short` in one call; replaces `ls dir; git -C dir status --short`) |
| Clean up worktrees | `hx worktree clean [--apply]` (finished ones only), `hx worktree remove <path>`; folder, git record and uv cache entries |
| Check some scripts | `hx godot check src/a.gd src/b.gd` (parse only, no import) |
| Run one scene or script headless | `hx godot run <scene.tscn \| script.gd> [--quit-after N] [-- args]` (errors plus the output tail; `--editor` loads editor plugins). Don't call the Godot exe directly |
| Wait for a background run | To wait for a background run, use `hx wait <file> --contains REGEX --tail N --timeout S` or `hx wait --pid N` instead of polling with sleep, cat or until-loops |
| Harness tests | `cd ~/harness && uv run pytest -q` |
