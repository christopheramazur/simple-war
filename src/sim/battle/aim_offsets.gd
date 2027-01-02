class_name AimOffsets
extends RefCounted
## Simple aim (ruleset fire.aim_model "offsets", GDD 02 §2.16 Simple aim;
## sw-ln92.25): where a shot goes is the true aim plus a few offsets, added up.
##
##   effective = true + speculative + recoil + movement
##
## - True: where the shot meets the target if that keeps moving as it does
##   (Aim.lead). With every offset at zero every shot hits, unless the target
##   changes its movement while the shot flies.
## - Speculative: how far from there the shooter takes the target to be
##   (`speculative`): a value of its unit for now. Everything that will make a
##   unit misjudge its enemy belongs in that one function.
## - Recoil and movement: patterns, lists of offsets read by the clock. The
##   weapon's runs from the first shot of a string and starts again after
##   recoil_rest_s without one; the unit's own runs while it walks (and
##   `standing_pct` of it while it stands). What recoil costs in Stamina is
##   another number (handling.stamina_per_shot) and has no part in this.
##
## Each offset is two numbers, across and along the line of fire (along: lobbed
## fire only), in metres at 100 m, and grows with the distance. Each is scaled by
## the ruleset's percentage (fire.offsets, for testing) and by the unit's stat
## (unit.aim_*_pct), which an effect may set to nothing.
## No dice, and no state but when the string began (aim_from). Read-only once
## built.

const SPECULATIVE: StringName = &"unit.aim_speculative_pct"
const RECOIL: StringName = &"unit.aim_recoil_pct"
const MOVEMENT: StringName = &"unit.aim_movement_pct"
## Squad-mates walk out of step: how far apart their places in the pattern are.
const OUT_OF_STEP: int = 7


## A list of offsets, one every `every` microseconds, over and over.
class Pattern:
	var every: int = 1
	var across: PackedInt64Array = PackedInt64Array()
	var along: PackedInt64Array = PackedInt64Array()
	## The share of it that also applies while the unit stands, percent.
	var standing: int = 0
	## Its largest offset across.
	var peak: int = 0

	## Which of its offsets applies `ticks` after its start; -1: it has none.
	func step(ticks: int, tps: int, ahead: int = 0) -> int:
		return (ticks * 1000000 / tps / every + ahead) % across.size() if not across.is_empty() else -1

	func at(i: int) -> Vector2i:
		return Vector2i(across[i], along[i] if i < along.size() else 0) if i >= 0 else Vector2i.ZERO


var speculative_pct: int = 100
var recoil_pct: int = 100
var movement_pct: int = 100
var rest_ticks: int = 1

var wp_recoil: Array[Pattern] = []
var ut_walk: Array[Pattern] = []
var ut_misplaces: Array[Vector2i] = []
var ut_speculative: PackedInt64Array = PackedInt64Array()
var ut_recoil: PackedInt64Array = PackedInt64Array()
var ut_movement: PackedInt64Array = PackedInt64Array()


static func compile(r: BattleRules, fire: Dictionary) -> AimOffsets:
	var o := AimOffsets.new()
	var v: Dictionary = fire.get("offsets", {})
	for k: String in ["speculative_pct", "recoil_pct", "movement_pct", "recoil_rest_s"]:
		if not v.has(k):
			r.errors.append("ruleset: fire.aim_model offsets needs fire.offsets.%s" % k)
	o.speculative_pct = int(v.get("speculative_pct", 100))
	o.recoil_pct = int(v.get("recoil_pct", 100))
	o.movement_pct = int(v.get("movement_pct", 100))
	o.rest_ticks = Timing.ticks(v.get("recoil_rest_s", 0), r.tps, "ruleset fire.offsets.recoil_rest_s", r.errors)
	return o


func add_weapon(r: BattleRules, of: String, v: Dictionary) -> void:
	wp_recoil.append(_pattern(r, of + ".recoil_pattern", v.get("recoil_pattern", {})))


func add_unit(r: BattleRules, of: String, v: Dictionary) -> void:
	ut_walk.append(_pattern(r, of + ".move_pattern", v.get("move_pattern", {})))
	var at: Dictionary = v.get("misplaces", {})
	ut_misplaces.append(Vector2i(_per_m(at.get("across_m", 0)), _per_m(at.get("along_m", 0))))
	ut_speculative.append(int(v.get("aim_speculative_pct", 100)))
	ut_recoil.append(int(v.get("aim_recoil_pct", 100)))
	ut_movement.append(int(v.get("aim_movement_pct", 100)))


static func _pattern(r: BattleRules, of: String, d: Dictionary) -> Pattern:
	var p := Pattern.new()
	if d.is_empty():
		return p
	# To 0.1 ms: as a fixed number 0.05 s is 3 us too long, and every step late.
	p.every = Fixed.round_div(DataSchema.to_fixed(d.get("every_s", 0)) * 10000, Fixed.ONE) * 100
	if p.every <= 0:
		r.errors.append("%s.every_s must be more than 0" % of)
		p.every = 1
	for x: Variant in d.get("across_m", []):
		p.across.append(_per_m(x))
		p.peak = maxi(p.peak, absi(p.across[-1]))
	for x: Variant in d.get("along_m", []):
		p.along.append(_per_m(x))
	if not p.along.is_empty() and p.along.size() != p.across.size():
		r.errors.append("%s: along_m must be as long as across_m" % of)
	p.standing = int(d.get("standing_pct", 0))
	return p


## Metres at 100 m as an offset a metre (fixed).
static func _per_m(v: Variant) -> int:
	return Fixed.round_div(DataSchema.to_fixed(v), 100)


# --- the parts ------------------------------------------------------------------

