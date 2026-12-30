# Round MF1: movement, aim-and-fire, pathfinding

**Status:** answered by the owner, 2026-12-30. The rules are now GDD 02 §2.16 and the decision log, Round MF1. This file is kept as background: where it differs, the GDD is right.

**Where the owner chose differently from the recommendations below:**

| | Recommended here | Decided |
|---|---|---|
| Q2 | 0.5 m hit size; close squad-mates never block | 2 × 2 m footprint, to be modelled properly; everything can hit friends |
| Q3 | One damage percentage | Normal damage with a tag, and a table of what follows |
| Q4 | Stay at 10 ticks per second | 20 |
| Q5 | Idle against Hold | Same, plus a Stop order that can be queued |
| Q6 | A detour within a cost limit | Any way around; else move close and alert the player |
| Q7 | Enemies are solid; large ones push | Weight bands and momentum, with pushing priced into routes |
| Q8 | The arena stays as it is | One system for both, with ways of moving and odd bodies as data |
| Q9 | Two settings per squad | None for now |
| Case 1 | Aim carries over to a new target | Aim resets |
| Case 9 | 1.5 s before a blocked shooter acts | About 1 s, by skill and weapon |
| Case 11 | Unseen friends are unknown | Skilled squads remember or sense them |
| Case 20 | At most 6 squads in a group | No cap |

**Goal:** battles that feel more like an autobattler. Squads move as springy groups, units aim and fire real projectiles, and friendly fire happens when a shooter's judgement is poor.

## 1. What exists already

| The brief asks for | Today | What is missing |
|---|---|---|
| True aim from position, movement and projectile speed | `ProjectileSystem.lead` solves the intercept. Switched on by the ruleset's `fire.resolution: "projectile"`, which the arena uses and `core` does not | Aim that persists between shots |
| Skill changes the aim | `lead_error` (Instinct grade, creatures only), a fixed spread pattern, proficiency narrows spread | Recoil, correction, fatigue, trigger control |
| Friendly fire | `ProjectileSystem._foe` skips every unit of the shooter's own player | Allies that can be hit, and shooters that care |
| Flow fields plus local A* | Hierarchical A* over baked gates, with in-sector path trees and per-cell clearance (`BattleNav`, `RouteGates`) | Unit-level local steering around moving bodies |
| Springy squads | The anchor drops to half speed while any unit is out of coherency; `FormationFit` folds formations through gaps | A graded pull, momentum, shear |
| Friendly squads slip past | `Separation` turns head-on pushes sideways | Tuning, larger crowds |
| Enemies block | Nothing blocks (GDD 02 §2.14) | All of it |
| Coordination between squads | Order clusters share a route | Shared firing lanes |
| Workshop | F6 scene with scenarios as data, scrubbing, overlays, probes and F5 reload | Live tuning, editing, saving, new overlays |

## 2. Where the brief collides with the current rules

1. **SIMPL has no Precision, and it belongs to squads.** The five pools are Stamina, Instinct, Morale, Prowess and Legend, held per squad. "Poor instinct and precision" on one unit has nowhere to live yet (Q1).
2. **No dice (R2Q6).** "How often an adjustment points toward true" has to be an accumulator or a fixed pattern, never a random roll. The feel survives; the implementation is constrained.
3. **Hit circles are far too big for friendly fire.** Projectiles collide with `ut_body`, the size a unit is *drawn*: 2.6 m for a medium unit. Formation spacing in core is mostly 2 to 3 m. With friendly fire on, a squad's own front rank would be close to a solid wall. Hit size needs its own value (Q2).
4. **"No body blocking" (U1Q10) is an owner decision.** Enemies blocking each other replaces part of it.
5. **`FormationFit` slots never swap.** Rearranging a squad to clear its lines of fire needs slots that can be reassigned.
6. **Whole-map flow fields were measured and rejected (sw-pjrr).** A field per destination cost more than the plans it replaced. The prompts use small local fields near chokepoints and crowds, and keep the baked gates for distance.
7. **"Fire discipline" is taken.** It already means Prowess focus and coordination (§2.8). The prompts call the new behaviour **lane discipline** (holding fire for friends) and **trigger control** (burst length).
8. **An unordered squad and a held squad look the same.** Both are `HOLD`, and Hold "never moves". "Shuffle into a firing formation unless held" needs them told apart (Q5).

## 3. Scale

At the time of writing, a battle turn was 100 ticks at 10 ticks per second. **At 20 ticks per second** the launches per tick halve, the cost per tick stays about the same, and real time allows 50 ms per tick instead of 100. The large game's estimated 80 ms is then over budget on one core before any MF1 work, so it depends on threads, staggering and optimisation.

| | Middle game | Large game |
|---|---|---|
| Battles × squads × units × shots per turn | 10 × 6 × 8 × 12 | 50 × 10 × 8 × 12 |
| Shots per turn | about 5,800 | about 48,000 |
| Launches per tick, all battles | about 58 | about 480 |
| Current battle cost per tick, serial (estimate) | about 10 ms | about 80 ms |

The squad counts are assumed totals for both sides. The cost row extrapolates the measured 6.5 ms per tick for 40 squads (sw-arse); it does not include projectiles, new steering or aim. Real time allows 100 ms per tick, and battles already run on worker threads.

