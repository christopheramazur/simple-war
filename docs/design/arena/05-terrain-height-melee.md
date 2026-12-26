# Creature Arena 05: terrain shaping, height and melee space

**Status:** proposed design. Nothing here is built except the engine pieces named in section 4 ("built" means in `src/sim/battle/` today). Numbers are starting points for tuning, not balance.

**Legal line:** every creature, move, element and item name in this file is an original placeholder. The mechanics are general (burrowing, walls, height, knock-back). Element names are from the brief's list: Ember, Tide, Bloom, Volt, Stone, Gale, Frost, Venom, Mind, Shade.

**Engine terms used below:** a *cell* is a 1 m square of the battle grid. A *tick* is one simulation step (10 per second by default, `tps` in `battle_rules.gd`). A *turn* is 100 ticks in the current duel scenarios (10 s). A *feature* is the terrain type of a cell (open ground, forest, wall). A *route class* is a set of per-feature costs that a squad uses to plan its path. All numbers are integers or fixed point. There are no floats in the sim.

---

## 0. Why this topic exists

The arena's first version has fixed ground. The map is painted once, routes and line of sight are answered from it, and nothing moves. That is good for determinism and speed, and it is why the engine is fast. It also means a creature cannot change the field, which removes some of the most readable plays a handler can make: dig under the enemy, drop a boulder into a doorway, wall off a road, lay a field of hazards, stand on a hill.

This file covers five things:

1. **Runtime terrain moves**: burrowing and its tunnels, thrown boulders, barriers, pits, and laid hazards.
2. **Protection**: a personal shield that weakens when used again and again.
3. **Height**: raised ground, what it changes, and how the 2D isometric view shows it.
4. **Melee space**: contact, lock, push, and bracing.
5. **How any of this stays deterministic and cheap** on top of the existing routing and line-of-sight code.

The rule that governs all of it: the base map stays as it is. Changes made during a battle are a small, saved, hashed overlay on top of it. Everything that is derived from the terrain (routes, line of sight, the effective grid) is rebuilt from base plus overlay, and never saved or hashed. That is the same pattern the sim already uses for line of sight (`docs/design/u1/firing-positions-los.md`, section 3.4).

---

## 1. What the player sees and does

### 1.1 The handler's actions

A handler gets new orders for a creature (one-unit squad) or a squad. Each one is an ability with an activation cost. Costs use the arena's pools: energy, and move points where a move needs them.

| Action | Who | What it does on the map | Visible to the enemy? |
|---|---|---|---|
| Boulder Toss | Ridgebuck (one creature) | Throws a 2 x 2 m boulder at a point 6 to 12 m away. It lands, hurts what it hits, and stays. | The boulder, yes, once it lands. The thrower, yes. |
| Stone Barrier | Any creature with the Stone element | Lays a straight wall up to 12 m long. Blocks walking and direct sight. Lasts 3 turns or until broken. | Yes. |
| Shellguard | Pebblewarden | Gives its own creature a shield for the turn. Repeat uses in a row give less. | The shield, yes. The amount, only when the shield is hit. |
| Burrow | Gravelmole | Digs in over 2 s, then moves underground and leaves a tunnel. | The dig, yes. The creature underground, no (see 2.5). |
| Burrow Strike | Gravelmole, from underground | Surfaces next to a target and bites. | Yes, once it surfaces. |
| Caltrop Scatter | Cindermole | Scatters a 3 x 3 m field of spikes that hurts walkers for 3 turns. | Yes. |

### 1.2 What the handler sees before committing

- **Preview ghosts** for every terrain move: a circle for the boulder's landing zone, a line for the barrier, a dashed patch for caltrops, a ring for the burrow's reach.
- **Height numbers** on every cell when the cursor is over it (section 6).
- **Range badge** on attack previews: "+4 m, high ground" or "-4 m, low ground" (section 2.7).
- **Melee contact** shows as a red link between units that are in reach (section 2.8).
- **Shield count**: "Shellguard: next 6 absorbed (2nd use in a row)".

### 1.3 What the player does mid-battle

- Puts a boulder in a corridor to stop a charge, then watches the enemy route around it or stop.
- Burrows a creature behind an enemy line, lets it surface next to a weak unit, and then drops back underground.
- Breaks a barrier with a squad that has the demolish trait.
- Holds a hill with a creature on the high cell, and reads the enemy's shots as "-4 m" and stopped by a ridge.
- Lays caltrops across a road, then sees the enemy's walking squads take the long way round.

### 1.4 What the player must not see wrong

- A burrowed creature must not appear in a list of the enemy's visible units.
- A boulder or wall must never appear in one place for one player and somewhere else for the other.
- A shield must never show as "0" when it has absorbed something earlier in the turn.

---

## 2. The rules, precisely

### 2.1 The terrain layer model

**R1.1.** The base map is read-only during a battle. It is the painted battle map, compiled into `BattleRules` by `BattleTerrains.compile_terrain` (`src/sim/battle/battle_terrains.gd`). Nothing in a battle writes to it.

**R1.2.** Runtime changes go into an **overlay**, a list of records kept in `BattleState`. Each record has:

| Field | Meaning |
|---|---|
| `cell` | Cell index (`y * width + x`) of the cell it changes. A boulder has four records, one per cell, that share one `group`. |
| `group` | Id of the move instance that created it (for expiry and HP). |
| `feature` | The feature the cell shows now. |
| `under` | The base feature the cell returns to when the record ends. |
| `hp` | Hit points of the group (boulder, barrier, wall). 0 for hazards with no HP. |
| `expire_tick` | Tick the record ends. -1 for "until removed". |

**R1.3.** The **effective grid** is `under` replaced by the overlay's `feature` where a record exists. It is derived. Recompute it for the changed cells only, or the whole grid in version 1. It is never saved or hashed.

**R1.4.** A cell holds **one** overlay record at a time. Priority when a new record lands on an occupied cell: a boulder or barrier cannot land on another boulder or barrier (the placement moves to the nearest free cell in ring order, then lowest index). A boulder may land on a tunnel or a pit: the new record replaces it and the old record is dropped, so the old tunnel timer or pit no longer exists.

**R1.5.** Every change bumps `terrain_epoch`, a counter in `BattleState`. The epoch is hashed. Caches compare against it (section 2.9).

**R1.6.** Elevation is never changed at runtime in version 1. Only features change. So the height layer stays static and only the feature-based line of sight can move.

### 2.2 Boulder Toss (thrown boulder that stays)

**R2.1 Activation.** Energy cost 20. Cooldown 2 turns. The target point is 6 to 12 m from the thrower's cell, and at least 4 m. Needs no line of sight, the same as an indirect fire mode.

**R2.2 Landing.** The boulder lands on the aim cell plus a scatter offset of up to 2 m, drawn from the battle's seeded stream `terrain.scatter` (fixed-point integer offset, rounded to cells). The landing cell is the top-left of a 2 x 2 cell footprint.

**R2.3 Damage on landing.** A unit with any cell of the footprint takes 8 crush damage. A unit in the ring of cells around the footprint takes 3 crush damage. Units in the footprint are pushed out to the nearest passable cell (ties by lowest cell index) with the push rule in 2.8.

