# sw-l5re: re-hiring after losing every commander, and why the last two sides never meet

Research for sw-c5p9 items 3 and 4. Nothing in the game code was changed; the throwaway probe used for the measurements was deleted before this commit.

## Answer

**(a) Can a player with no commanders hire?** Yes, by the rules and in the sim. The GDD does not say they are eliminated.
- `02 Rules Spec.md` §2.9 (Owner actions) lists **Hire** as an owner action: "a feature's owner may use it without a commander" (U1Q24). The 2026-12 quality pass says hiring used to need a commander on the hex and was made remote for that reason.
- `03 Data Model.md` (win condition, `elimination`) says a team wins when every commander of all other teams is defeated. It says nothing about a side with zero commanders being out. So such a side stays in the match. The GDD does not say what happens when it cannot hire (no owned village offers a hire, or no Value). That is a rule gap, filed as an owner question.
- The sim follows the GDD: `tests/sim/test_overworld_remote_hire.gd::test_a_commanderless_player_hires_one_back` passes (6/6 in that file).

**(b) Why do the two surviving sides never move toward each other?** Not settled at the mechanism level, but the measurements narrow it a lot.
- In the soak's own output (seed 2) the two sides left alive are players 1 and 3. Players 2 and 4 have zero commanders from about turn 20 to 30 and never hire again.
- Players 1 and 3 never see a foe. The AI's observation showed 0 hostile commanders or detachments at every sampled turn (every 5 turns, both seeds, all players). So no "attack" or "close on a seen foe" candidate ever exists.
- Their exploration plateaus. Seed 2 explored share: player 1 is flat at 15.1% from turn 45 to 80, player 3 at about 15.2%. Over the same turns player 1 hired about 100 commanders and moved commanders about 100 times every 5 turns, so the commanders are busy but not exploring.
- The closest living commanders of the two live sides stay at 63 hexes from turn 50 to 70, then 78–79 at turns 75–80.
- The soak's seed-1 run is the same pattern: all four players stay in the match, with the closest pair at 63 hexes at turn 80 in the probe.

**Code reading that fits this.** In `src/api/utility_overworld.gd` `plan()`:
- The search fallback (`_search`: the last-seen enemy first, then the nearest unexplored hex) runs only when no order was chosen **and** `ctx["foes"]` is empty. It cannot be the cause of the stall, since no foe was ever visible. The **ruling-out** is worth keeping: the first suspicion (a visible foe disables search) is wrong.
- A commander standing on an own village with a hire or recruit option and enough Value gets an activity candidate whose route is empty (`_order`), and the hire candidate has no room check. So a commander can keep hiring at the same village turn after turn, and each such order is chosen before explore or search gets a turn.
- The exploration term is capped at `target_pct` 60 (`_predict`), but the measured share is 15%, so the cap is not the cause.

**Hypothesis (sw-z9io): refuted.** It said that every turn the hire or recruit activity at an own village outscores explore, so `_search` never runs. The measurement below shows no hire order is ever chosen, and the search fallback is blocked for a different reason.

## Evidence

- Soak (`hx godot run res://src/tools/stranded_soak.gd`, skirmish_great_cross, seeds 1 and 2, 80 turns, full run exit 0). Seed 1: halted 33 (all `army_full`), detachments 88, guard battles won 12 / lost 63, `commanders_alive` {1: 38, 2: 93, 3: 80, 4: 60}. Seed 2: halted 95 (`army_full` 22, `commander_lost` 73), detachments 123, guard battles won 9 / lost 51, `commanders_alive` {1: 60, 3: 48}, zero for 2 and 4. The first attempt exited 1 with a truncated log, because an orphaned run from a killed task wrote the same file. I stopped that process and reran; the figures above are from the clean run.
- Probe (throwaway, per player every 5 turns, seed 2): players 2 and 4 show `cmds=0 hires=0` from turn 25 to 80. Player 1 `hires=106`, player 3 `hires=78`.
- Hire rate: `commander_hired` 184 events in seed 2. The number of commanders is not capped: a side reaches 60–106 commanders in 80 turns. The GDD dropped the per-turn buy cap (U1Q35), but says nothing about hire volume.
- Tests run: `test_overworld_remote_hire.gd` 6/6, `test_utility_guard_margin.gd` 4/4, `test_overworld_victory.gd` 6/6. `hx godot check` was not rerun for this docs-only change.

