# Round MF1: aim that moves (sw-ln92.6)

Rules: GDD 02 §2.16 (The three aims, Aiming, Trigger control). Off by default: `fire.aim_model: "persistent"` turns it on, for squads and creatures alike.

## 1. How it works

- **Three aims** (the `aims` layer):
  - **Green, omniscient:** the shot that would hit: the intercept the game already worked out.
  - **Purple, speculative:** where the unit believes the target is and will be. Only Instinct, Prowess and the target's movement and distance move it.
  - **Yellow, effective:** where the shot goes. The unit carries this error from tick to tick (and one in range for lobbed fire).
- **Pools count in points** against an ordinary squad's 52 of 100, not by their share of the squad's own Neutral.
- **What pushes the error away:** recoil, walking, turning the weapon, and the target changing course. Every term is capped, per unit and per weapon.
- **What brings it back:** corrections, a few a second. Two numbers describe them: how often one heads for true (`truth_pct`, an accumulator, no dice) and how close it lands (`close_pct`). Instinct drives the first, Prowess the second.
- **Trigger control:** a unit fires while it believes its aim is good enough, lets go when it isn't, and waits for the weapon to settle. After `patience_s` it fires anyway. A burst always finishes. Full auto goes on until the unit sees that its target is down (`recognise_s`).
- **Long flights** lead by the target's usual course over the last `course_s`, not by its last step. See §4.
- **Shared by a squad:** the pool skills, once per tick. Everything else is the unit's own.

Code: `aim_rules.gd` (numbers), `aim.gd` (what a unit knows and believes), `aim_system.gd` (error and corrections), `aim_fire.gd` (trigger). Numbers: `fire.aim` in the ruleset, `handling` on weapons and units.

## 2. The three characters

Scenario `mf1_aim_characters`; `hx godot run res://src/tools/look_aim.gd -- --shots 8` prints the numbers.

![The three in the workshop](shots/aim-characters.png)

All over 120 s. The brute carries the line trooper's machine gun, with Stamina 80 of 160; the elite is the snap-shooter with Instinct and Prowess 80 of 160.

| | Shots | Within 0.5 m of true | Middle of the group | Spread |
|---|---|---|---|---|
| Line trooper, machine gun | 600 | 27% | 1.8 mrad | 43.4 mrad |
| Snap-shooter (60 s) | 77 | 28%, about every third | 52.9 mrad | 36.8 mrad |
| Snap-shooter, elite (60 s) | 77 | 89% | 6.5 mrad | 9.9 mrad |
| Brute, same machine gun | 600 | 5% | -72.7 mrad | 21.7 mrad |

The two axes make them all; no third one was needed. The brute's group is half as wide as the line trooper's, not a quarter as with its old, more accurate gun.

**Pools over those 120 s** (the `pools` layer; the game's own governor, GDD 02 §2.8, nothing pinned):

| | Stamina | Morale | Instinct, Prowess |
|---|---|---|---|
| Line trooper | 52, held at 50 to 52 | 52 down to 12: Broken after about 95 s | 52 until then, 47 after |
| Brute, 80 of 160 | 80, held at 78 to 80 | 52 down to 37 | 52 throughout |

Morale pays back what recoil takes within a second, so Stamina hardly drops and its fatigue hardly shows. Morale takes from Instinct and Prowess only once it is Broken, and then wins enough back to recover. So a bigger Stamina pool saves the brute's Morale, but it makes no measurable difference to where it hits: 5% and 21.9 mrad with ordinary Stamina (`brute_ordinary_stamina`).

## 3. The relations

Grids `mf1_aim_weapons` (240 cells) and `mf1_aim_own_moves` (120). The weapons are in the workshop-only package `data/sim/packages/firing_range`.

| Relation | Result |
|---|---|
| Better pools hit at least as often | Holds, except two near-ties on weaving targets: slow bolt at 20 m (31%, 27%, 39% at pools 10, 52, 95) and lobber at 40 m (4%, 21%, 18%). Each dip is one or two hits. |
| Handling hardly touches slow careful fire | Three times the carbine's recoil costs under 15% of its hits against none at all; the machine gun's normal recoil costs it over 25%. |
| Weaving targets are hit less by slow projectiles | Slow bolt at 40 m, pools 52: 77% still, 24% weaving. |
| A tripod costs less Stamina | At pools 10, still, the squad ends on 34 to 35 without it and on 51.4 with it. |
| Nothing runs away | No failed cell at pools 10 or 95; the caps hold. |

The vehicle gun fires only 12 shots when its own vehicle crosses: its 120 degree arc faces the way it drives.

## 4. A rule added along the way

Leading a zigzagging target by its latest step made good shooters hit less than bad ones with slow projectiles: they followed every turn exactly, and it had turned again before the shot arrived. A long flight now leads by the usual course (`course_s`, 2 s), and trusts the latest step by half at a flight of `course_trust_s` (0.3 s). It applies to every weapon and target.

## 5. Cost

Working case (10 battles of 6 squads, momentum and solid bodies), serial ms per tick:

| | Before | Aim off | Aim on | Budget |
|---|---|---|---|---|
| Combat, with aim | 9.3 | 9.4 | **9.5 to 9.8** | 9.0 |
| Projectiles | 2.2 | 2.3 | 2.2 | 3.0 |
| **Total, serial** | 29.7 | 30.2 | **31.5 to 31.9** | 30 |
| **Total, 4 threads** | 13.1 | 13.7 | 13.8 to 14.5 | 15 |
| Forecast of one battle's turn, ms | 452 | 459 | 446 to 459 | 400 |

- **Not within budget.** Combat is 5 to 9% over its row and the serial total 5 to 6% over. Combat and the forecast were already over before this work. Runs differ by up to 15%.
- It began at 13.1 ms for Combat with aim. Skipping units that are only cooling down, looking for a target every 0.2 s instead of every tick, and reading skills once per squad brought it down.
- Tried without gain: looking every 0.4 s, and asking for the line of fire only when a settled unit would fire.
- With aim off every battle plays as before: 0 of 22 differ (`state_hashes.gd`).

## 6. Known edges

- A confused squad acquires its target again every third volley, so it pays the acquiring error more often.
- A squad set to Stamina 10 is back near 52 after 10 s. That is the Morale governor paying the shortfall (`morale_pay`), on top of 1 point a second of drift.