**R2.4 The obstacle.** Each cell of the footprint is feature `boulder`. It is impassable, so its cost is 0 for every movement profile that does not list its own cost for it (the GDD's impassable rule, section 2.14). A profile can list one: flyers can be given a cost of 100 for `boulder`. The feature blocks direct line of sight (`blocks_los`) and does not block indirect fire.

**R2.5 HP.** The group has 30 HP. Any damage to any cell of the group reduces the group's HP. At 0 HP the four cells become `rubble` (see 2.3, R3.5), for 2 turns, then return to `under`.

**R2.6 Duration.** Permanent until its HP is gone (`expire_tick` = -1). A scenario can set a limit, for example 4 turns in a lab.

**R2.7 Landing on a unit that is still moving.** The landing happens at the tick the order resolves. A unit that walks into the footprint after landing is stopped by the terrain collision rule (`movement_system.gd`), not hit.

### 2.3 Stone Barrier (walls)

**R3.1 Activation.** Energy cost 15. Cooldown 1 turn. Two points define a straight line, snapped to a horizontal, vertical or 45 degree line, up to 12 cells, 1 cell thick.

**R3.2 Placement rule.** No cell may hold a living unit, a boulder, or a barrier. A cell that holds a pit or tunnel is allowed: the barrier replaces the record (R1.4).

**R3.3 Feature.** Each cell is feature `barrier`. It is impassable in the same way as R2.4: cost 0 unless a profile lists a cost for it. A creature that climbs walls can have `barrier` at 100 in its profile. The feature blocks direct line of sight and does not block indirect fire.

**R3.4 Durability.** Each cell has 20 HP. The group is the whole line. A demolish attack (2.3, R3.6) reduces the HP of the cell it hits. Each cell at 0 HP becomes rubble. (Keeping HP per cell lets a line be breached at a point rather than all at once.)

**R3.5 Rubble.** Feature `rubble`: passable for everyone at cost 150%, does not block line of sight, lasts 2 turns, then returns to `under`.

**R3.6 Demolition.** A unit with the `demolish` trait deals 2 demolish damage per tick to one barrier, boulder or wall cell within 1 m of it (the nearest, then lowest index). One unit clears a 20 HP cell in 10 ticks. This is the only way to break a barrier or boulder in version 1. Shots never reach a wall because a wall blocks the line of fire, so a direct shot never selects it.

**R3.7 Duration.** 3 turns (`expire_tick` = placement tick + 300). Any cell still standing when it expires becomes rubble (R3.5).

**R3.8 Why walls do not soak shots.** A blocked line of fire means no shot is fired (`LineOfFire.check` returns BLOCKED). Soaking would mean a new rule that a shot aimed past a wall hits the wall. That is a decision for the owner (section 10, D3). Version 1 says no.

### 2.4 Shellguard (protect)

**R4.1 Activation.** Energy cost 10. Usable once per turn. Its shield lasts until the end of the turn it was cast in, or until it is used up.

**R4.2 Amount.** The shield absorbs damage before it reaches HP, through the absorption that the defence profile already has (`absorb` in `data_schema.gd`, flat and percent, keyed by damage type). Shellguard sets `flat` to a base of 12 for every damage type, for the turn.

**R4.3 Repeat decay.** A window tracks uses. Each use after the first, in the same window, gives less:

| Use in the window | Share of base | Flat absorb |
|---|---|---|
| 1st | 100% | 12 |
| 2nd | 50% | 6 |
| 3rd | 25% | 3 |
| 4th and later | 0% | 0 (the cast still costs energy) |

**R4.4 Window.** The window is 3 turns from the last use. If no use happens in 3 turns, the count returns to zero. A cast in the next turn continues the count.

**R4.5 Shown numbers.** The shield shows its current absorb ("next 6"), and the count ("2nd in a row").

**R4.6 Stacking.** A second shield on the same unit in the same turn does not stack. The second cast is refused, and it does not cost energy.

**R4.7 Example.** A Pebblewarden takes 30 damage each turn for four turns, and shields every turn. HP lost per turn: 18, 24, 27, 30 (30 minus 12, 6, 3, 0). After three quiet turns, the next shield is 12 again.

### 2.5 Burrow, Burrow Strike, and tunnels

**R5.1 Dig.** Energy cost 15 to start. The unit spends 20 ticks in state `digging` (2 s). While digging it can be hit normally, cannot fire, and cannot move.

**R5.2 Underground.** Then state `burrowed`. While burrowed:

- It cannot be targeted by direct or indirect fire, or by melee. The shot gate (`CombatSystem.shot_gate`, `LineOfFire.unit_shot`) skips it, the same as a dead unit.
- It cannot fire or be engaged. An enemy squad whose only target is a burrowed unit sees "no target".
- It moves at 50% of its walk speed, under open ground only. It cannot pass an impassable cell (walls, water, barriers).
- Upkeep: 1 energy per 10 ticks. When energy is 0, it surfaces at once (the same auto-off rule as toggles in the ability system, `ability_system.gd`).

**R5.3 Tunnels.** Each cell a burrowed unit enters becomes feature `tunnel`, an overlay record with `expire_tick` = now + 600 (6 turns) and `under` = the cell's base feature. A tunnel:

- is passable for walkers at cost 80% (it is packed earth, so it is a little faster than open ground). Flyers cost 100 (no change).
- does not block line of sight.
- is public: the map shows it to both players (section 2.10).

**R5.4 Collapse.** When a tunnel's timer ends, the cell becomes feature `sinkhole` (pit rules, 2.6). A unit standing on it when it collapses takes 4 impact damage and is pushed to the nearest passable cell (ties by lowest index).

**R5.5 Surfacing (Burrow Strike).** Choose a point within 3 m of the burrowed unit. The unit moves to it, then spends 10 ticks in state `surfacing` (targetable, cannot fire). Then it strikes the nearest enemy unit within 1 m of its new cell for 14 bite damage and pushes it 1 m (2.8, R8.3). After the strike it stays on the surface and is an ordinary unit.

**R5.6 Re-burrow.** A surfaced unit can burrow again after 2 turns (a cooldown), at the cost in R5.1.

**R5.7 Tremor (the counter).** An enemy ability (energy 12, Stone element) reveals every burrowed unit within 4 m of a point for 30 ticks. A revealed unit can be targeted normally during those 30 ticks, and afterwards goes back under.

**R5.8 Creatures that cannot burrow.** A burrowing creature with a heavy profile (`heavy_foot`) may be given `burrow: false` in its data. Such creatures cannot use R5.1.

### 2.6 Pits and Caltrop Scatter (hazards laid on the ground)

**R6.1 Pit (feature `sinkhole`).** Impassable for walkers (cost 0), passable for flyers (cost 100). Routes avoid it, and a push into it is dropped (2.8, R8.3). A pit is a **trap for arrivals**: a unit that arrives by deployment, reinforcement or recall onto a pit cell its handler chose falls into it. Normal deploy snapping (GDD 02 section 2.14) never picks a pit, so this needs gap G17.

**R6.2 Fall into a pit.** A unit that arrives on a pit takes 6 impact damage and is **trapped** for 20 ticks: it cannot move, but it can fire. A flyer that arrives on a pit hovers and takes no fall. A unit standing on a tunnel when it collapses uses R5.4 instead (4 impact, moved out), not this rule.

**R6.3 Caltrop Scatter.** Energy cost 10. Range 6 m. A 3 x 3 m patch of feature `caltrops`. Lasts 3 turns (`expire_tick`).

**R6.4 Effect on walkers.** Walkers standing on caltrops move at cost 200% (half speed), and take 2 piercing damage every 10 ticks while standing there.

**R6.5 Effect on flyers.** Flyers pass over caltrops at cost 100. Whether they also take the damage needs a condition the effect language does not have yet ("the unit is a walker", section 4, gap G7). Until G7 is built, caltrops hurt every unit standing on them, or D5 (section 10) decides that flyers are exempt in the meantime.

**R6.6 Route avoidance.** For the walker route class, caltrops cost 200. A three-cell crossing adds three cell-steps, so a squad takes a detour shorter than 3 m and walks through a longer one.

### 2.7 Height (raised ground)

**R7.1 Levels.** Each cell has an integer level from 0 to 3. One level is 200 cm of height. A standing unit's eyes are 150 cm above its cell's ground (`eye_cm = 150 + 200 * level`). Elevation is a second layer in the battle map (the reserved elevation layer, Data Model section 3.5). It is static.

**R7.2 Range.** For a shot from cell level `Ls` to target level `Lt`, let `d = clamp(Ls - Lt, -2, 2)`. The weapon's reach (direct and indirect) changes by `2 m * d`. So each level of height difference gives **+2 m** of reach from high ground, and **-2 m** from low ground. The cap is +4 m and -4 m.

Example: a weapon with 12 m reach fires 16 m from level 2 down to level 0, and 8 m from level 0 up to level 2.

**R7.3 Accuracy.** Unchanged in version 1. The data field `height_accuracy_pct_per_level` exists with default 0, so a ruleset can switch it on.

**R7.4 Line of sight.** The sight line runs between the two eye points. A raised cell between them blocks the line if its top (`200 * level`) is above the sight line at that cell. The sight line height at a point a fraction `t` of the way from shooter to target is `eye_s + (eye_t - eye_s) * t`. In integers, with the distance along the major axis as the parameter, this is a cross-multiplied comparison (no division).

Raised cells do not count toward `LOS_DEPTH` (the feature rule of two blockers). A raised cell blocks at any count. Feature blockers keep their existing rule. Both apply.

**R7.5 Fast accept.** If `200 * max_level_in_the_segment_bounding_box <= min(eye_s, eye_t)`, the line is clear with no walk. Most long open sightlines take this path.

**R7.6 Example.** Two level 0 units (eye 150 cm), 10 m apart, with a level 1 cell (top 200 cm) on the line: the sight line is 150 cm, the top is 200 cm, so the cell blocks. A level 2 unit (eye 550 cm) on that cell sees over it.

**R7.7 Walking uphill.** A walker moving onto a cell that is higher than its previous cell loses 15% speed per level gained, to a floor of 60%. Walking downhill gives no bonus. This is applied as a speed factor in `movement_system.gd` (`_unit_max_speed`), not in the route. Routes still plan on flat costs (gap G8).

**R7.8 Falling.** A unit that ends up on a cell 2 or more levels below its previous cell takes 3 impact damage per level fallen, to a cap of 12. A fall of 1 level costs nothing.

**R7.9 Knock-off.** A push (2.8) onto a lower cell follows R7.8 if the drop is 2 or more levels. A push onto a cell that is one level lower moves the unit normally.

**R7.10 Sight.** Observers on raised cells see further: +1 m of sight per level above the target (cap +2 m). This is a squad stat modifier with an `on_feature`-style condition on height, so it needs the height condition of gap G9. Off until built.

**Built (sw-l1su.30).** `src/sim/battle/elevation.gd` holds the rules; the ruleset's `height` block is the switch (`elevation`, off in core's `standard`, on in the arena's `arena_height`, which `arena_rules` and the arena format scenarios use). Choices made in the build:
- The height layer is static data compiled from the map (`BattleRules.elev`, empty with the switch off) and hashed in `BattleState.state_hash` only when on, so flat battles hash as before.
- R7.2 applies at every range gate (`BattleRules.reach`: the shot gate, target choice, reach checks, firing positions; their broadphases pad by the cap). Minimum range is unchanged.
- R7.5's fast accept uses the whole map as the box (the map's highest level against the lower eye); the walk is the cells `LineOfSights.jump` walks, so features and height judge the same cells. The answer is cached with the feature answer. The 8 m awareness radius still sees through everything.
- R7.7 reads the point 1 m ahead toward the unit's goal: if it is higher than the unit's cell, top speed drops for that tick, so a climber slows over the last metre before the step.
- R7.8 checks each unit's level before and after the move pass; falls go through the damage queue (no attacker) as `fall_damage_type` (default `crush`) and log `unit_fell`. Pushes call `Elevation.land` (the boulder crush push now; the melee push of §2.8 when it is built).
- R7.10 is applied directly in vision (`VisionSystem`, `LineOfFire.own_sight`) rather than as a stat modifier, so gap G9 is not needed for it.
- R7.3 (`height_accuracy_pct_per_level`) is in the schema at 0 and not read.
- On the arena field (`arena_field`) the hill hides the two sides' stands from each other: creatures close or climb before they fire.

