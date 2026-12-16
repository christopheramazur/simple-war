# Creature Arena: element types, status conditions and environment

Topic 04 of the arena write-ups. Read `BRIEF.md` first. This file covers how a hit's element is decided, how statuses and weather work, how the field can change a fight, and what the engine must gain to do it.

Everything here is a proposal for the owner and the implementing agents. Numbers are starting points to tune, not settled balance. Where a rule depends on how the engine behaves today, the text says so and names the file.

Legal line: element names, status names and weather names here are our own or generic mechanic words (Burn, Poison, Sleep). Creature, move and place names are invented. No franchise names, creatures, moves or art are used.

---

## 0. What this file settles

- An original set of 11 elements, a chart of matchups, and how dual-typed creatures combine them.
- A same-element bonus.
- The order of every multiplier in one hit.
- Status conditions as bundles: what they do, how long they last, how they stack, and what they are immune to.
- Weather and field zones as data, and how terrain and short-lived field hazards carry element effects.
- The tick order that makes all of it deterministic.
- How a player reads effectiveness before committing, and how statuses and weather look on screen.
- Test scenarios with the expected numbers.
- The main-track payoff for Simple War's own battles.
- A build order in small steps.
- The engine gaps, with file references.

Most of this sits on machinery that already exists: data-driven damage types (sw-l10), per-type resist stats, the effect bundle language, and the fixed tick order. The gaps are named in §4.

---

## 1. What the player sees and does

### 1.1 Reading a creature

- Every creature shows one or two **element chips** on its card (for example `EMB` and `BLM`). A dual-typed creature shows both.
- Every move shows one element chip. A move is either a damage move or a status move.
- The creature's card also lists its three weakest and strongest matchups in short form (for example "Weak: TID, STN. Strong: BLM, FRS.") so a handler can learn the chart without opening a glossary.

### 1.2 Committing an order

- When a handler points a move at an enemy, the order panel shows a **forecast** before the order is committed.
- The forecast says four things: the move's element, the same-element bonus (if any), the matchup (strong, resisted, no effect, or neutral, with the number), and the expected damage after the target's flat and percentage defence, before evasion and block.
- The forecast is a real calculation, not a guess. It uses the same preview path the fire-distribution code uses (§4).
- Hovering an enemy shows the same forecast for every move the handler's selected squad owns.

### 1.3 During the battle

- Each status on a creature shows as a small **chip** with the status glyph, a duration ring, and a stack number when it stacks.
- Weather shows as a pill at the top of the battle view: its name, its icon, and the turns left. A light tint covers the map. The tint is quiet enough to read the units through it.
- Wet ground and burning grass show as a patterned fill, so they do not rely on colour alone.
- The match log names the matchup in every damage line: "Mossling took 32 (strong)." and "Tidefin took 8 (resisted)." and "Shade is unaffected by Static Jab (no effect)."

### 1.4 After the battle

- The inspection window shows the whole hit, step by step, the same way it shows stat traces today. It lists the same-element bonus, the matchup, the weather and field terms, and each defence step.
- A match replay shows status chips and weather as they were at each tick.

### 1.5 What the handler decides

- Which element to use against a target. The forecast makes the choice plain.
- Whether to pay for a status move, given its duration and what it does to the target's pace or accuracy.
- Where to stand: on wet ground (good for an opponent's Volt, bad for a Tide creature), beside burning grass, or away from a dust storm.
- When to pick a fight in a particular weather. Sun and rain change which element is strong for a few turns, so the handler plans around the weather cycle.

---

## 2. The rules, precisely

Numbers are percentages unless stated. A value of 100 is normal. The sim uses integers only; percentages are whole numbers and every product is divided by 100 once, at a named step.

### 2.1 Elements

R2.1.1. There are **11 elements**. Each is a damage type in the data sense (a tag with `damage_type: true`, sw-l10).

| ID | Name | Idea | Short chip |
|---|---|---|---|
| `ember` | Ember | fire | EMB |
| `tide` | Tide | water | TID |
| `bloom` | Bloom | plant and growth | BLM |
| `volt` | Volt | electric | VLT |
| `stone` | Stone | rock and earth | STN |
| `gale` | Gale | wind and air | GAL |
| `frost` | Frost | ice and cold | FRS |
| `venom` | Venom | poison and blight | VNM |
| `mind` | Mind | psychic | MND |
| `shade` | Shade | dark and night | SHD |
| `glow` | Glow | light | GLW |

R2.1.2. A **creature has one or two element types**. A creature with no type is "Plain" (no types). Plain creatures get no same-element bonus and take normal damage from every element.

R2.1.3. A **move has exactly one element**. A move with no element is a Plain move: normal damage to everyone, no bonus.

R2.1.4. Element types are not the same as armour or resistance. A creature's resistances (the existing `defense.resist_pct.<type>`) still work and still stack with the chart (§2.7 gives the order).

### 2.2 The chart

R2.2.1. The chart says, for each attacking element, how each defending element is affected. Only non-normal entries are written down. Anything not written is 100.

R2.2.2. Allowed values in the base chart are:

| Value | Meaning | Name in the forecast |
|---|---|---|
| 200 | double damage | strong |
| 50 | half damage | resisted |
| 0 | no damage | no effect |
| 100 | normal | (none shown) |

R2.2.3. The base chart, one row per attacker. "Strong" lists the defences hit for 200. "Resisted" lists the defences hit for 50. Anything not listed is 100 unless marked no effect.

| Attacker | Strong (200) | Resisted (50) | No effect (0) |
|---|---|---|---|
| Ember | Bloom, Frost | Tide, Stone | — |
| Tide | Ember, Stone | Bloom, Frost | — |
| Bloom | Tide, Stone | Ember, Gale, Venom | — |
| Volt | Tide, Gale | Bloom | Stone |
| Stone | Volt, Ember, Venom | Gale, Bloom | — |
| Gale | Bloom, Venom | Volt, Stone | — |
| Frost | Gale, Mind | Ember, Stone | — |
| Venom | Bloom, Glow | Stone, Shade, Mind | — |
| Mind | Venom, Volt | Glow | Shade |
| Shade | Mind, Frost | Glow | — |
| Glow | Shade, Mind | Venom | — |

R2.2.4. Design checks the chart must pass (the compiler enforces them, §3.3):
- No pair may be listed twice for the same attacker.
- A pair may be strong one way and resisted the other way. That is the usual shape.
- Every attacker has at least two strong entries and at least one resisted entry.
- Every element is hit for 200 by at least one attacker, and resisted by at least one attacker.
- Every element has a row.

R2.2.5. Only the values 0, 50, 100 and 200 are allowed as per-type multipliers. This keeps every dual-type product exact (§2.3). Other values (25, 400) are not allowed in the base chart. A future chart may add them only after the products are reworked.

### 2.3 Dual types

R2.3.1. For a defender with two types, the matchup is the product of the two single matchups, divided by 100, once:

`matchup = m(attacker, typeA) * m(attacker, typeB) / 100`

R2.3.2. Because every allowed value is 0, 50, 100 or 200, every product is one of 0, 25, 50, 100, 200 or 400. Each of these is a whole number, so no rounding happens in the chart step.

R2.3.3. A 0 in either slot makes the whole matchup 0. An immunity beats any weakness.

R2.3.4. Examples (attacker's element against the defender's two types):

| Attack | Defender types | Per type | Product |
|---|---|---|---|
| Ember | Frost, Bloom | 200, 200 | 400 (x4) |
| Ember | Bloom, Stone | 200, 50 | 100 (x1) |
| Tide | Bloom, Stone | 50, 200 | 100 (x1) |
| Tide | Frost, Bloom | 50, 50 | 25 (x0.25) |
| Volt | Stone, Gale | 0, 200 | 0 (no effect) |

R2.3.5. A dual creature with two strengths in one attack gets the product, not the sum. A x4 is a very large hit, and the owner should decide whether to cap it (§10).

### 2.4 Same-element bonus

R2.4.1. A move whose element matches **one of the attacker's types** gets a **same-element bonus of 150** (x1.5). It is a single bonus. A dual creature using a move that matches either of its types still gets 150, not 225.

R2.4.2. Plain creatures never get the bonus. Plain moves never get the bonus.

R2.4.3. The bonus is a `more` modifier on the attacker's power (§2.5), so it multiplies with weather and field modifiers in a fixed order (StatCalc order: flat, then summed `increased`, then each `more`). This makes the result independent of the order the modifiers were applied in.

R2.4.4. Rounding: the bonus is applied as `damage * 150 / 100`. A base damage that is an odd number gives a half, which rounds by `Fixed.round_div` (§4, gap G14). Base damages in content should be even where the bonus applies, to avoid the question. The test set in §7 uses even numbers except one test that pins the rule.

### 2.5 Order of one hit

Every hit passes these steps in this order. The numbers are the default.

**Attack side (computed when the shot is queued)**

1. **Base damage:** the move's `damage` (the fire mode's damage stat).
2. **Power, summed `increased`:** the attacker squad's `offence.power_pct.<element>` stat (weather and field zones add to it; §2.7, §2.8). Summed, so two `+25` terms make `+50`, not `*1.25 * 1.25`.
3. **Same-element bonus, `more`:** x1.5 when the element matches a type (§2.4).

