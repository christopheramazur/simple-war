# Round MF1: session prompts

**Status:** prompt 1 is done (2026-12-30): the owner's answers are GDD Rules Spec §2.16 and the decision log, Round MF1. Prompts 2 to 12 (with 5b) are ready to run.

Paste the shared preamble, then one prompt, into a fresh session. Run them in order, one at a time: they touch the same files.

| # | Session | Leaves behind |
|---|---|---|
| 1 | Rules into the GDD | Done |
| 2 | Safety net, 20 ticks, cost baseline | New behaviour can be built with old tests green |
| 3 | The workshop | Live tuning, editing, overlays |
| 4 | One squad moves | 1 to 50 units, gaps, Idle, Hold, Stop, chained orders |
| 5 | Many squads move | Crowds, crossings, enemies that block and shove |
| 5b | Fog of war in battles | Hidden terrain, routes that explore |
| 6 | Bodies and ways of moving | Creatures and odd bodies in the same system |
| 7 | Aim and trigger | Three aims, recoil, weapon handling |
| 8 | Friendly fire and lane discipline | Shooters that hold, or misjudge |
| 9 | Lanes inside a squad | Formations that don't block themselves |
| 10 | Coordination between squads | Shared lanes, yielding, idle squads that set up |
| 11 | Scale, tuning, switch-over | New defaults everywhere, old paths deleted |
| 12 | Commands | Drawn formations, attack-area order |

---

## Shared preamble

```text
You are working on Round MF1 of Simple War: movement, aim-and-fire and pathfinding.

Read first: AGENTS.md, GDD 02 §2.16 (the rules), the decision log's Round MF1 (the owner's words), and the sections your prompt names. docs/design/mf1/01-interview.md is background; the GDD outranks it. Find code with `hx graph`.

Rules for every MF1 session:
- Build in the sim (src/sim/battle/) and reach it through the Game API and WorkshopRun. The workshop must play the same battle the game would. No behaviour lives in the workshop or in a test.
- Deterministic: integers and Fixed only, no dice (R2Q6), stable iteration, and the fair-sides rule (GDD 02 §2.4) for every tie-break and per-tick budget.
- State that affects outcomes is saved and hashed. Derived caches are neither.
- Every tuning number is data: ruleset, behaviour component, unit or weapon.
- Behaviour must come from general rules. If you special-case a situation, write down in the bead what it saves or fixes, with a measurement.
- Hold reasons and overlays come from the functions the sim runs, never from a second formula (U1Q8).
- New behaviour stays behind its MF1 ruleset switch until prompt 11. It is one system for squads and creatures (MF1Q8): never branch on "is this the arena". Keep an arena scenario in every check.
- Write timings in seconds. Nothing may assume 10 or 20 ticks per second.
- Add no player settings for fire or lanes (MF1Q9).
- Measure cost before and after with the MF1 bench, and report both.

Before starting: check that autopilot is not running (`hx autopilot status`). If it is, ask the owner before stopping it. Claim your bead.

Before ending: run the tests, write a hand-off with `hx task note` (goal, what works, what doesn't, numbers, next step), and list which workshop scenarios the owner should watch and what to look for.
```

---

## 1. Rules into the GDD (done)

Recorded 2026-12-30 in GDD 02 §2.16, 03 §3.3, 05 §5.7, 07 and the decision log. Beads are filed for the rest.

## 2. Safety net, 20 ticks, cost baseline

