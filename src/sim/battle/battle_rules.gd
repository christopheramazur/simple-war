class_name BattleRules
extends RefCounted
## Read-only battle data compiled once from flattened templates into flat
## integer arrays, so systems never touch Dictionaries or Strings on hot paths.
## All distances are fixed (Fixed.ONE per battlefield unit); all rates are per
## tick. GDD 03 §3.2-3.5.

const SYSTEMS: Array[String] = DataSchema.SIMPL
const BANDS: Array[String] = DataSchema.BANDS
const SHAPES: Array[String] = ["line", "column", "wedge", "blob"]
const ARCHETYPES: Array[String] = ["", "damage", "tank", "scout", "sapper", "support"]
const TARGETING: Array[String] = ["none", "self", "squad", "point"]

var errors: PackedStringArray = PackedStringArray()
## Stat registry (shared, derived from the schema) and compiled bundles.
var stats: StatRegistry
## Damage types are data: the tags flagged damage_type (O1Q10), in
## DataSchema.damage_types order. A weapon's or effect's type is an index here.
var damage_types: Array[String] = []
## Whether damage of each type counts toward the sapper legend (the tag's
## sapper_legend flag, sw-686e), parallel to damage_types.
var sapper_legend: Array[bool] = []
## Stat id of each type's resistance, parallel to damage_types.
var resist_stats: Array[StringName] = []
var fx: EffectRules
## Arena switching (sw-l1su.10; arena 01 §2.6, §2.7, §2.11): the scenario's
## format `switch` block (`format`), or the 01 §2.11 defaults when a scenario
## names no format. Core battles never switch, so their values are unread.
var format_id: String = ""
var switch_per_turn: int = 1
var switch_lock_turns: int = 1
var switch_deploy_ticks: int = 30
var switch_landing_ticks: int = 20
var switch_landing_pct: int = 125
## The landing delay from stats and training (sw-l1su.69): flight ticks per
## 10 m from the deploy arc's centre to the landing point, and the percent the
## recovery (landing_ticks) grows per Instinct grade and per training grade
## below 3 (shrinks above). Mid-turn re-tasking (ArenaRetask) is on with
## `retask`.
var switch_deploy_per_10m: int = 0
var switch_landing_instinct_pct: int = 0
var switch_landing_training_pct: int = 0
var switch_retask: bool = false
## The forced-switch timer (arena 01 §2.8 rule 5): the Planning cap for a side
## with a faint-emptied slot. The format's forced_timer_s.
var forced_ms: int = 30000
## The format's sides (sw-l1su.11; 01 §2.2, §2.3): how many creatures stand on
## the field, how many enter, whether the preview lets a handler pick, the
## preview timer and the side-1 stands ([x, y] fixed cell centres, by slot - 1;
## other sides take the half-turn). 0 / empty with no format.
var format_brought: int = 0
var format_roster: int = 0
var format_active: int = 0
var preview_pick: bool = false
var preview_ms: int = 60000
var stands: Array[PackedInt64Array] = []
## The deploy arc (sw-l1su.68): a side's creatures land inside a half-disc
## from the midpoint of its own edge, radius deploy_arc_m plus
## deploy_arc_per_m for each command grade above 1 (fixed metres; 0: no arc).
var deploy_arc_m: int = 0
var deploy_arc_per_m: int = 0
## Whether handlers watch the whole field (the format's handlers_see_field,
## sw-l1su.95.1): intent orders (BattleIntents) then aim at any foe on the
## field, not only the ones their side sees.
var handlers_see_field: bool = false
## Team sheets (01 §3.2): player -> PackedStringArray of creature IDs, in
## roster order. Empty for a battle without teams (no preview).
var teams: Dictionary = {}
## Loadouts from the team sheets (sw-l1su.47): player -> Array of
## PackedStringArray per roster place (empty: the creature's default).
var team_loadouts: Dictionary = {}
## The team sheets compile() was given (from outside the scenario).
var _team_sheets: Array = []
## Creature squads (ArenaCreatures): squad template index -> {"id", "element",
## "value", "moves" (PackedStringArray), "strike" (its first damaging move,
## named on the team preview, "" none), "fire_moves" (the moves it fires,
## ArenaMoveFire)}; and move ID -> {"name", "element", "class"}, plus a move
## template's battle values (ArenaMoveFire.compile_move).
var creature_of: Dictionary = {}
var move_info: Dictionary = {}
## The element chart (ArenaFormula.compile_chart): attacker -> defender -> permille.
var arena_chart: Dictionary = {}
## The matchup step (sw-l1su.17, arena 04 §2.5 step 6): stat id of each
## type's element matchup (defense.element_pct.<type>), parallel to
## damage_types; and each creature's unit template index -> PackedInt64Array
## of its base matchup percent per damage type (the chart product over its
## types, 100 for a type the chart does not name). Only creatures are listed,
## so no core hit takes the step.
var element_stats: Array[StringName] = []
var ut_matchup: Dictionary = {}
## The battle field (ArenaField; sw-l1su.23, .24, .29): weather templates
## (their bundle index and default turns), the scenario's weather plan (start
## index or -1, its turns, schedule of [index (-1 clear), turns]), each
## feature's standing bundle (-1 none) and the element reactions in ID order.
var weather_ids: PackedStringArray = PackedStringArray()
var weather_bundle: PackedInt64Array = PackedInt64Array()
var weather_turns: PackedInt64Array = PackedInt64Array()
var weather_start: int = -1
var weather_start_turns: int = 1
var weather_schedule: Array = []
var f_bundle: PackedInt64Array = PackedInt64Array()
var f_bundles_any: bool = false
var reactions: Array = []

static var _registries: Dictionary = {}  # damage types joined -> StatRegistry
var scenario_id: String
var data_hash: String

# --- ruleset ---
var tps: int = 10
var band_floor_pct: PackedInt64Array = PackedInt64Array([0, 15, 40, 65, 90])
var morale_interval: int = 10
## Morale generated per interval, fixed points.
var morale_gen: int = 0
var morale_leech_pct: int = 10
var sinks: Dictionary = {}
var floats: Dictionary = {}
## DamagePipeline.preview of an unmodified unit, by (damage << 24 | type << 16
## | defence profile). A pure function of these rules; filled lazily.
var preview_memo: Dictionary = {}
## Targeting policy, an index in DataSchema.FIRE_POLICIES (ruleset
## fire.policy, default nearest). A squad's fire_policy column overrides it.
var fire_policy: int = 0
## Ruleset defaults of the squad fire stats (fire.discipline_pct,
## fire.coordination_pct; sw-pd2l.5), whole percent.
var fire_discipline_pct: int = 58
## Simulated projectiles (fire.resolution "projectile", sw-l1su.65) and the
## body size accuracy is calibrated against (fixed m).
var fire_projectiles: bool = false
var fire_reference_body: int = 0
var fire_coordination_pct: int = 90
## Shots meet (sw-l1su.80) and the sidestep (sw-l1su.81; react ticks < 0: no
## sidestep in this battle).
var shots_meet: bool = false
## Which body a shot hits first: the old order, by centre (fire.hit_order).
var hit_by_centre: bool = false
var step_react_ticks: int = -1
var step_instinct_pct: int = 0
var step_training_pct: int = 0
var step_stamina: int = 0
var step_cooldown_ticks: int = 0
var step_margin: int = 0
var step_max_speed: int = 0
## Conditional orders (sw-l1su.83; empty: none): trigger slots by training
## grade 1-5 and noticing delay in ticks by Instinct grade 1-5.
var trigger_slots: PackedInt64Array = PackedInt64Array()
var trigger_delay: PackedInt64Array = PackedInt64Array()
## Altitude (sw-l1su.85; alt_on false: none): movement profiles that may
## stay aloft and the Stamina a second it costs (fixed).
var alt_on: bool = false
var alt_stamina: int = 0
## Lead error by Instinct grade, percent (sw-l1su.62; empty: none).
var lead_error_pct: PackedInt64Array = PackedInt64Array()
## Melee space (sw-l1su.20; reach < 0: none in this battle): reach (fixed),
## lock speed percent and release ticks, push resist percent per size class
## (index in DataSchema.SIZE_CLASSES).
var melee_reach: int = -1
var lock_speed_pct: int = 100
var lock_release_ticks: int = 0

