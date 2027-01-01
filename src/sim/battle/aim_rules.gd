class_name AimRules
extends RefCounted
## The numbers of persistent aim (ruleset fire.aim_model "persistent", GDD 02
## §2.16 The three aims, Aiming, Trigger control; sw-ln92.6), compiled from the
## ruleset's `fire.aim`, and what weapons, fire modes and units say about
## handling. Read-only once built. Angles are fixed radians (small ones, so an
## angle times a distance is the metres it misses by); times are ticks.
##
## A number that depends on a pool is a triple: its value with the pool empty,
## at Neutral and full (of the ruleset's ordinary pool, Aim.level), with
## straight lines between (`skills_at`). So every one
## of them is capped by its own ends, and none names a band (R5Q4).

## The pools a skill reads. BOTH: the mean of Instinct and Prowess.
enum Pool { INSTINCT, PROWESS, STAMINA, BOTH }
enum Unit { PCT, MRAD, SECONDS }
## Skills: what a squad's pools make of it, in the order of SKILLS. Percent in
## permille, angles in fixed radians, times in thousandths of a tick.
enum { TRUTH, CLOSE, SETTLED, MISREAD, MISLEAD, MISRANGE, REACT, RECOGNISE, ACQUIRE, FATIGUE, STEADY, PATIENCE, SKILL_COUNT }
const SKILLS: Array = [
	["truth_pct", Pool.INSTINCT, Unit.PCT],
	["close_pct", Pool.PROWESS, Unit.PCT],
	["settled_pct", Pool.PROWESS, Unit.PCT],
	["misread_mrad", Pool.BOTH, Unit.MRAD],
	["misread_lead_pct", Pool.BOTH, Unit.PCT],
	["misread_range_pct", Pool.BOTH, Unit.PCT],
	["react_s", Pool.INSTINCT, Unit.SECONDS],
	["recognise_s", Pool.BOTH, Unit.SECONDS],
	["acquire_mrad", Pool.INSTINCT, Unit.MRAD],
	["fatigue_pct", Pool.STAMINA, Unit.PCT],
	["steady_pct", Pool.PROWESS, Unit.PCT],
	["patience_s", Pool.PROWESS, Unit.SECONDS],
]
## Weapon support: separate properties whose effects multiply. A weapon and its
## user can each bring some; the same one twice counts once.
const SUPPORT: Array[String] = ["mounted", "braced", "stabilised"]
const BRACED: int = 2
enum { S_RECOIL, S_STAMINA, S_WALK, S_COUNT }

## SKILL_COUNT x 3: empty, Neutral, full.
var table: PackedInt64Array = PackedInt64Array()
## The ordinary pool (ruleset pool_defaults) by pool: its Neutral and when it is
## full, fixed points. Pools are read against these.
var pool_neutral: PackedInt64Array = PackedInt64Array()
var pool_full: PackedInt64Array = PackedInt64Array()
## Whether aim carries over to a new target.
var carry: bool = false
## Corrections a tick, fixed.
var corrections: int = 0
## Error per metre walked, and per degree the body turns under a weapon that
## can't swing all round.
var walk: int = 0
var turn: int = 0
## The share of the steady bound at which a unit that is firing lets go, permille.
var let_go: int = 0
## How much wider lobbed fire errs along the line than across it, percent.
var along_pct: int = 0
var cap: int = 0
## [support bits * S_COUNT + S_*], permille.
var support: PackedInt64Array = PackedInt64Array()
var still_ticks: int = 0
## How long a target's usual course looks back, and the flight time at which a
## shot is led half by it and half by the course of the moment.
var course_ticks: int = 1
var trust_ticks: int = 1
## Changes of movement under this (m a tick, fixed) are not a new course yet:
## they add up until they are one, so none is lost (and steering round a mate
## doesn't cost a look from everyone who aims at the unit).
var course_step: int = 0
## How long a unit that found nothing to hit waits before it looks again.
var look_ticks: int = 1