```text
Make it safe to rebuild movement and firing, and move the simulation to 20 ticks per second.

The owner accepts broken tests during this work. Aim to need little of that: if the new behaviour is behind ruleset switches, tests on the old values keep passing until the switch-over in prompt 11.

Part A, switches and quarantine:
1. Add ruleset switches, defaulting to today's behaviour. Suggested: movement.model, bodies.blocking, fire.aim_model, fire.friendly_fire, fire.lane_discipline, coordination.enabled. `core` can already take fire.resolution "projectile"; check what breaks when it does.
2. Prove the defaults change nothing: state hashes match before and after.
3. Add a test quarantine for tests that must break anyway: a manifest naming each test, why it broke, and the bead that restores or replaces it. Quarantined tests still run and are reported, but don't fail the suite. A quarantined test that passes again is reported.
4. Never quarantine: determinism, save and replay, fair sides, fixed-point maths, schema validation, or the rules that keep the sim free of presentation code.

Part B, cost baseline:
5. Write the MF1 bench: battles x squads x units x shots, reporting ms per tick by system, forecast cost, live projectiles, serial and threaded. Include 10 battles of 6 squads and 50 battles of 10 squads. Report against real time: 100 ms per tick now, 50 ms at 20 ticks per second.
6. Replace the all-units scan in ProjectileSystem._first_crossed with a spatial grid, with identical results. Separation already builds a 2 m hash; share the work if that is clean.

Part C, 20 ticks per second (MF1Q4), as its own commit after A and B are green:
7. Reloads, cooldowns, first-shot delays, cadences and turn lengths are stored as tick counts (cooldown_ticks, reload_ticks, first_shot_ticks, ticks_per_turn and others, in data/packages/core and data/packages/arena), so raising the rate alone would double every rate of fire. Move them to seconds, compiled to ticks. Reject values that don't fall on a whole tick.
8. Find tick counts and per-tick steps written into code (recent_fire_ticks, RECENT_TICKS, vision and separation cadences, default parameters of 10). Tie each to seconds.
9. Prove the migration at 10 ticks per second first: hashes unchanged. Then set core and arena to 20: a battle turn is 200 ticks, the arena's default 60. The frozen test fixture may stay at 10, which also keeps the code honest about both rates.
10. Compare fights at 10 and 20: time to first kill, battle length, damage by archetype. Explain any difference that isn't rounding. Start a new baseline era.
11. Playback, replays, the workshop and forecasts must read the rate from the rules. Old saves need not load; refuse them clearly.

Done when: the bench table for both rates is in docs/design/mf1/, the suite is green or quarantined with reasons, and the owner has a proposed per-tick budget to approve.
```

## 3. The workshop

```text
Extend the behaviour workshop into the place where movement and firing get tuned.

Read: GDD 05 §5.7, data/sim/workshop/README.md, src/api/workshop/, src/presentation/workshop/. It already has scenarios as data, variants, probes, scrubbing, overlay layers and F5 reload. Extend it; don't start a second tool.

Build:
1. Tuning panel: every MF1 number, grouped, generated from the data schema so new fields appear without UI work. A change re-runs the scenario and returns to the same tick.
2. Saving: write changes to the scenario as a named variant, or promote them to the package's data as a separate, explicit step that shows the diff first.
3. Method choice: pick between switch values (movement.model and so on) from the panel.
4. Editing in place: drag squads, set facing, draw orders, paint terrain with the existing map painter. Save and hot reload.
5. Side-by-side: two variants on one clock.
6. Overlays, each with its own on/off, opacity and scale: coherency radius and stretch, velocity and facing, slots and slot changes, local steering field, clearance and choke verdicts, footprints, the three aims (omniscient, speculative, effective), the aim error over time for a selected unit, lanes and who blocks them, coordination groups, and each unit's current mask bits by name.
7. Scenario generators: a compact spec (unit counts, weapons, pool levels, distances, angles, blockers) that expands into a grid of runs with a result table. Each cell opens as a normal scenario.
8. New probe kinds: arrival time, time out of coherency, worst stretch, path length against ideal, stuck time, turning per metre, friendly hits, shots held and why, aim error.

Overlays for systems that don't exist yet can wait for their prompt. Build the layer mechanism and the ones with data today.

The scene never changes a battle. An edit makes a new run.

Done when: the owner can open a scenario, change a radius, see the result at the same tick, save it, and get the same hash from the command line.
```

## 4. One squad moves