## Round MF1 switches (GDD 02 §2.16; Mf1Switches): indices in its
## MOVEMENT_MODELS and AIM_MODELS, and flags. The defaults are the rules
## from before the round.
var movement_model: int = 0
## The momentum model's numbers (MotionRules), null under the anchor model.
var motion: MotionRules = null
var aim_model: int = 0
## Persistent aim's numbers (AimRules), null under the fixed pattern; and its
## skills by pool levels (Aim.skills), a pure function filled lazily.
var aim: AimRules = null
## Simple aim, in place of its moving error (AimOffsets; null: another model).
var offsets: AimOffsets = null
var aim_memo: Dictionary = {}
## What bodies do when they meet (BodyRules); its push_resist also cuts the
## melee push. The rest is only set while bodies_block is.
var bodies: BodyRules = null
var bodies_block: bool = false
## The fog of war's numbers (FogRules), null where every player sees the whole
## field.
var fog: FogRules = null
var friendly_fire: bool = false
var lane_discipline: bool = false
## The numbers of lane discipline, null without it, and its skills by pool
## levels (a memo of this copy's own).
var lanes: LaneRules = null
var lane_memo: Dictionary = {}
## The numbers of lanes inside a squad, null without them.
var squad_lanes: SquadLaneRules = null
var coordination: bool = false

# --- features / terrain ---
var feature_ids: PackedStringArray = PackedStringArray()
## Per feature: how much one cell of it adds to a sight line's blocking count
## (0 none, 1 a blocker, LOS_DEPTH + 1 opaque: blocks alone).
var f_blocks_los: PackedByteArray = PackedByteArray()
var f_cover_evasion: PackedInt64Array = PackedInt64Array()
var f_concealment: PackedInt64Array = PackedInt64Array()
## Runtime terrain (sw-l1su.25, ArenaTerrain): hit points of a placed obstacle
## (0 = unbreakable), 1 if one hp pool covers the whole placement, the feature
## it becomes when broken or expired (-1 = it clears), and its lifetime in
## turns when placed by breaking (0 = until removed).
var f_hp: PackedInt64Array = PackedInt64Array()
var f_hp_shared: PackedByteArray = PackedByteArray()
var f_breaks_to: PackedInt64Array = PackedInt64Array()
var f_life_turns: PackedInt64Array = PackedInt64Array()
## Cost percent for movement profiles that do not list the feature (-1 =
## unset: 100, or 0 when impassable).
var f_cost_pct: PackedInt64Array = PackedInt64Array()
var width: int = 0
var height: int = 0
## Raised ground (Creature Arena 05 §2.7, sw-l1su.30; Elevation). The
## ruleset's height.elevation switch (off in core) and its numbers; elev is
## the level per cell (width * height bytes), empty with the switch off.
## Static: compiled from the map, never changed by the battle.
var elevation: bool = false
var elev: PackedByteArray = PackedByteArray()
var el_max: int = 0
var el_level_cm: int = 200
var el_eye_cm: int = 150
var el_levels_max: int = 3
var el_range_per_level: int = 2 * Fixed.ONE
var el_range_cap: int = 2
var el_uphill_pct: int = 15
var el_uphill_floor: int = 60
var el_fall_per_level: int = 3
var el_fall_cap: int = 12
var el_sight_per_level: int = Fixed.ONE
var el_sight_cap: int = 2
var el_fall_dtype_name: String = "crush"
var el_fall_dtype: int = 0
## Feature index per 1x1 cell, row-major.
var terrain: PackedByteArray = PackedByteArray()
## sw-l1su.5: set when a BattleState holds these rules (or a copy of them), so
## a battle must not write terrain in place: it writes terrain_copy() instead.
## Only BattleState's runtime terrain overlay writes terrain; compiled maps
## and tests that paint terrain directly are unaffected.
var terrain_shared: bool = false
## True once a battle has changed this terrain: its navigation data is then
## not worth saving (BattleNav).
var terrain_changed: bool = false
## Per cell: 0 = no facing, else 1 + index in DataSchema.FACINGS (O1Q11).
var facing: PackedByteArray = PackedByteArray()

# --- movement profiles ---
## Walk / run speeds in metres per second (fixed): the bases of the
## movement.walk / movement.run stats. MovementSystem converts per tick
## after modifiers, so effects are written in m/s like the data.
var mv_walk_s: PackedInt64Array = PackedInt64Array()
var mv_run_s: PackedInt64Array = PackedInt64Array()
var mv_accel: PackedInt64Array = PackedInt64Array()
var mv_turn: PackedInt64Array = PackedInt64Array()
## [profile * feature_count + feature] -> cost percent (100 = normal, 0 = impassable).
var mv_cost: PackedInt64Array = PackedInt64Array()
## 1 where the profile may stay aloft; its cruising height (0: on the ground);
## speed lost per level uphill, percent; 1 where a drop hurts it; its weight
## band (-1: the unit's size).
var mv_can_fly: PackedByteArray = PackedByteArray()
var mv_cruise: PackedInt64Array = PackedInt64Array()
var mv_uphill: PackedInt64Array = PackedInt64Array()
var mv_falls: PackedByteArray = PackedByteArray()
var mv_band: PackedInt64Array = PackedInt64Array()

# --- routing (BattleRoute, Rules Spec 2.14) ---
var f_impassable: PackedByteArray = PackedByteArray()
## Route classes: cost per feature for a squad as a whole (what its slowest
## member pays; 0 if any member can't enter). Squad templates share a class
## when their costs match.
var rt_cost: Array[PackedInt32Array] = []
var sq_route_class: PackedInt64Array = PackedInt64Array()
## Fixed. How far an attack target may move before the route is planned again.
var route_replan: int = 8 * Fixed.ONE
## Fixed. How far past its point an engaged attack-move may close (U1Q29).
var chase_leash: int = 15 * Fixed.ONE
## Separation radius by size class, fixed metres (ruleset separation_m,
## U1Q10, GDD 02 §2.14 Separation and coherency). A class separation_m does
## not set takes a quarter of its body size.
var separation: Dictionary = {}
## Body size by size class, fixed metres (ruleset body_m, sw-txnj.20): how big
## a unit is drawn. Presentation reads it per unit (ut_body); it never sizes a
## unit by its neighbours.
var body: Dictionary = {}
## Units of one squad are pushed apart too (ruleset same_squad_separation,
## sw-txnj.20; on by default, owner 2026-11-28).
var same_squad_separation: bool = true
## Separation hash cell, fixed metres: 2 m, or the widest crowding distance
## a template needs (Separation.CROWD_PCT of its radius) if that is more, so
## the 3 x 3 stencil finds every pair.
var sep_cell: int = 2 * Fixed.ONE
## Ticks. How recent a volley must be for the "under fire" relation (U1 Q6;
## default one second). Read models only: no system reads it.
var recent_fire_ticks: int = 10
## Ticks in a beat of a tenth of a second (Timing.BEATS_PER_S): work spread
## over time keeps the same pace a second at every tick rate.
var beat_ticks: int = 1
## Plans and caches routes for this battlefield. Not state: see BattleRoute.
## The only mutable part of the rules: concurrent forecasts must not share
## its writes, so they plan into a private copy (forecast_copy).
var routes: BattleRoute = BattleRoute.new()

