# 3. Data Model

Gameplay lives in data, never in scenes (AGENTS.md §5). Official content ships in the same package format as mods (R6Q26). The old `data/defaults/*.json` is archived in `History/data/defaults/`. It used the factions Human, Xenos, Chaos and "Concord", none of which match the setting, and its item IDs dangled. It gets rebuilt from this model: the Humanity Duel roster first, then Angelfall content (R8Q12).

## 3.1 Archetype templates (R5Q17, R6Q18)
- **What an archetype is:** a template, the designer's sense of the word ("an infantry archetype with x variants"). It is not an ECS storage table.
- **Inheritance:** a template has a parent plus overrides, at most **3 levels deep**. Cycles are checked.
- **Load and spawn:** at load, every template is flattened into an immutable template table that records provenance (where each value came from). At spawn, the values are **copied** into the runtime stores. There is no live inheritance.
- **Library:** a repository of archetypes is a goal in its own right, used both for composition and for communication.

## 3.2 Unit (per model) (R5Q8)
| Field | Notes |
|---|---|
| Hit Points | Base HP; temporary HP is a separate layer |
| Defensive Profile | Evasion, Block (chance + amount), Resistances, Flat DR, % DR, Floor per damage type, healing and Absorption, other typical stats (R5Q7, R7Q1) |
| Size Class | `small`, `medium` (default), `large`, `huge`. Sets the unit's separation radius (ruleset `separation_m`; 0.4, 0.6, 1.2, 2.4 m; Rules Spec §2.14 Separation and coherency) |
| Footprint, hit shape | The ground a unit stands on, and the shape a shot hits (Rules Spec §2.16 Footprints; built, sw-ln92.3): `"footprint": {"parts": [{"shape": "square", "size_m": 1}]}`, with shapes `square` (lined up with the map), `turning_square` and `circle`. One part is the usual body. Default: the ruleset's `movement.footprint_shape` and `movement.footprint_m` by size class (0.75, 1, 1.5, 2 m). `hit_shape` has the same form and defaults to the footprint. The ruleset's `movement` block holds the other numbers of the momentum model (`model`, `clear_ground_m`, `pull_per_s`, `lag_slack_m`, ...), each described in `core_schema.gd`. A ruleset that turns the model on has to have them all; the code holds no fallback. What happens where enemies meet is the ruleset's `bodies` block (Rules Spec §2.16 Bodies meeting; sw-ln92.4): `blocking`, the table `meeting`, `push_resist_pct` by size class (the arena's melee push reads it too; it was `melee.push_resist_pct`), and what pushing costs a route. A unit's `weight_band` stands in for its size class there Several parts (built, sw-ln92.5): `"footprint": {"parts": [{"size_m": 1, "count": 9}], "link": "chain", "link_m": 0.9}`; `link` is `chain` or `loose` (with `spread_m`), `solid: false` blocks nobody, `narrow_m` is the narrowest ground it gets through |
| Movement Profile | Movement types and speeds, acceleration, deceleration, turning rate; feature cost tables (R6Q8) |
| Offensive Profile | Base proficiencies plus equipped weapon stats; fire modes, reload cycles (R6Q8) |
| Traits | |
| Equipment | Per-unit gear (R3Q7); items in War Chests override a unit's weapon or defense, or add bundles |
| Tags | e.g. `leader` (R6Q5) |

