+++
id = "request-routing"
order = 40
fixed = false
+++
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
| Agent harness / tooling / metrics | `~/harness/README.md`, `~/harness/DESIGN.md` | Editing `~/harness/data/` by hand |