# --- defense profiles ---
var df_evasion: PackedInt64Array = PackedInt64Array()
var df_block_chance: PackedInt64Array = PackedInt64Array()
var df_block_amount: PackedInt64Array = PackedInt64Array()
var df_flat: PackedInt64Array = PackedInt64Array()
var df_percent: PackedInt64Array = PackedInt64Array()
## [profile * damage_types.size() + type]
var df_resist: PackedInt64Array = PackedInt64Array()
var df_floor: PackedInt64Array = PackedInt64Array()
var df_absorb_flat: PackedInt64Array = PackedInt64Array()
var df_absorb_pct: PackedInt64Array = PackedInt64Array()

# --- weapons and fire modes ---
var wp_range: PackedInt64Array = PackedInt64Array()
## How far past its range a direct shot that misses flies on.
var wp_overfly: PackedInt64Array = PackedInt64Array()
## How wide its shots are (fixed m; only friendly fire asks), and a shot with no
## weapon.
var wp_round: PackedInt64Array = PackedInt64Array()
var round_size: int = 0
var wp_min_range: PackedInt64Array = PackedInt64Array()
var wp_type: PackedInt64Array = PackedInt64Array()
var wp_magazine: PackedInt64Array = PackedInt64Array()
## Weapon geometry (Muzzle): where a shot leaves, forward and right of the
## weapon's mount (fixed m), and how far the weapon swings (binary angle).
var wp_muzzle_fwd: PackedInt64Array = PackedInt64Array()
var wp_muzzle_side: PackedInt64Array = PackedInt64Array()
var wp_arc: PackedInt64Array = PackedInt64Array()
## Whether any weapon or mount covers less than all round.
var has_arcs: bool = false
var wp_reload: PackedInt64Array = PackedInt64Array()
## First mode index for weapon w is wp_mode_start[w], count wp_mode_count[w].
var wp_mode_start: PackedInt64Array = PackedInt64Array()
var wp_mode_count: PackedInt64Array = PackedInt64Array()
var md_name: PackedStringArray = PackedStringArray()
var md_shots: PackedInt64Array = PackedInt64Array()
var md_cooldown: PackedInt64Array = PackedInt64Array()
var md_accuracy: PackedInt64Array = PackedInt64Array()
var md_damage: PackedInt64Array = PackedInt64Array()
var md_moving: PackedByteArray = PackedByteArray()
var md_aoe: PackedInt64Array = PackedInt64Array()
## 1 = indirect fire: no unit line of sight needed (spotting suffices).
var md_indirect: PackedByteArray = PackedByteArray()
var md_crit_every: PackedInt64Array = PackedInt64Array()
var md_crit_bonus: PackedInt64Array = PackedInt64Array()
## Projectile modes (sw-l1su.65): flight speed (fixed m/s, 0 instant), lobbed
## 0/1, and the spread: sigma of the landing point per metre of range (fixed).
var md_speed: PackedInt64Array = PackedInt64Array()
var md_lobbed: PackedByteArray = PackedByteArray()
var md_spread: PackedInt64Array = PackedInt64Array()
## Shots that meet (sw-l1su.80): a mode's weight and whether it meets at all.
var md_weight: PackedInt64Array = PackedInt64Array()
var md_meets: PackedByteArray = PackedByteArray()

# --- pool registry (sw-l1su.3, arena 02 G-4, G-5) ---
## The registry's first five pools are the SIMPL pools (BattleSquads columns,
## per-template parameters in sq_pool_*). Later entries are "pool" templates,
## sorted by id (DataSchema.pool_names), stored in BattleState.pool_store.
const SIMPL_POOLS: int = 5
const SCOPE_SQUAD: int = 0
const SCOPE_HANDLER: int = 1
var pool_ids: Array[String] = []
var pool_names: PackedStringArray = PackedStringArray()
var pool_scope: PackedByteArray = PackedByteArray()
## 1 = this battle stores the pool (its ruleset lists it; SIMPL always).
var pool_kept: PackedByteArray = PackedByteArray()
## Registry pools only (0 for SIMPL), fixed points: capacity, start, gain at
## the start of each planning turn from pool_from_turn on.
var pool_cap: PackedInt64Array = PackedInt64Array()
var pool_start: PackedInt64Array = PackedInt64Array()
var pool_regen: PackedInt64Array = PackedInt64Array()
var pool_from_turn: PackedInt64Array = PackedInt64Array()
## Momentum (sw-l1su.41, 02 R-MO1, R-MO2): fixed points a squad pool gains
## per landed hit, and loses at the end of a turn without one.
var pool_gain_hit: PackedInt64Array = PackedInt64Array()
var pool_idle_loss: PackedInt64Array = PackedInt64Array()
## Stat ids an ability's cost and upkeep in each pool are read through.
var pool_cost_stat: Array[StringName] = []
var pool_upkeep_stat: Array[StringName] = []
## Kept registry pools (index >= SIMPL_POOLS) by scope.
var pools_squad: PackedInt64Array = PackedInt64Array()
var pools_handler: PackedInt64Array = PackedInt64Array()

# --- abilities (E2Q10, E3Q6, E3Q7) ---
var ab_ids: PackedStringArray = PackedStringArray()
var ab_names: PackedStringArray = PackedStringArray()
## EffectRules index of the ability's bundle (its active or readied state).
var ab_bundle: PackedInt64Array = PackedInt64Array()
## Per ability, one entry per registry pool (pool_ids), fixed: cost on use, upkeep per
## second. Activation numbers are bases for the ability.activation.* stats;
## Abilities reads them through Stats.
var ab_costs: Array[PackedInt64Array] = []
var ab_upkeep: Array[PackedInt64Array] = []
var ab_auto_off_band: PackedInt64Array = PackedInt64Array()
var ab_toggle: PackedByteArray = PackedByteArray()
var ab_reaction: PackedByteArray = PackedByteArray()
## Toggles that sink nothing start on (R7Q4).
var ab_default_on: PackedByteArray = PackedByteArray()
var ab_cooldown_s: PackedInt64Array = PackedInt64Array()   ## fixed seconds
var ab_charges: PackedInt64Array = PackedInt64Array()      ## -1 = unlimited
var ab_ready_s: PackedInt64Array = PackedInt64Array()      ## fixed seconds, 0 = acts at once
var ab_ready_prowess: PackedInt64Array = PackedInt64Array()  ## Vacuum per second while readying, fixed
var ab_ready_pool: PackedInt64Array = PackedInt64Array()     ## the pool readying sinks (default Prowess)
var ab_lose_on: Array[PackedStringArray] = []
var ab_range: PackedInt64Array = PackedInt64Array()        ## fixed, -1 = unlimited
var ab_targeting: PackedInt64Array = PackedInt64Array()    ## TARGETING index
var ab_radius: PackedInt64Array = PackedInt64Array()       ## point burst radius, fixed
var ab_affects: PackedStringArray = PackedStringArray()    ## point burst sides: all / allies / enemies
## Burst shapes (sw-l1su.50): index in BURST_SHAPES; line length and width,
## cone arc_cos2 (thousandths) and ring inner radius (fixed).
const BURST_SHAPES: Array[String] = ["circle", "line", "cone", "ring"]
var ab_shape: PackedByteArray = PackedByteArray()
var ab_length: PackedInt64Array = PackedInt64Array()
var ab_width: PackedInt64Array = PackedInt64Array()
var ab_cos2: PackedInt64Array = PackedInt64Array()
var ab_inner: PackedInt64Array = PackedInt64Array()
## sw-l1su.28: the tag the user must hold ("" none), whether using the
## ability ends those bundles, and whether its burst reaches hidden squads.
var ab_requires_tag: Array[String] = []
var ab_consumes_tag: PackedByteArray = PackedByteArray()
var ab_reveals: PackedByteArray = PackedByteArray()
## Delivery (sw-l1su.81): flight speed (fixed m per s, 0 instant), lobbed 0/1,
## spread sigma per metre (fixed), weight and meets (sw-l1su.80).
var ab_speed: PackedInt64Array = PackedInt64Array()
var ab_lobbed: PackedByteArray = PackedByteArray()
var ab_spread: PackedInt64Array = PackedInt64Array()
var ab_weight: PackedInt64Array = PackedInt64Array()
var ab_meets: PackedByteArray = PackedByteArray()
## True when some ability is lost on damage or casualties (HealthSystem
## only reports to Abilities then).
var ab_lost_on_hits: bool = false