```text
Make a single squad move well, from 1 to 50 units, and know when it is idle, holding or blocked.

Read: GDD 02 §2.14 and §2.16 (A squad in motion, Narrow gaps, Idle Hold and Stop, Footprints), src/sim/battle/movement_system.gd, formation_fit.gd, separation.gd, battle_route.gd, battle_orders.gd.

Build, behind movement.model:
1. Footprints as data: shape and size, 2 x 2 m for a trooper. Keep the format open to several linked parts (prompt 6) and to a separate hit shape (prompt 8). Compare a turning square, an axis-aligned square and a circle of similar size for cost and feel, and record the choice.
2. Units with momentum: acceleration, turn rate and velocity that carries between ticks.
3. A springy squad: pull toward the slot grows with stretch, and the front slows in proportion to how far the rear trails. Nobody is ever sped up. This replaces the current half-speed step.
4. Local steering: a small field or short local search around obstacles and crowds, used only within a tunable distance. Long routes keep the baked gates.
5. The gap check, made when the route is planned and cached with it: how many files fit through the narrowest clearance, and how long the column gets. Read terrain through one "what this side knows" interface, even though it is the truth until prompt 5b. If the squad can't stay coherent: plan a way around; if there is none, go as close as possible and become blocked. Baked clearance leaves out obstacles of 4 cells or fewer, so handle those deliberately.
6. The blocked state: a squad icon and an event alert, shown in planning too. Strings go in locales/en.csv.
7. Idle and Hold as separate states, a Stop order, and chained orders (none exist today). Decide with the code how a chain crosses the end of a turn and how the forecast shows it. AI controllers and workshop scripts use the same orders. Until prompt 10, an idle squad behaves as Hold does today.

Scenarios, for 1, 2, 5, 10, 20 and 50 units: open ground, around a block, through a comb of walls, a corridor, a doorway, an L-turn, mixed terrain costs, mixed unit speeds, reversing direction mid-move, and losing units mid-gap. Doorways at several widths, including ones each size must refuse, with and without a way around. Chains of move, Stop and move.

Check: arrival, coherency kept, no unit stuck, travel time rising with squad size through a gap, no unit above its own speed, and refusals at the right widths. Set bounds from what looks right to the owner, not from the first run's numbers.

Units never overlap (MF1Q12), so footprints replace separation's soft push behind the switch. Many core formations stand 2 m apart, which is shoulder to shoulder for a 2 m trooper: no room to pass and no gap to shoot through. Propose new spacings with the coherency radii they need, and show the owner before and after. Don't shrink the footprint.

Done when: those pass from the general rules, mirrored starts give mirrored results, and the owner has watched the set.
```

## 5. Many squads move

```text
Make many units and squads flow through each other. The reference is how StarCraft 2 handles clumps: units shear past, nobody locks, groups stay readable.

Build:
1. Friendly units slip past by giving way: each steers early to a consistent side, and standing friends step aside. Footprints never overlap, so check it on every tick (MF1Q12). Where there is no room, one waits.
2. Enemy units block (GDD 02 §2.16 Bodies meeting), by weight band and momentum, looked up in a table: similar and still is solid; similar and moving butt heads, then slide past unless exactly opposed; heavier shoves lighter and slows. The arena's melee push resistance by size class (push_resist_pct) is a starting point: merge it, don't keep two.
3. A route cost for pushing, so a heavy squad can compare shoving through seen enemies with walking around. Baked routes are static, so add this as a local cost on top. Unseen enemies never affect a route, and a forecast must not give them away.
4. Queueing at a contested gap, and right of way for opposite flows.
5. Pace for squads ordered together: same speed (default) or own speed (MF1R21).
6. Deadlock detection that reports a stuck group. Use it to find faults in the rules, not to hide them. Two equal enemies pushing in exactly opposed directions may stay locked: that one is intended.

Scenarios:
- 2 to 10 single units crossing at many angles; starting clumped and scattering; converging on a point; passing through a point. Include starts far enough away that local steering begins mid-run.
- The same with 2 to 6 squads of mixed sizes, in the open and at chokes.
- Friendly against friendly, friendly against enemy, one squad threading between two enemy squads.
- A tank against one rifleman, a rank of four, and a rank of four beside open ground.
- A sweep of the distance at which local steering starts, reporting cost, path length and turning side by side.

Done when: no deadlocks across the sweep, friends pass and enemies don't, and the recommended local distance is backed by the sweep table.
```

## 5b. Fog of war in battles

