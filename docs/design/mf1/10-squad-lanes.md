# Round MF1: lanes inside a squad (sw-ln92.8)

Prompt 9. Behind `fire.squad_lanes`, off by default. It needs lane discipline and the momentum movement; choosing it in the workshop sets both. The rules are in GDD 02 §2.16, the numbers in the ruleset's `fire.arrange`.

![The same moment in fixed places (top) and arranged (bottom)](shots/squad-lanes-fixed-and-arranged.png)

## 1. What a squad does

1. **Arranges itself.** Once a second a squad with a foe in or near reach compares a few arrangements: as drawn, rows staggered sideways in two or three steps, or drawn up anew in one, two or three ranks. The score is the clear lanes, each worth `lane_m` metres, less the walking and a cost for changing. An arrangement that doesn't fit the ground or the coherency is out. A squad that will end in a given facing is scored where it will stand.
2. **Trades places.** Two units with different weapons or of different kinds swap when that puts the one that makes more of a lane where the lane is clear. One pair a look.
3. **Finds a better spot.** A unit at its firing position behind a squad-mate looks for one near by: its place in the arrangement first, then rings of 1, 2, 4 and 6 m. Blocking a mate costs as much as a lane is worth. This is the firing position search, with its turns by side.

On the way a lane is worth half. Nothing changes within 2 m of the destination, except on an attack, which has none. A squad keeps an arrangement, and a unit a spot, for 2 s; a unit that found nothing looks again after 4 s.

**Left alone:** squads told to hold, lone units, and units with no use for a lane (unarmed, lobbing, unable to fire as they walk while walking, foe outside the arc).

**Who goes first:** a lane is worth half for having one and half for the damage the unit keeps up over a magazine, times its proficiency with the weapon. So the machine gunner gets the clear place.

## 2. What the grid shows

`grids/mf1_squad_lanes`, one run a cell, fixed places > arranged. "Clear" is the share of armed units with a lane past their squad-mates while the squad fights.

| Units | Shape | Distance | Clear | Damage |
|---|---|---|---|---|
| 5 | block | 30 m | 0.95 > 0.97 | 108 > 120 |
| 5 | block | 60 m | 0.60 > 1.00 | 44 > 53 |
| 5 | file | 30 m | 0.71 > 0.89 | 84 > 103 |
| 5 | file | 60 m | 0.52 > 0.90 | 19 > 53 |
| 10 | block | 30 m | 0.82 > 0.89 | 207 > 224 |
| 10 | block | 60 m | 0.59 > 0.85 | 65 > 101 |
| 10 | file | 30 m | 0.54 > 0.84 | 110 > 179 |
| 10 | file | 60 m | 0.29 > 0.73 | 29 > 82 |
| 20 | block | 30 m | 0.61 > 0.75 | 272 > 340 |
| 20 | block | 60 m | 0.41 > 0.70 | 97 > 156 |
| 20 | file | 30 m | 0.28 > 0.47 | 116 > 186 |
| 20 | file | 60 m | 0.17 > 0.36 | 29 > 87 |
| 50 | block | 30 m | 0.40 > 0.45 | 448 > 490 |
| 50 | block | 60 m | 0.29 > 0.39 | 139 > 232 |
| 50 | file | 30 m | 0.12 > 0.17 | 116 > 182 |
| 50 | file | 60 m | 0.07 > 0.15 | 44 > 76 |

- **The first shot comes at the same time in every cell** (0.55 s at 30 m, 7.3 s at 60 m, 10.3 s for the file of fifty).
- **Lines were clear already** and hardly change.
- **Walking** rises by 5 m a unit at most (file of twenty, 30 m), and mostly by less than 3 m.

Other ground, `mf1_squad_lanes_ground`, blocks of ten:

| | Clear | Damage | First shot |
|---|---|---|---|
| Out of a corridor | 0.53 > 0.66 | 91 > 118 | 11.45 > 11.5 s |
| Round a corner | 0.67 > 0.71 | 112 > 154 | 10.9 > 10.55 s |
| Over a ridge of ruins | 0.73 > 0.87 | 158 > 222 | 3.6 > 2.45 s |

## 3. What doesn't work as well

- **A foe who walks round to the flank:** hardly more clear lanes (0.78 > 0.80), twice the walking (2.7 > 5.8 m), and fewer shots in this run (132 > 113). At 10 ticks a second the shots are equal (131).
- **Fifty at once** still have a lane for fewer than half. There is no room for more within coherency.
- **Creatures:** every arena creature is a squad of one, so nothing changes there. `mf1_arena_squad_lanes` checks that it plays exactly as without the rule. Packs of creatures would use it as it is.

## 4. Choices made by measuring

- **Drawing up anew waits until the squad fights.** Allowed on the way, the front waited for the rest to come up, and a file of ten fired 2.1 s later.
- **A lane is worth 10 m.** At 6 m files of twenty hardly opened; above 10 m units walked further for little.
- **The search for a better spot has its own limit:** the larger of two and a third of those waiting, per tick. Under the firing positions' limit of two, big squads were never served.

## 5. Cost

MF1 bench, alone, two runs each, lane discipline on in both:

| | Fixed places | Arranged | Budget |
|---|---|---|---|
| Movement, ms per tick | 13.5, 14.0 | 13.2, 13.4 | 10 |
| Whole battle, serial | 35.3, 35.8 | 35.0, 35.5 | 30 |
| Whole battle, 4 threads | 16.6, 15.2 | 14.6, 14.7 | 15 |
| Forecast of one turn, ms | 459, 471 | 486, 494 | 400 |

The ticks cost the same; the forecast takes about 25 ms more. Everything but the 4 threads was over budget before this. The first version cost 4 ms a tick more; keeping the worked-out places, looking once a second and the 4 s wait after a fruitless search removed that.
