+++
id = "commands-content"
order = 71
fixed = false
+++
## 7. Build & test: content and simulation tools
| Do | Command |
|---|---|
| UI tour (GDD 08 §8.8) | `harness/bin/hx ui tour [--variants 720,720@1.5,800] [--only menu,options] [--baseline DIR]` (PNGs plus a lint table per variant in `docs/design/ui-ux/shots/latest/<variant>/`; exit 1 on `outside`/`cut_text` at 720 or 800) |
| UI mock to PNG | `harness/bin/hx godot mock res://src/presentation/mocks/<name>_mock.gd` (opens a window briefly; writes `Game Design Document/Mocks/<name>.png`) |
| 3D models (props, sites, vehicles) | `harness/bin/hx forma eval --strict --critique --scene --out assets/models/<name>/<name>.glb --render assets/models/<name>/<name>.png assets/models/<name>/<name>.forma` (milliseconds; `hx forma spec` is the language reference; skill: `.agents/skills/forma/SKILL.md`) |
| Toolchain in one call | `harness/bin/hx do list`; `hx do sprite <name> "brief" --set wireframe=tank` (concept, Qwen4 picks a design, final frames); `hx do wireframe-body <name> "brief"` (Qwen4 writes a new pose-guide body); `hx do --resume <run>` after a stop |
| Local sprites (free, no cloud) | New designs from pose guides: `harness/bin/hx art concept --wireframe tank --append "desert tan"` (add `--dry-run` to see the settings only), then `hx art pick <concept> <design>`. Animated in eight directions (3D model painted locally, best quality): `harness/bin/hx art skin tank winter "white winter paint"` (10 to 12 minutes, background). Into a package: `hx art port <skin> <name> --package core`; soldiers with swappable kit: `hx art layers <skin>` (about 3 minutes, no GPU painting) then `port ... --layers`, and paste the weapon layer into the weapon template's `sprite_layer`. Remove or unify a marking on one part: `hx art touchup <skin> helmet "plain green, no orange"`, then `--keep` (`--check` lists where sides disagree; fix the words first). Walks: `harness/bin/hx art walk rust` (15 to 25 minutes, so run it in the background; the local model is off meanwhile, and `hx llm status` shows the lease); `hx art new <name> "outfit"`, `hx art join <name> passA=1003` (use the numbers on `choices.png`), `hx art list` |
| Local models and the GPU (who holds it, why a command waited) | `harness/bin/hx llm status` (servers, who started them, leases, VRAM); `hx llm profiles` (text, vision, comfy, blender-job in `harness/config/llm.toml`), `hx llm lease`, `hx llm start\|stop [PROFILE]`. In code: `hx.llm.call("text", messages, purpose=...)`, which leases the GPU through `hx.gpu` (refusals name the holder). `hx bonsai` is a deprecated alias |
| Harness runs (scenario × variant) | `harness/bin/hx sim run duel_crossroads --variant baseline --variant cautious --seeds 3` (results in `harness/data/sim.duckdb`; `hx sim report`) |
| Creature Arena tournament | `harness/bin/hx arena tourney [--format 2v2] [--mode teams\|pool] [--seeds 10] [--jobs 16] [--label NAME]` (both sides on autoplay, every pairing from both sides; matrix, game length, stalemates, landing kills and the research §7 targets; results in `harness/data/arena/`; `hx arena report [DIR]`; see `docs/design/arena/09-tournament-workshop.md`) |
| Pressure Lab sweep | `harness/bin/hx sim lab morale_drift` (labs in `data/sim/labs/`, tropes in `data/sim/tropes.json`) |
| AI factory evolution run | `harness/bin/hx factory run --generations 3 --seed 1 --intensity background` (`hx factory stop`, `hx factory resume`, `hx factory report`, `hx factory list`) |
| AI factory fitness of a batch | `harness/bin/hx sim fitness [--batch ID] [--spec default]` (criteria in `data/sim/criteria.json`, specs in `data/sim/fitness/`) |
