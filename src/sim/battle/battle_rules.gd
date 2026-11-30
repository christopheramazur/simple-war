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
## Stat id of each type's resistance, parallel to damage_types.
var resist_stats: Array[StringName] = []
var fx: EffectRules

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
var fire_coordination_pct: int = 90

# --- features / terrain ---
var feature_ids: PackedStringArray = PackedStringArray()
var f_blocks_los: PackedByteArray = PackedByteArray()
var f_cover_evasion: PackedInt64Array = PackedInt64Array()
var f_concealment: PackedInt64Array = PackedInt64Array()
var width: int = 0
var height: int = 0
## Feature index per 1x1 cell, row-major.
var terrain: PackedByteArray = PackedByteArray()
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
## U1Q10, GDD 02 §2.14 Separation and coherency).
var separation: Dictionary = {}
## Separation hash cell, fixed metres: 2 m, or the widest crowding distance
## a template needs (Separation.CROWD_PCT of its radius) if that is more, so
## the 3 x 3 stencil finds every pair.
var sep_cell: int = 2 * Fixed.ONE
## Ticks. How recent a volley must be for the "under fire" relation (U1 Q6;
## default one second). Read models only: no system reads it.
var recent_fire_ticks: int = 10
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
var wp_min_range: PackedInt64Array = PackedInt64Array()
var wp_type: PackedInt64Array = PackedInt64Array()
var wp_magazine: PackedInt64Array = PackedInt64Array()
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

# --- abilities (E2Q10, E3Q6, E3Q7) ---
var ab_ids: PackedStringArray = PackedStringArray()
var ab_names: PackedStringArray = PackedStringArray()
## EffectRules index of the ability's bundle (its active or readied state).
var ab_bundle: PackedInt64Array = PackedInt64Array()
## Per ability, 5 pools (SIMPL order), fixed: cost on use, upkeep per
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
var ab_ready_prowess: PackedInt64Array = PackedInt64Array()  ## Prowess Vacuum per second while readying, fixed
var ab_lose_on: Array[PackedStringArray] = []
var ab_range: PackedInt64Array = PackedInt64Array()        ## fixed, -1 = unlimited
var ab_targeting: PackedInt64Array = PackedInt64Array()    ## TARGETING index
var ab_radius: PackedInt64Array = PackedInt64Array()       ## point burst radius, fixed
var ab_affects: PackedStringArray = PackedStringArray()    ## point burst sides: all / allies / enemies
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
var ut_leader: PackedByteArray = PackedByteArray()
## Separation radius per unit template, fixed metres (its size_class).
var ut_sep: PackedInt64Array = PackedInt64Array()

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
const BH_CADENCE: int = 5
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
## Innate bundles (EffectRules indices) applied at spawn, per template.
var sq_bundles: Array[PackedInt64Array] = []
var ut_bundles: Array[PackedInt64Array] = []
var sq_keywords: Array[PackedStringArray] = []
## Ability indices per squad template, in template order.
var sq_abilities: Array[PackedInt64Array] = []
## Bases for the concealment and detection stats (R7Q4), fixed.
var sq_concealment: PackedInt64Array = PackedInt64Array()
var sq_detection: PackedInt64Array = PackedInt64Array()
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
var zone_ids: PackedStringArray = PackedStringArray()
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
var score_target: int = 0
var annihilation: bool = true
var withdrawal: bool = true
var loser_hook: String = "scatter"


