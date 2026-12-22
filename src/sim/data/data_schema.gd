class_name DataSchema
extends RefCounted
## Field schemas for every template kind, and a validator for flattened
## templates. GDD 03 §3.2-3.5, R6Q25.
##
## Field types:
##   "int", "bool", "string", "fixed" (int or decimal string, e.g. "1.25"),
##   "dict" (free-form object), "ref:<kind>" (id of a template of that kind),
##   "list:<type>" (array of that type), "map:<type>" (object of that type),
##   "obj:<name>" (object checked against OBJECTS[name]).
## Spec keys: type, required (default false), min, max (ints), enum (strings),
## keys (allowed keys of a map), unit (display unit of a stat), stat (false
## keeps a numeric field out of the stat registry; see StatRegistry).

## The core damage types. Damage types are data (tags flagged damage_type, O1Q10);
## this list only fixes the order of the core four so type indexes stay stable.
## Use damage_types(table) for the types a loaded package set actually defines.
const DAMAGE_TYPES: Array[String] = ["kinetic", "energy", "explosive", "magic"]
## Schema sentinel: an enum or key set resolved from the damage_type tags.
const DYN_DAMAGE_TYPES := "@damage_types"
static var _active_damage_types: Array[String] = DAMAGE_TYPES
## The five SIMPL pressure pools: the first five entries of every battle's
## pool registry (BattleRules.pool_ids), in this order (sw-l1su.3).
const SIMPL: Array[String] = ["stamina", "instinct", "morale", "prowess", "legend"]
## Schema sentinel: a key set or enum resolved to the pool registry, the five
## SIMPL pools then the loaded "pool" templates (pool_ids).
const DYN_POOLS := "@pools"
static var _active_pools: Array[String] = SIMPL
## Pool scopes (02 §3.2): squad (a creature's own pool) or handler (one pool
## per player, shared by the player's squads).
const POOL_SCOPES: Array[String] = ["squad", "handler"]
const BANDS: Array[String] = ["broken", "fraying", "neutral", "primed", "surging"]

## Effect language vocabulary (GDD 02 §2.13). Closed: engine-provided.
## dispel (sw-l1su.71): ends the target's effect instances whose bundles
## carry one of the effect's `tags`.
## stage (sw-l1su.18): moves a stat stage (STAGE_STATS) by `amount` steps.
## lock (sw-l1su.22): while held, the holder cannot fire (`what` "fire"), or
## cannot fire, move or use abilities ("act"); "confuse" turns every third
## volley on a friend in reach. shield (sw-l1su.27): temporary HP, less for
## each repeat in a row. set_weather (sw-l1su.23): the battle's weather from
## the next turn.
const EFFECT_OPS: Array[String] = ["modify", "damage", "heal", "pool_flow", "apply_bundle", "order", "strike", "place_terrain", "dispel",
	"stage", "lock", "shield", "set_weather", "ward", "pierce", "push", "altitude"]
const STAGE_STATS: Array[String] = ["attack", "defence", "speed", "accuracy", "evasion"]
const LOCKS: Array[String] = ["fire", "act", "confuse", "hide"]
## Orders an "order" effect gives its holder (reactions, E3Q7). "attack"
## attacks the first squad the effect's target selector picks.
const ORDERS: Array[String] = ["hold", "fall_back", "attack"]
## Battle orders a squad template names a behaviour for (GDD 02 §2.15 Squad
## behaviours), in BattleSquads.Order order: the index is the order's value.
## Unit size classes (03 §3.2); separation radius per class (ruleset separation_m).
const SIZE_CLASSES: Array[String] = ["small", "medium", "large", "huge"]
const BATTLE_ORDERS: Array[String] = ["hold", "move", "attack_move", "attack", "fall_back", "withdraw"]
## Intent orders (BattleIntents, sw-l1su.95.1): resolved into one of
## BATTLE_ORDERS at the start of the turn, so they carry no behaviour of their own.
const INTENT_ORDERS: Array[String] = ["engage", "advance", "high_ground", "guard"]
## The closed behaviour vocabulary (GDD 02 §2.15, U1Q12, U1Q29, sw-txnj.9):
## component name -> its parameters, in vocabulary (evaluation) order. A
## behaviour template lists components as {"c": name, <params>}; mods compose
## them and never add any. BattleRules compiles them to bh_* arrays.
const BEHAVIOUR_COMPONENTS: Dictionary = {
	## Each armed unit seeks a firing position within coherency of the anchor.
	## coherency_m replaces the formation's radius; extra_m adds to it (not
	## both). stand_off_m: margin kept beyond a minimum range. cadence_ticks:
	## re-evaluation interval. hysteresis_s: how long a unit lacks a position
	## before a stopped anchor moves again.
	"firing_position": {
		"coherency_m": {"type": "fixed", "min": 0},
		"extra_m": {"type": "fixed"},
		"stand_off_m": {"type": "fixed", "min": 0},
		"cadence_ticks": {"type": "int", "min": 1},
		"hysteresis_s": {"type": "fixed", "min": 0},
	},
	## Keep the engaged squad between min_m and max_m metres (either optional).
	"keep_distance": {
		"min_m": {"type": "fixed", "min": 0},
		"max_m": {"type": "fixed", "min": 0},
	},
	## How far past the order point an engaged squad may close.
	"leash": {
		"chase_m": {"type": "fixed", "required": true, "min": 0},
	},
	## Whether moving fire modes may fire under this order.
	"fire_on_move": {
		"allow": {"type": "bool", "required": true},
	},
	## Stand still while weapons fire (units with a shot stay put) and/or
	## while any unit reloads.
	"stand_while": {
		"firing": {"type": "bool"},
		"reloading": {"type": "bool"},
	},
	## Separation radius from units of other squads (GDD 02 §2.14).
	"separate": {
		"radius_m": {"type": "fixed", "required": true, "min": 0},
	},
}
## A cell's facing in a battle map; stored per cell as index + 1 (0 = none).
## In clockwise order, so a quarter turn is +1.
const FACINGS: Array[String] = ["n", "e", "s", "w"]
const MOD_KINDS: Array[String] = ["flat", "increased", "more", "override"]
## When an effect acts. "while" = continuously (modify); "apply"/"expire" =
## once; "every" = periodically; hooks = on that event (depth 1, E2Q5);
## "accumulator" = when the bundle's accumulator reaches its threshold.
const EFFECT_WHEN: Array[String] = ["while", "apply", "expire", "every", "attack", "hit", "damaged", "kill", "casualty", "accumulator"]
const HOOK_EVENTS: Array[String] = ["attack", "hit", "damaged", "kill", "casualty"]
const ACC_EVENTS: Array[String] = ["second", "attack", "hit", "damaged", "casualty", "distance"]
const SELECTS: Array[String] = ["self", "source", "other", "allies", "enemies", "squads"]
const STACKING: Array[String] = ["refresh", "stack", "independent", "strongest"]
## Targeting policies (ruleset fire.policy, GDD 02 §2.6 Fire distribution):
## nearest (the default), focus (kill priority, sw-pd2l.4) and prowess
## (focus quality and coordination scaled by Prowess efficacy, sw-pd2l.5).
## TargetPolicy dispatches on the index.
const FIRE_POLICIES: Array[String] = ["nearest", "focus", "prowess"]
const FIRE_RESOLUTIONS: Array[String] = ["accumulator", "projectile"]
## What loses a readying or readied ability state (E3Q6).
## "recalled" (arena 01 §2.10 rule 4, G9): the holder was switched out.
const LOSE_EVENTS: Array[String] = ["move", "attack", "damaged", "casualty", "recalled"]

## Creature Arena (docs/design/arena, sw-l1su.2). Handler commands a format
## may accept (01 §3.1); the arena's move classes; and the only
## percentages an element chart may hold (04 §3.3: 200 strong, 50 resisted,
## 100 neutral, 0 immune). Unlisted pairs of a chart are neutral (100).
const HANDLER_COMMANDS: Array[String] = ["switch", "forfeit"]
const ARENA_CLASSES: Array[String] = ["standard", "support", "signature"]
const CHART_VALUES: Array[int] = [0, 50, 100, 200]
## A creature's targeting preferences (sw-l1su.71, ArenaMatch.rank_foes):
## wounded (lowest HP share), element_edge (its element hits hardest),
## nearest, threat (hits it hardest: attack x element), casters (support,
## controller and disruptor roles, and foes holding a field).
const PREFERENCES: Array[String] = ["wounded", "element_edge", "nearest", "threat", "casters"]
## A creature learns up to this many abilities beyond its own and takes up to
## LOADOUT_MAX of them all into a battle (arena 02 R-M1, sw-l1su.19, sw-l1su.99).
const LEARNABLE_MAX := 12
const LOADOUT_MAX := 4
## Contact moves reach at most this far (02 §3.8), in metres.
const CONTACT_RANGE_MAX_M := "2.5"

## Overworld (GDD 02 §2.9). Activities need a commander's route to end on
## the plot; "stable" outcomes resolve during planning, "uncertain" ones at
## the start of a turn with an uncontested commander (R6Q14).
const HEX_ACTIVITIES: Array[String] = ["refit", "recruit", "battle", "convert", "hire"]
const HEX_INTERACTIONS: Array[String] = ["none", "stable", "uncertain"]
## What a feature's owner may do with it without a commander (U1Q24): buy
## one of its recruits or sells, set its rally point, choose its output.
const HEX_OWNER_ACTIONS: Array[String] = ["buy", "rally", "output"]
## Hex feature drawing layers (U1Q20); default "site".
const HEX_LAYERS: Array[String] = ["ground", "path", "site"]
## Map generation passes (R3Q13), applied in order with the map's seed.
const MAP_PASSES: Array[String] = ["fill", "rect", "place", "line", "scatter"]
## Overworld stats a band's payload may raise (U1Q27, OverworldStats).
const BAND_STATS: Array[String] = ["sight", "movement_points"]