### 2.8 Melee space (contact, lock, push, bracing)

**R8.1 Melee mode.** A weapon mode with `reach_m: 1.5` and `min_range_m: 0`. It is a short-range weapon in the existing model (GDD 02 section 2.15, Charges). It fires without a line-of-sight test, because it is within the 8 m awareness distance that always counts as visible (`BattleRules.AWARENESS`).

**R8.2 Contact.** Two units are in contact when the distance between their centres is at most `reach_m + target_radius`. Radii by size class (the arena's footprints, in cm): small 30, medium 50, large 90, huge 160.

**R8.3 Push (knock-back).** A hit with `push_cm` (default 0) pushes the target directly away from the attacker's centre. The distance is `push_cm * (100 - resist_pct) / 100`, where resist is by size class: small 0%, medium 25%, large 60%, huge 90%. The push moves the unit by one step on the terrain-collision rule (x first, then y, else the push is dropped, `separation.gd` and `movement_system.gd`). A push cannot enter a cell the unit cannot enter.

A push onto lower ground applies R7.8 and R7.9.

A friendly unit never pushes another friendly unit. Pushes are not body blocking: they move the target and nothing else.

**R8.4 Lock.** A unit in contact with an enemy is **locked** while it stays in contact. A locked unit that moves to increase its distance from every enemy in contact moves at 50% speed. The lock is released after 10 ticks without contact. Moves toward an enemy, and attacks, are not slowed.

**R8.5 Brace (reaction).** Costs 8 Instinct, like Halt in `equipment.json`. For 10 ticks: the unit is not pushed, it gains +20 points of block chance (the block already in the damage pipeline, `DamagePipeline`), and it cannot move.

**R8.6 Body blocking is not in this file.** Version 1 has no body blocking (GDD 02 section 2.14). So a line of braced units slows an enemy through the lock rule but does not stop it. Body blocking is gap G11, and an owner decision (D6).

**R8.7 Engagement count.** A unit's engagement is the number of enemy units in contact. This is shown in the inspection (section 6). It is not a rule.

### 2.9 Determinism and cache invalidation

**R9.1 Event order inside a tick.** Terrain events are resolved in this order, and each step is sorted so that ties are decided:

1. **Expiries and collapses**: records with `expire_tick` at or before this tick, sorted by expire tick, then cell index.
2. **Orders that place terrain**: landings and barrier lines in the order the order batch lists them (the batch order is already deterministic, `battle_orders.gd`).
3. **Scatter draws**: from the stream `terrain.scatter`, derived from the battle seed and the action's index, so one action's draw never shifts another's.
4. **Pushes and falls**: sorted by unit ID.
5. **Hazards**: damage on caltrops and pits, sorted by unit ID.

Changing this order changes the state hash. Tests fix it (section 7, T14).

**R9.2 Hash and save.** `BattleState.state_hash()` (`battle_state.gd`, line 184) gains the overlay records (sorted by cell, then group) and `terrain_epoch`. `_snapshot_extra` (line 148) saves the same. A restored battle rebuilds the effective grid and the derived caches (R9.4).

**R9.3 Route cache.** The route planner (`battle_route.gd`) keeps caches keyed on (frame, route class, start cell, goal cell): `_cache`, `_goal_trees`, and the per-class costs and regions (`_costs`, `_regions`, `_min_costs`, and the flipped copies). The gate graphs (`_gates`, from `route_gates.gd`) are baked per route class.

There is no invalidation method in version 1: no function in `battle_route.gd` clears these. A terrain change therefore needs:

- a new method, `BattleRoute.invalidate(classes, cells)`, that clears the caches for the affected route classes;
- the same clear in `fork()` copies (forecast copies must see the change too);
- a re-plan for squads whose current leg is no longer clear. A squad checks its leg with `straight_clear` on the new costs each time the leg is used. If the leg is blocked, it asks for a new waypoint from its current cell.

**R9.4 Line-of-sight cache.** `BattleRules.los` (`battle_rules.gd`, around line 422) reads `los_dist` (a byte per cell, the Chebyshev distance to the nearest blocker) and `los_cache` (8192 slots). The rule is the same as in `docs/design/u1/firing-positions-los.md` section 6: a terrain change needs the field rebuilt. Version 1 uses:

- a full rebuild of `los_dist` with `clear_los_memo()` (`battle_rules.gd`), at most once per tick, after the batch of changes for that tick;
- the cache is dropped with it.

A local update (only the cells whose distances can change) is the later optimisation. It must be checked against the full rebuild cell by cell (T16). No timing is measured yet for the full rebuild on a 200 x 100 map: that is step 2 of the build order.

**R9.5 Budgets.** Replanning is expensive. The measured numbers from `02 Rules Spec.md` section 2.14 are about 17 ms for a plan across open ground with forests, about 48 ms through a comb of walls, and 2 microseconds from the cache. So a terrain change that invalidates twenty squads' legs at once would cost about a second in one tick. The rule:

- at most **two replans per tick per battle**, the same budget the firing-position search uses (`firing_positions.gd`);
- the queue is ordered by squad row;
- a squad waiting in the queue keeps its old leg for at most 10 ticks, then stops and waits.

**R9.6 Forecasts.** The forecast copy (`BattleRules.forecast_copy`, line 294) copies the overlay and rebuilds the derived grids on the caller's thread first (`los_ready`, `BattleRoute.warm`). Forecast threads only read.

**R9.7 Fixed-point rules.** All heights, distances and times are integers (cm, cm of reach, ticks). A percentage is an integer 0 to 100 or 0 to 1000. No divisions that round differently on two machines: use integer division with a fixed rounding rule and write it in the helper's comment, the way `Fixed.round_div` does.

### 2.10 Who sees what

**R10.1 Terrain is public.** Boulders, barriers, caltrops, pits, rubble, and tunnels are visible to both players (the GDD says battle terrain is never hidden, section 2.14, Fog). A tunnel is public because it is terrain. A creature below ground is not terrain; it is a unit.

**R10.2 Burrowed units are hidden.** A burrowed unit is absent from the enemy's visible-unit list and from every enemy's targeting. What the enemy sees is the surface ripple (a cell marker, public, shown as "something under here"), and only when the enemy sees that cell. It has no hit points, no squad name, and no stat readout.

**R10.3 Shields are visible.** Their amount is visible to the owner. An enemy sees the shield when it takes a hit ("absorbed 6").

**R10.4 Tremor reveals.** A revealed burrowed unit is shown to both sides for its 30 ticks.

### 2.11 Budgets at a glance

| Thing | Limit |
|---|---|
| Overlay records | 4 per boulder, up to 12 per barrier line, 9 per caltrop patch. A battle holds at most 512 records (proposed). |
| Route replans | 2 per tick per battle. |
| LoS field rebuild | once per tick, only when the terrain epoch changed. |
| Burrowed units per side | 4 (proposed), so the tunnel count stays bounded. |
| Tunnel cells | 600 per battle (proposed). |

---

## 3. The data: JSON sketches

These follow the package format in `data/packages/core/defs/` (`{"id", "kind", "values"}`). The keys are proposed. Before any of them is used, check each key against the schema in `src/sim/data/data_schema.gd`. Keys marked **new** need engine work (section 4).

### 3.1 Features (terrain)

```json
{"id": "boulder", "kind": "feature", "values": {
  "name": "Boulder", "color": "5a5650",
  "blocks_los": true, "impassable": true, "hp": 30}},
{"id": "barrier", "kind": "feature", "values": {
  "name": "Stone barrier", "color": "9a9488",
  "blocks_los": true, "impassable": true, "hp": 20}},
{"id": "rubble", "kind": "feature", "values": {
  "name": "Rubble", "color": "6b655c",
  "terrain_cost_pct": {"walker": 150}, "lifetime_turns": 2}},
{"id": "tunnel", "kind": "feature", "values": {
  "name": "Tunnel", "color": "3a2e24",
  "terrain_cost_pct": {"walker": 80}, "lifetime_turns": 6}},
{"id": "sinkhole", "kind": "feature", "values": {
  "name": "Sinkhole", "color": "101010",
  "impassable": true, "fall_impact": 6, "trap_ticks": 20}},
{"id": "caltrops", "kind": "feature", "values": {
  "name": "Caltrops", "color": "7a3b2e",
  "terrain_cost_pct": {"walker": 200}, "hazard": {"damage": 2, "type": "pierce", "every_ticks": 10},
  "lifetime_turns": 3}}
```

`terrain_cost_pct` is the existing movement-profile field (`battle_unit_profiles.gd`, line 20). The sketch above writes it on the feature for readability. In the engine it lives on each movement profile, keyed by feature id. The sketch is a note for the author, not the final format. See gap G4.

### 3.2 Battle map with elevation

The battle map's `cells` list (Data Model section 3.5) gains an `elevation` field. Shapes are read in order, so a later entry overwrites an earlier one.

```json
{"id": "hill_field", "kind": "battle_map", "values": {
  "name": "Field with a hill",
  "width": 120, "height": 80, "base": "open",
  "cells": [
    {"feature": "forest", "x": 50, "y": 10, "w": 20, "h": 15},
    {"elevation": 1, "x": 30, "y": 30, "w": 40, "h": 30},
    {"elevation": 2, "x": 42, "y": 40, "w": 16, "h": 10},
    {"feature": "ruins", "x": 54, "y": 50, "w": 12, "h": 10}
  ]}}
```

`elevation` (**new**, a `cells` entry key) sets the level 0 to 3 of its rectangle. A cell with no `elevation` is level 0. A stamp copies elevation the same way it copies features (`battle_terrains.gd`, `raster_map`).

### 3.3 Moves as abilities

Moves use the existing ability format (`equipment.json`: `kind: ability`, a `bundle`, an `activation`). The effect operations shown are **new** and are listed in section 4.

```json
{"id": "boulder_toss", "kind": "ability", "values": {
  "name": "Boulder Toss", "bundle": "boulder_toss_effects",
  "activation": {"costs": {"energy": 20}, "cooldown_turns": 2,
                 "target": {"point": true, "range_m": [4, 12]}}}},
{"id": "boulder_toss_effects", "kind": "bundle", "values": {
  "name": "Boulder landing", "tags": ["terrain"],
  "effects": [
    {"op": "place_terrain", "shape": "square", "size": 2, "feature": "boulder",
     "scatter_m": 2, "when": "apply"},
    {"op": "damage", "amount": 8, "type": "crush", "area": "footprint", "when": "apply"},
    {"op": "damage", "amount": 3, "type": "crush", "area": "ring", "when": "apply"}
  ]}},
{"id": "stone_barrier", "kind": "ability", "values": {
  "name": "Stone Barrier", "bundle": "stone_barrier_effects",
  "activation": {"costs": {"energy": 15}, "cooldown_turns": 1,
                 "target": {"line": true, "max_len_m": 12}}}},
{"id": "stone_barrier_effects", "kind": "bundle", "values": {
  "name": "Stone barrier", "tags": ["terrain"],
  "effects": [
    {"op": "place_terrain", "shape": "line", "feature": "barrier", "lifetime_turns": 3, "when": "apply"}
  ]}},
{"id": "shellguard", "kind": "ability", "values": {
  "name": "Shellguard", "bundle": "shellguard_effects",
  "activation": {"costs": {"energy": 10}, "once_per_turn": true}}},
{"id": "shellguard_effects", "kind": "bundle", "values": {
  "name": "Shellguard", "tags": ["shield"],
  "effects": [
    {"op": "absorb", "flat": 12, "scope": "all_types", "until": "end_of_turn",
     "decay": {"window_turns": 3, "shares_pct": [100, 50, 25, 0]}}
  ]}},
{"id": "burrow", "kind": "ability", "values": {
  "name": "Burrow", "bundle": "burrow_state",
  "activation": {"costs": {"energy": 15}, "cooldown_turns": 0,
                 "upkeep": {"energy_per_ticks": 10}}}},
{"id": "burrow_state", "kind": "bundle", "values": {
  "name": "Burrowed", "tags": ["state"],
  "effects": [
    {"op": "set_state", "state": "digging", "ticks": 20, "when": "apply"},
    {"op": "set_state", "state": "burrowed", "when": "expire"},
    {"op": "tunnel", "feature": "tunnel", "lifetime_turns": 6, "when": "move"}
  ]}},
{"id": "burrow_strike", "kind": "ability", "values": {
  "name": "Burrow Strike", "bundle": "burrow_strike_effects",
  "activation": {"costs": {"energy": 0}, "requires_state": "burrowed",
                 "target": {"point": true, "range_m": [0, 3]}}}},
{"id": "burrow_strike_effects", "kind": "bundle", "values": {
  "name": "Burrow Strike", "tags": ["attack"],
  "effects": [
    {"op": "set_state", "state": "surfacing", "ticks": 10, "when": "apply"},
    {"op": "damage", "amount": 14, "type": "bite", "push_cm": 100, "when": "expire"}
  ]}},
{"id": "caltrop_scatter", "kind": "ability", "values": {
  "name": "Caltrop Scatter", "bundle": "caltrop_effects",
  "activation": {"costs": {"energy": 10}, "target": {"area": true, "range_m": [0, 6], "size_m": 3}}}},
{"id": "caltrop_effects", "kind": "bundle", "values": {
  "name": "Caltrops", "tags": ["terrain"],
  "effects": [
    {"op": "place_terrain", "shape": "square", "size": 3, "feature": "caltrops", "lifetime_turns": 3, "when": "apply"}
  ]}},
{"id": "brace", "kind": "ability", "values": {
  "name": "Brace", "bundle": "brace_state",
  "activation": {"timing": "reaction", "costs": {"instinct": 8}}}},
{"id": "brace_state", "kind": "bundle", "values": {
  "name": "Braced", "tags": ["defence"],
  "effects": [
    {"op": "modify", "stat": "defence.block_pct", "amount": 20, "duration": {"ticks": 10}},
    {"op": "set_state", "state": "braced", "ticks": 10, "when": "apply"}
  ]}},
{"id": "melee_mode", "kind": "weapon_mode", "values": {
  "name": "Melee", "reach_m": 1.5, "min_range_m": 0, "push_cm": 0}}
```

`place_terrain`, `set_state`, `tunnel`, `push_cm`, `reach_m`, and `scope` on `absorb` are all new vocabulary. The effect language today has `modify`, `damage`, `heal`, `pool_flow`, `apply_bundle` and `order` (`data_schema.gd`, line 26), and `when` timings `while`, `apply`, `expire`, `every`, `attack`, `hit`, `damaged`, `kill`, `casualty` and `accumulator` (line 83). `move` and `tunnel` timing are new (gap G3). Each new op is a fixed engine word, not a script, so content stays data.

### 3.4 Height and melee constants

Put these in the ruleset (`data/packages/core/defs/` rulesets, read by `BattleRules._compile_ruleset`), not in each map.

```json
{"id": "standard_height", "kind": "ruleset_block", "values": {
  "elevation": false,
  "level_height_cm": 200,
  "eye_standing_cm": 150,
  "levels_max": 3,
  "range_m_per_level": 2,
  "range_cap_levels": 2,
  "height_accuracy_pct_per_level": 0,
  "uphill_speed_pct_per_level": 15,
  "uphill_floor_pct": 60,
  "fall_impact_per_level": 3,
  "fall_impact_cap": 12,
  "sight_m_per_level": 1,
  "sight_cap_levels": 2}},
{"id": "standard_melee", "kind": "ruleset_block", "values": {
  "lock_speed_pct": 50,
  "lock_release_ticks": 10,
  "footprint_cm": {"small": 30, "medium": 50, "large": 90, "huge": 160},
  "push_resist_pct": {"small": 0, "medium": 25, "large": 60, "huge": 90},
  "brace_ticks": 10,
  "brace_block_pct": 20}}
```

`"elevation": false` is the switch for the whole height system (D1). The ruleset can turn it on without touching any map.

### 3.5 Unit flags

```json
{"id": "gravelmole", "kind": "unit_template", "values": {
  "name": "Gravelmole", "hp": 12, "size_class": "small", "defense": "hide_plain",
  "movement": "burrower", "weapon": "bite_melee", "abilities": ["burrow", "burrow_strike"],
  "burrow": true, "demolish": 0}},
{"id": "ridgebuck", "kind": "unit_template", "values": {
  "name": "Ridgebuck", "hp": 16, "size_class": "medium", "defense": "hide_plain",
  "movement": "foot", "weapon": "rock_hurl", "abilities": ["boulder_toss"],
  "demolish": 1}},
{"id": "pebblewarden", "kind": "unit_template", "values": {
  "name": "Pebblewarden", "hp": 18, "size_class": "medium", "defense": "shell_plate",
  "movement": "heavy_foot", "weapon": "shell_bash", "abilities": ["shellguard"],
  "demolish": 2}},
{"id": "cindermole", "kind": "unit_template", "values": {
  "name": "Cindermole", "hp": 12, "size_class": "small", "defense": "hide_plain",
  "movement": "foot", "weapon": "ember_spit", "abilities": ["caltrop_scatter"]}}
```

`demolish` (**new**) is the damage per tick a unit does to an adjacent barrier, boulder or wall (R3.6). A creature with `demolish` 0 cannot break terrain.

---

## 4. Engine mapping and gaps

### 4.1 What exists and what it does for this design

| Need | Existing piece | File | Notes |
|---|---|---|---|
| Per-feature flags (line of sight, impassable, cover, concealment) | `BattleRules.f_blocks_los`, `f_impassable`, `f_cover_evasion`, `f_concealment`; compiled by `BattleTerrains.compile_features` | `src/sim/battle/battle_terrains.gd`, `battle_rules.gd` (line 51) | Enough for boulders, barriers, rubble. |
| Per-profile feature costs | `mv_cost`, built from the movement profile's `terrain_cost_pct`; 0 means impassable | `src/sim/battle/battle_unit_profiles.gd` (line 20) | Enough for walker, flyer and tunnel costs. |
| Route costs per class | `rt_cost` per route class; `BattleRoute._costs_of` | `battle_unit_profiles.gd` (lines 98 to 111), `battle_route.gd` | Caltrops as cost 200 works here. |
| Terrain collision and slides | `_feature_at`, the slide rule | `src/sim/battle/movement_system.gd` (lines 580 to 640, 664, 670) | Pushes reuse it. |
| Push that never enters a wall | The same rule | `src/sim/battle/separation.gd` (line 16, 572) | Reuse for knock-back. |
| Cover on hits | `r.f_cover_evasion[...]` per victim cell, through `DamagePipeline.apply` | `src/sim/battle/health_system.gd` (line 91) | Unchanged. |
| Line of sight field and cache | `los_dist`, `los_cache`, `los()`, `clear_los_memo()`, `los_ready()` | `src/sim/battle/battle_rules.gd` (lines 364 to 455), `line_of_sights.gd` | Rebuilt on change (R9.4). |
| Line of fire gate | `LineOfFire.check`, `unit_shot`, `CombatSystem.shot_gate` | `src/sim/battle/line_of_fire.gd`, `combat_system.gd` | Burrowed filter goes here. |
| Route plan and waypoint | `BattleRoute.next_waypoint`, `straight_clear`, `warm`, `fork` | `src/sim/battle/battle_route.gd` | No invalidation (G1). |
| Gate graph per route class | `RouteGates.build`, `search`, `plan` | `src/sim/battle/route_gates.gd` | Needs per-sector rebuild (G1). |
| Firing position search budget | 2 full searches per tick | `src/sim/battle/firing_positions.gd` | Same budget used for replans (R9.5). |
| Absorption in the defence profile | `absorb` keyed by damage type (flat and pct) | `src/sim/data/data_schema.gd` (line 132, 473) | Shellguard uses it (G5). |
| Toggle auto-off and upkeep | Ability system | `src/sim/battle/ability_system.gd`, `abilities.gd` | Burrow upkeep uses it. |
| Block | Percent block in the damage pipeline | `src/sim/battle/damage_pipeline.gd`; GDD 02 section 2.6 | Brace adds to it. |
| Melee | Short-range weapon, minimum range | `battle_rules.gd` (`wp_min_range`, line 111); GDD 02 section 2.15 (Charges, not built) | Reach 1.5 m is data. |
| Tick, turn and seed | `tps` (line 29), `ticks_per_turn` in scenarios, seeded RNG | `battle_rules.gd`, `battle_state.gd` | Scatter stream uses the seed. |
| State hash and snapshot | `BattleState.state_hash`, `_snapshot_extra`, `copy_from`, `clone` | `src/sim/battle/battle_state.gd` (lines 125, 142, 148, 184) | Overlay joins here (R9.2). |
| Forecast copy | `BattleRules.forecast_copy` (line 294) | `battle_rules.gd` | Must copy the overlay (R9.6). |
| Battle triggers | Battle actions: `unlock_zone`, `lock_zone`, `end_battle`, `apply_bundle`, `reveal_area`, `spawn_squad`, `remove_squad`, `order_squad`, `add_score` | `src/sim/triggers/trigger_rules.gd` (line 59) | No terrain action (G10). |
| Workshop scenarios | Scenario builder and workshop run | `src/api/workshop/scenario_builder.gd`, `workshop_scenario.gd`, `workshop_run.gd` | Test scenarios in section 7 use it. |

### 4.2 Gaps

Each gap has an ID for the build order (section 9).

**G1 (closed by sw-l1su.5, except the per-sector gate rebuild). No runtime terrain invalidation for routes.** `battle_route.gd` has no method that clears `_cache`, `_goal_trees`, `_costs`, `_regions`, `_min_costs`, the flipped copies, or `_gates`. Required: `BattleRoute.invalidate(route_classes, cells)`, and a per-sector rebuild of `RouteGates` so a change does not rebuild the whole gate graph. Also a leg check on every use (R9.3). Until this exists, a battle must not change terrain.

**G2 (closed by sw-l1su.5). No overlay in battle state.** `BattleRules.terrain` is compiled once and is not in `BattleState`. The overlay has to be a new `BattleState` field, hashed (`state_hash`) and snapshotted (`_snapshot_extra`), with the effective grid derived from it. The GDD (02 section 2.14) says "changing terrain mid-battle would need those rebuilt; nothing does yet". This is the thing it means.

**G3. No timing for "move" or "tunnel", and no "enter" or "leave" timing.** The `when` list (`data_schema.gd`, line 83) has no event for "unit stepped onto this cell". The burrow tunnel needs one ("when the unit moves into a new cell"). The effect language's `every` timing with an `on_feature` condition covers standing hazards, but not an entry hook.

**G4. Terrain costs are keyed by movement profile, not by feature.** `terrain_cost_pct` is on the movement profile (`battle_unit_profiles.gd`). A feature cannot say "walkers 200%". Either the feature carries a per-profile table (the sketch in section 3.1), or the profile does. Decide one. The sketch assumes the feature carries it.

**G5. Shellguard decay needs a counter.** `absorb` (`data_schema.gd`, line 132) is a fixed profile value. Shellguard needs a use counter with a window, and absorb with a `scope` (all damage types) and an `until` (end of turn). Neither exists.

**G6. No elevation.** There is no height in the battle map, in `BattleRules`, or in `LineOfSights`. The map format reserves the layer (Data Model section 3.5, line 109, "Elevation ... reserved"). The GDD (02 section 2.14, "What v1 leaves out") says adding it "is a rules decision", so it needs owner approval (D1). It is behind the ruleset switch `elevation: false` (section 3.4).

**G7. No "unit is a walker" condition.** Caltrops should hurt walkers and not flyers. The effect conditions have `on_feature` and `moving`, `firing` (see `equipment.json`), but no movement-type condition. Add one, or key the hazard damage on the movement profile.

**G8. Routes do not know about height.** `BattleRoute` plans on per-cell costs. There are no edge costs, so a cliff cannot be a route rule. Uphill speed (R7.7) is a per-unit speed factor only, and routes ignore it. Version 1 accepts this. Cliffs are authored as walls.

**G9. Height as a condition.** Sight by height (R7.10) needs a height condition for stat modifiers, which the effect language lacks.

**G10. No terrain trigger action.** `trigger_rules.gd` (line 59) has no way for a scripted battle to place or remove terrain. A scripted "the bridge collapses" beat needs one. Add `place_terrain` and `remove_terrain` as battle actions.

**G11. No body blocking.** GDD 02 section 2.14 says units and squads never block each other. So a wall of braced units does not stop anything. Body blocking is a new rule, and it interacts with separation (`separation.gd`) and routes. Owner decision D6.

**G12. Line-of-sight invalidation is whole-field.** `clear_los_memo()` rebuilds everything. Fine for rare changes. A local update (R9.4) needs its own equality test.

**G13. Melee has no contact.** The arena has no contact test, lock or push. `CombatSystem` only tests range against a shot gate. The GDD (02 section 2.15, Charges) says melee has no rules of its own in version 1.

**G14. Burrowed units need a unit-level state.** Units have no "hidden" or "digging" state. `BattleUnits` (`battle_units.gd`) has position, HP, squad and template columns. A state column is needed, saved and hashed, plus a filter in `target_policy.gd`, `line_of_fire.gd` and `combat_system.gd`. Concealment is a squad stat (`concealment_pct`), which is not the same thing.

**G15. Presentation has no height or overlay layer.** See section 6.

**G16. Burrowing and vision.** Vision (`vision_system.gd`) reads a squad's centroid. A squad with an underground unit must not reveal that unit's position through its centroid. The fix is to exclude burrowed units from the centroid and from the vision grid.

**G17. Trap arrival.** Deployment snaps every unit to the nearest cell it can enter (GDD 02 section 2.14, Deployment; `battle_deploy.gd`, around lines 137 and 148 to 160). A pit trap (R6.1) needs an arrival path that keeps a chosen pit cell and then applies the fall. Reinforcement and recall need the same change. It changes a placement rule the GDD states, so it needs an owner decision before it is built (add it to section 10 as D9 when the owner reviews this file).

---

## 5. AI and autobattler behaviour

The utility AI is `src/api/utility_battle.gd` (and `utility_deploy.gd`, which already reads cover and concealment, line 204). The AI sees exactly what its side sees (GDD 02 section 2.6, "What a shooter knows"). It must not see burrowed units, and it must not "know" tunnels that its side has not seen. Tunnels are public (R10.1), so the AI knows them.

### 5.1 Terms the AI should weigh

- **Boulder**: throw at a chokepoint on the enemy's route (the route a squad would take to its goal, read from the planner's cached plan) when the enemy squad is 6 to 12 m from the point. Score rises with the number of enemy units in the footprint's ring.
- **Barrier**: lay across an approach when the enemy's route passes a point within 12 m and the AI's squads are outnumbered in that sector. Do not lay one across the AI's own route.
- **Shellguard**: cast when the forecast (`intent_forecast.gd`) shows at least 8 damage to the unit this turn. Stop after the 2nd use in a row unless the forecast says the unit dies without it.
- **Burrow**: when a unit is below half HP, no enemy is within its reach, and a tunnel route to a surfacing point exists. Surface with Burrow Strike when a weak enemy is within 3 m of a surfacing point.
- **Caltrops**: lay on the path the enemy walkers will take, which the planner already shows. Caltrops cost 200 for walkers, so the enemy's own route planner already avoids them. The AI should expect that and use it to funnel.
- **High ground**: prefer a cell one or two levels above an enemy's standing cell when the unit's weapon outranges the enemy's at that height (R7.2). This is a positioning term, not a route term (no edge costs, G8).
- **Brace**: when a unit is locked and the forecast shows a push into a pit or a fall.

