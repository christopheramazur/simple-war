# Round MF1: friendly fire and lane discipline (sw-ln92.7)

Rules: GDD 02 §2.16 (Friendly fire, Lane discipline). Both are off by default: `fire.friendly_fire` and `fire.lane_discipline` turn them on, for squads and creatures alike.

## 1. Friendly fire

- A round has a width (`round_m`, 0.1 m) and hits the first body it meets: friend, target or another enemy, in front of the target or behind it. Only the shooter itself is passed over. Bursts hurt everyone in them; lobbed shots pass over bodies.
- What follows a hit is one table, `Health.AFTER`:

| | From an enemy | Own side, not a shot (healing, effects) | Friendly fire | Nobody |
|---|---|---|---|---|
| Hit Points, death, Stamina for wounds | yes | yes | yes | yes |
| Attacker's Legend, score, Morale and Prowess for the hit | yes | no | no | no |
| A tank's Legend for damage taken | yes | yes | no | yes |
| Attacker's "hit" and "kill" effects | yes | yes | no | no |
| Victim's "damaged" and "casualty" effects | yes | yes | no | yes |
| Ends sleep, a held ability | yes | yes | yes | yes |
| A support's Legend for healing | no | yes | no | no |

## 2. Lane discipline

- **The judgement is the unit's own** (`FireLanes.test`). It looks along the line to where it *believes* the target is, as wide as the round plus a share of its weapon's own error. There is no chance of friendly fire anywhere: a poor unit believes the wrong line, leaves no room and doesn't look ahead.
- **Skills** (`fire.lanes`, as empty / Neutral / full pool):

| | Driven by | Empty | Neutral | Full |
|---|---|---|---|---|
| Room it leaves, of its weapon's error | Prowess | 0% | 60% | 90% |
| How far ahead it looks for friends walking in | Instinct | 0 | 0.3 s | 0.6 s |
| How far past the target it looks | both | 0 | 3 m | 8 m |
| Time until it acts | both | 1.8 s | 0.9 s | 0.4 s |
| Time until it fires through | both | 2 s | 20 s | 60 s |
| How long it remembers friends out of sight | both | 0 | 2 s | 10 s |
| How near it senses them | both | 0 | 0 | 12 m |

- **Blocked:** it holds at once. After its time to act it tries, in this order, another target of the same squad, another fire mode, a side-step (only under attack orders). Meanwhile it asks for less and less room, and in the end fires through.
- **Hold reasons:** `FRIEND_IN_LANE`, `LANE_CLOSING`, `WAIT_CHARGING`, in the same list as all others (`BattleActivity.Hold`). `BattleActivity.mask` gives every reason at once, one bit each.
- **Layers:** `lanes` draws the line each unit looks along: green clear, red blocked, amber closing, blue waiting for a charge. `masks` names every reason.

![The three teams in the workshop](shots/lanes.png)

## 3. What the grids show

`mf1_lane_friends`: four weapons, friends 6 or 14 m ahead, target 20 or 40 m away, 10 s. Shots that hit a friend, and damage to the target:

| Friends in the way | Pools 10 | Pools 52 | Pools 95 |
|---|---|---|---|
| None | 0%, 1755 | 0%, 3406 | 0%, 4673 |
| One crossing | 0.5%, 1518 | 0%, 2925 | 0.1%, 3820 |
| A squad crossing | 1.4%, 1393 | 0%, 2597 | 0%, 3350 |
| A rank | 43%, 797 | 8.6%, 1482 | 3.1%, 2086 |
| A rank it can't see | 52%, 661 | 21%, 1886 | 7.2%, 2419 |
| A rank fighting the target hand to hand | 58%, 55 | 16 shots | no shots |

- **Friends who pass** cost 14% to 28% of the damage. **A rank** costs more than half: most units have no gap.
- **A melee** stops skilled units altogether for these 10 s. That is the rule as written (friends in melee count as in the way).
- **By weapon,** behind a rank, pools 10 / 52 / 95: automatic rifle 46 / 11 / 4%; machine gun 46 / 5 / 2%; slow bolt 30 / 7 / 2%; carbine 17 / 14 / 7%. The carbine's own spread is about as wide as the 1 m gaps, so skill helps it less.
- **Over 20 s** (`mf1_lanes`, automatic rifles): 49 / 28 / 7% of shots hit a friend. With nobody looking (`no_lanes`) it is 62 / 65 / 67%, and the skilled team does half the damage (268 against 570).
- `mf1_lane_targets` has the same with a target that stands, crosses, approaches or weaves, and a charged and a lobbed weapon: the order of the three skill levels holds in every row.