## Reusable object shapes.
const OBJECTS: Dictionary = {
	## One layer of a controller profile: its decision process and params.
	"profile_process": {
		"process": {"type": "string", "required": true,
			"enum": ["utility", "expand", "zone", "evacuation", "scripted", "idle", "arena_handler"]},
		"params": {"type": "dict"},
	},
	"fire_mode": {
		"shots": {"type": "int", "required": true, "min": 1},
		"cooldown_ticks": {"type": "int", "required": true, "min": 1},
		"accuracy": {"type": "fixed", "required": true},
		"damage": {"type": "fixed", "required": true, "min": 0},
		"moving": {"type": "bool"},
		"aoe_radius": {"type": "fixed"},
		## Indirect fire (mortars): needs no line of sight from the shooter,
		## only a target its side can see (spotting), within range.
		"indirect": {"type": "bool"},
		"crit_every": {"type": "int", "min": 0},
		"crit_bonus_pct": {"type": "int", "min": 0},
		## Simulated projectiles (ruleset fire.resolution "projectile",
		## sw-l1su.65, arena 07): flight speed in m/s (0 or absent: arrives
		## the tick it is fired); `arc` direct (flies along the line and hits
		## the first foe's body in its path) or lobbed (flies over and lands
		## at its aim point; indirect modes default to lobbed); `spread_mrad`
		## overrides the dispersion derived from accuracy.
		"speed_mps": {"type": "fixed", "min": 0},
		"arc": {"type": "string", "enum": ["direct", "lobbed"]},
		"spread_mrad": {"type": "fixed", "min": 0},
		## Shots that meet (sw-l1su.80, ruleset fire.shots_meet): the heavier
		## survives, losing the lighter's weight (default: damage x speed_mps /
		## 10, at least 1); meets false keeps this mode out of it.
		"weight": {"type": "int", "min": 1},
		"meets": {"type": "bool"},
	},
	"absorb": {
		"flat": {"type": "fixed", "min": 0},
		"pct": {"type": "int", "min": 0, "max": 100},
	},
	"squad_member": {
		"unit": {"type": "ref:unit", "required": true},
		"count": {"type": "int", "required": true, "min": 1, "stat": false},
	},
	## Ruleset fire distribution (GDD 02 §2.6): which targeting policy picks
	## each shot's victim (default nearest).
	## Raised ground (Creature Arena 05 §2.7 and §3.4, sw-l1su.30): the
	## ruleset's switch and numbers, read by Elevation. Off by default (D1):
	## core battles keep flat ground.
	"height": {
		"elevation": {"type": "bool"},
		"level_height_cm": {"type": "int", "min": 1},
		"eye_standing_cm": {"type": "int", "min": 0},
		"levels_max": {"type": "int", "min": 0, "max": 255},
		"range_m_per_level": {"type": "fixed", "min": 0},
		"range_cap_levels": {"type": "int", "min": 0},
		"height_accuracy_pct_per_level": {"type": "int", "min": 0, "max": 100},
		"uphill_speed_pct_per_level": {"type": "int", "min": 0, "max": 100},
		"uphill_floor_pct": {"type": "int", "min": 0, "max": 100},
		"fall_impact_per_level": {"type": "int", "min": 0},
		"fall_impact_cap": {"type": "int", "min": 0},
		"sight_m_per_level": {"type": "fixed", "min": 0},
		"sight_cap_levels": {"type": "int", "min": 0},
		"fall_damage_type": {"type": "string"},
	},
	## A squad allowed to dodge (order "dodge": true) steps across the line of
	## a foe's shot it has watched for its reaction time: react_ticks, longer
	## for low Instinct and training (instinct_pct, training_pct per grade
	## under 3), paid in Stamina, at most once every cooldown_ticks. The step
	## is its body size plus margin_m (sw-l1su.81, arena 11 1d).
	"sidestep": {
		"react_ticks": {"type": "int", "min": 0},
		"instinct_pct": {"type": "int", "min": 0},
		"training_pct": {"type": "int", "min": 0},
		"stamina": {"type": "fixed", "min": 0},
		"cooldown_ticks": {"type": "int", "min": 0},
		"margin_m": {"type": "fixed", "min": 0},
		## Weapon shots it reads: those no faster than this (m/s); 0 (the
		## default) reads only delivered abilities.
		"max_speed_mps": {"type": "fixed", "min": 0},
	},
	## Melee space (sw-l1su.20, arena 05 §2.8): two squads are in contact
	## within reach_m plus half of both bodies; a squad stepping away from
	## the foe it touched in the last lock_release_ticks moves at
	## lock_speed_pct; a push is cut by push_resist_pct of the target's size
	## class.
	## Conditional orders (sw-l1su.83): how many triggers an order may carry
	## by training grade 1-5, and the ticks a trigger must hold before it is
	## noticed by Instinct grade 1-5.
	## Altitude (sw-l1su.85): the movement profiles that may stay aloft
	## (a hop needs none) and the Stamina a second staying aloft costs.
	"altitude": {
		"fly_movement": {"type": "list:string"},
		"stamina_per_s": {"type": "fixed", "min": 0},
	},
	"triggers": {
		"slots_by_training": {"type": "list:int", "required": true},
		"delay_by_instinct": {"type": "list:int", "required": true},
	},
	"melee": {
		"reach_m": {"type": "fixed", "min": 0},
		"lock_speed_pct": {"type": "int", "min": 0, "max": 100},
		"lock_release_ticks": {"type": "int", "min": 0},
		"push_resist_pct": {"type": "map:int", "keys": SIZE_CLASSES},
	},
	"fire": {
		"policy": {"type": "string", "enum": FIRE_POLICIES},
		## How a shot hits (sw-l1su.65, arena 07): "accumulator" (the
		## default: an accuracy accumulator, the hit lands at once) or
		## "projectile" (a simulated projectile with a spread pattern).
		"resolution": {"type": "string", "enum": FIRE_RESOLUTIONS},
		## Shots in flight of different sides meet (sw-l1su.80): the
		## lighter is destroyed, the heavier loses its weight; lobbed shots
		## never meet direct ones. Off by default (core).
		"shots_meet": {"type": "bool"},
		## Reading an incoming shot and stepping out of its line (sw-l1su.81).
		"sidestep": {"type": "obj:sidestep"},
		## Projectiles: accuracy is the chance to hit a standing body this
		## big (m) at the weapon's full range (default 2.6, medium).
		"reference_body_m": {"type": "fixed", "min": 0},
		## How far a shooter misjudges the flight time it leads, percent by
		## Instinct grade 1-5 (sw-l1su.62; absent: exact).
		"lead_error_pct": {"type": "list:int"},
		## Defaults of the squad fire stats below (58 and 90).
		"discipline_pct": {"type": "int", "min": 0, "max": 100},
		"coordination_pct": {"type": "int", "min": 0, "max": 100},
	},
	## A squad's fire discipline (GDD 02 §2.8 Prowess, sw-pd2l.5), read by
	## the prowess policy: discipline (focus quality) and coordination (the
	## share of volleys that see the squad's queued hits), both scaled by
	## Prowess efficacy. Unset fields take the ruleset's fire defaults.
	## datalink: coordination ignores Prowess efficacy (CR-0 robots).
	"squad_fire": {
		"discipline_pct": {"type": "int", "min": 0, "max": 100},
		"coordination_pct": {"type": "int", "min": 0, "max": 100},
		"datalink": {"type": "bool"},
	},
	"pool": {
		"capacity": {"type": "int", "min": 1},
		"start_pct": {"type": "int", "min": 0, "max": 100},
		"neutral_pct": {"type": "int", "min": 0, "max": 100},
		"drift_pct_per_s": {"type": "fixed"},
	},
	"formation": {
		"shape": {"type": "string", "enum": ["line", "column", "wedge", "blob"]},
		"spacing": {"type": "fixed"},
		## Coherency radius in metres (sw-txnj.4, U1Q29): how far a unit may be
		## from its squad's anchor. Default: half-width + 4 m.
		"coherency": {"type": "fixed", "min": 0},
	},
	## A registry pool's gains (sw-l1su.41).
	"pool_gain": {
		"hit_landed": {"type": "int", "min": 0},
	},
	## A scenario's weather (sw-l1su.23): the weather of turn 1 and a
	## schedule that repeats after it (each step a weather for some turns).
	"weather_plan": {
		"start": {"type": "ref:weather"},
		"start_turns": {"type": "int", "min": 1},
		"schedule": {"type": "list:obj:weather_step"},
	},
	"weather_step": {
		"weather": {"type": "string", "required": true},
		"turns": {"type": "int", "required": true, "min": 1},
	},
	"rect": {
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"w": {"type": "fixed", "required": true},
		"h": {"type": "fixed", "required": true},
	},
	"terrain_rect": {
		"feature": {"type": "ref:feature", "required": true},
		"x": {"type": "int", "required": true, "min": 0},
		"y": {"type": "int", "required": true, "min": 0},
		"w": {"type": "int", "required": true, "min": 1},
		"h": {"type": "int", "required": true, "min": 1},
	},
	## One entry of a battle_map's shape list (O1Q11): a fill (`feature`) or
	## a stamp (another battle_map), at x,y. BattleRules checks that an entry
	## is exactly one of the two.
	"map_cell": {
		"x": {"type": "int", "required": true, "min": 0},
		"y": {"type": "int", "required": true, "min": 0},
		"w": {"type": "int", "min": 1},
		"h": {"type": "int", "min": 1},
		"feature": {"type": "ref:feature"},
		"facing": {"type": "string", "enum": FACINGS},
		"stamp": {"type": "ref:battle_map"},
		"rotate": {"type": "int", "min": 0, "max": 270},
		## Creature Arena elevation (05 §3.2): a cell entry that sets the
		## level of its rectangle. It paints no feature and stamps nothing.
		"elevation": {"type": "int", "min": 0, "max": 3},
	},
	## Creature Arena format parts (01 §3.1). Timers are seconds; ticks are sim ticks.
	"format_preview": {
		"timer_s": {"type": "int", "required": true, "min": 1},
		"show_opponent": {"type": "string", "enum": ["roster"]},
		"moves_reveal": {"type": "string", "enum": ["on_use"]},
		"pick": {"type": "bool"},
	},
	"format_switch": {
		"per_turn": {"type": "int", "min": 0},
		"recall_lock_turns": {"type": "int", "min": 0},
		"recall_ticks": {"type": "int", "min": 0},
		"deploy_ticks": {"type": "int", "min": 0},
		"landing_ticks": {"type": "int", "min": 0},
		"landing_damage_pct": {"type": "int", "min": 0},
		## sw-l1su.69: flight time by landing distance, recovery by Instinct
		## and training (BattleSwitch.flight_ticks, recovery_ticks).
		"deploy_ticks_per_10m": {"type": "int", "min": 0},
		"landing_instinct_pct": {"type": "int", "min": 0},
		"landing_training_pct": {"type": "int", "min": 0},
		"reaction": {"type": "bool"},
		"forced_timer_s": {"type": "int", "min": 1},
		"forced_default": {"type": "string", "enum": ["roster_order"]},
	},
	## A team sheet in a scenario (01 §3.2, sw-l1su.11): the creatures a
	## handler brings, in roster order. Filled into its side's squads.
	"scenario_team": {
		"player": {"type": "int", "required": true, "min": 1},
		"team": {"type": "list:ref:creature", "required": true},
	},
	## A creature's SIMPL grades (sw-l1su.58, arena 06): 1 (poor) to 5
	## (superb) per pool. The arena's `judgement` table turns each grade into
	## the pool's parameters; Legend comes from the creature's archetype.
	"creature_simpl": {
		"stamina": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"instinct": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"morale": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"prowess": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
	},
	## Animated art (drawing only, sw-l1su.51): one sheet per animation
	## (`anims`: idle, move, attack -> package asset ID), each a column per
	## frame and a row per facing in ArtSprite.DIRS order; frames are `w` x `h`
	## pixels and (`ax`, `ay`) is the pixel that stands on the unit's position.
	## Made by `hx art port`.
	"sprite_set": {
		"anims": {"type": "map:string", "required": true, "keys": ["idle", "move", "attack"]},
		"w": {"type": "int", "required": true, "min": 1, "stat": false},
		"h": {"type": "int", "required": true, "min": 1, "stat": false},
		"ax": {"type": "int", "required": true, "min": 0, "stat": false},
		"ay": {"type": "int", "required": true, "min": 0, "stat": false},
		"fps": {"type": "int", "min": 1, "max": 60, "stat": false},
		## Kit worn by default (sw-iqil): layers drawn over the body, one per
		## slot. A unit's weapon or defense with its own `sprite_layer` of the
		## same slot replaces the default, so a variant soldier needs no new art.
		"layers": {"type": "list:obj:sprite_layer"},
	},
	## One piece of kit drawn over a body (`hx art port --layers`): sheets on
	## the body's frame grid (same w, h, frames and facings), painted with the
	## body as a holdout so the body hides what is behind it. `slot` (weapon,
	## pack, ...) says what it replaces; higher `z` draws later.
	"sprite_layer": {
		"slot": {"type": "string", "required": true},
		"anims": {"type": "map:string", "required": true, "keys": ["idle", "move", "attack"]},
		"z": {"type": "int", "stat": false},
	},
	## One start point of one side's slot (1 = lead), on the format's map.
	"format_deploy_arc": {
		"radius_m": {"type": "fixed", "required": true, "min": 0},
		"per_command_m": {"type": "fixed", "min": 0},
	},
	## The clock (sw-l1su.72): from turn from_turn on, every creature's nerve
	## (ArenaJudgement) rises by nerve_per_turn a turn, so a standoff ends.
	"format_clock": {
		"from_turn": {"type": "int", "required": true, "min": 1},
		"nerve_per_turn": {"type": "int", "required": true, "min": 0},
	},
	"format_stand": {
		"slot": {"type": "int", "required": true, "min": 1},
		"x": {"type": "int", "required": true, "min": 0},
		"y": {"type": "int", "required": true, "min": 0},
		"facing": {"type": "int", "min": 0, "max": 3},
	},
	"format_victory": {
		"turn_limit": {"type": "int", "required": true, "min": 1},
		## count_then_hp: creatures standing, then share of HP, then a draw (overview).
		"score": {"type": "string", "enum": ["count_then_hp", "value"]},
		"tie": {"type": "string", "enum": ["draw"]},
		"annihilation": {"type": "bool"},
		"forfeit": {"type": "bool"},
	},
	## One creature's loadout on a team sheet (sw-4upn.12): the abilities it
	## brings instead of its default. `abilities` empty or absent is the
	## creature's default loadout. One entry per roster place, in team order.
	"team_sheet_loadout": {
		"abilities": {"type": "list:ref:ability"},
	},
	## One row of an element chart: how this attacking element fares against
	## each listed defending element (percent; unlisted pairs are 100).
	"chart_row": {
		"attack": {"type": "ref:tag", "required": true},
		"against": {"type": "dict", "required": true},
	},
	"zone": {
		"id": {"type": "string", "required": true},
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"radius": {"type": "fixed", "required": true},
		"decay": {"type": "int", "min": 0},
		"threshold": {"type": "int", "min": 1},
		"buffer": {"type": "int", "min": 0},
		"vp": {"type": "int", "min": 0},
		## A locked zone neither accrues influence nor scores until a
		## trigger unlocks it (scripted objectives, e.g. Angelfall's hangars).
		"locked": {"type": "bool"},
	},
	"side": {
		"player": {"type": "int", "required": true, "min": 1},
		"deploy": {"type": "obj:rect", "required": true},
		"squads": {"type": "list:ref:squad", "required": true},
		"facing": {"type": "int"},
	},
	## A squad placed at a point of its side's area (sw-tdz, U1Q31): its
	## automatic place, which the player may move unless `locked`.
	"placed": {
		"side": {"type": "int", "required": true, "min": 1},
		"squad": {"type": "ref:squad", "required": true},
		"x": {"type": "fixed", "required": true},
		"y": {"type": "fixed", "required": true},
		"facing": {"type": "int"},
		"locked": {"type": "bool"},
	},
	"victory": {
		"turn_limit": {"type": "int", "min": 1},
		## count_then_hp (arena 01 §2.9, G10): at the turn limit, creatures
		## standing, then the share of HP left, then a draw.
		"primary": {"type": "string", "enum": ["influence", "value", "count_then_hp"]},
		"score_target": {"type": "int", "min": 0},
		"annihilation": {"type": "bool"},
		"withdrawal": {"type": "bool"},
	},
	"end_hooks": {
		"loser": {"type": "string", "enum": ["scatter"]},
	},
	## A squad a feature's recruit activity offers, and its price in Value
	## (separate from the squad's battle value, R6Q15).
	"recruit_option": {
		"squad": {"type": "ref:squad", "required": true},
		"cost": {"type": "int", "required": true, "min": 0},
	},
	## A commander a feature's hire activity offers (GDD 02 §2.5: Value
	## recruits commanders), and its price in Value. The hired commander
	## arrives on the hex with its own squad and starting army.
	"hire_option": {
		"commander": {"type": "ref:commander", "required": true},
		"cost": {"type": "int", "required": true, "min": 0},
	},
	## Items a feature sells to its owner's remote buy (U1Q24): `count` of
	## the item per purchase, for `cost` Value before the remote markup.
	"item_option": {
		"item": {"type": "ref:item", "required": true},
		"count": {"type": "int", "min": 1},
		"cost": {"type": "int", "required": true, "min": 0},
	},
	## A squad or item a feature produces (R5Q10): one every `turns` turns
	## while selected, for `cost` Value each (0 = free). Names exactly one
	## of `squad` and `item`.
	"production_option": {
		"squad": {"type": "ref:squad"},
		"item": {"type": "ref:item"},
		"count": {"type": "int", "min": 1},
		"turns": {"type": "int", "required": true, "min": 1},
		"cost": {"type": "int", "min": 0},
	},
	## Items an item cache holds, picked up by the first commander through.
	"item_grant": {
		"item": {"type": "ref:item", "required": true},
		"count": {"type": "int", "min": 1},
	},
	## Battleforce caps (R2Q1): most squads, and most total strength (Value
	## scaled by units alive; 0 = no limit).
	"battleforce_cap": {
		"squads": {"type": "int", "min": 1},
		"value": {"type": "int", "min": 0},
	},
	## A commander a player starts a match on this map with.
	"map_start": {
		"player": {"type": "int", "required": true, "min": 1},
		"commander": {"type": "ref:commander", "required": true},
		"col": {"type": "int", "required": true, "min": 0},
		"row": {"type": "int", "required": true, "min": 0},
	},
	## One map-generation pass. fill: every plot. rect: col,row,w,h. place:
	## col,row. line: col,row to to_col,to_row. scatter: `count` plots picked
	## with the map's seed inside the optional rect, skipping plots holding an
	## `avoid` feature and keeping `spacing` hexes between picks. `owner`
	## pre-assigns a controllable feature to a player. `at` (place only) is
	## the layout point of the object in its hex, [x, y] in thousandths of the
	## hex circumradius, inside the hex (a drawing override, GDD 03 §3.5).
	"map_pass": {
		"op": {"type": "string", "required": true, "enum": MAP_PASSES},
		"feature": {"type": "ref:hex_feature", "required": true},
		"col": {"type": "int", "min": 0},
		"row": {"type": "int", "min": 0},
		"w": {"type": "int", "min": 1},
		"h": {"type": "int", "min": 1},
		"to_col": {"type": "int", "min": 0},
		"to_row": {"type": "int", "min": 0},
		"count": {"type": "int", "min": 1},
		"spacing": {"type": "int", "min": 0},
		"avoid": {"type": "list:ref:hex_feature"},
		"at": {"type": "list:int"},
		"owner": {"type": "int", "min": 0},
	},
	# --- effect language (GDD 02 §2.13, 03 §3.4) ---
	"selector": {
		"select": {"type": "string", "required": true, "enum": SELECTS},
		"within": {"type": "fixed", "min": 0},
		"tags": {"type": "list:string"},
		"max": {"type": "int", "min": 1},
	},
	## Stack source: magnitude is multiplied by this count (E4Q2).
	"per": {
		"source": {"type": "string", "required": true, "enum": ["selector", "pool", "accumulator"]},
		"selector": {"type": "obj:selector"},
		"pool": {"type": "string", "enum": DYN_POOLS},
		"each": {"type": "fixed", "min": 0},
	},
	"condition": {
		"pool": {"type": "string", "enum": DYN_POOLS},
		"band_at_least": {"type": "string", "enum": BANDS},
		"band_at_most": {"type": "string", "enum": BANDS},
		"moving": {"type": "bool"},
		"firing": {"type": "bool"},
		"hp_below_pct": {"type": "int", "min": 0, "max": 100},
		"has_keyword": {"type": "string"},
		## Holds while the squad lacks the keyword (a hazard that spares
		## gliders, sw-l1su.29).
		"lacks_keyword": {"type": "string"},
		## On a hook (hit, damaged...): holds only for a hit of this kind,
		## "contact" (a strike with contact true) or "ranged" (any other;
		## sw-l1su.20).
		"has_tag": {"type": "string", "enum": ["contact", "ranged"]},
		## Holds while the squad is aloft (true) or on the ground (false;
		## sw-l1su.85): a hazard with aloft false spares fliers.
		"aloft": {"type": "bool"},
		## Feature IDs; holds while the squad's centroid stands on one of them.
		"on_feature": {"type": "list:string"},
	},
	"effect": {
		"op": {"type": "string", "required": true, "enum": EFFECT_OPS},
		"when": {"type": "string", "enum": EFFECT_WHEN},
		"stat": {"type": "string"},
		"mod": {"type": "string", "enum": MOD_KINDS},
		"amount": {"type": "fixed"},
		"damage_type": {"type": "string", "enum": DYN_DAMAGE_TYPES},
		## strike (sw-l1su.16): the move's power, element (a damage_type tag) and accuracy in permille.
		"power": {"type": "int", "min": 0},
		"element": {"type": "string", "enum": DYN_DAMAGE_TYPES},
		"accuracy_pm": {"type": "int", "min": 0, "max": 1000},
		## place_terrain (sw-l1su.25, arena 05 R2.2-R2.6): a size x size square of
		## `feature` at the aimed point of a point ability; crush_in damage to
		## units in it, crush_ring to units in the ring around it (damage_type);
		## lifetime_turns 0 = until broken.
		"feature": {"type": "ref:feature"},
		"size": {"type": "int", "min": 1, "max": 8},
		"lifetime_turns": {"type": "int", "min": 0},
		"crush_in": {"type": "int", "min": 0},
		"crush_ring": {"type": "int", "min": 0},
		## shape "line" (sw-l1su.26, Stone Barrier, arena 05 R3.1): a straight
		## wall `length` cells long across the aim, centred on it.
		"shape": {"type": "string", "enum": ["square", "line"]},
		"length": {"type": "int", "min": 0, "max": 16},
		## trail (sw-l1su.28, arena 05 R5.3 tunnels): a held bundle's
		## place_terrain lays one cell of `feature` under its holder (when
		## apply or every), on a cell with no runtime record; no crush, no push.
		"trail": {"type": "bool"},
		## ward (sw-l1su.80, arena 11 1c): while held, an arc (arc_deg about
		## the holder's facing; 360 or 0 a ring) of radius_m around the holder
		## stops foes' shots that cross it (mode block) or sends them back
		## (reflect). It absorbs `hp` weight, then breaks; a shot tagged in
		## breaks_on (lobbed, area, or an element) breaks it at once and goes
		## on. The holder's own shots leave it freely.
		"mode": {"type": "string", "enum": ["block", "reflect"]},
		"radius_m": {"type": "fixed", "min": 0},
		"arc_deg": {"type": "int", "min": 0, "max": 360},
		"hp": {"type": "int", "min": 1},
		"breaks_on": {"type": "list:string"},
		## pierce (sw-l1su.80, 1e): while held, a shot lighter than `weight`
		## that hits the holder is shrugged off: a weapon shot deals cut_pct
		## percent less, a delivered ability does nothing.
		"weight": {"type": "int", "min": 1},
		"cut_pct": {"type": "int", "min": 0, "max": 100},
		## push (sw-l1su.20): how far, metres, before size resist.
		"distance_m": {"type": "fixed", "min": 0},
		## strike (sw-l1su.20): a contact blow (has_tag "contact" hooks).
		"contact": {"type": "bool"},
		## altitude (sw-l1su.85): the band (0 ground, 1 low, 2 high air)
		## and for how many ticks (0: until changed; a hop when > 0).
		"level": {"type": "int", "min": 0, "max": 2},
		"ticks": {"type": "int", "min": 0},
		"pool": {"type": "string", "enum": DYN_POOLS},
		"bundle": {"type": "ref:bundle"},
		"order": {"type": "string", "enum": ORDERS},
		"target": {"type": "obj:selector"},
		"per": {"type": "obj:per"},
		"condition": {"type": "obj:condition"},
		"every_s": {"type": "fixed", "min": 0},
		"cooldown_s": {"type": "fixed", "min": 0},
		"restores": {"type": "bool"},
		"tags": {"type": "list:string"},
		## damage: always lands, skipping evasion and block (status damage,
		## arena 04 R2.6.3, sw-l1su.21).
		"unavoidable": {"type": "bool"},
		## lock (sw-l1su.22): what the holder cannot do.
		"what": {"type": "string", "enum": LOCKS},
		## shield (sw-l1su.27): each raise in a row within `repeat_turns` of the
		## last gives repeat_pct percent of the one before.
		"repeat_pct": {"type": "int", "min": 0, "max": 100},
		"repeat_turns": {"type": "int", "min": 0},
		## set_weather (sw-l1su.23): a weather template, and how many turns it
		## lasts (default its own).
		"weather": {"type": "ref:weather"},
		"turns": {"type": "int", "min": 1},
	},
	## Durations (E2Q7, E3Q9, E3Q10). Hexes and banks belong to the overworld
	## and campaigns; inside a battle they last the whole battle.
	"duration": {
		"seconds": {"type": "fixed", "min": 0},
		"turns": {"type": "int", "min": 1},
		"hexes": {"type": "int", "min": 1},
		"bank": {"type": "string"},
		## Ends when the holder leaves the field (it is recalled), however long
		## is left (arena 01 §2.10 rule 5, G9). Alone it lasts until then.
		"until_left_field": {"type": "bool"},
	},
	"stacking": {
		"policy": {"type": "string", "enum": STACKING},
		"per": {"type": "string", "enum": ["target", "source"]},
		"max_stacks": {"type": "int", "min": 1},
	},
	## E2Q9: counts an event, fires the bundle's "accumulator" effects at the
	## threshold and returns to start; resets early on reset_on or idle time.
	"accumulator": {
		"event": {"type": "string", "required": true, "enum": ACC_EVENTS},
		"threshold": {"type": "fixed", "required": true, "min": 0},
		"step": {"type": "fixed", "min": 0},
		"start": {"type": "fixed", "min": 0},
		"reset_on": {"type": "string", "enum": HOOK_EVENTS},
		"reset_after_s": {"type": "fixed", "min": 0},
	},
	## Ability activation (E2Q10, E3Q6, E3Q7). Costs are paid on use. A
	## toggle pays its upkeep while on and switches off when a pool it sinks
	## falls to auto_off_band (default Broken, R8Q2); a toggle that sinks
	## nothing starts on (R7Q4). Reactions are queued in the reaction window
	## and fire on contact with the trigger. ready_s > 0 readies first (Prowess
	## Vacuum per second while readying); the bundle, the readied state,
	## applies when readying ends. lose_on events cancel readying and end the
	## readied state.
	## How an ability's hit travels (sw-l1su.81, arena 11 1a): with a speed
	## it flies as a shot record (ProjectileSystem) and its bundle applies on
	## impact, so a foe can read and sidestep it; arc and spread_mrad as for
	## weapon modes; weight decides which of two shots that meet survives
	## (sw-l1su.80; default 50). No delivery, or speed 0: instant, as before.
	"delivery": {
		"speed_mps": {"type": "fixed", "min": 0},
		"arc": {"type": "string", "enum": ["direct", "lobbed"]},
		"spread_mrad": {"type": "fixed", "min": 0},
		"weight": {"type": "int", "min": 1},
		"meets": {"type": "bool"},
	},
	"activation": {
		"timing": {"type": "string", "enum": ["order", "reaction"]},
		"costs": {"type": "map:fixed", "keys": DYN_POOLS, "min": 0},
		"upkeep_per_s": {"type": "map:fixed", "keys": DYN_POOLS, "min": 0},
		"auto_off_band": {"type": "string", "enum": BANDS},
		"cooldown_s": {"type": "fixed", "min": 0},
		"charges": {"type": "int", "min": 0},
		"ready_s": {"type": "fixed", "min": 0},
		"readying_prowess_per_s": {"type": "fixed", "min": 0},
		## The pool readying sinks (sw-l1su.3, 02 G-5); default prowess. The
		## amount is readying_prowess_per_s whichever pool it names.
		"readying_pool": {"type": "string", "enum": DYN_POOLS},
		"lose_on": {"type": "list:string", "enum": LOSE_EVENTS},
		"range": {"type": "fixed", "min": 0},
		"targeting": {"type": "string", "enum": ["none", "self", "squad", "point"]},
		## Point targeting: a burst. At the point, the bundle is applied to
		## every active squad whose centre is within radius; affects picks
		## which side (relative to the user), default all.
		"radius": {"type": "fixed", "min": 0},
		"affects": {"type": "string", "enum": ["all", "allies", "enemies"]},
		## The burst's shape (arena 02 §2.3, sw-l1su.50; ArenaShapes): circle
		## (default: within radius of the aim), line (from the user towards the
		## aim, `length` long and `width` wide), cone (within radius of the
		## user, inside the arc whose cos^2 in thousandths is arc_cos2: 500 is
		## 90 degrees, 750 60, 883 40) or ring (around the aim, beyond `inner`,
		## within radius).
		"shape": {"type": "string", "enum": ["circle", "line", "cone", "ring"]},
		"length": {"type": "fixed", "min": 0},
		"width": {"type": "fixed", "min": 0},
		"arc_cos2": {"type": "int", "min": 0, "max": 1000},
		"inner": {"type": "fixed", "min": 0},
		"toggle": {"type": "bool"},
		## sw-l1su.28 (arena 05 R5.5, R5.7): the user must hold a bundle tagged
		## requires_tag (Burrow Strike needs "burrowed"); consumes_tag ends
		## those bundles when it is used (the strike surfaces). reveals: a
		## burst also reaches squads under a hide lock (Tremor); others pass
		## them by.
		"requires_tag": {"type": "string"},
		"consumes_tag": {"type": "bool"},
		"reveals": {"type": "bool"},
	},
}

