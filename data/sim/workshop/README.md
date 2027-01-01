# Behaviour workshop scenarios

One file per scenario, `data/sim/workshop/<id>.json`: a hand-placed micro-battle that isolates one part of unit behaviour (targeting, closing to fire, spacing, fire modes, retargeting). The same file drives the API check (here) and the visual check (the workshop scene, U1 B7). GDD `05 Harness and AI Factory.md` §5.7; built in sw-tho3.3 (U1 B3).

- **Code:** `src/api/workshop/`: `WorkshopScenario` (load, validate, quantize), `WorkshopRun` (build and play one variant), `WorkshopProbes` (measure and check), `WorkshopReport` (grade, compare, report), `ScenarioBuilder` (placement, shared with the sim tests), `workshop_cli.gd`.
- **Gate:** `tests/sim/test_workshop_scenarios.gd` runs every file in this folder in `hx godot test`.
- **By hand:** `hx godot run res://src/api/workshop/workshop_cli.gd -- --scenario <id|all> [--variant <name>] [--json] [--verbose]`.

## How a run works

1. The package's battle scenario `map` is compiled. Its sides lose their squads, its score target is switched off, and its turn limit moves past `turns`, so only annihilation or withdrawal ends a run early (the report's `turns_run` says when). Its zones still exist and still score. With `"open": true` every cell becomes the package's `open` ground.
2. The squads are placed exactly where the file says, in file order, with `ScenarioBuilder.place` (a cell the squad cannot enter moves it to the nearest one it can, as in deployment). Dummies and patches are applied. Vision runs once, as a new battle session does.
3. Each turn, that turn's scripted orders are checked by `BattleOrders.validate` (the check `BattleSession.submit_orders` makes) and applied per player in player order (as the session's Reveal does). A rejected order is a run error. There is no reaction window.
4. Every tick, a read-only hook records a playback frame (`ReplayRecorder` format), the tick's events, per-squad firing duty, and a `BattleProbe` snapshot (viewer 0) every `probe_stride` ticks. Snapshots are also taken at every tick an `at` probe names, at the start, and after each turn resolves. Shot and hit traces are on; they are write-only and never hashed.
5. The state hash is taken after every turn. Same file, same variant and same data give the same hashes on every machine.

## Schema

All positions are metres; `at` is `[x, y]` with x east and y south. Unknown fields are errors.

| Field | Type | Default | Meaning |
|---|---|---|---|
| `id` | string | required | Must match the file name. |
| `component` | string | required | What behaviour it isolates (free text, e.g. `fire`, `targeting`). |
| `doc` | string | — | What it shows and why. |
| `status` | `gate` \| `pending` \| `explore` | `gate` | See Status. |
| `revisit` | text | none | Why to come back to a scenario that is fine for now. The list shows "(come back)" after its name. |
| `package` | `rules-fixture` \| `core` \| `firing_range` (core plus weapons the game lacks, workshop only) | `rules-fixture` | Content. `rules-fixture` (frozen) for gates, `core` for feel work. |
| `map` | string | `duel_crossroads` | A battle scenario in the package: its map, ruleset, ticks per turn and sides (players) are used. |
| `open` | bool | false | Flatten the map to `open` ground. |
| `seed` | whole ≥ 0 | 1 | The battle seed. |
| `turns` | whole ≥ 1 | 1 | Turns to run. |
| `probe_stride` | whole ≥ 1 | 1 | A snapshot every N ticks (bounds the cost of long runs). Window probes do not need snapshots; they read frames and events. |
| `squads` | list | required | See Squads. |
| `script` | `{"<turn>": [order], "<turn>@<time>s": [order]}` | `{}` | Orders given at the start of that turn (`"1"`), or that many seconds into it (`"1@5s"`, a whole number of ticks inside the turn: a mid-turn order, as the Retarget reaction gives one). A turn with no entry gives no new orders (squads keep theirs). |
| `variants` | `{name: {script, patch, place, tune, doc}}` | `{}` | See Variants. `base` is reserved: the file's own script, patches and placement. |
| `tune` | `{template ID: {field: value}}` | `{}` | See Tuning. |
| `probes` | list | `[]` | See Probes. |
| `compare` | list | `[]` | See Compare. |

