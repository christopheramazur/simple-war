# Quality pass, December 2026: working log

Branch `quality-pass-2026-12` (from `afb0c6d6`). Autopilot was stopped for the pass (`hx autopilot start` turns it back on). Its 400-seed `sw-upjh` batch was left running in its own worktree.
The staged `.claude/settings.json` change is the owner's: never commit it from here.

## Measuring
- `OverworldFeel` (`src/api/overworld_feel.gd`) adds `feel.*` rows to every overworld harness run: blind steps, outrun moves, backtracking, surprises, idle turns, sites per 100 steps.
- Use `skirmish_seeded` for many seeds: its map is generated from the seed. `skirmish_mirror` and `test_vale` are the same map every time, so their games are alike (not identical: seeds 1 and 2 ran alike, seed 3 did not) and extra seeds say less.

### Baseline (2026-12-25, utility AI on both sides)
| Map | steps a move | outrun % | blind % | revisit % | surprise % | sites per 100 steps | first contact | turns |
|---|---|---|---|---|---|---|---|---|
| skirmish_seeded (8 seeds) | 4.1 | 40.5 | 7.6 | 13.4 | 39.1 | 14.8 | 2.4 | 12.0 |
| skirmish_mirror | 3.9 | 43.8 | 4.8 | 29.0 | 0 | 11.3 | 4 | 16 |
| test_vale | 4.1 | 50.0 | 12.1 | 12.1 | 0 | 0.4 | 1 | 10 |

## Overworld: sight, pace and backtracking (O1, O4, O5, O6)

### What was tried
Batch `b20261225-081713`: `skirmish_seeded`, 8 seeds a variant, utility AI on both sides (`data/sim/variants/pace_*.json`, kept as the record; `hx sim run skirmish_seeded --variant pace_full --seeds 8` repeats one).

| | shipped | survey only | even pace | + claim | full | slow |
|---|---|---|---|---|---|---|
| blind steps % | 7.6 | 0 | 0.6 | 0 | 0 | 0 |
| moves past sight % | 40.5 | 53.1 | 2.1 | 20.8 | 20.8 | 15.2 |
| steps on hexes walked before % | 13.4 | 31.9 | 8.4 | 7.7 | 7.7 | 11.5 |
| sites per 100 steps | 14.8 | 14.0 | 16.7 | 25.3 | 25.3 | 24.3 |
| turns | 12.0 | 13.8 | 11.5 | 11.8 | 10.9 | 12.8 |

- **Half fog alone is not enough.** It ends blind steps, but the AI (and the numbers) still outrun sight and walk back more.
- **Evening out reach and sight** is what stops outrunning (40.5% → 2.1%).
- **Claiming from beside the road** is what stops detours: sites per 100 steps go from 15 to 25.
- The 21% left with claims is three seeds in which both armies ran down the road: road reach (7) is past sight (5) by design, and inside what is surveyed (9).

**Limits.** Eight seeds, AI against AI; the spread is wide (outrun ±12 to ±35). One commander a side, so these games say nothing about remote hire, hills as vantage points or faster caravans: rule tests cover those, play does not yet. The share of fights that were surprises (25 to 63%) is noise at this size.

### What was adopted (the `pace_full` numbers)
- **Pace rule:** a turn over open ground ends within sight of where it began; a turn by road ends within what was made out from there. `tests/sim/test_overworld_pace.gd` checks it for every commander on every core map. The great cross (256×256, base cost 7) is the named exception.
- **Survey** (new stat, commanders and bands): ground and landmarks are made out beyond sight, forces and finds are not. A third knowledge tier beside unexplored and explored; routes and move costs use it.
- **Landmarks** (site flag): towns, forts, mines and depots show from afar; caches, camps and vaults have to be found.
- **Vantage** (ground stat): hills add a hex of sight.
- **Claim** (new stat): a commander takes unowned, unguarded, uncontested sites and caches beside its path. Held sites still have to be entered.
- **Contacts:** where a hostile force was last seen stays on the map for `contact_turns` (3).
- **Hire as an owner action:** a place that hires does so for its owner from anywhere.
- **Caravans move 50** (was 30), as fast as the field commander they feed; the maps' `convoy_movement: 30` overrides are gone, so the band template is the one source.
- **Roads cost 7** (was 5). On the great cross that takes a 50-point commander from 25 to 12 hexes a turn by road. No document gave a reason for the old speed; it followed from a flat −5 on a base cost of 7.

