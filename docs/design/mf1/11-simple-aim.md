# Simple aim (sw-ln92.25)

Effective aim = true aim + speculative offset + recoil pattern + movement pattern. Rules: GDD 02 §2.16 Simple aim. Code: `src/sim/battle/aim_offsets.gd`. Switch: `fire.aim_model: "offsets"` (off in `standard`).

![The four scenarios, 2.9 s in](shots/simple-aim.png)

## The values

| Value | Where | Meaning |
|---|---|---|
| `recoil_pattern` | weapon | `across_m`: offsets in metres at 100 m, one every `every_s`, over and over. Starts at the first shot of a string |
| `move_pattern` | unit | The same for its walk; `standing_pct` is the share that applies while it stands |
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
| 2 no recoil dampener | 84 of 138 | 46 of 65 | 12 of 18 | 12 of 20 | 14 of 35 |
| 3 no boots | 88 of 141 | 38 of 65 | 17 of 21 | 12 of 20 | 21 of 35 |
| 4 neither | 80 of 140 | 36 of 65 | 15 of 20 | 11 of 20 | 18 of 35 |
| 4, debug multipliers at 0 | 148 of 148 | 65 of 65 | 28 of 28 | 20 of 20 | 35 of 35 |

At 10 ticks a second the totals are the same. Fewer shots end when more miss, because a miss flies on for up to 1000 m.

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
