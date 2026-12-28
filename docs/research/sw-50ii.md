# sw-50ii: Why overworld attackers lose guard battles even at 2x Value

Status: research only. No game code was changed. Repro: `hx godot run res://src/tools/stranded_soak.gd --timeout 1800 --tail 400` (skirmish_great_cross, profile_utility on every seat, 80 turns, seeds 1 and 2).

## Question

In the soak, attackers win 22 of 73 guard battles (30%) even when their army has twice the guards' Value. What decides these battles?

## Answer

Two different mechanisms produce the losses. Neither is a balance number.

1. **Turn-limit losses (12 of the 29 seed-2 losses) look like standoffs.** An attacker's commander squad is likely to hold back when it sees no enemy and has other squads with it, because the leader gate then sets `safe` false. Fog hides the guards, so the commander does not advance; the guard holds the hex to the turn limit, which the soak counts as "held". The logs fit this: attacker squads sit on `hold` at x≈20–23 with the nearest enemy 100–137 tiles away for six or more turns. The gate is confirmed in code; that these held squads are the commanders' own squads is not yet confirmed (see below).
2. **Annihilation losses (17 of the 29 seed-2 losses) are whole-side wipes.** These are not yet replayed. The soak prints per-squad lines only for turn-limit battles, so the mechanism here is unmeasured.

The attention rotation that the bead's repro notes suspected is ruled out: `profile_utility` sets no `attention`, so every squad gets orders each turn.

## Evidence

- **Outcome counts.** Seed 2: won 10, lost 29 (annihilation 17, turn_limit 12). Seed 1 is derived by subtraction from the total: won 12, lost 22. Total won 22, lost 51. (`stranded_soak.gd:64-80`; output in `%TEMP%\sw50ii_soak.txt`.)
- **Fog filters what the AI sees.** `BattleProjection.observe` builds each side's view with `BattleSight.of` (`src/api/battle_projection.gd:47-53`). A squad is visible to a side only if it is that side's own, or it is on the field and the side has it in sight (`src/sim/battle/battle_sight.gd:16-29`). So the attacker's `obs["squads"]` lists only the guards it can see.
- **The leader gate.** The commander's own squad is a leader (`src/api/profile_controller.gd:251-256`). In `UtilityBattle.orders`, `safe` is `own >= enemy * leader_margin` when an enemy is in sight, and `mine.size() == 1` when none is (`src/api/utility_battle.gd:164`). A leader that is not `safe` skips every zone and enemy option (`:167-168`, `:175-176`). A leader's fall-back also needs an enemy in sight (`:192`); the generic fall-back on heavy losses (`hurt`, same line) does not. With several squads and no visible enemy, `safe` is false, so the leader's only choice is `hold`.
- **Standoff log.** Seed 2, eid 30064771072 (turn_limit, t=57–63): attacker squads at x=23 all alive, HP lost 0, `order=hold`, nearest enemy about 134 tiles. The guards sit at x=157, also on hold. Both sides hold for six turns; the guard keeps the hex.
- **Annihilation rule.** A side is out only when it has no fielded squad and no benched one (`src/sim/battle/turn_resolution.gd:91-104`). A living squad on hold therefore keeps its side in, so an attacker can only lose by annihilation once every squad is dead. Turn limit decides the rest (`:128-129`, `_leader` at `:141-154`; a tie is a draw, which the soak counts as held).
- **Battleforce cap.** Only the battleforce fights; the default cap is 4 squads (`src/sim/overworld/overworld_rules.gd:18`, applied at `:182`) and the value cap is 0, meaning none. The per-battle attacker counts in the log are 3 in the turn-limit cases shown; the total count mixes seeds, so it is approximate.
- **Gear favours attackers.** War Chest gear goes to attackers only; guards get none (`src/sim/battle/battle_setup.gd`, spawn around lines 94–150; `WarChest.gear` at `src/sim/overworld/war_chest.gd:319`).

## Could not be settled

- **Non-commander holds.** The other attacker squads also show `hold` in the turn-limit logs, and the leader gate does not explain them. Their zone and enemy options must be scoring zero or below; the scored values were not logged.
- **Per-squad confirmation of the leader gate.** Whether each held squad is a commander's own squad was not checked against `_leaders`.
- **Value totals.** Attacker Value fielded versus guard Value per battle was not measured, so the 2x premise is untested here.
- **Annihilation losses.** Not replayed (no per-squad log).
- **Pressing.** `_pressing` only fires in the last `commit_turns` turns; the overworld battle turn limit was not read, so its effect is unknown.
- **Seed 1 per-battle lines** are missing from the output file; only the totals are reliable.

## Recommendation

Do not tune `leader_margin` or the weights yet. A tuning change would move the numbers without showing which gate causes the holds, and sw-mz4b would be tuning the wrong thing.

1. **Probe the holds (sw-d682).** Log, for each attacker squad in a lost guard battle, whether it is a leader, whether `safe` is set, how many enemies it sees, and the best scored option. Done when one turn-limit battle shows which gate produced each `hold`.
2. **Decide the no-contact rule (sw-ujgs, owner decision; labelled `needs-human`).** The utility doc comment says a commander stays back "alone, while no enemy is in sight". The code follows that comment, but it holds a multi-squad army with no contact too. Whether a commander should advance into an unseen hex is a design question for the GDD; sw-mz4b depends on the answer.
3. **Measure the Value fielded (sw-yqd6).** For lost battles, record attacker squads and Value fielded against the guards' Value and the battleforce cap. Done when the bead has a table that confirms or rejects the 2x premise.

sw-rji8 and sw-c5p9 should wait for sw-d682 and sw-ujgs.

## Update (sw-d682)

The probe is in `docs/research/sw-d682.md`. The leader gate is confirmed for commanders at the start of a battle, and follower holds are negative scores. The standoff example in Answer 1 (eid 30064771072) is not a gate decision: its battle gets no utility orders after battle turn 1, so it is not evidence for the no-contact rule. Treat the 12 turn-limit standoffs as unexplained until the follow-up bead settles that.

## Result (sw-yqd6)

Measured attacker Value against guard Value per guard battle in the stranded soak: the 2x premise is rejected for lost battles (no lost battle reached 2x; lost total 0.97x). Table and caveats: `docs/research/sw-yqd6.md`.
