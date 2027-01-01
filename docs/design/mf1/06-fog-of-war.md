# MF1: fog of war

Results from prompt 5b (sw-ln92.12), 2027-01-01. The rules are GDD 02 §2.16, Fog of war. It plays only with `movement.model: "momentum"` and `fog.enabled: true`, both off in `standard`. The ruleset `standard_fog` turns them on for a trial map (main menu, Skirmish, "Seeded skirmish: fog of war (trial)"); prompt 11 folds that in or removes it.

## 1. How it works

- **Each side keeps a picture** (`FogSide`): which 4 m squares it has explored, which are in sight, and the terrain as it last saw it. Saved and hashed.
- **Routes:** the baked navigation comes from the true terrain, so a side doesn't use it directly. It starts from a field that is open everywhere and learns lanes and gates square by square as it sees them (`SideRoutes`, `SideLane`, `SideGates`). Unknown ground costs 300 % of open ground (150 % until 2027-01-02, sw-ln92.28).
- **Planning again:** at most every 2 s when something new changes the way, at once when the way is cut.
- **Unit steps and shots use the truth.**
- **One door for everything a player is told:** `KnownGround.as_seen`.

## 2. Do squads find their way?

84 walks (7 maps, 30 and 80 m sight, unknown ground at 100 to 300 %): all 84 arrive. Against the same walk without fog, the way is 4 % longer at 80 m sight and 35 % longer at 30 m. At most two turn-backs on any walk. The price of unknown ground hardly matters, so it stayed at 150 %. In the owner's review the squad of `mf1_fog_wall` changed its mind three times before the wall; at 300 % it does once, and the second squad of `mf1_fog_two` walks 163 m instead of 205. None of the six fog scenarios gets longer.

| Scenario, 30 m sight | With fog | Without | Turn-backs |
|---|---|---|---|
| `mf1_fog_wall` | 50 s | 40 s | 0 |
| `mf1_fog_door` | 72 s | 47 s | 1 |
| `mf1_fog_dead_end` | 77 s | 55 s | 2 |
| `mf1_fog_two`, north / south | 34 / 73 s | 33 / 54 s | 0 / 2 |

In `mf1_fog_dead_end` the two turn-backs are one trip: into the pocket, out again, then on. In `mf1_fog_closed` the squad walks to the door it remembers, sees it walled up, and crosses by the other one.

**AI:** profile controllers get the same view. On `duel_crossroads_fog`, six seeds, the results match the fogless battle (first hit on turn 4, first post on turn 2, no blocked squads) with about 75 % of the map known to each side. Played for 25 turns on the trial skirmish map, they fight in 21 of them, and threaded and serial games end on the same hash.

## 3. Does anything leak?

`tests/api/test_fog_leaks.gd` builds pairs of battles that differ only in ground player 1 hasn't seen, and compares what player 1 receives: observation, inspection, relations, layers, order checks, forecasts, reactions and playback. Nothing differs, while deploying or in battle. A control without fog shows that the same questions do tell the two apart.

## 4. Cost

ms per tick, 4 threads, 20 ticks per second. "Threaded" moves by 2 to 3 ms between runs.

| Bench | Fog | Serial | Threaded | Movement | Vision | Forecast, ms |
|---|---|---|---|---|---|---|
| 10 battles of 6 squads | off | 25.6 | 11.8 | 11.0 | 0.6 | 423 |
| | 4 m squares | 27.5 | 11.9 to 14.4 | 12.0 | 1.5 | 428 |
| | 2 m squares | 31.6 | 13.9 | 12.1 | 5.5 | 429 |
| 50 battles of 10 squads | off | 176 | 89.5 | 65.2 | 4.8 | 668 |
| | 4 m squares | 189 | 91.2 | 71.6 | 11.7 | 708 |
| Budget, 10 × 6 | | 30 | 15 | 10 | 1.0 | 400 |

- **4 m squares**, because 2 m ones cost Vision 3.5 times as much.
- **Over budget:** Vision (1.5 against 1.0). Movement and the forecast were over without fog too (sw-ln92.17). At 50 × 10, threaded is 91.2 against 90, and the forecast 708 against 700.
- **Between turns:** each player's reactions now come from a turn run on that player's own picture. Ten turns of an AI duel take 6.7 s, against 3.7 s without fog.
- **Routing options:** learning square by square was built and measured. The other options in the prompt (the true bake wherever all is explored; repairing a copy of the bake) were not built, so there is no cost comparison between them.

## 5. Not done

- The owner hasn't played a battle with it yet.
- No sweep of `fog.replan_every_s`: 2 s is a first choice.