# --- unit templates ---
var unit_ids: PackedStringArray = PackedStringArray()
var ut_names: PackedStringArray = PackedStringArray()
var ut_hp: PackedInt64Array = PackedInt64Array()
var ut_defense: PackedInt64Array = PackedInt64Array()
var ut_movement: PackedInt64Array = PackedInt64Array()
var ut_weapon: PackedInt64Array = PackedInt64Array()
## Template ID -> index, for gear that overrides a unit's (War Chest items).
var weapon_index: Dictionary = {}
var defense_index: Dictionary = {}
var ut_proficiency: PackedInt64Array = PackedInt64Array()
## Where the unit carries its weapon (Muzzle): forward and right of its point
## (fixed m), which way it looks at rest and how far it may swing (binary angle).
var ut_mount_fwd: PackedInt64Array = PackedInt64Array()
var ut_mount_side: PackedInt64Array = PackedInt64Array()
var ut_mount_face: PackedInt64Array = PackedInt64Array()
var ut_mount_arc: PackedInt64Array = PackedInt64Array()
var ut_leader: PackedByteArray = PackedByteArray()
## Damage a second to one breakable terrain cell within 1 m (arena 05 R3.6).
var ut_demolish: PackedInt64Array = PackedInt64Array()
## Separation radius per unit template, fixed metres (its size_class).
var ut_sep: PackedInt64Array = PackedInt64Array()
## Body size per unit template, fixed metres (its size_class; body_m).
var ut_body: PackedInt64Array = PackedInt64Array()
## The ground a unit occupies and the shape a shot hits (Footprint): a shape and
## a size (fixed m) per unit template. Without the momentum model nothing
## occupies ground, and a shot hits the circle ut_body draws.
var ut_foot: PackedInt64Array = PackedInt64Array()
## The body of a unit that is more than one solid part, else null (BodyPlan);
## has_plans: whether any is.
var ut_plan: Array[BodyPlan] = []
var has_plans: bool = false
var ut_foot_shape: PackedInt64Array = PackedInt64Array()
var ut_hit: PackedInt64Array = PackedInt64Array()
var ut_hit_shape: PackedInt64Array = PackedInt64Array()
## Size class per unit template (index in DataSchema.SIZE_CLASSES).
var ut_size: PackedInt64Array = PackedInt64Array()
## Weight band (BodyRules): an index in DataSchema.SIZE_CLASSES too.
var ut_band: PackedInt64Array = PackedInt64Array()
## Movement profile ID per unit template (Altitude.can_fly).
var ut_movement_id: PackedStringArray = PackedStringArray()

# --- squad templates ---
var squad_ids: PackedStringArray = PackedStringArray()
var sq_names: PackedStringArray = PackedStringArray()
var sq_value: PackedInt64Array = PackedInt64Array()
var sq_cr: PackedInt64Array = PackedInt64Array()
var sq_sight: PackedInt64Array = PackedInt64Array()
var sq_shape: PackedInt64Array = PackedInt64Array()
var sq_spacing: PackedInt64Array = PackedInt64Array()
## Coherency radius per squad template, fixed metres (sw-txnj.4): explicit
## `formation.coherency`, else the formation's half-width + 4 m.
var sq_coherency: PackedInt64Array = PackedInt64Array()
## Squad footprint per squad template, fixed metres (sw-txnj.13): the
## formation's width (twice its half-width), at least one spacing. Friendly
## squads ordered to one point are spread one footprint apart.
var sq_footprint: PackedInt64Array = PackedInt64Array()
## The largest footprint among the squad's members (momentum model).
var sq_foot: PackedInt64Array = PackedInt64Array()
## Height band all its members fly in all the time (Altitude).
var sq_cruise: PackedByteArray = PackedByteArray()
## Heaviest weight band among a squad's members (BodyRules).
var sq_band: PackedInt64Array = PackedInt64Array()
var sq_archetype: PackedInt64Array = PackedInt64Array()
## Squad behaviours (GDD 02 §2.15, sw-txnj.9), compiled per squad template x
## battle order: index bh_at(template, order), order = BattleSquads.Order
## (DataSchema.BATTLE_ORDERS). A template's `behaviours` map names one per
## order; unset orders, and components a behaviour leaves out, take the
## default, which is the built closing-to-fire behaviour (sw-txnj.5): the
## formation's coherency, a 5 m stand-off past a minimum range, re-evaluation
## every 5 ticks, 1 s hysteresis, the ruleset's chase leash under Attack-move
## only, moving fire allowed, units standing while they fire. Read by
## MovementSystem, FiringPositions and CombatSystem for the squad's current
## order (sw-txnj.10); bh_separate is read by Separation (§2.14, sw-txnj.17).
const BH_ORDERS: int = 6
const BH_STAND_OFF: int = 5 * Fixed.ONE
const BH_CADENCE: int = 5  ## beats: half a second
const BH_HYSTERESIS_S: int = 1
## Behaviour template ID per entry, "" = the default.
var bh_ids: PackedStringArray = PackedStringArray()
## Coherency radius for firing positions, fixed metres.
var bh_coherency: PackedInt64Array = PackedInt64Array()
## Stand-off kept beyond a weapon's minimum range, fixed metres.
var bh_stand_off: PackedInt64Array = PackedInt64Array()
## Firing-position re-evaluation interval, ticks.
var bh_cadence: PackedInt64Array = PackedInt64Array()
## How long a unit lacks a position before a stopped anchor moves, ticks.
var bh_hysteresis: PackedInt64Array = PackedInt64Array()
## keep_distance band to the engaged squad, fixed metres; -1 = unbounded.
var bh_keep_min: PackedInt64Array = PackedInt64Array()
var bh_keep_max: PackedInt64Array = PackedInt64Array()
## Chase leash past the order point, fixed metres; -1 = none.
var bh_leash: PackedInt64Array = PackedInt64Array()
## 1 = moving fire modes may fire under this order.
var bh_fire_on_move: PackedByteArray = PackedByteArray()
## 1 = units with a shot stand while they fire / the squad stands while a
## unit reloads.
var bh_stand_firing: PackedByteArray = PackedByteArray()
var bh_stand_reloading: PackedByteArray = PackedByteArray()
## Separation radius, fixed metres; -1 = the size-class default (§2.14).
var bh_separate: PackedInt64Array = PackedInt64Array()
## Member unit template indices, expanded (one entry per model), leader first.
var sq_members: Array[PackedInt64Array] = []
## Per slot, which way it looks from the squad's facing (binary angle).
var sq_looks: Array[PackedInt64Array] = []
## Innate bundles (EffectRules indices) applied at spawn, per template.
var sq_bundles: Array[PackedInt64Array] = []
var ut_bundles: Array[PackedInt64Array] = []
var sq_keywords: Array[PackedStringArray] = []
## Ability indices per squad template, in template order.
var sq_abilities: Array[PackedInt64Array] = []
## Squad template -> ability indices it knows but spawns only when a loadout
## names them (a creature's `learnable`, sw-l1su.99); absent for most.
var sq_learn_only: Dictionary = {}
## Bases for the concealment and detection stats (R7Q4), fixed.
var sq_concealment: PackedInt64Array = PackedInt64Array()
var sq_detection: PackedInt64Array = PackedInt64Array()
## Forward deployment reach per squad template (squad deploy_forward_m,
## sw-2080.3), fixed metres: how far its placement area reaches past its
## side's area toward the side's facing.
var sq_deploy_forward: PackedInt64Array = PackedInt64Array()
## Fire discipline per squad template (prowess policy, sw-pd2l.5): the bases
## of squad.fire.discipline_pct and squad.fire.coordination_pct (fixed
## percent), and datalink (1: coordination ignores Prowess efficacy).
var sq_fire_discipline: PackedInt64Array = PackedInt64Array()
var sq_fire_coordination: PackedInt64Array = PackedInt64Array()
var sq_fire_datalink: PackedByteArray = PackedByteArray()
## Pool parameters per squad template, [squad * 5 + system], fixed points.
var sq_pool_cap: PackedInt64Array = PackedInt64Array()
var sq_pool_start: PackedInt64Array = PackedInt64Array()
var sq_pool_neutral: PackedInt64Array = PackedInt64Array()
var sq_pool_drift: PackedInt64Array = PackedInt64Array()

