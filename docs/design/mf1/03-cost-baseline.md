# Round MF1: cost baseline, 10 against 20 ticks per second, and the per-tick budget

Bead sw-ln92.1, 2026-12-30. The owner accepted the budget in section 5 for now (2026-12-30), to be improved later.

## 1. How it was measured

`hx godot run res://src/tools/bench_mf1.gd -- --battles 50 --squads 10 --resolution projectile --threads 4 --tps 20`, alone on the owner's 20-thread PC. Units are 8 to a squad, fire 12 shots per 10 s, never die and never reload, so the load stays steady for one measured turn. Every row gave the same state hash with the profiler, without it and on threads. The same case varies by up to about 15% between runs.

- **Real time** is 100 ms per tick at 10 ticks per second and 50 ms at 20.
- All battles of a case are copies of one fight, so the bench measures cost and says nothing about balance.
- "Shots a second" counts units that fired.

## 2. Bench table

Projectile rules, after the spatial grid:

| Case | Rate | Serial ms/tick | 4 threads ms/tick | 4 threads, share of real time | Worst tick (serial) | Shots a second | Live projectiles, mean / peak | Forecast of one battle's turn |
|---|---|---|---|---|---|---|---|---|
| 10 battles x 6 squads | 10 | 25.2 | 11.6 | 12% | 80 | 604 | 41 / 210 | 196 ms |
| 10 battles x 6 squads | 20 | 24.1 | 10.2 | 20% | 80 | 588 | 46 / 240 | 326 ms |
| 50 battles x 10 squads | 10 | 196.0 | 90.2 | 90% | 586 | 4,850 | 360 / 2,000 | 347 ms |
| 50 battles x 10 squads | 20 | 160.5 | 72.0 | **144%** | 529 | 4,250 | 401 / 2,850 | 565 ms |

Accumulator rules (what `core` plays today):

| Case | Rate | Serial ms/tick | 4 threads ms/tick | 4 threads, share of real time | Forecast of one battle's turn |
|---|---|---|---|---|---|
| 10 x 6 | 10 | 21.2 | 9.7 | 10% | 169 ms |
| 10 x 6 | 20 | 21.5 | 10.0 | 20% | 280 ms |
| 50 x 10 | 10 | 154.5 | 75.8 | 76% | 280 ms |
| 50 x 10 | 20 | 138.7 | 58.2 | **116%** | 480 ms |

By system, serial ms per tick, projectile rules at 20 ticks per second:

| System | 10 x 6 | 50 x 10 |
|---|---|---|
| Combat (targets, line of fire, firing) | 9.7 | 69.2 |
| Movement (routes, firing positions, separation) | 7.2 | 41.8 |
| Centroids | 1.6 | 12.2 |
| Projectiles | 1.6 | 11.5 |
| Pools | 1.5 | 11.0 |
| Health | 1.1 | 8.1 |
| Vision | 0.7 | 5.3 |
| Everything else | 0.2 | about 1 |

What it says:

- **A tick costs nearly as much at 20 as at 10**, because most of the work is per unit per tick. A second of battle therefore costs 1.6 to 2 times as much, and a forecast takes about 1.7 times as long.
- **The large case does not keep up with real time at 20.** A 10 s turn of 50 battles takes about 14 s on 4 threads with projectiles, 12 s without.
- **The 12% fewer shots in the large case at 20 is one fight copied 50 times.** Two of its ten squads end their walk in a slightly different place, without a line of fire. Over 160 other starting spots, squads halt after 3.36 s at 10 and 3.29 s at 20 and fire 78.5 and 78.3 shots: no trend. It does make the large case at 20 look a little cheaper than it is.
- **The worst tick**, 8 to 12 ms per battle, is far above the mean. It includes the turn's orders and route planning.

### Projectile grid

50 x 10 at 10 ticks per second, same hash before and after:

| | Before | After |
|---|---|---|
| Projectile system | 190.8 ms | 15.6 ms |
| Whole tick, serial | 370.4 ms | 189.2 ms |
| Whole tick, 4 threads | 175.5 ms | 78.7 ms |

### Threads

More than 4 workers makes it slower. 10 x 6 with the accumulator at 10 ticks per second: 12.8 ms with 2 threads, 10.8 with 3, **9.6 with 4**, 13.4 with 6, 21.4 with 8 and 26 to 28 with all 20 (serial: 21). The overworld uses all of them today; capping it is sw-uocc.

## 3. Fights at 10 and at 20

Pooled over many seeds, because a different tick rate makes a different fight from the first shot on, so single seeds can't be compared. z is the difference in standard errors; below 2 is noise.