## Measured (sw-z9io)

Throwaway probe, since deleted (it counted the branch of `UtilityOverworld.plan` that chose each order). Setup: skirmish_great_cross, seed 1, four `profile_utility` sides, 40 turns, counts per 10-turn window.

- **Explored share at turn 40:** player 1 6.9%, player 2 10.7%, player 3 8.6%, player 4 7.8%. The 14% and 6% in the follow-up below were not reproduced.
- **Order kinds, turns 31 to 40 (seed 1):**

  | Player | explore | cache-away (economy targets) | convert (activity) | fight | hire |
  |---|---|---|---|---|---|
  | 1 | 3 | 48 | 0 | 8 | 0 |
  | 2 | 51 | 16 | 0 | 0 | 0 |
  | 3 | 52 | 7 | 0 | 0 | 0 |
  | 4 | 19 | 13 | 8 | 0 | 0 |

  No player chose a hire order in any window. Across the other windows, `convert` appeared at 1 to 8 orders per window. Search was not counted in the final probe, so its share is unknown.
- **Why explore loses:** the best explore score is about 0.0001 to 0.0024 per unit of travel, while a `convert` or cache/take order scores about 0.01 to 0.08. Explore runs only when no economy candidate is left, and `_search` runs only after the best candidate fails to produce an order. So on this map a commander keeps taking cache and take targets, and it explores rarely.
- **Unexplained:** the `-here` count (a target on the commander's own plot) was zero in every window, so no commander ever chose a site it already stood on. This run does not show whether commanders reach their cache targets or whether candidates exclude the own plot. A probe that logs arrivals would settle it.

**Real cause (on current main):** explore's gain per unit of travel is one to two orders of magnitude below the economy candidates (cache, take, convert). Explore only runs when those are exhausted, and the search fallback is gated on that. Fixing this changes how the AI trades economy against exploration, which the GDD does not settle, so it is a design call and not a bug fix.

## Could not settle

- Why players 2 and 4 never hire in seed 2. Possible gates are no owned village with a hire option left, the hire price above `KEEP_SHARE` of their Value in `owner_buys.gd`, or no Value. The probe did not record these; a targeted probe would.
- Why no commander ever chooses a target on its own plot (the `-here` count stayed at zero). See Measured (sw-z9io).
- Whether the 63-hex distance is a fog effect or simply map size. The probe cannot separate the two.

## Recommendation

1. **Item 3 of sw-c5p9 is mostly already on main.** A commander-less side can hire, and a test covers it. What is left is a stall in seed 2 (players 2 and 4), which needs the diagnosis in follow-up 3.
2. **Item 4:** measure which order kind each commander gets before changing the AI (follow-up 2). Then let search or explore run when the best order is a repeat activity at a site the player already holds.
3. **Owner question** (follow-up 1): what a side with no commanders is, and whether hiring without a cap is intended.

## Follow-ups filed

- **sw-vczn, owner question** (`needs-human`): whether a side with no commanders stays in the match, and whether unlimited hiring is intended.
- **sw-z9io, sides never meet**: count order kinds per commander per turn, then make the AI explore or search when its best order repeats an activity at an owned site. Done check: a test in `tests/sim` runs skirmish_great_cross seed 1, four `profile_utility` sides, 40 turns, and every player's explored share is at least 25%. The current share at turn 40 is about 14% for player 1 and about 6% for player 3. **Result: blocked.** The activity hypothesis is refuted; the real cause is in Measured (sw-z9io), and the fix is a design call.
- **sw-libn, commander-less side stalls**: find which gate stops players 2 and 4 from hiring in seed 2. Done check: a test reproduces a commander-less side with an owned hire village and Value, and it hires within one turn.