const KINDS: Dictionary = {
	## An AI controller profile (GDD 05 §5.4, R7Q15, A1Q8): curated factory
	## output or a hand-made opponent. ProfileController plays it; mask
	## entries use the fitness spec's shaping format (criterion -> {"base",
	## "gates"}). fuzz is a percent of the best candidate's score.
	"controller_profile": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		## Shown on the skirmish profile card (sw-kif); display only.
		"difficulty": {"type": "string"},
		"overworld": {"type": "obj:profile_process"},
		"battle": {"type": "obj:profile_process"},
		"mask": {"type": "dict"},
		"hold_turns": {"type": "int", "min": 1},
		"fuzz": {"type": "int", "min": 0, "max": 100},
		"fuzz_seed": {"type": "int"},
		"think_ms": {"type": "int", "min": 1},
		## Creature Arena (sw-l1su.33, arena 03 §3.8): the handler_trait
		## template the seat's handler plays with, and its strength dial
		## (percent: 0 plays as if there were none, 100 as written, up to 150).
		"handler_trait": {"type": "string"},
		"assist": {"type": "int", "min": 0, "max": 150},
	},
	"tag": {
		"name": {"type": "string"},
		"description": {"type": "string"},
		## Marks a damage type (O1Q10): the tag id is what a weapon's or
		## effect's damage_type names. Each flagged tag gets a resistance stat
		## (defense.resist_pct.<tag>) in the stat registry; see damage_types().
		"damage_type": {"type": "bool"},
		## Marks an element (Creature Arena, element_chart): the tags a chart
		## row names and a creature or move takes as its element.
		"element": {"type": "bool"},
	},
	## A named group of effects: statuses, items, traits, features, zone
	## conditions, Ruin effects (E1Q2).
	"bundle": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"tags": {"type": "list:string"},
		"effects": {"type": "list:obj:effect", "required": true},
		"duration": {"type": "obj:duration"},
		"stacking": {"type": "obj:stacking"},
		"accumulator": {"type": "obj:accumulator"},
		## What deception-tagged bundles show to inspection (E2Q12).
		"disguise": {"type": "ref:bundle"},
		## A holder keeps one instance of a group (arena 04 R2.6.1, G4;
		## sw-l1su.22): applying a bundle of group "major" ends any other
		## "major" instance on that holder first.
		"exclusive": {"type": "string"},
		## Hook events that end it on the next tick (R2.6.4: sleep ends on
		## "damaged"); with ends_on_types only a hit of one of those damage
		## types ends it (freeze: the first ember hit).
		"ends_on": {"type": "list:string", "enum": HOOK_EVENTS},
		"ends_on_types": {"type": "list:string", "enum": DYN_DAMAGE_TYPES},
		## Creatures of these elements cannot take it (arena 04 R2.6.5).
		"immune": {"type": "list:string", "enum": DYN_DAMAGE_TYPES},
		## Its holder cannot be pushed (Brace; sw-l1su.20, arena 05 R8.5).
		"steady": {"type": "bool"},
	},
	"feature": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"texture": {"type": "string"},
		"name": {"type": "string"},
		"blocks_los": {"type": "bool"},
		## Blocks sight on its own, even one cell thick (sw-l1su.25: a thrown
		## boulder, arena 05 R2.4); plain blockers need more than
		## BattleRules.LOS_DEPTH cells in a row.
		"opaque": {"type": "bool"},
		## No movement type can enter it unless its terrain_cost_pct says so
		## (Rules Spec 2.14): the default cost becomes 0 instead of 100.
		"impassable": {"type": "bool"},
		## Drawing only: the colour maps and the map editor show it in ("4a4840").
		"color": {"type": "string"},
		## Drawing only: other features this one joins to, besides itself, so
		## walls and roads draw as straights, corners and tees (ConnectShape).
		"connects": {"type": "list:ref:feature"},
		"cover_evasion_pct": {"type": "int", "min": 0, "max": 100},
		"concealment_pct": {"type": "int", "min": 0, "max": 100},
		## Runtime terrain (sw-l1su.25, arena 05 R2.4-R3.7). cost_pct: the cost
		## for movement profiles that do not list the feature (default 100, or 0
		## when impassable). hp: hit points of a placed obstacle (0 = cannot be
		## broken); hp_shared: one pool for the whole placement, else per cell.
		## breaks_to: the feature it becomes at 0 hp or on expiry (else it
		## clears). lifetime_turns: how long a placed record of it lasts (0 =
		## until removed), used when it is placed by breaking.
		"cost_pct": {"type": "int", "min": 0, "max": 1000},
		"hp": {"type": "int", "min": 0},
		"hp_shared": {"type": "bool"},
		"breaks_to": {"type": "ref:feature"},
		"lifetime_turns": {"type": "int", "min": 0},
		## A bundle a squad holds while its centre stands on the feature (arena
		## 04 G11, 05 hazards; sw-l1su.24, .29): applied when it steps on (its
		## "apply" effects run then: a hazard's damage) and refreshed each tick
		## it stays; it runs out on its own duration once the squad leaves.
		"bundle": {"type": "ref:bundle"},
	},
	"weapon": {
		"name": {"type": "string"},
		"range": {"type": "fixed", "required": true},
		"min_range": {"type": "fixed"},
		"damage_type": {"type": "string", "required": true, "enum": DYN_DAMAGE_TYPES},
		"modes": {"type": "map:obj:fire_mode", "required": true},
		"magazine": {"type": "int", "min": 0},
		"reload_ticks": {"type": "int", "min": 0},
		## Drawing only: the weapon as a layer over its carrier's body (sw-iqil).
		"sprite_layer": {"type": "obj:sprite_layer"},
	},
	"defense": {
		## Drawing only: the armour as a layer over its wearer's body (sw-iqil).
		"sprite_layer": {"type": "obj:sprite_layer"},
		"evasion_pct": {"type": "int", "min": 0, "max": 100},
		"block_chance_pct": {"type": "int", "min": 0, "max": 100},
		"block_amount_pct": {"type": "int", "min": 0, "max": 100},
		"resist_pct": {"type": "map:int", "keys": DYN_DAMAGE_TYPES},
		## The element matchup step (arena 04 §2.5 step 6, sw-l1su.17): a
		## creature's base is the chart product against its types (percent,
		## 100 neutral); fields and statuses modify it. Not read for others.
		"element_pct": {"type": "map:int", "keys": DYN_DAMAGE_TYPES},
		"flat": {"type": "fixed", "min": 0},
		"percent": {"type": "int", "min": 0, "max": 100},
		"floor": {"type": "map:fixed", "keys": DYN_DAMAGE_TYPES, "min": 0},
		"absorb": {"type": "map:obj:absorb", "keys": DYN_DAMAGE_TYPES},
	},
	"movement": {
		"walk": {"type": "fixed", "required": true},
		"run": {"type": "fixed", "required": true},
		"accel": {"type": "fixed"},
		"turn_deg_per_s": {"type": "int", "min": 1},
		"terrain_cost_pct": {"type": "map:int"},
	},
	## A bundle plus an activation (E2Q10). Detection, Concealment and
	## reactions are abilities (E3Q7).
	"ability": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"tags": {"type": "list:string"},
		"bundle": {"type": "ref:bundle", "required": true},
		"activation": {"type": "obj:activation"},
		"delivery": {"type": "obj:delivery"},
	},
	"unit": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string"},
		## Drawing only: animated art in eight facings (sw-l1su.51).
		"sprite": {"type": "obj:sprite_set"},
		"name": {"type": "string"},
		"hp": {"type": "fixed", "required": true, "min": 1},
		"size_class": {"type": "string", "enum": SIZE_CLASSES},
		"defense": {"type": "ref:defense", "required": true},
		"movement": {"type": "ref:movement", "required": true},
		"weapon": {"type": "ref:weapon"},
		"proficiency_pct": {"type": "int", "min": 0},
		"traits": {"type": "list:string"},
		"tags": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
		## Damage per tick to one breakable terrain cell within 1 m (arena 05
		## R3.6, sw-l1su.25). 0 = cannot break terrain.
		"demolish": {"type": "int", "min": 0},
	},
	"squad": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string"},
		"name": {"type": "string"},
		"faction": {"type": "string", "required": true},
		"doctrine": {"type": "string"},
		"members": {"type": "list:obj:squad_member", "required": true},
		"value": {"type": "int", "required": true, "min": 0},
		"capture_rate": {"type": "int", "min": 0},
		"sight": {"type": "fixed", "required": true},
		## Overworld stats this squad adds to its band's payload while it is
		## in the band (U1Q27, sw-63wt.3): stat -> amount (BAND_STATS).
		"overworld": {"type": "map:int", "keys": BAND_STATS},
		"formation": {"type": "obj:formation"},
		"pools": {"type": "map:obj:pool", "keys": SIMPL},
		"abilities": {"type": "list:ref:ability"},
		## Bases that ability bundles modify (R7Q4): concealment shrinks the
		## range at which plain Sight spots the squad; detection spots
		## concealed squads within its radius.
		"concealment_pct": {"type": "int", "min": 0, "max": 100},
		"detection_radius": {"type": "fixed", "min": 0},
		## Attack-side power per element (arena 04 §2.5 step 2, G3;
		## sw-l1su.23): percent, 100 by default; weather and fields add to it.
		## The strike op reads it.
		"power_pct": {"type": "map:int", "keys": DYN_DAMAGE_TYPES},
		"fire": {"type": "obj:squad_fire"},
		"keywords": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
		"legend_archetype": {"type": "string", "enum": ["damage", "tank", "scout", "sapper", "support"]},
		## Per battle order, the behaviour it runs (GDD 02 §2.15); unset
		## orders use the default behaviour (BattleRules.bh_*).
		"behaviours": {"type": "map:ref:behaviour", "keys": BATTLE_ORDERS},
	},
	## A squad behaviour (GDD 02 §2.15, U1Q12, sw-txnj.9): an ordered list of
	## components from BEHAVIOUR_COMPONENTS, each {"c": name, <params>}.
	## Checked by _check_behaviour.
	"behaviour": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"components": {"type": "list:dict", "required": true},
	},
	"ruleset": {
		"ticks_per_second": {"type": "int", "min": 1},
		"band_floor_pct": {"type": "map:int"},
		"morale_interval_ticks": {"type": "int", "min": 1},
		"morale_rate_per_s": {"type": "fixed"},
		"morale_leech_pct": {"type": "int", "min": 0, "max": 100},
		## A squad attacking a moving squad plans a new route when its
		## target is this far (metres) from where the route led (default 8).
		"route_replan_m": {"type": "fixed", "min": 0},
		## How far past its point an engaged attack-move may close on the
		## squad it fights, metres (default 15; U1Q29 leash).
		"chase_leash_m": {"type": "fixed", "min": 0},
		## Separation radius by unit size class, metres (U1Q10, GDD 02 §2.14
		## Separation and coherency): a unit closer than this to a unit of
		## another squad is pushed apart. Defaults small 0.4, medium 0.6,
		## large 1.2, huge 2.4.
		"separation_m": {"type": "map:fixed", "keys": SIZE_CLASSES, "min": 0},
		## How big a unit of each size class is drawn, metres (sw-txnj.20;
		## defaults small 2.0, medium 2.6, large 3.4, huge 4.8). A class
		## separation_m leaves out separates at a quarter of it.
		"body_m": {"type": "map:fixed", "keys": SIZE_CLASSES, "min": 0},
		## Whether units of one squad are pushed apart too (default true).
		"same_squad_separation": {"type": "bool"},
		## How recent a volley must be, in ticks, for the "under fire" pair
		## relation (SquadRelation; default one second of ticks).
		"relation_recent_fire_ticks": {"type": "int", "min": 1},
		"pool_defaults": {"type": "map:obj:pool"},
		## Registry pools (kind "pool") this ruleset's battles keep (sw-l1su.3).
		## Unlisted ones have no storage: they read 0 and take no flow, so a
		## battle without them hashes as before.
		"pools": {"type": "list:ref:pool"},
		"fire": {"type": "obj:fire"},
		## Melee space (sw-l1su.20, arena 05 §2.8): contact, lock and push.
		## Absent: none of it (core).
		"melee": {"type": "obj:melee"},
		## Conditional orders (sw-l1su.83, ArenaTriggers): absent, none.
		"triggers": {"type": "obj:triggers"},
		## Altitude (sw-l1su.85, Altitude): absent, every squad stays on
		## the ground.
		"altitude": {"type": "obj:altitude"},
		"height": {"type": "obj:height"},
		"sinks": {"type": "dict"},
		"floats": {"type": "dict"},
	},
	## An overworld plot feature (GDD 02 §2.9, 03 §3.5). A plot holds any
	## number of features; they are not terrain types. move_cost adds to the
	## map's base cost (a plot never costs less than 1). sight: radius in
	## hexes its controller sees. cache_value: Value picked up by the first
	## commander through; the feature is then removed. guard: neutral squads
	## that fight whoever enters. activity_cost: Value paid to perform an
	## activity here. converts_to: what the "convert" activity turns this
	## feature into (owned by the converting player).
	"hex_feature": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string"},
		"tile": {"type": "string"},
		## Drawing only (U1Q20-U1Q22, sw-63wt.4; the rules never read them):
		## ground features tile the hex (highest draw_order wins), paths draw
		## strips to sides whose neighbour holds a feature they connect with
		## (itself plus `connects`), sites take HexLayout slots by
		## layout_priority (higher first), then template ID. color: six hex
		## digits.
		"layer": {"type": "string", "enum": HEX_LAYERS},
		"draw_order": {"type": "int"},
		"layout_priority": {"type": "int"},
		"connects": {"type": "list:ref:hex_feature"},
		"color": {"type": "string"},
		"name": {"type": "string"},
		"tags": {"type": "list:string"},
		"move_cost": {"type": "int"},
		"impassable": {"type": "bool"},
		"sight": {"type": "int", "min": 0},
		"controllable": {"type": "bool"},
		"interaction": {"type": "string", "enum": HEX_INTERACTIONS},
		"activities": {"type": "list:string", "enum": HEX_ACTIVITIES},
		"value_per_turn": {"type": "int", "min": 0},
		"cache_value": {"type": "int", "min": 0},
		## Items the first commander through picks up into its War Chest;
		## the feature is then removed, like a cache.
		"items": {"type": "list:obj:item_grant"},
		"guard": {"type": "list:ref:squad"},
		## Inverted auto-resolve (R3Q17): a commander engaging with no
		## battleforce disperses this guard for this many turns (0 = never,
		## e.g. the final Angels).
		"dispersal_turns": {"type": "int", "min": 0},
		"activity_cost": {"type": "int", "min": 0},
		"converts_to": {"type": "ref:hex_feature"},
		## Squads the recruit activity offers here.
		"recruits": {"type": "list:obj:recruit_option"},
		## Commanders the hire activity offers here.
		"hires": {"type": "list:obj:hire_option"},
		## Squads it can produce for its owner; the owner selects one (the
		## first by default) and may run a supply line from it.
		"produces": {"type": "list:obj:production_option"},
		## Value per lost unit the refit activity restores here.
		"refit_cost": {"type": "int", "min": 0},
		## Owner actions (U1Q24): what its owner may do with it from anywhere
		## during planning (default rally and output for producers, else
		## none). buy takes one of `recruits` or `sells` per purchase, for its
		## cost plus remote_markup percent (default 25, rounded up), at most
		## purchases_per_turn a turn (default 1).
		"owner_actions": {"type": "list:string", "enum": HEX_OWNER_ACTIONS},
		"sells": {"type": "list:obj:item_option"},
		"remote_markup": {"type": "int", "min": 0},
		"purchases_per_turn": {"type": "int", "min": 0},
		## The battlefield its battles are fought on (else the map's).
		"battlefield": {"type": "ref:scenario"},
		## Answers its offer takes (uncertain features; default accept,
		## decline). Triggers decide what each does.
		"choices": {"type": "list:string"},
		"bundles": {"type": "list:ref:bundle"},
	},
	## Per-unit gear held in War Chests (GDD 02 §2.9, R3Q7, R4Q10). One item
	## equips one unit and fills one of its slots: `weapon` replaces the
	## unit's weapon, `defense` its defense, and an item with neither is a
	## kit. Its `bundles` apply to the carrying unit. `fits` lists unit
	## template IDs, unit tags or squad factions that may carry it (empty =
	## any unit). `value` is its worth in Value.
	"item": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"icon": {"type": "string"},
		"tags": {"type": "list:string"},
		"value": {"type": "int", "min": 0},
		"weapon": {"type": "ref:weapon"},
		"defense": {"type": "ref:defense"},
		"bundles": {"type": "list:ref:bundle"},
		"fits": {"type": "list:string"},
		## Overworld stats each equipped copy adds to its squad's band's
		## payload (sw-63wt.3): stat -> amount (BAND_STATS).
		"overworld": {"type": "map:int", "keys": BAND_STATS},
	},
	## A declarative trigger (GDD 03 §3.5, R3Q9, R6Q17): on an event, where
	## its data matches, if every check holds, do the actions. See
	## TriggerRules for the checks and actions of each context.
	"trigger": {
		"on": {"type": "string", "required": true},
		"where": {"type": "dict"},
		"if": {"type": "list:dict"},
		"do": {"type": "list:dict", "required": true},
		"max_fires": {"type": "int", "min": 0},
		"after_turns": {"type": "int", "min": 0},
		"text": {"type": "string"},
	},
	## A dialogue graph (GDD 03 §3.5, R3Q18): nodes of lines and choices whose
	## effects are sim variables (dispositions). See Dialogue.
	"dialogue": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"start": {"type": "string", "required": true},
		"nodes": {"type": "dict", "required": true},
	},
	## A glossary term (GDD 07, R1Q3, R3Q10, R8Q10): the source of hoverable,
	## context-aware tooltips. `name` and `text` are the English fallbacks of
	## the translation keys "term.<id>.name" / "term.<id>.text". `aliases`
	## also link to it in text. `context` names where its live value comes
	## from: "stat:<stat ID>", "pool:<SIMPL pool>", "bad_hit", "band" or
	## "units". `lower_is_better` flips which way a modified value is good.
	"term": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string", "required": true},
		"category": {"type": "string"},
		"aliases": {"type": "list:string"},
		"see": {"type": "list:string"},
		"decisions": {"type": "list:string"},
		"context": {"type": "string"},
		"lower_is_better": {"type": "bool"},
	},
	## A commander (GDD 02 §2.3, §2.9): anchors an army and moves on the
	## overworld. movement_points: per turn, in the map's move-cost units.
	## sight: radius in hexes. squad: the commander's own squad in battles.
	"commander": {
		## Drawing only (sw-kys.3): a package asset ID ("pkg:id", or a bare id).
		"icon": {"type": "string"},
		"name": {"type": "string"},
		"tags": {"type": "list:string"},
		"movement_points": {"type": "int", "required": true, "min": 1},
		"sight": {"type": "int", "min": 0},
		"squad": {"type": "ref:squad"},
		## Squads the commander starts with, besides its own.
		"army": {"type": "list:ref:squad"},
		## Most squads the army holds, besides the commander's own.
		"army_cap": {"type": "int", "min": 0},
	},
	## A band kind (U1Q27): the kinds of commander-less squad groups. The core
	## kinds are band_garrison (holding a hex) and band_caravan (sent
	## somewhere). sight: radius in hexes. movement_points: per turn, in the
	## map's move-cost units. payload_stats: the overworld stats its payload
	## may raise; caps: stat -> most its payload may add (sw-63wt.3).
	"band": {
		"icon": {"type": "string"},
		"name": {"type": "string"},
		"sight": {"type": "int", "min": 0},
		"movement_points": {"type": "int", "min": 1},
		"payload_stats": {"type": "list:string", "enum": BAND_STATS},
		"caps": {"type": "map:int", "keys": BAND_STATS},
	},
	## A seeded overworld map template (R3Q13): an empty width x height hex
	## rectangle (odd-r offset rows) that its passes fill with features.
	## `starts` places each player's starting commanders.
	"overworld_map": {
		"name": {"type": "string"},
		"width": {"type": "int", "required": true, "min": 1},
		"height": {"type": "int", "required": true, "min": 1},
		"base_move_cost": {"type": "int", "min": 1},
		"passes": {"type": "list:obj:map_pass", "required": true},
		"starts": {"type": "list:obj:map_start"},
		"battleforce": {"type": "obj:battleforce_cap"},
		## The battlefield engagements are fought on by default: terrain,
		## zones, victory, and two deployment areas the sides are given.
		"battle_scenario": {"type": "ref:scenario"},
		## Optional overrides (U1Q27): band_garrison's sight and
		## band_caravan's movement points on this map (unset = the band's).
		"detachment_sight": {"type": "int", "min": 0},
		"convoy_movement": {"type": "int", "min": 1},
		## Skirmish win condition (A2Q2): a side wins when every enemy
		## commander is defeated (OverworldVictory).
		"elimination": {"type": "bool"},
		## A two-player mirror map (A2Q3): every pass but fill and every
		## start is repeated at the hex rotated 180 degrees, with players
		## 1 and 2 swapped. Needs an even height (the rotation is then an
		## exact hex symmetry). A scatter's count is per side.
		"mirror": {"type": "bool"},
		## Campaign scripting for this map (TriggerRules).
		"triggers": {"type": "list:ref:trigger"},
	},
	## An archetype preset for battleforce auto-fill (R2Q1): squads with a
	## feature (legend archetype, doctrine or keyword) earlier in `prefer`
	## come first, strongest first within a rank; `avoid` is never picked.
	"battleforce_preset": {
		"name": {"type": "string"},
		"prefer": {"type": "list:string"},
		"avoid": {"type": "list:string"},
	},
	## A battlefield as an ordered shape list (GDD 03 section 3.5, O1Q11).
	"battle_map": {
		"name": {"type": "string"},
		"width": {"type": "int", "required": true, "min": 1},
		"height": {"type": "int", "required": true, "min": 1},
		"base": {"type": "ref:feature", "required": true},
		"cells": {"type": "list:obj:map_cell"},
	},
	## A registry pool (02 §3.2, G-4, G-5; sw-l1su.3): an entry after the five
	## SIMPL pools. scope squad: one per squad; handler: one per player,
	## shared by its squads (flows on any of them reach it). capacity and
	## start are whole points; regen_per_turn adds at the start of each
	## planning turn from from_turn (default 2). No drift, no bands' events.
	## A battle keeps it only if its ruleset lists it in `pools`.
	"pool": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"scope": {"type": "string", "required": true, "enum": POOL_SCOPES},
		"capacity": {"type": "int", "required": true, "min": 1},
		"start": {"type": "int", "min": 0},
		"regen_per_turn": {"type": "int", "min": 0},
		"from_turn": {"type": "int", "min": 1},
		## Momentum (02 R-MO1, R-MO2; sw-l1su.41): points a squad-scoped pool
		## gains when its squad lands a hit that deals damage (`hit_landed`),
		## and loses at the end of a turn in which it landed none.
		"gain_on": {"type": "obj:pool_gain"},
		"idle_loss_per_turn": {"type": "int", "min": 0},
		## Display only: how a meter draws it.
		"shown_as": {"type": "string", "enum": ["pips", "meter"]},
		"marks": {"type": "list:int"},
	},
	## Weather (arena 04 §2.7, G10; sw-l1su.23): a battle field record, not a
	## status. While it lasts every squad on the field holds its bundle (its
	## "while" modifiers such as squad.power_pct.<element>, squad.sight and
	## squad.concealment_pct, and its "every" effects such as dust damage).
	## A scenario's `weather` sets the start and the schedule; the set_weather
	## op changes it from the next turn.
	"weather": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"turns": {"type": "int", "min": 1},
		"bundle": {"type": "ref:bundle"},
		## Drawing only.
		"color": {"type": "string"},
	},
	## Element reactions (arena 04 §2.9, G13; 11 §3a; sw-l1su.24): when a hit
	## of `element` lands on a creature standing on (or within `within_m` of)
	## a cell of one of `on` (effective features: placed terrain counts), do
	## one thing: "replace" those cells with `becomes` for lifetime_turns
	## (0 = until removed), "clear" them back to their base feature, or
	## "conduct" pct percent of the hit to every other creature standing on
	## `on` within within_m (a derived hit: depth 1, does not chain). Rules
	## run in ID order; only hits of depth 0 react.
	"element_reaction": {
		"element": {"type": "string", "required": true, "enum": DYN_DAMAGE_TYPES},
		"on": {"type": "list:ref:feature", "required": true},
		"do": {"type": "string", "required": true, "enum": ["replace", "clear", "conduct"]},
		"becomes": {"type": "ref:feature"},
		"lifetime_turns": {"type": "int", "min": 0},
		"within_m": {"type": "fixed", "min": 0},
		"pct": {"type": "int", "min": 0, "max": 100},
		"text": {"type": "string"},
	},
	## Creature Arena (docs/design/arena, sw-l1su.2). A format record: the
	## sides' bench sizes, the field, the start stands and the victory rule.
	## Compiled by _check_format; the sim does not read formats yet.
	"battle_format": {
		"name": {"type": "string"},
		"brought": {"type": "int", "required": true, "min": 1},
		"roster": {"type": "int", "required": true, "min": 1},
		"active": {"type": "int", "required": true, "min": 1},
		"preview": {"type": "obj:format_preview"},
		"switch": {"type": "obj:format_switch"},
		## Mid-turn re-tasking (sw-l1su.69, ArenaRetask).
		"retask": {"type": "bool"},
		## Handlers watch the whole field (sw-l1su.95.1): intent orders
		## (BattleIntents) aim at any foe on it, seen or not.
		"handlers_see_field": {"type": "bool"},
		"map": {"type": "ref:battle_map", "required": true},
		"ticks_per_turn": {"type": "int", "required": true, "min": 1},
		"stands": {"type": "list:obj:format_stand", "required": true},
		## Where a side's creatures land (sw-l1su.68): a half-disc from the
		## midpoint of its own edge, radius_m plus per_command_m for each
		## command grade of its handler above 1.
		"deploy_arc": {"type": "obj:format_deploy_arc"},
		"clock": {"type": "obj:format_clock"},
		"victory": {"type": "obj:format_victory", "required": true},
		"orders_allowed": {"type": "list:string", "enum": BATTLE_ORDERS + INTENT_ORDERS},
		"handler_commands": {"type": "list:string", "enum": HANDLER_COMMANDS},
	},
	## A saved team (sw-l1su.95.3; arena 01 §3.2): the creatures a handler
	## brings, in roster order, for a battle-only skirmish to start from (the
	## skirmish setup offers it for either side). `format` (optional) is the
	## format it is built for; `handler` (optional) the AI controller profile
	## that plays it best. `loadouts` (optional, sw-4upn.12) is one entry per
	## roster place, in `team` order: the abilities each creature brings
	## instead of its default (checked by BattleScenarios against the
	## creature's learnable list at battle compile).
	"team_sheet": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"team": {"type": "list:ref:creature", "required": true},
		"format": {"type": "ref:battle_format"},
		"handler": {"type": "ref:controller_profile"},
		"loadouts": {"type": "list:obj:team_sheet_loadout"},
	},
	## A creature template (01 §3.3, 02 §3.4): one unit, with an element, a
	## value for the score and one to four moves. Compiled by _check_creature.
	"creature": {
		## Drawing only: a portrait asset and animated art (sw-l1su.51).
		"icon": {"type": "string"},
		"sprite": {"type": "obj:sprite_set"},
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"element": {"type": "string", "required": true},
		## A second type (arena 04 §2.3, sw-l1su.17): the matchup is the
		## product of the chart against both.
		"element2": {"type": "string"},
		"hp": {"type": "int", "required": true, "min": 1},
		"value": {"type": "int", "required": true, "min": 0},
		"moves": {"type": "list:ref:move", "required": true},
		## The core unit whose movement, defence and weapon the creature
		## borrows until moves run in the sim (sw-l1su.11; moves as weapons
		## are sw-l1su.16). Its hp is the creature's. A creature without one
		## cannot enter a battle.
		"unit": {"type": "ref:unit"},
		## Overrides its unit's demolish (arena 05 R3.6, sw-l1su.25).
		"demolish": {"type": "int", "min": 0},
		## Abilities the creature's squad knows (sw-l1su.25: terrain moves such
		## as Boulder Toss run as point abilities until moves run in the sim).
		"abilities": {"type": "list:ref:ability"},
		## Abilities it can learn (sw-l1su.99, arena 02 R-M1): up to
		## LEARNABLE_MAX, none of them in `abilities`. `abilities` stays its
		## default loadout; a battle's loadout (a workshop squad's `loadout`,
		## ArenaMatch.set_loadout) picks up to LOADOUT_MAX from both lists.
		"learnable": {"type": "list:ref:ability"},
		## Sight radius in metres (default 40).
		"sight": {"type": "fixed", "min": 0},
		## The strike formula's attack and defence (arena 02 §2.8; default 100).
		"attack": {"type": "int", "min": 1},
		"defence": {"type": "int", "min": 1},
		## Its team role, shown on its card: sweeper, tank, support,
		## artillery, controller, disruptor or skirmisher (sw-l1su.54).
		"role": {"type": "string", "enum": ["sweeper", "tank", "support", "artillery", "controller", "disruptor", "skirmisher"]},
		## Overrides its unit's size class: how big it is drawn and how far
		## it keeps from others (ruleset body_m, separation_m).
		"size_class": {"type": "string", "enum": SIZE_CLASSES},
		## Its battlefield doctrine (sw-l1su.58, arena 06): how it fights an
		## order, its maneuver and its Legend evolution.
		"archetype": {"type": "ref:archetype"},
		## SIMPL grades: how well it reads the field and keeps going.
		"simpl": {"type": "obj:creature_simpl"},
		## How well it follows its handler, 1 (wilful) to 5 (drilled).
		"training": {"type": "int", "min": 1, "max": 5, "stat": false},
		## Its pace class (sw-l1su.71): the squad keyword pace_<pace>, which
		## effect selectors read (an inversion field slows the fast and speeds
		## the slow). Absent: from its body's run speed (ArenaCreatures.pace_of).
		"pace": {"type": "string", "enum": ["fast", "medium", "slow"]},
		## How it picks a foe when it makes its own call (sw-l1su.71), most
		## important first: fighting freely and aiming its abilities. Ties go
		## to the next preference, then the squad key. Empty: the older rules.
		"prefers": {"type": "list:string", "enum": PREFERENCES},
		## Extra squad keywords (sw-l1su.118): reach_air lets its direct
		## shots hit a squad aloft (Altitude.shot_reaches).
		"keywords": {"type": "list:string", "enum": ["reach_air"]},
	},
	## A Creature Arena archetype (sw-l1su.58, arena 06 §2): a battlefield
	## doctrine. `band_pct` is where it wants to fight, as [min, max] percent
	## of its weapon's reach (empty: close until in reach); `gait` when it
	## runs; `boldness` the danger it accepts before balking, and `balk` what
	## it does then; `maneuver` (a self ability paid in Stamina) and its use;
	## `evolution` (a one-charge ability it uses when its Legend surges) and
	## `legend`, which actions float its Legend (the sim's archetypes).
	"archetype": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"legend": {"type": "string", "required": true, "enum": ["damage", "tank", "scout", "sapper", "support"]},
		"band_pct": {"type": "list:int"},
		"gait": {"type": "string", "required": true, "enum": ["sprint", "cruise", "steady", "reckless"]},
		"boldness": {"type": "int", "required": true, "min": 0, "max": 100, "stat": false},
		"balk": {"type": "string", "required": true, "enum": ["hold", "withdraw", "press"]},
		"maneuver": {"type": "ref:ability"},
		"maneuver_use": {"type": "string", "enum": ["dodge", "dash_in", "dash_out", "charge", "brace"]},
		"evolution": {"type": "ref:ability"},
		## Squad behaviours by order (GDD 02 §2.15), as a squad template's.
		"behaviours": {"type": "map:ref:behaviour", "keys": BATTLE_ORDERS},
	},
	## The arena's judgement table (sw-l1su.58, arena 06 §3): five entries
	## each, one per grade 1-5. Instinct: the range error before the first
	## volley and the extra error at a Broken Instinct (percent of the
	## distance). Prowess: fire discipline (target precision). Stamina:
	## capacity and recovery (tenths of a percent of capacity a second).
	## Morale: its start and Neutral (percent). Training: nerve added.
	## Danger: per foe that can reach it (doubled when its element is strong
	## against it, halved when resisted), less per ally near it, and per 10% of
	## HP lost; `beyond_margin`:
	## how far below its nerve the danger must be for a drilled, Primed
	## creature to go above and beyond.
	"judgement": {
		"name": {"type": "string"},
		"instinct_error_pct": {"type": "list:int", "required": true},
		"fray_error_pct": {"type": "list:int", "required": true},
		"discipline_pct": {"type": "list:int", "required": true},
		"stamina_capacity": {"type": "list:int", "required": true},
		"stamina_recovery_tenths": {"type": "list:int", "required": true},
		"morale_pct": {"type": "list:int", "required": true},
		"training_nerve": {"type": "list:int", "required": true},
		"danger_per_foe": {"type": "int", "required": true, "min": 0, "stat": false},
		"danger_cover_per_ally": {"type": "int", "min": 0, "stat": false},
		"danger_per_10pct_hp_lost": {"type": "int", "required": true, "min": 0, "stat": false},
		"beyond_margin": {"type": "int", "required": true, "min": 0, "stat": false},
		## The lowest training grade that reads shots and may sidestep them
		## (sw-l1su.81; the order's dodge flag). Absent: never.
		"dodge_min_training": {"type": "int", "min": 1, "max": 6, "stat": false},
		## The judgement's rules (ArenaJudgement.DEFAULTS holds today's values,
		## used where a package leaves one out). Metres and seconds are fixed.
		## How long a turn is, for the distance a creature can walk in it (s).
		"turn_s": {"type": "fixed", "min": 0, "stat": false},
		## How far a foe can close in a turn, for danger and threat (m).
		"closing_m": {"type": "fixed", "min": 0, "stat": false},
		## Stamina share below which a creature will not run (percent).
		"run_floor_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		## Allies this close to where an order sends it cover it (m).
		"cover_m": {"type": "fixed", "min": 0, "stat": false},
		## The morale share that counts as neutral for nerve (percent).
		"morale_neutral_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		## Wilful: at or below this training, and boldness at or above this
		## (or a press balk), it goes for a foe within reach plus wilful_reach_m.
		"wilful_training": {"type": "int", "min": 1, "max": 6, "stat": false},
		"wilful_boldness": {"type": "int", "min": 0, "max": 100, "stat": false},
		"wilful_reach_m": {"type": "fixed", "min": 0, "stat": false},
		## Above and beyond: at or above this training and this morale share.
		"beyond_training": {"type": "int", "min": 1, "max": 6, "stat": false},
		"beyond_morale_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		## Nerve added each time the handler repeats an order the creature balked at.
		"insist_nerve": {"type": "int", "min": 0, "stat": false},
		## A withdrawing creature whose fall back would gain less than this (m)
		## is cornered and fights instead.
		"cornered_m": {"type": "fixed", "min": 0, "stat": false},
	},
	## The arena AI handler's doctrine (sw-l1su.104, .78, .79, .35; read by
	## ArenaAI in src/api/arena): how an AI handler picks loadouts and leads
	## at preview, when it switches and what its creatures fight first. Plain
	## data, so a controller profile can carry or point at it later. `switch`,
	## `temperament`,
	## `leads`, `loadout` and `targeting` are open dictionaries documented in
	## ArenaAI; `formats` maps a format ID to overrides of the same blocks.
	"handler_ai": {
		"name": {"type": "string"},
		"text": {"type": "string"},
		"switch": {"type": "dict"},
		"leads": {"type": "dict"},
		"loadout": {"type": "dict"},
		"targeting": {"type": "dict"},
		"temperament": {"type": "dict"},
		"fields": {"type": "dict"},
		"formats": {"type": "dict"},
		## The battle params a controller profile may set (ArenaHandler.defaults):
		## a profile's own params win; these are what it plays by otherwise.
		"heal_below_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		"buff_within_m": {"type": "fixed", "min": 0, "stat": false},
		"switch_below_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		"switch_into_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		"low_hp_pct": {"type": "int", "min": 0, "max": 100, "stat": false},
		"field_within_m": {"type": "fixed", "min": 0, "stat": false},
		"repeat_max": {"type": "int", "min": 1, "stat": false},
	},
	## A handler trait (sw-l1su.33, arena 03 §3.7): a block laid over a
	## handler's play, scaled by the profile's assist dial (ArenaHandler).
	## params: overrides of the handler params (ArenaHandler.DEFAULTS);
	## doctrine: overrides of the handler_ai blocks (ArenaAI.doctrine);
	## stats: what its creatures are placed with (hp_pm, bundle, fire_policy;
	## ArenaScenario); mult and rules are the spec's utility weights and
	## reactive rules, kept as data for the utility scorer (not played yet).
	"handler_trait": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"mult": {"type": "dict"},
		"params": {"type": "dict"},
		"doctrine": {"type": "dict"},
		"stats": {"type": "dict"},
		"rules": {"type": "list:dict"},
	},
	## A creature move (02 §2.2 shape, without bundles): its element, class,
	## power, accuracy and reach. Compiled by _check_move. Moves are not
	## abilities: an ability has no move block.
	"move": {
		"name": {"type": "string", "required": true},
		"text": {"type": "string"},
		"element": {"type": "string", "required": true},
		"class": {"type": "string", "required": true, "enum": ARENA_CLASSES},
		"power": {"type": "int", "required": true, "min": 0},
		"accuracy_pm": {"type": "int", "required": true, "min": 0, "max": 1000},
		"contact": {"type": "bool"},
		"range_m": {"type": "fixed", "required": true, "min": 0},
		"points": {"type": "int", "required": true, "min": 1},
		"cooldown_turns": {"type": "int", "min": 0},
		"costs": {"type": "map:int", "keys": DYN_POOLS},
	},
	## The element chart (04 §3.3): one row per attacking element. Compiled by
	## _check_element_chart, which checks the element tags and the counts.
	"element_chart": {
		"rows": {"type": "list:obj:chart_row", "required": true},
	},
	"scenario": {
		"name": {"type": "string"},
		"ruleset": {"type": "ref:ruleset", "required": true},
		## Either `map`, or width + height + terrain_default (BattleRules
		## checks). Inline `terrain` rectangles apply after the map.
		"map": {"type": "ref:battle_map"},
		"width": {"type": "int", "min": 1},
		"height": {"type": "int", "min": 1},
		"ticks_per_turn": {"type": "int", "required": true, "min": 1},
		## Creature Arena (sw-l1su.10): the battle_format whose switch block
		## the battle uses (BattleRules._compile_format). Optional.
		"format": {"type": "ref:battle_format"},
		## open (default): sides place their squads in their areas during
		## turn-1 Planning (BattleDeploy); fixed: no deployment step.
		"deployment": {"type": "string", "enum": ["open", "fixed"]},
		"terrain_default": {"type": "ref:feature"},
		"terrain": {"type": "list:obj:terrain_rect"},
		"zones": {"type": "list:obj:zone"},
		"sides": {"type": "list:obj:side", "required": true},
		## Creature Arena (sw-l1su.11): one team sheet per side. A side with a
		## team lists no squads; the battle opens with the format's preview.
		"teams": {"type": "list:obj:scenario_team"},
		## Squads placed at their own points (sw-tdz); the rest deal evenly.
		"placed": {"type": "list:obj:placed"},
		"victory": {"type": "obj:victory", "required": true},
		"end_hooks": {"type": "obj:end_hooks"},
		"triggers": {"type": "list:ref:trigger"},
		## Weather (arena 04 §2.7, sw-l1su.23): the start and a repeating
		## schedule. Optional; no weather by default.
		"weather": {"type": "obj:weather_plan"},
	},
}