## How far from the true aim unit `urow` takes unit `t` to be. The one place for
## whatever makes it misjudge (Instinct, Prowess, the target's movement, what
## it has seen of it); a fixed offset of its unit until that is built.
@warning_ignore("unused_parameter")
static func speculative(state: BattleState, urow: int, t: int) -> Vector2i:
	var o := state.rules.offsets
	var ui := state.units.tmpl[urow]
	return _scaled(state, urow, o.ut_misplaces[ui], o.speculative_pct, SPECULATIVE, o.ut_speculative[ui])


## Where its weapon's pattern stands now.
static func recoil(state: BattleState, urow: int) -> Vector2i:
	var o := state.rules.offsets
	var u := state.units
	if not in_string(state, urow):
		return Vector2i.ZERO
	var at := o.wp_recoil[u.weapon[urow]].at(recoil_step(state, urow, state.tick))
	return _scaled(state, urow, at, o.recoil_pct, RECOIL, o.ut_recoil[u.tmpl[urow]])


## The offset of its weapon's pattern a shot at `tick` of its string takes.
static func recoil_step(state: BattleState, urow: int, tick: int) -> int:
	return state.rules.offsets.wp_recoil[state.units.weapon[urow]].step(tick - state.units.aim_from[urow], state.rules.tps)


## Where its own movement takes it now.
static func movement(state: BattleState, urow: int) -> Vector2i:
	return _walked(state, urow, state.tick)


static func _walked(state: BattleState, urow: int, tick: int) -> Vector2i:
	var o := state.rules.offsets
	var u := state.units
	var p := o.ut_walk[u.tmpl[urow]]
	var at := p.at(movement_step(state, urow, tick))
	if _stands(u, urow):
		at = at * p.standing / 100
	return _scaled(state, urow, at, o.movement_pct, MOVEMENT, o.ut_movement[u.tmpl[urow]])


static func movement_step(state: BattleState, urow: int, tick: int) -> int:
	return state.rules.offsets.ut_walk[state.units.tmpl[urow]].step(tick, state.rules.tps, state.units.slot[urow] * OUT_OF_STEP)


## All of them: how far off true a shot of unit `urow` at unit `t` goes now.
static func total(state: BattleState, urow: int, t: int) -> Vector2i:
	return speculative(state, urow, t) + recoil(state, urow) + movement(state, urow)


## What made up the shot unit `urow` fired on the last tick, for whoever shows
## it: a source ("speculative", "recoil", "movement") -> {across, along (its
## offsets), step (the one it took), at (what that came to, Vector2i)}. The
## same functions the shot was worked out by, at the tick it left.
static func last_shot(state: BattleState, urow: int) -> Dictionary:
	var o := state.rules.offsets
	var u := state.units
	var ui := u.tmpl[urow]
	var tick := u.fired_tick[urow]
	var kick := o.wp_recoil[u.weapon[urow]]
	var kicked := recoil_step(state, urow, tick)
	var walk := o.ut_walk[ui]
	return {
		"speculative": {"across": PackedInt64Array([o.ut_misplaces[ui].x]), "along": PackedInt64Array([o.ut_misplaces[ui].y]), "step": 0,
			"at": speculative(state, urow, u.row_of(u.aim_t[urow]))},
		"recoil": {"across": kick.across, "along": kick.along, "step": kicked,
			"at": _scaled(state, urow, kick.at(kicked), o.recoil_pct, RECOIL, o.ut_recoil[ui])},
		"movement": {"across": walk.across, "along": walk.along, "step": movement_step(state, urow, tick), "at": _walked(state, urow, tick)},
	}


static func _stands(u: BattleUnits, urow: int) -> bool:
	return u.aim_vx[urow] == 0 and u.aim_vy[urow] == 0


## `at` by the ruleset's percentage `all` and the unit's own, `own` before effects.
static func _scaled(state: BattleState, urow: int, at: Vector2i, all: int, stat: StringName, own: int) -> Vector2i:
	if at == Vector2i.ZERO:
		return at
	var pct := Fixed.from_int(own)
	if Stats.unit_has_mods(state, urow, stat):
		pct = Stats.unit(state, urow, stat, pct)
	pct = pct * all / 100
	return Vector2i(Fixed.mul(at.x, pct) / 100, Fixed.mul(at.y, pct) / 100)


# --- a string of shots ------------------------------------------------------------

## Whether the unit has fired so lately that its recoil pattern runs on.
static func in_string(state: BattleState, urow: int) -> bool:
	var u := state.units
	var at := u.fired_tick[urow]
	return at >= 0 and state.tick - at <= state.rules.offsets.rest_ticks + state.rules.md_cooldown[maxi(u.aim_mode[urow], 0)]


## Before a shot: the first of a string starts the pattern.
static func begin(state: BattleState, urow: int) -> void:
	if not in_string(state, urow):
		Aim.put(state.units, &"aim_from", urow, state.tick)


## The most a unit's shots go off true either way, for lanes and the choice of a
## fire mode.
static func wide(state: BattleState, urow: int, m: int) -> int:
	var r := state.rules
	var o := r.offsets
	var u := state.units
	var ui := u.tmpl[urow]
	var kick := Vector2i(o.wp_recoil[u.weapon[urow]].peak, 0)
	var p := o.ut_walk[ui]
	var step := Vector2i(p.peak * (p.standing if _stands(u, urow) else 100) / 100, 0)
	return _scaled(state, urow, kick, o.recoil_pct, RECOIL, o.ut_recoil[ui]).x \
		+ _scaled(state, urow, step, o.movement_pct, MOVEMENT, o.ut_movement[ui]).x + r.aim.md_scatter[m]