### Squads

`{"key", "player", "squad", "at", "facing", "dummy", "patch"}`

- `key`: the name orders, probes and patches use. `player`: a side of `map` (1, 2). `squad`: a squad template ID in the package.
- `facing`: degrees, 0 = east, 90 = south, 180 = west. Default 0.
- `dummy`: `{"armed": bool (default true; false takes every weapon away), "hp": number (every unit's HP and maximum), "stationary": bool (it takes no orders; scripting one is an error)}`.
- `patch`: `{stat: value}` set on placement. `hp` (every unit's HP and maximum), `ammo` (whole; every armed unit), `stamina`, `instinct`, `morale`, `prowess`, `legend` (the pool; the cap rises to it if needed), `fire_policy` (a targeting policy ID, `nearest`, `focus` or `prowess`: overrides the ruleset's `fire.policy` for this squad, GDD 02 §2.6 Fire distribution), `pin` (sw-pd2l.5: a list of pool names, e.g. `["prowess"]`; a pinned pool ignores every flow (drift, governance, floats, sinks) and holds its value, stored in the squad column `pinned`; workshop and Lab only). A patch applies after `dummy`.

- Arena (sw-l1su.10): `bench: true` places the squad alive on the bench (not fielded); `slot: n` (1 and up) fields it in that slot. A bench squad is not a field squad, and the side needs a fielded creature.

### Handler commands