```text
Give battles a fog of war: unknown (black), explored (as last seen), in sight (MF1Q11).

Read: GDD 02 §2.16 (Fog of war), §2.7, §2.9 "Fog of war" (the overworld already works this way: memory, and routes over what the player knows), §2.14 Routing and Navigation data; 04 "One projection, every perspective"; BattleSight, BattleProjection, BattleNav, HexSearch.

Build, behind a format setting:
1. Per player, per cell: unknown, explored with what was last seen, or in sight. It is battle state, saved and hashed. Choose the cell size and cadence from measurements at the bench's large scale.
2. Structures and changed terrain keep their last-seen form until in sight again.
3. The projection: a player's view carries only the terrain that player has explored. Check every way out of the sim: observe, inspect, relations, forecasts, order checks and refusals, route previews, events, map preview and minimap, playback.
4. Routing over what the side knows, with unknown ground open at a tunable cost, and a new plan when something revealed changes the route. The baked navigation is made from the true terrain, so using it directly would give the map away through the routes squads choose. Compare options (the bake where all is explored, a local search elsewhere; per-side repair of the bake) by cost.
5. Exploring: with no known route, walk toward the most promising unknown ground, reveal, plan again. Blocked only when knowledge rules out every way. Guard against walking back and forth between two guesses.
6. AI controllers get the same view. Check they still find the enemy and the objectives.
7. The look: three brightness steps with a fade, following the overworld's fog data.

Scenarios: a door the squad hasn't seen; a dead end that looks like the short way; a route closed after it was explored; a wall met in the dark; two squads exploring at once; a player whose scouts die.

Check: change hidden terrain and prove that nothing the player receives changes, forecasts and chosen routes included. Fair sides hold. The arena, with fog off, is unchanged.

Done when: the leak test passes, squads find their way through an unknown map without dithering, cost is within budget, and the owner has played a battle with it.
```

## 6. Bodies and ways of moving

```text
Make creatures and odd bodies move in the same system as soldiers (MF1Q8).

Read: GDD 02 §2.16 (Footprints and bodies), src/sim/battle/movement_system.gd, src/sim/arena/ (altitude, shapes, melee push), movement profiles in data/packages/core and data/packages/arena.

Build:
1. Ways of moving as data on the movement profile: cost per terrain and height, acceleration, turning, weight band, and what the unit steps over, climbs, flies over or flows through. The owner's examples (bipeds, agile quadrupeds, very strong bipeds, flyers, climbing insects) are examples, not a fixed list, so don't make an enum of them.
2. Body plans: one unit made of one or more parts with links between them. Hit points, orders and targeting stay per unit.
3. Fold the arena's own movement rules in where they are special cases of this. List the ones that aren't, with the reason.

Prove it with workshop-only bodies: a long snake through an L-turn, a swarm that flows around a pillar and through a fence, a gas cloud that blocks nobody, a flyer over a wall, a climber up it, and a heavy biped that shoves.

Check: a one-part body behaves exactly as before this prompt; parts stay linked; one shot hits a unit once unless the weapon says otherwise; the snake gets no free pass through gaps it can't fit. Then run the arena scenarios and `hx arena tourney` with the new model on and off, and report what changed.

Done when: all six bodies work from data alone, and the owner has watched them.
```

## 7. Aim and trigger