# --- scenario ---
var ticks_per_turn: int = 100
## Scenario `deployment`: true = open (a deployment step in turn-1 Planning,
## BattleDeploy), false = fixed (squads start at their automatic places).
var deployment_open: bool = true
## Ruleset flank_reserve_turn (sw-2080.3): the battle turn from which a side's
## reinforcements may arrive in its flank strip; 0: never.
var flank_reserve_turn: int = 0
var zone_ids: PackedStringArray = PackedStringArray()
var zn_names: PackedStringArray = PackedStringArray()
var zn_x: PackedInt64Array = PackedInt64Array()
var zn_y: PackedInt64Array = PackedInt64Array()
var zn_radius: PackedInt64Array = PackedInt64Array()
var zn_decay: PackedInt64Array = PackedInt64Array()
var zn_threshold: PackedInt64Array = PackedInt64Array()
var zn_buffer: PackedInt64Array = PackedInt64Array()
var zn_vp: PackedInt64Array = PackedInt64Array()
## 1 = the zone starts locked (no influence, no score) until a trigger opens it.
var zn_locked: PackedByteArray = PackedByteArray()
## Scripted triggers (TriggerRules, battle context).
var triggers: TriggerRules
## Per side: {player, deploy: [x, y, w, h] fixed, facing, squads: PackedInt64Array,
## placed: [{squad (template index), x, y (fixed), facing, locked}]} (sw-tdz).
var sides: Array[Dictionary] = []
var turn_limit: int = 10
var primary_influence: bool = true
## The turn limit is scored count_then_hp (sw-l1su.14, arena 01 §2.9): set by
## a scenario's victory.primary or its format's victory.score.
var primary_count_hp: bool = false
var score_target: int = 0
var annihilation: bool = true
var withdrawal: bool = true
var loser_hook: String = "scatter"


## `team_sheets` (sw-l1su.47; arena 01 §3.2): team sheets from outside the
## scenario, [{"player", "team": [creature IDs], "loadouts"?: [[ability IDs]
## per roster place, [] for its default]}], as a player's saved teams. Each
## replaces its side's squads and any team the scenario names for that side;
## the scenario's own teams stand for the other sides.
static func compile(t: TemplateTable, scenario: String, hash_hex: String = "", team_sheets: Array = []) -> BattleRules:
	var r := BattleRules.new()
	r.scenario_id = scenario
	r.data_hash = hash_hex
	r._team_sheets = team_sheets
	r._compile(t, scenario)
	return r


## True for a player whose side faces 180°. Its own frame is the map turned
## half round: a tie broken by position counts from the other corner there, so
## it is the mirror image of its rival's choice (GDD 02 §2.4, Fair sides).
func turned(player: int) -> bool:
	for side: Dictionary in sides:
		if int(side["player"]) == player:
			return int(side["facing"]) == Fixed.ANGLE_HALF
	return false


func is_valid() -> bool:
	return errors.is_empty()


## A copy for scratch runs (IntentForecast): shares all compiled data, which
## is read-only, but plans routes into its own cache. The route cache is the
## only mutable part of the rules, and two forecasts running at once (a job
## on a worker thread, a run on the caller's) must never share its writes
## (sw-ll4.26.2).
func forecast_copy() -> BattleRules:
	# The line-of-sight field is shared read-only: build it here, on the
	# caller's thread, never lazily from two threads at once.
	los_ready()
	var c := BattleRules.new()
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			c.set(p.name, get(p.name))
	c.routes = routes.bare_copy()
	c.los_cache = PackedInt64Array()
	c.preview_memo = {}
	c.aim_memo = {}
	c.lane_memo = {}
	c.los_ready()
	return c


## A copy that owns its terrain and derived terrain caches (sw-l1su.5): a
## battle that changes its terrain at runtime writes the copy, so no other
## state sharing the original rules sees the change. Routes and line of sight
## start empty and rebuild on first use.
func terrain_copy() -> BattleRules:
	var c := BattleRules.new()
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			c.set(p.name, get(p.name))
	# Explicit duplicate: a copied packed array can share its buffer with the
	# original, and an indexed write through the copy would reach both.
	c.terrain = terrain.duplicate()
	c.routes = BattleRoute.new()
	c.los_dist = PackedByteArray()
	c.los_cache = PackedInt64Array()
	c.preview_memo = {}
	c.aim_memo = {}
	c.lane_memo = {}
	c.terrain_shared = false
	c.terrain_changed = true
	return c


## The cost percent of feature `fi` for a movement profile that does not list
## it (Rules Spec 2.14; a feature's cost_pct, sw-l1su.25).
func f_cost_default(fi: int) -> int:
	if f_cost_pct[fi] >= 0:
		return f_cost_pct[fi]
	return 0 if f_impassable[fi] == 1 else 100


func feature_count() -> int:
	return feature_ids.size()


func feature_at(x: int, y: int) -> int:
	var cx := clampi(Fixed.to_int_floor(x), 0, width - 1)
	var cy := clampi(Fixed.to_int_floor(y), 0, height - 1)
	return terrain[cy * width + cx]


## The facing painted on the cell under a point: 0 none, else 1 + its index
## in DataSchema.FACINGS (n, e, s, w). The rules don't read it yet.
func facing_at(x: int, y: int) -> int:
	var cx := clampi(Fixed.to_int_floor(x), 0, width - 1)
	var cy := clampi(Fixed.to_int_floor(y), 0, height - 1)
	return facing[cy * width + cx]