**Defence side (run by the damage pipeline when the hit drains)**

4. **Evasion:** the hit is avoided (deterministic accumulator, as now).
5. **Block:** a deterministic chance to cut a percentage (as now).
6. **Element matchup:** the defender's `defense.element_pct.<element>` stat. Its base is the chart product (§2.3). Field and status modifiers multiply it (for example wet ground, x1.5, as a `more` modifier). This is a new step (gap G2).
7. **Resistance:** the existing `defense.resist_pct.<type>` (as now). This is the creature's own profile.
8. **Flat:** the existing flat reduction.
9. **Percentage:** the existing percentage reduction.
10. **Floor:** the existing per-type minimum (default 0, so immunity works).
11. **Temporary HP:** soaks next.
12. **Hit points.**
13. **Absorption:** as now.

R2.5.1. Attack-side steps 1 to 3 happen in `CombatSystem` when the shot is queued. Defence-side steps 4 to 13 happen in `HealthSystem` when the queue drains. The forecast (§6) uses steps 1 to 3, then steps 6 to 10 with the chance-based steps (4, 5) left out. That matches `DamagePipeline.preview`, which already leaves out evasion and block.

R2.5.2. Why the matchup sits before resistance and flat: a strong hit should be strong before a flat reduction takes its share. A flat 5 reduction on a x2 hit of 16 leaves 27 (32 - 5). The other order would leave 22 ((16 - 5) * 2). The owner should confirm this (§10); the test in §7.2 pins it.

R2.5.3. Why block sits before the matchup: block cuts a share of the incoming hit before the element is applied. If the owner wants strong hits to be harder to block, move block after the matchup. This is a one-line change in the step list.

### 2.6 Status conditions

Statuses are **bundles** (GDD 03 §Bundle). They are applied to a squad or a unit, they have a duration in seconds, and they use the existing stacking policies (`refresh`, `stack`, `independent`, `strongest`).

R2.6.1. Each status belongs to one of three groups.
- **Major statuses**: burn, poison, toxic, paralysis, sleep, freeze. A creature holds at most one at a time. A new major status replaces the old one at once (a sleeping creature that is burned is no longer asleep).
- **Minor statuses**: confusion, stagger. These can stack with a major status.
- **Field statuses**: the effects of standing in a field zone or an overlay (§2.8, §2.9). These are not bundles on a creature; they are conditions.

R2.6.2. Damage from a status is typed by the status's element (burn is `ember`, poison is `venom`, dust storm damage is `stone`). It goes through the matchup like any other hit. A burn does double damage to a Frost-type creature, and half to a Tide creature.

R2.6.3. Status damage **does not roll evasion or block**. It always lands, and the matchup and defence still apply. (Today it does roll, because every hit goes through the same pipeline; see gap G7.)

R2.6.4. A status that ends on a hit (sleep, freeze) ends on the **next** tick, not the tick of the hit. This keeps the order deterministic (§2.10).

R2.6.5. Immunities by element. An element can make a creature immune to a status (in the same way the chart makes it immune to a damage type).
- Burn: Ember creatures cannot be burned.
- Poison and toxic: Venom creatures cannot be poisoned.
- Paralysis: Volt creatures cannot be paralysed.
- Sleep: Mind creatures cannot be put to sleep.
- Freeze: Frost creatures cannot be frozen.
- Confusion: Mind creatures cannot be confused.
- Stagger: Stone creatures cannot be staggered.

The owner may want fewer immunities. The rule "an element immunity to its own status" is simple to teach, so it is the default.

**The status list, with starting numbers**

| Status | Group | Element | Duration | Effect | Ends on |
|---|---|---|---|---|---|
| Burn | major | Ember | 6 s | 2 per s (ember), weapon damage -10% | duration; Tide water (§2.9) |
| Poison | major | Venom | 8 s | 1 per s (venom) | duration |
| Toxic | major | Venom | 6 s | rising: 1, 2, 3, 4, 5 per s (venom) | duration |
| Paralysis | major | Volt | 6 s | walk speed -50%, accuracy -25% | duration |
| Sleep | major | Mind | 3 s | no fire, no moves | first hit taken (next tick) |
| Freeze | major | Frost | 4 s | no fire, no moves | first Ember hit (next tick), or duration |
| Confusion | minor | Mind | 4 s | every third shot goes to a friendly squad in reach | duration |
| Stagger | minor | Gale | 0.5 s (5 ticks) | no fire | duration; cooldown 5 s |

R2.6.6. Burn ticks. A 1 s tick on a status that lasts N seconds fires N - 1 times, because the effect ends on the tick the status expires (as read in `EffectSystem._end_and_expire` and `_time`). Burn's 6 s is 5 ticks. Poison's 8 s is 7 ticks. The owner may want the last tick to fire too; §10 asks.

R2.6.7. Stacking per status:
- Burn: `refresh`. A second burn resets the timer and does not add damage.
- Poison: `refresh`.
- Toxic: `stack` up to 3. Each extra stack adds one more point to the per-second amount (so 2 stacks give 2, 4 and so on, per second). Re-applying toxic is how a handler builds pressure.
- Paralysis: `refresh`. Stacks do nothing extra; a second paralysis just resets the timer.
- Sleep, freeze: `refresh`.
- Confusion: `refresh`.
- Stagger: `refresh` with the 5 s cooldown in R2.6.9.

R2.6.8. Paralysis numbers. Walk speed is `movement.walk` (a fixed value in m/s) and accuracy is `weapon.modes.*.accuracy`. Paralysis is `increased -50` on walk (so a 2.0 m/s creature walks at 1.0) and `more -25` on accuracy (so 80 becomes 60). Run speed gets the same `increased -50`.

R2.6.9. Stagger is a short lock on fire. The hit that applies it is a deterministic accumulator: a Gale move applies stagger on every third hit it lands on a target (not every hit). Stagger then has a 5 s cooldown per target, so a stagger cannot be chained.

R2.6.10. Confusion is deterministic too. The confused squad counts its shots; each third shot picks a friendly squad in reach as its target instead of its chosen enemy. Ties choose the lowest squad ID.

R2.6.11. Toxic's rising damage counts whole seconds, which is the design. It was read before each second's increment (§4, gap G9) and reads 0, 1, 2, 3, 4 (sum 10); sw-l1su.6 fixed this so toxic reads 1 to 5 (sum 15). The test in §7.5 pins the correct sequence.

### 2.7 Weather

Weather is a **field record**, not a status on a squad. It belongs to the battle, and every squad sees it.

R2.7.1. Weather is set at a turn boundary, never inside a turn. A weather change takes effect at the first tick of the next turn.

R2.7.2. The starting weather is **clear** (no effect). Weather is chosen by a schedule in the ruleset (`weather_schedule`), or by a trigger action (`set_weather`, §3.4). Both are data. No random roll is used; a scenario that wants variety writes a different schedule.

R2.7.3. Starting weathers, each lasting a number of turns:

| Weather | Turns | Power effect | Per-tick effect |
|---|---|---|---|
| Sun | 3 | Ember +25, Tide -25 | none |
| Rain | 3 | Tide +25, Ember -25 | none |
| Dust storm | 2 | Stone +25 | Stone damage 2 per s to every squad, through the matchup |
| Sleet | 2 | Frost +25, Ember -25 | none |

R2.7.4. Power is the `offence.power_pct.<element>` stat. Weather adds `increased` terms to it, summed with any other `increased` terms. The same-element bonus (§2.4) is a `more` term, so the two multiply.

R2.7.5. The dust storm's damage is typed `stone`. Its effect on each creature is therefore set by the chart. Stone hits Ember 200, so an Ember creature takes 4 per second. Stone hits Bloom 50, so a Bloom creature takes 1 per second. A Stone creature (100) takes 2 per second.

R2.7.6. Weather does not stop moves. It changes numbers. There are no weather-only moves in the base set.

R2.7.7. Weather is public. Both players see it from the first tick of the turn it starts.

### 2.8 Field zones and terrain

Two things are fixed in the map: **features** (terrain) and **zones** (score areas and their conditions). Terrain does not change during a battle (GDD 02 §Terrain; the line-of-sight and route caches depend on it). So the arena adds two kinds of element effect that do not change terrain:

