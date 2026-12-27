# Creature Arena 02: Moves, abilities, targeting and resource pressure

Status: design proposal for the owner's review. Nothing here is built. Every number is a starting point for tuning, not settled balance.

Legal line: every creature, move, element and name here is original. Mechanics are described in general terms (move points, elements, status, targeting). No franchise name, creature, move, device or art is used or traced. Examples are invented: Cindermole, Burrow Strike, Shellguard, Ember Lance. The arena words are "creature", "handler" and "capture orb". Where the sim already has a word (ability, bundle, pool, squad), this file keeps it.

Audience: the owner, and the agents who build this. Read `Game Design Document/02 Rules Spec.md` §2.6, §2.8 and §2.13 first.

---

## 0. Scope

The arena is a side project. It tests the battle framework on a case everyone knows. It must not ship in the main game. It runs on the same deterministic sim, the same data packages and the same workshop, so anything it proves about moves, stages and pools can later serve Simple War's own battles.

This file covers how creatures act. It defines the move model, the three resource systems and how they combine, targeting and area shapes, contact versus ranged moves, stat stages, the damage formula in fixed-point integers, the data schema, the engine mapping and gaps, AI, presentation, tests and a build order. Creature bodies, the planner's turn structure and overworld recall are out of scope except where they touch this design.

Two facts shape the design:

- **The sim has no melee and no dice.** Every hit today is a ranged fire mode from a weapon, and every hit chance is a deterministic accumulator (Rules Spec §2.6, R2Q6, E1Q6). The arena needs contact moves and a seeded spread, so both need decisions (§10).
- **Most ability machinery exists.** Costs, cooldowns, charges, wind-up (readying), interruption, targeting, a circle burst, bundles with hooks, accumulators and auras are in `src/sim/battle/`. The real gaps are the damage formula, area shapes beyond a circle, stat stages, pools beyond the five SIMPL pools, and the move-choice AI.

---

## 1. What the player sees and does

### 1.1 The board and the turn

A battle is played on the grid of 1-metre cells (Rules Spec §2.14). Each side fields up to four creatures; a handler may bring six. A turn is three seconds, which is 30 ticks at the ruleset's ten ticks a second. The sim's default turn is 100 ticks, so the arena sets its own.

**Turn length is a match option (sw-iqz6.11).** The recruit screen offers the format's `turn_lengths` (`data/packages/arena/defs/formats.json`): Short 20 ticks (2 s), Normal 30 (3 s, the default) and Long 50 (5 s). The choice belongs to the match (`ArenaMatch.ticks_per_turn`, set with `set_ticks_per_turn` before `start()`, refused after it or for a length the format does not list). It goes into the scenario and the battle rules, so the battle, the AI, the forecast (it plays the whole turn, however long), act-freely reach, replays and saves all use it; a save without it loads as 30, and Normal plays exactly the battle from before the option. What is counted in turns stays in turns and lasts turns x ticks: cooldowns and effect durations given in turns, the recall lock, the clock's `from_turn` and the turn limit. What is counted in ticks stays in ticks and lasts the same seconds at any length: a switch's deploy and landing ticks (at Short the 1v1's 6 deploy + 24 landing ticks run past one turn), and ability wind-ups. A turn always plays back in 3 s on screen, so a Long turn plays back faster. The tournament runner takes `--ticks N` (09).

Each turn the handler:

1. **Plans** one move for each creature, or none. Movement follows the orders the sim already runs. Switching is a later feature.
2. **Reviews** the plan: its energy cost, each creature's momentum and points afterwards, and any move refused and why.
3. **Reveals** the plan. Both plans run on the same tick clock (WeGo, as in the rest of Simple War). Wind-up moves start at once and fire later.
4. **Watches** the turn resolve, with hits, stage changes and interruptions in order.

### 1.2 A creature

Each creature shows:

- **Name, element and size class.** The element comes from the type chart (§3.1).
- **Hit points**, as a bar with whole numbers, and a decimal only when fractional.
- **Four active moves.** Chosen before the battle from a larger learnable set (§2.1). Each move card shows element, class, shape and size, range, accuracy, forecast damage range, move points left, cooldown, wind-up, and any energy or momentum cost.
- **Up to two traits**, always on, as one line of text each: "On faint: 10 damage to enemies within 4 metres".
- **A momentum meter** from 0 to 100, with a marked line at 60 (the signature cost).
- **Stage chips** for each stat with a non-zero stage, such as "Attack +2, holds 1 more turn".
- **Status icons** for timed bundles, with turns left.

### 1.3 A handler

- **Energy:** ten pips, shared by the handler's creatures, with next turn's "+3" as ghost pips.
- **Planned spend:** while the plan is open, the pips show what is left after every planned cost. The sim already shows pending sinks as "Vacuum" (Rules Spec §2.8). Energy uses the same idea.

### 1.4 What the player decides

In order of weight: which move each creature uses and at what target or point; whether to spend a scarce resource now or hold it; whether a creature should close into contact or keep its distance; and whether a stage change is worth a turn. The player never chooses a hidden chance or a per-hit roll. Everything decided is on the plan, and everything that resolves can be traced in the inspection window (§6).

---

## 2. The rules

Numbers are starting values and are all data. Percent-like values are written as permille (1000 = 1.0) so every step is an integer.

### 2.1 Creatures and moves

**R-M1.** A creature has exactly four active moves in battle, chosen from up to twelve learnable moves before the battle. The loadout is fixed for the battle.

**R-M2.** A creature has at least one basic move. The AI and the presentation warn if it does not.

**R-M3.** A creature has zero to two traits. A trait is a bundle with passive effects (§2.9).

**R-M4.** A move is an ability: a bundle plus an activation (Rules Spec §2.13, "Abilities"). Moves are planning orders, validated by `BattleOrders.validate` and applied at execute start, as abilities are today.

**R-M5.** Arena creatures carry no weapon. Every attack is a move. The sim's fire modes stay for Simple War.

**R-M6.** A creature takes at most one move per turn. Movement is not a move, and a move does not lock movement, except where a move's own rule says so (contact approach, §2.6).

**R-M7.** A move's bundle is applied to its target when the move fires, sourced from the user, as `Abilities._fire` does for squad targets today.

### 2.2 Move properties and classes

Every move has these properties. Its class supplies the defaults, and a move overrides only what it needs.

| Property | Values | Notes |
|---|---|---|
| `class` | basic, standard, heavy, signature, support | Sets defaults for power, accuracy, points, cooldown, wind-up and cost. |
| `element` | a type-chart name | Defaults to the creature's element. |
| `power` | integer; 0 for support | Input to the damage formula (§2.8). |
| `accuracy_pm` | 50 to 1000 | Base chance to hit, permille. |
| `contact` | bool | Contact moves reach 2.5 metres and are never ranged. |
| `range_m` | 0 to 24 | Maximum distance from the user to the target or aim point. |
| `aim` | none, self, ally, enemy, point, all_allies, all_enemies | What the handler picks. |
| `area` | shape and size (§2.3) | Who the move touches once it fires. |
| `affects` | enemies, allies, self, both, terrain | Filters the area. Terrain is later (G-12). |
| `wind_up_turns` | 0 to 2 | Turns between order and effect. |
| `lose_on` | damaged, casualty, move | Events that cancel a wind-up (R-W2). |
| `points` | integer, or -1 for unlimited | Move points (§2.5). |
| `cooldown_turns` | 0 to 4 | Turns before the move can be used again. |
| `costs` | energy and momentum | Paid when ordered (R-W1). |
| `bundle` | a bundle id | What the move does when it fires. |

