# Quality pass, December 2026: audit

**Goal (owner, 2026-12-25):** make the game feel better to play and look better, identify major issues, weigh remediation options, then update the design documents to match. Changes must be structural (data, stats models, settings, shared components), not spot fixes.

**How this was looked at:** the UI tour at 1920×1080 (menus, story, a full AI-vs-AI skirmish, arena, replay), new mid-playback stops in the tour, a fog mask dump, the code, and the sim harness. Baseline: branch point `afb0c6d6`, full test suite green.

Severity: **A** hurts every session, **B** often noticed, **C** polish.

## Overworld: movement, sight and fog
| # | Sev | Finding | Evidence |
|---|---|---|---|
| O1 | A | A turn's reach is longer than sight. A field commander moves 5 hexes on plains and 10 on road but sees 4; an outrider 8 to 16 but sees 5. | `overworld.json`: 50 / 80 movement points, base cost 10, road 5, sight 4 / 5 |
| O2 | A | Playback draws the end-of-turn state from its first frame: fog jumps ahead of the walkers, caches vanish and sites change owner before anyone arrives. | `war_room.gd` `_show_turn` merges `"obs": after`; tour stop `playback_overworld_5` |
| O3 | A | The camera does not follow a turn: the moving commander leaves the screen by 45% of the playback. | tour stop `playback_overworld_45` |
| O4 | A | Backtracking is built in: sites are taken only by standing on them, hiring needs a commander back at a village, and caravans (3 hexes a turn) are slower than the army they reinforce. | GDD 02 §2.9; fog dump: the AI walks 7,4 → 4,7 → 7,5 |
| O5 | B | Nothing is known beyond sight, so routes are planned blind into lakes and hills. | GDD 02 "unexplored hexes as open ground" |
| O6 | B | Remembered hexes between two sight discs read as dark holes in bright ground. | fog dump, turn 1 |
| O7 | B | The minimap and the main view disagree during playback (one shows the start of the turn, the other the end). | tour stop `playback_overworld_5` |
| O8 | B | The camera moves in whole hexes (`camera_plot` is a hex index) and nothing eases. | `view_contexts.gd` |

## Identity and information
| # | Sev | Finding | Evidence |
|---|---|---|---|
| I1 | A | Commanders are "Commander 0", "Commander 2"; sites have no names. | Commanders panel, events, hex card |
| I2 | B | Events use `(6,1)` where GDD 08 §8.3 asks for place names. | Events panel |
| I3 | B | The difficulty picker shows the profile's internal name ("Utility"). | skirmish setup |
| I4 | B | The hex card covers the route's movement cost, and is drawn over an open dialogue. | tour stops `war_room_turn_6`, `story_after_dialogue` |
| I5 | B | The Selection panel is a wall of text with cut-off labels ("Call here: garrison at (1,4) (2 squ…"). | tour stop `war_room_turn_6` |
| I6 | C | Skirmish setup has no map preview (GDD 08 §8.5 asks for one). | skirmish setup |

## Look and sound
| # | Sev | Finding | Evidence |
|---|---|---|---|
| L1 | A | The game is silent: no audio stream, bus or volume setting anywhere. | search of `src`, `data`, `project.godot` |
| L2 | B | The battlefield floats in a black window: the field covers about 39% of the area between the top bar and the hint line, the rest is black or panels. | tour stop `battle2_all_selected`, measured on the 1920×1080 shot |
| L3 | B | Overworld ground is one flat green with a hard grid; hills, forest and water have little relief. | war room stops |
| L4 | C | Battle terrain reads as rectangles with ragged edges. | battle stops |

## Tooling
| # | Sev | Finding | Evidence |
|---|---|---|---|
| T1 | A | The UI tour stopped at the first battle on `main` (`WarRoom.planning` moved to `BattleScreen`), so battles had no visual coverage. **Fixed.** | tour log |
| T2 | B | The tour never looked at a turn playing out. **Overworld fixed** (`playback_overworld_*`); the `playback_battle_*` stops were added too but the tour misses them (`playing()` is false when it gets there). | `ui_tour.gd` |
| T3 | B | No metric describes how overworld play feels. | `sim_metrics.gd` |