static func compile(t: TemplateTable, scenario: String, hash_hex: String = "") -> BattleRules:
	var r := BattleRules.new()
	r.scenario_id = scenario
	r.data_hash = hash_hex
	r._compile(t, scenario)
	return r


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
	c.routes = BattleRoute.new()
	c.los_cache = PackedInt64Array()
	c.preview_memo = {}
	c.los_ready()
	return c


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
	var n := width * height
	if los_dist.size() == n:
		return
	var d := PackedByteArray()
	d.resize(n)
	for c in n:
		d[c] = 0 if f_blocks_los[terrain[c]] == 1 else LOS_DIST_MAX
	# Two chamfer passes with unit weights: exact for the Chebyshev metric.
	var w := width
	for y in height:
		for x in w:
			var c := y * w + x
			var v := d[c]
			if v == 0:
				continue
			if x > 0:
				v = mini(v, d[c - 1] + 1)
			if y > 0:
				v = mini(v, d[c - w] + 1)
				if x > 0:
					v = mini(v, d[c - w - 1] + 1)
				if x < w - 1:
					v = mini(v, d[c - w + 1] + 1)
			d[c] = v
	for y in range(height - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var c := y * w + x
			var v := d[c]
			if v == 0:
				continue
			if x < w - 1:
				v = mini(v, d[c + 1] + 1)
			if y < height - 1:
				v = mini(v, d[c + w] + 1)
				if x < w - 1:
					v = mini(v, d[c + w + 1] + 1)
				if x > 0:
					v = mini(v, d[c + w - 1] + 1)
			d[c] = v
	los_dist = d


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
	var sight := _jump_los(x0, y0, x1, y1)
	los_cache[slot] = (key << 1) | (1 if sight else 0)
	return sight


## _walk_los with jumps over open ground (sw-arse); same answer for every
## pair of cells (test_jump_los_answers_like_the_walk). The walk's i-th cell
## has a closed form: with a = |dx| >= b = |dy| it is (x0 + sx * i, y0 + sy *
## floor((2bi + a) / 2a)), and the same with the axes swapped when b > a
## (the walk's tie-breaks; test_walk_cells_have_a_closed_form). Cells i and
## i + k are k apart in Chebyshev distance, so from a cell at distance d
## from every blocker the next blocker is cell i + d at the earliest. Reads
## los_dist (los_ready first).
func _jump_los(x0: int, y0: int, x1: int, y1: int) -> bool:
	var a := absi(x1 - x0)
	var b := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var dist := los_dist
	var w := width
	var blocked := 0
	var i := 1
	var a2 := 2 * a
	var b2 := 2 * b
	if a >= b:
		while i < a:
			var d := dist[(y0 + sy * ((b2 * i + a) / a2)) * w + x0 + sx * i]
			if d == 0:
				blocked += 1
				if blocked > LOS_DEPTH:
					return false
				i += 1
			else:
				i += d
	else:
		while i < b:
			var d := dist[(y0 + sy * i) * w + x0 + sx * ((a2 * i + b) / b2)]
			if d == 0:
				blocked += 1
				if blocked > LOS_DEPTH:
					return false
				i += 1
			else:
				i += d
	return true


## The blocker walk between two cells (the endpoints themselves never
## block): the reference rule, which _jump_los answers for the sim.
func _walk_los(x0: int, y0: int, x1: int, y1: int) -> bool:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var blocked := 0
	var x := x0
	var y := y0
	while true:
		if (x != x0 or y != y0) and (x != x1 or y != y1):
			if f_blocks_los[terrain[y * width + x]] == 1:
				blocked += 1
				if blocked > LOS_DEPTH:
					return false
		if x == x1 and y == y1:
			return true
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return true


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


## Squad index lookup by template id, or -1.
func squad_index(tid: String) -> int:
	return Array(squad_ids).find(tid)


# --- compilation -----------------------------------------------------------

func _compile(t: TemplateTable, scenario: String) -> void:
	if not t.has(scenario) or t.kind_of(scenario) != "scenario":
		errors.append("unknown scenario '%s'" % scenario)
		return
	var sc := t.values_of(scenario)
	_compile_ruleset(t.values_of(sc["ruleset"]))
	var by_kind := {}
	for tid in t.ids():
		if t.is_abstract(tid):
			continue
		var k := t.kind_of(tid)
		var list: PackedStringArray = by_kind.get(k, PackedStringArray())
		list.append(tid)
		by_kind[k] = list
	for k: String in by_kind:
		var sorted_list: PackedStringArray = by_kind[k]
		sorted_list.sort()
		by_kind[k] = sorted_list
	damage_types = DataSchema.damage_types(t)
	resist_stats.clear()
	for dt in damage_types:
		resist_stats.append(StringName("defense.resist_pct." + dt))
	var reg_key := ",".join(damage_types)
	if not _registries.has(reg_key):
		_registries[reg_key] = StatRegistry.from_schema(damage_types)
	stats = _registries[reg_key]
	_compile_features(t, by_kind.get("feature", PackedStringArray()))
	fx = EffectRules.compile(t, stats, tps, feature_ids)
	errors.append_array(fx.errors)
	if damage_types.is_empty():
		errors.append("no damage types: tag at least one tag with damage_type: true")
	var mv_index := _compile_movement(t, by_kind.get("movement", PackedStringArray()))
	var df_index := _compile_defense(t, by_kind.get("defense", PackedStringArray()))
	var wp_index := _compile_weapons(t, by_kind.get("weapon", PackedStringArray()))
	weapon_index = wp_index
	defense_index = df_index
	var ab_index := _compile_abilities(t, by_kind.get("ability", PackedStringArray()))
	var ut_index := _compile_units(t, by_kind.get("unit", PackedStringArray()), mv_index, df_index, wp_index)
	_compile_squads(t, by_kind.get("squad", PackedStringArray()), ut_index, ab_index)
	_compile_route_classes()
	_compile_scenario(t, sc)
	triggers = TriggerRules.compile(t, PackedStringArray(sc.get("triggers", [])), "battle", zone_ids)
	errors.append_array(triggers.errors)


## Sizes and fills the terrain from the scenario's `map`, or from its own
## width, height and terrain_default. False (with an error) if it has neither.
func _compile_terrain(t: TemplateTable, sc: Dictionary) -> bool:
	var base := ""
	var map_id := String(sc.get("map", ""))
	var before := errors.size()
	if map_id != "":
		for f: String in ["width", "height", "terrain_default"]:
			if sc.has(f):
				errors.append("scenario '%s': '%s' comes from its map '%s'; remove it" % [scenario_id, f, map_id])
		var m := t.values_of(map_id)
		width = int(m["width"])
		height = int(m["height"])
		base = m["base"]
	else:
		for f: String in ["width", "height", "terrain_default"]:
			if not sc.has(f):
				errors.append("scenario '%s': needs a 'map', or '%s'" % [scenario_id, f])
		if errors.size() > before:
			return false
		width = int(sc["width"])
		height = int(sc["height"])
		base = sc["terrain_default"]
	terrain.resize(width * height)
	terrain.fill(feature_ids.find(base))
	facing.resize(width * height)
	facing.fill(0)
	if map_id != "":
		var grid := _raster_map(t, map_id, PackedStringArray())
		if not grid.is_empty():
			_blit(grid, 0, 0)
	return true


## A battle map's own entries drawn on a grid of its size: {w, h, feature
## (-1 = not painted, so a stamp leaves what is under it), facing}. Its `base`
## is not drawn. `chain` is the maps being stamped, outermost first.
func _raster_map(t: TemplateTable, map_id: String, chain: PackedStringArray) -> Dictionary:
	if chain.has(map_id):
		errors.append("battle map '%s' stamps itself (%s)" % [map_id, " > ".join(chain)])
		return {}
	if chain.size() > MAX_STAMP_DEPTH:
		errors.append("battle map stamps nest deeper than %d (%s > %s)" % [MAX_STAMP_DEPTH, " > ".join(chain), map_id])
		return {}
	var m := t.values_of(map_id)
	var w := int(m["width"])
	var h := int(m["height"])
	var feat := PackedInt32Array()
	feat.resize(w * h)
	feat.fill(-1)
	var face := PackedByteArray()
	face.resize(w * h)
	var inner := chain.duplicate()
	inner.append(map_id)
	var cells: Array = m.get("cells", [])
	for i in cells.size():
		var c: Dictionary = cells[i]
		if c.has("feature") == c.has("stamp"):
			errors.append("battle map '%s': cells/%d needs exactly one of 'feature' and 'stamp'" % [map_id, i])
			continue
		if c.has("feature"):
			_fill(feat, face, w, h, c, feature_ids.find(c["feature"]), DataSchema.FACINGS.find(c.get("facing", "")) + 1)
			continue
		var degrees := int(c.get("rotate", 0))
		if degrees % 90 != 0:
			errors.append("battle map '%s': cells/%d 'rotate' must be 0, 90, 180 or 270" % [map_id, i])
			continue
		var stamp := _raster_map(t, c["stamp"], inner)
		if stamp.is_empty():
			continue
		stamp = _turned(stamp, degrees / 90)
		var sw: int = stamp["w"]
		var sfeat: PackedInt32Array = stamp["feature"]
		var sface: PackedByteArray = stamp["facing"]
		for sy in int(stamp["h"]):
			var y := int(c["y"]) + sy
			if y >= h:
				break
			for sx in sw:
				var x := int(c["x"]) + sx
				if x < w and sfeat[sy * sw + sx] >= 0:
					feat[y * w + x] = sfeat[sy * sw + sx]
					face[y * w + x] = sface[sy * sw + sx]
	return {"w": w, "h": h, "feature": feat, "facing": face}


## Paints one rectangle entry (x, y, optional w and h) onto a grid, clipped
## to it. `feat` is a PackedByteArray or PackedInt32Array.
func _fill(feat: Variant, face: PackedByteArray, w: int, h: int, c: Dictionary, feature: int, facing_value: int) -> void:
	for y in range(int(c["y"]), mini(int(c["y"]) + int(c.get("h", 1)), h)):
		for x in range(int(c["x"]), mini(int(c["x"]) + int(c.get("w", 1)), w)):
			feat[y * w + x] = feature
			face[y * w + x] = facing_value


## A raster turned clockwise by quarter turns (y runs down). Facings turn too.
static func _turned(grid: Dictionary, quarter_turns: int) -> Dictionary:
	var out := grid
	for _i in quarter_turns % 4:
		var w: int = out["w"]
		var h: int = out["h"]
		var feat: PackedInt32Array = out["feature"]
		var face: PackedByteArray = out["facing"]
		var nfeat := PackedInt32Array()
		nfeat.resize(w * h)
		var nface := PackedByteArray()
		nface.resize(w * h)
		for y in h:
			for x in w:
				# (x, y) goes to (h - 1 - y, x) on a grid h wide and w tall.
				var to := x * h + (h - 1 - y)
				nfeat[to] = feat[y * w + x]
				var f := face[y * w + x]
				nface[to] = 0 if f == 0 else f % 4 + 1
		out = {"w": h, "h": w, "feature": nfeat, "facing": nface}
	return out


## Copies a raster's painted cells onto the battlefield at x, y.
func _blit(grid: Dictionary, at_x: int, at_y: int) -> void:
	var w: int = grid["w"]
	var feat: PackedInt32Array = grid["feature"]
	var face: PackedByteArray = grid["facing"]
	for gy in int(grid["h"]):
		for gx in w:
			if feat[gy * w + gx] >= 0 and at_x + gx < width and at_y + gy < height:
				terrain[(at_y + gy) * width + at_x + gx] = feat[gy * w + gx]
				facing[(at_y + gy) * width + at_x + gx] = face[gy * w + gx]


func _compile_route_classes() -> void:
	var known := {}
	var features := feature_count()
	for members in sq_members:
		var costs := PackedInt32Array()
		costs.resize(features)
		costs.fill(100)
		for f in features:
			var worst := -1
			for ui in members:
				var c := mv_cost[ut_movement[ui] * features + f]
				if c <= 0:
					worst = 0
					break
				worst = maxi(worst, c)
			if worst >= 0:
				costs[f] = worst
		if not known.has(costs):
			known[costs] = rt_cost.size()
			rt_cost.append(costs)
		sq_route_class.append(known[costs])


func _bundle_list(v: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	for b: String in v.get("bundles", []):
		out.append(fx.index_of(b))
	return out


func _compile_ruleset(rs: Dictionary) -> void:
	tps = int(rs.get("ticks_per_second", 10))
	var floors: Dictionary = rs.get("band_floor_pct", {})
	for b in BANDS.size():
		if floors.has(BANDS[b]):
			band_floor_pct[b] = int(floors[BANDS[b]])
	morale_interval = int(rs.get("morale_interval_ticks", 10))
	morale_gen = Fixed.round_div(DataSchema.to_fixed(rs.get("morale_rate_per_s"), 0) * morale_interval, tps)
	morale_leech_pct = int(rs.get("morale_leech_pct", 10))
	route_replan = DataSchema.to_fixed(rs.get("route_replan_m"), 8 * Fixed.ONE)
	chase_leash = DataSchema.to_fixed(rs.get("chase_leash_m"), 15 * Fixed.ONE)
	var sep: Dictionary = rs.get("separation_m", {})
	var sep_default := {"small": "0.4", "medium": "0.6", "large": "1.2", "huge": "2.4"}
	separation = {}
	for k: String in DataSchema.SIZE_CLASSES:
		separation[k] = DataSchema.to_fixed(sep.get(k, sep_default[k]))
	recent_fire_ticks = int(rs.get("relation_recent_fire_ticks", tps))
	sinks = rs.get("sinks", {})
	floats = rs.get("floats", {})
	var fire: Dictionary = rs.get("fire", {})
	fire_policy = maxi(0, DataSchema.FIRE_POLICIES.find(str(fire.get("policy", "nearest"))))
	fire_discipline_pct = int(fire.get("discipline_pct", 58))
	fire_coordination_pct = int(fire.get("coordination_pct", 90))
	_pool_defaults = rs.get("pool_defaults", {})


var _pool_defaults: Dictionary = {}


func _compile_features(t: TemplateTable, ids: PackedStringArray) -> void:
	for tid in ids:
		var v := t.values_of(tid)
		feature_ids.append(tid)
		f_blocks_los.append(1 if v.get("blocks_los", false) else 0)
		f_impassable.append(1 if v.get("impassable", false) else 0)
		f_cover_evasion.append(int(v.get("cover_evasion_pct", 0)))
		f_concealment.append(int(v.get("concealment_pct", 0)))


func _compile_movement(t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = mv_walk_s.size()
		mv_walk_s.append(DataSchema.to_fixed(v["walk"]))
		mv_run_s.append(DataSchema.to_fixed(v["run"]))
		mv_accel.append(Fixed.round_div(DataSchema.to_fixed(v.get("accel", 1000)), tps * tps))
		mv_turn.append(maxi(1, Fixed.round_div(int(v.get("turn_deg_per_s", 360)) * Fixed.ANGLE_FULL, 360 * tps)))
		var costs: Dictionary = v.get("terrain_cost_pct", {})
		for fi in feature_ids.size():
			mv_cost.append(int(costs.get(feature_ids[fi], 0 if f_impassable[fi] == 1 else 100)))
	return index


func _compile_defense(t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = df_evasion.size()
		df_evasion.append(int(v.get("evasion_pct", 0)))
		df_block_chance.append(int(v.get("block_chance_pct", 0)))
		df_block_amount.append(int(v.get("block_amount_pct", 0)))
		df_flat.append(DataSchema.to_fixed(v.get("flat", 0)))
		df_percent.append(int(v.get("percent", 0)))
		var res: Dictionary = v.get("resist_pct", {})
		var flo: Dictionary = v.get("floor", {})
		var ab: Dictionary = v.get("absorb", {})
		for dt in damage_types:
			df_resist.append(int(res.get(dt, 0)))
			df_floor.append(DataSchema.to_fixed(flo.get(dt, 0)))
			var a: Dictionary = ab.get(dt, {})
			df_absorb_flat.append(DataSchema.to_fixed(a.get("flat", 0)))
			df_absorb_pct.append(int(a.get("pct", 0)))
	return index


func _compile_weapons(t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = wp_range.size()
		wp_range.append(DataSchema.to_fixed(v["range"]))
		wp_min_range.append(DataSchema.to_fixed(v.get("min_range", 0)))
		wp_type.append(damage_types.find(v["damage_type"]))
		wp_magazine.append(int(v.get("magazine", 0)))
		wp_reload.append(int(v.get("reload_ticks", 0)))
		var modes: Dictionary = v["modes"]
		var names: Array = modes.keys()
		names.sort()
		wp_mode_start.append(md_shots.size())
		wp_mode_count.append(names.size())
		for n: String in names:
			var m: Dictionary = modes[n]
			md_name.append(n)
			md_shots.append(int(m["shots"]))
			md_cooldown.append(int(m["cooldown_ticks"]))
			md_accuracy.append(DataSchema.to_fixed(m["accuracy"]))
			md_damage.append(DataSchema.to_fixed(m["damage"]))
			md_moving.append(1 if m.get("moving", false) else 0)
			md_aoe.append(DataSchema.to_fixed(m.get("aoe_radius", 0)))
			md_indirect.append(1 if m.get("indirect", false) else 0)
			md_crit_every.append(int(m.get("crit_every", 0)))
			md_crit_bonus.append(int(m.get("crit_bonus_pct", 0)))
	return index


func _compile_abilities(t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		var act: Dictionary = v.get("activation", {})
		index[tid] = ab_ids.size()
		ab_ids.append(tid)
		ab_names.append(str(v.get("name", tid)))
		var b := fx.index_of(str(v.get("bundle", "")))
		if b < 0:
			errors.append("%s: unknown bundle '%s'" % [tid, v.get("bundle", "")])
		ab_bundle.append(b)
		var reaction: bool = act.get("timing", "order") == "reaction"
		var toggle: bool = act.get("toggle", false)
		var costs_in: Dictionary = act.get("costs", {})
		if reaction and costs_in.is_empty():
			costs_in = {"instinct": sink("instinct_reaction")}
		var upkeep_in: Dictionary = act.get("upkeep_per_s", {})
		var costs := PackedInt64Array()
		var upkeep := PackedInt64Array()
		var sinks_any := false
		for p in SYSTEMS:
			costs.append(DataSchema.to_fixed(costs_in.get(p, 0)))
			var u := DataSchema.to_fixed(upkeep_in.get(p, 0))
			upkeep.append(u)
			sinks_any = sinks_any or u > 0
		ab_costs.append(costs)
		ab_upkeep.append(upkeep)
		ab_auto_off_band.append(BANDS.find(act.get("auto_off_band", "broken")))
		ab_toggle.append(1 if toggle else 0)
		ab_reaction.append(1 if reaction else 0)
		ab_default_on.append(1 if toggle and not sinks_any else 0)
		ab_cooldown_s.append(DataSchema.to_fixed(act.get("cooldown_s", 0)))
		ab_charges.append(int(act.get("charges", -1)))
		var ready := DataSchema.to_fixed(act.get("ready_s", 0))
		ab_ready_s.append(ready)
		ab_ready_prowess.append(DataSchema.to_fixed(act.get("readying_prowess_per_s", sink("prowess_readying_per_s"))))
		var lose := PackedStringArray(act.get("lose_on", []))
		ab_lose_on.append(lose)
		ab_lost_on_hits = ab_lost_on_hits or lose.has("damaged") or lose.has("casualty")
		ab_range.append(DataSchema.to_fixed(act["range"]) if act.has("range") else -1)
		var targeting := TARGETING.find(act.get("targeting", "none"))
		ab_targeting.append(targeting)
		ab_radius.append(DataSchema.to_fixed(act.get("radius", 0)))
		ab_affects.append(String(act.get("affects", "all")))
		if TARGETING[targeting] == "point" and (toggle or reaction or DataSchema.to_fixed(act.get("radius", 0)) <= 0):
			errors.append("%s: a point ability is not a toggle or reaction and needs a radius" % tid)
		if reaction and (toggle or ready > 0):
			errors.append("%s: a reaction acts at once (no toggle, no ready_s)" % tid)
		if TARGETING[targeting] == "squad" and toggle:
			errors.append("%s: a toggle acts on its own squad" % tid)
	return index


func _compile_units(t: TemplateTable, ids: PackedStringArray, mv: Dictionary, df: Dictionary, wp: Dictionary) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = unit_ids.size()
		unit_ids.append(tid)
		ut_names.append(str(v.get("name", tid)))
		ut_hp.append(DataSchema.to_fixed(v["hp"]))
		ut_defense.append(df[v["defense"]])
		ut_movement.append(mv[v["movement"]])
		ut_weapon.append(wp[v["weapon"]] if v.has("weapon") else -1)
		ut_proficiency.append(int(v.get("proficiency_pct", 100)))
		ut_leader.append(1 if (v.get("tags", []) as Array).has("leader") else 0)
		var sep_r: int = separation.get(str(v.get("size_class", "medium")), 0)
		ut_sep.append(sep_r)
		sep_cell = maxi(sep_cell, sep_r * Separation.CROWD_PCT / 100)
		ut_bundles.append(_bundle_list(v))
	return index


func _compile_squads(t: TemplateTable, ids: PackedStringArray, ut: Dictionary, ab: Dictionary) -> void:
	for tid in ids:
		var v := t.values_of(tid)
		squad_ids.append(tid)
		sq_names.append(str(v.get("name", tid)))
		sq_value.append(int(v["value"]))
		sq_cr.append(int(v.get("capture_rate", 0)))
		sq_sight.append(DataSchema.to_fixed(v["sight"]))
		var form: Dictionary = v.get("formation", {})
		sq_shape.append(maxi(SHAPES.find(form.get("shape", "line")), 0))
		sq_spacing.append(DataSchema.to_fixed(form.get("spacing", 2)))
		sq_archetype.append(maxi(ARCHETYPES.find(v.get("legend_archetype", "")), 0))
		# Members: leaders first, then template order (R6Q5).
		var leaders := PackedInt64Array()
		var others := PackedInt64Array()
		for m: Dictionary in v["members"]:
			var ui: int = ut[m["unit"]]
			for _i in int(m["count"]):
				if ut_leader[ui] == 1:
					leaders.append(ui)
				else:
					others.append(ui)
		leaders.append_array(others)
		sq_members.append(leaders)
		var half := Formation.half_width(sq_shape[-1], leaders.size(), sq_spacing[-1])
		var default_coherency := half + Fixed.from_int(4)
		sq_coherency.append(DataSchema.to_fixed(form["coherency"]) if form.has("coherency") else default_coherency)
		sq_footprint.append(maxi(2 * half, sq_spacing[-1]))
		_compile_behaviours(t, tid, v.get("behaviours", {}), sq_coherency[-1])
		sq_bundles.append(_bundle_list(v))
		sq_keywords.append(PackedStringArray(v.get("keywords", [])))
		var abl := PackedInt64Array()
		for a: String in v.get("abilities", []):
			abl.append(ab[a])
		sq_abilities.append(abl)
		sq_concealment.append(DataSchema.to_fixed(v.get("concealment_pct", 0)))
		sq_detection.append(DataSchema.to_fixed(v.get("detection_radius", 0)))
		var sfire: Dictionary = v.get("fire", {})
		sq_fire_discipline.append(Fixed.from_int(int(sfire.get("discipline_pct", fire_discipline_pct))))
		sq_fire_coordination.append(Fixed.from_int(int(sfire.get("coordination_pct", fire_coordination_pct))))
		sq_fire_datalink.append(1 if sfire.get("datalink", false) else 0)
		var pools: Dictionary = v.get("pools", {})
		for s in SYSTEMS:
			var d: Dictionary = _pool_defaults.get(s, {})
			var o: Dictionary = pools.get(s, {})
			var cap := int(o.get("capacity", d.get("capacity", 100)))
			sq_pool_cap.append(Fixed.from_int(cap))
			sq_pool_start.append(Fixed.round_div(Fixed.from_int(cap) * int(o.get("start_pct", d.get("start_pct", 52))), 100))
			sq_pool_neutral.append(Fixed.round_div(Fixed.from_int(cap) * int(o.get("neutral_pct", d.get("neutral_pct", 52))), 100))
			var drift_pct := DataSchema.to_fixed(o.get("drift_pct_per_s", d.get("drift_pct_per_s", 1)))
			sq_pool_drift.append(Fixed.round_div(drift_pct * cap, 100 * tps))


## Index into the bh_* arrays of squad template `st` under `order`
## (BattleSquads.Order).
func bh_at(st: int, order: int) -> int:
	return st * BH_ORDERS + order


## Appends one bh_* entry per battle order for the squad template `tid`
## (sw-txnj.9): the default, overridden by the components of the behaviour
## its `behaviours` map names for that order.
func _compile_behaviours(t: TemplateTable, tid: String, by_order: Dictionary, coherency: int) -> void:
	for o in BH_ORDERS:
		var order_name: String = DataSchema.BATTLE_ORDERS[o]
		var bid := str(by_order.get(order_name, ""))
		var comps := {}
		if not bid.is_empty():
			if not t.has(bid) or t.kind_of(bid) != "behaviour":
				errors.append("%s: behaviours/%s names unknown behaviour '%s'" % [tid, order_name, bid])
				bid = ""
			else:
				for entry: Dictionary in t.values_of(bid).get("components", []):
					comps[str(entry.get("c", ""))] = entry
		bh_ids.append(bid)
		var fp: Dictionary = comps.get("firing_position", {})
		if fp.has("coherency_m"):
			bh_coherency.append(DataSchema.to_fixed(fp["coherency_m"]))
		else:
			bh_coherency.append(maxi(coherency + DataSchema.to_fixed(fp.get("extra_m"), 0), 0))
		bh_stand_off.append(DataSchema.to_fixed(fp.get("stand_off_m"), BH_STAND_OFF))
		bh_cadence.append(int(fp.get("cadence_ticks", BH_CADENCE)))
		bh_hysteresis.append(Fixed.to_int_floor(DataSchema.to_fixed(fp.get("hysteresis_s"), Fixed.from_int(BH_HYSTERESIS_S)) * tps))
		var kd: Dictionary = comps.get("keep_distance", {})
		bh_keep_min.append(DataSchema.to_fixed(kd.get("min_m"), -1))
		bh_keep_max.append(DataSchema.to_fixed(kd.get("max_m"), -1))
		var default_leash := chase_leash if o == BattleSquads.Order.ATTACK_MOVE else -1
		bh_leash.append(DataSchema.to_fixed(comps["leash"].get("chase_m"), default_leash) if comps.has("leash") else default_leash)
		bh_fire_on_move.append(1 if comps.get("fire_on_move", {}).get("allow", true) else 0)
		var sw: Dictionary = comps.get("stand_while", {})
		bh_stand_firing.append(1 if sw.get("firing", true) else 0)
		bh_stand_reloading.append(1 if sw.get("reloading", false) else 0)
		var sep_m: int = DataSchema.to_fixed(comps["separate"].get("radius_m"), -1) if comps.has("separate") else -1
		bh_separate.append(sep_m)
		if sep_m > 0:  # the broadphase cell must cover the widest crowd distance
			sep_cell = maxi(sep_cell, sep_m * Separation.CROWD_PCT / 100)


func _compile_scenario(t: TemplateTable, sc: Dictionary) -> void:
	ticks_per_turn = int(sc["ticks_per_turn"])
	deployment_open = sc.get("deployment", "open") != "fixed"
	if not _compile_terrain(t, sc):
		return
	for r: Dictionary in sc.get("terrain", []):
		_fill(terrain, facing, width, height, r, feature_ids.find(r["feature"]), 0)
	for z: Dictionary in sc.get("zones", []):
		zone_ids.append(z["id"])
		zn_x.append(DataSchema.to_fixed(z["x"]))
		zn_y.append(DataSchema.to_fixed(z["y"]))
		zn_radius.append(DataSchema.to_fixed(z["radius"]))
		zn_decay.append(int(z.get("decay", 10)))
		zn_threshold.append(int(z.get("threshold", 10)))
		zn_buffer.append(int(z.get("buffer", 10)))
		zn_vp.append(int(z.get("vp", 1)))
		zn_locked.append(1 if z.get("locked", false) else 0)
	for s: Dictionary in sc["sides"]:
		var d: Dictionary = s["deploy"]
		var squads := PackedInt64Array()
		for sid: String in s["squads"]:
			squads.append(squad_index(sid))
		sides.append({
			"player": int(s["player"]),
			"facing": int(s.get("facing", 0)) & Fixed.ANGLE_MASK,
			"deploy": PackedInt64Array([DataSchema.to_fixed(d["x"]), DataSchema.to_fixed(d["y"]), DataSchema.to_fixed(d["w"]), DataSchema.to_fixed(d["h"])]),
			"squads": squads,
			"placed": [],
		})
	_compile_placed(sc.get("placed", []))
	var vic: Dictionary = sc["victory"]
	turn_limit = int(vic.get("turn_limit", 10))
	primary_influence = vic.get("primary", "influence") == "influence"
	score_target = int(vic.get("score_target", 0))
	annihilation = vic.get("annihilation", true)
	withdrawal = vic.get("withdrawal", true)
	loser_hook = (sc.get("end_hooks", {}) as Dictionary).get("loser", "scatter")


## Scenario `placed` (sw-tdz, U1Q31): {side, squad, x, y, facing?, locked?}
## puts a squad of its side at a point. That is its automatic place, which
## the player may move in the deployment step unless `locked`. Refused: a
## side the scenario doesn't have, a squad its side doesn't list, a squad
## placed twice on one side, a point outside its side's area or with no cell
## the squad can enter there, and two entries on one cell. `facing` defaults
## to the side's. Called after the sides and the terrain are compiled.
func _compile_placed(list: Array) -> void:
	var cells := {}
	var seen := {}
	for p: Dictionary in list:
		var pl := int(p["side"])
		var what := "scenario '%s': placed squad '%s' on side %d" % [scenario_id, p["squad"], pl]
		var si := -1
		for i in sides.size():
			if int(sides[i]["player"]) == pl:
				si = i
		if si < 0:
			errors.append("%s: no side has player %d" % [what, pl])
			continue
		var side := sides[si]
		var st := squad_index(p["squad"])
		if not (side["squads"] as PackedInt64Array).has(st):
			errors.append("%s: the side does not list it" % what)
			continue
		var key := "%d|%d" % [pl, st]
		if seen.has(key):
			errors.append("%s: squad placed twice" % what)
			continue
		seen[key] = true
		var x := DataSchema.to_fixed(p["x"])
		var y := DataSchema.to_fixed(p["y"])
		var rect := side["deploy"] as PackedInt64Array
		if x < rect[0] or y < rect[1] or x > rect[0] + rect[2] or y > rect[1] + rect[3]:
			errors.append("%s: outside its side's deployment area" % what)
			continue
		if BattleDeploy.open_point_in(self, st, x, y, rect).is_empty():
			errors.append("%s: no cell the squad can enter in its side's area" % what)
			continue
		var cell := "%d,%d" % [Fixed.to_int_floor(x), Fixed.to_int_floor(y)]
		if cells.has(cell):
			errors.append("scenario '%s': two placed squads on cell %s" % [scenario_id, cell])
			continue
		cells[cell] = true
		(side["placed"] as Array).append({
			"squad": st, "x": x, "y": y,
			"facing": int(p.get("facing", side["facing"])) & Fixed.ANGLE_MASK,
			"locked": bool(p.get("locked", false)),
		})
