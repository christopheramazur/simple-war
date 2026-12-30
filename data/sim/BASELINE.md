# Sim baseline eras

Results in `~/harness/data/sim.duckdb` from before the sw-uyv merge (formations sized to
spawned survivors, merged 2026-11-21, commit 15f8d32) are not comparable with later runs.
Compare fitness only within one era.

## Era 2 (post sw-uyv) - baseline commit ff1127a (2026-11-23)
Batch `b20261122-153254`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Earlier post-merge batches that also belong to this era: `b20261122-152015`, `b20261122-133812` (baseline x60).
Batch `b20261122-153132` is 18 failed runs (worktree had no import cache); ignore it.

## Era 3 (coherency radius, sw-txnj.4) - baseline commit 2791748 (2026-11-25)
Batch `b20261125-130349`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes differ from era 2 on purpose: squads wait for stragglers (anchor at half speed while a unit is out of coherency), so turns and value lost move. Compare fitness only within era 3.

## Era 4 (per-unit firing positions, sw-txnj.5) - baseline commit 1431a0e (2026-11-26)
Batch `b20261125-140516`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes differ from era 3 on purpose: under attack orders each armed unit walks to its own firing position within coherency, the anchor advances until every armed unit has one, and squads engage unit to unit (a squad engages as its first unit comes into range). Compare fitness only within era 4.

## Era 5 (firing position snap, sw-txnj.16) - baseline commit 74796e2 (2026-11-26)
Batch `b20261125-223050`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes differ from era 4 on purpose: a unit that reaches its firing position stands on it (it used to stop up to 1/8 m short, which left shotguns out of their 15 m range), so attack from 44 m is 9.13 DPS (was 5.66). Compare fitness only within era 5.

## Era 6 (arrival tick, sw-txnj.6) - baseline commit b654a65 (2026-11-26)
Batch `b20261125-230507`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes differ from era 5 on purpose: a unit under an attack order that reaches its firing position this tick fires standing, not on the move (the arrival tick, or the tick it comes into range). Attack from 41 m rises 453 -> 462 damage (dps_orders); the 60 m draft 01 duel attack-move vs hold goes 0-5 -> 0-0 (both sides wiped on one tick, lockstep). The dps_orders duty gate for move_then_attack is re-pinned 0.9 -> 0.85 (base duty 0.093 -> 0.097; move_then_attack unchanged). Compare fitness only within era 6.

## Era 7 (archetype behaviours, sw-txnj.11) - baseline commit f9e1a93 (2026-11-26)
Batch `b20261126-001752`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes equal era 6 in every row (the batch summary matches `b20261125-230507` for all six scenario x variant rows): the mortar stand-off, marksman max band and assault coherency change no sim outcome here. The archetype DPS and stand-off numbers are pinned in the workshop gates instead (`archetype_mortar`, `archetype_marksman`, `archetype_rifle_line`, `table_b_assault`). Compare fitness only within era 7.

## Era 8 (moving-fire Instinct sink per squad per second, sw-txnj.8) - baseline commit 0a77592 (2026-11-26)
Batches `b20261126-204551` (duel_crossroads), `b20261126-204639` (angelfall_spaceport), `b20261126-204652` (hangar_drill): each x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes differ from era 7 on purpose: a squad firing on the move pays `instinct_fire_moving_per_s` (2) per second, accrued each tick it fires on the move, instead of 1 Instinct per unit volley. An 8-unit squad keeps Instinct above the Fraying floor for 10 s of moving fire, and the sink no longer depends on squad size. Pressure Lab `morale_drift` (batch `b20261126-204450`, was `b20261126-202128`): `p1_win` and `turns` unchanged in all six settings; `morale_breaks` falls in five of six (e.g. 13.0 -> 7.5 at drift 2, rate 0.1); the cause is not traced further than the lower sink. Compare fitness only within era 8.

