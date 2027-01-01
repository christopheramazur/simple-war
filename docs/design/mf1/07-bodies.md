# MF1: bodies and ways of moving (sw-ln92.5)

Creatures and odd bodies move in the same system as soldiers (MF1Q8). Everything here needs `movement.model: momentum`, which is still off. Rules: GDD 02 §2.16 Footprints and bodies. Fields: GDD 03 and `core_schema.gd`.

## 1. Ways of moving
What a unit can do is numbers on its movement profile. There is no list of creature kinds.

| Field | Meaning |
|---|---|
| `crosses` | Obstacles it gets over (`height_m`) or through (`opening_m`), each at a cost. The cheapest entry that fits counts |
| `cruise_m` | It always flies, this high: over anything not taller |
| `can_fly` | It may stay aloft after a take-off |
| `uphill_speed_pct_per_level`, `falls` | Loss of speed uphill, and whether a drop hurts it |
| `weight_band` | Its weight where bodies meet, if the unit names none |

Terrain features state `height_m` and `opening_m`. A feature that names neither can't be climbed or passed. An explicit `terrain_cost_pct` wins over all of this.

## 2. Body plans
`footprint` with several parts compiles to a `BodyPlan`. A unit with one solid part has none and runs the same code as before.

- **Chain:** each part stands `link_m` behind the one before, on the ground the first part walked. Parts can't come apart, and the body can't pass where its widest part doesn't fit.
- **Loose:** each part walks to its own place round the first, which slows for the one farthest behind.
- **Not solid:** blocks no unit and is blocked by none. Walls still stop it.

Orders, aim and hit points belong to the first part. Every part is in the hit grid under the unit's name, so a shot or burst that touches several hits the unit once. Where the parts are (`BattleState.bodies`) is saved and hashed, and only exists for such bodies.

## 3. The arena's own movement rules

| Folded in | Where it went |
|---|---|
| `altitude.fly_movement` (a list of profiles) | `can_fly` on the profile |
| Uphill slow-down and fall damage for everyone alike | per profile, with the ruleset's numbers as default |
| Melee push resistance by size | the `bodies` block, in sw-ln92.4 |

| Not folded in | Why |
|---|---|
| Temporary take-off and hop (the altitude effect) | It ends. A route planned over a wall could end inside it |
| Melee lock | It is about who is fighting, not about bodies or ground |
| Push and crush from melee and boulders | One-off effects of an attack, not a way of moving |
| Burrow and hide | They stop a squad or change what sees it, not how it moves |
| Attack shapes | They say what is hit, not who stands where |

Routes still ignore height: a slope costs speed, but the planner doesn't know that.

## 4. What the scenarios show
Made by `tune` alone, from the core trooper's data. Times are arrival in seconds.

| Scenario | Result | Control |
|---|---|---|
| `mf1_body_snake` | 38.5 through the 2 m L-turn, 39.3 through a 1 m one; parts never more than 0.9 m apart | 3 m wide parts go all the way round: 58.0 |
| `mf1_body_swarm` | 26.5, round a pillar and through a fence | a soldier walks round the fence: 33.2 |
| `mf1_body_gas` | straight through both sides' soldiers and a 1 m door | |
| `mf1_body_flyer` | 27.5, over a 3 m wall and the soldiers below | on foot: 45.9 |
| `mf1_body_climber` | 35.6, over the wall at a fifth of its pace | no climbing: 45.9. Where the wall ends close by it walks round: 27.8 |
| `mf1_body_heavy` | 18.0, shoving four riflemen aside | the same body at medium weight is held |

`unit_bodies_mock.gd` draws the first four.

## 5. Nothing else changed
With one-part bodies all 117 variants of the other `mf1_*` scenarios and all 22 comparison battles end in the same state as before.

## 6. Arena tournament, model off and on
`hx arena tourney --seeds 5 --jobs 14`, 180 matches each. "On" adds `--set '{"arena_rules": {"movement": {"model": "momentum"}, "bodies": {"blocking": true}}}'`.

| | Off | On |
|---|---|---|
| Turns, median (10th to 90th percentile) | 29 (17 to 52) | 28.5 (17 to 55) |
| Matches that reach the turn limit | 3.9% | 5.0% |
| Side 1 wins | 42% | 52% |
| Swaps per match | 11.6 | 11.3 |
| Team win rate A, B, C, D, E, F, % | 30, 71, 44, 22, 84, 49 | 24, 58, 48, 38, 86, 46 |
| Design targets met | 0 of 9 | 1 of 9 |

Length and stalemates stay the same within noise. The largest shifts are team D up 16 points and team B down 13, mostly from their own pairing (B won 9 of 10, now 4 of 10). With 10 matches per pairing that is a hint, not a finding. The balance targets were missed before and still are.

## 7. Cost
10 battles of 6 squads, one-part bodies, ms per tick:

| | Before | After | Budget |
|---|---|---|---|
| Movement | 11.0 | 11.2 | 10 |
| Total, serial | 25.6 | 26.0 | 30 |
| Total, 4 threads | 11.8 | 11.1 | 15 |
| Forecast of a turn, ms | 423 | 403 to 407 | 400 |

The differences are within what repeated runs vary by. The bench has no multi-part bodies, so their cost is not measured.

## 8. Known limits
- **Wide bodies and swarms stall against an enemy rank met nearly head-on** (sw-karc). A 5 m one-part body does too, so it dates from sw-ln92.4. At 2 m off the line neither gets through in 40 s; a 1 m body does.
- A heavier unit can shove a snake only by its first part. It walks round the rest.
- Loose parts have no acceleration of their own.
- No weapon hits several parts of one unit yet.
- Direct fire from the ground misses a cruising flyer. It takes a lobbed shot or `reach_air`.
