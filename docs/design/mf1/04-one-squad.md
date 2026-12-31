# MF1: one squad moves

Results and proposals from prompt 4 (sw-ln92.3), 2026-12-31. The rules are GDD 02 §2.16. Everything here plays only with `movement.model: "momentum"`.

## 1. Size and spacing: 1 m bodies, 1 m between them

The owner's decision (MF1Q14), in place of 2 m bodies 4 m apart, which I had proposed.

![Three squads with 2 m and with 1 m bodies](04-spacing.svg)

Every core squad already stands 2 or 3 m apart, so nobody's place moves: the bodies shrink and the gaps open.

| 10 battles of 6 squads | 2 m bodies, 4 m apart | 1 m bodies, 2 m apart |
|---|---|---|
| Whole battle, ms per tick (budget 30) | 35.2 | **27.0** |
| Rifle squad's line, outer edge to outer edge | 30 m | 15 m |

### Was it only data?

Yes for the size: one line in the core ruleset did it, and 11 of 13 scenarios passed at once. The other two expected doors to refuse squads that now fit. The test turned up four things:

1. **No package stated the size.** The 2 m lived as a fallback in `motion_rules.gd`. All the model's numbers are now in the ruleset, and leaving one out is an error that names it.
2. **Five lengths were fixed in the code** (when to shuffle, trade places, creep, and how far short of the coherency radius the front stops). They are data now, with the same values.
3. **Mirrored starts did not always mirror, at any size.** Who counted as "in the way" depended on the map's corner when two units were, and a unit exactly on the edge of two cells read a different cell on each side. The old test used one door and one size. It now covers five sizes and two doors.
4. **A squad's own `spacing` is a minimum.** Bodies under 1 m would still stand 2 m apart until the squads' data changes.

From 0.5 to 3 m bodies, nobody overlaps, loses coherency or gets stuck. 20 units take 35, 38, 47 and 69 s through the comb with bodies of 0.5, 1, 2 and 3 m.

## 2. Footprint shape: a square that does not turn

Measured with the earlier 2 m bodies, 4 m apart. Same scenarios and bench with four shapes. Times are seconds to arrive.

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
- **Chosen: the square lined up with the map.** It lines up with walls and with the 1 m cells, and the picture in the workshop is exactly what the sim tests. A mod can still choose a circle (`footprint_shape`).

## 3. What each size fits through

With 1 m bodies, a squad in a deep formation needs a door this wide. Below it, the squad takes a way around, or stops at the wall and shows the blocked sign.

| Units | 1, 2, 5 | 10 | 20 | 50 |
|---|---|---|---|---|
| Door, m | 1 | 2 | 4 | 5 |

The map is made of 1 m cells, so no opening is too narrow for one 1 m body. The refusals for 1, 2 and 5 units are tested with 2 m bodies, set in the scenario's data (`..._big`).

## 4. How the scenarios were judged

Bounds came from the ideal walking time, not from the first results:

- **Arrival:** at most 1.4 times the ideal time up to 10 units, 1.9 times for 20 and 2.6 times for 50.
- **Standing still:** at most 3 s per unit on average.
- **Out of coherency, overlapping, over its own top speed:** 0.

All 13 `mf1_walk_*`, `mf1_door_*` and `mf1_arena_walk_momentum` scenarios pass. The bounds are my reading of "looks right"; the owner has not confirmed them.

## 5. Open points

- **Movement and Combat are a little over their budgets**; the totals fit: see `03-cost-baseline.md` §6.
- **Firing positions reshuffle.** In a long firefight, units keep picking new firing positions, so most of the squad is walking most of the time. Prompts 5 to 8 rework this.
- **The game has no buttons for Stop or for chaining orders.** The orders work through the API, for AI controllers and in the workshop.