## Era 9 (separation between squads, sw-txnj.12) - baseline commit a9bf150 (2026-11-26)
Batch `b20261126-011216`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). The batch ran on the separation branch before it merged era 8 (sw-txnj.8, moving-fire sink), so it measures separation against era 7; rerun it on main for a combined era 9 baseline.
Outcomes differ from era 7 on purpose: units of different squads are pushed apart to their size-class distance (medium 0.6 m) and walk around each other, so squads that meet or share ground no longer stack. angelfall_spaceport is unchanged; duel_crossroads and hangar_drill shift (baseline p1 win 0.67 -> 0.33 in both; value lost moves both ways). Separation costs 0.16 ms/tick at 208 units. Compare fitness only within era 9.
Combined rerun (sw-0x9q): batch `b20261130-193738`, commit 2366f68 (the sw-txnj.12 branch after main was merged in: era 8 and separation, before era 10's sw-pd2l.3). Same scenarios, variants and seeds, 18 runs, 0 failed. Run from a detached worktree; the batch's `git_rev` is the sw-0x9q-era9 tree at 2366f68. Baseline p1 win / turns: duel_crossroads 1 / 5.7 (was 0.33 / 7 in `b20261126-011216`), hangar_drill 0.33 / 5.7 (was 0.33 / 5.3), angelfall_spaceport 0.67 / 5 (unchanged). Cautious p1 win / turns: duel 1 / 5.7, hangar 0.33 / 5.7, angelfall 0.67 / 4.7. These numbers are for the combined state, so they differ from the pre-era-8 batch; the cause was not traced further. Compare fitness only within era 9.

## Era 10 (expected damage in pending, sw-pd2l.3) - baseline commit 8521c98 (2026-11-28)
Batch `b20261128-055343`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). Control on the same code with the one pending line reverted (raw damage, era 9 rule): `b20261128-055422`; every row of its summary matches.
Outcomes differ from era 9 only where a unit's defence lowers a hit's expected damage (carapace; flak against explosive): shooters keep firing on an armoured unit until its expected damage through the armour covers it, instead of switching at raw damage. The three batch scenarios do not move. `fire_range_rifle_chi` is repinned: mean_kill 72 -> 65, wipe 90 -> 80, waste 0.569 -> 0.483; first_kill stays 30. Compare fitness only within era 10.

## Era 11 (squad footprints, sw-txnj.13) - baseline commit 23c0bd8 (2026-11-28)
Batch `b20261128-065036`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). It replaces `b20261128-062151` (commit 4f8b84b), whose ring pick sent every follower to the ring's north-west corner; the final pick is the nearest ring point, then the one nearest the squad (its approach side), then the lowest cell index.
Outcomes differ from era 10 on purpose: two friendly squads ordered onto one point are given points one footprint apart (the formation's width: 14 m for the rifle squad, 2 to 17 m across templates), so they no longer share the point. Scripted and AI orders that send several squads to one point (the utility AI's attack-moves do) now spread them. Baseline p1 win: duel_crossroads 1 -> 0, hangar_drill 0.33 -> 0, angelfall_spaceport 0.67 -> 0.67; cautious: duel_crossroads 1 -> 0, hangar_drill 0.33 -> 0, angelfall_spaceport 0.67 -> 0.67. Turns to finish: duel 5.7 (cautious 6), hangar 5.7 (6), angelfall 5.7 (8.3). With the final pick the pinned AI tests (AI hunts an idle player, skirmish results, forecast contact) pass unchanged. Compare fitness only within era 11.

## Era 12 (order clusters, sw-txnj.14) - baseline commit 4299627 (2026-11-28)
Batch `b20261128-072717`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes equal era 11 in every row (p1 win 0 / 0 / 0.67 both variants; turns 5.7 (6), 5.7 (6), 5.7 (8.3)): clusters form only from orders that share a `cluster` key, which the planner sets for multi-select moves and the AI controllers don't set yet (follow-up bead). Scripted and AI runs move as before. Compare fitness only within era 12.

## Era 13 (focus targeting policy, sw-pd2l.4) - baseline commit dc73582 (2026-11-28)
Batch `b20261128-105730`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed).
Outcomes equal era 12 in every row (p1 win 0 / 0 / 0.67 both variants; turns 5.7 (6), 5.7 (6), 5.7 (8.3)): the ruleset `fire.policy` defaults to nearest, and the rules-level DamagePipeline.preview memo (unmodified units) returns the same values. The `fire_focus` variant (every squad on focus) is the opt-in check: duel_crossroads x 8 seeds, batch `b20261128-104740`, CombatSystem 376,634 usec mean vs 328,540 for baseline (+14.6%, inside the +15% gate; the outcomes differ, so this is total combat time, not time per identical tick). The focus fire-range numbers are pinned in the workshop gates (`fire_range_*` focus probes, `fire_duel_rifle_mirror` 6-0 either side). Compare fitness only within era 13.