| | movement | sight | survey | claim |
|---|---|---|---|---|
| Field commander | 50 | 4 → 5 | 4 | 1 |
| Outrider | 80 → 70 | 5 → 7 | 5 | 1 |
| Siege captain | 40 | 4 | 3 | 1 |
| Jeff | 45 | 4 | 3 | 1 |

### Rules found wrong on the way
- **Events were told to anyone who had seen the hex at any moment of the turn.** A scout that had passed at dawn was told of a capture at dusk. The turn now keeps a sight log (`OverworldSightLog`: who looked from where, when) and an event is told to whoever saw the hex at that moment.
- **A force that walked out of a standing watcher's sight left no mark.** It is now noted on the hex it stepped to.
- **Contacts depended on list order.** Of two forces stepping at the same moment, the one processed first saw the other where it had been, so the seats were not equal. Contacts now settle once per moment, like claims.

## Playback (O2, O3, O7)
- `OverworldFilm` (`src/api/overworld_film.gd`) turns the observations before and after a turn into frames. A frame is an ordinary observation of its moment, so the map, the minimap and the hex card can show it without a playback mode. It knows only what the player was told.
- Checked against the rules: its own reconstruction of the turn's end matched the real observation in 494 films (11 games on the three small maps, 1 on the great cross; every player's view, the union and the all-seeing one). That check is what found the list-order bug above.
- Cost: 2 to 8 ms a turn on the small maps, up to 74 ms on the great cross; a frame under 1 ms for a player.
- Events now carry what they changed (`cache_picked`, `items_picked`, `feature_converted`, `commander_moved`), so a client can show the state before them.

## View side: design (in progress)
`ContextView` is 1,500 lines and mixes overworld and battle. The overworld state moves out of it first, so the new parts do not grow it further. Tests use few of its internals (`_layouts`, `_centre`, `_extra`, `_info`, `_hover_*`).

1. **`HexCamera`** (RefCounted): the overworld camera's maths. Where it should look (camera hex + pan, zoom) and where it looks now, which glides there (`glide` seconds; 0 = at once, as in tests and with reduced motion). Hex centre, origin, plot at a point, plots in view, clamping, the minimap's frame, zoom about the cursor. Takes over `_hex_size`, `_centre`, `_origin`, `_plots_in_view`, `_clamp_ow_pan`, `_ow_pan`, `overworld_*`, `plot_at`.
2. **`HexLayouts`** (RefCounted): the per-hex layout cache and the lanes movers stand in. Takes over `_sync_layouts`, `_stale_around`, `_ids_on`, `_sync_lanes`, `_lane_*`. Lays out surveyed hexes too, and gives contacts a place in the lane.
3. **`HexFog`** (RefCounted): how clearly each hex shows, one number from 0 (unknown) through 1 (surveyed) and 2 (explored) to 3 (in sight) that eases towards its target. Feeds the shader's state texture and the shade of glyphs, so ground and sites fade together. Looks (`fog` in `data/ui/terrain_look.json`) are data.
4. **`WarRoomPlayback`** replaces the `_play` dictionary of `war_room.gd` (read by the battle panel, HUD, input, log and orders helpers, and by tests): time, turn, film per view, battles. The overworld shows `film.frame(points)` plus `film.walkers(points)`; the minimap shows the same frame. Length: (last step + tail) at the common pace, the full `turn_seconds` only when battles play, none when nothing moved.
5. **Drawing:** tokens through one function for standing and walking forces (alpha for walkers coming into or going out of sight); contacts as faded tokens with a dashed ring, "?" and their age; sites on surveyed hexes as ghost glyphs without an owner; hexes a route would claim ringed in the preview.
6. **Following a turn:** the camera keeps the player's walkers in view while they move, by a setting.
7. Readers of `obs["plots"]` that need surveyed ground or contacts: `view_contexts.gd` (`_feature_entry`), `command_panel.gd`, `overworld_minimap.gd`, `war_room.gd` (`_name_feature`).

## Plan (order of work)
1. **Overworld sight and pace (O1, O4, O5, O6).** Rules and content done (above); the view still has to draw surveyed ground, contacts and claims.
2. **Playback truth (O2, O3, O7).** The film is done (above); the war room still has to play it, and the camera to follow.
3. **Camera (O8).** Continuous position, eased, zoom to the cursor; settings for speed and reduced motion.
4. **Names (I1, I2).** Name pools in packages; commanders and sites named from the match seed; events use names.
5. **Sound (L1).** Cue table as data, buses, volume settings in Options.
6. **Look (L2 to L4).** Field surround, ground relief and variety from `terrain_look.json`.
7. **Panels and setup (I3 to I6).**