### 5.2 Terms the AI must not use

- Shoving its own units off ledges. The push rule must check friendly units first.
- Collapsing a tunnel it does not own. Collapse is a timer, so the AI should not try to speed it up. There is no action for that in version 1.
- Laying caltrops on its own deployment area.

### 5.3 Autobattler

The autobattler (the non-handler side in the arena) uses a short preset list:

1. If a burrowed unit has an enemy within 3 m, Burrow Strike.
2. If a unit is below 50% HP and not locked, Burrow.
3. If a squad's forecast damage this turn is 8 or more, Shellguard (up to 2 in a row).
4. If an enemy walker group is 6 to 12 m away and a chokepoint is in range, Boulder Toss at the chokepoint.
5. Otherwise, the normal utility scores.

The preset is data (a behaviour list, the same idea as the squad behaviours in GDD 02 section 2.15), so a mod can change it without code.

---

## 6. Presentation and clarity

The battlefield is a 2D isometric view with desaturated terrain, so squads and units stand out (GDD 01 Vision and Pillars, line 65). Height and overlays must read at a glance, and must not depend on colour alone.

### 6.1 Height

- **Shading**: each level above the base is a lighter top face, a step of about 8% lightness per level. Lower cells are darker.
- **Contour lines**: a thin line on the boundary between two different levels, drawn on the higher cell's edge. One line per level step.
- **Cliff face**: where a cell is one or more levels above a neighbour, draw a vertical face on the lower side, 6 px tall per level, darker than the top.
- **Shadows**: cast down and to the right from raised cells and from units, with shadow length proportional to the level difference (so a level 3 cell throws a longer shadow). Shadows give the eye a depth cue without a colour change.
- **Elevation numbers**: shown on the cell under the cursor, and on the top of every raised area when the player holds the "show heights" key. A number is always text, never colour alone.
- **Level, not lift** (sw-iqz6.9): a unit standing on level `L` is drawn on its own cell, its feet on the cell, at the same height in metres as on flat ground, so it is never raised or made to float. Its level shows as a small "high ground" pennant at its feet, with the contours and the shading.
- **Range badge**: on attack previews, "+4 m, high ground" or "-4 m, low ground", with the arrow of the direction of fire.
- **Sight line**: when the player selects a unit and hovers an enemy, a line shows the sight line: solid if clear, broken where a raised cell blocks it, with a small marker where the line is cut.

