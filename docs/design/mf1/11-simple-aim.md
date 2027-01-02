# Simple aim (sw-ln92.25)

Effective aim = true aim + speculative offset + recoil pattern + movement pattern. Rules: GDD 02 §2.16 Simple aim. Code: `src/sim/battle/aim_offsets.gd`. Switch: `fire.aim_model: "offsets"` (off in `standard`).

![The four scenarios while the rifleman walks, 6.2 s in](shots/simple-aim.png)

## The values

| Value | Where | Meaning |
|---|---|---|
| `recoil_pattern` | weapon | `across_m`: offsets in metres at 100 m, one every `every_s`, over and over. Starts at the first shot of a string |
| `move_pattern` | unit | The same for its walk; it applies only while the unit walks. `standing_pct` (0 by default; variant `standing_too`) is the share that applies at rest too |
| `misplaces` | unit | The speculative offset, until a model of what it knows replaces it |
| `aim_speculative_pct`, `aim_recoil_pct`, `aim_movement_pct` | unit stats | What an effect changes: the magic items set them to 0 |
| `fire.offsets.*_pct` | ruleset | The same for everyone: the debug multipliers in the Tune tab |
| `fire.offsets.recoil_rest_s` | ruleset | How long without a shot until the recoil pattern starts again |

`along_m` beside `across_m` moves lobbed shots nearer or farther. Recoil's Stamina cost is `handling.stamina_per_shot`.

## The four scenarios

Hits of the shots that ended in the 15 s, by who was walking when the shot left (shooter, target). `hx godot run res://src/tools/look_offsets.gd`:

| Scenario | All | Still, still | Still, moving | Moving, still | Moving, moving |
|---|---|---|---|---|---|
| 1 all magic items | 148 of 148 | 65 of 65 | 28 of 28 | 20 of 20 | 35 of 35 |
| 2 no recoil dampener | 89 of 141 | 39 of 65 | 17 of 21 | 12 of 20 | 21 of 35 |
| 3 no boots | 126 of 148 | 65 of 65 | 28 of 28 | 12 of 20 | 21 of 35 |
| 4 neither | 77 of 141 | 39 of 65 | 17 of 21 | 8 of 20 | 13 of 35 |
| 4, debug multipliers at 0 | 148 of 148 | 65 of 65 | 28 of 28 | 20 of 20 | 35 of 35 |

Fewer shots end when more miss, because a miss flies on for up to 1000 m.

## Seeing it

The layers `offset_speculative`, `offset_recoil` and `offset_movement` (Layers tab) each draw one list under the shooter, an offset to a row. The white dot is the one the last shot took, placed where that came to after items, multipliers and standing still: on the green line it did not count. They come from `AimOffsets.last_shot`, and a test adds the three up against every shot. They replace the `aim_error` strip.

## Cost

`bench_mf1.gd -- --resolution projectile`, 10 battles of 6 squads, ms per tick, mean of two runs each. The bench's weapons have no patterns, so reading them costs a little more in a real battle.

| | `persistent` | `offsets` |
|---|---|---|
| CombatSystem + AimSystem | 7.4 | 5.9 |
| Whole battle, serial | 21.5 | 19.7 |
| Forecast of one turn, ms | 322 | 303 |

## Not done
- Nothing makes a unit misjudge its enemy yet: `misplaces` is a fixed value.
- Trigger control does nothing under this model: a unit fires whenever it can, for there is no error to settle.
- Only the magic rifle and its rifleman have patterns. Every other weapon shoots true under this switch.