## The damage types a template table defines: tags flagged damage_type. The
## core four come first in their fixed order, any others follow sorted, so a
## type's index is stable and deterministic.
static func damage_types(table: TemplateTable) -> Array[String]:
	var flagged := {}
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "tag" and table.values_of(tid).get("damage_type", false):
			flagged[tid] = true
	var out: Array[String] = []
	for dt in DAMAGE_TYPES:
		if flagged.has(dt):
			out.append(dt)
	var extra: Array[String] = []
	for tid: String in flagged:
		if not DAMAGE_TYPES.has(tid):
			extra.append(tid)
	extra.sort()
	out.append_array(extra)
	return out


## The pool registry's names for a template table: the five SIMPL pools,
## then every "pool" template sorted by id (sw-l1su.3). A pool index is its
## position here.
static func pool_names(table: TemplateTable) -> Array[String]:
	var out: Array[String] = SIMPL.duplicate()
	var extra: Array[String] = []
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "pool" and not SIMPL.has(tid):
			extra.append(tid)
	extra.sort()
	out.append_array(extra)
	return out


## Allowed keys of a map spec: its list, or the damage types or pools for a
## sentinel.
static func keys_of(fs: Dictionary, types: Array[String] = _active_damage_types, pools: Array[String] = _active_pools) -> Array:
	var k: Variant = fs.get("keys", [])
	return _resolve(k, types, pools)