**Built (sw-l1su.31).** `src/presentation/war_room/battle_height.gd` (pure, tested in `tests/presentation/test_battle_height.gd`) feeds `ContextView`, which draws every battle with raised ground (the workshop, the war room). Flat battles draw as before. Choices made in the build:
- The view is plan, not isometric (the ContextView camera). Cliff faces and shadows are drawn as plan-view strips: a face hangs 6 px a level into the lower cell on a drop to the south (the one side a plan view shows); shadows are one-cell bands down and to the right, as far as the drop is deep (a cell is never shaded by a cell no higher than its neighbour up-left).
- Contours: one line per edge between two levels, on the higher cell's side (a drop of 2 levels gets one line, not two).
- Shading: a white wash of 8% a level on raised cells; base cells get a black wash of 10% once the map has raised ground.
- Unit lift: removed (sw-iqz6.9). Units keep their cells at every level and their height in metres (the same for the still icon, the animated sprite and the dot). A pennant with its level as text ("L2") marks every unit above level 0. Level labels on every raised cell appear with `ContextView.show_heights` (off by default; the mock turns it on).
- Not built: the range badge and the sight-line marker on the hover preview (§6.1, the preview beads), the cursor height readout, and east and west cliff faces (zero-width in plan).
- Mock: `Game Design Document/Mocks/arena_height.png` (`src/presentation/mocks/arena_height_mock.gd`, the arena field with its plateau and peak). The playable scenario is the arena format scenarios, on `arena_grove` since sw-af71 (60 by 40 m: two groves, boulders and a pond a side, and the knoll in the middle; creatures see 22 to 34 m by their senses, so sight decides when they meet). `arena_field` (24 by 16) stays for labs and mocks.