## Era 14 (prowess default, sw-pd2l.7, U1Q33) - baseline commit c517affd (the sw-pd2l.7 commit, parent abcca95, 2026-11-28)
Batch `b20261128-134709`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). It ran on the sw-pd2l.7 tree before its commit, so its recorded `git_rev` is the parent, abcca95. Re-run on c517affd (batch `b20261224-123125`) it reproduces every number below; abcca95 (batch `b20261224-122922`) does not, so the reference commit is c517affd (sw-894l).
The ruleset `fire.policy` is now `prowess`. The frozen rules fixture pins `nearest` (fire block added), so rule tests and the rules-fixture workshop gates are unchanged. The switch follows the Pressure Lab `fire_distribution` sweep (D6, batch `b20261128-131044`, 108 runs, one seed; `b20261128-130649` is the same sweep). At Neutral (Prowess start 52), prowess gives 7.6 to 8.6 kills per 100 damage on duel_crossroads and hangar_drill against nearest's 7.6, so it is no worse on kills. At discipline 60 and coordination 70 (nearest to the ruleset's 58 and 70) it gives 8.3.
Outcomes differ from era 13 on purpose: fire spreads by discipline and coordination, so the duel and hangar outcomes move. Baseline p1 win 0 / 0 / 0.33 (duel / hangar / angelfall; era 13: 0 / 0 / 0.67), turns 6.3 / 6.3 / 6.7. Cautious p1 win 0.33 / 0.33 / 0.67 (era 13: 0 / 0 / 0.67), turns 5.7 / 5.7 / 7.3.
Workshop repins (the two table B gates on core): `table_b_assault` A3 floor 8.498 -> 8.36 (its attack-move DPS is 8.369 under prowess); `table_b_heavy_weapons` attack-move 7.373 (±5%) -> 7.881 (±5%). Compare fitness only within era 14.

## Era 15 (AI cluster keys, sw-txnj.19) - baseline commit 1b4df33 (2026-12-01)
Batch `b20261130-213555`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). Control on the parent commit 2a9ce82 (same tree, no AI keys): batch `b20261130-214057` (18 runs, 0 failed). Re-running each batch gives the same summary, so the differences below are the change.
The utility AI, ZoneController, GuardController and EvacuationController now give every group of two or more squads sent to one point the same `cluster` key (`BattleOrders.share_clusters`), so the group walks as an order cluster (sw-txnj.14) instead of racing. Control -> era 15 (p1 win; turns; p1 value lost):
- duel_crossroads baseline: 0.67 -> 0.67; 6.7 -> 6; 346 -> 242
- duel_crossroads cautious: 0.33 -> 0.67; 5.7 -> 7.3; 395 -> 270
- hangar_drill baseline: 0.67 -> 0.67; 6.7 -> 6; 346 -> 242
- hangar_drill cautious: 0.33 -> 0.67; 5.7 -> 6.7; 395 -> 270
- angelfall_spaceport baseline: 0.67 -> 0.67; 5 -> 5; 71 -> 74
- angelfall_spaceport cautious: 0.67 -> 0.67; 4.7 -> 6; 60 -> 68
The control does not reproduce era 14 (its baseline p1 win is 0.67 / 0.67 / 0.67 where era 14 recorded 0 / 0 / 0.33, turns 6.7 / 6.7 / 5 where it recorded 6.3 / 6.3 / 6.7). Something between era 14 and the parent moved the outcomes; it is traced in era 16 (sw-894l). Compare fitness only within era 15.
Pinned AI tests: the full GUT suite passes without any change to them (1235 tests, including 4 new in `tests/sim/test_ai_clusters.gd`).

## Era 16 (seat-balanced zone claims, sw-763l) - baseline commit 0f923f1f (main)
Cause of the move between era 14 and era 15's parent: commit `d3ddc3c4` (sw-763l, 2026-11-30). It was intended: zone attack-moves are sent nearest squad first, and duel_crossroads side 2 now lists its squads as the half-turn image of side 1. Before it, seat 2 won all 108 fire_distribution runs. Found by `git bisect` over commits c517affd (good, era 14) to 2a9ce82 (bad, era 15 control), with the same batch and comparison at each step; the first bad commit is `d3ddc3c4`.
Batch `b20261224-124530`: duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed), run in a worktree at 0f923f1f. The main-checkout batch `b20261224-122345` at the same commit has identical per-run state hashes (18 of 18), so this is main's output. Control: era 14 commit d224a5be (the bisect's last good commit) reproduces era 14 in batch `b20261224-124310`.
Baseline p1 win 1 / 1 / 0.67 (duel / hangar / angelfall; era 14: 0 / 0 / 0.33), turns 8.7 / 8 / 5.7 (era 14: 6.3 / 6.3 / 6.7). Cautious p1 win 0.67 / 0.67 / 0.67 (era 14: 0.33 / 0.33 / 0.67), turns 8.7 / 8 / 5.7 (era 14: 5.7 / 5.7 / 7.3). Seat 1 now wins the duel and hangar baseline runs in all three seeds; the sw-763l commit reports 38% over 24 seeds, so three seeds are a small sample for the rate, not a contradiction.
Compare fitness only within era 16.

