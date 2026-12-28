# sw-yqd6: attacker Value fielded vs guard Value in guard battles

Measurement for sw-50ii, which asked why overworld attackers lose guard battles "even at 2x Value". No rules or AI change. The instrumentation is in `src/tools/stranded_soak.gd`.

**Verdict: the 2x premise is rejected.** No lost guard battle fielded attacker Value at 2x the guard Value (largest lost ratio 1.83x; lost battles total 0.97x), and all 14 resolved battles at 2x or more were won. The one open battle at 2x (2.15x) is unresolved.

## Method

- Run: `src/tools/stranded_soak.gd`, map `skirmish_great_cross`, profile `profile_utility`, 80 turns, seeds 1 and 2. Outcomes and reasons come from `battle_resolved`.
- Snapshot at `battle_started`. `OverworldBattles.build` starts the battle at the end of turn N's pump, and the battle runs from turn N+1. The soak reads state right after `HeadlessOverworld.play()` returns for that turn, so the squads are those deployed when the battle was built.
- Attacker Value = sum of `OverworldBattleforce.strength` over the squads deployed to the engagement (`deployed_in`).
- Guard Value = sum of `sq_value` over `guard_at(plot)`.
- Cap = `rules.bf_cap_squads` / `rules.bf_cap_value`, which is 4 / 450 on this map. This column shows the configured cap, not whether the cap held (see caveat 1).
- Ratio = attacker Value / guard Value.

## Results by outcome

| Outcome | Battles | Attacker Value | Guard Value | Aggregate ratio | At 2x or more | Largest ratio |
|---|---|---|---|---|---|---|
| won, annihilation | 22 | 10995 | 4775 | 2.30x | 14 | 5.65x |
| lost, annihilation | 26 | 5457 | 5950 | 0.92x | 0 | 1.83x |
| lost, turn_limit | 28 | 6594 | 6475 | 1.02x | 0 | 1.50x |
| **lost, total** | **54** | **12051** | **12425** | **0.97x** | **0** | **1.83x** |
| open at turn 80 | 4 | 1540 | 1050 | 1.47x | 1 | 2.15x |

- Won battles: all 22 ended in annihilation. There were no won turn-limit battles.
- Per seed: seed 1 won 12, lost 25, open 1. Seed 2 won 10, lost 29, open 3.
- Totals: 76 resolved battles (22 won, 54 lost) and 4 open, 80 rows in all. Open battles are excluded from the totals.
- No snapshot had zero attackers.

## Caveats

1. **The battleforce cap was not applied per engagement.** `OverworldBattleforce.pick` caps each commander's army, and `Detachments.deploy` caps only the squads of the detachment being deployed. `overworld_movement.gd:248-256` deploys every commander and detachment on a plot into the same engagement, so one engagement can carry several 4-squad shares. In this sample, 9 of 22 won battles fielded more than 4 squads and more than 450 Value (up to 11 squads, 1130 Value). One lost battle exceeded the cap (seed 1, engagement 4294967304, turn 43: 5 squads, 460 Value, ratio 1.42x). The GDD (`02 Rules Spec.md`, Battleforce and Fighting) describes the caps per battle. The mechanism comes from reading the code. The snapshot does not record which commander or detachment each squad came from, so it is not traced per holder. Filed as **sw-ch0p**. Effect on the verdict: attacker Value in won battles is inflated, so the 14 won battles at 2x or more may be overstated. The lost-battle result is not affected by any battle except the one above, and that one is at 1.42x.
2. **Run-to-run difference.** Two runs with the same seeds and code gave different lost counts: 51 in run 1 (attacker Value 11331, guard Value 11700, 0.97x) and 54 in run 2 (table below). Won was 22 in both. Both runs included the uncommitted instrumentation, and whether it changes the simulation was not tested. The cause is not found. The sw-50ii count (73 battles, 51 lost) matches run 1. Filed as **sw-5f5u**. Both runs give a lost aggregate of about 0.97x, so the verdict holds under either run.
3. **Build-time counts.** Attackers are counted as deployed when the battle is built, before any casualties. Guard Value is read at the same time. Reinforcements that join later (`overworld_orders.gd` `reinforce`) are not included.
4. **Value is `sq_value`, scaled by alive over size.** It is not hit points.
5. **Open battles.** Four battles started and were still running at turn 80. They are shown in the table but excluded from the totals.

## Table

Columns: seed, engagement id, turn the battle was built, plot, attackers, attacker Value, guards, guard Value, cap (squads/Value, as configured), outcome, reason. Rows are sorted by seed and turn. Source: `soak_full.txt` (the `stranded_soak fielded` lines of run 2).

