# MF1: many squads move

Results from prompt 5 (sw-ln92.4), 2027-01-01. The rules are GDD 02 §2.16, Bodies meeting and Narrow gaps. Everything here plays only with `movement.model: "momentum"` and `bodies.blocking: true`; both are off in the packages.

## 1. Do crowds get through?

340 runs: single units and squads of 3 to 20, crossing at 30 to 180 degrees, through one point, out of a clump, onto one spot, and both ways through gaps of 2, 4 and 8 m. Bodies never overlapped on any tick, nobody went faster than its own top speed, and **no run ended in a deadlock**.

| Grid | Side | Runs | Longest arrival | Jam, unit-seconds | Ends in an intended lock |
|---|---|---|---|---|---|
| `mf1_crowd_units` | friends | 24 | 25 s | 3 | 0 |
| | foes | 24 | 21 s | 200 | 3 |
| `mf1_crowd_angles` | friends | 32 | 36 s | 0 | 0 |
| | foes | 32 | 56 s | 3209 | 4 |
| `mf1_crowd_squads` | friends | 24 | 53 s | 139 | 0 |
| | foes | 24 | 57 s | 3643 | 4 |
| `mf1_crowd_doors` | friends | 36 | 44 s | 83 | 0 |
| `mf1_steer_distance` | friends | 144 | 53 s | see §2 | 0 |

- **Friends pass, enemies don't.** Friends hardly slow each other. Squads of equal enemies jam where they meet, slide past and come out late.
- A **jam** is time spent wanting to move and standing on one spot for 3 s; it may come apart. A **deadlock** is a jam still there at the end. All 11 cells that end stuck hold two equal enemies on exactly opposed ways, which MF1Q7 means to stay. Most of the enemies' jam is in those cells.
- The slowest friendly case is six squads of 3, 10 and 20 through one point: 53 s for a 21 s walk, because they are let in a few at a time.

Run one: `--grid mf1_crowd_squads`, or a single cell from the workshop's Grid tab.

## 2. How far ahead to steer: 4 m

`mf1_steer_distance`: the same 18 crowds at each distance (`movement.look_m`), friends only. Cost is the movement system's, with eight runs sharing the machine, so compare the rows and not the bench.

| Look, m | Arrival, mean s | Jam, unit-s | Slow, unit-s | Path, 1 = straight | Turning, °/m | Cost, ms per tick |
|---|---|---|---|---|---|---|
| 0 | 23.2 | 189 | 146 | 1.046 | 19.2 | 0.77 |
| 1 | 23.2 | 209 | 162 | 1.046 | 19.0 | 0.79 |
| 2 | 20.2 | 94 | 72 | 1.029 | 12.4 | 0.74 |
| 3 | 20.1 | 93 | 56 | 1.027 | 11.5 | 0.74 |
| **4** | **19.8** | **91** | **48** | **1.027** | **11.8** | **0.74** |
| 6 | 19.7 | 128 | 54 | 1.025 | 12.0 | 0.75 |
| 8 | 20.7 | 280 | 105 | 1.032 | 15.3 | 0.78 |
| 12 | 20.3 | 228 | 86 | 1.028 | 14.7 | 0.76 |

- Below 2 m they collide first and steer after. From 8 m they swerve for units they would never have met.
- 3 to 6 m are close to each other. 4 m has the least jam and slow time, so it is the value in the ruleset.
- Cost does not decide it: looking ahead pays for itself in fewer blocked steps.

## 3. Heavy against light

Core has no vehicle yet, so the tank is a machine gunner made `huge` (`mf1_push_tank`).

| The tank meets | It |
|---|---|
| one rifleman in a 4 m lane | shoves him aside; he walks back to his place |
| a rank of four between walls | shoves the middle two |
| a rank of four with open ground beside it | walks round it |
| (a rifleman instead of the tank) | stops before the rank, reported as stuck |

- **A light body costs the tank almost no time:** 14.5 s with and without the rank. The slower pace holds only while they touch, and a rifleman steps away faster than the tank walks.
- **Straight at the middle of a rank it pushes even in the open.** Round is 4 to 5 m farther, pushing counts as 4.5 m. `bodies.push_cost_pct` (50) is the dial if tanks should rather go round.

## 4. Faults the deadlock report found

Each was a rule that was wrong, not a case to except:

1. Two enemies slid off the map side by side, both going round "to the side away from the other's squad". Two on the move now read the side from how they close on each other.
2. Enemies side by side could not walk past each other when that brought them 7 cm nearer along the free axis.
3. A unit asked to make room had often moved already that tick. Units in their places now move last, over all squads.
4. A squad that had given up at a gap still held everyone else's turn.
5. A unit before a standing enemy squad was pushed left by one body and right by the next.
6. Three checks read where an enemy stands *now*, so the side that moves second knew more. The mirrored tests caught it.

## 5. Special cases, and what they save

- **Turns at a crossing** (`movement.cross_units`, 20): only for three or more squads. Without it, six friendly squads of 8 through one point never finished; with it they take 41 s.
- **Room for the one on the right:** of two equal enemies whose ways cross, one gives the other room. Without it both stopped short of each other for good.

## 6. Cost

10 battles of 6 squads, projectile rules, 20 ticks per second:

| ms per tick | Before | After, blocking off | After, blocking on | Budget |
|---|---|---|---|---|
| Movement | 11.3 | 10.7 | 10.8 | 10.0 |
| Combat | 9.4 | 8.0 | 8.1 | 9.0 |
| **Total, serial** | 27.2 | 25.5 | 25.4 | 30 |
| **Total, 4 threads** | 11.8 | 12.6 | 11.0 | 15 |
| Forecast of one battle's turn, ms | 359 | 396 | 394 | 400 |

- The bench's squads fight at 40 m and never touch, so its battles are the same with blocking on. Contact costs more: 1.0 ms per tick for one battle of 48 units crossing, 2.0 ms for 48 units in a six-way lock.
- Movement is still over its row, and the forecast is close to its limit.
- With the switches off, 22 of 22 battles play as before (`state_hashes.gd`).

## 7. Not done

- Units cut off by enemies wait for a way; they don't fight on their own yet (MF1R18).
- The workshop reports stuck groups and turns at gaps in numbers; no overlay shows them.
- No button for a squad's own pace.
