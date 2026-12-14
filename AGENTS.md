# Simple War — Agent Instructions

Canonical instructions for every agent client (Claude Code reads this via `CLAUDE.md` → `@AGENTS.md`; Codex and OpenCode read it directly). Read the `#`/`##` headings first, then only the sections your task needs.

## 1. Environment
- **OS:** Windows 11. **Repo root:** `C:/Users/chris/Documents/simple-war`.
- **Shell:** use **Git Bash** (the Bash tool) by default; output compression and command metrics only apply there. Use PowerShell only for Windows-only operations.
- **Godot 4.7.2:** `Godot_v4.7.2-stable_win64.exe` (editor) and `Godot_v4.7.2-stable_win64_console.exe` (headless) at the repo root.
- **Main scene:** `res://src/presentation/main_menu/main_menu.tscn`: Story (the Angelfall slice, `src/presentation/angelfall/angelfall.tscn`, M4) Skirmish against an AI controller profile on a skirmish map, Creature Arena (`src/presentation/arena/creature_arena.tscn`: recruit a lineup of creatures, then fight an AI handler turn by turn), the Map editor (the War Data screen on its Maps tab), or the arena workshop (Tools): the behaviour workshop listing only the arena scenarios (`component` "arena"). Options (display and turn playback, saved in `user://settings.cfg`) open from the menu and the war room. The replay viewer and the war room demo run standalone (F6).

## 2. Start of every session
1. `harness/bin/hx status`: branch, dirty files, Godot version, autoloads, in-progress and ready tasks.
2. Pick or confirm a task, then **claim it before working**: `bd update <id> --claim`. Run `bd close <id>` when done.
   Telemetry assigns token spend to tasks from these two commands, so unclaimed work counts as `(none)`.
3. Read only what the task needs (§4).

## 3. Where things live
| Path | What it is |
|---|---|
| `Game Design Document/` | The **GDD**: the authority on game design. Start at its `README.md` (nine documents; `History/` is superseded reference). |
| `GD-Agentic-Skills/godot-skill-distillation.md` | **Godot rules for this project.** Read §1 (architecture), §10 (NEVER list), §14 (top 10) before writing engine code; §12 routes you to skill modules. |
| `GD-Agentic-Skills/skills/godot-*/` | Skill modules (`SKILL.md`, `references/`, `scripts/`). Load **only** the module §12 names, never all of them. |
| `data/` | Content packages (official content uses the mod package format). Schema: GDD `03 Data Model.md`. Gameplay data lives here, not in scenes. The old `data/defaults` JSON is archived in `Game Design Document/History/data/`. |
| `src/` | Game code (`.gd` + `.tscn`). |
| `addons/` | `dialogic`, `gut` (tests), `custom_graph_editor`, `guide`, `simple_war_tools` (ours: the War Data editor screen, with the Maps tab that paints battle maps and the World maps tab for overworld maps). Update this row when adding or removing addons. |
| `%APPDATA%/Godot/app_userdata/Simple War/saves/` | Saved games (`MatchDriver.save_game`; `autosave.sav` is rewritten every turn of a game started from the menu). |
| `%APPDATA%/Godot/app_userdata/Simple War/matches/` | Match logs of games played in the war room (`log.md` per turn, `match.sav` replayable); read these to review a playtest. |
| `harness/` | Agent harness: the `hx` CLI, telemetry ledger, benchmarks. See `harness/README.md`; decisions and reasons are in `harness/DESIGN.md`. |
| `.agents/skills/` | Client-agnostic agent skills (`beads`; `forma` for 3D models, mirrored in `.claude/skills/`). |
| `harness/tools/forma/` | The pinned forma build (npm `forma-3d`) that `hx forma` runs; `node_modules` is not committed. |
| `harness/tools/graphify_gd/` | GDScript support for graphify, the code knowledge graph `hx graph` builds into `graphify-out/` (not committed; skill: `.agents/skills/graphify/SKILL.md`). |

## 4. Classify the request, then read only this
`dist` = `GD-Agentic-Skills/godot-skill-distillation.md`. Skill names below are `GD-Agentic-Skills/skills/godot-<name>/`.