```text
Give each unit an aim that moves, instead of a fresh spread per shot.

Read: GDD 02 §2.16 (The three aims, Aiming, Trigger control), §2.6 and §2.8, src/sim/battle/projectile_system.gd (lead, lead_error, pattern_point), combat_system.gd, docs/design/arena/07-projectiles.md.

Model, behind fire.aim_model:
1. Omniscient aim starts from the existing intercept. Speculative aim is what the unit believes, from the squad's Instinct and Prowess misreading the target's position and heading. Effective aim is where the shot goes, and carries an error from tick to tick. Lobbed fire also carries an error in range. Look for values that can be cached and reused across a squad.
2. Error grows from recoil, own movement and the target changing course. A new target resets it (default), with carrying over as an option.
3. Corrections shrink it along two separate axes: how often a correction heads toward true (an accumulator, no dice), and how close to true it lands.
4. Trigger control: fire while speculative aim is good enough, hold until it isn't, then let the weapon settle. A burst is one attack and finishes. In full auto the unit eases off once it recognises a kill. Fire mode choice uses the same values.
5. Pools drive it: Instinct for noticing, tracking and correction rate; Prowess for correction quality and judgement; Stamina for recoil fatigue. Unit and weapon stats scale them. There is no Precision stat.
6. Weapon support as separate, composable properties: firing arc, mounted, braced, stabilised. Swinging an arc counts as repositioning.
7. Caps on every growth and correction term, per weapon and per unit.

Show these three clearly in one overlay: a line trooper with a machine gun who never settles in full auto; a snap-shooter who hits true on a rhythm; a brute who rarely hits true but whose spread stays tight. If the two axes can't produce all three, say so before adding a third.

Generated grid: pool levels x weapons x targets (still, crossing, approaching, weaving) x distances x own movement. Weapons should include ones the game lacks: automatic rifle, carbine, marksman rifle, automatic shotgun, LMG with and without a tripod, charge-up, slow projectile, lobbed, vehicle-mounted with an arc. Put them in a workshop-only package.

Check by relation: better pools hit at least as often, slow careful carbine fire is almost unaffected by handling, weaving targets are hit less by slow projectiles, a tripod costs less Stamina, and nothing runs away at pool extremes.

Done when: the three characters read clearly to the owner, the relations hold, and the cost is within budget.
```

## 8. Friendly fire and lane discipline

```text
Let shots hit friends, and make shooters care according to their skill.

Read: GDD 02 §2.16 (Friendly fire, Lane discipline), projectile_system.gd (_foe, _first_crossed), health_system.gd, battle_activity.gd.

Build:
1. Projectile size as data, 0.1 m wide for rifle rounds, swept along the path. Projectiles hit whatever they meet: friend, target or another enemy, before the target or beyond it. Bursts too. Lobbed shots pass over bodies. No exemption for squad-mates.
2. The damage is the normal pipeline with a friendly_fire tag. Replace the scattered `if enemy` checks in health_system.gd with one table of what follows a hit: Hit Points, death and Stamina lost to wounds apply; score, Morale, Prowess and Legend don't. Decide the effect-language hooks ("hit", "damaged") explicitly, so an on-hit bonus isn't farmed off friends. Healing keeps working.
3. A fire mask per unit: one flag per reason not to fire. Extend BattleActivity.Hold so the UI, probes and sim share one list. Add: friend in lane, lane about to close, waiting for a charging weapon.
4. The lane check, cheap first: a coarse test for any friend near the line, then an exact one only when needed. Compare at least two methods (for example an angular sector mask and a sorted strip across the line of fire) and keep the one that measures best.
5. Judgement: the shooter tests the lane with its speculative aim. Poor Instinct and Prowess get it wrong. Don't add a separate chance of friendly fire.
6. Blocked shots: recognising and acting take about 1 second for infantry, by weapon, state, Instinct and Prowess. Then another target, another fire mode, a side-step (never on Hold), or firing through.
7. Friends the shooter can't see: a poor squad doesn't know they are there. A skilled one remembers their last position and heading, trusted less with time. The hold reason shown to the player gives no position.

Generated grid: pool levels x weapons x targets x friends in the way (none, one crossing, a static rank, a moving squad, a melee, an invisible squad) x distance to friend and to target.

Hit size: the 1 x 1 m footprint (MF1Q14) is the body a 0.1 m round has to miss. Run the grid at several formation spacings, then with smaller hit shapes. Rear ranks may find no lane at tight spacings. Show the owner the table and let them choose.

Check: skilled units hit few friends, poor ones measurably more, enemies behind the target get hit, and total damage doesn't collapse from over-holding.

Done when: the grid shows that spread, and each held shot can name its reason in the workshop.
```

## 9. Lanes inside a squad

```text
Make a squad arrange itself so its units don't block each other.

Read: GDD 02 §2.16, FormationFit, firing_positions.gd, and the results of prompts 4 and 8.

Build:
1. Score a slot arrangement by lanes blocked, distance to walk, coherency, terrain, and the facing the squad intends to end in.
2. Let units trade slots when it clears lanes, with a cost for swapping and a freeze near arrival so they don't dance.
3. Apply it on the way as well as on arrival, weaker while moving.
4. Skip squads that gain nothing: no enemy in any firing arc, weapons that can't fire on the move while moving, lobbed weapons, a single unit.
5. Let unit stats matter, such as the member that handles sustained fire best standing where it can fire first.
6. Reuse the firing-position search and its per-tick caps. Extend it before adding a second search.

Scenarios: squads of 5 to 50 with matched and mixed weapons; open ground, a corridor, a corner, a ridge of cover; the enemy moving from front to flank; approach in column then deploy into line.

Done when: more units have a clear shot than with fixed slots, time to first volley doesn't get worse, and movement still looks calm to the owner.
```