## Allowed values of a string spec: its enum, or the damage types or pools
## for a sentinel.
static func enum_of(fs: Dictionary, types: Array[String] = _active_damage_types, pools: Array[String] = _active_pools) -> Array:
	var e: Variant = fs.get("enum", [])
	return _resolve(e, types, pools)


static func _resolve(v: Variant, types: Array[String], pools: Array[String]) -> Variant:
	if typeof(v) == TYPE_STRING:
		if v == DYN_DAMAGE_TYPES:
			return types
		if v == DYN_POOLS:
			return pools
	return v


## Validates every non-abstract template. Returns error strings.
static func validate(table: TemplateTable) -> PackedStringArray:
	var errors := PackedStringArray()
	_active_damage_types = damage_types(table)
	_active_pools = pool_names(table)
	for tid in table.ids():
		if table.is_abstract(tid):
			continue
		var kind := table.kind_of(tid)
		if not KINDS.has(kind):
			errors.append("%s: unknown kind '%s'" % [tid, kind])
			continue
		_check_object(table.values_of(tid), KINDS[kind], tid, "", table, errors)
		if kind == "dialogue":
			for e in Dialogue.problems(table.values_of(tid)):
				errors.append("%s: %s" % [tid, e])
		elif kind == "behaviour":
			_check_behaviour(table.values_of(tid), tid, table, errors)
		elif kind == "battle_map":
			_check_map_elevation(table.values_of(tid), tid, errors)
		elif kind == "battle_format":
			_check_format(table.values_of(tid), tid, table, errors)
		elif kind == "creature":
			_check_creature(table.values_of(tid), tid, table, errors)
		elif kind == "move":
			_check_move(table.values_of(tid), tid, table, errors)
		elif kind == "element_chart":
			_check_element_chart(table.values_of(tid), tid, table, errors)
		elif kind == "pool":
			_check_pool(table.values_of(tid), tid, errors)
		elif kind == "judgement":
			_check_judgement(table.values_of(tid), tid, errors)
		elif kind == "archetype":
			_check_archetype(table.values_of(tid), tid, errors)
	return errors


