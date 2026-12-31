# MF1: one squad moves

Results and proposals from prompt 4 (sw-ln92.3), 2026-12-31. The rules are GDD 02 §2.16. Everything here plays only with `movement.model: "momentum"`.

## 1. Spacing: a proposal for the owner

A trooper's footprint is 2 x 2 m, and most core formations stand 2 m apart. That is shoulder to shoulder: nobody can pass and nobody can shoot through.

**Proposal:** at least 2 m of clear ground between soldiers, so about 4 m from centre to centre. The coherency radius grows to match: 6 m past the farthest place.

![Three squads now and with the proposed spacing](04-spacing.svg)

Width is from outer edge to outer edge.

| Squad | Units, shape | Spacing, m | Width, m | Coherency radius, m |
|---|---|---|---|---|
| `angel_choir` | 4, wedge | 3 → **4** | 11 → **14** | 12 → **17** |
| `angel_host` | 3, wedge | 3 → **4** | 8 → **10** | 8 → **12** |
| `assault_squad` | 5, wedge | 2 → **4** | 10 → **18** | 10 → **17** |
| `chi_operatives` | 6, line | 2 → **4** | 12 → **22** | 9 → **16** |
| `civilian_group` | 6, blob | 2 → **4** | 6 → **10** | 7 → **12** |
| `cr0_patrol` | 3, line | 3 → **4** | 8 → **10** | 7 → **10** |
| `engineer_team` | 4, line | 2 → **4** | 8 → **14** | 7 → **12** |
| `enlightened_vanguard` | 8, line | 2 → **4** | 16 → **30** | 11 → **20** |
| `heavy_weapons_team` | 4, blob | 2 → **4** | 4 → **6** | 6 → **10** |
| `hf_militia` | 10, line | 2 → **4** | 20 → **38** | 13 → **24** |
| `jeff_squad` | 3, blob | 2 → **4** | 4 → **6** | 6 → **10** |
| `marksman_team` | 2, line | 2 → **4** | 4 → **6** | 5 → **8** |
| `mortar_team` | 3, blob | 3 → **4** | 5 → **6** | 7 → **10** |
| `rifle_squad` | 8, line | 2 → **4** | 16 → **30** | 11 → **20** |
| `rocket_team` | 3, line | 2 → **4** | 6 → **10** | 6 → **10** |
| `scout_team` | 4, wedge | 3 → **4** | 11 → **14** | 12 → **17** |

One ruleset number, `movement.clear_ground_m`, does this for every formation, and no squad's own data has changed. A formation that already stands wider keeps its spacing.

What it costs: a rifle squad's line is 30 m wide instead of 16 m. In the bench, where squads start 16 m apart, neighbouring lines now interlock and the flanks start out of rifle range, so more units are walking at any moment. Maps and starting places may need more room before the switch-over.

Closing the gap to 0 m was slower, not faster: about 51 ms per tick against 42 to 45 ms at 2 m, measured before the later speed-ups. Units standing shoulder to shoulder keep getting in each other's way.

## 2. Footprint shape: a square that does not turn

Same scenarios and bench with four shapes. Times are seconds to arrive.

| | Square, 2 m | Turning square, 2 m | Circle, 2 m across | Circle with the square's area, 2.26 m |
|---|---|---|---|---|
| Comb, 5 / 20 units | 34.6 / 46.7 | 37.3 / 46.1 | 34.1 / 45.7 | 36.2 / 46.7 |
| Corridor, 5 / 20 units | 23.5 / 29.9 | 23.5 / 33.8 | 23.5 / 27.7 | 23.6 / 28.8 |
| 2 m door, 5 units | 27.8 | 30.3 | 26.5 | refused |
| 4 m door, 10 units | 26.1 | 30.3 | 25.5 | refused |
| 7 m door, 20 units | 26.3 | 31.9 | 27.1 | refused |
| Footprints overlapping, worst case (pair-seconds) | 0 | 25.3 | 0 | 0 |
| Bench, movement / whole battle (ms per tick, serial) | 13.6 / 34.2 | 16.5 / 36.3 | 15.0 / 33.9 | 13.2 / 30.6 |

- **Turning square: rejected.** It is slower everywhere it matters and costs the most. As built, a unit can also turn its corner into a neighbour, which breaks "units never overlap". Preventing that would mean refusing turns in a crowd.
- **Circle, 2 m:** as good as the square on time and cost. The differences are small, and each is a single run.
- **Circle, 2.26 m:** refused at doors that the others fit through. Its lower bench cost is partly a different battle, so it is not proof of cheaper code.
- **Chosen: the square lined up with the map.** It is the 2 x 2 m the owner asked for, it lines up with walls and with the 1 m cells, and the picture in the workshop is exactly what the sim tests. A mod can still choose a circle (`footprint_shape`).

## 3. What each size fits through

With the starting numbers, a trooper squad needs a door this wide. Below it, the squad takes a way around, or stops at the wall and shows the blocked sign.

| Units | 1, 2, 5 | 10 | 20 | 50 |
|---|---|---|---|---|
| Door, m | 2 | 4 | 7 | 9 |

## 4. How the scenarios were judged

Bounds came from the ideal walking time, not from the first results:

- **Arrival:** at most 1.4 times the ideal time up to 10 units, 1.9 times for 20 and 2.6 times for 50.
- **Standing still:** at most 3 s per unit on average.
- **Out of coherency, overlapping, over its own top speed:** 0.

All 13 `mf1_walk_*`, `mf1_door_*` and `mf1_arena_walk_momentum` scenarios pass. The bounds are my reading of "looks right"; the owner has not confirmed them.

## 5. Open points

- **Cost is over budget:** see `03-cost-baseline.md` §6.
- **Firing positions reshuffle.** In a long firefight, units keep picking new firing positions, so most of the squad is walking most of the time. Prompts 5 to 8 rework this.
- **The game has no buttons for Stop or for chaining orders.** The orders work through the API, for AI controllers and in the workshop.