| seed | engagement | turn | plot | attackers | attacker Value | guards | guard Value | cap | outcome | reason |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 4294967296 | 8 | 50115 | 4 | 400 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 4294967297 | 9 | 46870 | 4 | 415 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 8589934592 | 13 | 5815 | 5 | 510 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 8589934593 | 15 | 46517 | 4 | 430 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 12884901889 | 23 | 53476 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 12884901888 | 25 | 44989 | 3 | 240 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 4294967298 | 27 | 2025 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 4294967299 | 28 | 18454 | 3 | 275 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 4294967300 | 29 | 2294 | 2 | 160 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 17179869185 | 31 | 11423 | 2 | 160 | 3 | 325 | 4/450 | lost | annihilation |
| 1 | 4294967301 | 31 | 40915 | 5 | 470 | 3 | 325 | 4/450 | won | annihilation |
| 1 | 17179869184 | 33 | 44989 | 4 | 367 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 8589934595 | 34 | 40748 | 2 | 160 | 3 | 325 | 4/450 | lost | annihilation |
| 1 | 8589934596 | 37 | 54175 | 4 | 320 | 3 | 325 | 4/450 | won | annihilation |
| 1 | 8589934597 | 39 | 21782 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 21474836481 | 39 | 11561 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 8589934594 | 40 | 18665 | 8 | 750 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 12884901891 | 41 | 44989 | 3 | 300 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 21474836480 | 41 | 15555 | 3 | 240 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 4294967302 | 41 | 49980 | 3 | 240 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 4294967303 | 42 | 40748 | 2 | 160 | 3 | 325 | 4/450 | lost | annihilation |
| 1 | 4294967304 | 43 | 11423 | 5 | 460 | 3 | 325 | 4/450 | lost | turn_limit |
| 1 | 4294967305 | 43 | 47081 | 3 | 240 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 4294967306 | 44 | 44866 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 4294967308 | 45 | 24787 | 2 | 160 | 3 | 325 | 4/450 | lost | turn_limit |
| 1 | 12884901892 | 45 | 20669 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 4294967307 | 45 | 43753 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 12884901890 | 46 | 46824 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 8589934598 | 49 | 59720 | 3 | 275 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 8589934599 | 49 | 49980 | 6 | 640 | 2 | 200 | 4/450 | won | annihilation |
| 1 | 25769803777 | 50 | 46410 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 1 | 8589934602 | 52 | 40748 | 4 | 320 | 3 | 325 | 4/450 | lost | turn_limit |
| 1 | 17179869188 | 53 | 44866 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 12884901894 | 56 | 63241 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 12884901895 | 56 | 54112 | 4 | 320 | 3 | 325 | 4/450 | lost | turn_limit |
| 1 | 17179869186 | 56 | 59720 | 3 | 240 | 2 | 200 | 4/450 | lost | turn_limit |
| 1 | 21474836482 | 71 | 24787 | 3 | 240 | 3 | 325 | 4/450 | lost | turn_limit |
| 1 | 17179869191 | 73 | 54112 | 7 | 630 | 3 | 325 | 4/450 | open | - |
| 2 | 4294967297 | 8 | 46517 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 4294967296 | 8 | 50115 | 4 | 400 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 4294967298 | 11 | 40748 | 2 | 160 | 3 | 325 | 4/450 | lost | annihilation |
| 2 | 8589934592 | 13 | 5815 | 5 | 510 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 4294967299 | 15 | 44989 | 4 | 430 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 12884901888 | 19 | 46870 | 11 | 1130 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 8589934595 | 26 | 11423 | 3 | 240 | 3 | 325 | 4/450 | won | annihilation |
| 2 | 17179869184 | 26 | 15420 | 3 | 275 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 8589934593 | 30 | 5704 | 11 | 1130 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 8589934594 | 30 | 11360 | 2 | 160 | 3 | 325 | 4/450 | lost | turn_limit |
| 2 | 4294967300 | 31 | 19018 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 21474836480 | 34 | 15420 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 8589934596 | 37 | 18454 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 12884901890 | 38 | 14612 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 12884901891 | 38 | 8146 | 3 | 275 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 12884901889 | 40 | 15555 | 5 | 545 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 4294967301 | 41 | 11360 | 4 | 320 | 3 | 325 | 4/450 | lost | turn_limit |
| 2 | 4294967302 | 41 | 19125 | 3 | 229 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 17179869185 | 45 | 19914 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 17179869187 | 46 | 18665 | 10 | 1010 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 17179869186 | 47 | 14294 | 3 | 275 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 25769803776 | 48 | 11913 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 12884901892 | 48 | 9450 | 3 | 240 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 8589934598 | 50 | 13187 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 4294967303 | 51 | 14575 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 8589934597 | 51 | 19125 | 4 | 355 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 21474836483 | 52 | 20217 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 21474836481 | 53 | 5629 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 4294967304 | 55 | 18417 | 3 | 275 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 21474836482 | 55 | 19085 | 2 | 160 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 30064771072 | 56 | 11913 | 3 | 300 | 2 | 200 | 4/450 | lost | turn_limit |
| 2 | 17179869188 | 57 | 40748 | 2 | 160 | 3 | 325 | 4/450 | lost | annihilation |
| 2 | 34359738368 | 65 | 43324 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 21474836484 | 66 | 51241 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 25769803778 | 66 | 40748 | 4 | 320 | 3 | 325 | 4/450 | lost | annihilation |
| 2 | 8589934600 | 69 | 49980 | 3 | 275 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 25769803777 | 70 | 50960 | 2 | 160 | 2 | 200 | 4/450 | lost | annihilation |
| 2 | 25769803779 | 72 | 59720 | 3 | 275 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 38654705664 | 73 | 44866 | 4 | 415 | 2 | 200 | 4/450 | won | annihilation |
| 2 | 30064771074 | 74 | 43324 | 2 | 160 | 2 | 200 | 4/450 | open | - |
| 2 | 25769803780 | 76 | 40748 | 4 | 320 | 3 | 325 | 4/450 | open | - |
| 2 | 30064771073 | 77 | 49980 | 4 | 430 | 2 | 200 | 4/450 | open | - |
