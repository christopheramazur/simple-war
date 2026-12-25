# Quality pass: hand-off

Written 26 Dec 2026, 09:30. What was done and why is in `01-log.md`; this is
what is left. The tasks are in beads under `sw-mv0m`.

## Where it stands

- Branch `quality-pass-2026-12`, draft PR 3. All steps of the plan are done:
  overworld sight and pace, playback, motion, names, map look, sound, the war
  room's panels, the skirmish setup, the owner's requests of 26 December, and
  fair battlefields.
- The staged change to `.claude/settings.json` is the owner's. It is not part
  of any commit here: commit by explicit path.

## Before merging

1. **Saved games and replays made before this branch do not load.** The menu
   greys them out and says why. On this computer that is `autosave.sav` (Great
   cross, turn 6) and `playtest_overworld-turn7-20261119-191651.sav`. To finish
   one of them, play it on `main` first.
2. **Somebody has to listen to the sounds.** They were only measured. Tools,
   Sound board plays each one.
3. Nobody has tried an exported build with the sounds and the package art.

## Left

| Bead | What | Note |
|---|---|---|
| `sw-mv0m.7` | Hard: an AI that is stronger in every style | The settings tried so far do not make every style stronger; the numbers are on the bead |
| `sw-mv0m.9` | The open battlefield's woods and ruins are a left-right mirror | Only armies with scouts feel it. It changes the look of the battlefield seen most, so look at it in play |
| `sw-bafi.20` | Whether AI squads deploy by role by default | Older task, measured again on fair battlefields: deploying by role costs a side about the same from either end, so the automatic places stay the default. The numbers are in its notes; it can be closed unless somebody wants to improve the heuristic |

## Good to know

- Checked on the last code change (`d3777804`): 2,355 tests, all 398 scripts
  parse, and the UI tour at 1280×720, 1280×800 and 1280×720 at 150%. At 150%
  only the hint lines are shortened.

- **Battle results are of a new kind (harness era 17).** With one AI on both
  seats of `duel_crossroads` and no deployment jitter, the battle is an exact
  mirror and ends in a draw. Compare variants by margin and value lost, or play
  a variant on one seat only (`data/sim/BASELINE.md`).
- **Skirmish batches with the same AI on both sides** hold each match twice when
  both seats are listed as variants: 40 runs are 20 matches.
- `tests/sim/test_fair_sides.gd` names the tick, the two units and the value
  that broke the mirror. Start there when it fails; the usual causes are a
  budget taken from one list, a tie broken by position on the map, or rows that
  change places.
- `test_ui_strings` reads the scripts in its `SOURCES` list for words in code. A
  new screen has to be added there.