### 6.2 Obstacles

- **Boulder**: a grey stack of rounded shapes, 2 x 2 cells, with a hit-point ring around the base that empties as the boulder takes damage. When it breaks it becomes rubble (a scatter of grey chips).
- **Barrier**: a line of brick, with a top face visible in the isometric angle so it reads as a wall, not a flat painted line. Each cell shows its own crack pattern when damaged. A barrier shows a dashed outline in its last turn, so the expiry is visible without a number.
- **Rubble**: low grey chips, drawn flat. Walkers can cross; no wall icon.
- **Pit (sinkhole)**: a dark hole with a rim. A pit that is about to collapse (a tunnel in its last turn) pulses on a 1 s cycle, with a hatched warning.
- **Caltrops**: a small repeated cross pattern over the patch, with a faint warning border. Shown to both players.

### 6.3 Tunnels and burrowed units

- **Tunnel**: dark brown cells with a hatched pattern, and a ring that fills as the 6-turn timer runs down.
- **Burrowed unit (owner view)**: the sprite is drawn semi-transparent and dipped below the ground line (a clipped sprite, so the top is cut at the surface). A dust-ring marker sits at its surface cell.
- **Burrowed unit (enemy view)**: only the surface ripple (a dust ring with a small spiral), with the label "under", and no sprite. A ripple on a cell the enemy does not see is not drawn at all.
- **Dig (digging state)**: a growing ring, 2 s long, with a progress bar.
- **Surfacing**: the sprite pops up with a short arc, and the dust ring fades.
- **Tremor reveal**: a pulse ring at the point, then the revealed unit flashes for its 30 ticks.

### 6.4 Shields

- **Shellguard**: an arc shield on the unit's near side, with pips for the remaining absorb. The label shows the absorb ("12", "next 6"). A repeat use shows a small "2x" or "3x" tag.
- **Absorbed hit**: the shield arc flashes at the hit point, with the number absorbed ("absorbed 6") and then "HP 24" on the unit.
- **Empty shield**: the arc goes grey and shows "0", so a fizzled cast is visible.

### 6.5 Melee

- **Contact**: a short red link between two units in reach, drawn only when both are visible to the player.
- **Lock**: a small chain icon on a locked unit, and the speed-down marker in the movement preview.
- **Push**: an arrow along the push direction, with the distance in metres ("1 m, pushed") and a "held" icon if the push was stopped by a wall or a brace.
- **Brace**: a bracing icon (a shield-bar) on the unit for 10 ticks.

### 6.6 Clarity rules

1. Every height and every overlay has text on screen somewhere (the cursor readout, the inspection, the preview). No meaning rests on colour.
2. The forecast ghost shows the boulder's landing circle and the barrier's line before the turn runs.
3. Terrain changes at the start of a tick are shown on that tick's frame, not one frame later, so a player never sees a wall that is already gone.
4. Inspection (`inspection.gd`) prints the height of the unit's cell, its range bonus, its shield state, and whether it is locked or braced, the same as the other stat traces.
5. The war room's replay (`src/presentation/replay_viewer/replay_viewer.gd` already has an isometric transform) uses the same overlays, so a replay of a terrain battle reads the same way as a live one.

---

## 7. Test scenarios for the workshop and harness

Each scenario is a workshop scenario (`src/api/workshop/`) on a small map unless it says otherwise. Each has a fixed seed, so each has one expected result. "Expect" means the value a test should assert. Where a number is a tuning value, the test checks the number from section 2, not a guess.

**T1. Burrowed unit takes no direct fire.**
- Set-up: a Gravelmole squad (1 unit) burrowed on open ground at (20, 20). An enemy rifle squad 6 m away with direct fire, standing, for 100 ticks. No tremor.
- Expect: no hit lands on the burrowed unit. The enemy's `unit_shot` gives BLOCKED or NO_TARGET for it on every tick. The state hash is equal across two runs with the same seed.

**T2. Dig window is exposed.**
- Set-up: the same, but the Gravelmole orders Burrow at tick 0, and the enemy fires throughout.
- Expect: at least one hit lands during ticks 0 to 19 (digging). No hit lands from tick 21 (burrowed) on. Tick 20 is the transition: no hit is asserted.

