# 07 Simulated projectiles: options

Status: **decided and built for the arena** (sw-l1su.65, sw-l1su.67). The owner chose **option C with spread pattern S1** on 2026-12-09. The options are kept below for the record; §7.7 says what was built.

## 7.1 Where we are

Fire is abstract today (`CombatSystem._fire_squad`):

- **The hit:** each shot adds `accuracy × proficiency` (× Instinct efficacy when firing on the move) to a per-unit accumulator. The shot hits when the accumulator passes 1 (GDD 02 §2.6, R2Q6 "no dice").
- **The damage:** a hit is queued on the victim at once and lands that tick. Distance, target movement and flight time play no part.
- **Projectiles are only drawn:** `BattleFx` draws them after the fact, timed backwards from the recorded hit.

The aim is to make projectiles real objects in the sim:

- **Accuracy becomes a spread map:** where shots can land, instead of a hit-or-miss window.
- **The hit chance comes from the geometry:** for a bullet, aim, accuracy and range make most of it. For something slow, the target's movement and the shooter's Instinct (leading the target) matter more.
- **Later:** complex behaviours (interception, reflection, cover by bodies) can build on this. They are not part of this first step.

## 7.2 The common core (every option shares it)

### Projectile data

Each fire mode gains these fields:

| Field | Meaning |
|---|---|
| `speed_mps` | Flight speed. 0 means it arrives in the tick it is fired. |
| `arc` | `direct` (flies along the line, can hit what is in the way) or `lobbed` (flies over, lands at the aim point) |
| `spread_mrad` | Optional. Overrides the dispersion derived from accuracy. |

Each creature or unit has a hit circle: its `body_m` (it is already compiled as `ut_body`).

### Shots and their aim point

A shot is fired at an **aim point**, which is where the shooter expects the target to be when the projectile arrives:

- **Optimal aim:** the exact lead. Solve for the intercept with the target's current velocity.
- **Judged aim** (sw-l1su.62 folds in here): the same calculation on what the shooter believes. Instinct misreads the distance (the error the arena already computes), so a slow projectile lands short or long. Precision also misjudges the target's speed and heading, so the lead is off.
  - **Fast projectiles:** a bullet's flight time is about 0.1 s, so a bad lead barely matters.
  - **Slow projectiles:** a 3 s lob at a target running 5 m/s misses by metres if the lead is wrong.

### The spread map

The landing point is the aim point plus an offset from the spread map, an ellipse in the shooter's frame:

- **Across the line of fire:** σ = distance × angular dispersion. Angular dispersion comes from the mode's accuracy.
- **Along the line of fire:** for lobbed modes, an extra range dispersion. Instinct widens it.
- **Firing on the move:** widens both axes by the inverse of Instinct efficacy, which replaces today's accuracy multiplier.
- **Proficiency** (and Prowess, if we want it) narrows both.

### Calibration

To keep current balance, accuracy keeps its meaning at the weapon's full range: it is the chance to hit a standing, standard-size target (body 0.5 m) at max range. For a circular normal spread, the chance to land within R of the centre is 1 − exp(−R² / 2σ²), so:

σ = R / √(−2 ln(1 − accuracy))

For example, accuracy 0.9 at 24 m gives σ = 0.23 m, about 9.7 mrad. Closer in the same weapon hits more often. A bigger target is easier to hit.

### Impact

- **A hit:** the projectile reaches a hit circle (how depends on the option below). The damage goes through the existing pipeline (`Health.queue`, then the DamagePipeline: evasion, block, resistances), on the impact tick.
- **Area modes** (`aoe`): they hurt everything within the radius of the landing point, so a miss can still splash.
- **Evasion:** it takes its percent off each hit's damage, cover included (owner, 2026-12-31). A later step can make dodging physical, so that it moves the body instead.

### In the sim

- **The new system:** a `ProjectileSystem` runs after `CombatSystem` and before `HealthSystem`.
- **State:** projectiles live in `BattleState` as packed columns (owner, mode, position, velocity, impact tick, aim point, damage). They are snapshotted, restored and hashed like every other column.
- **Determinism:** all of it is fixed-point.