## Era 17 (fair sides, sw-mv0m.8) - the commit that adds this section
Outcomes differ from era 16 on purpose (GDD 02 §2.4 Fair sides): each side deals its squads from its own left, budgets per tick are shared out by side, units keep their order when one dies, routes read a point between two cells from the side's own end, and the core deployment areas (and the `mortar_duel_*` variants) are centred on their maps. `duel_crossroads` lists both sides' squads in the same order now.
Batch `b20261225-224752` (it also holds the seat check of `skirmish_seeded`: seat 1 to seat 2 won 9 to 7 Aggressive, 7 to 9 Balanced, 8 to 8 Defensive, 20 matches each): duel_crossroads, hangar_drill, angelfall_spaceport x baseline, cautious x seeds 1-3 (18 runs, 0 failed). Baseline p1 win 0.67 / 0.67 / 0.67, turns 8.7 / 8.7 / 5.7; cautious p1 win 0.67 / 0.67 / 0.67, turns 9 / 9 / 5.7.
Seats over 40 seeds of the duel (`b20261225-224845`): the utility AI on both, p1 win 0.53, value lost 419 to 435; the zone controllers (baseline), p1 win 0.63, value lost 274 to 353 (79 apart, standard error 48: within chance). Without deployment jitter (a game, not a harness run) both duels are exact mirrors and end in a draw.
Compare fitness only within era 17.

## Era 18 (field_map is a half-turn image, sw-mv0m.9) - the commit that adds this section
Outcomes do not change on purpose: none of the three batch scenarios uses `field_map`. `duel_crossroads` uses `crossroads_map`, `hangar_drill` inherits that map, and `angelfall_spaceport` has its own terrain list and no map key. The change is to `field_map` alone (scenario `ow_field`, and `ow_field_hills` through it), which this batch does not run.
Batches `b20261226-100427` (duel_crossroads), `b20261226-100443` (hangar_drill) and `b20261226-100459` (angelfall_spaceport): baseline and cautious x seeds 1-3 (18 runs, 0 failed). Baseline p1 win 0.67 / 0.67 / 0.67, turns 8.7 / 8.7 / 5.7; cautious p1 win 0.67 / 0.67 / 0.67, turns 9 / 9 / 5.7. These match era 17. Value lost (p1 / p2): baseline 310 / 387, 310 / 387, 66 / 147; cautious 318 / 397, 318 / 397, 65 / 147 (era 17 did not record value lost).
Compare fitness only within era 18.

## Era 19 (20 ticks per second, sw-ln92.1) - the commit that adds this section

Core and the arena run at 20 ticks per second instead of 10; every timing in the content is in seconds. Battles differ from era 18 from the first shot on, but not on average: 48 duels and 192 arena matches per rate show no difference beyond chance in first contact, first kill, length, shots, kills, damage or damage by archetype (`docs/design/mf1/03-cost-baseline.md`). Units count as arrived within a distance that shrinks with the tick. The metric `fire.first_kill_ticks` is now `fire.first_kill_s`, in seconds; other metrics named `_tick` or `_ticks` count twice as many ticks for the same time.

Batches `b20261230-130340` (duel_crossroads), `b20261230-130433` (hangar_drill) and `b20261230-130526` (angelfall_spaceport): baseline and cautious x seeds 1-3 (18 runs, 0 failed). Baseline p1 win 1.00 / 1.00 / 0.67, turns 9.3 / 8.7 / 5.7; cautious p1 win 1.00 / 1.00 / 0.67, turns 9.3 / 9.3 / 5.7. Three seeds are too few to read a side advantage from: the 48 pooled duels split 24 to 24.

Compare fitness only within era 19.