- **Projectile collision is the first bottleneck.** `_first_crossed` checks every unit in the battle for every shot on every tick. It needs a spatial grid before friendly fire is switched on.
- **Forecasts pay again.** They run the same simulation up to 100 ticks ahead, so each added millisecond counts at least twice.
- **What "masking" means in the prompts:** packed per-unit state, updated on a staggered cadence and read cheaply. The per-tick fire check is a test of flag bits. Geometry runs only when a flag might have changed.

## 4. Questions

Each has a recommendation. "Defaults" accepts them all.

**Q1. Where does an individual's shooting skill live?**
Recommended: a per-unit **aim profile** in unit data (correction rate, correction quality, recoil control, tracking, self-awareness), scaled by the squad's pools. Instinct drives rate and tracking, Prowess drives lane discipline, Stamina drives fatigue. No sixth stat. Morale stays out, because its only channel is feeding the other pools.
Alternative: split Precision out of Instinct, which GDD 02 §2.8 allows "only if needed".

**Q2. How big is a unit to a bullet?**
Recommended: a new `hit_m` by size class, starting at 0.5 m for medium (the size the arena's projectile design calibrated against), separate from drawn size and separation. Your own squad-mates within 1.5 m never block, standing in for firing past a shoulder.

**Q3. What does friendly fire cost?**
Recommended: full damage, area bursts included, set by one ruleset percentage so modes can soften it. The enemy scores no Value for it. It is logged as its own event. No Morale link, matching the "no direct damage link" rule.

**Q4. Does the battle keep 10 ticks per second?**
Recommended: yes. A trigger hold is then a multiple of 0.1 s, and faster weapons fire several shots per tick, each with its own recoil step. Moving to 20 doubles cost and disturbs every timing in the data.

**Q5. How do players say "stay exactly here"?**
Recommended: a squad with no standing order, or one that finished its move, is **idle** and may shuffle up to a small limit (start at 3 m). An explicit **Hold** never moves.

**Q6. What happens when a squad is ordered through a gap it can't pass coherently?**
Recommended: take a longer route if one exists within a cost limit; otherwise go to the near side, stop, and say why in planning. It never strings out silently.
Alternative: let it through at a coherency penalty.

**Q7. How solid are enemies?**
Recommended: units can't walk through living enemy units. Routes ignore enemies the side can't see, so contact is a surprise. Size matters: a large unit pushes small ones slowly. Charges stay out of this round.

**Q8. Does the Creature Arena change too?**
Recommended: not now. It shares these systems, so the new behaviour sits behind ruleset switches and the arena keeps the old values until you choose otherwise.

**Q9. How much does the player control?**
Recommended: two settings per squad. Fire: free, careful (default), or never risk friends. Lanes: whether the squad yields to shooters. Everything else is automatic.

## 5. Cases the brief didn't cover

Proposed rulings. Strike any you disagree with.

**Aim and fire**
1. **Changing target** carries aim error over, scaled by the angle turned. Swinging 90° costs more than 5°.
2. **Target lost mid-burst:** the unit finishes the current burst at the last known spot, then stops. This is suppressing fire, and it can hit friends.
3. **Shots already in flight** ignore later holds. A friend who walks into one is hit.
4. **Charge-up weapons** commit at the start. Friends see the charge and yield. A careful shooter whose lane closes delays release up to a limit, then fires or cancels, as weapon data says.
5. **Lobbed fire** ignores bodies in between and checks friends around the landing point instead.
6. **Piercing weapons and misses:** the lane extends past the target by a set distance, so friends behind the enemy count.
7. **Mounted weapons** have a firing arc and no Stamina fatigue. The vehicle turning moves their aim.
8. **Melee units** in contact with an enemy count as blockers. Careful shooters hold fire into that fight.
9. **A shooter blocked too long** (start at 1.5 s) tries, in order: another target, a side-step, a different fire mode.

**Friendly fire judgement**
10. **Hold decisions use what the shooter believes.** A unit compares the lane with its *believed* aim error. Low self-awareness underestimates that error, so it fires when it shouldn't. Friendly fire comes from that gap, with no separate roll.
11. **Unseen friends are unknown friends.** Friends the shooter can't perceive are missing from the lane check and from coordination, but bullets still hit them. This gives the enemy "make your units invisible" ability its joke for free.

**Movement**
12. **Yielding needs an order of priority,** or two squads wait for each other forever: retreating, then charging a weapon, then firing, then moving, then idle. Ties follow the fair-sides rule, never squad ID alone.
13. **Lane waits time out** (start at 2 s), after which movement wins.
14. **Opposite flows in one gap:** the squad nearer the exit goes first, and the other queues outside the mouth.
15. **Casualties** in a choke reopen the check. The squad re-forms on its living units.
16. **Mixed-speed squads** pull on the slowest unit. Fast units don't orbit while waiting.
17. **Late formation changes:** no slot swaps within the last metre or two of arrival, to stop units dancing.
18. **A unit cut off** by enemies fights where it stands and rejoins when a route opens.

**Coordination**
19. **Groups form and break at different distances** (join at overlapping coherency, leave at 1.25×), or they flicker.
20. **Groups can chain.** Ten squads in a line would become one group, so cap the size (start at 6 squads) and split by distance.
21. **"Moving together"** means headings within 45° and similar speed. The pull toward lanes fades to zero by 90°.
22. **Only squads of the same player coordinate.** Battles have no teams yet.

**Fairness**
23. **Every new tie-break and per-tick budget** follows GDD 02 §2.4 Fair sides, so mirrored armies still fight mirrored battles.