func band_of(value: int, capacity: int) -> int:
	return band_for(value, capacity, band_floor_pct)


## The band mapping as pure arithmetic on the same fixed-point values
## (sw-1jy.4): read-only queries outside the sim call this instead of
## recomputing pool math (GDD 02 §2.1, the displayed number is the used one).
static func band_for(value: int, capacity: int, floors: PackedInt64Array) -> int:
	var pct := Fixed.round_div(value * 100, capacity) if capacity > 0 else 0
	var band := 0
	for b in floors.size():
		if pct >= floors[b]:
			band = b
	return band


## The pool points `value` can lose before its band drops one step (sw-1jy.4,
## GDD 01 pillar 3, 02 §2.8): the distance to the next lower band crossing,
## in the sim's own fixed-point points. The smallest loss that drops the
## band, found with band_for itself so the rounding can never diverge.
## -1 when there is no lower band (Broken, or no capacity). Read-only
## current-state arithmetic: no state, no RNG, no pending drains.
static func points_to_drop(value: int, capacity: int, floors: PackedInt64Array) -> int:
	var b := band_for(value, capacity, floors)
	if b <= 0:
		return -1
	var lo := 0
	var hi := value
	while lo < hi:
		var mid := (lo + hi) >> 1
		if band_for(mid, capacity, floors) >= b:
			hi = mid
		else:
			lo = mid + 1
	return value - lo + 1


## Line of sight between two points: blocked when more than LOS_DEPTH
## blocking cells lie strictly between the endpoint cells (so squads can see
## a little way into and out of forests and ruins). R3Q8, R8Q1.
const LOS_DEPTH: int = 2
## How deep battle-map stamps may nest.
const MAX_STAMP_DEPTH: int = 3
## Within this distance terrain never blocks line of sight (close-quarters
## awareness). Concealment still applies to Sight.
const AWARENESS: int = 8 * Fixed.ONE


## Exact integer form of `Fixed.distance(...) <= AWARENESS`: Fixed.length
## rounds the square root to nearest, so it is <= A exactly when the squared
## length is <= A * A + A. Saves the square root on every trace (sw-03qj).
const AWARENESS_SQ_LIMIT: int = AWARENESS * AWARENESS + AWARENESS
## Slots in the line-of-sight answer cache (a power of two; 8 bytes each).
const LOS_CACHE_SLOTS: int = 1 << 13
## The longest jump the distance field stores (it is a byte).
const LOS_DIST_MAX: int = 255

## Line of sight at scale (sw-arse). Derived from the terrain: never hashed
## or saved, so a restored or forecast battle rebuilds the same thing.
## - los_dist: per cell, the Chebyshev distance to the nearest cell that
##   blocks line of sight (0 on one, capped at LOS_DIST_MAX); width * height
##   bytes. The blocker walk visits cells one apart in Chebyshev distance
##   along its major axis, so from a cell d away from every blocker it skips
##   d - 1 cells: a walk over open ground is a few jumps (_jump_los).
## - los_cache: answers per (from cell, to cell), direct mapped,
##   LOS_CACHE_SLOTS slots of (key << 1 | answer), -1 empty: 64 KiB per
##   battle, where the sw-03qj dictionary memo could grow to 2^18 entries. A
##   cache: an overwritten slot never changes an answer.
## Both are built on the first trace (los_ready). Terrain is fixed once a
## battle is set up: code that changes terrain after a trace calls
## clear_los_memo(). A forecast copy shares the field (read only) and starts
## its own cache (forecast_copy), since copies may run on a worker thread.
var los_dist: PackedByteArray = PackedByteArray()
var los_cache: PackedInt64Array = PackedInt64Array()
## Field rebuilds made by los_ready (sw-l1su.5: a test checks the rebuild is once per
## batch of terrain changes). Not state.
var los_builds: int = 0


## Drops the derived line-of-sight data and rebuilds it from the terrain.
func clear_los_memo() -> void:
	los_dist = PackedByteArray()
	los_cache = PackedInt64Array()
	los_ready()


## Builds the line-of-sight field and cache if they are missing. Call it
## before handing the rules to another thread (forecast_copy does).
func los_ready() -> void:
	if los_cache.size() != LOS_CACHE_SLOTS:
		los_cache = PackedInt64Array()
		los_cache.resize(LOS_CACHE_SLOTS)
		los_cache.fill(-1)
	if los_dist.size() == width * height:
		return
	los_dist = LineOfSights.distance_field(self)
	los_builds += 1


func los(ax: int, ay: int, bx: int, by: int) -> bool:
	var ex := bx - ax
	var ey := by - ay
	if ex * ex + ey * ey <= AWARENESS_SQ_LIMIT:
		return true
	# Fixed.to_int_floor, inlined: los runs hundreds of times per tick.
	var x0 := clampi(ax >> Fixed.FRAC_BITS, 0, width - 1)
	var y0 := clampi(ay >> Fixed.FRAC_BITS, 0, height - 1)
	var x1 := clampi(bx >> Fixed.FRAC_BITS, 0, width - 1)
	var y1 := clampi(by >> Fixed.FRAC_BITS, 0, height - 1)
	if los_cache.size() != LOS_CACHE_SLOTS or los_dist.size() != width * height:
		los_ready()
	var key := (y0 * width + x0) * (width * height) + y1 * width + x1
	var slot := (key ^ (key >> 13) ^ (key >> 27)) & (LOS_CACHE_SLOTS - 1)
	var e := los_cache[slot]
	if e >= 0 and e >> 1 == key:
		return e & 1 == 1
	var sight := LineOfSights.jump(self, x0, y0, x1, y1)
	# Raised ground between the eyes (05 R7.4; no layer, no change).
	if sight and not elev.is_empty():
		sight = Elevation.clear(self, x0, y0, x1, y1)
	los_cache[slot] = (key << 1) | (1 if sight else 0)
	return sight


## The reference blocker walk (LineOfSights.walk). The jump walk must answer
## like it for every pair of cells (test_los_scale).
func _walk_los(x0: int, y0: int, x1: int, y1: int) -> bool:
	return LineOfSights.walk(self, x0, y0, x1, y1)


## The jump walk the sim answers with (LineOfSights.jump). Reads los_dist
## (los_ready first).
func _jump_los(x0: int, y0: int, x1: int, y1: int) -> bool:
	return LineOfSights.jump(self, x0, y0, x1, y1)


## Weapon w's reach from (ax, ay) at (bx, by), fixed: its range plus the
## height bonus (05 R7.2; plain range on flat ground or with elevation off).
func reach(w: int, ax: int, ay: int, bx: int, by: int) -> int:
	if elev.is_empty():
		return wp_range[w]
	return wp_range[w] + Elevation.reach_bonus(self, ax, ay, bx, by)


## Longest weapon range among a squad template's members (fixed).
func squad_range(squad_tmpl: int) -> int:
	var best := 0
	for ui in sq_members[squad_tmpl]:
		var w := ut_weapon[ui]
		if w >= 0:
			best = maxi(best, wp_range[w])
	return best


## Whether any fire mode of weapon w is indirect.
func indirect(w: int) -> bool:
	for m in range(wp_mode_start[w], wp_mode_start[w] + wp_mode_count[w]):
		if md_indirect[m] == 1:
			return true
	return false