## 4. Hit size against spacing: the owner's choice

`mf1_lane_spacing`: ten riflemen in a blob, 30 m from the target, alone or behind a rank of five. Every unit keeps its 1 m of ground; only what a shot hits changes. Damage in 10 s, and shots that hit a friend:

| Spacing | Hit size | Alone: pools 10 | 52 | 95 | Behind a rank: 10 | 52 | 95 |
|---|---|---|---|---|---|---|---|
| | *no friendly fire* | 51 | 76 | 133 | 51 | 76 | 133 |
| 2 m | 1 m | 36, 5% | 79, 2% | 100, 0% | 13, 42% | 51, 14% | 53, 9% |
| 2 m | 0.75 m | 38, 10% | 68, 2% | 117, 0% | 20, 39% | 64, 2% | 85, 7% |
| 2 m | 0.5 m | 45, 0% | 77, 3% | 119, 1% | 28, 27% | 64, 10% | 95, 5% |
| 2.5 m | 1 m | 32, 14% | 81, 0% | 119, 3% | 19, 33% | 53, 16% | 55, 6% |
| 2.5 m | 0.75 m | 39, 6% | 89, 3% | 123, 0% | 32, 21% | 58, 7% | 87, 4% |
| 2.5 m | 0.5 m | 43, 4% | 76, 4% | 133, 0% | 32, 20% | 70, 14% | 108, 0% |
| 3 m | 1 m | 32, 14% | 83, 0% | 123, 0% | 26, 36% | 47, 8% | 62, 0% |
| 3 m | 0.75 m | 45, 4% | 79, 2% | 133, 0% | 22, 30% | 57, 8% | 62, 0% |
| 3 m | 0.5 m | 49, 7% | 85, 5% | 140, 2% | 45, 19% | 77, 9% | 133, 5% |

Each cell is one run of 35 to 85 shots, so a few percent either way means nothing. Spacing under 2 m changes nothing: units keep 1 m clear round a 1 m body.

- Rear ranks do find lanes at today's 2 m: alone, a squad keeps 70% to 100% of its damage.
- Behind other friends, 1 m bodies cost a skilled squad 60% of its damage, 0.75 m ones 35%.
- **Recommended: 0.75 m.** Poor squads still hit their friends, and skilled ones can work from behind a rank. The price: enemies are as much harder to hit, in every battle. That is not in this table, where the target keeps 1 m.
- It is data: `hit_shape` on a unit, `{"parts": [{"size_m": 0.75}]}`.

## 5. Cost

Ways to find the friends near a line (`hx godot run res://src/tools/bench_lanes.gd`), microseconds per question; none misses anybody:

| | 48 units | 160 units |
|---|---|---|
| The tick's unit grid, along the line | 2 | 2 |
| Sorted strip across the squad's line of fire | 30 | 101 |
| Every friend, no coarse test | 54 | 177 |
| 64 sectors per shooter | 149 | 439 |

The grid is kept. The projectiles need it in the same tick anyway.

The whole rule takes Combat with aim from 8.4 to about 15.2 ms per tick, against a budget of 9.0 (`03-cost-baseline.md` §11). From 24.5 ms at first, these brought it down:
- A blocked unit looks again every 0.2 s, not every 0.1 s, and decides nothing in between.
- If a friend's body is in the line and none of the three has moved, the answer can't have changed, so nothing is tested.
- A search for a way out that failed waits 2 s, and looks at the three nearest other targets only.

What is left is mostly the exact test, 50 to 70 microseconds each in GDScript (`sw-ln92.22`).

## 6. Left open

- Nobody yet avoids *walking* into a lane, or arranges itself so that lanes stay open: that is `sw-ln92.8` and `sw-ln92.9`.
- A squad that can't fire for a melee stands there. Going round is `sw-ln92.9`.