- **Permanent terrain effects** on a feature. Wet ground is an example. These are part of the map and never change.
- **Dynamic overlays** on cells. Burning grass is an example. These are short-lived, do not block sight or routes, and can be put out (§2.9).

R2.8.1. **Wet ground** (a feature, `wet`): a Volt hit on a creature standing on wet ground takes an extra `more` +50 on its element matchup for Volt. So a Volt hit on a Tide creature on wet ground is x2 times x1.5, which is x3. Wet ground does not block movement and does not block sight. It is a drawing and a rule.

R2.8.2. **Wet ground puts out burn.** A creature standing on wet ground loses any burn at the next tick (§2.9 gives the rule as data).

R2.8.3. The **condition** that checks a feature already exists (`on_feature` in the effect language, `condition_holds` in `src/sim/battle/effects.gd`). It checks the feature under the squad's centre cell. A creature is "on wet ground" when its squad's centre is on a wet cell. This is the rule for every feature effect.

R2.8.4. **Burning grass** is an overlay (§2.9), not a feature. Burning grass burns for 6 s after it starts, and then becomes plain grass. Any squad standing in a burning cell at the effects phase of a tick gets a burn applied (refresh). Burning cells do not spread in the base set. Spreading is a later option (§10).

R2.8.5. Dust storms and sleet are field-wide, so they are weather (§2.7), not terrain.

### 2.9 Field overlays and interactions

R2.9.1. An **overlay** is a record on one cell: element, the bundle it applies, and an expiry tick. Overlays do not change the feature grid, so they do not invalidate the cached sight or route data.

R2.9.2. An overlay applies its bundle to any squad whose centre is in its cell, once per tick, in the effects phase. It has no effect on sight or movement cost.

R2.9.3. Overlays are kept in a list sorted by cell index. Iteration order is fixed, so the result is the same on every machine.

R2.9.4. **Interaction rules are data.** They live in a table, not in code. Each rule says what it looks for and what it does. The starting set:

