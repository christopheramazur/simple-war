# sw-4fma: how to split sw-2080 (deployment zones)

Bead: sw-4fma (research for sw-2080). Owner answer: U1Q36 (`docs/design/u1/answers.md`, decision log 2026-12-16).

## Question

sw-2080 bundles four features: entry-direction zones, simultaneous placement, flank reserves and forward deployment. How does deployment work today, what would each part change, and how should sw-2080 be split?

## Answer

Split sw-2080 into three child beads, in order. The owner's answer leaves open the entry-to-edge mapping, the scenario-start zones, and what an overlap means for a squad's placement. Child 1 needs those answered first (see "Open" below). Child 2 is small, because simultaneous placement already exists for every battle's first Planning and only the joiner rule is still seat-ordered. Child 3 bundles flank reserves and forward deployment because both widen the same placement function (see "Why three" below).

| Order | Child bead | Covers | Depends on |
|---|---|---|---|
| 1 | entry-direction zones | Zone for a joining side from the way its commander entered the battle tile; stored on the engagement | — |
| 2 | simultaneous joiner placement | Remove the ascending "taken" chain for joiners in one Reveal; zones may coincide | 1 |
| 3 | flank reserves and forward deployment | Reserves arriving on a flank strip after a set turn; a placement tag that widens a unit's area | 2 |

## Evidence: how deployment works now

- **Battle start.** Every battle's first Planning is a deployment step when the scenario is `deployment: open` (`src/sim/battle/battle_deploy.gd`, `BattleDeploy`). Placements are hidden, simultaneous, and validated against the side's `deploy` rectangle (`validate`, `in_area`). They apply at Reveal in canonical order: players ascending, then squad ID (`BattleDeploy.reveal`, called from `battle_session.gd` around line 424). Squads may share a cell (Rules Spec §2.14), so overlap is already deterministic. Simultaneous placement is therefore built for the battle start.
- **Scenario zones.** Sides come from scenario data, e.g. `data/packages/arena/defs/scenarios.json:8-9`: side 1 at facing 0, `x` 0..24; side 2 at facing 32768, `x` 96..120. Overworld battles take these from `OverworldBattles.build`.
- **Joining late (the seat order).** `OverworldBattles.arrival_area` (`src/sim/overworld/overworld_battles.gd` ~277) picks the strip farthest from every squad already fighting: the scenario areas, then a strip along the top edge, then the bottom edge. `plan_arrivals` (~219) and `reinforce` (~127) resolve joiners ascending by player ID, and each later joiner counts earlier joiners' areas as taken. That chain is the "ascending-player-order rule" that U1Q36 replaces.
- **Entry direction is not kept.** The movement resolver emits `commander_moved` with `from` and `to` (`src/sim/overworld/overworld_movement.gd`, `resolve`), and an engagement stops the commander on the battle tile. Neither `OverworldBattle` (`overworld_battle.gd`) nor `OverworldBattles.build` stores the entry plot, so the direction is lost at the moment it is needed. Hex directions are `Hex.DIRS` (`src/sim/overworld/hex.gd:11`), six of them. A battle side's facing is a binary angle.
- **Reinforcements** already arrive into their side's area and accept a `{x, y, facing}` place (`place_error`, `default_spot`). Flank reserves would need a second area per side, not a new mechanism.
- **Forward deployment** has no hook. A `scout` legend archetype exists (`core_schema.gd:710`, `arena_schema.gd:229`), but it is a label that drives nothing about placement.

## Evidence: tests and checks run

- `hx godot check`: 0 errors, 399 scripts parsed (no changes made).
- `hx godot test --file tests/sim/test_overworld_arrivals.gd`: 6 of 6 passing, 74 asserts. Its test `test_two_joiners_in_one_reveal_resolve_ascending_with_distinct_areas` (line 73) is the one child 2 must change.
- `hx godot test --file tests/sim/test_battle_deploy.gd`: 14 of 14 passing, 76 asserts.

These are the baseline for the three children. No code was changed by this bead.

## What each part would change

1. **Entry-direction zones.** Store the entry plot on the engagement when `commander_moved` stops a commander on a battle tile. Map its direction to a zone (a new function beside `arrival_area`, using `Hex.DIRS`). Done check: a test where two joiners enter from opposite directions get zones on opposite edges, and a replay gives the same hash. Files: `overworld_battle.gd`, `overworld_movement.gd`, `overworld_battles.gd`, `hex.gd`, GDD 02 §2.4 and 03 §3.5.
2. **Simultaneous joiner placement.** Remove the taken chain in `plan_arrivals` and `reinforce`, so joiners from the same direction share a zone and place at once. Done check: swapping two joiners' player IDs leaves the Reveal hash unchanged, and both squads are placed. Files: `overworld_battles.gd`, `tests/sim/test_overworld_arrivals.gd`, `tests/sim/test_overworld_deploy.gd`.
3. **Flank reserves and forward deployment.** Add a second arrival area per side (the flank strip, entered after a set turn) and a placement tag that widens a unit's area. Both go through `arrival_area_of` and `place_error`, so they share one change. Done check: a reserve sent on turn N arrives on its flank at Reveal of turn N+1; a tagged squad is accepted inside the widened area and refused outside it. Files: `overworld_battles.gd`, `battle_deploy.gd` (`validate`), the schema for the tag, `data/packages/core/defs/`.

## Open (the owner's answer does not settle these)

- **Mapping six hex directions to battlefield edges.** The battle field is a rectangle with binary facings (UI snaps to 8). Which direction gives which edge, and what a commander that did not move (the defender) gets, is undecided.
- **Scenario-start zones.** Does U1Q36 apply to the first engagement's sides, or only to joiners? The scenario zones are fair-sided (`test_fair_sides`), and the answer may break that.
- **Overlap.** Squads may share a cell (§2.14) and Reveal order is canonical, so overlap is already deterministic. Whether a side may place a squad inside another side's zone is implied yes by "may overlap" but not stated. The GDD needs one sentence on it.
- **Flank timing.** The turn a flank reserve arrives, and which flank it uses, are open.
- **Forward placement.** How far a tagged squad may stand forward, and which units carry the tag.
- **GDD text.** GDD 02 §2.4 still gives the "farthest from squads" rule in "Joining late" without marking it for replacement, and the seat-order sentence is marked only as "being replaced". Child 1 must fix this text.

## Why three children, not four

The bead asked for 3 to 6, and the autopilot rules cap a research run at 3 follow-up beads. Flank reserves and forward deployment were folded into one child, because both widen `arrival_area_of` and `place_error`. If the owner wants them apart, that child is the one to split.

## Recommendation

File the three children in order with the dependencies above, and have the owner answer the open items before child 1 is claimed. Children 2 and 3 can be planned now, since their done checks do not depend on the open mapping.