### Rollout

The ruleset gains a switch, `fire.resolution: "accumulator" | "projectile"`:

- **The arena** (`arena_rules`) switches first.
- **The main game:** its sim baseline, the frozen rules fixture and the ~970 sim tests stay on the accumulator until the projectile model is measured there (era bump, BASELINE.md).

## 7.3 How a shot resolves (choose one)

### Option A: impact point

- **How it works:** at fire time it computes the landing point (aim + spread offset) and the impact tick (distance / speed). At the impact tick it hits the first hit circle that contains the landing point, measured against where units are then. Nothing is checked in between, apart from line of sight at fire time.
- **Pros:**
  - Cheapest: one check per shot, at impact.
  - Simple to explain and to show (a landing marker with a countdown).
  - Slow shots are dodged by being elsewhere when they land.
- **Cons:**
  - A direct shot passes through bodies and walls in its path.
  - No interception, cover by bodies or friendly fire along the line.
  - Future "complex behaviours" need a rewrite.

### Option B: swept projectiles

- **How it works:** every projectile moves each tick and its path segment is tested against hit circles and blocking terrain. The first contact takes the hit: the first body the path enters, not the first whose centre it passes (fixed in sw-ln92.14; `fire.hit_order: "centre"` plays the old order, to compare). A fast projectile crosses its whole path in its first tick, so bullets need no special case.
- **Pros:**
  - The most faithful model: bodies block shots, a unit in the line takes the hit (friendly fire possible), and walls stop shots.
  - Natural hooks for later interception, reflection and shields.
- **Cons:**
  - Cost scales as projectiles × nearby units per tick. That is trivial in the arena (≤ 12 creatures) but needs a spatial grid for the main game (208 units, many shots).
  - Lobbed fire would wrongly collide with units it should fly over.

### Option C: swept direct fire, impact-point lobbed fire (recommended)

- **How it works:** direct modes are swept as in B. Lobbed modes (mortars, boulders, artillery) fly over and resolve at the landing point as in A, then splash their `aoe`.
- **Why:** it matches the physics. An arc flies over bodies, a flat shot does not. The cost is B's only for direct fire, and in the main game most direct fire is fast and short-lived, so few projectiles are in flight at once.
- **Pros:** B's faithfulness where it matters, A's simplicity for arcs, and both supported later.
- **Cons:** it has the most code (two resolution paths). It is still modest: about 400 lines plus tests.

### Option D: keep the accumulator, add a delay (the baseline, not recommended)

- **How it works:** the hit is decided at fire time by the accumulator as now, and the damage lands after the flight time unless the target moved more than its body size meanwhile.
- **Pros:** the smallest change; it keeps every current number.
- **Cons:**
  - It is not projectile simulation: accuracy stays a window, and aim and lead mean nothing.
  - It does not meet the goal, so it is listed only for comparison.

## 7.4 How the spread is sampled (choose one)

The GDD's pillar (01, 02 R2Q6) is **no hidden randomness**: accumulators replace dice.

### S1: a deterministic spread pattern (recommended)

- **How it works:** each unit walks a low-discrepancy sequence (R2 or Halton) mapped through the normal distribution's inverse CDF onto its spread ellipse. Shot n of a unit always lands at pattern point n.
- **Pros:**
  - Over a few shots the landings fill the ellipse evenly. No streaks, no lucky runs.
  - It is exact and deterministic, and keeps the accumulator spirit.
  - It is transparent: the UI can draw the pattern and the next point.

### S2: seeded dice

- **How it works:** a hash of the seed, tick and unit picks the offset.
- **Pros:** it is the most "natural" scatter.
- **Cons:** it brings streaks. It contradicts the GDD pillar unless we amend it and show the roll.

### S3: geometric probability fed to the accumulator

- **How it works:** compute the chance that the spread ellipse covers the target at its predicted position, and add that chance to today's accumulator. Projectiles still fly for timing and dodging.
- **Pros:** the smallest balance shift.
- **Cons:** the shot does not really land where its pattern says. A shot "hits" a target that moved away unless we check again at impact. That makes it a half-measure.