A script entry with a `handler` key is a handler command, not an order: `{"handler": player, "type": "switch", "slot": n, "in": "<bench key>"}`. It is checked as `BattleSession.submit_handler` checks it (a refusal goes to the run's `refusals`, with its reason, and does not stop the run), and the accepted switch runs after the turn's orders, as Reveal does. The scenario's `map` must name an arena scenario with a `format` (e.g. `arena_format_2v2`) for the switch rules. Example: `data/sim/workshop/arena_switch_landing.json`.

`autoplay` (`{"<player>": "<controller_profile id>"}`, arena scenarios only, and a variant may override it) puts a seat on autoplay: that player's handler, built from the profile as in a match, issues its own commands (moves, attacks, switches) at the start of every turn, and its trait's placement patch goes onto its squads. Squad keys must then be the arena's (`p1_0`, `p1_1`, ... in lineup order); the script may not give that player orders, and timed (`turn@tick`) entries are refused. Example: `data/sim/workshop/arena_aggressive_first_strike.json` (the Aggressive trait gate).

### Orders

`BattleOrders` format with squad keys instead of IDs: `{"squad": key, "type": "hold"|"move"|"attack_move"|"attack"|"fall_back"|"withdraw", "x": m, "y": m, "target": key, "run": bool, "abilities": [...], "unchecked": bool}`. `attack` targets must be visible at the turn's start, as in a game (a mid-turn order is checked against the sight at its tick).

With the momentum movement model (`"tune": {"<ruleset>": {"movement": {"model": "momentum"}}}`) there is also `"type": "stop"`, `"facing"` (the way to look on arrival, 65536 to a full turn), `"then": [order, ...]` (what follows, without `squad`; positions in metres) and `"queue": true` (join the end of the chain the squad has). Example: `mf1_walk_chain.json`. Squads given the same `"cluster": number` are ordered together; `"pace": "own"` lets each walk at its own speed (`mf1_pace.json`).

An entry `{"terrain": feature ID, "x", "y", "w", "h"}` (whole metres) changes the ground before that turn's orders, as an ability that builds a wall does (`mf1_fog_closed.json`). Whole turns only, not `turn@tick`.

`unchecked: true` is for cross-checks only. It grants the target's sighting for that one check. 01's table B was measured by setting orders without the sight check; the table B scenarios use it for their attack-from-44 m column, where the assault squad does not see the dummy. No other order uses it.

An `abilities` entry that aims at a point gives `x` and `y` in metres too (`{"id": "boulder_toss", "x": 14, "y": 7}`, sw-l1su.25); they are fixed point in the order. Example: `arena_boulder_doorway.json`.

### Variants

- `script`: each turn it names **replaces** that turn's base orders entirely. Turns it does not name keep the base orders.
- `patch`: `{squad key: {stat: value}}`, merged **shallowly** over that squad's base `patch`: stat by stat, the variant's value wins, other base stats stay. A variant cannot change a squad's `dummy` block.
- `place`: `{squad key: [x, y]}` moves a squad at the start (the table B scenarios use it: one squad, four starts).
- A turn a variant names replaces that turn's base orders, mid-turn ones included.

### Tuning
`tune` (top level, and per variant, sw-ln92.2) changes package content for this scenario only: values merge over the template's own, as inheritance merges them (objects field by field, lists whole, `null` = back to the default), and the run plays the resulting content, so its data hash changes too. The top-level `tune` stages the scenario (its ground, say) for every variant; a variant's merges over it. `place` also takes `[x, y, facing in degrees]`.

The workshop's Tune tab writes these. It lists every number, switch and named choice of the ruleset, squads, behaviours, units, movement, weapons and defenses in play, straight from `DataSchema`. **Save variant** writes the edits into this file. **Promote to package** shows the difference first, then writes the variant's own numbers (never the top-level `tune` or painted ground) into the package.

### Probes

`{"id", "at" | "over", "squad", "target", "<kind>": expectation, "pending", "variants", "doc"}`

- `id`: unique, no dots. Exactly one kind key; its value is the expectation (`null` = report the value only).
- `at`: `"end"` (the last frame), `"t<turn>"` (after the turn resolved), `"t<turn>:<time>s"` (once that much of the turn has run, as in `"t1:0.5s"`).
- `over`: `"all"`, `"t<turn>"`, `"t<a>-t<b>"`, `"t<turn>:<from>s-<to>s"` (`"t1:5s-10s"`: from 5 s up to, not including, 10 s). Turns are inclusive at both ends.
- `squad`: the squad measured (required). `target`: a squad key (required for `fire`, `distance`, `within`, `first_kill`, `mean_kill`, `wipe`, `waste`; a filter for `damage`, `dps`, `shots`, `kills`, `victims`).
- `pending`: true makes this probe non-gating in a gate scenario.
- `variants`: the variants the expectation holds in: a list, or `"all"`. Default `["base"]`. The value is measured and reported in every variant either way (comparisons use it).

| Kind | When | Value | Expectation |
|---|---|---|---|
| `activity` | at | the squad's `BattleActivity.Squad` name (`IDLE`, `MOVING`, `CLOSING_IN`, `ENGAGED`, `READY`, `HOLDING`, `FALLING_BACK`, `WITHDRAWING`, `BLOCKED`; `GONE` when out of action) | a name or a list of names |
| `hold` | at | `{reason: units}` over the squad's living units (`BattleActivity.Hold` names) | a name or list: every unit's reason must be in it |
| `fire` | at | `LineOfFire` code to the target: `SHOT`, `BLOCKED`, `OUT_OF_RANGE`, `MIN_RANGE`, `NO_TARGET` | a name or a list of names |
| `distance` | at | centroid to centroid, m | number |
| `within` | at | the target's centroid is inside the squad's longest living weapon range | true / false |
| `spacing` | at or over | the nearest two living units of the squad, m; with `target`, the nearest living unit of the squad to a living unit of the target (sw-txnj.12; `separation_clump` gates it at the size-class distance, 0.6 m medium, once settled) (over: the window's minimum) | number |
| `damage` | over | HP dealt by the squad (`squad_damaged`) | number |
| `dps` | over | damage per second: damage × ticks per second ÷ ticks in the window | number |
| `shots` | over | shots fired (`squad_fired`) | number |
| `kills` | over | enemy units killed by the squad (`unit_killed`) | number |
| `duty` | over | share of armed living unit-ticks on which the unit fired (0..1; a weapon's cooldown caps it) | number |
| `victims` | over | `{distinct, max_per_victim, overkill}` from the shot trace: distinct units shot at, most shots at one, and hits that dealt nothing (the victim was already dead when the hit was applied that tick) | `{sub: number}` for any subset |
| `moved` | over | centroid displacement from just before the window to its last tick, m | number |
| `dps_engaged` | over | `dps` counted from the squad's first shot at the target (ticks before it are not in the denominator): the approach does not dilute it | number |
| `first_shot` | over | seconds from the window's first tick to the squad's first shot at the target (`null` when it never fires) | number |
| `shooters` | over | distinct living units that fired in the window (at the target when given) | number |
| `first_shot_ticks` | over | distinct tenths of a second in which a unit fired its first shot in the window (1 is a lockstep volley) | number |
| `first_kill` | over | battle tick of the squad's first kill of `target` in the window; `null` when none (ticks, 0 = the first tick) | number |
| `mean_kill` | over | mean battle tick of the squad's kills of `target`, whole ticks, half up; `null` when none | number |
| `arrival` | over | seconds until the squad first stands after moving; `null` when it never does | number |
| `incoherent` | over | seconds with a living unit outside the coherency radius | number |
| `stretch` | over | the farthest a unit was from the anchor, m | number |
| `path_ratio` | over | ground covered per unit ÷ the planner's route between the anchor's two ends (1 = ideal); `null` under 1 m | number |
| `stuck` | over | unit-seconds under 0.1 m/s with somewhere to go while the squad moves | number |
| `overlap` | over | seconds, summed over pairs, in which a footprint of the squad's overlaps another unit's, any side's (0 without the momentum model, as are the next two) | number |
| `overspeed` | over | unit-seconds faster than the unit's own top speed | number |
| `jam` | over | unit-seconds in a stuck group (`StuckGroups`): wanted to go somewhere, stayed on one spot for 3 s. A jam may come apart again | number |
| `deadlock` | over | units still in such a group when the window ends: a fault in the rules | number |
| `locked` | over | the same for groups round two equal enemies on exactly opposed ways, which the rules mean to stay | number |
| `blocked` | over | seconds the squad is blocked (GDD 02 §2.16 Narrow gaps) | number |
| `turning` | over | degrees turned per metre walked; `null` under 1 m | number |
| `held` | over | unit-seconds without a shot by `BattleActivity.Hold` reason | `{REASON: number}` |
| `hit_share` | over | enemy units hit per shot the squad fired | number |
| `friendly_hits` | over | hits on units of the squad's own side | number |
| `lanes_clear` | over | share of the squad's armed units with a lane past their squad-mates to what they fire at, over the ticks it is engaged | number |
| `walked` | over | metres walked per unit of the squad | number |
| `aim_error` | over | mean degrees between a simulated shot and its intended victim; `null` without simulated projectiles | number |
| `wipe` | over | battle tick of the squad's last kill of `target`, when no unit of `target` is alive at the window's last tick; else `null` | number |
| `waste` | over | share of the squad's raw queued damage on `target` that did not reduce HP: (raw − dealt) ÷ raw, mitigation included (0..1) | number |

Run-wide and arena probe kinds (sw-l1su.42 to .48; they name no squad unless noted):

| kind | at / over | what it reads | expectation |
|---|---|---|---|
| `events` | over | how many events of type `event` the window's turns logged (e.g. `switch`, `orders_void`, `squad_destroyed`, `battle_ended`); `match` {data field: value} keeps only events whose data equals every entry (a string naming a squad key reads as that squad's ID) | number (a count) |
| `refusals` | over | how many handler commands the run refused in the window's turns; `reason` (substring) and `player` filter | number (a count) |
| `pool` | at | a registry pool's value (e.g. `arena_energy`): `pool_id` names it; `player` reads the handler's pool, `squad` a squad's own | number |

At the start of each turn the workshop run also applies the Planning timeout: every forced slot (a faint left it empty, with a bench to send in) that the turn's handler commands do not fill gets the roster-order default (`BattleSwitch.forced_defaults`), recorded in the run's `forced_defaults`; a refused command leaves its slot to the default, as in a played battle.

A number expectation is either a number (equal after quantizing) or `{"min": a, "max": b}` (either end optional, inclusive).

### Compare

`{"metric", "lhs", "rhs", "rel", "factor", "pending", "doc"}`: passes when `value(lhs) rel factor × value(rhs)`.

- `metric`: a numeric probe's id; for a `victims` probe, `<id>.distinct`, `<id>.max_per_victim` or `<id>.overkill`.
- `lhs`, `rhs`: variant names (`base` included). `rel`: `>=` (default), `<=`, `>`, `<`, `==`. `factor`: number, default 1.
- Graded like a probe: gating in a gate scenario unless `pending`.

## Grids
A file in `grids/` (sw-ln92.2) describes many runs at once; each combination of its `axes` is an ordinary scenario, `<grid>#<cell>` (`mf1_rifle_lanes#units=1,prowess=90,distance=30,blockers=1`), which the workshop's Grid tab, `--scenario` and `--grid` all take.

| Field | Meaning |
|---|---|
| `shooter`, `target`, `blocker` | squads as above, without `key`, `player` and `facing`; only the shooter has `at` |
| `axes` | `{axis: [values]}`: `distance` (m), `angle` (degrees), `blockers` (friendly squads spread between them), `units` (how many of `unit` the shooter has), `weapon` (`unit`'s), a pool (`prowess`, ...), `pools` (Instinct, Prowess and Stamina at once), `target_moves` and `own_moves` (`still`, `crossing`, `approaching`, `weaving`, at `pace_mps`), or `<template>/<field>` for any tuned value |
| `friends` (an axis) | who of the shooter's side is in the way, `friend_distance` m from it (an axis or a field, 10): `none`, `crossing` (one unit), `rank` (stands), `moving` (a squad crossing), `melee` (a rank beside the target), `invisible` (a rank the shooter can't see) |
| `friend` | the squad templates for it: `one`, `rank`, `hidden` |
| `unit` | the unit template `units` and `weapon` change |
| `distance`, `angle` | used when they are not axes (30, 0) |
| `order` | the shooter's order in turn 1: `attack` (default), `attack_move`, `move`, `hold`, `none` |
| `measure` | probes on `shooter`, `target`, `blocker_1`...; an expectation marks the cells that miss it |
| `package`, `map`, `open`, `seed`, `turns`, `turn_s`, `tune` | as in a scenario |

**Crowds** (`WorkshopCrowd`, sw-ln92.4): a grid with `crowd` instead of `shooter` and `target` places squads round a point and sends them through each other, unarmed. `crowd` holds `at` [x, y] and a fixed value for any axis it has.

| Axis | Meaning |
|---|---|
| `pattern` | `cross` (two streams), `through` (from all round to the far side), `converge` (to the middle), `scatter` (one clump outwards) |
| `squads`, `sizes` | how many, and their unit counts in turn (`[3, 10, 20]`) |
| `side` | `friends`, or `foes`: every second squad is the enemy's |
| `distance`, `angle` | metres from the middle; degrees between the streams of `cross` |
| `door`, `lead` | width of a gap in a wall across the way (0: no wall); how much farther out the second stream starts, m |

Measures run over every squad: the worst for `arrival` and `stretch`, the mean for `path_ratio` and `turning`, else the sum. A cell that ends in an intended lock need not arrive. `mf1_crowd_*.json` and `mf1_steer_distance.json` are the examples.

A big grid can be shared between processes: `--grid <id> --part 0/8` to `--part 7/8`. `--cost` adds the movement system's ms per tick on this machine.

At most 400 cells. `units` retunes the shooter's squad template, so the others must use another.

## Status

- `gate`: its probes and comparisons must pass; a miss fails `hx godot test` and `workshop_cli` exits 1.
- `pending`: behaviour the owner wants but the game does not do yet. Every check is reported, none fails. A check that passes is reported as **unexpected pass**: time to promote it to `gate`. (One `pending: true` probe in a gate scenario works the same way.)
- `explore`: no probes allowed; for watching only. Its runs still have to load and play.

## Fixed point

The sim never sees a float. Every decimal in a file is quantized once, on load, by one rule:

1. **To thousandths:** `milli = round(v × 1000)`, ties away from zero (the only float step: one IEEE multiply and a round, the same on every machine).
2. **To fixed** (positions, order points, `hp`, pools): `Fixed.round_div(milli × Fixed.ONE, 1000)`.
3. **Angles** (`facing`): `Fixed.round_div(posmod(milli, 360000) × Fixed.ANGLE_FULL, 360000)`.
4. **Probe bounds and compare factors** stay in thousandths, the unit every probe value is measured in (metres, HP, counts, shares, per-second rates). Comparisons are integer: `lhs × 1000 rel factor × rhs`.

So `70.0004` is `70.000`, and the same file gives the same hash everywhere. `ammo` must be whole.

## Runs and exit codes

`workshop_cli.gd -- --scenario <id|path|all> [--variant <name>] [--json] [--verbose]`

- Text: one header line per scenario (`PASS|FAIL|ERROR <id> [<status>] <variant> <hash prefix>, ...`), then one line per probe or comparison that is not a plain pass (`--verbose`: all of them).
- `--variant` runs only that variant; comparisons that need another one are skipped.
- **Exit code:** 0 when every scenario passed its gate checks; 1 when any gate check failed, or any scenario could not load or run (a broken file is a bug, whatever its status); 2 on bad arguments. Pending checks never change it.

## `--json` schema (frozen; version 1)

Printed as one line between `WORKSHOP_JSON_BEGIN` and `WORKSHOP_JSON_END`. Any change to the shape bumps `WorkshopReport.SCHEMA`; the `hx workshop` verb (U1 B5) tests against this.

```json
{
  "schema": 1,
  "ok": true,
  "scenarios": [{
    "schema": 1,
    "scenario": "rifle_vs_dummy", "path": "res://data/sim/workshop/rifle_vs_dummy.json",
    "component": "fire", "status": "gate", "doc": "...",
    "package": "rules-fixture", "data_hash": "<sha256 of the content package>",
    "engine": "4.7.2-stable (official)", "map": "duel_crossroads", "open": true,
    "seed": 1, "turns": 2, "probe_stride": 1,
    "result": "pass",
    "gate_failures": 0, "pending": 0, "unexpected_passes": 0,
    "errors": [],
    "variants": [{
      "name": "base", "hash": "<sha256 state hash at the end>", "turn_hashes": ["<after turn 1>", "..."],
      "turns_run": 2, "frames": 203, "errors": [],
      "probes": [{
        "id": "duty", "kind": "duty", "squad": "rifles", "target": "",
        "when": "over t1:0-t1:end", "value": 0.1, "expect": {"min": 0.09},
        "result": "pass", "error": ""
      }]
    }],
    "compare": [{
      "metric": "duty", "lhs": "base", "rhs": "run_away", "rel": ">", "factor": 2.0,
      "lhs_value": 0.1, "rhs_value": 0.03, "result": "pass"
    }]
  }]
}
```

- `result` (scenario): `pass`, `fail` (a gate check failed) or `error` (did not load or run; `errors` says why, as `<file>: <field path>: <problem>`).
- `result` (probe, comparison): `pass`, `fail`, `error` (gate checks); `pending`, `unexpected_pass` (non-gate checks); `report` (no expectation, or a variant its expectation does not cover).
- `value`: numbers as decimals (3 places); `activity` and `fire` a name; `within` a bool; `hold` `{reason: units}`; `victims` `{distinct, max_per_victim, overkill}`; `null` when not measurable (`error` says why). `expect` is `null` when the probe only reports; ranges are `{"min", "max"}`, names a list.
- `data_hash` identifies the content package and `engine` the Godot build, so two reports are comparable only when both match.

## Examples

- `mf1_fog_*` (gate, sw-ln92.12): squads finding their way with fog of war on; variant `lit` is the same without it. The screen opens on player 1's view; "Seen by" changes it. Probes: `explored` (share of the field the squad's side has explored, at the end) and `backs` (how often its way over 5 s turned back by more than 120 degrees). `mf1_arena_fog_off`: an arena format keeps fog off whatever the ruleset says.
- `mf1_body_*` (gate, sw-ln92.5): a snake, a swarm, a gas cloud, a flyer, a climber and a heavy biped, each made by `tune` alone. The other variants are the control: a stout snake, an ordinary soldier, a walker, a light body. Probe `parted`: the farthest a part was from the one it hangs on, in metres (loose: from the first part).
- `mf1_gap_walk` (gate, sw-ln92.2): a 14 m wide rifle squad through an 8 m gap in a wall made by its own `tune`; variants `tight` and `wide` change the coherency radius. `mf1_arena_walk`: a creature and a rifle squad in the arena, the same probes. `grids/mf1_rifle_lanes`: shooters, Prowess, distance and a friend in the way.
- `mf1_squad_lanes` (gate, sw-ln92.8): squads that arrange themselves so their units don't block each other: a block, a file, mixed weapons, a foe who walks round to the flank, and fifty. `mf1_squad_lanes_ground`: a corridor, a corner and a ridge. Variants `fixed` (the drawn places) and `ten_ticks`. `mf1_arena_squad_lanes`: creatures are squads of one and must play as in `fixed`. `grids/mf1_squad_lanes`: units, shape and distance with the rule off and on.
- `rifle_vs_dummy` (gate): a rifle squad against an unarmed, unkillable dummy; variants `run_away` and `tough_dummy`; every probe kind that reads one squad.
- `rifles_kill_unarmed` (gate): two rifle squads kill an unarmed squad; kills, victims and overkill; a `pending` probe that wants wider fire spread.
- `dps_orders` (gate, sw-tho3.4): 01 table A's start (44 m) for the rifles under attack, attack-move, move-then-attack, run and move-then-hold; `dps_engaged`, `damage`, `duty` each within 0.9 of `attack`.
- `dps_retarget` (gate): two stacked dummies; turn-boundary switch from A to B (`retarget`: turn-2 damage within 0.9 of the constant target); mid-turn switch 5 s into turn 1 (`retarget_mid`: total damage within 0.9 of the constant target, measured +1%; the first shot at B follows at once).
- `overkill_killable` (gate, sw-tho3.4): 8 rifles against 8 killable dummies (6 HP each): every dummy dies; victims and overkill reported (overkill is 0 in both variants).
- `table_b_assault`, `table_b_heavy_weapons`, `table_b_rocket_team` (gate, core, sw-tho3.4): 01 table B's twelve cells (hold at 12 m, move from 60 m, attack-move from 60 m, attack from 44 m, DPS1), each within 5% of the table. Pinned to current behaviour: A3 changes them on purpose.
- `fire_modes_moving` (gate): standing fire against moving fire over 35 m; moving keeps at least 0.85 of standing `dps_engaged`.
- `attack_move_firing_position` (pending, U1Q11/U1Q29): per-unit firing positions by the turn's end. At its geometry every unit already fires, so the checks report an unexpected pass: the geometry does not separate the old and new behaviour yet.
- `staggered_opening` (pending, U1Q28): first-shot ticks across the squad; today one tick (lockstep).
- `mixed_range_orders` (pending, core): 01 table B's assault squad under attack-move, move, attack and hold-at-12 m; the pending compare is B3's acceptance (attack-move at least 0.9 of hold).
- `mixed_range_hold` (pending, core): table B's hold column with the table's own placement (12 m, holding from the start); reproduces 6.7.
- `fire_range_rifle_rifle`, `fire_range_hwt_rifle`, `fire_range_marksman_scout`, `fire_range_mortar_rifle`, `fire_range_rifle_chi` (gate, rules-fixture, U1 D2): the draft 04 §1.3 fire-range matchups under today's picker, shooters on HOLD in line, 30 m (40 m marksman, 36 m mortar), passive no_armour targets (`bare_*` templates in `tests/fixtures/rules/defs/workshop.json`; CHI keeps its carapace). `first_kill`, `mean_kill`, `wipe` and `waste` are pinned to the draft's numbers, except `fire_range_rifle_chi`, repinned in era 10 (sw-pd2l.3: expected damage through armour, so mean_kill 65, wipe 80, waste 0.483; first_kill stays 30). `fire_range_rifle_rifle` also has an `attack_move` variant (shooters start 30 m west and attack-move in): its numbers are reported, not pinned, and `am_first_shot_ticks` shows the opening is still lockstep (1 tick). Each also has a `focus` variant (shooters patched to `fire_policy: focus`, sw-pd2l.4) with `focus_*` probes pinned: rifle 10 / 35 / 60 / 0.146, HWT 10 / 60 / 110, marksman 25 / 38 / 50 (as nearest), mortar wipe 120 with waste 0.255 (nearest 0.369), CHI 10 / 50 / 80: the draft's optimal row. Each also has a `prowess_surging` variant (sw-pd2l.5; shooters on `prowess`, Prowess pinned at 95) whose `prowess_surging_*` probes are pinned to the `focus` variant's numbers.
- `focus_fire_spread` (gate, U1 D2): one rifle squad against two killable squads; pins the current pick (prey_a first: first kill tick 10, wiped at 60; then prey_b: 80 and 130) and overkill 4. Its `focus` variant pins the focus policy (prey_a mean kill 39 -> 35, max shots on one victim 14 -> 13). Its `prowess_surging` variant is pinned to the `focus` numbers (sw-pd2l.5).
- `fire_duel_rifle_mirror` (gate, sw-pd2l.4): two armed rifle squads on HOLD, 30 m apart. Base (nearest against nearest): mutual wipe, 8 kills each. `focus_a` / `focus_b`: the side on `focus` kills 8 and loses 2 (6-0), either side. `prowess_{surging,neutral,broken}_{a,b}` (sw-pd2l.5; Prowess pinned at 95 / 52 / 3, shooters on `prowess`, kills and losses probes) against nearest: Surging 6-0 (as focus); Neutral 3 survivors-0; Broken (pinned at 3) loses 0-1 (nearest keeps 1).
- `fire_prowess_coordination` (gate, rules-fixture, sw-pd2l.5): two lanes 60 m apart, `rifle_squad_c0` (coordination 0) and `rifle_squad_c100` (coordination 100) fixture templates on the `prowess` policy with Prowess pinned at Neutral, attack-moving from 50 m onto eight passive `no_armour` riflemen. Variants `hold` (30 m, lockstep) and `oblique` (45 degree approach, movement-driven stagger, U1Q28). Probes `first_kill`, `mean_kill`, `wipe`, `waste` and `first_shot_ticks` per lane and variant. Measured at Neutral: head-on attack-move waste 0.431 (c0) vs 0.196 (c100); hold 0.317 vs 0.146; oblique first shots on 5–6 different ticks, waste 0.200 vs 0.111, wipe 140 vs 126 ticks.
- `separation_clump` (gate, sw-txnj.12, GDD 02 §2.14): two rifle squads ordered onto one point. Spacing probes `gap_arrival` (over t1-t2, at least 0.3 m while they arrive), `gap_settled` (t3, at least 0.6 m, medium size class), `gap_squads_end` (end, 0.6 to 2 m, `arrive_on_squad` only: one squad holds the point) and `gap_north` (reported only). Variants `attack_move` and `arrive_on_squad`.