| | Core at 10 | Core at 20 | z | Arena at 10 | Arena at 20 | z |
|---|---|---|---|---|---|---|
| Battles | 48 | 48 | | 192 | 192 | |
| First contact | 47.14 s | 47.15 s | 0.0 | 8.32 s | 8.05 s | -0.6 |
| First kill | 52.07 s | 52.12 s | 0.0 | 14.50 s | 14.78 s | 0.3 |
| Battle length | 87.3 s | 87.9 s | 0.3 | 68.1 s | 68.6 s | 0.2 |
| Shots | 364 | 357 | -0.4 | 103 | 100 | -0.4 |
| Kills | 32.0 | 32.2 | 0.2 | 6.9 | 6.8 | -0.3 |
| Damage | 337 | 336 | -0.1 | 671 | 661 | -0.6 |
| Damage by damage dealers | 51.7% | 50.8% | -0.3 | 73.1% | 75.0% | 1.0 |
| Damage by scouts (core), supports (arena) | 29.1% | 31.5% | 0.9 | 15.5% | 13.8% | -1.3 |
| Damage by tanks | 19.2% | 17.7% | -1.1 | 11.4% | 11.1% | -0.2 |

**No measure differs by more than chance.** These samples would show a change of 5 to 10% in length or damage, and about 15% in the arena's first kill; anything smaller could be hidden.

One difference was not rounding, and it is fixed. A unit counted as arrived within 12.5 cm of its place. At 20 ticks per second a slow squad moves less than that in a tick, so its units stopped and started as it walked and fired as if standing, even under "hold fire while moving". The distance now shrinks with the tick (`MovementSystem.unit_arrive`).

What still depends on the tick:

- Separation resolves half an overlap per tick, so crowds part sooner. The push is still capped at walking speed.
- Melee and field hits land on the next tick: 0.05 s later instead of 0.1 s.
- Percentage changes to a cooldown round to 0.05 s instead of 0.1 s.
- Vision refreshes every tick, so a squad is seen up to 0.05 s sooner.

## 4. Core with projectiles (`fire.resolution: "projectile"`)

It runs, and three things break (6 duels, 10 ticks per second):

- **Evasion and cover did not stop shots from reaching their target as often as expected.** (Since sw-ln92.15 both cut the damage of every hit instead, and every mode uses projectiles; retuning is sw-ln92.16.) A shot is about twice as deadly: the same 34.3 kills from 168 shots instead of 384. The first kill comes at 48.0 s instead of 50.9 s and battles last 83 s instead of 93 s.
- **No core weapon has a `speed_mps`**, so rounds land the instant they are fired.
- **`squad_fired.hits` is always 0**, so hit rates read 0% in reports.

## 5. Per-tick budget (provisional)

Owner, 2026-12-30: "we'll keep it for now and improve it later." Prompts 3 to 11 work to these numbers; revisit them, the large case above all, before the switch-over in prompt 11.

At 20 ticks per second, projectile rules, on this PC. The working case is 10 battles of 6 squads.

| System, serial ms per tick | Now | Budget | Why |
|---|---|---|---|
| Movement, with the momentum model and solid bodies | 7.2 | 10.0 | The round's main new work |
| Combat, with aim, friendly fire and lane checks | 9.7 | 9.0 | New rules must be paid for by cheaper target scans |
| Projectiles | 1.6 | 3.0 | Slower rounds stay in the air longer |
| Coordination | 0 | 2.0 | New |
| Centroids and pools | 3.1 | 3.0 | No new work |
| Health | 1.1 | 1.5 | |
| Vision | 0.7 | 1.0 | |
| Everything else | 0.2 | 0.5 | |
| **Total, serial** | **24** | **30** | 60% of real time |
| **Total, 4 threads** | **10** | **15** | 30% of real time |

Limits on the whole:

| | Now | Limit |
|---|---|---|
| 50 battles x 10 squads, 4 threads | 72 ms (144% of real time) | 90 ms during the round; **50 ms at the switch-over in prompt 11** |
| Forecast of one battle's turn, 6 squads | 326 ms | 400 ms |
| Forecast of one battle's turn, 10 squads | 565 ms | 700 ms |

The large case is the real decision. Reaching 50 ms takes about a third off today's cost while the round adds rules, most of it from Combat and Movement. The alternative is to accept that a war with 50 battles at once resolves slower than real time: 90 ms is an 18 s wait for a 10 s turn.

## 6. After "one squad moves" (sw-ln92.3, 2026-12-31)

The working case: 10 battles of 6 squads, projectile rules, 20 ticks per second.

| ms per tick | Before | Anchor model now | Momentum model | Budget |
|---|---|---|---|---|
| Movement | 7.2 | 6.9 | **14.1** | 10.0 |
| Combat | 10.2 | 8.7 | **13.5** | 9.0 |
| Projectiles | not noted | 1.8 | 1.8 | 3.0 |
| **Total, serial** | 24.1 | 22.3 | **35.2** | 30 |
| **Total, 4 threads** | 11.8 | 10.0 | **15.5** | 15 |
| Forecast of one battle's turn, ms | 335 | 334 | **478** | 400 |