## A registry pool (sw-l1su.3): never a SIMPL name (00-overview: no arena pool
## borrows a main-track pool's name); start within capacity.
static func _check_pool(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	if SIMPL.has(tid):
		errors.append("%s: a pool template may not reuse a SIMPL pool's name" % tid)
	var cap: Variant = values.get("capacity")
	var start: Variant = values.get("start", 0)
	if typeof(cap) == TYPE_INT and typeof(start) == TYPE_INT and start > cap:
		errors.append("%s: 'start' (%d) is above 'capacity' (%d)" % [tid, start, cap])


## The ids of the element tags (tag templates with element: true), sorted.
static func element_tags(table: TemplateTable) -> PackedStringArray:
	var out := PackedStringArray()
	for tid in table.ids():
		if not table.is_abstract(tid) and table.kind_of(tid) == "tag" and table.values_of(tid).get("element", false) == true:
			out.append(tid)
	out.sort()
	return out


## A cell with elevation paints no feature and stamps nothing (05 §3.2).
static func _check_map_elevation(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	var cells: Variant = values.get("cells", [])
	if typeof(cells) != TYPE_ARRAY:
		return  # reported by the field check
	for i in (cells as Array).size():
		var c: Variant = cells[i]
		if typeof(c) != TYPE_DICTIONARY or not (c as Dictionary).has("elevation"):
			continue
		if (c as Dictionary).has("feature") or (c as Dictionary).has("stamp"):
			errors.append("%s: cells/%d sets 'elevation' and also 'feature' or 'stamp'; use one entry per shape" % [tid, i])


## A format's bench and stands (01 §3.1, step 1): active fits in brought and
## roster, the roster fits in brought, one stand per active slot (slots 1 to
## active, each once), and every stand on the format's map, on its own cell.
static func _check_format(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var brought: Variant = values.get("brought")
	var roster: Variant = values.get("roster")
	var active: Variant = values.get("active")
	if typeof(brought) == TYPE_INT and typeof(active) == TYPE_INT and active > brought:
		errors.append("%s: 'active' (%d) is above 'brought' (%d)" % [tid, active, brought])
	if typeof(roster) == TYPE_INT and typeof(active) == TYPE_INT and active > roster:
		errors.append("%s: 'active' (%d) is above 'roster' (%d)" % [tid, active, roster])
	if typeof(brought) == TYPE_INT and typeof(roster) == TYPE_INT and roster > brought:
		errors.append("%s: 'roster' (%d) is above 'brought' (%d)" % [tid, roster, brought])
	var stands: Variant = values.get("stands", [])
	if typeof(stands) != TYPE_ARRAY:
		return  # reported by the field check
	if typeof(active) == TYPE_INT and (stands as Array).size() != active:
		errors.append("%s: needs one stand per active slot (%d), has %d" % [tid, active, (stands as Array).size()])
	var map_id: Variant = values.get("map")
	var width := -1
	var height := -1
	if typeof(map_id) == TYPE_STRING and table.has(map_id) and table.kind_of(map_id) == "battle_map":
		width = int(table.values_of(map_id).get("width", -1))
		height = int(table.values_of(map_id).get("height", -1))
	var slots := {}
	var cells := {}
	for i in (stands as Array).size():
		var s: Variant = stands[i]
		if typeof(s) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var slot: Variant = s.get("slot")
		if typeof(slot) == TYPE_INT:
			if slots.has(slot):
				errors.append("%s: stands/%d repeats slot %d" % [tid, i, slot])
			slots[slot] = true
			if typeof(active) == TYPE_INT and (slot > active or slot < 1):
				errors.append("%s: stands/%d slot %d is outside 1..%d" % [tid, i, slot, active])
		var x: Variant = s.get("x")
		var y: Variant = s.get("y")
		if typeof(x) != TYPE_INT or typeof(y) != TYPE_INT:
			continue
		if width >= 0 and (x >= width or y >= height):
			errors.append("%s: stands/%d at (%d, %d) is off the %dx%d map" % [tid, i, x, y, width, height])
		var cell := Vector2i(x, y)
		if cells.has(cell):
			errors.append("%s: stands/%d shares cell (%d, %d) with another stand" % [tid, i, x, y])
		cells[cell] = true


## A creature names an element tag and one to four moves (02 §3.8).
static func _check_creature(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var element: Variant = values.get("element")
	if typeof(element) == TYPE_STRING and not element_tags(table).has(element):
		errors.append("%s: 'element' '%s' is not an element tag (element: true)" % [tid, element])
	var moves: Variant = values.get("moves", [])
	if typeof(moves) == TYPE_ARRAY and ((moves as Array).size() < 1 or (moves as Array).size() > 4):
		errors.append("%s: 'moves' needs one to four moves, has %d" % [tid, (moves as Array).size()])
	var learn: Variant = values.get("learnable", [])
	var own: Variant = values.get("abilities", [])
	if typeof(learn) == TYPE_ARRAY:
		if (learn as Array).size() > LEARNABLE_MAX:
			errors.append("%s: 'learnable' holds at most %d abilities, has %d" % [tid, LEARNABLE_MAX, (learn as Array).size()])
		var seen := {}
		for a: Variant in learn:
			if seen.has(a):
				errors.append("%s: 'learnable' names '%s' twice" % [tid, a])
			elif typeof(own) == TYPE_ARRAY and (own as Array).has(a):
				errors.append("%s: '%s' is in both 'abilities' and 'learnable'" % [tid, a])
			seen[a] = true


## Every judgement table has one entry per grade (five).
static func _check_judgement(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	for k: String in ["instinct_error_pct", "fray_error_pct", "discipline_pct", "stamina_capacity",
			"stamina_recovery_tenths", "morale_pct", "training_nerve"]:
		var a: Variant = values.get(k, [])
		if typeof(a) == TYPE_ARRAY and (a as Array).size() != 5:
			errors.append("%s: '%s' needs five entries (grades 1-5), has %d" % [tid, k, (a as Array).size()])


## An archetype's band is empty or [min, max] percent, 0 <= min <= max; a
## maneuver comes with its use.
static func _check_archetype(values: Dictionary, tid: String, errors: PackedStringArray) -> void:
	var b: Variant = values.get("band_pct", [])
	if typeof(b) == TYPE_ARRAY and not (b as Array).is_empty():
		if (b as Array).size() != 2 or int(b[0]) < 0 or int(b[0]) > int(b[1]):
			errors.append("%s: 'band_pct' is [min, max] percent with min <= max" % tid)
	if values.has("maneuver") != values.has("maneuver_use"):
		errors.append("%s: 'maneuver' and 'maneuver_use' go together" % tid)


## A move's element is an element tag. A standard or signature move deals
## damage, so its power is above zero. A contact move reaches at most 2.5 m.
static func _check_move(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var element: Variant = values.get("element")
	if typeof(element) == TYPE_STRING and not element_tags(table).has(element):
		errors.append("%s: 'element' '%s' is not an element tag (element: true)" % [tid, element])
	var cls: Variant = values.get("class")
	var power: Variant = values.get("power")
	if cls in ["standard", "signature"] and typeof(power) == TYPE_INT and power <= 0:
		errors.append("%s: a %s move needs 'power' above 0" % [tid, cls])
	if values.get("contact", false) == true and values.has("range_m") and to_fixed(values["range_m"]) > to_fixed(CONTACT_RANGE_MAX_M):
		errors.append("%s: a contact move has 'range_m' above %s" % [tid, CONTACT_RANGE_MAX_M])


## An element chart (04 §3.3). Every attacker and every named defender is an
## element tag; every value is 0, 50, 100 or 200; every element has one row;
## every attacker has at least two strong entries (200) and one resisted
## entry (under 100); every element is hit for 200 and resisted by some attacker.
static func _check_element_chart(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var elements := element_tags(table)
	if elements.is_empty():
		errors.append("%s: no element tags (element: true) to chart" % tid)
		return
	var rows: Variant = values.get("rows", [])
	if typeof(rows) != TYPE_ARRAY:
		return  # reported by the field check
	var by_attack := {}  # attacker -> {defender: value}
	for i in (rows as Array).size():
		var row: Variant = rows[i]
		if typeof(row) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var attack: Variant = row.get("attack")
		if typeof(attack) != TYPE_STRING or not elements.has(attack):
			errors.append("%s: rows/%d attacks with '%s', which is not an element tag" % [tid, i, attack])
			continue
		if by_attack.has(attack):
			errors.append("%s: rows/%d repeats the row for '%s'" % [tid, i, attack])
			continue
		var against: Variant = row.get("against", {})
		if typeof(against) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var entries := {}
		for defender: Variant in against:
			var v: Variant = against[defender]
			if not elements.has(defender):
				errors.append("%s: rows/%d names '%s', which is not an element tag" % [tid, i, defender])
			if typeof(v) != TYPE_INT or not CHART_VALUES.has(v):
				errors.append("%s: rows/%d '%s' is %s; chart values are 0, 50, 100 or 200" % [tid, i, defender, v])
				continue
			entries[defender] = v
		by_attack[attack] = entries
	for e in elements:
		if not by_attack.has(e):
			errors.append("%s: element '%s' has no row" % [tid, e])
			continue
		var strong := 0
		var resisted := 0
		for d: String in by_attack[e]:
			if by_attack[e][d] == 200:
				strong += 1
			elif by_attack[e][d] < 100:
				resisted += 1
		if strong < 2:
			errors.append("%s: attacker '%s' has %d strong entries; needs at least 2" % [tid, e, strong])
		if resisted < 1:
			errors.append("%s: attacker '%s' has no resisted entry" % [tid, e])
	for d in elements:
		var hit_strong := false
		var resisted_by := false
		for a: String in by_attack:
			var v: Variant = by_attack[a].get(d, 100)
			hit_strong = hit_strong or v == 200
			resisted_by = resisted_by or v < 100
		if not hit_strong:
			errors.append("%s: '%s' is never hit for 200 by any element" % [tid, d])
		if not resisted_by:
			errors.append("%s: '%s' is never resisted by any element" % [tid, d])


## A behaviour's components (sw-txnj.9): each a known component, at most once,
## with only its own parameters, each of the right type.
static func _check_behaviour(values: Dictionary, tid: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var list: Variant = values.get("components", [])
	if typeof(list) != TYPE_ARRAY:
		return  # reported by the field check
	var seen := {}
	for i in (list as Array).size():
		var entry: Variant = list[i]
		var path := "components/%d" % i
		if typeof(entry) != TYPE_DICTIONARY:
			continue  # reported by the field check
		var c: Variant = entry.get("c")
		if typeof(c) != TYPE_STRING or not BEHAVIOUR_COMPONENTS.has(c):
			errors.append("%s: '%s' has unknown behaviour component '%s' (allowed: %s)" % [tid, path, c, BEHAVIOUR_COMPONENTS.keys()])
			continue
		if seen.has(c):
			errors.append("%s: '%s' repeats behaviour component '%s'" % [tid, path, c])
		seen[c] = true
		var spec: Dictionary = BEHAVIOUR_COMPONENTS[c]
		var params := {}
		for key: Variant in entry:
			if key == "c":
				continue
			if not spec.has(key):
				errors.append("%s: '%s' (%s) has unknown parameter '%s' (allowed: %s)" % [tid, path, c, key, spec.keys()])
				continue
			params[key] = entry[key]
		_check_object(params, spec, tid, path, table, errors)
		if c == "firing_position" and params.has("coherency_m") and params.has("extra_m"):
			errors.append("%s: '%s' (firing_position) sets both coherency_m and extra_m; use one" % [tid, path])
		if c == "keep_distance" and params.has("min_m") and params.has("max_m") \
				and to_fixed(params["min_m"]) > to_fixed(params["max_m"]):
			errors.append("%s: '%s' (keep_distance) min_m is above max_m" % [tid, path])


static func _check_object(values: Dictionary, spec: Dictionary, tid: String, path: String, table: TemplateTable, errors: PackedStringArray) -> void:
	for key: Variant in values:
		if not spec.has(key):
			errors.append("%s: unknown field '%s'" % [tid, _join(path, str(key))])
	for field: String in spec:
		var fs: Dictionary = spec[field]
		var p := _join(path, field)
		if not values.has(field):
			if fs.get("required", false):
				errors.append("%s: missing required field '%s'" % [tid, p])
			continue
		_check_value(values[field], fs, tid, p, table, errors)


static func _check_value(v: Variant, fs: Dictionary, tid: String, path: String, table: TemplateTable, errors: PackedStringArray) -> void:
	var t: String = fs["type"]
	if t.begins_with("list:"):
		if typeof(v) != TYPE_ARRAY:
			errors.append("%s: '%s' must be a list" % [tid, path])
			return
		var inner := fs.duplicate()
		inner["type"] = t.substr(5)
		for i in (v as Array).size():
			_check_value(v[i], inner, tid, "%s/%d" % [path, i], table, errors)
		return
	if t.begins_with("map:"):
		if typeof(v) != TYPE_DICTIONARY:
			errors.append("%s: '%s' must be an object" % [tid, path])
			return
		var inner := fs.duplicate()
		inner["type"] = t.substr(4)
		inner.erase("keys")
		for key: Variant in v:
			var allowed := keys_of(fs)
			if fs.has("keys") and not allowed.has(key):
				errors.append("%s: '%s' has unknown key '%s' (allowed: %s)" % [tid, path, key, allowed])
			_check_value(v[key], inner, tid, _join(path, str(key)), table, errors)
		return
	if t.begins_with("obj:"):
		if typeof(v) != TYPE_DICTIONARY:
			errors.append("%s: '%s' must be an object" % [tid, path])
			return
		_check_object(v, OBJECTS[t.substr(4)], tid, path, table, errors)
		return
	if t.begins_with("ref:"):
		var want := t.substr(4)
		if typeof(v) != TYPE_STRING or not table.has(v) or table.kind_of(v) != want:
			errors.append("%s: '%s' must reference a %s template (got %s)" % [tid, path, want, v])
		return
	match t:
		"int":
			if typeof(v) != TYPE_INT:
				errors.append("%s: '%s' must be an integer" % [tid, path])
				return
			if fs.has("min") and int(v) < int(fs["min"]):
				errors.append("%s: '%s' below minimum %d" % [tid, path, fs["min"]])
			if fs.has("max") and int(v) > int(fs["max"]):
				errors.append("%s: '%s' above maximum %d" % [tid, path, fs["max"]])
		"fixed":
			var fv := 0
			if typeof(v) == TYPE_INT:
				fv = Fixed.from_int(v)
			elif typeof(v) == TYPE_STRING and Fixed.parse_decimal(v).ok:
				fv = Fixed.parse_decimal(v).value
			else:
				errors.append("%s: '%s' must be an integer or decimal string" % [tid, path])
				return
			if fs.has("min") and fv < Fixed.from_int(fs["min"]):
				errors.append("%s: '%s' below minimum %d" % [tid, path, fs["min"]])
			if fs.has("max") and fv > Fixed.from_int(fs["max"]):
				errors.append("%s: '%s' above maximum %d" % [tid, path, fs["max"]])
		"bool":
			if typeof(v) != TYPE_BOOL:
				errors.append("%s: '%s' must be true or false" % [tid, path])
		"string":
			if typeof(v) != TYPE_STRING:
				errors.append("%s: '%s' must be a string" % [tid, path])
			elif fs.has("enum") and not enum_of(fs).has(v):
				errors.append("%s: '%s' must be one of %s" % [tid, path, enum_of(fs)])
		"dict":
			if typeof(v) != TYPE_DICTIONARY:
				errors.append("%s: '%s' must be an object" % [tid, path])
		_:
			errors.append("schema bug: unknown type '%s' at %s" % [t, path])


## Reads a "fixed" field (int or decimal string) as a raw fixed value.
static func to_fixed(v: Variant, default_value: int = 0) -> int:
	if v == null:
		return default_value
	if typeof(v) == TYPE_INT:
		return Fixed.from_int(v)
	var r := Fixed.parse_decimal(str(v))
	return r.value if r.ok else default_value


static func _join(path: String, key: String) -> String:
	return key if path.is_empty() else path + "/" + key