**T3. Tremor reveals for 30 ticks.**
- Set-up: as T1, and an enemy Tremor at 4 m from the burrowed unit at tick 50.
- Expect: hits land between ticks 50 and 80. No hit from tick 81 on, while the unit is again burrowed.

**T4. Tunnel is a shortcut for walkers.**
- Set-up: a 20 m belt of forest (walker cost 200) between a walker squad and its goal, with two open corridors around it of equal length. A Gravelmole has dug a tunnel along one corridor (tunnel cost 80%). Burrowers cannot dig through walls, so the tunnel runs over open ground only. The walker squad is ordered to the goal.
- Expect: the route uses the tunnel corridor, not the open corridor beside it. The squad's arrival tick is within 2 ticks of the planned arrival.

**T5. Tunnel collapse displaces and invalidates.**
- Set-up: a walker squad has a leg crossing tunnel cell C. At tick 600 after the tunnel was dug, C collapses.
- Expect: a unit standing on C takes 4 impact damage and is moved to the nearest passable cell (lowest index on ties). C becomes `sinkhole`. The walker squad's leg is re-checked at the next tick, and a new waypoint is planned within the replan budget (2 per tick). The state hash after the collapse is equal across two runs.

**T6. Boulder blocks a doorway, then the route goes around.**
- Set-up: a 6 m doorway in a wall. A Ridgebuck throws a boulder onto the centre of the doorway.
- Expect: direct line of fire through the doorway is BLOCKED (LineOfFire). Indirect fire still gives SHOT. Units in the footprint are pushed out, with 8 crush damage to any unit in the footprint and 3 to units in the ring. A walker squad with a route through the doorway re-plans around the wall if one exists, or stops at the nearest reachable cell if none does.

**T7. Demolition breaks a boulder.**
- Set-up: a boulder with 30 HP, and three adjacent units each with demolish 2 (R3.6). Together they deal 6 per tick.
- Expect: the boulder is rubble after 5 ticks. Rubble is passable at cost 150%, does not block line of sight, and returns to `under` after 2 turns.

**T8. Barrier expires on the tick.**
- Set-up: a 6-cell barrier across a road, placed at tick 0, with no damage.
- Expect: the road is blocked at tick 299 and open (rubble, passable) at tick 300. The barrier's cells are all rubble at tick 300.

**T9. Shellguard decay.**
- Set-up: a Pebblewarden takes 30 damage per turn for four turns, and casts Shellguard each turn.
- Expect: HP lost per turn is 18, 24, 27, 30. After three turns with no cast, the next cast absorbs 12 again. A second cast in the same turn is refused and costs no energy.

**T10. Caltrops funnel.**
- Set-up: a 3 x 3 m caltrop patch across a 10 m gap, with a detour of 2 m extra. A walker squad ordered across.
- Expect: the squad takes the detour (crossing the patch would add 3 steps of cost, the detour adds 2). Flip the detour to 4 m extra and the squad crosses the patch and takes 2 damage per 10 ticks while on it.

**T11. Height changes reach.**
- Set-up: a 12 m weapon. Shooter A at level 2 fires at a level 0 target 14 m away. Shooter B at level 0 fires at a level 2 target 14 m away.
- Expect: A has a shot (reach 16 m). B does not (reach 8 m, returns OUT_OF_RANGE).

**T12. A ridge blocks sight from the ground and not from above.**
- Set-up: two level 0 units 10 m apart, with a level 1 cell on the line between them. Then the same with the shooter raised to level 2.
- Expect: the ground shooter's line is BLOCKED. The raised shooter's line is SHOT, because its eye is 550 cm and the ridge top is 200 cm.

**T13. A push over a ledge falls.**
- Set-up: a small unit (push resist 0%) on a level 2 cell, the target of a hammer hit with `push_cm` 200 toward a level 0 cell 2 m away.
- Expect: the unit is pushed onto the level 0 cell, takes the hit damage, and takes a fall of 3 per level, so 6. A push of 100 cm from level 2 to level 1 gives no fall damage.

**T14. Event order is fixed.**
- Set-up: a battle with a boulder landing, a barrier expiry and a caltrop patch expiring in the same tick, and two unit pushes.
- Expect: the state hash after the tick equals the hash from a run where the order batch is shuffled but the sort rules in R9.1 are the same. Changing the order of R9.1 must fail this test.

**T15. Brace stops a push.**
- Set-up: two units in contact. The defender casts Brace (reaction, 8 Instinct) before the hit. The attacker's hit has `push_cm` 100.
- Expect: the braced unit does not move. An unbraced unit in the same spot moves 75 cm (medium resist 25%).

**T16. Cache equality after many changes.**
- Set-up: a 200 x 100 map. Apply 20 random terrain changes (boulders, barriers, rubble, tunnels) by the seeded stream. Then compare 1000 random pairs of cells.
- Expect: `next_waypoint` answers equal the answers from a freshly built planner on the same terrain. `los()` answers equal the reference walk (`LineOfSights.walk`) for all 1000 pairs. Same pattern as `test_los_scale.gd` and `test_battle_route.gd`.

**T17. Save and reload keeps the overlay.**
- Set-up: a battle with a boulder, a tunnel, and a barrier. Save at tick 250, reload, run to tick 600.
- Expect: the hash at tick 600 equals the hash from an uninterrupted run. The tunnel collapses at the same tick in both.

**T18. Forecast matches reality.**
- Set-up: a barrier placed this turn, and a forecast of 50 ticks.
- Expect: the forecast's route for a walker squad matches the route the real run plans, tick for tick.

---

## 8. Main-track payoff

The arena is a testbed. Its value to Simple War is in the battles the player fights on the overworld. Each feature here maps to a payoff in those battles.

**8.1 Field works (trenches and dig-in).** A squad with the demolish or engineer trait digs a trench: a `trench` feature with cover and walker cost 150%. It takes several turns, and it is a runtime change, so it needs the overlay (section 2.1). The payoff: a defender can dig in on a battle map before the attack arrives, which the GDD does not yet allow. The overworld already has production and guards (GDD 02 section 2.9), so a dug-in garrison is a natural fit.

**8.2 Demolition (ruins that fall).** `ruins` on Crossroads and Field already block line of sight and give 40% cover (`terrain.json`). Demolition turns a ruin into rubble, opening the line. The payoff is that an attacker can break a defender's cover, and the battle's shape changes over its turns.

**8.3 Siege (walls with hit points).** A fortified town map with walls and a gate. Walls need an authored hit-point value in the battle map (a `cells` field `hp`, new), so a siege battle is possible without the handler's own barriers. The payoff: a battle where the defender holds a line and the attacker has to break it. The map-side HP is a Data Model change (section 3.5 of `03 Data Model.md`). It is separate from the trigger side, which is gap G10.

**8.4 Elevation (hills and overlooks).** The Field map gets a hill (section 3.2). The payoff is that the overworld's "battlefield" is no longer flat: a defender on the hill outranges an attacker on the flat, and a ridge changes where units can shoot. Elevation is the largest rule change here, so it waits on owner approval (D1).

**8.5 Flyers over walls.** Angel flight (Angelfall, `angelfall.json`) is a movement profile today with no terrain costs. Giving it cost 100 for `barrier` is a data change, not a rule change (R3.3). Then a barrier stops walkers and not flyers, so the Angelfall spaceport's gate fits the barrier rule without a special case.

**8.6 Replays and war room.** The replay viewer already draws an isometric map (`replay_viewer.gd`). Terrain overlays and height make a battle review useful (the playtest log `log.md` per turn in `%APPDATA%/Godot/app_userdata/Simple War/matches/` can show which walls were broken and when).

---

## 9. Build order

Each step is small, testable on its own, and about one task-sized bead. Each step lists its gap IDs and the test IDs from section 7. The order is chosen so no step needs a later one.