| Request | Start here | Avoid |
|---|---|---|
| Game design / how the game works | GDD | Engine skill scripts |
| Architecture rules / never-dos | `dist` §1, §10, §14 | Reading whole skill modules |
| Where code lives, who calls what, what a change touches | `hx graph def\|callers\|explain\|path\|affected` (`.agents/skills/graphify/SKILL.md`) | Grepping the whole tree first |
| Build a system / feature | `dist` §12 → the one named module; GDD for the rules | Absolute `$`/`get_node` paths; UI holding state |
| Author content (squads, units, attacks, campaigns, maps) | GDD `03 Data Model.md`, then `data/` | Data in the scene tree |
| Model a prop or hard-surface object (3D mesh, `.glb`) | `.agents/skills/forma/SKILL.md` | Blender for modelling (it stays only for unit sprites, `hx art skin`) |
| UI / combat window / tabs / minimap | GDD `08 UI and UX.md`, `dist` §4; check with the UI tour (GDD 08 §8.8) | Wiring buttons straight to gameplay; `STOP` on transparent containers |
| Multiplayer / ranked | `dist` §6 + `multiplayer-networking`, `server-architecture` | Trusting the client; JSON on the wire |
| Save / load | `dist` §7 + `save-load-systems` | Saving whole `Node`s; JSON for typed data |
| Isometric camera / 2D-in-3D | `dist` §5 + `camera-systems`, `adapt-2d-to-3d` | Linear zoom; per-frame position set |
| Performance | `dist` §9, §10 + `performance-optimization` | Optimizing before profiling |
| Mods / Workshop | `dist` §8 | Executing untrusted `.gd` |
| Tests | `testing-patterns` (GUT is installed) | — |
| Build / export | `export-builds` | — |
| Agent harness / tooling / metrics | `harness/README.md`, `harness/DESIGN.md` | Editing `harness/data/` by hand |

## 5. Non-negotiable game architecture
1. **Who owns what:** for every state variable, know who owns it, who may change it (the owner, via a public method), and who must hear about it (a signal). If you can't answer all three, there's a coupling problem.
2. **Layer cake:** presentation ← logic ← data (Resources) ← infrastructure (autoloads). Presentation never mutates data. Signals travel up.
3. **A scoped signal bus per combat.** The global bus is for lifecycle only (`match_started`, `match_ended`).
4. **`RefCounted` for logic packets, `Resource` for data, `Node` only for spatial or per-frame work.** In practice gameplay data is JSON content packages (`data/packages/`) compiled into packed arrays at load, never `Resource` files or scenes; that is what makes Workshop mods possible without running code.
5. **Determinism:** same inputs plus same seed gives the same result. Ranked multiplayer depends on it.
6. **F6 principle:** every scene runs standalone.

## 6. Working rules
- **Agents may change things freely**, including commits and `git push` to `origin`. Never force-push or rewrite history.
- **Ask the user first** for any of these:
  - spending money or raising any budget in `harness/config/`
  - deleting ledger, transcript or tracker history
  - publishing or posting anything externally
  - changing this list
- **Work autonomously through the backlog.** When a task is done: run the tests, `bd close` it, commit, push, then claim the next `bd ready` task and keep going without asking.
  - Stop and ask only for one of these:
    - billing or funding
    - guardrails (the list above, secrets, safety)
    - a blocking design decision that the GDD and `harness/DESIGN.md` don't settle
    - work only the user can do (accounts, logins)
  - Otherwise make the call, record it in the task notes, and move on.