# Per weapon.
var wp_recoil: PackedInt64Array = PackedInt64Array()
var wp_recoil_cap: PackedInt64Array = PackedInt64Array()
var wp_cap: PackedInt64Array = PackedInt64Array()
## Corrections a tick, fixed.
var wp_rate: PackedInt64Array = PackedInt64Array()
## Error per metre walked, before its support and its user.
var wp_walk: PackedInt64Array = PackedInt64Array()
## Binary angle a tick, 0: at once.
var wp_swing: PackedInt64Array = PackedInt64Array()
var wp_stamina: PackedInt64Array = PackedInt64Array()
var wp_support: PackedInt64Array = PackedInt64Array()
# Per fire mode.
var md_auto: PackedByteArray = PackedByteArray()
var md_interval: PackedInt64Array = PackedInt64Array()
var md_charge: PackedInt64Array = PackedInt64Array()
var md_scatter: PackedInt64Array = PackedInt64Array()
var md_recoil_pct: PackedInt64Array = PackedInt64Array()
var md_steady_pct: PackedInt64Array = PackedInt64Array()
# Per unit template, percent of the ordinary.
var ut_recoil: PackedInt64Array = PackedInt64Array()
var ut_truth: PackedInt64Array = PackedInt64Array()
var ut_close: PackedInt64Array = PackedInt64Array()
var ut_misread: PackedInt64Array = PackedInt64Array()
var ut_walk: PackedInt64Array = PackedInt64Array()
var ut_stamina: PackedInt64Array = PackedInt64Array()
var ut_steady: PackedInt64Array = PackedInt64Array()
var ut_cap: PackedInt64Array = PackedInt64Array()
var ut_support: PackedInt64Array = PackedInt64Array()


static func compile(r: BattleRules, fire: Dictionary, pools: Dictionary) -> AimRules:
	var a := AimRules.new()
	for s in BattleRules.SYSTEMS:
		var p: Dictionary = pools.get(s, {})
		var full := Fixed.from_int(maxi(int(p.get("capacity", 100)), 1))
		a.pool_neutral.append(clampi(Fixed.round_div(full * int(p.get("neutral_pct", 52)), 100), 1, full - 1))
		a.pool_full.append(full)
	if str(fire.get("resolution", "")) != "projectile":
		r.errors.append("ruleset: fire.aim_model persistent needs fire.resolution projectile")
	var v: Dictionary = fire.get("aim", {})
	if v.is_empty():
		r.errors.append("ruleset: fire.aim_model persistent needs the numbers in fire.aim")
		return a
	for s: Array in SKILLS:
		var ends: Variant = _need(r, v, s[0])
		if not ends is Array or (ends as Array).size() != 3:
			r.errors.append("ruleset: fire.aim.%s needs three values: pool empty, at Neutral, full" % s[0])
			ends = [0, 0, 0]
		for end: Variant in ends:
			var x := DataSchema.to_fixed(end)
			match int(s[2]):
				Unit.PCT:
					a.table.append(Fixed.round_div(x * 10, Fixed.ONE))
				Unit.MRAD:
					a.table.append(Fixed.round_div(x, 1000))
				Unit.SECONDS:
					a.table.append(Fixed.round_div(x * 1000 * r.tps, Fixed.ONE))
	a.carry = str(_need(r, v, "on_new_target")) == "carry"
	a.corrections = mini(Fixed.round_div(DataSchema.to_fixed(_need(r, v, "corrections_per_s")), r.tps), Fixed.ONE)
	a.walk = _mrad(_need(r, v, "walk_mrad_per_m"))
	a.turn = _mrad(_need(r, v, "turn_mrad_per_deg"))
	a.let_go = int(_need(r, v, "let_go_pct")) * 10
	a.along_pct = int(_need(r, v, "range_error_pct"))
	a.cap = _mrad(_need(r, v, "error_cap_mrad"))
	a.course_ticks = maxi(Timing.ticks(_need(r, v, "course_s"), r.tps, "ruleset fire.aim.course_s", r.errors), 1)
	a.trust_ticks = maxi(Timing.ticks(_need(r, v, "course_trust_s"), r.tps, "ruleset fire.aim.course_trust_s", r.errors), 1)
	a.course_step = Fixed.round_div(DataSchema.to_fixed(_need(r, v, "course_step_mps")), r.tps)
	a.look_ticks = maxi(Timing.ticks(_need(r, v, "look_every_s"), r.tps, "ruleset fire.aim.look_every_s", r.errors), 1)
	_need(r, v, "support")
	var sup: Dictionary = v.get("support", {})
	a.still_ticks = Timing.ticks((sup.get("braced", {}) as Dictionary).get("still_s", 0), r.tps, "ruleset fire.aim.support.braced.still_s", r.errors)
	for bits in 1 << SUPPORT.size():
		for k: String in ["recoil_pct", "stamina_pct", "walk_pct"]:
			var f := 1000
			for i in SUPPORT.size():
				if bits & (1 << i) != 0:
					f = f * int((sup.get(SUPPORT[i], {}) as Dictionary).get(k, 100)) / 100
			a.support.append(f)
	return a