## 7.5 Recommendation and order of work

1. **The model:** C with S1, behind `fire.resolution`, with arena_rules on `projectile`. Add `speed_mps` and `arc` to the arena's weapon modes:

   | Weapons | speed_mps | arc |
   |---|---|---|
   | Bites and claws | 0 | direct |
   | Bolts | 60–90 | direct |
   | Spit and globs | 20–30 | direct |
   | Boulders and lobs | 12–18 | lobbed |

2. **Aim:** the lead (optimal), with the judged lead from Instinct and Precision (sw-l1su.62).
3. **Visuals:** BattleFx draws the real projectiles from the recorded flight (no more reverse timing), plus the spread ellipse and the landing marker for lobbed shots (sw-l1su.67).
4. **Measure:** arena kill times before and after, and hit rate against distance and target speed per weapon class. Write up the curves.
5. **The main game:** later, its own bead, with its own baseline measurement.

## 7.6 What the hit chance looks like (C + S1, calibrated)

These are rough estimates for one creature (body 0.5 m) to illustrate the model, not measurements:

| Weapon (accuracy, range) | Target | 30% of range | Full range |
|---|---|---|---|
| Bolt (0.9, 24 m, 80 m/s) | standing | ~100% | 90% |
| Bolt | running 6 m/s across, good lead | ~99% | 88% |
| Bolt | running across, lead 20% off | ~98% | ~85% |
| Glob (0.8, 14 m, 25 m/s) | running across, good lead | ~95% | ~75% |
| Glob | running across, lead 20% off | ~70% | ~40% |
| Boulder (0.75, 24 m, 15 m/s, lobbed, aoe 2 m) | standing | ~100% | ~95% (with splash) |
| Boulder | running 6 m/s, lead 20% off | ~45% | ~10% direct, splash often |

The pattern is the one asked for:

- **Fast shots:** the hit chance is mostly aim, accuracy and range.
- **Slow shots:** the target's movement and the shooter's Instinct dominate. A Dodge or Dash maneuver timed against a slow projectile will make it miss for real.

## 7.7 What was built (sw-l1su.65, sw-l1su.67)

- **The switch:** `fire.resolution: "projectile"` in `arena_rules`. Core followed with sw-ln92.15: every ruleset now simulates its shots, and only frozen test fixtures use the accumulator.
- **Weapon modes:** they gain `speed_mps`, `arc` and `spread_mrad`. The arena weapons:

  | Weapon | Speed | Arc |
  |---|---|---|
  | Fangs, rend | 0 (instant) | direct |
  | Spines | 45 m/s | direct |
  | Barrage | 60 m/s | direct |
  | Lob | 16 m/s | lobbed, 2 m burst |

- **The sim:** `ProjectileSystem` runs between fire and health. It does the lead (three refinements from last tick's movement), the 64-point spread pattern (a fixed table, no float transcendentals in the sim), swept direct fire against foes' bodies (half `body_m`), walls by line of sight, and lobbed landings with bursts. Crits count landed hits. Allies are never hit.
- **State:** `BattleState.shots`, `aim_n` and `prev_pos` are snapshotted and hashed only when used. A snapshot taken mid-flight plays on identically (`tests/sim/test_projectiles.gd`).
- **Presentation:**
  - `flight_trace` goes to the playback as `flights`, and BattleFx draws them on their real ticks:
    - bolts;
    - lobs as an arc with a ground shadow and a landing ring that fills as they fall;
    - instant strikes as slash marks;
    - area bursts as rings.
  - Ability uses (`ability_used`) are drawn too: point bursts ring out to their radius, and targeted or self abilities show a link and a ring, green on the user's side and red on a foe.
  - Mock: `Game Design Document/Mocks/arena_fx.png`.
- **Not yet:**
  - Instinct and Precision misjudging the lead (sw-l1su.62).
  - Dodging that moves the body instead of cutting its damage.
  - Interception and reflection.
  - The main game.
