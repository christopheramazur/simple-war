# Quality pass, December 2026: working log

Branch `quality-pass-2026-12` (from `afb0c6d6`). Autopilot was stopped for the pass (`hx autopilot start` turns it back on). Its 400-seed `sw-upjh` batch was left running in its own worktree.
The staged `.claude/settings.json` change is the owner's: never commit it from here.

## Measuring
- `OverworldFeel` (`src/api/overworld_feel.gd`) adds `feel.*` rows to every overworld harness run: blind steps, outrun moves, backtracking, surprises, idle turns, sites per 100 steps.
- Use many seeds on `skirmish_seeded` only. `skirmish_mirror` and `test_vale` play the same game whatever the seed.

### Baseline (2026-12-25, utility AI on both sides)
| Map | steps a move | outrun % | blind % | revisit % | surprise % | sites per 100 steps | first contact | turns |
|---|---|---|---|---|---|---|---|---|
| skirmish_seeded (8 seeds) | 4.1 | 40.5 | 7.6 | 13.4 | 39.1 | 14.8 | 2.4 | 12.0 |
| skirmish_mirror | 3.9 | 43.8 | 4.8 | 29.0 | 0 | 11.3 | 4 | 16 |
| test_vale | 4.1 | 50.0 | 12.1 | 12.1 | 0 | 0.4 | 1 | 10 |

## Plan (order of work)
1. **Overworld sight and pace (O1, O4, O5, O6).** Options to try, all as data on existing models:
   - `survey`: a second, longer radius that shows ground and landmarks only ("half fog"). New knowledge tier between unexplored and explored; pathfinding uses it.
   - `vantage`: a feature adds sight to whoever stands on it (hills).
   - pace: movement points / base cost against sight, so a turn ends near the edge of what was seen.
   - `claim`: a commander takes unguarded sites within N hexes of its path (scouts sweep), so a site costs a pass, not a detour and back.
   - hiring as an owner action, and caravans that keep up, so reinforcing needs no walk home.
2. **Playback truth (O2, O3, O7).** The sim records when things were seen during a turn; the view plays fog, captures and pickups at that time, and the camera follows.
3. **Camera (O8).** Continuous position, eased, zoom to the cursor; settings for speed and reduced motion.
4. **Names (I1, I2).** Name pools in packages; commanders and sites named from the match seed; events use names.
5. **Sound (L1).** Cue table as data, buses, volume settings in Options.
6. **Look (L2 to L4).** Field surround, ground relief and variety from `terrain_look.json`.
7. **Panels and setup (I3 to I6).**
