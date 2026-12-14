+++
id = "where-things-live"
order = 30
fixed = false
+++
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
| `harness/context/units/` | The source of these instructions, one unit per file; `AGENTS.md` is generated from them (`hx context build`). Edit a unit, never `AGENTS.md`. |
| `harness/` | Agent harness: the `hx` CLI, telemetry ledger, benchmarks. See `harness/README.md`; decisions and reasons are in `harness/DESIGN.md`. |
| `.agents/skills/` | Client-agnostic agent skills (`beads`; `forma` for 3D models, mirrored in `.claude/skills/`). |
| `harness/tools/forma/` | The pinned forma build (npm `forma-3d`) that `hx forma` runs; `node_modules` is not committed. |
| `harness/tools/graphify_gd/` | GDScript support for graphify, the code knowledge graph `hx graph` builds into `graphify-out/` (not committed; skill: `.agents/skills/graphify/SKILL.md`). |