| Class | Power | Accuracy (pm) | Points | Cooldown | Wind-up | Energy | Momentum |
|---|---|---|---|---|---|---|---|
| basic | 35 | 950 | unlimited | 0 | 0 | 0 | 0 |
| standard | 55 | 850 | 5 | 0 | 0 | 2 | 0 |
| heavy | 80 | 700 | 2 | 1 | 1 | 3 | 0 |
| signature | 110 | 600 | 1 | 2 | 1 | 2 | 60 |
| support | 0 | 1000 | 3 | 1 | 0 | 1 | 0 |

Basic moves cost nothing, so a creature can always act. Standard moves are the normal choice. Heavy moves are the tactical gamble: they wind up and can be broken by damage. Signature moves are paid for by momentum, rare (one per creature, at most), and wind up. Support moves do no damage and apply stages or bundles.

**R-P1.** Move properties are data. The engine reads them; it never knows a move's name.

**R-P2.** A move is validated against `range_m` at order time (as `Abilities.validate_use` does today) and again when it fires. If the target is gone, or the aim is out of range at fire time, the move fizzles. Its points and costs are still spent (R-W1). Today the sim checks range only at order time (G-11).

### 2.3 Areas and targeting

| Shape | Fields | Who is hit |
|---|---|---|
| single | none | The target creature. |
| line | `length_m`, `width_m` | Creatures whose centre lies in the rectangle from the user along the aim direction. |
| cone | `radius_m`, `arc_deg` | Creatures within `radius_m` whose direction from the user is within `arc_deg / 2` of the aim. |
| circle | `radius_m` | Creatures within `radius_m` of the aim point. This is the sim's point burst. |
| ring | `inner_m`, `outer_m` | Creatures within `outer_m` of the aim point and beyond `inner_m`. |
| self | none | The user. |
| all | `side` | Every living creature on that side. |

**Integer tests.** All shapes use fixed-point dot and cross products; only the circle uses the sim's existing `Fixed.distance`.

- Line: with `v` the vector from user to creature and `a` the unit aim vector, `p = dot(v, a)` and `q = |cross(v, a)|`. Hit if `0 < p <= length` and `q <= width / 2`.
- Cone: hit if `dot(v, a) > 0`, `|v|` is within `radius`, and `dot^2 * 1000 >= cos2 * |v|^2 * |a|^2`. The table value `cos2` is 500 for a 90-degree arc, 750 for 60 degrees, and 883 for 40 degrees. The table is data.
- Ring: hit if `inner^2 < d^2 <= outer^2`, on squared fixed-point distance.

**R-T1.** The area is evaluated when the move fires, not when it is ordered. A creature that walks into the area during a wind-up is hit; one that leaves is not. The sim's point burst already reads positions at fire time.

**R-T2.** A single-target move locks its target at order time. If the target is gone at fire time, the move fizzles (R-P2).

**Aim types.** `self`, `ally`, `enemy` pick one creature. `point` aims at a cell, and the shape is measured from it (circle, ring) or from the user (line, cone). `all_allies` and `all_enemies` take no aim and touch every creature on that side within `range_m` if given, else the whole board.

### 2.4 Timing

**Wind-up.** A move with `wind_up_turns` above zero pays its costs when ordered and executed, readies for the stated turns, then fires at its locked target or point. The sim's readying does this already (`ready_s`, `Abilities._begin`, `Abilities.tick`); the arena converts turns to seconds at compile time.

- **R-W1.** Costs are paid when the move executes, not when it fires. A fizzled move keeps its costs.
- **R-W2.** A creature that takes damage while readying loses the wind-up (`lose_on: damaged`). A signature move also lists `move`, so a creature that walks away loses it. This is the sim's `lose_on` mechanism.
- **R-W3.** A lost wind-up refunds nothing. The interrupt is the price of a wind-up.

**Duration.** Timed bundles use the sim's `duration` in seconds or turns. Stages have no duration; they decay (§2.7).

**Cooldowns.** `cooldown_turns` starts when the move fires. Cooldowns count down in real time, every tick, as the sim's weapon cooldowns do (R6Q8). The sim's ability cooldown is in seconds, so the arena compiles turns to seconds. Content writes turns, never seconds.

### 2.5 Move points

Move points are a creature's own stock of one move. A point is spent when the move is ordered and executed.

**R-MP1.** A move with `points: N` can be used at most N times in a battle. Points are per creature, per move.

**R-MP2.** `points: -1` is unlimited. Basic moves are unlimited.

**R-MP3.** Points do not regenerate in battle. They reset when a battle begins. Between battles, a restore at a shrine or a recall is a later feature.

**R-MP4.** A move with no points left cannot be ordered: "no points left for Burrow Strike".

The sim's `charges` do this today (`ab_charges`, `Abilities.can_use`). Two changes are needed: charges must allow zero, and they must reset per battle (G-6).

### 2.6 Contact, ranged, reach and engagement

The sim has no melee. Damage comes only from fire modes within weapon range (`combat_system.gd`, `in_reach`). The arena needs two move kinds.

**Contact moves.** `contact: true`, `range_m` 2.5. The target's centre must be within 2.5 metres of the user's centre. No minimum range. A contact move is the arena's melee.

**Ranged moves.** Range 6 to 24 metres, no minimum range unless stated. A ranged move may hit an adjacent creature, but it then takes the close-quarters penalty.

**Engagement.** Opposing creatures are engaged when their centres are within 2.5 metres.

- **R-E1.** An engaged creature may use a contact move on its opponent without penalty.
- **R-E2.** An engaged creature that uses a ranged move on an engaged target takes -20 percent accuracy, unless the move has the tag `close`. This is an increased accuracy modifier of -20, so it shows in the trace.
- **R-E3.** Moving out of engagement is free. It is not a move, and a wind-up is lost by movement only if the move lists `move` in `lose_on`.
- **R-E4 (later).** A trait may react to a creature leaving engagement (`on_disengage`). That is a new event, not in v1.

**Contact approach.** At order time a contact move is accepted if its target is within reach plus one turn of movement: 6.5 metres for a speed-4 creature. At fire time the target must be within reach, or the move fizzles. A creature out of reach at the turn's start closes during the turn, and its move fires at the turn's end if the target is then in reach. The sim's squads currently close only to a firing position with a standoff (`firing_positions.gd`, `keep_distance`), so a contact creature needs a behaviour with a standoff of zero (G-8).

**Balance.** Contact moves are the high-reach, uncertain-reach option. Ranged moves give distance and pay the close-quarters penalty only when the enemy is adjacent. That is the whole trade: close in to hit with a contact move, or hang back, but a ranged move at an adjacent enemy is weaker.

### 2.7 Stat stages

A stage is a temporary step up or down for one of five stats: attack, defence, speed (movement per turn), accuracy and evasion. The sim's modifiers (flat, increased, more, override, `stat_modifier.gd`) are for lasting, source-tagged changes. A stage is a counter that decays on its own, so it needs its own table.

**Stage table.** Integers from -6 to +6, each with a percent multiplier (data).

| Stage | -6 | -5 | -4 | -3 | -2 | -1 | 0 | +1 | +2 | +3 | +4 | +5 | +6 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Percent | 25 | 28 | 33 | 40 | 50 | 66 | 100 | 150 | 200 | 250 | 300 | 350 | 400 |

**R-S1.** A stage change adds to the stage and clamps it to -6..+6. A change past the cap is cut at the cap.