| Rule | When | Do |
|---|---|---|
| `tide_douses_ember` | a Tide hit lands within 2 m of a burning overlay | remove the overlay (at the hit's tick) |
| `water_cleanses_burn` | a squad stands on wet ground | remove burn from the squad (at the next tick) |
| `volt_through_water` | a Volt hit lands on a squad standing on wet ground | conduct: 50% of the hit's damage, as a new hit, to each other wet-standing squad within 3 m; depth 1, does not chain |

R2.9.5. A derived hit from an interaction (a conduction hit) is queued for the **next** tick. It is never drained in the same tick as the hit that caused it. This keeps the fight phase from recursing.

R2.9.6. Conduction hits are typed `volt` and go through the chart and the defence like any other hit. A conduction hit cannot conduct again.

R2.9.7. A douse removes the overlay but not burn already on a creature. A creature that was burning keeps burning until its 6 s ends, unless it stands on wet ground (R2.9.4).

### 2.10 Tick order

Ticks run inside a turn. The fixed system order is in `src/sim/battle/battle_sim.gd` (`_init`) and was set by R5Q17. Within each phase the order below is fixed. Every item is an integer step, so the same inputs give the same result.

**Turn boundary (first tick of a turn, before the effects phase)**
- The weather schedule advances. The new weather is set. Nothing else changes.

**Phase `effects` (AbilitySystem, then EffectSystem)**
1. EffectSystem ends instances whose holder is gone, then instances whose time is up. Overlays whose time is up are removed here too.
2. EffectSystem runs the **`every`** effects, in ID order. Burn, poison, toxic, overlay burns and weather damage queue their damage here. Accumulators count. Terrain effects (a bundle on a feature) apply here, after the `every` effects of existing instances.
3. EffectSystem rebuilds the modifier lists (`_rebuild`). This is where `while` effects read the current weather, field, overlay and feature conditions, and where paralysis, power and element modifiers take effect for the rest of this tick.
4. EffectSystem pushes max-value changes.

**Phase `move` (Centroids, MovementSystem)**
- Walk speed reads the modifiers from step 3. Paralysis slows the creature in this tick.

**Phase `sense` (Centroids, VisionSystem, Reactions)**
- Sight is worked out from the same terrain as before.

**Phase `fight` (CombatSystem, HealthSystem)**
- CombatSystem: each unit picks a target, and each shot is queued with its attack-side power (§2.5 steps 1 to 3). A confused or staggered or asleep squad is handled here: a lock stops the squad's fire, a confusion redirects every third shot.
- HealthSystem: the queue drains in queue order. Each hit runs the defence side (§2.5 steps 4 to 13). Evasion and block are skipped for status damage (R2.6.3, gap G7).
- Hit events fire, in this order: `damaged`, then `hit`, then `kill` and `casualty`. Hooks apply bundles (stagger, sleep on a hit, for example). A bundle applied in this phase takes its modifiers at the next tick's step 3.
- Interactions run at the hit event, in rule ID order (§2.9). Their derived hits are queued for the next tick.

**Phase `pressure` (Centroids, PoolsSystem)**
- Pools update. Nothing element-specific happens here.

**End of turn (`BattleSim.resolve_turn`)**
- Scores, triggers, turn log. A trigger may call `set_weather`, which takes effect at the next turn's boundary.

What this gives the owner, in plain words:
- A status applied in the fight phase of tick T first ticks at tick T + 10 (a 1 s tick). It does not tick in the tick it lands.
- A lock applied by a hit at tick T stops the squad from firing from tick T + 1.
- Weather changes between turns, never in the middle of one.
- A douse at tick T removes the overlay in the fight phase of T. The overlay ran in the effects phase of T, before the douse, so it still applied its burn at T. No new application happens from T + 1.

### 2.11 Numbers to tune from

The starting values, in one place, so the tuning pass can find them:

| Value | Start | Note |
|---|---|---|
| Chart strong / resisted / none | 200 / 50 / 0 | R2.2.2 |
| Same-element bonus | 150 | R2.4.1 |
| Burn per second, duration | 2, 6 s | 5 ticks |
| Poison per second, duration | 1, 8 s | 7 ticks |
| Toxic per second, duration | 1 per second and rising, 6 s | 5 ticks |
| Paralysis walk, accuracy | -50%, -25% | R2.6.8 |
| Sleep, freeze duration | 3 s, 4 s | wake on hit or Ember |
| Stagger lock, cooldown | 0.5 s, 5 s | every third hit |
| Confusion redirect | every third shot | R2.6.10 |
| Weather power | +25 or -25 | R2.7.3 |
| Dust storm damage | 2 per second, Stone | R2.7.5 |
| Wet ground Volt bonus | +50 on matchup | R2.8.1 |
| Conduction share, radius | 50%, 3 m | R2.9.4 |
| Creature HP in the arena | 40 | for the test numbers |
| Move damage in the arena | 16 (even) | for the test numbers |

Two of these are deliberate stress points. A burn against a Frost-Bloom creature is 2 times 4 times 5 ticks, which is 40, the whole of a 40 HP creature. That is a stress test, not a balance claim. If the owner wants a burn that never kills alone, cut burn to 1 per second or make the matchup on burn half as strong.

---

## 3. The data

The arena is its own content package, `data/packages/arena/`, not part of `core`. Reason: element tags are damage types, and every battle loads the damage types of the package it runs in (`DataSchema.damage_types(table)`). Loading arena with core would change the damage-type list for every core battle. §4 lists this as a decision.

All of the following are data. No scripts. The sketches show proposed fields; a field marked `(proposed)` is not in the schema yet (§4).

### 3.1 Elements

```json
{"id": "ember", "kind": "tag", "values": {
  "name": "Ember", "damage_type": true, "element": true,
  "description": "Fire. Strong against Bloom and Frost.",
  "icon": "arena:chip_ember", "colour": "c8502a"}}
```

- `damage_type: true` makes it a damage type and a resist stat (`defense.resist_pct.ember`), as sw-l10 already does.
- `element: true` (proposed) marks the tag as part of the chart, so the compiler can check it.
- `icon` and `colour` (proposed) are drawing fields, the same pattern as `icon` on units (GDD 03 §Art).

Eleven of these, one per element in §2.1.

### 3.2 Creature and move types

```json
{"id": "cindermole", "kind": "unit", "values": {
  "name": "Cindermole", "types": ["ember"], "hp": 40,
  "defense": "arena_soft",
  "weapons": ["ember_spit", "burrow_strike"]}}

{"id": "frostbloom", "kind": "unit", "values": {
  "name": "Frostbloom", "types": ["frost", "bloom"], "hp": 40,
  "defense": "arena_soft"}}

{"id": "ember_spit", "kind": "weapon", "values": {
  "name": "Ember Spit", "damage_type": "ember", "range": 30,
  "modes": {"single": {"shots": 1, "cooldown_ticks": 20, "accuracy": 80, "damage": 16}}}}
```

- `types` (proposed) lists one or two elements. An empty list is Plain.
- `types` is compiled into the unit's base `defense.element_pct` values (§3.3). The creature's type is not a stat anyone edits by hand.
- A weapon's `damage_type` is its move element. Moves are weapons in the engine (`wp_type` in `battle_unit_profiles.gd`).

### 3.3 The chart

One template per chart. The compiler turns it into a dense table at load: `element_pct[attacker][defender]`, default 100.

```json
{"id": "arena_chart", "kind": "element_chart", "values": {
  "scale": 100,
  "rows": [
    {"attack": "ember", "against": {"bloom": 200, "frost": 200, "tide": 50, "stone": 50}},
    {"attack": "tide", "against": {"ember": 200, "stone": 200, "bloom": 50, "frost": 50}},
    {"attack": "bloom", "against": {"tide": 200, "stone": 200, "ember": 50, "gale": 50, "venom": 50}},
    {"attack": "volt", "against": {"tide": 200, "gale": 200, "bloom": 50, "stone": 0}},
    {"attack": "stone", "against": {"volt": 200, "ember": 200, "venom": 200, "gale": 50, "bloom": 50}},
    {"attack": "gale", "against": {"bloom": 200, "venom": 200, "volt": 50, "stone": 50}},
    {"attack": "frost", "against": {"gale": 200, "mind": 200, "ember": 50, "stone": 50}},
    {"attack": "venom", "against": {"bloom": 200, "glow": 200, "stone": 50, "shade": 50, "mind": 50}},
    {"attack": "mind", "against": {"venom": 200, "volt": 200, "glow": 50, "shade": 0}},
    {"attack": "shade", "against": {"mind": 200, "frost": 200, "glow": 50}},
    {"attack": "glow", "against": {"shade": 200, "mind": 200, "venom": 50}}
  ]}}
```

The compiler checks (and fails the package if any check fails):
- every `attack` and every key in `against` is an element tag;
- every value is one of 0, 50, 100, 200 (R2.2.5);
- no pair is written twice;
- every attacker has at least two strong entries and one resisted entry, and every element is hit for 200 and resisted by at least one attacker (R2.2.4);
- every element has a row.

The compiler also writes a **matchup table** for the forecast. For each attacker and each pair of defender types, it stores the product (§2.3). A Plain defender uses 100.

### 3.4 Statuses (bundles)

Statuses use the bundle template kind (GDD 03 §Bundle). Examples in the arena's own package:

```json
{"id": "burn", "kind": "bundle", "values": {
  "name": "Burn", "tags": ["debuff", "major"],
  "duration": {"seconds": 6},
  "stacking": {"policy": "refresh"},
  "effects": [
    {"op": "damage", "damage_type": "ember", "amount": 2, "when": "every", "every_s": 1},
    {"op": "modify", "stat": "weapon.modes.*.damage", "mod": "more", "amount": -10, "when": "while"}
  ]}}

{"id": "poison", "kind": "bundle", "values": {
  "name": "Poison", "tags": ["debuff", "major"],
  "duration": {"seconds": 8},
  "stacking": {"policy": "refresh"},
  "effects": [
    {"op": "damage", "damage_type": "venom", "amount": 1, "when": "every", "every_s": 1}
  ]}}

{"id": "toxic", "kind": "bundle", "values": {
  "name": "Toxic", "tags": ["debuff", "major"],
  "duration": {"seconds": 6},
  "stacking": {"policy": "stack", "max_stacks": 3},
  "accumulator": {"event": "second", "step": 1},
  "effects": [
    {"op": "damage", "damage_type": "venom", "amount": 1, "when": "every", "every_s": 1,
      "per": {"source": "accumulator", "each": 1}}
  ]}}

{"id": "paralysis", "kind": "bundle", "values": {
  "name": "Paralysis", "tags": ["debuff", "major"],
  "duration": {"seconds": 6},
  "stacking": {"policy": "refresh"},
  "effects": [
    {"op": "modify", "stat": "movement.walk", "mod": "increased", "amount": -50, "when": "while"},
    {"op": "modify", "stat": "movement.run", "mod": "increased", "amount": -50, "when": "while"},
    {"op": "modify", "stat": "weapon.modes.*.accuracy", "mod": "more", "amount": -25, "when": "while"}
  ]}}

{"id": "sleep", "kind": "bundle", "values": {
  "name": "Sleep", "tags": ["debuff", "major"],
  "duration": {"seconds": 3},
  "stacking": {"policy": "refresh"},
  "ends_on": ["damaged"],
  "effects": [
    {"op": "lock", "what": "act", "when": "while"}
  ]}}

{"id": "stagger", "kind": "bundle", "values": {
  "name": "Stagger", "tags": ["debuff", "minor"],
  "duration": {"seconds": 0.5},
  "stacking": {"policy": "refresh"},
  "effects": [
    {"op": "lock", "what": "fire", "when": "while"}
  ]}}
```

Notes:
- Only `modify`, `damage`, `pool_flow`, `apply_bundle` and `order` are in the schema today (`EFFECT_OPS`, `data_schema.gd` line 26). `lock`, `ends_on`, `ops` on `accumulator` and `element` are proposed. §4 lists them.
- `accumulator` field names in the sketch are the intent. Match them to the bundle schema before writing the content; the compiler in `effect_rules.gd` reads `event`, `step`, `start` and `reset_after`.
- Stagger's 0.5 s is 5 ticks at 10 ticks per second (`ruleset.json`, `ticks_per_second`).

The confusion and stagger-on-third-hit rules are applied by the move, not the status. The move's bundle carries an accumulator on `hit`, and an `apply_bundle` op with a `target` of `other`:

```json
{"id": "tide_lash_hook", "kind": "bundle", "values": {
  "name": "Tide Lash hook", "tags": ["trait"],
  "accumulator": {"event": "hit", "threshold": 3, "reset_on": "damaged"},
  "effects": [
    {"op": "apply_bundle", "bundle": "stagger", "when": "accumulator",
      "target": {"select": "other"}, "cooldown_s": 5}
  ]}}
```

This reuses the `steady_aim` pattern in `data/packages/core/defs/effects.json` and the `thorns` pattern (`target: other`). The lock op is still needed (gap G5).

### 3.5 Weather

A weather is a template of its own kind. Its effects are conditions on the field, not on a holder.

```json
{"id": "sun", "kind": "weather", "values": {
  "name": "Sun", "turns": 3,
  "effects": [
    {"op": "modify", "stat": "offence.power_pct.ember", "mod": "increased", "amount": 25, "when": "while"},
    {"op": "modify", "stat": "offence.power_pct.tide", "mod": "increased", "amount": -25, "when": "while"}
  ]}}

{"id": "dust_storm", "kind": "weather", "values": {
  "name": "Dust storm", "turns": 2,
  "effects": [
    {"op": "modify", "stat": "offence.power_pct.stone", "mod": "increased", "amount": 25, "when": "while"},
    {"op": "damage", "damage_type": "stone", "amount": 2, "when": "every", "every_s": 1,
      "target": {"select": "squads"}}
  ]}}
```

The ruleset holds the schedule (a list, read by turn number; no random roll):

```json
"weather_schedule": [
  {"weather": "clear", "turns": 2},
  {"weather": "sun", "turns": 3},
  {"weather": "rain", "turns": 3},
  {"weather": "dust_storm", "turns": 2},
  {"weather": "sleet", "turns": 2}
]
```

The schedule repeats. A scenario may replace it, or call `set_weather` from a trigger (§3.6).

### 3.6 Terrain and overlays

A feature gets two optional fields: a wet tag and a bundle it applies when a squad stands on it.

```json
{"id": "wet_ground", "kind": "feature", "values": {
  "name": "Wet ground", "color": "2c4a5a", "texture": "arena_wet",
  "wet": true,
  "terrain_bundle": "wet_standing"}}

{"id": "wet_standing", "kind": "bundle", "values": {
  "name": "Wet ground", "tags": ["field"],
  "effects": [
    {"op": "modify", "stat": "defense.element_pct.volt", "mod": "more", "amount": 50, "when": "while",
      "condition": {"on_feature": ["wet_ground"]}}
  ]}}
```

- `wet` (proposed) marks the feature for the interaction rules (§3.7).
- `terrain_bundle` (proposed) names a bundle that a squad standing on the feature gets, applied at the effects phase.
- The `on_feature` condition already exists (`condition_holds`, `effects.gd`).

An overlay is a dynamic record, not a template in the map. It is made by a trigger or by a move's effect (a burn-grass move):

```json
{"id": "burning_grass", "kind": "overlay", "values": {
  "name": "Burning grass", "element": "ember",
  "bundle": "burn", "duration": {"seconds": 6}, "radius_m": 0}}
```

### 3.7 Element interactions

Interactions are the rules in R2.9.4, as data:

```json
{"id": "tide_douses_ember", "kind": "element_interaction", "values": {
  "when": {"incoming": "tide", "overlay_element": "ember", "within_m": 2},
  "do": {"remove": "overlay"}}}

{"id": "water_cleanses_burn", "kind": "element_interaction", "values": {
  "when": {"standing_on": {"wet": true}, "status": "burn"},
  "do": {"remove": "status"}}}

{"id": "volt_through_water", "kind": "element_interaction", "values": {
  "when": {"incoming": "volt", "standing_on": {"wet": true}},
  "do": {"conduct": {"share_pct": 50, "radius_m": 3, "max_depth": 1}}}}
```

Interactions are evaluated in ID order. The rule list is closed: the engine knows these three kinds of `do`. A new kind is a code change, and it is listed in §4.

### 3.8 Battle setup

A battle scenario names its schedule and its starting weather, and may name overlays and features in its map. It uses the existing `battle_scenario` shape (GDD 03 §Scenario) with two new keys:

```json
"weather": {"start": "sun", "schedule": "standard"}
```

---

## 4. Engine mapping and gaps

### 4.1 What exists and works

| Need | Exists | Where |
|---|---|---|
| Data-driven damage types and resist stats | yes (sw-l10) | `src/sim/data/data_schema.gd` `damage_types()` (line 793); `src/sim/effects/stat_registry.gd` (`_damage_types`) |
| Per-type resist stat | yes | `src/sim/battle/damage_pipeline.gd` `_mitigate` (`resist_stats[dtype]`); `battle_rules.gd` (`damage_types`, line 19) |
| Ordered defence pipeline | yes (R7Q1) | `damage_pipeline.gd` `apply` and `_mitigate` |
| Deterministic chance (evasion, block) | yes | `damage_pipeline.gd` `apply`, accumulators `acc_evade`, `acc_block` |
| Fire distribution preview | yes | `damage_pipeline.gd` `preview` (leaves out evasion and block) |
| Fixed tick order | yes | `src/sim/battle/battle_sim.gd` `_init`, `execute_turn` |
| Bundles with duration, stacking, `every`, `while`, hooks | yes | `src/sim/battle/effects.gd` `apply`, `run_effect`, `remove`; `src/sim/battle/effect_system.gd` `_end_and_expire`, `_time`, `_rebuild` |
| Effect conditions on features | yes | `effects.gd` `condition_holds` (features under the squad's centre cell) |
| Modifier kinds in fixed order | yes | `src/sim/effects/stat_calc.gd` (flat, summed increased, each more, override) |
| Stacks multiply effects | yes | `effects.gd` `stacks_for` |
| Per-accumulator multiplier | yes, with a fault (G9) | `effects.gd` `stacks_for`, the `accumulator` case |
| Trigger action `apply_bundle` in battles | yes | `src/sim/triggers/trigger_rules.gd` `ACTIONS` (line 56) |
| Trace in inspection | yes | `src/sim/effects/stat_calc.gd` `with_trace`; `src/sim/battle/inspection.gd` |
| Workshop scenarios | yes | `data/sim/workshop/README.md`; `src/api/workshop/workshop_scenario.gd` (`PACKAGES`) |

### 4.2 The gaps

Each gap has a short name, the problem, and what would change. The build order (§9) places each one.

**G1. Element chart and per-defender element stat.** There is no chart. Resist is one number per type on a defence profile, and a dual-typed creature needs a product of two matchups, not a sum. Change: a new template kind `element_chart` (compiled like the rest of `effect_rules.gd` or `battle_unit_profiles.gd`); a new stat `defense.element_pct.<element>` (a map keyed by `@damage_types`, the same sentinel as `defense.resist_pct`, `data_schema.gd` line 469); a `types` list on the unit template; compile of the base from the chart in `battle_unit_profiles.gd` (`compile_defense`, lines 30–56 region).

**G2. Matchup step in the pipeline.** `_mitigate` has resistance, flat, percentage, floor. It has no element step. Change: read `Stats.unit(state, row, &"defense.element_pct.<t>", base)` before resistance, and multiply `d` by it. The memo key must change too: `preview` memoises on `(damage, dtype, defense profile)` (in `preview`, `damage_pipeline.gd`). Two defenders with the same profile but different types would share an entry. The key must include the defender's type index, or the memo must be skipped when the element stat is in use. The `_modded` check must also watch the new stat.

**G3. Attack-side power per element.** There is no way to say "Ember moves hit harder under sun". Damage is a fixed number per mode, and the only damage modifier is `weapon.modes.*.damage` for all modes. Change: a squad (or unit) stat `offence.power_pct.<element>`, a map keyed by `@damage_types`, read in `CombatSystem._fire_squad` (`combat_system.gd` around line 255–270) when a shot is queued. The same-element bonus is a `more` modifier added there with the move's element and the creature's types. This is the one place attacker types are read.

**G4. One major status at a time.** `Effects.apply` (`effects.gd` line 25) applies any bundle; nothing stops a second major status. Change: a bundle field `exclusive: "major"`, checked in `apply`: a new major status replaces the old one on that holder.

**G5. Lock op (sleep, freeze, stagger).** No effect can stop a squad firing or moving. Change: a new `op: "lock"` with `what: "fire" | "act"`, read as a `while` condition in `CombatSystem` (`fires_moving`, `fire_mode`, `_engage`) and in `MovementSystem`. The effect must be a `while` (modify-like), so it is rebuilt each tick.

**G6. Redirect op (confusion).** The shot's target is chosen in `CombatSystem.pick_target` (line 53). Nothing redirects a shot. Change: an accumulator on `attack` that, at threshold, sets the shot's target to a friendly in reach. This needs a hook into `pick_target`, or a per-shot override field.

**G7. Status damage skips evasion and block.** Every queued hit goes through `DamagePipeline.apply`, which rolls evasion (at the top of `apply`) and block for every hit. Change: a `unavoidable: true` flag on the queue entry (`health.gd` `queue` appends `[by_unit, by_squad, victim_id, victim_squad, damage, dtype, depth]`; one more slot) and a check in `apply`.

**G8. Percentage-of-maximum damage.** The `damage` op's `amount` is absolute. A "lose 5% of max HP per second" status needs `amount_pct_max`. Change: in `run_effect` (effects.gd around line 101–110), compute the amount from `units.hp_max` when the field is present. This is not needed for the base set; it is listed for later statuses.

**G9. Per-second accumulator reads before it counts.** `EffectSystem._time` runs the `every` effects before it counts the accumulator for the same tick, and `stacks_for` divides the fixed accumulator by `each` with integer division. The result: toxic reads 0, 1, 2, 3, 4 instead of 1 to 5. Change: give the per-second multiplier whole seconds (round the accumulator up before dividing by `each`), or count whole seconds in a separate integer column. This is a small fix with a test (§7.5). Note: this was read from code, not run. The test confirms it. **Status (sw-l1su.6): fixed.** A "second" accumulator now adds its whole step on each whole-second tick before that tick's `every` effects, rather than spreading step/tps over every tick. Integer division of fixed by fixed in `stacks_for` is floor(acc/each) and was kept. Core data has no "second" accumulator, so core battles are unchanged.

**G10. Weather is a field record.** No record of the battle's weather exists. Every effect needs a holder squad (`EffectSystem` skips an instance whose holder is gone; `apply` returns -1 when the squad is missing), so a field-wide effect cannot be a bundle on nothing. Change: a `BattleRules`/`BattleState` field `weather` (an integer index, set at a turn boundary by `TurnResolution` or `set_weather`); a new condition key `weather` in `condition_holds`; a weather template kind compiled into a list in `effect_rules.gd`; a `weather_schedule` read by the turn code. The dust storm's damage needs a field holder, so its `every` effect runs once per tick for all squads; a `field` holder kind or a per-squad apply at weather start (the existing route, with more code) is needed.

**G11. Features cannot carry bundles.** A feature has `cover_evasion_pct`, `concealment_pct`, `blocks_los`, `impassable` (`battle_terrains.gd` `compile_features`, lines 12–21). Nothing applies a bundle to a squad standing on it. Change: a `terrain_bundle` field, compiled into the feature table; an apply step in the effects phase (`EffectSystem._time`, step 2 in §2.10) for each squad whose centre cell has such a feature, refresh policy. For speed, this should check only squads that moved onto a new cell (MovementSystem already tracks it), not every squad every tick.

**G12. Dynamic overlays.** The battle grid is fixed (GDD 02 §Terrain; `sw-arse` caches sight and routes per battle). Burning grass must change, so it cannot change the feature grid. Change: a list of overlay records per battle (`BattleState` field, sorted by cell index), with expiry, read in the effects phase. No grid writes.

**G13. Interaction rules as data.** There is no table of "when this hits that, do this". The only rules are the triggers vocabulary (`trigger_rules.gd`, ACTIONS line 56) and reactions (`reactions.gd`). Change: an `element_interaction` template kind, evaluated at the hit event in `HealthSystem` (`health_system.gd` around lines 120–128) in ID order, with the three `do` kinds in §3.7. Derived hits (conduction) are queued for the next tick.

**G14. Rounding of halves.** A matchup of 50 or a same-element bonus of 150 on an odd damage gives a half. `Fixed.round_div` (`src/sim/core/fixed.gd` line 125) rounds it; the tie rule is what the test in §7.2 pins. Change: none if the tie rule is acceptable. The owner may prefer round-half-down for damage, which needs a second helper.

**G15. Utility AI has no matchup term.** `UtilityBattle.orders` (`src/api/utility_battle.gd` line 60) scores targets from squad values and distance (`_gain`, line 148). It does not use the damage preview. An Ember creature would not prefer a Bloom target. Change: in `_gain`, add the expected damage from `DamagePipeline.preview` (or the forecast value) as a bonus term, the same way `bonus` is used. §5 gives the shape.

**G16. Schema additions.** `element`, `types`, `wet`, `terrain_bundle`, `icon` and `colour` on tags, `lock`, `ends_on`, `exclusive`, `weather`, `weather_schedule`, `overlay`, `element_interaction`, `element_chart`, and `set_weather` (trigger action) are not in `DataSchema` today. Change: `src/sim/data/data_schema.gd`, the `KINDS` and `OBJECTS` tables (line 112 onwards and line 401 onwards), and `EFFECT_OPS` (line 26). Each addition is validated at load, as the rest is.

**G17. Package set.** `WorkshopScenario.PACKAGES` (`workshop_scenario.gd`) names `rules-fixture` and `core`. An `arena` package needs an entry, and the match loader needs to be able to load it on its own. Change: one line in `PACKAGES`; a load option in the match loader.

**G18. Forecast events.** There is no event that carries the matchup of a hit to the log or the UI. `EventText` (`src/api/event_text.gd`) formats events; a damage event would need a `matchup` field. Change: add the field to the event that `HealthSystem` pushes (`state.events.push`), and read it in `EventText`.

### 4.3 What is already right, and should stay

- Matchup and resistance are computed per hit, in the pipeline. Nothing is cached per creature in the UI.
- Damage types are data (sw-l10). Elements reuse that path, so no element is a special case in code.
- Evasion and block are accumulators, not random rolls. The arena keeps that for every new chance-based rule (confusion, stagger).
- The tick order is fixed and written down. The arena adds steps inside it, not a new order.

---

## 5. AI and autobattler behaviour

R5.1. The utility AI scores each possible order from squad values, distance and the criteria mask (`UtilityBattle.orders`, `src/api/utility_battle.gd`). It has no element term today (G15).

R5.2. The minimum change is one term in `_gain`: the expected damage of the best attack on the target, from the same preview the forecast uses, scaled by the target's remaining HP. A creature then prefers the Bloom target for an Ember move. This needs no new state.

R5.3. The AI uses the element chart only through the preview. It never reads the chart table itself. This keeps one source of truth for the numbers.

R5.4. The AI does not choose weather. Weather is a schedule, or a trigger. An autobattler mode should not add a weather choice, because that is a new decision with no plain forecast.

R5.5. The AI may choose status moves, but only through its normal scoring: a status move is worth what its expected effect is worth. Paralysis is worth more against a fast creature, so the expected-value term should include the walk change. This is a later step (§9, step 15), not required for the first version.

R5.6. Wet ground reaches the preview through the same stat (`defense.element_pct`), so the AI sees it with no special case. Overlays do not reach the preview. The AI sees their effect only as the burn they put on a creature, which is the real effect.

R5.7. Confusion and stagger make the AI's expected value less certain. The first version ignores this: the expected value treats the shot as landing where it was aimed. Owner question §10.

---

## 6. Presentation and clarity

### 6.1 Must be visible

Each item below is a requirement. If one cannot be shown, the design is not clear enough.

1. **Element of every creature and every move**, as a chip.
2. **Effectiveness of a planned attack**, before the order is committed: strong, resisted, no effect, or neutral, with the matchup number.
3. **Same-element bonus**, when it applies.
4. **Every status on every creature**, with its remaining time and stack count.
5. **Weather**, with its remaining turns, on the battle view.
6. **Wet ground and burning cells**, on the map, in a way that does not depend on colour alone.
7. **Why a hit did what it did**, in the log and in the inspection trace.

### 6.2 The forecast text

The forecast is short and always in the same order:

`Ember Spit: 16. Same element x1.5. Strong against Bloom x2. Expected 48 before defence.`

For a dual defender, from a Cindermole:

`Ember Spit: 16. Same element x1.5. Frostbloom: Frost x2, Bloom x2 (x4). Expected 96.`

Every term is shown, so the handler can check the working. A dual defender always shows both of its terms and the product.

The forecast rules:
- Use "strong", "resisted", "no effect" in the text. The number follows the word. Never a colour word.
- Show the sign and size of every term: x2, x0.5, x0, x1.5.
- If the defender's flat or percentage defence would change the number, show a second line: "After its defence (flat 5): 43."
- If evasion or block could change the hit, say so in one line: "Can be evaded or blocked." The number above does not include those chances.
- Do not show a percent sign for a multiplier. Show "x2", not "200%".

### 6.3 Colours and shapes

- Strong: a warm colour and an up-pointing mark (▲ or a chevron up).
- Resisted: a cool colour and a down-pointing mark (▼ or a chevron down).
- No effect: a grey colour and a slashed circle (⊘).
- Neutral: no mark.
- Same-element bonus: a small star or a filled chip. It is shape-coded, not colour-coded.

Each element has its own chip colour and its three-letter text. The colours must be distinct from each other and from the strong, resisted and no-effect colours. The owner should check the eleven element colours against the colour-blind palette in the design system before they are final. Text and shape carry the meaning on their own.

### 6.4 Status chips

- A chip is a small square with the status glyph (a letter or a simple mark) and the element chip colour.
- A duration ring fills from full to empty over the status's time.
- A stack count shows as a number on the chip when the stack is above 1.
- Hovering a chip lists the per-tick numbers as they stand for this creature: "Burn: 4 per second (x2 from Ember vs Bloom). 3 s left."

### 6.5 Weather

- A pill at the top of the battle view shows the weather's icon, its name and the turns left.
- The map gets a light tint in the weather's colour, at low opacity, so the terrain and units read through it.
- A weather change shows as a short banner between turns. The banner is the only animation the weather needs.
- The pill's tooltip lists the effect in the forecast's words: "Sun: Ember +25%, Tide -25% power. 2 turns left."

### 6.6 Terrain and overlays

- Wet ground has a dotted pattern fill over its colour.
- Burning grass has a hatched pattern over its colour, with a small flame glyph.
- A creature standing on wet ground shows a small droplet glyph on its chip.
- The battle terrain legend lists these two with their rules.

### 6.7 The log and the inspection window

- Damage lines in the match log name the matchup: "Mossling took 32 (strong x2)." and "Tidefin took 8 (resisted x0.5)." and "Shade: no effect from Static Jab."
- Status lines name the status and the damage: "Frostbloom burns for 8 (Ember x4)."
- The inspection window lists the hit's terms in order: power (summed increased), same-element bonus (more), matchup (more and base), resistance, flat, percentage, floor, temporary HP, hit points, absorption. This uses the trace shape `StatCalc.with_trace` already produces.

### 6.8 Readability at a glance

- No more than four status chips are shown in full on a creature card. A fifth shows as "+1".
- The chart is available as a grid in the Controls panel: eleven rows, eleven columns, each cell a glyph. The grid is a glossary view, not a new screen.

---

## 7. Test scenarios

Tests come in two layers.
- **Unit tests** (GUT, `tests/sim/`) check the maths of one hit with `DamagePipeline.preview` and `apply` on a constructed state. They are fast and exact.
- **Workshop scenarios** (`data/sim/workshop/`, GDD 05 §5.7) check timing over several ticks: burn ticks, weather turns, lock windows. They use the file format in `data/sim/workshop/README.md`.

Creature set (arena package, §3):

| Name | Types | HP | Moves (element, damage) |
|---|---|---|---|
| Plainback | none | 40 | Ember Spit (ember, 16), Tide Lash (tide, 16), Static Jab (volt, 16), Gust Dart (gale, 16) |
| Cindermole | ember | 40 | Ember Spit (ember, 16) |
| Tidefin | tide | 40 | Tide Lash (tide, 16) |
| Mossling | bloom | 40 | Spore Cloud (bloom, 16) |
| Pebblow | stone | 40 | Rockfall (stone, 16) |
| Gustkite | gale | 40 | Gust Dart (gale, 16) |
| Gustfrost | gale, frost | 40 | Gust Dart (gale, 16) |
| Frostlet | frost | 40 | Hoar Fang (frost, 16) |
| Frostbloom | frost, bloom | 40 | Spore Cloud (bloom, 16) |
| Mossrock | bloom, stone | 40 | Spore Cloud (bloom, 16) |
| Sparkrat | volt | 40 | Static Jab (volt, 16) |
| Shade | shade | 40 | Dusk Clip (shade, 16) |

All damage is 16 so the tests can use whole numbers. Every test uses `hp` 40 and a `defense` profile with zero flat, zero percentage and zero resistance unless the test sets one.

### 7.1 Chart and matchup (unit, `test_element_matchup.gd`)

| Test | Setup | Expected |
|---|---|---|
| T1 neutral | Plainback, Ember Spit 16, vs Plain defender | 16 |
| T2 strong | Plainback, Ember Spit 16, vs Mossling | 32 |
| T3 resisted | Plainback, Ember Spit 16, vs Tidefin | 8 |
| T4 resisted stone | Plainback, Ember Spit 16, vs Pebblow | 8 |
| T5 same type neutral | Plainback, Ember Spit 16, vs Cindermole | 16 |
| T6 strong to frost | Plainback, Ember Spit 16, vs Frostlet | 32 |
| T7 no effect | Plainback, Static Jab 16, vs Pebblow | 0 |
| T8 chart is exact | compile the chart, read all products | every product is one of 0, 25, 50, 100, 200, 400 |
| T9 chart rejects | a chart with 25 in a row, or a pair twice | package fails to load, error names the row |

### 7.2 Dual types and order (unit)

| Test | Setup | Expected | Pins |
|---|---|---|---|
| T10 dual x4 | Plainback, Ember Spit 16, vs Frostbloom (Frost x2, Bloom x2) | 64 | product |
| T11 dual cancel | Plainback, Ember Spit 16, vs Mossrock (Bloom x2, Stone x0.5) | 16 | product of 200 and 50 |
| T12 dual cancel, tide | Plainback, Tide Lash 16, vs Mossrock (Bloom x0.5, Stone x2) | 16 | product |
| T13 dual quarter | Plainback, Tide Lash 16, vs Frostbloom (Frost x0.5, Bloom x0.5) | 4 | product of 50 and 50 is 25 |
| T14 dual immune | Plainback, Static Jab 16, vs a Stone-Gale creature (Stone 0, Gale x2) | 0 | immunity beats weakness |
| T15 matchup before flat | Plainback, Ember Spit 16, vs Mossling with flat 5 | 27 | R2.5.2: 32 - 5 |
| T16 matchup before resistance | Plainback, Ember Spit 16, vs Mossling with resist ember 50 | 16 | 32, then halved |
| T17 odd damage tie | Plainback, Tide Lash 15, vs Mossling (tide x0.5 on bloom) | 8 (7.5 rounds up under the tie rule being pinned; confirm it, G14) | pins the tie |

Note on T17: the attacker should be a Plainback using Tide Lash against a Bloom defender. Tide against Bloom is resisted (50), so 15 becomes 7.5, which rounds to 8 under the tie rule the test pins. If the tie rule goes the other way, the test records it and the owner decides (§10).

### 7.3 Same-element bonus (unit)

| Test | Setup | Expected |
|---|---|---|
| T18 same element | Cindermole, Ember Spit 16, vs Plain defender | 24 |
| T19 same element strong | Cindermole, Ember Spit 16, vs Mossling | 48 |
| T20 same element resisted | Cindermole, Ember Spit 16, vs Tidefin | 12 |
| T21 dual type bonus once | Gustfrost, Gust Dart 16, vs Plain defender | 24 (not 36) |
| T22 bonus is not for Plain | Plainback, Ember Spit 16, vs Plain defender | 16 |
| T23 bonus and weather multiply | Cindermole under sun (Ember +25), Ember Spit 16, vs Plain defender | 30 (16 * 1.25 = 20; 20 * 1.5 = 30) |

### 7.4 Status timing (workshop, with a `damage` probe over the window)

Each test runs one turn of 10 s of ticks unless it says otherwise. The target is a Plain defender at 40 HP, placed out of reach of any other squad so only the status acts.

| Test | Setup | Expected |
|---|---|---|
| S1 burn on Plain | apply burn at tick 0 | 5 ticks of 2, total 10 |
| S2 burn on strong target | apply burn to Mossling | 5 ticks of 4, total 20 |
| S3 burn on resisted target | apply burn to Tidefin | 5 ticks of 1, total 5 |
| S4 burn kills a dual | apply burn to Frostbloom (Ember x4) | 5 ticks of 8, total 40: killed on tick 50 of the burn. A stress case, see §2.11 |
| S5 burn refresh | apply burn at tick 0 and again at tick 30 | 8 ticks of 2 (ticks 10, 20, 30, 40, 50, 60, 70, 80), total 16, no extra stacks |
| S6 poison | apply poison to Plain | 7 ticks of 1, total 7 |
| S7 paralysis | Plain squad walking 2.0 m/s, paralysis at tick 0 | walk 1.0 m/s from tick 1 for 6 s; accuracy 80 becomes 60 on its weapon |
| S8 toxic (before G9 fix) | apply toxic to Plain | ticks read 0, 1, 2, 3, 4; total 10. Recorded as a known fault |
| S9 toxic (after G9 fix) | apply toxic to Plain | ticks read 1, 2, 3, 4, 5; total 15 |
| S10 toxic stacks | apply toxic twice at tick 0 | after fix: ticks read 2, 4, 6, 8, 10; total 30 (max_stacks 3 allows it) |
| S11 burn on wet ground | apply burn to Tidefin on wet ground | burn removed at the next tick; total 0 after the removal tick (`water_cleanses_burn`) |
| S12 status immunity | apply burn to Cindermole | not applied (Ember cannot be burned); no status instance |
| S13 major replace (after G4) | apply poison, then burn, to Plain | burn replaces poison; poison ticks 0 after the burn is applied |

### 7.5 Lock, stagger and interrupt (workshop, after G5)

| Test | Setup | Expected |
|---|---|---|
| L1 sleep wakes on hit | Plain squad asleep at tick 0 (3 s); Ember hit at tick 12 | no shots on ticks 1 to 12; shoots again on tick 13 |
| L2 sleep times out | same, no hit | no shots on ticks 1 to 30; shoots again on tick 31 |
| L3 freeze thaws on Ember | Frost squad frozen at tick 0; Ember hit at tick 8 | no shots on ticks 1 to 8; shoots on tick 9 |
| L4 stagger every third hit | Tide Lash applies stagger on hits 3, 6 | stagger on the third hit; not on hits 1 and 2 |
| L5 stagger cooldown | a second third-hit within 5 s of the first | no second stagger until the cooldown ends |
| L6 stagger lock | stagger applied at tick 100 | no shots on ticks 101 to 105; shoots on 106 |
| L7 confusion | confused squad with three shots queued | the third shot goes to a friendly squad in reach |

### 7.6 Weather (workshop, after G10)

| Test | Setup | Expected |
|---|---|---|
| W1 sun | Cindermole, Ember Spit vs Mossling, sun from turn 1 | 60 per hit (16 * 1.25 * 1.5 * 2) |
| W2 sun and tide | Tidefin, Tide Lash vs Plain under sun | 12 per hit (16 * 0.75) |
| W3 rain | Tidefin, Tide Lash vs Plain under rain | 20 per hit (16 * 1.25) |
| W4 weather timer | sun set for 3 turns, starting turn 1 | sun on turns 1, 2, 3; rain on turn 4 |
| W5 dust storm damage | a Plain squad, dust storm for one turn | 2 per second (Stone against Plain is normal); total is 2 times the number of storm ticks that fire in the turn |
| W6 dust storm on Ember | Cindermole under dust storm | 4 per second (Stone x2 on Ember) |
| W7 dust storm on Bloom | Mossling under dust storm | 1 per second (Stone x0.5 on Bloom) |
| W8 weather is public | both players see the same weather value at the same tick | equal |
| W9 weather at boundary | a `set_weather` trigger on turn 2 | new weather from the first tick of turn 3 |

### 7.7 Field and overlays (workshop, after G11 and G12)

| Test | Setup | Expected |
|---|---|---|
| F1 wet ground Volt | Tidefin on wet ground, Static Jab 16 from a Plainback | 48 (Volt x2, wet x1.5: 16 * 2 * 1.5); the same hit on dry ground is 32 |
| F2 conduction | two Plain squads on wet ground 2 m apart; a Volt hit on one | the other takes 50% of the hit's damage (after its own defence) on the next tick, once; the conduction hit does not conduct again |
| F3 burning grass | Plain squad enters a burning cell | burn applied on the tick it enters; ticks 10, 20 ... while in the cell (refresh each tick) |
| F4 douse | burning cell at (20, 10); Tidefin's Tide Lash hits a squad 1 m from the cell at tick T | the overlay is removed at T; no new burn is applied on ticks after T; the squad's existing burn runs out its 6 s |
| F5 wet cleanses burn | Plain squad burning, steps onto wet ground at tick 0 | burn removed at tick 1 |

### 7.8 Determinism (workshop, all of the above)

- D1. Run the W1–W9 and F1–F5 scenarios twice with the same seed. The state hash after each turn must match.
- D2. Run each scenario with its squad list in a different file order. The hash must match, because squads are placed by key (`ScenarioBuilder.place`), not by file order.
- D3. Run the arena battle on two machines (CI and the owner's). The hashes must match. This is the same check the rules fixture already does.

---

## 8. Main-track payoff

The element machinery is useful for Simple War's own battles, not only the arena.

**8.1 The four core damage types get a chart.** Kinetic, energy, explosive and magic are already damage types. A chart for them would let a designer say "explosive is strong against heavy armour, resisted by shielded units" as data, instead of writing a resist number into every defence profile by hand. This is G1 and G2 with a package that uses the four core types. No new code is needed beyond the chart, once G1 and G2 land. Note the owner's question in §10: the core chart must keep the current resist numbers unless the owner changes them.

**8.2 Defence profiles become readable.** Today a profile is a list of resist numbers. With the chart, a profile is "armour class light / heavy / shielded" plus a short list of exceptions. The war room's squad card (`squad_card.gd`, line 239, which shows the damage type) can show the forecast the same way the arena does.

**8.3 Weather in battle scenarios.** A battle scenario can carry a weather schedule (§3.8). A crossroads map could use a dust storm on the second turn, which changes how far a rifle line can see and fire. This uses the same field record as the arena (G10).

**8.4 Terrain effects.** The core maps have forest, ruins, water and roads. Forest and ruins are cover (`cover_evasion_pct`, `concealment_pct`). A `terrain_bundle` (G11) gives the map a second layer of meaning without changing the cover numbers. For example, a river crossing could be wet ground that makes a Volt-armed squad stronger on it. Water is already impassable in `terrain.json`, so this adds a rule for a shallower crossing that exists only as a feature.

**8.5 Statuses in the main game.** Bleeding is already a kinetic damage bundle (`core/defs/effects.json`, one per second). Burn, poison and toxic use the same bundle shape with a damage type. The main game already has "Shaken" (a debuff bundle on evasion). Sleep, freeze and stagger need the lock op (G5). The lock op is useful for the main track too: a squad that is pinned or broken can use it.

**8.6 The utility AI.** A matchup term in the AI's scoring (G15) helps every battle, not just arena. It makes the AI prefer its best damage, which is the sort of behaviour the workshop already measures.

**8.7 Save and load.** The chart, weather and overlays are battle state. Weather is an integer index and overlays are a list of records. Both save with the battle, following the existing rule that saves hold typed data, not whole nodes (GDD 04 Save/load). This needs one line in the save schema for the new fields and a test that a saved battle with an overlay reloads with the same hash.

---

## 9. Build order

Each step is small, separately testable, and roughly one bead. A step does not start until the one before it is green. Steps 1 to 4 need no change to any existing behaviour for battles that use only the core package.

1. **Element tags and the chart, data only.** Add the eleven tags (`element`, `icon`, `colour` as proposed fields) and the chart template in `data/packages/arena/`. Add the compiler checks from §3.3. Test T8 and T9. No sim change.
2. **Unit types and the element stat base.** Add `types` to the unit template. Compile `defense.element_pct` base per unit from the chart, with Plain as 100. Show the base in the inspection trace. Test: a Frostbloom's base against Ember is 400.
3. **Matchup in the pipeline (G2).** Read `defense.element_pct` in `_mitigate` before resistance. Fix the `preview` memo key (include the defender's type index). Tests T1 to T7, T10 to T16. This is the first change to combat maths; the core package sees no change because its profiles have no element stat set (base 100).
4. **Same-element bonus (G3, part).** Add the `more` term at queue time in `CombatSystem`. Tests T18 to T22. The `offence.power_pct` stat itself comes in step 9.
5. **Round tie rule (G14).** Pin the tie rule with T17. The owner confirms it (§10).
6. **Burn, poison, paralysis with existing ops.** Add the three bundles (§3.4). Tests S1, S2, S3, S6, S7, S12. No engine change: these use `damage`, `every` and `modify`.
7. **Status damage element routing and the evasion flag (G7).** Status damage carries its element (already true) and skips evasion and block. Tests: S1 to S3 with a 100% evasion profile still take the damage.
8. **Toxic and the accumulator fix (G9).** Fix the per-second read. Test S8 becomes S9. Add toxic (§3.4).
9. **Power per element (G3).** Add `offence.power_pct.<element>` and read it when queueing. Test T23 and W2 without weather (a manual patch).
10. **Major-status exclusivity (G4).** `exclusive: "major"` on the bundle. Test S13. Test that a minor status (stagger) can stack with a major one.
11. **Lock op (G5).** Add `lock` with `fire` and `act`. Tests L1 to L3 (sleep, freeze), L6 (stagger lock, with stagger bundle from §3.4 applied directly, not through a move yet).
12. **Stagger on the third hit and confusion (G6).** The move's hook bundle (§3.4) and the redirect. Tests L4, L5, L7.
13. **Weather as a field record (G10).** The record, the schedule, the `set_weather` action, the `weather` condition. Tests W4, W8, W9, then W1 to W3 with the real schedule.
14. **Dust storm and field damage (G10, the field holder).** The storm's per-tick damage. Tests W5 to W7.
15. **Terrain bundles and wet ground (G11).** `terrain_bundle` on features, `wet` flag. Tests F1 and F5.
16. **Overlays and the douse interaction (G12, G13).** Overlay records, the three interaction kinds, burning grass. Tests F3 and F4, F2 (conduction) last because it needs derived hits queued for the next tick.
17. **Forecast and chips in the war room (presentation, §6).** Forecast text on attack hover in the order panel; status chips; weather pill; wet and burning fills. Visual check through a workshop mock (`hx godot mock`, GDD 05).
18. **Utility AI term (G15).** The expected-damage bonus in `_gain`. A workshop comparison: with the term, an Ember creature picks a Bloom target over a nearer Tidefin in all three seeds.
19. **Main track: core chart (§8.1).** A chart for the four core types, only after the owner agrees the numbers. Existing battles must keep the same hashes, unless the owner accepts a change.

Test gate for the whole set: `hx godot test`, then the workshop scenarios (`tests/sim/test_workshop_scenarios.gd`), then the determinism checks in §7.8.

---

## 10. Owner decisions and open questions

1. **Element count.** Eleven (the set in §2.1). Add or remove? Each element adds a row and a column to the chart, and a chip to each creature.
2. **Double-strong cap.** A dual creature can take x4 (§2.3). Cap at x2 for a single hit, or allow x4?
3. **Block before or after the matchup.** §2.5 puts block before the matchup. Confirm, or move block after it (strong hits harder to block).
4. **Matchup before flat.** §2.5 and T15 put the matchup before flat reduction (27 not 22). Confirm.
5. **Last tick of a status.** A 6 s burn ticks 5 times (R2.6.6). Keep, or tick at the end too (6 times)?
6. **Toxic rise.** 1, 2, 3, 4, 5 per second (§2.6). Or cap the rise at 3?
7. **Burn strength.** 2 per second makes a dual Ember-weak creature die to one burn (S4). Keep as a stress case, or cut to 1?
8. **Tie rule for halves.** Round half away from zero, or half down (G14)? Affects every x0.5 hit on an odd number.
9. **Immunities.** Each element immune to its own status (R2.6.5). Keep, or fewer?
10. **Separate package.** Arena in `data/packages/arena/` (§3). Or keep the four core damage types and the arena elements in one package, accepting the change to core battles?
11. **Confusion and the AI.** The AI assumes shots land where aimed (R5.7). Accept for the first version?
12. **Spread of fire.** Burning grass does not spread in the base set (R2.8.4). Add spreading later, or never?
13. **Weather in the main game.** Battle scenarios may carry weather (§8.3). Allowed for story battles, or arena only?
14. **Colours.** The eleven element colours need a colour-blind check (§6.3) before they are final.

Nothing in this file changes the GDD, the code, or the beads. The owner decides §10. Each decision that changes a number is a data edit, except G2, G10 and G11, which need code.