func add_weapon(r: BattleRules, v: Dictionary) -> void:
	var h: Dictionary = v.get("handling", {})
	wp_recoil.append(_mrad(h.get("recoil_mrad", 0)))
	wp_recoil_cap.append(_mrad(h["recoil_cap_mrad"]) if h.has("recoil_cap_mrad") else cap)
	wp_cap.append(mini(_mrad(h["error_cap_mrad"]), cap) if h.has("error_cap_mrad") else cap)
	wp_rate.append(mini(corrections * int(h.get("corrections_pct", 100)) / 100, Fixed.ONE))
	wp_walk.append(walk * int(h.get("walk_pct", 100)) / 100)
	wp_swing.append(maxi(Fixed.round_div(int(h["swing_deg_per_s"]) * Fixed.ANGLE_FULL, 360 * r.tps), 1) if h.has("swing_deg_per_s") else 0)
	wp_stamina.append(DataSchema.to_fixed(h.get("stamina_per_shot", 0)))
	wp_support.append(_bits(h))


func add_mode(r: BattleRules, of: String, m: Dictionary) -> void:
	md_auto.append(1 if m.get("auto", false) else 0)
	md_interval.append(Timing.ticks(m.get("interval_s", 0), r.tps, of + ".interval_s", r.errors))
	md_charge.append(Timing.ticks(m.get("charge_s", 0), r.tps, of + ".charge_s", r.errors))
	md_scatter.append(_mrad(m.get("scatter_mrad", 0)))
	md_recoil_pct.append(int(m.get("recoil_pct", 100)))
	md_steady_pct.append(int(m.get("steady_pct", 100)))


func add_unit(v: Dictionary) -> void:
	var h: Dictionary = v.get("handling", {})
	ut_recoil.append(int(h.get("recoil_pct", 100)))
	ut_truth.append(int(h.get("truth_pct", 100)))
	ut_close.append(int(h.get("close_pct", 100)))
	ut_misread.append(int(h.get("misread_pct", 100)))
	ut_walk.append(int(h.get("walk_pct", 100)))
	ut_stamina.append(int(h.get("stamina_pct", 100)))
	ut_steady.append(int(h.get("steady_pct", 100)))
	ut_cap.append(int(h.get("error_cap_pct", 100)))
	ut_support.append(_bits(h))


## The skills of a squad whose pools stand at these levels (0 empty, 100
## Neutral, 200 full; whole percent, so squads share them). Pure.
func skills_at(instinct: int, prowess: int, stamina: int) -> PackedInt64Array:
	var at := PackedInt64Array([instinct, prowess, stamina, (instinct + prowess) / 2])
	var out := PackedInt64Array()
	for i in SKILL_COUNT:
		out.append(between(table, i, at[SKILLS[i][1]]))
	return out


## Triple `i` of `of` (empty, Neutral, full) at pool level `l` (0 to 200).
static func between(of: PackedInt64Array, i: int, l: int) -> int:
	var mid := of[i * 3 + 1]
	var end := of[i * 3] if l < 100 else of[i * 3 + 2]
	return mid + Fixed.round_div((end - mid) * absi(l - 100), 100)


static func _bits(h: Dictionary) -> int:
	var b := 0
	for s: String in h.get("support", []):
		b |= 1 << maxi(SUPPORT.find(s), 0)
	return b


static func _mrad(v: Variant) -> int:
	return Fixed.round_div(DataSchema.to_fixed(v), 1000)


static func _need(r: BattleRules, v: Dictionary, key: String) -> Variant:
	if v.has(key):
		return v[key]
	r.errors.append("ruleset: fire.aim_model persistent needs fire.aim.%s" % key)
	return 0