**R-S2.** The effective stat is the base value after its flat and increased modifiers, multiplied by the stage's percent, then rounded once. This sits where the sim's "more" step sits (Rules Spec §2.13, modifier order).

**R-S3 (decay).** At the end of every turn each non-zero stage moves one step toward zero, unless it was changed during that turn. A creature at +3 with no change goes to +2 next turn. A creature raised to +3 this turn keeps +3 until the turn ends.

**R-S4.** Stages clear at battle end. They are not saved between battles.

**Accuracy and evasion.** Accuracy stages scale the attacker's move accuracy. Evasion stages scale the defender's evasion, which divides the attacker's accuracy (R-A2).

**Why not modifiers.** If each stage were a modifier, a creature at +3 would carry three modifiers per stat for the whole fight, each with its own expiry and stacking rule. One integer per stat is cheaper and easier to read. The cost of this choice is in §4.3.

### 2.8 Accuracy, spread, crit and damage

**Accuracy (R-A1).** Each creature has one accuracy accumulator (the sim's `acc_hit`, fixed-point, threshold 1.0). Each move adds its effective accuracy when it fires; at 1.0 the move hits and 1.0 is taken away. No rolls (R2Q6). A multi-target move adds once per target.

**R-A2.** Effective accuracy, in permille, is `accuracy_pm * acc_stage_pct / 100 * 100 / eva_stage_pct`, capped at 1000 and floored at 50. A defender at evasion +2 has `eva_stage_pct` 200, so 850 becomes 425. Close quarters (R-E2) multiplies the result by 800/1000 first.

**R-A3.** The pipeline's own evasion step is zero for arena creatures. Evasion belongs to stages, and two evasion checks would stack.

**Spread (R-D1).** Each hit is scaled by a spread from four steps: 850, 900, 950 and 1000, cycling in that order, one step per hit landed. The cycle's starting step is set at battle start from the battle seed (§10, item 1). Misses do not advance it. The sequence is deterministic and visible in the trace. The seed "randomises" the spread without any draw during play, which keeps E1Q6 and R2Q6 intact.

**Crit (R-D3).** Each creature counts its landed hits. On every sixteenth, the hit is a crit: multiply by 1500/1000, and take the defender's defence at its base value, ignoring any positive defence stage. Negative stages still apply. This is an "every Nth" rule, like the sim's `crit_every`.

**Damage formula.** `P` is the move's power; `A` the attacker's effective attack after stage; `D` the defender's effective defence after stage (base for a crit); `E` the type multiplier in permille (§3.1).

    base = P * A / D                  (Q16 fixed-point)
    base = base * E / 1000
    base = base * same / 1000         (same = 1250 if the move's element is the creature's, else 1000)
    base = base * spread / 1000
    base = base * crit / 1000         (crit = 1500 on a crit, else 1000)
    dmg  = round_half_up(base)
    if E > 0 and dmg < 1: dmg = 1
    if E == 0: dmg = 0

The result then passes through the sim's `DamagePipeline` in its fixed order (evasion, block, resistance, flat, percentage, floor, temporary HP, hit points, absorption). For arena creatures, evasion is zero (R-A3), resistance per type is zero (the type chart replaces it, §10 item 6), and flat, percentage, block and floor come from the body data. Every multiplication happens before the division, and rounding is `Fixed.round_div`.

**Worked examples** (attack and defence 100 unless stated; no armour):

| Case | P | A | D | E | same | spread | crit | Damage |
|---|---|---|---|---|---|---|---|---|
| Basic, neutral, spread 1000 | 35 | 100 | 100 | 1000 | 1000 | 1000 | 1000 | 35 |
| Standard, Ember on Tide (2000) | 55 | 100 | 100 | 2000 | 1000 | 1000 | 1000 | 110 |
| Standard, Ember on Volt (500) | 55 | 100 | 100 | 500 | 1000 | 1000 | 1000 | 28 (27.5 up) |
| Standard, same element | 55 | 100 | 100 | 1000 | 1250 | 1000 | 1000 | 69 (68.75) |
| Standard, attack +2 | 55 | 200 | 100 | 1000 | 1000 | 1000 | 1000 | 110 |
| Standard, defence +2 on target | 55 | 100 | 200 | 1000 | 1000 | 1000 | 1000 | 28 (27.5) |
| Basic, spread 850 | 35 | 100 | 100 | 1000 | 1000 | 850 | 1000 | 30 (29.75) |
| Basic, crit, target at defence +2 | 35 | 100 | 100 base | 1000 | 1000 | 1000 | 1500 | 53 (52.5) |
| Basic, immune | 35 | 100 | 100 | 0 | 1000 | 1000 | 1000 | 0 |

Body starting numbers: hit points 120, attack 100, defence 100, speed 4 metres a turn. Four basic hits (30 to 35 each) take a full creature to zero. Two standard hits from a strong element take it below zero. A signature hit does 110. Fights should last three to six turns.

**Why a step before the pipeline.** The arena formula is attacker-side. It produces incoming damage, and the pipeline reduces it. Simple War's defence data stays unchanged. The cost is one new step (G-2).

### 2.9 Passive traits

A trait is a bundle with a passive effect. Most triggers exist already (`effects.gd`, `effect_rules.gd`).

| Passive | Trigger | Sim support |
|---|---|---|
| On entry | `apply` effect when an innate bundle is applied at setup | Exists |
| On hit | `hit` hook | Exists |
| On damaged | `damaged` hook | Exists |
| On kill | `kill` hook | Exists |
| On faint | `casualty` hook (a one-creature squad's loss) | Exists |
| Aura | `modify` `while`, selector `within` | Exists (`rally_banner`, `effect_system.gd`) |
| Every N seconds | `every` | Exists |
| Every N hits | `accumulator` | Exists (`steady_aim`) |

Three things are not yet possible: an aura that applies a bundle for as long as a target stays in range (G-9); a condition on a hook's tag, such as "struck by a contact move" (G-10); and a stage or pool effect from a trait (G-3, G-5).

### 2.10 Three resources and how they combine

| Resource | Scope | Range | Gained by | Spent on | Decay |
|---|---|---|---|---|---|
| Move points | per creature, per move | 0 to N | nothing in battle | every use of that move | none |
| Energy | per handler | 0 to 10 | +3 per turn from turn 2 | standard, heavy, support, signature | none |
| Momentum | per creature | 0 to 100 | +10 per landed hit | signature moves (60) | -5 at the end of a turn with no landed hit |

**Move points** are the strongest reason to hold a standard move back. **Energy** is the one resource that pulls creatures against each other: a standard move on one creature costs energy another could have used. It starts at 6 and is capped at 10. **Momentum** rewards a creature that keeps landing hits, and lets it spend a large amount on one strong move.

- **R-EN1.** Energy starts at 6 and, from turn 2, regenerates +3 at the start of each turn, capped at 10.
- **R-EN2.** A plan that would overspend is refused as a whole: "not enough energy: 6 left, the plan needs 7".
- **R-MO1.** Momentum starts at 0. A landed hit adds 10. A hit that is evaded, blocked to zero, or deals zero adds nothing, and nothing is added against an immune target.
- **R-MO2.** At the end of a turn in which a creature landed no hit, its momentum falls by 5.
- **R-MO3.** A signature move costs 60 momentum, paid when ordered. Below 60 it is refused: "needs 60 momentum, has 44".
- **R-MO4.** Crossing 90 is a momentum surge. It is an event for the presentation only in v1.

**How they combine without overwhelming the player:**

- **R-K1.** One move per creature per turn. One decision per creature.
- **R-K2.** A move costs at most two resources. Only signature moves cost momentum, and they also cost energy.
- **R-K3.** A move card shows only the binding limit: "No points", "Energy 1 short", "Momentum 44 of 60", "Cooling, 1 turn", "Ready in 1 turn". Other numbers go in the trace.
- **R-K4.** The plan's total energy is checked before the turn starts (R-EN2).
- **R-K5.** Signature moves are rare by data: one per loadout, with one point, a two-turn cooldown and a one-turn wind-up.
- **R-K6.** Basic moves cost nothing, so a creature can always act and the game cannot stall.

Quick reference: turn 3 s (30 ticks); energy 6 start, cap 10, +3 per turn from turn 2; momentum cap 100, +10 per landed hit, -5 per idle turn; signature momentum 60; stages -6..+6 with decay 1 per turn; crit every 16th landed hit at x1.5; spread 850, 900, 950, 1000; close-quarters -20 percent; engagement and contact reach 2.5 m.

---

## 3. The data

The arena's data lives in `data/packages/arena/` once the workshop can read it (G-13). It uses the mod package format (Data Model §3.7): each template has `id`, `kind` and `values`. Integers are plain; fixed-point values are converted by the schema. The sketches below are shapes, and the field names must match `data_schema.gd`. Nothing is a script. Each behaviour is an engine operation with data parameters (Rules Spec §2.13: data never holds formulas).

### 3.1 Type chart

A new kind, `type_chart`. It is one template, and the validator checks every ordered pair.

```json
{"id": "arena_elements", "kind": "type_chart", "values": {
  "order": ["ember", "bloom", "tide", "volt", "stone"],
  "neutral_pm": 1000,
  "same_element_pm": 1250,
  "chart": {
    "ember": {"bloom": 2000, "tide": 2000, "volt": 500, "stone": 500},
    "bloom": {"tide": 2000, "volt": 2000, "ember": 500, "stone": 500},
    "tide":  {"volt": 2000, "stone": 2000, "ember": 500, "bloom": 500},
    "volt":  {"stone": 2000, "ember": 2000, "tide": 500, "bloom": 500},
    "stone": {"ember": 2000, "bloom": 2000, "tide": 500, "volt": 500}
  }
}}
```

Each attacking element beats the two after it in `order` and loses to the two before it, so every pair has a direction. Validation: every ordered pair of distinct elements appears once, valued 2000, 1000, 500 or 0, and the reverse of a 2000 is 500. The starter set is five. Gale, Frost, Venom, Mind and Shade join later in the same format, and the validator checks the full ten (45 pairs). The names are a loose cue; the direction is content.

### 3.2 Pools

A new kind, `pool`, which extends the sim's pool model (`pools.gd`). Today the sim fixes pools to five names (G-5).

```json
{"id": "energy", "kind": "pool", "values": {
  "scope": "handler", "capacity": 10, "start": 6, "regen_per_turn": 3, "from_turn": 2,
  "shown_as": "pips"}}

{"id": "momentum", "kind": "pool", "values": {
  "scope": "creature", "capacity": 100, "start": 0,
  "gain_on": {"hit_landed": 10}, "idle_loss_per_turn": 5,
  "shown_as": "meter", "marks": [60, 90]}}
```

Validation: a `handler` pool is never a creature's gain source, and a handler's order never spends a `creature` pool. Scope is part of a pool's identity, so the ledger never mixes them.

### 3.3 Stage table

```json
{"id": "arena_stages", "kind": "stage_table", "values": {
  "min": -6, "max": 6,
  "pct": [25, 28, 33, 40, 50, 66, 100, 150, 200, 250, 300, 350, 400],
  "stats": ["attack", "defence", "speed", "accuracy", "evasion"],
  "decay": "turn_end", "clear_on": "battle_end"}}
```

Validation: `pct` has `max - min + 1` positive entries, and the entry for stage 0 is 100.

### 3.4 Creature

A creature is a squad with one member and no weapon (R-M5), with an element, a learnable list, a default loadout and up to two traits.

```json
{"id": "cindermole", "kind": "squad", "values": {
  "name": "Cindermole", "element": "ember", "size_class": "small",
  "members": [{"unit": "cindermole_body", "count": 1}],
  "learnable": ["burrow_strike", "shellguard", "ember_lance", "cinder_burst", "ember_snap"],
  "default_loadout": ["burrow_strike", "shellguard", "ember_snap", "cinder_burst"],
  "traits": ["ember_hide"]}}

{"id": "cindermole_body", "kind": "unit", "values": {
  "name": "Cindermole", "hp": 120, "defense": "arena_body_plain",
  "movement": "arena_walker", "size_class": "small"}}
```

### 3.5 Moves

A move is an `ability` whose `move` block carries §2.2's properties and whose bundle does the work. Three examples cover the shapes: contact, support and a wind-up line.

```json
{"id": "burrow_strike", "kind": "ability", "values": {
  "name": "Burrow Strike", "tags": ["move", "contact"], "bundle": "burrow_strike_hit",
  "move": {"class": "standard", "element": "stone", "power": 55, "accuracy_pm": 850,
    "contact": true, "aim": "enemy", "range_m": 2.5, "area": {"shape": "single"},
    "affects": "enemies", "wind_up_turns": 0, "points": 5, "cooldown_turns": 0,
    "costs": {"energy": 2, "momentum": 0}}}}

{"id": "burrow_strike_hit", "kind": "bundle", "values": {
  "name": "Burrow Strike", "tags": ["move"],
  "effects": [{"op": "strike", "when": "apply", "target": {"select": "self"}}]}}

{"id": "shellguard", "kind": "ability", "values": {
  "name": "Shellguard", "tags": ["move"], "bundle": "shellguard_stage",
  "move": {"class": "support", "element": "stone", "power": 0, "accuracy_pm": 1000,
    "contact": false, "aim": "self", "range_m": 0, "area": {"shape": "self"},
    "affects": "self", "wind_up_turns": 0, "points": 3, "cooldown_turns": 1,
    "costs": {"energy": 1, "momentum": 0}}}}

{"id": "shellguard_stage", "kind": "bundle", "values": {
  "name": "Shellguard", "tags": ["move"],
  "effects": [{"op": "stage", "when": "apply", "target": {"select": "self"},
    "stat": "defence", "amount": 2}]}}

{"id": "ember_lance", "kind": "ability", "values": {
  "name": "Ember Lance", "tags": ["move"], "bundle": "ember_lance_hit",
  "move": {"class": "signature", "element": "ember", "power": 110, "accuracy_pm": 600,
    "contact": false, "aim": "point", "range_m": 14,
    "area": {"shape": "line", "length_m": 6, "width_m": 1}, "affects": "enemies",
    "wind_up_turns": 1, "lose_on": ["damaged", "casualty", "move"],
    "points": 1, "cooldown_turns": 2, "costs": {"energy": 2, "momentum": 60}}}}

{"id": "ember_lance_hit", "kind": "bundle", "values": {
  "name": "Ember Lance", "tags": ["move"],
  "effects": [{"op": "strike", "when": "apply", "target": {"select": "self"}}]}}
```

The `strike` op takes power, element and accuracy from the move that owns the bundle, and its attacker from the bundle's source. A shape that touches several creatures applies the bundle to each, so the strike runs once per target, each with its own accuracy check.

The circle burst (Cinder Burst, heavy, 3-metre radius, one-turn wind-up that breaks on damage) is the sim's existing point burst with `shape: circle` and `radius_m: 3`.

### 3.6 Traits

```json
{"id": "ember_hide", "kind": "bundle", "values": {
  "name": "Ember hide", "tags": ["trait"],
  "effects": [{"op": "damage", "damage_type": "explosive", "amount": 4, "when": "damaged",
    "target": {"select": "other"}, "cooldown_s": 3, "condition": {"has_tag": "contact"}}]}}

{"id": "cinder_faint", "kind": "bundle", "values": {
  "name": "Cinder faint", "tags": ["trait"],
  "effects": [{"op": "damage", "damage_type": "explosive", "amount": 10, "when": "casualty",
    "target": {"select": "enemies", "within": 4}}]}}
```

Trait damage uses the existing fixed-amount `damage` op on purpose: a trait is a flat effect, not a move. The `has_tag` condition is G-10.

### 3.7 Loadouts

A loadout is a handler's choice of four moves from a creature's `learnable` list, at most one of them a signature. It is sent to the squad at spawn (G-7):

```json
{"loadouts": {"handler_0": {"cindermole": ["burrow_strike", "shellguard", "ember_lance", "cinder_burst"]}}}
```

### 3.8 Package validation

- Every class default is filled before validation.
- Every element used exists in the type chart, and the chart is complete.
- `points` is -1 or a positive integer.
- A signature move has `wind_up_turns` of at least 1.
- A contact move has `range_m` of 2.5 or less.
- A `strike` op's move has `power` above zero.
- A `stage` op's stat is in the stage table's `stats`.
- Every `costs` key names an existing pool.
- A loadout has four moves from `learnable`, with at most one signature.

These checks run at package load, as the sim already validates bundles and abilities.

---

## 4. Engine mapping and gaps

File paths are under `src/sim/` unless stated.

### 4.1 Mapping

| Concept | Exists today | Where | Status |
|---|---|---|---|
| Creature as one-member squad | squad templates with members, abilities, innate bundles | `battle/battle_squad_profiles.gd` | Exists |
| Ability as bundle plus activation | `Abilities`, `BattleAbilities` | `battle/abilities.gd`, `battle_abilities.gd` | Exists |
| Ordering a move | `abilities` entries, validated | `battle/battle_orders.gd`, `Abilities.validate_use` | Exists |
| Costs | five SIMPL pools per ability | `battle/battle_rules.gd` `ab_costs`; `Abilities._pay` | Partial (five pools only) |
| Cooldown | `cooldown_s` | `Abilities._pay`, `can_use` | Exists (seconds) |
| Move points | `charges` | `Abilities.can_use`; schema `charges` min 1 | Partial (no zero, no reset) |
| Wind-up and interrupt | readying, `ready_s`, `lose_on` | `Abilities._begin`, `tick`, `lose` | Exists (Prowess hard-wired) |
| Duration | bundle duration | `Effects._expiry` | Exists |
| Circle area | point burst with radius and `affects` | `Abilities._burst` | Exists |
| Line, cone, ring, all, self | none | — | Gap G-1 |
| Single, self, squad, point targets | `TARGETING` | `battle/battle_rules.gd` | Exists |
| Damage from attack, defence, power, element | fixed-amount `damage` op | `battle/effects.gd` `run_effect`; `health.gd` `queue` | Gap G-2 |
| Defensive Profile | evasion, block, resistance, flat, percent, floor, temp HP, HP, absorption | `battle/damage_pipeline.gd` | Exists (reused) |
| Element types | four damage types in `data_schema.gd`; tags with `damage_type` | `sim/data/data_schema.gd`; `effects/effect_rules.gd` | Partial (no chart) |
| Accuracy | per-unit accumulator, threshold ONE | `battle/combat_system.gd` `_roll_hit` | Exists (reused) |
| Crit every N | `crit_every` on fire modes | `battle/combat_system.gd` | Exists for modes; moves need a counter |
| Seeded spread | none | `sim/core/sim_rng.gd` (generation only) | Gap G-6 (decision) |
| Stat modifiers | flat, increased, more, override, traced | `effects/stat_calc.gd`, `stat_modifier.gd` | Exists |
| Stat stages | none | — | Gap G-3 |
| Stat reads | `Stats.squad`, `Stats.unit` | `battle/stats.gd` | Exists (slow path, §4.3) |
| Aura (stat) | `modify` `while` with `within` | `battle/effect_system.gd` `_rebuild` | Exists |
| Aura (bundle) | `apply_bundle` is instant only | `battle/effects.gd` | Gap G-9 |
| Hooks: hit, damaged, kill, casualty | yes | `battle/effects.gd` `on_event` | Exists |
| Hook condition on a tag | pool band, moving, firing, hp, keyword, features | `battle/effects.gd` `condition_holds` | Gap G-10 |
| Energy (per handler) | none (pools are per squad) | `battle/battle_squads.gd` | Gap G-4 |
| Momentum (per creature) | five fixed pools | `data_schema.gd` `SIMPL`; `battle_squads.gd` | Gap G-5 |
| Contact moves and approach | none | `battle/combat_system.gd` `in_reach`; `firing_positions.gd` | Gap G-8 |
| Engagement | engaged target; ambush and intercept floats | `battle/combat_system.gd` `_engage` | Partial (no penalty) |
| Fizzle at fire time | range checked at order only | `battle/abilities.gd` `_fire` | Gap G-11 |
| Loadouts | template ability list only | `battle/abilities.gd` `spawn_for` | Gap G-7 |
| Move-choice AI | none; utility AI picks no abilities | `src/api/utility_battle.gd` | Gap G-13 |
| Workshop arena package | `core` and `rules-fixture` only | `src/api/workshop/workshop_scenario.gd` | Gap G-14 |
| Turn length | `ticks_per_turn` (default 100) | `battle/battle_rules.gd` | Exists (arena: the match's choice of the format's `turn_lengths`, 20/30/50, default 30; §1.1) |
| 1 m grid | specified | Rules Spec §2.14 | Specified |

### 4.2 The gaps

Each gap is one or more beads.

**G-1. Area shapes.** `Abilities._burst` tests circle distance and filters by `affects`. Add `ArenaShapes` (integer tests, §2.3) and have `_burst` call it for the move's shape. The circle path stays as it is.

**G-2. Strike op.** `Effects.run_effect` handles `damage`, `heal`, `pool_flow`, `apply_bundle` and `order`. Add `strike`: read the attacker's attack (`Stats.unit`, with stage), the defender's defence (with stage, base on a crit), the move's power and element, the chart, the spread and crit counters (new unit columns, one writer), then `Health.queue` the result. `EffectRules._compile_effect` must accept it. This is the largest single change.

**G-3. Stat stages.** Add five stage columns per creature, a `stage` op (clamped add), a turn-end decay pass after the combat system's timers, and a cached effective value per stat that is recomputed only when a stage, aura or status changes (§4.3). The stage percent is applied after increased and before more.

**G-4. Player-scoped pool.** Energy belongs to the handler. Add a per-player pool (in `BattleState.players` or a sibling table), a `pool_flow` target of "handler", a turn-start regeneration step, and a ledger source for players. Needed for energy.

**G-5. Pool registry.** Pools are fixed to five names (`data_schema.gd` `SIMPL`, `battle_squads.gd` `POOLS` and `CAPS`, `battle_rules.gd` `SYSTEMS` and the one-slot-per-system ability arrays). Make pools data, built from `pool` templates, with the five SIMPL pools as its first entries and unchanged in behaviour. This touches the save format, so it needs a migration (`SoaTable.restore` fills missing columns; see the sim review, `docs/reviews/2026-11-23 sim data-oriented review.md`). Needed for momentum and for ability costs in arena pools. Also make readying's pool configurable: `Abilities.tick` hard-wires Prowess.

A smaller spike is possible: use Legend as momentum and Stamina as energy. It is quick, but it borrows Simple War's meanings for arena numbers and still gives no per-player pool. Use it only as a throwaway test.

**G-6. Seeded spread and per-battle charges.** Spread needs the seed to set each creature's starting step once at setup, as `battle_setup.gd` already uses `SimRng` for deploy jitter (§10, item 1). Charges need to allow zero and reset per battle.

**G-7. Loadouts.** `Abilities.spawn_for` creates one row per template ability. Add a loadout argument; the default keeps today's behaviour for Simple War.

**G-8. Contact approach.** Squads close to firing positions with a standoff (`firing_positions.gd`, `keep_distance`, Rules Spec §2.15). Add a behaviour with standoff zero and a reach check at fire time.

**G-9. Aura that applies a bundle.** `apply_bundle` is instant. A `while` form, maintained each tick and removed when the target leaves range, gives "allies in range gain a status". Not needed for v1 if traits stay with modifiers.

**G-10. Tag conditions.** `condition_holds` cannot read a move's tags. Add `has_tag` on the hook's event source. The strike op should raise `hit` with the move's tags.

**G-11. Fizzle.** `Abilities._fire` applies the bundle if the target exists, with no fire-time range or sight check and no fizzle event. Add the check and an `ability_fizzled` event.

**G-12. Area aims.** The sim's targeting is `none`, `self`, `squad` and `point`. Arena aims (`ally`, `enemy`, `all_allies`, `all_enemies`) map onto these with an affects filter, and terrain targets need a per-cell timed field the engine does not have. Terrain is a later feature.

**G-13. Move-choice AI.** `UtilityBattle` scores attack, capture, fall-back and hold, picks no abilities, and scores in `float` with seeded fuzz. The arena needs its own integer controller (§5), through `BattleOrders.validate`. The arena can be played by hand before it exists.

**G-14. Workshop package.** `WorkshopScenario.PACKAGES` maps `rules-fixture` and `core`. Add `arena` once the package exists.

### 4.3 The stats path

The brief asks how the arena's modifier use bears on `src/sim/battle/stats.gd`, which bead sw-sepf plans to rewrite.

**The measurement.** `Stats.squad` and `Stats.unit` return the base value at once when no modifier exists, and otherwise do a dictionary lookup and an array copy (`_squad_mods`, `_unit_mods`). The sw-4sc0 bench (`src/tools/bench_stat_reads.gd`) ran 600 units a side in 75 squads of eight, with inspired on every squad and hardy on every unit, for 300 ticks. The stat-read share of tick time was 20.2 percent (corrected; 20.8 raw). A one-turn smoke run gave 21.7 percent. The no-modifier control ran at 55.6 ms a tick against 94.4 with modifiers. The review's rule (§5, decision 4) said rewrite above 10 percent, so sw-sepf follows. The brief's "about 22 percent" is the smoke-run figure. The three-repetition figure is about 20 percent, and that is the one to quote.

**How the arena bears on it.** A single arena battle is small. Three or four creatures a side, a few moves a turn, about 60 stat reads a turn, against 3,268 reads a tick in the benchmark. The arena's cost comes from three other places:

1. **Sweeps.** The harness runs thousands of battles per tuning pass. Every creature carries stages, auras and statuses, so each read is slower and the cost multiplies across the sweep.
2. **Forecasts.** The intent forecast runs the coming turn on a scratch copy (`intent_forecast.gd`, on a worker thread, with `Stats.warm`). Arena forecasts show a damage range for every planned move, which reads attack and defence again.
3. **Stages as modifiers.** If each stage were a modifier, every stage change would add or replace an entry that every later read has to scan.

**Recommendation.** Keep stages as integers (§2.7). Cache each creature's effective stats and recompute only on a change to a stage, an aura or a status. The damage step then reads the cache, so an arena read is a column lookup. The same dirty-flag shape would suit sw-sepf's rewrite for all stats. The arena does not need sw-sepf to land first, because the cache lives in the arena's stage code and can later move under the rewrite without changing the arena. The arena is a good first user of the rewrite: its stages are a new kind of read, and its small battles give a fast test.

One more path to watch: `damage_pipeline.gd` `_modded` reads `squad_mods` and `unit_mods` directly, outside `Stats`, and the benchmark did not time it. Arena armour that adds flat or percentage modifiers would take that path.

---

## 5. AI and autobattler behaviour

The arena has two deciders: a handler, by hand or by a controller profile. The controller is the same kind of object the sim uses for squads (`controller_profile`, `profile_controller.gd`).

**R-AI1.** The AI plans through the handler's path: it builds an order and passes it to `BattleOrders.validate`. It never writes state, so it can do only what a handler can do.

**R-AI2.** The AI sees only what its side sees (`seen_by`). It never reads an enemy's momentum, points, cooldowns or loadout. It can infer a move only from one it has seen used.

**R-AI3.** The AI scores in integers. Ties go to the lower move index, then the lower target ID. `UtilityBattle` scores in floats with seeded fuzz, which is acceptable for its own job but not for arena moves, which must replay to the same hash on every machine (G-13).

**Score.** For each creature, each candidate (move, target or point) gets one-turn score. There is no search.

    score = damage_value + kill_value + stage_value - cost_value - exposure_value

- `damage_value`: the expected damage of the move (the formula at spread 925, no crit), times accuracy, times `w_dmg` (default 1000).
- `kill_value`: if expected damage reaches the target's remaining hit points, add `w_kill` (default 600). A kill removes a threat for the turn, so it outweighs its damage.
- `stage_value`: 80 per stage given to the user, minus 80 per stage taken from an enemy, scaled by how many turns it will hold.
- `cost_value`: energy costs `w_energy` (default 40) per point when three or fewer energy are left, and 10 per point otherwise. Momentum costs 1 per 10 points. A move point costs `w_points` divided by points left (default 100), so the last point is dearest.
- `exposure_value`: the best expected damage an enemy could deal this creature next turn, times `w_exposure` (default 500 permille).

The AI takes the highest score for each creature in turn, then checks the plan's total energy with the handler's own validation. An overspent plan drops its lowest-scoring costed move until it fits.

**Profiles.** Weights are controller parameters, not script:

```json
{"id": "arena_cautious", "kind": "controller_profile", "values": {
  "process": "arena_utility",
  "params": {"w_dmg": 1000, "w_kill": 600, "w_energy": 40, "w_points": 100,
             "w_exposure": 500, "spread_for_score": 925}}}
```

Cautious, aggressive and greedy profiles differ only in weights, so `hx sim run` can compare them.

**What the AI does badly, on purpose.**

- It walks into a wind-up that a hit can break, because its exposure term is high only for a one-turn plan. A player can exploit this by hitting the caster.
- It does not plan two turns ahead. A stage followed by a strike is found only if the stage's value is high on its own.
- Its energy use is greedy per creature, in score order. That is the honest baseline the harness compares against.

---

## 6. Presentation and clarity

The sim already has the parts: forecasts, the inspection call, traces and events. The arena adds move cards, a shape preview and a damage trace. Everything shown comes from the Game API. The UI never computes a number (Rules Spec §2.13).

**Before commit:**

1. **Move card:** name, element chip, class, shape glyph with size, range, accuracy as a percent after stages, forecast damage range (lowest to highest, marked as a crit if the next hit is one), points left, cooldown, wind-up, and the one binding limit (R-K3).
2. **Area preview:** when a move and aim are chosen, the board draws the shape and highlights what it touches. The preview uses the resolution's own test, so it cannot disagree.
3. **Plan line:** energy after the plan (pending spend), each creature's momentum after the plan, and any refused move with its reason.
4. **Stage chips with decay:** "Defence +2, holds 1 more turn"; a stage raised this turn says "raised this turn".
5. **Wind-up:** "Locked: Ember Lance fires next turn at the marked line. Stops if struck."
6. **Engagement:** engaged pairs are linked on the board. A ranged card at an engaged enemy reads "Close: -20 percent accuracy".
7. **Momentum meter** with marks at 60 and 90. **Energy pips** with ghost pips for regeneration.

**After resolution:**

1. **Event line** per move, in fire order, built from the trace: "Burrow Strike hit Cindermole for 99 (Stone on Ember, x2.00; spread 900)". The full terms are in the trace.
2. **Damage trace** in the inspection window, one row per formula step with its source: incoming power, attack and defence with stages, type multiplier, same-element bonus, spread, crit, each pipeline step, and the result. This mirrors the stat trace (Rules Spec §2.13).
3. **Stage changes** as chip changes with their source.
4. **Interrupts and fizzles** named: "interrupted by damage" or "no target left".
5. **Decay** shown at each turn's end.

**Rules for clarity.**

- **P-1.** One binding limit per move card.
- **P-2.** Show what the sim computed. Never show an accumulator; the trace explains it in one line, and the card shows a percent.
- **P-3.** Colour is never the only signal. Element chips carry names, and strong and weak pairs show arrows.
- **P-4.** Rules text comes from data through the glossary and text generator (`effects/rules_text.gd`). Authors write flavour only.

---

## 7. Test scenarios

Workshop scenarios are files in `data/sim/workshop/`, run by `WorkshopRun` and gated by `tests/sim/test_workshop_scenarios.gd`. Arena scenarios use `package: "arena"` once G-14 lands. They start as `explore` and become `gate` after the data is frozen. Where a spread start matters, the test sets it explicitly.

**Formula**

- **W-F1 `arena_formula_basic`.** Neutral, attack and defence 100, spread start 1000. A basic move (35) at the target. The first attack misses (accumulator 0.95) and the second hits (1.90, minus 1.00). Target 120 to 85.
- **W-F2 `arena_element_strong`.** Ember standard move on Tide. 110 damage, hit points 120 to 10.
- **W-F3 `arena_element_weak`.** Ember standard move on Volt. 28 damage.
- **W-F4 `arena_same_element`.** Two Ember creatures; an Ember standard move. Element multiplier 1000, same-element 1250. 69 damage.
- **W-F5 `arena_stage_attack`.** Attacker at attack +2; standard move. 110 damage.
- **W-F6 `arena_stage_defence`.** Target at defence +2; standard move. 28 damage.
- **W-F7 `arena_crit_sixteenth`.** Target at defence +2. The 15th landed basic hit does 18 (17.5 rounds up). The 16th is a crit at base defence: 35 times 1.5 is 52.5, rounded to 53.
- **W-F8 `arena_spread_cycle`.** Spread starts at 850; accuracy set to 1000 so every attack hits (misses do not advance spread). Four basic hits do 30, 32, 33 and 35.
- **W-F9 `arena_immune`.** Immune element: 0 damage, no momentum.
- **W-F10 `arena_determinism`.** Same seed, same state hash after every turn. A different seed changes only the spread starts, so hashes first differ on the first landed hit.

**Stages**

- **W-S1 `arena_stage_cap`.** Attack +5 gains +2: result +6.
- **W-S2 `arena_stage_decay`.** Attack +3, no change: +2, then +1, then 0 over three turns.
- **W-S3 `arena_stage_raised_holds`.** Raised to +3 this turn: still +3 at turn end; then +2.
- **W-S4 `arena_stage_clears`.** A battle ends at +4; a rerun starts at 0.

**Areas**

- **W-A1 `arena_area_line`.** User at (0, 0), aim +x, line 6 by 1. Hits (2, 0) and (5, 0); misses (2, 1.2) (width), (7, 0) (length), and (0, 0.3) (projection zero, not ahead).
- **W-A2 `arena_area_cone`.** 90-degree cone, radius 5, aim +x. Hits (3, 3) on the exact edge and (2, 0). Misses (3, 3.1), just outside, and (-2, 0), behind.
- **W-A3 `arena_area_ring`.** Ring 2 to 4 around the aim. Misses the centre and exactly 2 (inner limit exclusive). Hits 3, and exactly 4.
- **W-A4 `arena_area_circle_moved`.** Heavy circle with a one-turn wind-up. A target walking in is hit (R-T1); one walking out is not.
- **W-A5 `arena_all_allies`.** An all-allies support applies a stage to each of three allies and none of two enemies. Three changes.

**Timing**

- **W-T1 `arena_wind_up_interrupt`.** Heavy move; the caster is struck before it fires. Energy 3 is spent, nothing fires, `ability_interrupted` is raised, no refund.
- **W-T2 `arena_wind_up_fires`.** Same, undisturbed. Fires at turn end; points go to one.
- **W-T3 `arena_signature_lost`.** Signature move; the caster walks out of the line. Lost, costs spent.
- **W-T4 `arena_cooldown`.** Two-turn cooldown. Ordered on turns 1 and 2 (second refused: "cooling down"), accepted on turn 3.

**Resources**

- **W-P1 `arena_points_run_out`.** Standard move with two points, ordered on three turns. The third is refused.
- **W-P2 `arena_points_no_regen`.** Two points, one used, five turns pass: one point left.
- **W-E1 `arena_energy_cycle`.** Start 6. Three standard moves on turn 1 leave 0. Turn 2 starts at 3, turn 3 at 6, turn 4 at 9, turn 5 at 10 (cap).
- **W-E2 `arena_energy_overspend`.** Four standard moves on 6 energy: the whole plan is refused, nothing executes.
- **W-M1 `arena_momentum_build`.** Three landed hits: +30. An idle turn: -5.
- **W-M2 `arena_momentum_gate`.** Momentum 59: Ember Lance refused ("has 59"). At 60 it is accepted and leaves 0 plus any gain that turn.
- **W-M3 `arena_momentum_ledger`.** Every change is in the ledger with its source; the ledger sum equals the meter.

**Contact and engagement**

- **W-C1 `arena_contact_reach`.** Burrow Strike at a target 4 metres away: accepted, the creature closes, the move fires at turn end. At 12 metres: refused, "out of reach".
- **W-C2 `arena_close_quarters`.** Engaged creature, ranged standard move at its engaged enemy: accuracy 850 times 800 over 1000, which is 680. The accumulator reaches 0.68 (miss), then 1.36 (hit).
- **W-C3 `arena_contact_retaliation`.** A creature with `ember_hide` is struck by a contact move: attacker takes 4. A ranged strike does not trigger it (needs G-10).

**Traits and auras**

- **W-R1 `arena_aura_defence`.** Aura gives allies within 3 metres +20 percent defence. One ally at 2 metres gains it; one at 4 metres does not; moving the second to 2 metres gives it on the next tick.
- **W-R2 `arena_faint_trait`.** A creature with `cinder_faint` dies. An enemy at 3 metres takes 10; one at 5 metres takes nothing.

**AI**

- **W-AI1 `arena_ai_finisher`.** A creature with a kill in reach picks the kill (600) over a stage (80).
- **W-AI2 `arena_ai_energy`.** Two creatures on 6 energy: the one with a kill takes its standard move (600 outweighs 2 times 40); the other, with no kill in reach, takes a basic move.
- **W-AI3 `arena_ai_legal`.** Over 200 seeds, every AI order passes `BattleOrders.validate`. Zero rejections.

**Sweeps (tuning, not gates; `hx sim run`, read with `hx sim report`)**

- `arena_mirror`: identical creatures, 200 seeds. Side win rate within 45 to 55 percent. A wider gap means a bug.
- `arena_elements`: every element pair, 100 seeds. Strong pairs win at least 60 percent; weak pairs at most 40.
- `arena_profile_cmp`: cautious against aggressive, 300 seeds. Neither wins over 65 percent.
- `arena_stall`: 200 seeds. 95 percent of battles end within 20 turns; battles reaching 40 are reported as stalls.
- `arena_pick_rate`: no single move chosen by an AI creature more than 60 percent of the time across a loadout.

**Determinism.** Each arena run records a state hash per turn, and the same file and seed must give the same hashes on every machine (`data/sim/workshop/README.md`). Each battle also saves and replays through `ReplayRecorder` and `replay_auditor.gd` with identical hashes.

---

## 8. Main-track payoff

The arena is a test bed. Its value to Simple War is the framework it proves.

1. **Area shapes (G-1).** Point bursts (artillery) gain a direction. Lines, cones and rings suit flamers, ballistic lanes and shock charges. The integer tests are reusable.
2. **Strike op (G-2).** Unit special attacks can scale with attack and defence through one traced formula, on the same Defensive Profile, instead of fixed-amount bundles.
3. **Stat stages (G-3).** Officers want short buffs that fade. A stage gives that without a bundle per buff and without a modifier that never expires. Cap and decay are data.
4. **Pool registry (G-5).** The Pressure Lab (`hx sim lab`) can sweep new pools, such as command points, while the five SIMPL pools keep their names and behaviour.
5. **Player-scoped pool (G-4).** Handlers and commanders are players. A per-player budget has a natural home, with a ledger entry per source.
6. **Readying with a configurable pool.** Simple War's readying (Rules Spec §2.13) gains the option of any pool, not only Prowess.
7. **Harness sweeps.** The arena's balance checks prove the sweep and report on a second game before the main track depends on them.

Do not take the arena's chart, energy and momentum numbers, or its creatures, into Simple War. Simple War keeps its four damage types and five SIMPL pools unless the owner decides otherwise.

---

## 9. Build order

Ten steps. Each is small, separately testable, and about one bead. Steps 1 to 4 do not change Simple War's behaviour. Steps 5 to 7 touch shared sim code, so they carry the determinism and save-format checks.

1. **Pure formula and geometry.** Add `src/sim/arena/` with `arena_formula.gd` (§2.8 on plain integers) and `arena_shapes.gd` (§2.3). Golden tests for every worked example and every boundary in §7. No engine change.
2. **Arena data kinds and package.** Add `type_chart`, `pool` and `stage_table` to the schema, the loaders and the validators (§3.1 to §3.3, §3.8), and the `data/packages/arena/` manifest. Load-time tests reject an incomplete chart, a wrong stage array and an unknown pool.
3. **Strike op.** Add `strike` to `EffectRules._compile_effect` and `Effects.run_effect` (G-2), using the step-1 formula, the attacker's stats, the spread and crit counters (new unit columns), and `Health.queue`. Tests W-F1 to W-F4, W-F8 and W-F9.
4. **Shapes in the burst.** Extend `Abilities._burst` (G-1) to read `area.shape`, with the circle unchanged. Tests W-A1 to W-A3, plus the existing circle tests unchanged.
5. **Stat stages.** Add stage columns, the `stage` op, the turn-end decay and the cached effective read (G-3, §4.3). Tests W-S1 to W-S4, W-F5 and W-F6, and `tests/sim/test_stats_timing.gd`. Build on sw-sepf if it has landed; otherwise keep the cache inside the arena's stage code.
6. **Points and loadouts.** Allow zero charges, reset them per battle, add the loadout argument with the default preserved (G-6, G-7), and add the fizzle check (G-11). Tests W-P1, W-P2, W-T4, and a regression that a Simple War ability spawns as before.
7. **Pool registry and handler energy.** Replace the fixed five-pool names with the registry, keeping the five SIMPL pools as its first entries; add the handler's energy with turn-start regeneration (G-4, G-5); make readying's pool configurable. The registry must reproduce every existing battle hash exactly. Tests W-E1, W-E2 and W-M1 to W-M3, and the full sim suite unchanged.
8. **Contact and tag conditions.** Add the contact approach (G-8), the close-quarters penalty (R-E2), the `hit` event with tags, and `has_tag` (G-10). Tests W-C1 to W-C3 and W-R2.
9. **Arena controller.** Add `arena_utility` (G-13): integer scoring (§5), plan trimming and profile weights, through `BattleOrders.validate`. Tests W-AI1 to W-AI3, then one full harness battle.
10. **Presentation, tuning and first balance pass.** Build the move cards, shape preview, meters, stage chips and damage trace (§6) from Game API values only. Add the aura, all-allies and remaining scenarios (W-A5, W-R1), run the §7 sweeps, and adjust §2.10 and §2.8 numbers by data edits only.

Steps 1 to 4 can run in parallel with step 5's design. Step 7 waits until steps 5 and 6 are merged, because both change the unit and squad tables.

---

## 10. Open decisions for the owner

Each choice below is not settled by the GDD or the sim review. Each has a recommendation.

1. **Spread from the seed (R-D1, G-6).** Recommended: the seed sets each creature's starting step once, and nothing is drawn during play. The alternative, seeded per-hit draws, would change E1Q6 ("no chance") and R2Q6 ("no hidden randomness").
2. **Momentum scope (§2.10).** Recommended: per creature, because it rewards the creature that lands hits. Alternative: per handler.
3. **Energy scope (§2.10).** Recommended: per handler and shared. It is the only resource that pulls creatures against each other, and it needs a player-scoped pool (G-4).
4. **Stages are not modifiers (§2.7).** Recommended: integer stages with decay and a cached effective value. It is cheaper and fits §4.3.
5. **Type chart (§3.1).** Recommended: the five-element pentagon as a starter, then ten elements. Directions are content and can be reversed without code.
6. **Resistances on arena creatures (§2.8).** Recommended: zero, because the chart replaces them. Alternative: keep resistances and drop the chart's multiplier.
7. **Floats in the arena AI (§5).** Recommended: integers only, for replay safety. The utility AI keeps its floats.
8. **Turn length (§1.1).** Recommended: three seconds (30 ticks), against the sim's default of ten seconds.
9. **Learnable set (§2.1, §3.4).** Recommended: twelve learnable moves, four chosen per battle. A fixed four is simpler but removes the choice the brief asks for.
10. **Contact reach (§2.6).** Recommended: 2.5 metres between centres, equal to engagement distance, so an engaged pair can always reach each other. Alternative: 2 metres, which leaves a gap where pairs are engaged but cannot strike.

Nothing in this file has been built, committed or published. The owner can answer these in `docs/owner-answers.md`, as the sim review's decisions were answered.