## 10. Coordination between squads

```text
Let nearby friendly squads share firing lanes while still getting where they are going. Movement comes first when the two conflict.

Build in this order, stopping for the owner to watch after each:
1. Coordination groups: join when coherency areas overlap, leave at 1.25 times that. Same player only. Groups chain with no size cap; measure ten squads in one group. If that is too slow, split by what the squads are doing, never by count, and ask the owner first.
2. The base case: a firing squad holds while a moving squad's clump is between it and its target.
3. Lane pull: squads moving together share positions and facing, and drift into places that leave lanes open. It fades as headings diverge. Squads that aren't shooting yield to ones that are.
4. Awareness of weapons: full auto drops to semi to fire through gaps; units pause before crossing a weapon that is charging.
5. Idle squads: notice enemies coming toward them, by Instinct and Prowess within vision and weapon range, and set up a firing line together. The squad's centroid stays within 3 m of where it went idle. Hold never moves.
6. Yield priority and timeouts, so nobody waits forever.

Scenarios: two and three squads abreast, in column, crossing at 0 to 180 degrees, one retreating through a firing line, sharing a choke toward different goals with and without enemies, and stationary groups of mixed weapons and skill as a target walks in. Repeat key ones just outside coordination range, where only shooter skill protects friends. Include one where friends become invisible.

Done when: coordinated groups out-damage uncoordinated ones on the same move with little arrival delay, no scenario deadlocks, and the cost stays within budget with 10 squads in one place.
```

## 11. Scale, tuning, switch-over

```text
Make the new behaviour the default in `core` and `arena`, and remove what it replaces.

1. Run the MF1 bench at middle and large scale. List the costliest systems with numbers. Optimise in GDScript first; if that can't reach the budget, bring the owner a measured case for native code (GDD 04 allows it only on evidence).
2. Check that forecasts and the reaction window still feel immediate at the large scale.
3. Tune with the owner in the workshop. Then check balance with `hx sim run` against the last baseline: battle length, seat fairness, friendly fire share, damage by archetype.
4. Re-bake navigation if needed, switch `core` and `arena` over, and start a new baseline era.
5. Go through the quarantine. Restore, rewrite or delete each test, with the reason. It ends empty.
6. Check the arena with `hx arena tourney` before and after: game length, stalemates, balance. Then delete the switches and the old paths.
7. Update the GDD from "specified" to "built", with measured numbers.

Done when: the suite is green with an empty quarantine, the budget holds, and the owner has played a full skirmish on it.
```

## 12. Commands

```text
Add two orders that suit squads that think for themselves. They wait until the owner is happy with how squads behave on their own (MF1Q9).

Read: GDD 02 §2.15, 08, battle_intents.gd and the war room's battle order controls. Orders go through the Game API and validation, so AI controllers and scenarios can use them too.

1. Drawn formation (the reference is BAR): drag a line, straight or curved, and the selected units spread evenly along it.
   - Each squad takes one continuous stretch, ordered so paths don't cross.
   - A stretch longer than a squad's coherency allows is shortened, and the preview shows it.
   - Units landing on ground they can't enter move to the nearest place they can.
   - Alt + right click already forms a line. Extend that rather than adding a rival.
2. Attack area (the reference is the owner's description of Dawn of War 4's "attack best target"): drag over an area, and each squad fights the best targets inside it.
   - Choose with TargetPolicy, and spread squads across targets by weapon fit.
   - Settle what happens when the area is empty, hidden or cleared. Suggested: advance to it, then go idle.

Show both in the planning forecast. Support rebinding through GUIDE and put strings in locales/en.csv.

Done when: both work from mouse, API and a workshop script, replay identically, and pass the UI tour.
```