1. **Overlay and epoch.** Add `BattleState` overlay records and `terrain_epoch`, hashed and saved. Derived effective grid. No moves yet. Tests: T17 (save and reload), and a hash check for an empty overlay equal to the current hash. Closes G2.
2. **Cache invalidation.** Add `BattleRoute.invalidate`, the leg check, the replan queue (2 per tick), and the once-per-tick LoS rebuild. Measure the full rebuild on a 200 x 100 map and write the number in `docs/design/u1/firing-positions-los.md`. Tests: T16. Closes G1, G12 (part).
3. **Boulder Toss.** Landing, footprint, push-out, crush damage, HP and expiry, rubble on break. Needs the `place_terrain` and `damage` area ops. Tests: T6. Closes G3 (part).
4. **Demolition.** The `demolish` trait and the per-tick damage on adjacent terrain. Rubble. Tests: T7.
5. **Stone Barrier.** Line placement, HP per cell, expiry at 300 ticks, placement rules. Tests: T8.
6. **Pits and sinkholes.** The trap arrival (R6.1, R6.2): deployment or recall onto a chosen pit cell, the 6 impact fall, the 20-tick trap. Tests: a new one for an arrival onto a pit (add it when the step is built). Closes G17.
7. **Caltrop Scatter.** Feature with walker cost 200 and damage every 10 ticks. Tests: T10. Needs G4 decided (the per-profile cost table), D5 decided, and G7 for flyers.
8. **Shellguard.** Use counter with window, decay table, one cast per turn, no stacking. Tests: T9. Closes G5.
9. **Burrow state.** Unit state column (G14), digging, burrowed, upkeep, untargetable filter in the gate and targeting, the centroid rule (G16). Tests: T1, T2.
10. **Tremor and surfacing.** Burrow Strike, surfacing, Tremor reveal. Tests: T3.
11. **Tunnels and collapse.** Tunnel records on each burrowed step (needs the `move` timing, G3), walker cost 80%, collapse to sinkhole with displacement. Tests: T4, T5.
12. **Melee contact and lock.** Melee mode with reach, contact test, lock speed rule, lock release. Tests: a lock speed test (add it when built). Closes G13 (part).
13. **Push and brace.** Push rule with size resist, brace reaction and its block bonus, push onto a lower cell calls the fall rule. Tests: T15, and T13 (its fall part needs step 14). Body blocking (G11) stays out until D6 is decided.
14. **Elevation (behind the switch).** Elevation layer compiled from the map, ruleset switch `elevation: false`, range bonus (R7.2), uphill speed (R7.7), falls (R7.8). Tests: T11. Needs D1 approved. Closes G6 (part), G8 (no: routes stay flat).
15. **Elevation sight.** The sight-line rule (R7.4), the fast accept (R7.5), and the sight test in `LineOfSights`. Tests: T12. Needs the cross-multiplied integer check and a walk-equal test like `test_jump_los_answers_like_the_walk`.
16. **Presentation.** Height shading, contours, cliff faces, shadows, elevation numbers, unit lift, obstacles, tunnels, shields, contact, lock, push, brace marks, forecast ghosts (section 6). No new sim rules here. Closes G15.
17. **AI.** The utility terms in section 5.1 and the autobattler preset. Tests: a scripted battle where the AI throws a boulder at a chokepoint (add the test with the step). Uses G10 for scripted beats if needed.
18. **Terrain trigger action.** `place_terrain` and `remove_terrain` as battle triggers (G10), so a scripted battle can drop a bridge or a barrier.
19. **Main-track maps.** Trenches (8.1), ruins that demolish (8.2), map-side wall HP for siege (8.3), the hill on Field (8.4). Needs D7 approved.

---

## 10. Open decisions

These are decisions the GDD and `~/harness/DESIGN.md` do not settle. Each has a proposed answer. The agent should not build the item until the owner answers, except where the item is behind a switch.

- **D1. Elevation (blocking).** The GDD says adding height is a rules decision (02 section 2.14). Proposed: approve the numbers in section 3.4, and build behind `elevation: false`. Blocks steps 14 and 15.
- **D2. Tunnels are public (proposed).** A tunnel is terrain, and the GDD says terrain is never hidden. The alternative is a tunnel that only the digger's side sees, which breaks that rule.
- **D3. Barriers block sight, not shots (proposed).** A wall stops a shot by stopping the line, so it never soaks. The alternative is that a shot aimed past a wall hits the wall. That is a new rule and a new kind of shot.
- **D4. Shellguard absorbs every damage type (proposed).** The alternative is physical only, which needs a damage type split and more data.
- **D5. Caltrops hurt walkers only (proposed).** Needs gap G7 (a movement-type condition). Until then caltrops hurt everyone on them, and the effect is off for flyers because their profile has no damage hook.
- **D6. No body blocking (proposed, the GDD's current rule).** Braced lines slow by lock only. Body blocking changes separation and routes, and is larger work.
- **D7. Runtime terrain in Simple War battles (blocking for the main track).** The GDD (02 section 2.14) says terrain changes mid-battle "would need those rebuilt; nothing does yet". Approving G1 and G2 for Simple War battles, not just the arena, is a decision for the owner. The arena can go first without it, behind a scenario flag.
- **D8. Elevation and routes (proposed: flat routes).** Routes ignore height in version 1 (G8). The alternative is edge costs for steep drops, which is a bigger change to `route_gates.gd`.

---

## Appendix: the numbers in one place

| Item | Value | Section |
|---|---|---|
| Tick | 0.1 s (10 per second) | 2.9 |
| Turn | 100 ticks | 2.11 |
| Boulder: range, energy, cooldown | 4 to 12 m, 20, 2 turns | 2.2 |
| Boulder: footprint, HP, landing damage | 2 x 2 m, 30, 8 (footprint) and 3 (ring) crush | 2.2 |
| Barrier: length, energy, cooldown, HP per cell, lifetime | 12 m, 15, 1 turn, 20, 3 turns | 2.3 |
| Demolish | 2 per unit per tick | 2.3 |
| Shellguard: energy, base absorb, decay | 10, 12, 100 / 50 / 25 / 0 %, window 3 turns | 2.4 |
| Dig, surface, tremor | 20 ticks, 10 ticks, 30 ticks (tremor radius 4 m) | 2.5 |
| Burrow upkeep | 1 energy per 10 ticks | 2.5 |
| Tunnel lifetime, walker cost | 6 turns, 80% | 2.5 |
| Pit fall, trap | 6 impact, 20 ticks | 2.6 |
| Caltrops: size, lifetime, walker cost, damage | 3 x 3 m, 3 turns, 200%, 2 piercing per 10 ticks | 2.6 |
| Level height, eye height | 200 cm, 150 cm standing | 2.7 |
| Range per level | 2 m, cap 4 m | 2.7 |
| Uphill speed | -15% per level, floor 60% | 2.7 |
| Fall | 3 impact per level, cap 12 | 2.7 |
| Melee reach | 1.5 m | 2.8 |
| Push resist | small 0, medium 25, large 60, huge 90 % | 2.8 |
| Lock | 50% speed away, released after 10 ticks out of contact | 2.8 |
| Brace | 8 Instinct, 10 ticks, +20 block points | 2.8 |
| Replans | 2 per tick per battle | 2.9 |

---

## Appendix: file references used

- `src/sim/battle/battle_terrains.gd`: `compile_features`, `compile_terrain`, `raster_map`, `fill`, `blit`.
- `src/sim/battle/battle_route.gd`: `next_waypoint`, `straight_clear`, `warm`, `fork`, `_costs_of`, `_label_regions`, `_nearest`, `_plan`, caches.
- `src/sim/battle/route_gates.gd`: the per-class gate graph.
- `src/sim/battle/line_of_sights.gd`: `distance_field`, `jump`, `walk`.
- `src/sim/battle/line_of_fire.gd`: `check`, `own_sight`, `unit_shot`, `standing_dps`, `shot_share`.
- `src/sim/battle/battle_rules.gd`: `los`, `los_ready`, `clear_los_memo`, `forecast_copy`, `LOS_DEPTH`, `AWARENESS`, `LOS_CACHE_SLOTS`, `tps`, `wp_min_range`.
- `src/sim/battle/movement_system.gd`: `_unit_max_speed` (line 463), the collision rule (lines 580 to 640), `_feature_at` (664), the stop test (670).
- `src/sim/battle/separation.gd`: the wall rule for pushes (line 572).
- `src/sim/battle/battle_unit_profiles.gd`: `terrain_cost_pct` into `mv_cost` (line 20), route classes (lines 98 to 111).
- `src/sim/battle/health_system.gd`: cover per victim cell (line 91).
- `src/sim/battle/battle_state.gd`: `_snapshot_extra` (line 148), `copy_from` (125), `clone` (142), `state_hash` (184).
- `src/sim/battle/firing_positions.gd`: the per-tick search budget.
- `src/sim/battle/target_policy.gd`, `combat_system.gd`: targeting and the shot gate, where the burrowed filter goes.
- `src/sim/battle/ability_system.gd`, `abilities.gd`: toggles, upkeep, auto-off, contact of reactions.
- `src/sim/battle/damage_pipeline.gd`: block and absorption.
- `src/sim/battle/intent_forecast.gd`: the forecast the AI and the player read.
- `src/sim/battle/vision_system.gd`: centroid vision.
- `src/sim/battle/battle_units.gd`: unit columns (for the state column).
- `src/sim/data/data_schema.gd`: `EFFECT_OPS` (26), `EFFECT_WHEN` (83), `absorb` (132), defence profile (473), movement profile (475).
- `src/sim/effects/effect_rules.gd`: effect compile, `on_feature` conditions.
- `src/sim/triggers/trigger_rules.gd`: battle actions (59).
- `src/api/utility_battle.gd`, `src/api/utility_deploy.gd`: the AI and its cover use (line 204).
- `src/api/workshop/scenario_builder.gd`, `workshop_scenario.gd`, `workshop_run.gd`: the test harness.
- `src/presentation/replay_viewer/replay_viewer.gd`: the existing isometric transform.
- `tests/sim/test_los_scale.gd`, `test_route_gates.gd`, `test_route_scale.gd`, `test_battle_route.gd`: tests to copy the equality pattern from.
- `data/packages/core/defs/terrain.json`, `equipment.json`, `effects.json`, `angelfall.json`: the package files the sketches sit beside.
- `docs/design/u1/firing-positions-los.md`: sections 3.4 (what is state), 6 (known limits).
- `Game Design Document/02 Rules Spec.md`: sections 2.6, 2.9, 2.14, 2.15.
- `Game Design Document/03 Data Model.md`: section 3.5 (battle maps, reserved elevation).
- `Game Design Document/01 Vision and Pillars.md`: line 65 (2D isometric battlefields).
