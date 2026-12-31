class_name ArenaSchema
extends RefCounted
## Field schemas for Creature Arena: creatures and their moves, archetypes,
## judgement, handler AI and traits, battle formats, team sheets, element
## charts and reactions, and weather. Merged into DataSchema.KINDS / OBJECTS;
## the checker stays in DataSchema. docs/design/arena.


## Object shapes (`obj:<name>`) for this domain.
const OBJECTS: Dictionary = {
	## A creature's SIMPL grades (sw-l1su.58, arena 06): 1 (poor) to 5
	## (superb) per pool. The arena's `judgement` table turns each grade into
	## the pool's parameters; Legend comes from the creature's archetype.
	"creature_simpl": {
		"stamina": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"instinct": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"morale": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
		"prowess": {"type": "int", "required": true, "min": 1, "max": 5, "stat": false},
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
		"recall_s": {"type": "fixed", "unit": "s", "min": 0},
		"deploy_s": {"type": "fixed", "unit": "s", "min": 0},
		"landing_s": {"type": "fixed", "unit": "s", "min": 0},
		"landing_damage_pct": {"type": "int", "min": 0},
		## sw-l1su.69: flight time by landing distance, recovery by Instinct
		## and training (BattleSwitch.flight_ticks, recovery_ticks).
		"deploy_s_per_10m": {"type": "fixed", "unit": "s", "min": 0},
		"landing_instinct_pct": {"type": "int", "min": 0},
		"landing_training_pct": {"type": "int", "min": 0},
		"reaction": {"type": "bool"},
		"forced_timer_s": {"type": "int", "min": 1},
		"forced_default": {"type": "string", "enum": ["roster_order"]},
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
	## A turn length a match may pick (sw-iqz6.11): how many seconds
	## of battle pass between orders. The format's turn_s is the default.
	"format_turn_length": {
		"id": {"type": "string", "required": true},
		"name": {"type": "string", "required": true},
		"turn_s": {"type": "fixed", "unit": "s", "required": true, "min": 0},
	},
	"format_victory": {
		"turn_limit": {"type": "int", "required": true, "min": 1},
		## count_then_hp: creatures standing, then share of HP, then a draw (overview).
		"score": {"type": "string", "enum": ["count_then_hp", "value"]},
		"tie": {"type": "string", "enum": ["draw"]},
		"annihilation": {"type": "bool"},
		"forfeit": {"type": "bool"},
	},
	## One start point of one side's slot (1 = lead), on the format's map.
	"format_deploy_arc": {
		"radius_m": {"type": "fixed", "required": true, "min": 0},
		"per_command_m": {"type": "fixed", "min": 0},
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
}

## Field schemas per template kind for this domain.
const KINDS: Dictionary = {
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
		"color": {"type": "string", "look": true},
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
		"element": {"type": "string", "required": true, "enum": DataSchema.DYN_DAMAGE_TYPES},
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
		## Whether battles of this format have fog of war (GDD 02 §2.16); the
		## ruleset's `fog.enabled` where it says nothing.
		"fog": {"type": "bool"},
		"map": {"type": "ref:battle_map", "required": true},
		"turn_s": {"type": "fixed", "unit": "s", "required": true, "min": 0},
		## The turn lengths a match of this format may pick (sw-iqz6.11).
		"turn_lengths": {"type": "list:obj:format_turn_length"},
		"stands": {"type": "list:obj:format_stand", "required": true},
		## Where a side's creatures land (sw-l1su.68): a half-disc from the
		## midpoint of its own edge, radius_m plus per_command_m for each
		## command grade of its handler above 1.
		"deploy_arc": {"type": "obj:format_deploy_arc"},
		"clock": {"type": "obj:format_clock"},
		"victory": {"type": "obj:format_victory", "required": true},
		"orders_allowed": {"type": "list:string", "enum": DataSchema.BATTLE_ORDERS + DataSchema.INTENT_ORDERS},
		"handler_commands": {"type": "list:string", "enum": DataSchema.HANDLER_COMMANDS},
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
		"icon": {"type": "string", "look": true},
		"sprite": {"type": "obj:sprite_set", "look": true},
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
		## Overrides its unit's demolish_per_s (arena 05 R3.6, sw-l1su.25).
		"demolish_per_s": {"type": "int", "min": 0},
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
		"size_class": {"type": "string", "enum": DataSchema.SIZE_CLASSES},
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
		"prefers": {"type": "list:string", "enum": DataSchema.PREFERENCES},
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
		"behaviours": {"type": "map:ref:behaviour", "keys": DataSchema.BATTLE_ORDERS},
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
		"class": {"type": "string", "required": true, "enum": DataSchema.ARENA_CLASSES},
		"power": {"type": "int", "required": true, "min": 0},
		"accuracy_pm": {"type": "int", "required": true, "min": 0, "max": 1000},
		"contact": {"type": "bool"},
		"range_m": {"type": "fixed", "required": true, "min": 0},
		"points": {"type": "int", "required": true, "min": 1},
		"cooldown_turns": {"type": "int", "min": 0},
		"costs": {"type": "map:int", "keys": DataSchema.DYN_POOLS},
	},
	## The element chart (04 §3.3): one row per attacking element. Compiled by
	## _check_element_chart, which checks the element tags and the counts.
	"element_chart": {
		"rows": {"type": "list:obj:chart_row", "required": true},
	},
}