- **Tools over tokens:** prefer an `hx` verb to an ad-hoc command, and keep command output short (`| head`, `--short`, `-q`). If you repeat the same multi-step command, file a task to make it an `hx` verb.
- **Data as data.** UI emits signals and the simulation listens; UI never holds game state.
- **Composition over deep inheritance:** refactor beyond 3 levels.
- **Experiments are cheap**, as long as there's a way to roll back.
- **Stuck:** search the web to simplify the problem. If a web tool fails, don't retry the same query or URL. Try another source once, then use local docs (GDD, `GD-Agentic-Skills/`) or ask the user.
- **Long sessions:** at each milestone, record goal, decisions, next step and blockers with `hx task note <id> "…"`.
  - **Checkpoint before compaction:** when the context is about 70% full, or a compaction looks imminent, first write a short checkpoint to the claimed task with `hx task note <id> "CHECKPOINT: goal; files touched; failing tests; next step"`. After a compaction, read that note first (`hx task show <id>`) instead of re-deriving the context.
  - After about 2 compactions in one session, or near the context limit, write that hand-off and continue in a fresh session that starts from the note.
  - A blocked task always gets its blocker written down.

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
| UI tour (GDD 08 §8.8) | `harness/bin/hx ui tour [--variants 720,720@1.5,800] [--only menu,options] [--baseline DIR]` (PNGs plus a lint table per variant in `docs/design/ui-ux/shots/latest/<variant>/`; exit 1 on `outside`/`cut_text` at 720 or 800) |
| UI mock to PNG | `harness/bin/hx godot mock res://src/presentation/mocks/<name>_mock.gd` (opens a window briefly; writes `Game Design Document/Mocks/<name>.png`) |
| 3D models (props, sites, vehicles) | `harness/bin/hx forma eval --strict --critique --scene --out assets/models/<name>/<name>.glb --render assets/models/<name>/<name>.png assets/models/<name>/<name>.forma` (milliseconds; `hx forma spec` is the language reference; skill: `.agents/skills/forma/SKILL.md`) |
| Local sprites (free, no cloud) | New designs from pose guides: `harness/bin/hx art concept --wireframe tank --append "desert tan"` (add `--dry-run` to see the settings only), then `hx art pick <concept> <design>`. Animated in eight directions (3D model painted locally, best quality): `harness/bin/hx art skin tank winter "white winter paint"` (10 to 12 minutes, background). Into a package: `hx art port <skin> <name> --package core`; soldiers with swappable kit: `hx art layers <skin>` (about 3 minutes, no GPU painting) then `port ... --layers`, and paste the weapon layer into the weapon template's `sprite_layer`. Remove or unify a marking on one part: `hx art touchup <skin> helmet "plain green, no orange"`, then `--keep` (`--check` lists where sides disagree; fix the words first). Walks: `harness/bin/hx art walk rust` (15 to 25 minutes, so run it in the background; the local model is off meanwhile); `hx art new <name> "outfit"`, `hx art join <name> passA=1003` (use the numbers on `choices.png`), `hx art list` |
| Local models and the GPU (who holds it, why a command waited) | `harness/bin/hx llm status` (servers, who started them, leases, VRAM); `hx llm profiles` (text, vision, comfy, blender-job in `harness/config/llm.toml`), `hx llm lease`, `hx llm start\|stop [PROFILE]`. In code: `hx.llm.call("text", messages, purpose=...)`, which leases the GPU through `hx.gpu` (refusals name the holder). `hx bonsai` is a deprecated alias |
| Harness runs (scenario × variant) | `harness/bin/hx sim run duel_crossroads --variant baseline --variant cautious --seeds 3` (results in `harness/data/sim.duckdb`; `hx sim report`) |
| Creature Arena tournament | `harness/bin/hx arena tourney [--format 2v2] [--mode teams\|pool] [--seeds 10] [--jobs 16] [--label NAME]` (both sides on autoplay, every pairing from both sides; matrix, game length, stalemates, landing kills and the research §7 targets; results in `harness/data/arena/`; `hx arena report [DIR]`; see `docs/design/arena/09-tournament-workshop.md`) |
| Pressure Lab sweep | `harness/bin/hx sim lab morale_drift` (labs in `data/sim/labs/`, tropes in `data/sim/tropes.json`) |
| AI factory evolution run | `harness/bin/hx factory run --generations 3 --seed 1 --intensity background` (`hx factory stop`, `hx factory resume`, `hx factory report`, `hx factory list`) |
| AI factory fitness of a batch | `harness/bin/hx sim fitness [--batch ID] [--spec default]` (criteria in `data/sim/criteria.json`, specs in `data/sim/fitness/`) |
| Harness tests | `uv run --project harness pytest -q` |
| Headless Claude on the backlog | `harness/bin/hx autopilot start` (`stop`, `status`, `run --once`); one bead at a time inside the Claude plan's 5-hour and weekly limits, caps in `harness/config/autopilot.toml` |
| Owner's inbox | `harness/bin/hx human` (interactive; `--list`; `answer <id> "text" --then release\|close\|note`): beads labelled `needs-human`, `human` or `autopilot-blocked`; an answer goes to the bead notes, beads it names, the beads it blocks (on close) and `docs/owner-answers.md`, and release resets autopilot's attempts. Agents: label a bead `needs-human` to ask the owner |

## 8. Task tracking
Use `harness/bin/hx task ready|show|claim|close|new|note`: it's the tracker interface, so the tracker can be swapped. The two blocks below are generated by `bd` (what `hx task` runs today). Leave their marker comments intact. Running `bd` directly is fine (agents do, far more often than `hx task`); `hx task` is only the swap-point wrapper, and `hx mine` skips `bd` and read-only git/listing commands.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:46cd31e7 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```powershell
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```powershell
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   bd dolt push
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->

<!-- BEGIN BEADS CODEX SETUP: generated by bd setup codex -->
## Beads Issue Tracker

Use Beads (`bd`) for durable task tracking in repositories that include it. Use the `beads` skill at `.agents/skills/beads/SKILL.md` (project install) or `~/.agents/skills/beads/SKILL.md` (global install) for Beads workflow guidance, then use the `bd` CLI for issue operations.

### Quick Reference

```bash
bd ready                # Find available work
bd show <id>            # View issue details
bd update <id> --claim  # Claim work
bd close <id>           # Complete work
bd prime                # Refresh Beads context
```

### Rules

- Use `bd` for all task tracking; do not create markdown TODO lists.
- Run `bd prime` when Beads context is missing or stale. Codex 0.129.0+ can load Beads context automatically through native hooks; use `/hooks` to inspect or toggle them.
- Keep persistent project memory in Beads via `bd remember`; do not create ad hoc memory files.

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.
<!-- END BEADS CODEX SETUP -->