## 3.3 Squad (command unit) (R5Q8)
| Field | Notes |
|---|---|
| SIMPL pools | Stamina, Instinct, Morale, Prowess, Legend. Each has a starting value, neutral value, drift rate and sensitivity profile; band ranges can be bespoke (R5Q3) |
| Registry pools | `pool` templates (sw-l1su.3): `scope` (squad or handler: one per player, shared by its squads), `capacity`, `start`, `regen_per_turn` from `from_turn` (default 2), display `shown_as` and `marks`. The pool registry is the five SIMPL pools then these, sorted by ID; a pool may not reuse a SIMPL name. A battle keeps only the pools its ruleset lists in `pools`. They have no drift, neutral or band events. |
| Total Hit Points | |
| Formation Profile | Formation, coherence, stance or mode. Spacing (U1Q10, U1Q37), and a coherency radius per formation (U1Q29; default (U1Q37): half-width + 4 m) that bounds units' firing positions (Rules Spec §2.15) |
| Behaviours | `behaviours`: per battle order (`hold`, `move`, `attack_move`, `attack`, `fall_back`, `withdraw`), a behaviour template ID (Rules Spec §2.15; U1Q12, built sw-txnj.9). Inherited and merged like any map. Unset orders, and components a behaviour leaves out, use the default behaviour (today's closing to fire); core `humanity_squad` names `line_attack_move` and `line_attack` |
| Fire discipline | U1Q15, U1Q17, U1Q18, U1Q37 (sw-pd2l.5): ruleset `fire.policy` is `prowess` (default since sw-pd2l.7), `nearest` or `focus` (Rules Spec §2.6); `fire.discipline_pct` (default 58) and `fire.coordination_pct` (default 90; sw-8aek retune from 70, see Rules Spec §2.8). Squad template `fire` object: `discipline_pct` and `coordination_pct` (0–100), `datalink` (bool; ignores efficacy, so coordination stays at its value). Stats `squad.fire.discipline_pct` and `squad.fire.coordination_pct` (effects may modify them). Content: `hf_militia` discipline 30; `cr0_patrol` coordination 100 with `datalink` (Rules Spec §2.8 Prowess) |
| Keywords | Static (R6Q9) |
| Statuses | Transient, produced by the effect language (R6Q9) |
| Value | Recruitment and scoring value; may later split battleforce value from purchase value (R6Q15) |
| Capture Rate | Contesting objectives; human infantry default 10 (R6Q10) |
| Abilities | Including Detection and Concealment sources, readying behaviours |
| Units | Composition; a `leader`-tagged unit is validated at instantiation (R6Q5) |

**Retired:** the old Statline, `weapon_skill` and Baseline Competence (R3Q7, R5Q8).

**Specified for Round MF1, not built** (Rules Spec §2.16; field names are settled when built):

| Where | Field |
|---|---|
| Unit | Body plan: parts with shapes and links; an optional separate hit shape (MF1Q2, MF1Q8). Weight band (MF1Q7). Handling stats: recoil control, bracing, Stamina drain (MF1Q1, MF1R7) |
| Movement profile | Way of moving: what it steps over, climbs, flies over or flows through, beside costs, acceleration and turning (MF1Q8). Fields (built, sw-ln92.5): `crosses` (`[{height_m, opening_m, cost_pct}]`, asked of a terrain feature's `height_m` and `opening_m`; the cheapest that fits counts, and an explicit `terrain_cost_pct` wins), `cruise_m`, `can_fly`, `uphill_speed_pct_per_level`, `falls`, `weight_band` |
| Weapon and fire mode | Recoil, settle time, caps on aim error, firing arc and how fast it swings, mounted, braced, stabilised, charge-up time, projectile size (rifle rounds 0.1 m; MF1Q10, MF1R4, MF1R7). Built (sw-ln92.6): `handling` on weapons and units, scaling the ruleset's `fire.aim` (skills as `[empty, Neutral, full]` triples, support factors, caps), and `interval_s` between the shots of a mode. Built (sw-ln92.7): `round_m`, how wide a round is (default the ruleset's `fire.round_m`, 0.1), `handling.lane_act_pct`, how long acting on a blocked lane takes with the weapon, and the ruleset's `fire.lanes` for everything else about lanes. Built (sw-ln92.8): the ruleset's `fire.arrange`, how a squad arranges itself and what a clear lane is worth to it in metres of walking. `overfly_m`: how far past its range a direct shot that misses flies on, and can still hit (default 0) |
| Ruleset | 20 ticks per second, with every timing in seconds (MF1Q4, built: `cooldown_s`, `reload_s`, `turn_s`, `deploy_s`, `landing_s`, `react_s`, `cadence_s`, `demolish_per_s` and so on); a switch per new system while it is being built; the weight-band table; the table of what follows a friendly hit (MF1Q3); coordination, idle and yield numbers; the route cost of unknown ground |
| Battle format | Whether battles have fog of war (`fog`, MF1Q11); without it the ruleset's `fog.enabled` decides |

## 3.4 Effects, bundles and abilities (§2.13)
- **Stat registry:** derived from the schemas. Each stat has a glossary name, unit, rounding, min/max and scope (unit or squad). Every stat the rules use has a data field with a default; for example, a reaction's cost is the ability's `activation.costs.instinct` (stat `ability.activation.costs.instinct`).
- **Effect:** `op`, `target` (selector), `magnitude` (constant, or per stack plus a stack source), `condition`, `duration` (time, distance in hexes, or a campaign bank), `stacking` (refresh, stack, independent or strongest; per source or per target), `tags`, `source`. Optional flags such as `restores`.
- **Bundle:** a named list of effects. Statuses, items, traits, features, zone conditions and Ruin effects are bundles. Bundles are package templates: referenced by ID, inheritable, schema-validated.
- **Accumulator:** starting value, value, step size, counted event, threshold, reset condition.
- **Ability:** a bundle plus an activation: costs, cooldown, charges, ready time, range, targeting, toggle.
  - **Activation fields:**
    - `timing`: order or reaction.
    - Costs: `costs` (per pool, paid on use) and `upkeep_per_s` (per pool, while a toggle is on). Any registry pool. A plan whose ability costs overspend a handler pool is refused as a whole.
    - `auto_off_band`.
    - Limits: `cooldown_s`, `charges`.
    - Readying: `ready_s`, `readying_prowess_per_s`, `readying_pool` (the pool readying sinks, default Prowess), `lose_on`.
    - Targeting: `range`, `targeting` (none, self or squad; point is not supported yet), `toggle`.
  - **Detection source** (R7Q4): a toggle whose bundle raises the squad stat `detection_radius`. Instinct efficacy scales the radius. Zero upkeep means it is on by default.
  - **Concealment source** (R7Q4): a toggle whose bundle raises the squad stat `concealment_pct`. Terrain uses the `on_feature` condition; activities use the `moving` and `firing` conditions. Instinct shifts the result. Zero upkeep means it is on by default.
  - **Reactions:** abilities with reaction timing. Their bundles use the `order` operation (hold, fall_back or attack).
  - **Readied state** (R7Q3, E3Q6): ready time; what the state does; how long it lasts; the conditions that lose it; Prowess Vacuum while readying.
  - **Auto-off defaults** (R8Q2): the band that breaks the effect (default Broken), plus player-overridable rules.
- **Behaviour** (`kind: "behaviour"`, U1Q12, U1Q29; built sw-txnj.9): `{"name": ..., "text": ..., "components": [{"c": "firing_position", "extra_m": 3, "stand_off_m": 5}, {"c": "leash", "chase_m": 25}, ...]}`. Components come from the closed vocabulary in Rules Spec §2.15 (`DataSchema.BEHAVIOUR_COMPONENTS`): `firing_position(coherency_m | extra_m, stand_off_m, cadence_ticks, hysteresis_s)`, `keep_distance(min_m, max_m)`, `leash(chase_m)`, `fire_on_move(allow)`, `stand_while(firing, reloading)`, `separate(radius_m)`. An unknown component, an unknown parameter, a wrong type, a repeated component, `coherency_m` with `extra_m`, or `min_m` above `max_m` fails package validation. `BattleRules` compiles them to packed `bh_*` arrays indexed by squad template × order (`bh_at`); a parameter left out takes the default.
- **Ruleset `fire` block** (U1Q15, U1Q37): `"fire": {"policy": "prowess", "discipline_pct": 58, "coordination_pct": 90}` in the `standard` ruleset (coordination retuned from 70 in sw-8aek, see Rules Spec §2.8). `fire.policy` is built (sw-pd2l.4): `prowess` (default since sw-pd2l.7), `nearest` or `focus` (kill priority at full quality, Rules Spec §2.6 Fire distribution); an unknown id fails package validation (`DataSchema.FIRE_POLICIES`). `prowess` (Rules Spec §2.8 Prowess) and the two percentages are settled (U1Q37). The default is `prowess` since sw-pd2l.7 (baseline era 14), after the Pressure Lab sweep (D6) (U1Q33). Squad templates override the two percentages. The per-unit accumulators `acc_focus` and `acc_coord` (beside `acc_hit`) are runtime state, not data.
- **Tags:** a moddable registry with glossary entries.
- **Banks:** per profile and namespaced; cross-campaign reads are declared in the manifest.

## 3.5 Battle and campaign content
- **Scenario:** battlefield, deployment, zones, victory conditions, scoring mode (primary and tiebreaker), turn limit, and end-of-battle hooks (R7Q5, R7Q6).
  - **Deployment** (U1Q9, U1Q30, U1Q31; Rules Spec §2.4 Deployment): `deployment` is `open` (default: sides place their squads in their areas before turn 1) or `fixed` (no deployment step) (U1Q30). Each side's `deploy` rectangle is where it may place.
  - **Placed squads** (U1Q31, sw-tdz):
    - **Storage:** the scenario's `placed` list, entries `{side, squad, x, y, facing?}`; `facing` defaults to the side's.
    - **Inside the area:** a placed point must lie inside its side's deployment area.
    - **Dealing:** unplaced squads deal evenly over the rest of the area; placed ones go to their cell, or the nearest one they can enter.
    - **Overworld battles** ignore `placed` (a map's `battle_scenario` lends terrain, zones and areas only). A side joining one later lands on the edge its commander entered from (GDD 02 §2.4, U1Q36); that rule is in the code (`Hex.EDGE_OF_DIR`), not in data.
    - **Planner:** the AI planner reads positions from the battle state after deployment, not from `placed`.
    - **Validation:** two entries on one cell, or a squad placed twice, are refused.
    - **Defaults, not pins:** placed entries are the squads' automatic places, which the player may move in deployment; `locked: true` pins one.
  - **Flank reserves and forward deployment** (sw-2080.3; Rules Spec §2.4): the ruleset's `flank_reserve_turn` (int, 0 = off; core 2) opens each side's flank strip to its reinforcements from that battle turn; a squad's `deploy_forward_m` (fixed metres, default 0; core scouts and marksmen 30) widens its placement area toward its side's facing. The flank strip's position is a code rule (`OverworldBattles.flank_area`), not data.
- **Zone:** decay, threshold, buffer, scoring VP, and magic condition (Law, Ruined or Null) (R7Q5, R4Q21).
- **Hex feature** (`hex_feature`): activities, production output and options, sight radius, controllability, garrison or guard, and interaction kind (stable or uncertain) (R4Q12, R5Q10, R6Q14).
  - **Fields:** `move_cost` (added to the map's base cost), `impassable`, `sight` (hexes), `controllable`, `interaction`, `activities` (refit, recruit, battle, convert, hire), `value_per_turn`, `cache_value` (picked up once, then removed), `guard` (neutral squads), `activity_cost` (Value per activity), `converts_to` (required by the convert activity), `recruits` (squad and Value cost per option; goes with the recruit activity), `hires` (commander template and Value cost per option; goes with the hire activity: the new commander arrives on the hex with its own squad and starting army, sw-kys.2), `refit_cost` (Value per unit restored), `produces` (a squad or an `item` with a `count`, `turns` per batch, Value `cost`; the owner selects one), `dispersal_turns` (a guard a commander with no battleforce disperses for this many turns; 0 = never), `choices` (answers to its offer), `items` (an item cache: item and `count` pairs, picked up once, then removed), `battlefield` (scenario its battles use), `bundles`.
  - **One of each per plot:** a plot holds any number of features but at most one instance of each template. Template IDs are global, so core hex features are prefixed `hex_`.
  - **Fields (U1Q37):**
    - **Drawing only** (U1Q20–U1Q22; the rules never read them): `layer` (`ground`, `path` or `site`; default `site`), `draw_order` (int, ground and path stacking; default 0), `layout_priority` (int; sites with higher values take the first slots; default 0), `connects` (hex features a path joins besides itself; empty = only itself), `color` (six hex digits; the war room's hex colours, new with the hex view).
    - **Owner actions** (U1Q24): `owner_actions` (a closed list: `buy`, `hire`, `rally`, `output`; default `["rally", "output"]` for features with `produces`, else empty), `sells` (item options, `item_option`: `item`, `count` (default 1), `cost`), `remote_markup` (percent added to a remote buy; default 25, rounded up), on each `recruits` entry, `growth` (U1Q35: squads of it added to the feature's stock each owned turn; default 1; 0 = none) and `turns` (work units an investment takes when there is no stock; default 2; 0 = none). A feature listing `buy` needs `recruits` or `sells`. Core data: the village and the barracks allow `buy`, `rally` and `output` (and `hire` where they list `hires`); the supply depot allows `buy` and sells one camo netting.
    - **Sight** (U1Q26): `sight` counts hexes beyond its own hex (default 0 = its own hex only). It counts only while the feature is owned. `survey` (hexes beyond that at which it makes out ground and landmarks), `vantage` (hexes of sight it adds to whoever looks from its hex) and `landmark` (whether it can be made out from survey range; ground and paths always can) are GDD 02 §2.9's.
    - **Names:** `names` is the name pool its hex is named from (none = the hex goes by its nearest named neighbour).
- **Commander** (`commander`): `movement_points` per turn (same units as move costs), `sight` (hexes), `survey` (hexes beyond sight, default 0), `claim` (hexes around its path in which it takes what nobody holds, default 0), `names` (the name pool; none = its own `name`), `squad` (its own squad in battles), `army` (starting squads besides its own), `army_cap` (squads besides its own, default 6), `tags`, `icon`. Abilities and battleforces arrive with sw-o1m.2.
- **Commander trait** (`commander_trait`, sw-l1su.40): a commander's personality, named by the commander's `trait` and shown on its card: `name`, `text`, and `battle` (utility battle params `run`, `fall_back_pct`, `outcome_weight`, `leader_margin` for the squads of that commander's army). Core ships Fortress (Field commander), Hit-and-Run (Outrider) and Opportunist (Siege captain). Only a controller profile whose battle params set `commander_traits` plays by them, under its own `squads` overrides; it is an AI option, not a rule.
- **Name pool** (`name_pool`, quality pass 2026-12): `names`, dealt in an order of the match seed, each once and then again with a number. With `endings`, a name is one of `names` plus one of `endings` ("Ash" + "ford"), so a short list gives hundreds. Core: `names_officers` (57) and `names_frontier` (406).
- **Band** (`band`, U1Q27; sw-63wt.2): the kinds of commander-less squad groups. A package without the two core kinds gets them built in (garrison sight 1, caravan sight 3, both 30 points).
  - **Fields:** `name`, `sight` (hexes), `movement_points` (per turn, the same units as move costs), `payload_stats` (which overworld stats its payload may raise: `sight`, `movement_points`), `caps` (stat → most its payload may add), `icon`.
  - **Core kinds:** `band_garrison` (sight 1, 30 points, payload raises nothing) and `band_caravan` (sight 3, 50 points, payload raises `sight`, cap +2). A caravan keeps pace with the field commander it feeds.
  - **Overrides:** a map's `detachment_sight` and `convoy_movement` still override the garrison's sight and the caravan's movement points when set. No core map sets them: the band template is the one source.
- **Overworld contributions** (`overworld` on a squad or an item, U1Q27, U1Q34: a caravan's sight is its base plus these, halted or moving): stat → amount, e.g. `{"sight": 1}`. A band whose kind lists the stat in `payload_stats` adds the contributions of its squads and their equipped items, summed in squad-ID order and capped by its `caps`. Each equipped copy counts (a stack of two adds twice). Chest items carry nothing. Core data: `scout_team` and `marksman_team` carry `{"sight": 1}`.
- **Where shots leave** (Rules Spec §2.6; all optional, in metres and degrees):
  - weapon `muzzle {forward_m, side_m}`: from the weapon's place on the body to where its shots leave (side: to the right). `arc_deg`: how far it covers, centred on its rest direction; none is all round.
  - unit `mount {forward_m, side_m, facing_deg, arc_deg}`: where the weapon sits, which way it rests, and how far the body lets it swing.
  - squad `members[].facing_deg`: which way that member looks, from the squad's facing.
  - fire mode `speed_mps`, `arc` (direct or lobbed), `spread_mrad` (else worked out from `accuracy`), `meets` (whether its shots can collide in the air).
- **Item** (`item`, R3Q7, R4Q10): `name`, `text`, `icon`, `tags`, `value`, and one slot: `weapon` (replaces the unit's), `defense` (replaces the unit's) or neither (a kit). `bundles` apply to the carrying unit. `fits` lists unit template IDs, unit tags or squad factions that may carry it (empty = any).
- **Term** (`term`, GDD 07): `name`, `text` (English fallbacks for `term.<id>.name` / `.text`), `category`, `aliases`, `see`, `decisions`, `context` (`stat:<id>`, `pool:<name>`, `bad_hit`, `band`, `units`) and `lower_is_better`. The source of glossary tooltips.
- **Battleforce preset** (`battleforce_preset`): `name`, `prefer` and `avoid` lists of squad features (legend archetype, doctrine, keywords) for auto-fill (R2Q1).
- **Map template** (`overworld_map`): seeded generation passes (R3Q13).
  - **Grid:** pointy-top hexes in a `width` × `height` rectangle of "odd-r" offset coordinates (`col`, `row`; odd rows shifted half a hex right). Maths runs in axial coordinates.
  - **Movement cost:** `base_move_cost` (default 10) plus the plot's feature costs, at least 1. Commanders' movement points use the same units.
  - **Passes**, in order: `fill`, `rect`, `place`, `line` (a hex line between two plots) and `scatter` (`count` seeded picks, with `avoid` features and `spacing`). `owner` pre-assigns a controllable feature.
  - **Battles:** `battle_scenario` is the default battlefield. A scenario used this way supplies terrain, zones, victory and two deployment areas; its listed squads are ignored.
  - **Battleforce caps:** `battleforce` (`squads`, default 4; `value`, the most total strength, 0 = no limit).
  - **Bands:** `detachment_sight` and `convoy_movement` are optional overrides of the `band_garrison` sight and the `band_caravan` movement points (unset = the band template's: 1 and 50 in core).
  - **Names:** `called` on a start or a `place` pass names that hex (or that start's commander) instead of the pool.
  - **Site placement** (U1Q21; U1Q37): a `place` pass may carry `at`, `[x, y]` in thousandths of the hex radius from its centre (y down), inside its hex: the pointy-top hex of circumradius 1000 (`Hex.point_in_hex`, apothem 866), so a point outside it is a load error (sw-63wt.8). It pins that site there instead of its slot. On a mirror map the partner's `at` is the half turn, negated (checked on `skirmish_mirror`). Only `place` passes carry it. Drawing only (`OverworldRules.layout_at`).
  - **Win condition:** `elimination` (default false) makes the map a skirmish. When every commander of all teams but one has been defeated, that team wins; if the last commanders of every team fall together, the game is a draw. The outcome reads from player 1's view (won, lost or drew) and names its `winner` (0 for a draw). Story maps end through their triggers' `end_mission` instead.
  - **Mirror maps:** `mirror` (default false) makes a fair two-player map. Every pass except `fill`, and every start, is repeated on the hex rotated 180°, with players 1 and 2 swapped (and 3 and 4, for four-corner maps), so authors write one half. A scatter's `count` is per side. The height must be even, which makes the rotation an exact hex symmetry (distances are preserved).
  - **Starts:** `starts` lists each player's starting commanders (`player`, `commander`, `col`, `row`). A match's players are those with a start or a pre-owned feature.
  - **Large maps** (sw-f7ud): `skirmish_great_cross` is 256 × 256 for four players: corner homelands behind mountains, two forted passes each, around a rich, guarded cross. `.hx/tools/maps/great_cross.py` writes it; edit that, not the JSON. Its low `base_move_cost` (7, so a road hex costs 2) is what makes the distances playable. Work per turn, hover or redraw must scale with what is known, owned or on screen, never with the number of plots.
- **Battle map** (`battle_map`, O1Q5 as revised by O1Q11; in play, sw-ll4.2): a battlefield, separate from the scenario so one map serves several scenarios. It is an ordered list of shapes with explicit coordinates, the same idea as the overworld's passes, so an empty map is valid and every entry can carry its own properties.
  - **Size and base:** `width` × `height` in 1-metre cells, origin top-left, `y` down. `base` is the feature every cell starts as.
  - **Art (sw-kys.3):** drawing-only fields naming a package asset (`"pkg:id"`, or a bare id: the last package in load order with it wins). `icon` on units, squads, commanders and hex features; `tile` on hex features (the hex's ground, clipped to the hex); `texture` on battle terrain features (tiled, a few pixels a metre). An unknown asset is a load error. Art without a field falls back to colours. Package art stays raw files (`.gdignore`), loaded by PackageLoader, never imported as Godot resources.
  - **Animated art and kit (sw-l1su.51, sw-iqil):** a unit or creature `sprite` (`hx art port`) is a sheet per animation (idle, move, attack): a column per frame, a row per facing (east first, then clockwise), frames `w` × `h` with the anchor (`ax`, `ay`) on the unit's position. Soldiers are built from parts: the body's sheets, plus `sprite_layer`s (`slot`, `anims`, optional `z`) on the same frame grid. A unit's layers are its sprite's default `layers`, each slot replaced by the layer of the unit's own `weapon` or `defense` template when that has one. So a variant soldier is a child template with another weapon or armour, and needs no new art for its body. The view bakes body and kit into one sheet per look, once, so a soldier is one draw. A child inherits its parent's sprite unless it carries a weapon with no layer art (it keeps its icon then, rather than showing the wrong weapon). Layers are rendered with the body as a holdout (`hx art layers`), so stacking them gives the same picture as one render.
  - **Feature colour:** a feature's optional `color` (six hex digits, like `4a4840`) is what the map editor draws it in. It has no effect on rules. The war room still uses its own colour table (sw-ll4.8 moves it to this field).
  - **Cells:** `cells` is a list applied in order; a later entry overwrites an earlier one where they overlap. Each entry has `x`, `y` and optional `w`, `h` (default 1), and is one of:
    - **A fill:** `feature` (a feature ID) painted over the rectangle. Optional `facing` (`n`, `e`, `s`, `w`) is stored per cell.
    - **A stamp:** `stamp` names another `battle_map`, placed with its top-left corner at `x`, `y` and turned by `rotate` (0, 90, 180 or 270, clockwise). Only the cells the stamped map's own entries paint are copied; its `base` is not. Facings turn with it. Stamps nest three deep. A building is a small map: floor, walls, doors.
  - **One feature per cell** in v1. Shapes clip at the map edge. Elevation and a second, structure layer are reserved (Rules Spec §2.14).
  - **Facing** is data the rules don't read yet: it is there for drawing and for later rules (doors, directional cover). Whether a wall or road piece is straight, a corner or an end is not authored: it follows from its neighbours (a feature's `connects` list of other feature IDs it joins besides itself, drawing only; `ConnectShape`, sw-96x).
  - **Why a shape list, not painted rows** (O1Q11): properties ride on the entry, so there's no `door_left` and `door_right` in a palette; composition by stamps replaces long palettes; a sparse map stays short; and it extends the rectangle list scenarios already used. The cost is that the file doesn't look like the map, which the editor's view covers. The editor saves painted cells as merged rectangles, in a fixed order, so files diff.
  - **Scenario use:** a scenario names its `map` and then leaves out `width`, `height` and `terrain_default`. Its own `terrain` rectangles are applied after the map, for changes one scenario needs. A scenario with no `map` works as before. Zones, deployment areas, placed squads (`placed`, §3.5 Scenario, U1Q31) and triggers stay in the scenario.
- **Authored overworld maps** (O1Q5 as revised): no new format. `passes` are already a shape list (`fill`, `rect`, `line`, `place` with `owner`), so the editor writes passes. A map with no `scatter` pass is fully authored.
- **Campaign / mission:** missions, scripted triggers, story-essential commanders, carried armies (R2Q1, R2Q13).
- **Triggers:** the declarative trigger and effect layer, which covers about 90% of campaign scripting. Angel behaviour is data here (R6Q17).
  - **In play (sw-cgl.2):** a `trigger` template has `on` (an event type, or `turn_resolved`), `where` (event fields to match, with `col` + `row` matching the event's plot), `if` (checks, each optionally `not`), `do` (actions) and `max_fires` (default 1; 0 = unlimited).
  - **Attached to:** an `overworld_map` and a `scenario` each list their `triggers`. They run at the end of each overworld turn and each battle turn, in ID order per event.
  - **Checks:**
    - **Any context:** `var`, `turn`, `fired`, `any` (one of `of`). Comparisons use `op` (==, !=, <, <=, >, >=) against `value`.
    - **Overworld:** `value`, `owns`, `feature_at`, `commander_at` (commanders on col,row, optionally of a `player` / `commander` template).
    - **Battle:** `zone_owner`, `zone_locked`.
  - **Actions:**
    - **Any context:** `set_var`, `add_var`, `message` (a translation `key` with `text` fallback, to a `player` or 0 = all).
    - **Overworld:** `add_value`, `add_feature`, `remove_feature`, `spawn_commander`, `give_squad`, `give_item` (to a `target` commander ID, or the `player`'s commander on col,row; `give_squad` respects the army cap), `start_engagement` (col,row).
    - **Battle:** `unlock_zone`, `lock_zone`, `end_battle`, `apply_bundle` (`bundle`; every squad, or of a `player` and/or `squad` template), `reveal_area` (`player`, `x`, `y`, `radius` in cells, `turns`; 0 = permanent; squads inside count as seen).
  - **Using the event:** a `"$field"` value reads the triggering event's data, e.g. `"player": "$player"`.
  - **Editor vocabulary** (O1Q7, sw-ll4.5). The vocabulary stays closed and engine-provided; it grows to what a custom-map author needs:
    - **Built (battle actions):** `spawn_squad` (squad, player, optional x/y in cells, else the middle of the player's deployment area), `remove_squad` (every living squad of a template for a player), `order_squad` (hold, move, attack_move, fall_back or withdraw, validated like a player's order), `add_score` (value or influence). **Built (overworld action):** `set_owner` (a feature at a plot).
    - **Built (battle checks):** `squad_alive`, `strength` (a side's living units), `squads_in_zone`.
    - **Built (timers):** `after_turns` on a trigger delays its actions by whole turns, as a `~due.<trigger>.<n>` state variable (so it is saved and hashed). `"$field"` values read as their defaults when the delayed actions run. The package schema accepts `after_turns` (sw-ll4.24; it had been missing, so a package that used it would not load).
    - **Built (sw-ll4.28):** `apply_bundle`, `reveal_area`, and the overworld `spawn_commander`, `give_squad`, `give_item`, `start_engagement`, plus the `commander_at` check. Nothing in this list is still to build.
  - **No chains:** triggers see only their own step's events, not the ones their actions make.
  - **State:** variables and fire counts live in the state, so they're saved, hashed and replayed.
  - **Locked zones:** a scenario zone can start `locked`. A locked zone neither accrues influence nor scores until a trigger unlocks it.
  - **Zone names:** a scenario zone can have a `name`, written as it stands in a sentence ("the centre"), which the field, the Battle panel, the feed and the results use. Without one its ID is shown.
  - **Offers:** uncertain features take `choices` (default accept, decline). The session's `answer_offer(player, feature, choice)` emits `offer_answered`, which triggers handle.
  - **Examples in the data:** the `trigger_vale` map (Angels gather, the shrine's blessing, a capture reward) and the `hangar_drill` scenario.
- **Dialogue:** dialogue playback is presentation only (the `DialoguePanel` draws the sim's `dialogue_view`; see the decision log, sw-62i). Disposition and relationship state live in the sim (R3Q18).
- **Factions:** Humanity, with three splinters as a doctrine layer on a shared core roster (Humanity First, CHI, Enlightened); then Lawbringers (R5Q12, R5Q16, R1Q11).
- **Hex layout table** (`data/ui/hex_layout.json`, U1Q21–U1Q22; U1Q37): UI data like `styles.json`, not a package template.
  - **Slots:** the slot points for 1–7 sites, in thousandths of the hex radius, and the site radius by how many sites a hex holds (`site_radius`).
  - **Roads:** the road half-width, the group shift and scale on a road hex, and the clearance a pushed site keeps.
  - **Movers** (`lane`): a token's radius by how many stand on the hex (`token_radius`; as many are shown as it has entries), the `gap` between them, and how low their row lies with sites above it (`below_sites`) or without (`without_sites`). Whatever is drawn on a hex takes its size from this table.
  - **Labels:** the zoom bands where labels appear.
- **Panel tables** (`data/ui/panels/<name>.json`, sw-ijp.4 and quality pass, 2026-12; GDD 08 §8.3a): what a panel shows. UI data; a player's own `user://ui_panels/<name>.json` replaces a shipped one when it is valid.
  - `sections`: a list of widgets, top to bottom, each with a `kind`: `label`, `lines`, `button`, `check`, `pick` (a menu), `chips`, `icon`, `bar`, `meter`, `progress`, `kv`, `row` (side by side), `list` (its `each` once per item) or `section` (folds to its heading). The full list of keys is at the head of `UiPanel`; a key that a kind does not know is an error, and so is a style that `styles.json` lacks.
  - `bind` names a value of the model that fills the panel; `show` a value that must be true for the widget to be there. A table holds no logic and no numbers of its own.
  - `action` with `args` (values of the model) is what a press says. Which actions there are is up to the screen: the war room's are in `WarRoomActions`, and a shipped table that names another one fails a test.
  - `inspect`: it only looks at things, so it works while orders are locked (a replay, a turn playing out).
- **Layout tables** (`data/ui/layouts/<screen>.json`; GDD 08 §8.3a): which panels a screen has and where. Per `frame`: `id`, `title` (a key of the locale file), `panels` (or `pages`: tabs), `views` (none: all), `corner`, `at` (from that corner), `size` (width, most height), `folded`, `after` (the frame it follows in its corner), `small` (what differs in a small window). `user://ui_layouts/<screen>.json` holds only what the player changed.
- **Sound table** (`data/ui/sound.json`, quality pass, 2026-12; GDD 08 §8.9): what is heard for what. UI data, never part of a package or a replay.
  - `groups`: what has a volume of its own: `setting`, `db` (against the other groups), `sample`, `one_a_frame`.
  - `cues`: `group`, `db`, `pitch` (each time up or down by up to this share), `gap` (least seconds between two), `voices` (at once), `weight`, `loop` and `fade`, `file`, `what`. The files are `data/ui/sound/<cue>.wav`, or `<cue>_1.wav`, `<cue>_2.wav` and so on, one picked each time; adding a take needs no change to the table.
  - `controls`, `places`, `events`, `map`, `battle`, `marks`: which cue each is.
  - `weapons`, `abilities`: rules, first match wins. `when` names fields of the template as this document does (a weapon's own and its first mode's; an ability's own, its activation's, `op` for its effects and `element`) with a value, a list of values or `{min, max}`.
  - **A template's own sound:** a weapon's `sound` (`fire`, `land`) or an ability's `sound`: a cue, or a sound asset of a package (`"pkg:id"`, or a bare id; `.wav`, `.ogg`, `.mp3`), which is mixed like the cue its stats would have given. An unknown asset named with its package is a load error.
- **Ground look table** (`data/ui/terrain_look.json`, quality pass, 2026-12): how each terrain and hex ground is painted. UI data, never part of a package or a replay.
  - Per terrain: `color`, `rough` (0..1), `pattern` (`plain`, `woods`, `ruins`, `water`, `stones`, `tufts`, `hills`, `dunes`), `hard` (its edge is drawn exactly). Per site: `glyph`.
  - `_fog`: how hexes out of sight look. `_surround`: the country around a battlefield.
  - A terrain that is not listed is painted in its package colour, and hard when it blocks movement, so a mod's terrain works without an entry.

## 3.6 Controller profiles (AI) (R7Q15)
A profile is data: a decision process + parameters + a fuzz seed.
- **Decision processes:** scripted order list, activity-preference weights (utility), rule-based, and later search.
- **Composition:** profiles can be layered, for example a scripted opening handing over to utility weights.
- **In play (sw-884.3):** the `controller_profile` kind (`data/packages/core/defs/profiles.json`), played by `ProfileController`.
  - **Layers:** `overworld` and `battle` sections, each a `process` (utility, expand, zone, evacuation, scripted, idle, arena_handler) with `params`. A missing section gets its default, so every profile plays both layers (A2Q5).
  - **Arena handlers (sw-l1su.95.2):** a battle process of `arena_handler` makes the profile a Creature Arena handler (`data/packages/arena/defs/profiles.json`, played by `ArenaMatch`). Its params are `switch_below_pct`, `switch_into_pct`, `heal_below_pct`, `buff_within_m`, `field_within_m`, `low_hp_pct` and `repeat_max` (the most copies of one species in its drawn lineup). `arena_handler` is the default.
  - **Opening:** a scripted section's `then` names the section that takes over after its last step.
  - **Mask:** criterion → {`base`, `gates`}, the fitness spec's shaping format. Without one, the profile sees the default fitness shaping.
  - **Other fields:** `hold_turns`; `fuzz`, a percent of the best candidate's score; `fuzz_seed`; `think_ms`, the per-decision limit, default 2000.
  - **Attention** (quality pass, 2026-12): `attention` is how many squads get new orders in a battle turn, taking turns by ID (0, the default: all of them). The others go on with the orders they have.
  - **Numbers:** fractional values are decimal strings, as in all package data.
  - **Factory genomes:** the same fields as plain data (a variant's `genome`).
- **Difficulties** (quality pass, 2026-12): the `difficulty` kind, in the same file. `name`, `text`, `order` (its place in the list), `default` (the one chosen at first) and `changes`: `controller_profile` fields laid over whichever style plays (`MatchDriver.opponent_values`), and `styles`: changes for one style only, keyed by `controller_profile` ID and laid over `changes` for that style, so a level can make each style stronger its own way and leave it that style (sw-mv0m.7). The schema takes only fields that change how the AI decides, so a difficulty cannot give an opponent resources or sight (05 §5.4). A saved game, a replay and a match log name their difficulty; a sim variant's controller takes `"difficulty"` beside its `"profile"`.

See [Harness and AI Factory](05%20Harness%20and%20AI%20Factory.md).

## 3.7 Mod packages (R6Q25, R6Q26)
- **v1 contents:** data plus assets (images and sounds). Each package has a manifest, schema validation and declared dependencies and load order. The game uses its own asset loader, not `.pck` files, because `.pck` files can contain scripts.
- **Patching:** data packages patch through parent/override rules. The merged data is hashed, except the fields that say only how something looks or sounds (`look` in the schema: `icon`, `tile`, `texture`, `color`, `sprite`, `sprite_layer`, `sound`): changing those breaks no save or replay.
- **"Play with Mods" mode:** separate saves, no achievements, no ranked. Replays record the mod list.
- **Later:** Lua 5.4 scripting behind an opt-in, with instruction budgets and a declared serialisable store (see research notes).
- **Never:** executing untrusted `.gd` from mods.

## 3.8 Persisted formats (R8Q5)
- **Save:** a versioned snapshot of every state store at a pulse boundary, plus the mod list, the data hash and the input/telemetry log. A save can be rebuilt by re-simulation if the snapshot is damaged. It never contains Nodes.
- **Replay:** the initial snapshot plus the input log.
- **Harness results:** stored in DuckDB (R5Q21).