- **The momentum model is over budget** on movement, combat, both totals and the forecast. It is off by default, so no shipped battle pays for it. It has to fit before the switch-over in prompt 11.
- It started at 42 to 45 ms serial. Cheaper fixed-point maths, reading columns once a tick, and fewer overlap and target scans took it to 35, with the same results.
- Part of the difference is a different battle: with 4 m spacing the flanks start out of range and about three quarters of the units are walking at any time. Moving units cost more in Movement and in Combat's target scan.
- The anchor model plays exactly as before: 0 of 22 battles differ (`state_hashes.gd`).
- 2 battles of 2 squads with 50 units each: 1.9 ms per tick, serial (measured shortly before the last fix).

### With 1 m bodies, 2 m apart (MF1Q14)

| ms per tick | 2 m bodies, 4 m apart | 1 m bodies, 2 m apart | Budget |
|---|---|---|---|
| Movement | 14.1 | 11.3 | 10.0 |
| Combat | 13.5 | 9.3 | 9.0 |
| **Total, serial** | 35.2 | **27.0** | 30 |
| **Total, 4 threads** | 15.5 | **12.4** | 15 |
| Forecast of one battle's turn, ms | 478 | **370** | 400 |

The totals now fit; Movement and Combat are slightly over their own rows. It is also a different battle: squads stand closer, and there is less of each soldier to hit.

## 7. After "many squads move" (sw-ln92.4, 2027-01-01)

Movement 10.8 ms (was 11.3), serial total 25.4 (27.2), 4 threads 11.0 (11.8), forecast 394 ms (359, limit 400), with solid enemies on. One battle of 48 units in contact costs Movement 1 to 2 ms per tick. The table is in `05-many-squads.md` §6.

## 8. With fog of war (sw-ln92.12, 2027-01-01)

10 battles of 6 squads: Movement 12.0 ms (11.0 without fog), Vision 1.5 (0.6; budget 1.0), serial total 27.5 (25.6; budget 30), forecast 428 ms (423; limit 400). The tables are in `06-fog-of-war.md` §4.

## 9. With bodies of several parts (sw-ln92.5, 2027-01-01)

10 battles of 6 squads, one-part bodies, no fog: Movement 11.2 ms (11.0 before), serial total 26.0 (25.6), 4 threads 11.1 (11.8), forecast 403 to 407 ms (423). Same battle hash. Multi-part bodies are not in the bench. The table is in `07-bodies.md` §7.

## 9. With aim that moves (sw-ln92.6, 2027-01-01)

Combat with aim 9.5 to 9.8 ms (9.3 without; budget 9.0), serial total 31.5 to 31.9 (29.7; budget 30), 4 threads 13.8 to 14.5 (13.1; budget 15), forecast 446 to 459 ms (452; limit 400). Combat and the serial total are over. The table is in `08-aim.md` §5.

After the owner's first review (shots end at `range + overfly_m`, pools read in points), one run: Combat with aim 8.4 ms, serial 29.1, 4 threads 12.1, forecast 421. Runs differ by up to 15%, so this does not yet show that Combat is within budget.

## 11. With friendly fire and lane discipline (sw-ln92.7, 2027-01-01)

| ms per tick | Aim that moves | + friendly fire | + lane discipline | Budget |
|---|---|---|---|---|
| Combat with aim | 8.4 | 8.3 | 15.2 to 15.3 | 9.0 |
| Projectiles | 2.1 | 2.0 | 1.1 | 3.0 |
| Serial total | 28.8 | 28.8 | 34.2 to 34.5 | 30 |
| 4 threads | 13.1 | 11.9 | 14.2 to 15.7 | 15 |
| Forecast of one turn, ms | 409 | 414 | 455 to 467 | 400 |

Friendly fire is free. Lane discipline is over budget on Combat and the serial total, and at the edge with 4 threads. The forecast was over before. The bench is its worst case, three squads a side on top of each other, where most units hold for somebody. It began at 24.5 ms for Combat with aim; `09-friendly-fire.md` §5 says what brought it down. The rest is `sw-ln92.22`.

## 12. With lanes inside a squad (sw-ln92.8, 2027-01-01)

Nothing per tick: Movement 13.2 to 13.4 ms (13.5 to 14.0 without), serial total 35.0 to 35.5 (35.3 to 35.8), 4 threads 14.6 to 14.7 (15.2 to 16.6). The forecast takes 486 to 494 ms (459 to 471; limit 400). Two runs each, with lane discipline on. Movement, Combat, the serial total and the forecast were over budget before. The table is in `10-squad-lanes.md` §5.