## Fire mode for a weapon: moving -> first mode usable on the move; standing
## -> first mode not flagged moving, else any. Modes are sorted by name. -1 none.
func pick_mode(weapon: int, is_moving: bool) -> int:
	var start := wp_mode_start[weapon]
	var fallback := -1
	for m in range(start, start + wp_mode_count[weapon]):
		if is_moving:
			if md_moving[m] == 1:
				return m
		else:
			if md_moving[m] == 0:
				return m
			if fallback < 0:
				fallback = m
	return fallback


func sink(key: String) -> int:
	return int(sinks.get(key, 0))


func flt(key: String) -> int:
	return int(floats.get(key, 0))


## Whether damage of damage type `dtype` counts toward the sapper legend
## (sw-686e). Out-of-range indices (-1 for no type) count for nothing.
func is_sapper_legend(dtype: int) -> bool:
	return dtype >= 0 and dtype < sapper_legend.size() and sapper_legend[dtype]


## Squad index lookup by template id, or -1.
func squad_index(tid: String) -> int:
	return Array(squad_ids).find(tid)


# --- compilation -----------------------------------------------------------
## Each concern compiles into this object's fields through its own sibling:
## BattleTerrains (features, terrain, rasters), BattleUnitProfiles (movement,
## defense, weapons, units, route classes), BattleSquadProfiles (abilities,
## squads, behaviours) and BattleScenarios (scenario, sides, zones, placed).
## This keeps the compile order in one place.

func _compile(t: TemplateTable, scenario: String) -> void:
	if not t.has(scenario) or t.kind_of(scenario) != "scenario":
		errors.append("unknown scenario '%s'" % scenario)
		return
	var sc := t.values_of(scenario)
	if not _team_sheets.is_empty():
		sc = BattleScenarios.with_team_sheets(sc, _team_sheets)
	_compile_ruleset(t.values_of(sc["ruleset"]))
	_compile_format(t, sc)
	var by_kind := {}
	for tid in t.ids():
		if t.is_abstract(tid):
			continue
		var k := t.kind_of(tid)
		var list: PackedStringArray = by_kind.get(k, PackedStringArray())
		list.append(tid)
		by_kind[k] = list
	for k: String in by_kind:
		by_kind[k] = t.compile_order(by_kind[k])
	damage_types = DataSchema.damage_types(t)
	resist_stats.clear()
	element_stats.clear()
	sapper_legend.clear()
	for dt in damage_types:
		resist_stats.append(StringName("defense.resist_pct." + dt))
		element_stats.append(StringName("defense.element_pct." + dt))
		sapper_legend.append(bool(t.values_of(dt).get("sapper_legend", false)))
	var reg_key := ",".join(damage_types)
	if not _registries.has(reg_key):
		_registries[reg_key] = StatRegistry.from_schema(damage_types)
	stats = _registries[reg_key]
	compile_pools(t)
	BattleTerrains.compile_features(self, t, by_kind.get("feature", PackedStringArray()))
	fog = FogRules.compile(self, t.values_of(sc["ruleset"]), t.values_of(format_id) if not format_id.is_empty() else {})
	fx = EffectRules.compile(t, stats, tps, feature_ids)
	errors.append_array(fx.errors)
	if damage_types.is_empty():
		errors.append("no damage types: tag at least one tag with damage_type: true")
	var mv_index := BattleUnitProfiles.compile_movement(self, t, by_kind.get("movement", PackedStringArray()))
	var df_index := BattleUnitProfiles.compile_defense(self, t, by_kind.get("defense", PackedStringArray()))
	var wp_index := BattleUnitProfiles.compile_weapons(self, t, by_kind.get("weapon", PackedStringArray()))
	weapon_index = wp_index
	defense_index = df_index
	var ab_index := BattleSquadProfiles.compile_abilities(self, t, by_kind.get("ability", PackedStringArray()))
	var ut_index := BattleUnitProfiles.compile_units(self, t, by_kind.get("unit", PackedStringArray()), mv_index, df_index, wp_index)
	BattleSquadProfiles.compile_squads(self, t, by_kind.get("squad", PackedStringArray()), ut_index, ab_index)
	# After the core squads and units, so core template indices never move.
	arena_chart = ArenaFormula.compile_chart(t)
	ArenaCreatures.compile(self, t, by_kind.get("creature", PackedStringArray()), mv_index, df_index, wp_index, ab_index)
	BattleUnitProfiles.compile_route_classes(self)
	ArenaField.compile(self, t, sc)
	BattleScenarios.compile(self, t, sc)
	triggers = TriggerRules.compile(t, PackedStringArray(sc.get("triggers", [])), "battle", zone_ids)
	errors.append_array(triggers.errors)


## The scenario's format (sw-l1su.10): its switch block, read by BattleSwitch.
## A scenario with no `format` keeps the 01 §2.11 defaults above.
func _compile_format(t: TemplateTable, sc: Dictionary) -> void:
	var fid := str(sc.get("format", ""))
	if fid.is_empty():
		return
	if not t.has(fid) or t.kind_of(fid) != "battle_format":
		errors.append("scenario format '%s' is not a battle format" % fid)
		return
	format_id = fid
	if str((t.values_of(fid).get("victory", {}) as Dictionary).get("score", "")) == "count_then_hp":
		primary_count_hp = true
	var sw: Dictionary = t.values_of(fid).get("switch", {})
	# A format with no switch block allows no switching.
	switch_per_turn = int(sw.get("per_turn", 0))
	switch_lock_turns = int(sw.get("recall_lock_turns", 0))
	switch_deploy_ticks = Timing.ticks(sw.get("deploy_s", 0), tps, fid + " switch.deploy_s", errors)
	switch_landing_ticks = Timing.ticks(sw.get("landing_s", 0), tps, fid + " switch.landing_s", errors)
	switch_landing_pct = int(sw.get("landing_damage_pct", 100))
	switch_deploy_per_10m = Timing.ticks(sw.get("deploy_s_per_10m", 0), tps, fid + " switch.deploy_s_per_10m", errors)
	switch_landing_instinct_pct = int(sw.get("landing_instinct_pct", 0))
	switch_landing_training_pct = int(sw.get("landing_training_pct", 0))
	switch_retask = bool(t.values_of(fid).get("retask", false))
	handlers_see_field = bool(t.values_of(fid).get("handlers_see_field", false))
	forced_ms = int(sw.get("forced_timer_s", 30)) * 1000
	var fv := t.values_of(fid)
	var arc: Dictionary = fv.get("deploy_arc", {})
	deploy_arc_m = DataSchema.to_fixed(arc.get("radius_m", 0))
	deploy_arc_per_m = DataSchema.to_fixed(arc.get("per_command_m", 0))
	format_brought = int(fv.get("brought", 0))
	format_roster = int(fv.get("roster", 0))
	format_active = int(fv.get("active", 0))
	var pv: Dictionary = fv.get("preview", {})
	preview_pick = bool(pv.get("pick", false))
	preview_ms = int(pv.get("timer_s", 60)) * 1000
	var by_slot := {}
	for st: Dictionary in fv.get("stands", []):
		by_slot[int(st["slot"])] = PackedInt64Array([Fixed.from_int(int(st["x"])) + Fixed.ONE / 2, Fixed.from_int(int(st["y"])) + Fixed.ONE / 2])
	for i in format_active:
		if not by_slot.has(i + 1):
			errors.append("format '%s': no stand for slot %d" % [fid, i + 1])
			stands.clear()
			break
		stands.append(by_slot[i + 1])


## The pool registry (sw-l1su.3): SIMPL first, then the pool templates. Only
## the ones the ruleset lists are kept (stored) in this battle.
func compile_pools(t: TemplateTable) -> void:
	pool_ids = DataSchema.pool_names(t)
	for i in pool_ids.size():
		var pid := pool_ids[i]
		var v: Dictionary = t.values_of(pid) if i >= SIMPL_POOLS else {}
		pool_names.append(str(v.get("name", pid)))
		pool_scope.append(DataSchema.POOL_SCOPES.find(str(v.get("scope", "squad"))) if i >= SIMPL_POOLS else SCOPE_SQUAD)
		pool_kept.append(1 if i < SIMPL_POOLS else 0)
		pool_cap.append(Fixed.from_int(int(v.get("capacity", 0))))
		pool_start.append(Fixed.from_int(int(v.get("start", 0))))
		pool_regen.append(Fixed.from_int(int(v.get("regen_per_turn", 0))))
		pool_from_turn.append(int(v.get("from_turn", 2)))
		pool_gain_hit.append(Fixed.from_int(int((v.get("gain_on", {}) as Dictionary).get("hit_landed", 0))))
		pool_idle_loss.append(Fixed.from_int(int(v.get("idle_loss_per_turn", 0))))
		pool_cost_stat.append(StringName("ability.activation.costs." + pid))
		pool_upkeep_stat.append(StringName("ability.activation.upkeep_per_s." + pid))
	for pid: String in _ruleset_pools:
		var i := pool_ids.find(pid)
		if i < SIMPL_POOLS:
			errors.append("ruleset pools: '%s' is not a registry pool" % pid)
			continue
		if pool_kept[i] == 1:
			continue
		pool_kept[i] = 1
	for i in range(SIMPL_POOLS, pool_ids.size()):
		if pool_kept[i] == 1:
			if pool_scope[i] == SCOPE_HANDLER:
				pools_handler.append(i)
			else:
				pools_squad.append(i)


## Registry index of a pool name, or -1.
func pool_index(pool_name: String) -> int:
	return pool_ids.find(pool_name)


## The EffectRules indices of a template's `bundles` list.
static func bundle_list(r: BattleRules, v: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	for b: String in v.get("bundles", []):
		out.append(r.fx.index_of(b))
	return out


## A raster turned clockwise by quarter turns (BattleTerrains.turned; the map
## editor's canvas calls this name).
static func _turned(grid: Dictionary, quarter_turns: int) -> Dictionary:
	return BattleTerrains.turned(grid, quarter_turns)


## Index into the bh_* arrays of squad template `st` under `order`
## (BattleSquads.Order).
func bh_at(st: int, order: int) -> int:
	return st * BH_ORDERS + order


func _compile_ruleset(rs: Dictionary) -> void:
	tps = maxi(int(rs.get("ticks_per_second", 10)), 1)
	if tps % Timing.BEATS_PER_S != 0:
		errors.append("ruleset ticks_per_second %d is not a multiple of %d" % [tps, Timing.BEATS_PER_S])
	beat_ticks = maxi(tps / Timing.BEATS_PER_S, 1)
	switch_deploy_ticks = 3 * tps
	switch_landing_ticks = 2 * tps
	var floors: Dictionary = rs.get("band_floor_pct", {})
	for b in BANDS.size():
		if floors.has(BANDS[b]):
			band_floor_pct[b] = int(floors[BANDS[b]])
	morale_interval = Timing.at_least_one(rs.get("morale_interval_s", 1), tps, "ruleset morale_interval_s", errors)
	morale_gen = Fixed.round_div(DataSchema.to_fixed(rs.get("morale_rate_per_s"), 0) * morale_interval, tps)
	morale_leech_pct = int(rs.get("morale_leech_pct", 10))
	flank_reserve_turn = int(rs.get("flank_reserve_turn", 0))
	route_replan = DataSchema.to_fixed(rs.get("route_replan_m"), 8 * Fixed.ONE)
	chase_leash = DataSchema.to_fixed(rs.get("chase_leash_m"), 15 * Fixed.ONE)
	var sep: Dictionary = rs.get("separation_m", {})
	var bod: Dictionary = rs.get("body_m", {})
	separation = {}
	body = {}
	for k: String in DataSchema.SIZE_CLASSES:
		body[k] = DataSchema.to_fixed(bod.get(k, BODY_DEFAULT[k]))
		separation[k] = DataSchema.to_fixed(sep[k]) if sep.has(k) else body[k] / 4
	same_squad_separation = bool(rs.get("same_squad_separation", true))
	recent_fire_ticks = Timing.at_least_one(rs.get("relation_recent_fire_s", 1), tps, "ruleset relation_recent_fire_s", errors)
	sinks = rs.get("sinks", {})
	floats = rs.get("floats", {})
	var fire: Dictionary = rs.get("fire", {})
	fire_policy = maxi(0, DataSchema.FIRE_POLICIES.find(str(fire.get("policy", "nearest"))))
	fire_discipline_pct = int(fire.get("discipline_pct", 58))
	fire_coordination_pct = int(fire.get("coordination_pct", 90))
	fire_projectiles = str(fire.get("resolution", "accumulator")) == "projectile"
	shots_meet = bool(fire.get("shots_meet", false))
	hit_by_centre = str(fire.get("hit_order", "entry")) == "centre"
	lead_error_pct = PackedInt64Array(fire.get("lead_error_pct", []))
	var ss: Dictionary = fire.get("sidestep", {})
	step_react_ticks = Timing.ticks(ss["react_s"], tps, "ruleset fire.sidestep.react_s", errors) if ss.has("react_s") else -1
	step_instinct_pct = int(ss.get("instinct_pct", 0))
	step_training_pct = int(ss.get("training_pct", 0))
	step_stamina = DataSchema.to_fixed(ss.get("stamina", 0))
	step_cooldown_ticks = Timing.ticks(ss.get("cooldown_s", 0), tps, "ruleset fire.sidestep.cooldown_s", errors)
	step_margin = DataSchema.to_fixed(ss.get("margin_m", "0.5"))
	step_max_speed = DataSchema.to_fixed(ss.get("max_speed_mps", 0))
	var al: Dictionary = rs.get("altitude", {})
	alt_on = not al.is_empty()
	alt_stamina = DataSchema.to_fixed(al.get("stamina_per_s", 0))
	var tg: Dictionary = rs.get("triggers", {})
	trigger_slots = PackedInt64Array(tg.get("slots_by_training", []))
	trigger_delay = PackedInt64Array()
	for s: Variant in tg.get("delay_by_instinct_s", []):
		trigger_delay.append(Timing.ticks(s, tps, "ruleset triggers.delay_by_instinct_s", errors))
	var ml: Dictionary = rs.get("melee", {})
	melee_reach = DataSchema.to_fixed(ml.get("reach_m", "2.5")) if not ml.is_empty() else -1
	lock_speed_pct = int(ml.get("lock_speed_pct", 50)) if not ml.is_empty() else 100
	lock_release_ticks = Timing.ticks(ml.get("lock_release_s", 1), tps, "ruleset melee.lock_release_s", errors)
	fire_reference_body = DataSchema.to_fixed(fire.get("reference_body_m", BODY_DEFAULT["medium"]))
	_pool_defaults = rs.get("pool_defaults", {})
	_ruleset_pools = PackedStringArray(rs.get("pools", []))
	Elevation.compile_ruleset(self, rs)
	Mf1Switches.compile(self, rs)


## Body size by size class when the ruleset's body_m does not set it (metres).
const BODY_DEFAULT: Dictionary = {"small": "2.0", "medium": "2.6", "large": "3.4", "huge": "4.8"}

var _pool_defaults: Dictionary = {}
var _ruleset_pools: PackedStringArray = PackedStringArray()


