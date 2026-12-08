class_name ProjectileSystem
extends SimSystem
## Simulated projectiles (sw-l1su.65; docs/design/arena/07-projectiles.md,
## option C with a deterministic spread pattern, S1). Under the ruleset's
## fire.resolution "projectile", CombatSystem launches a projectile for every
## shot instead of rolling the accuracy accumulator; this system flies them
## and lands the hits, between fire and health, so a hit queued here applies
## the same tick.
##
## - Aim: where the target will be when the projectile arrives (the lead),
##   from the target's movement over the last tick; an instant projectile
##   (speed 0) aims at the target.
## - Spread: the landing point is the aim point plus the shooter's next point
##   in a fixed pattern (PATTERN, a low-discrepancy normal sample) scaled by
##   the mode's spread (sigma per metre of range, BattleUnitProfiles
##   .spread_per_m): across the line, and along it too for lobbed fire (half
##   again as wide). Firing on the move widens it by Instinct efficacy;
##   proficiency narrows it. No dice (R2Q6): shot n of a unit always takes
##   pattern point n.
## - Direct fire flies along the line each tick and hits the first foe's body
##   (half its body size) its path crosses, or stops at a wall; with an area
##   it bursts where it lands. Lobbed fire flies over everything and lands at
##   its landing point: the foe whose body it lands on takes the hit, and an
##   area hurts every foe within its radius.
## - Crits count the shooter's landed hits, as before. Allies are not hit.
##
## Records in BattleState.shots, SHOTS_STRIDE ints each (the S_* offsets).

const SHOTS_STRIDE := 16
const S_SHOOTER := 0
const S_SQUAD := 1
const S_PLAYER := 2
const S_MODE := 3
const S_WEAPON := 4
const S_X := 5
const S_Y := 6
const S_DX := 7
const S_DY := 8
const S_STEP := 9
const S_LEFT := 10
const S_DAMAGE := 11
const S_LAND := 12
const S_LAUNCH := 13
const S_FROM_X := 14
const S_FROM_Y := 15

## A direct shot that misses flies on this far past its weapon's range (%).
const OVERFLY_PCT := 115
## Lobbed fire spreads along the line this much more than across it (%).
const LOB_ALONG_PCT := 150
## The longest lead it will take, in seconds.
const MAX_LEAD_S := 8
## 64 points of a standard 2D normal (thousandths of sigma): the R2
## low-discrepancy sequence through the Box-Muller map, capped at 3 sigma.
## Generated offline, so the sim never calls a float transcendental.
const PATTERN: Array[int] = [694, 326, -89, -108, 428, 1646, 222, -1190, -468, 650, 213, -119, -1747, 122, 1161, 449,
	-577, -603, 101, 300, 206, -1793, -672, 1088, 726, -474, -372, 52, 1779, 549, -972, -884, 345, 831, 19, -428,
	-894, 1703, 1075, -815, -912, 194, 464, 108, -1563, -1233, 620, 1239, -24, -964, -209, 477, 1556, -1360, -1368,
	392, 984, 158, -465, -317, 1095, 1852, -139, -1454, -347, 969, 425, -427, -2116, 771, 1494, 134, -916, -535, 363,
	527, -389, -2342, -417, 1484, 715, -827, -619, 276, 2534, 50, -1420, -701, 702, 880, -166, -693, -564, 2726, 976,
	-1303, -1023, 544, 747, -38, -2776, -1137, 1133, 1232, -357, -1137, -105, 775, 104, -161, -1460, 913, 1217, -147,
	-774, -256, 202, 191, -649, -1651, -81, 1257, 409, -743, -278, 202, 1796, -345]


func system_name() -> StringName:
	return &"projectiles"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if not state.rules.fire_projectiles:
		return
	var kept := PackedInt64Array()
	var s := state.shots
	for o in range(0, s.size(), SHOTS_STRIDE):
		var rec := s.slice(o, o + SHOTS_STRIDE)
		if not _fly(state, rec):
			kept.append_array(rec)
	state.shots = kept
	_remember_positions(state)


## Launches one shot of unit `urow` (squad `row`) at unit `victim` (of squad
## `trow`) with mode `m` of weapon `w` and damage `dmg` (fixed).
static func launch(state: BattleState, urow: int, row: int, trow: int, victim: int, m: int, w: int, dmg: int, is_moving: bool) -> void:
	var r := state.rules
	var u := state.units
	var sx := u.x[urow]
	var sy := u.y[urow]
	var step := Fixed.round_div(r.md_speed[m], r.tps)
	var aim := lead(state, sx, sy, victim, step)
	var ax: int = aim[0]
	var ay: int = aim[1]
	var d := maxi(Fixed.distance(sx, sy, ax, ay), 1)
	var dx := Fixed.div(ax - sx, d)
	var dy := Fixed.div(ay - sy, d)
	# The spread ellipse: sigma across the line, and along it.
	var across := Fixed.mul(d, r.md_spread[m])
	if is_moving:
		across = Fixed.div(across, maxi(Pools.efficacy(state, row, BattleSquads.INSTINCT, Fixed.ONE / 2, Fixed.ONE), 1))
	var prof := Stats.unit(state, urow, &"unit.proficiency_pct", Fixed.from_int(r.ut_proficiency[u.tmpl[urow]]))
	across = Fixed.mul_ratio(across, 100 * Fixed.ONE, maxi(prof, Fixed.ONE))
	var along := across * LOB_ALONG_PCT / 100 if r.md_lobbed[m] == 1 else across
	var p := pattern_point(state, u.id_at(urow))
	var off_a := along * p.x / 1000
	var off_c := across * p.y / 1000
	var lx := ax + Fixed.mul(dx, off_a) - Fixed.mul(dy, off_c)
	var ly := ay + Fixed.mul(dy, off_a) + Fixed.mul(dx, off_c)
	var rec := PackedInt64Array()
	rec.resize(SHOTS_STRIDE)
	rec[S_SHOOTER] = u.id_at(urow)
	rec[S_SQUAD] = state.squads.id_at(row)
	rec[S_PLAYER] = state.squads.player[row]
	rec[S_MODE] = m
	rec[S_WEAPON] = w
	rec[S_DAMAGE] = dmg
	rec[S_STEP] = step
	rec[S_LAUNCH] = state.tick
	rec[S_FROM_X] = sx
	rec[S_FROM_Y] = sy
	var dl := Fixed.distance(sx, sy, lx, ly)
	if r.md_lobbed[m] == 1:
		rec[S_X] = lx
		rec[S_Y] = ly
		rec[S_LAND] = state.tick + (0 if step <= 0 else (dl + step - 1) / step)
	else:
		var dd := maxi(dl, 1)
		rec[S_X] = sx
		rec[S_Y] = sy
		rec[S_DX] = Fixed.div(lx - sx, dd)
		rec[S_DY] = Fixed.div(ly - sy, dd)
		rec[S_LAND] = -1
		rec[S_LEFT] = dl if r.md_aoe[m] > 0 else maxi(dl + r.ut_body[u.tmpl[victim]], r.wp_range[w] * OVERFLY_PCT / 100)
	state.shots.append_array(rec)


## Where to aim from (sx, sy) at unit `victim` for a projectile of `step`
## (fixed m per tick, 0 instant): the target's position after the flight,
## from its movement over the last tick (three refinements of the flight
## time). [x, y] fixed.
static func lead(state: BattleState, sx: int, sy: int, victim: int, step: int) -> Array:
	var u := state.units
	var tx := u.x[victim]
	var ty := u.y[victim]
	var prev: Variant = state.prev_pos.get(u.id_at(victim))
	if step <= 0 or prev == null:
		return [tx, ty]
	var vx: int = tx - int(prev[0])
	var vy: int = ty - int(prev[1])
	if vx == 0 and vy == 0:
		return [tx, ty]
	var cap := Fixed.from_int(MAX_LEAD_S * state.rules.tps)
	var ax := tx
	var ay := ty
	for _i in 3:
		var t := mini(Fixed.div(Fixed.distance(sx, sy, ax, ay), step), cap)
		ax = tx + Fixed.mul(vx, t)
		ay = ty + Fixed.mul(vy, t)
	return [ax, ay]


## The unit's next point of the spread pattern (thousandths of sigma: x
## along the line, y across), advancing its counter. Units start at
## different points of the pattern.
static func pattern_point(state: BattleState, uid: int) -> Vector2i:
	var n: int = state.aim_n.get(uid, 0)
	state.aim_n[uid] = n + 1
	var i := posmod(n + uid * 17, PATTERN.size() / 2)
	return Vector2i(PATTERN[2 * i], PATTERN[2 * i + 1])


## One tick of flight for record `rec` (run's copy, kept when this returns
## false); true when it is done.
func _fly(state: BattleState, rec: PackedInt64Array) -> bool:
	var r := state.rules
	var m := rec[S_MODE]
	if rec[S_LAND] >= 0:
		if state.tick < rec[S_LAND]:
			return false
		var lx := rec[S_X]
		var ly := rec[S_Y]
		var v := _body_at(state, rec, lx, ly)
		if v >= 0:
			_hit(state, rec, v, true)
		_burst(state, rec, lx, ly, v)
		_trace(state, rec, lx, ly, v)
		return true
	var seg := rec[S_LEFT] if rec[S_STEP] <= 0 else mini(rec[S_STEP], rec[S_LEFT])
	var x0 := rec[S_X]
	var y0 := rec[S_Y]
	var x1 := x0 + Fixed.mul(rec[S_DX], seg)
	var y1 := y0 + Fixed.mul(rec[S_DY], seg)
	var crossed := _first_crossed(state, rec, x0, y0, seg)
	if crossed[0] >= 0:
		var t: int = crossed[1]
		var hx := x0 + Fixed.mul(rec[S_DX], t)
		var hy := y0 + Fixed.mul(rec[S_DY], t)
		_hit(state, rec, crossed[0], true)
		_burst(state, rec, hx, hy, crossed[0])
		_trace(state, rec, hx, hy, crossed[0])
		return true
	if not r.los(x0, y0, x1, y1):
		_burst(state, rec, x0, y0, -1)
		_trace(state, rec, x0, y0, -1)
		return true
	rec[S_X] = x1
	rec[S_Y] = y1
	rec[S_LEFT] -= seg
	if rec[S_LEFT] <= 0:
		_burst(state, rec, x1, y1, -1)
		_trace(state, rec, x1, y1, -1)
		return true
	return false


## The living foe unit (of another player than the shooter's) whose body the
## segment from (x0, y0) along the record's direction, `len` long, reaches
## first: [unit row, distance along (fixed)], or [-1, 0].
static func _first_crossed(state: BattleState, rec: PackedInt64Array, x0: int, y0: int, length: int) -> Array:
	var u := state.units
	var dx := rec[S_DX]
	var dy := rec[S_DY]
	var best := -1
	var best_t := 0
	for urow in u.count():
		if not _foe(state, rec, urow):
			continue
		var rad := state.rules.ut_body[u.tmpl[urow]] / 2
		var cx := u.x[urow] - x0
		var cy := u.y[urow] - y0
		var t := Fixed.mul(cx, dx) + Fixed.mul(cy, dy)
		if t < -rad or t > length + rad:
			continue
		var tc := clampi(t, 0, length)
		var qx := Fixed.mul(dx, tc) - cx
		var qy := Fixed.mul(dy, tc) - cy
		if Fixed.length(qx, qy) > rad:
			continue
		if best < 0 or tc < best_t:
			best = urow
			best_t = tc
	return [best, best_t]


## The living foe whose body covers (x, y), the nearest centre first; -1.
static func _body_at(state: BattleState, rec: PackedInt64Array, x: int, y: int) -> int:
	var u := state.units
	var best := -1
	var best_d := 0
	for urow in u.count():
		if not _foe(state, rec, urow):
			continue
		var d := Fixed.distance(x, y, u.x[urow], u.y[urow])
		if d <= state.rules.ut_body[u.tmpl[urow]] / 2 and (best < 0 or d < best_d):
			best = urow
			best_d = d
	return best


static func _foe(state: BattleState, rec: PackedInt64Array, urow: int) -> bool:
	var u := state.units
	if u.hp[urow] <= 0:
		return false
	var srow := state.squads.row_of(u.squad[urow])
	return srow >= 0 and state.squads.is_active(srow) and state.squads.player[srow] != rec[S_PLAYER]


## Lands the record's damage on unit `vrow`; `direct` counts it for crits.
static func _hit(state: BattleState, rec: PackedInt64Array, vrow: int, direct: bool) -> void:
	var r := state.rules
	var u := state.units
	var m := rec[S_MODE]
	var dmg := rec[S_DAMAGE]
	var srow := u.row_of(rec[S_SHOOTER])
	if direct and srow >= 0:
		var hits_col: PackedInt64Array = u.take_column(&"hits")
		hits_col[srow] += 1
		var nth := hits_col[srow]
		u.put_column(&"hits", hits_col)
		if r.md_crit_every[m] > 0 and nth % r.md_crit_every[m] == 0:
			dmg += Fixed.round_div(dmg * r.md_crit_bonus[m], 100)
	var vs := u.squad[vrow]
	dmg = BattleSwitch.landed_damage(state, state.squads.row_of(vs), dmg)
	Health.queue(state, rec[S_SHOOTER], rec[S_SQUAD], u.id_at(vrow), vs, dmg, r.wp_type[rec[S_WEAPON]])


## An area mode's burst at (x, y): every other foe within its radius.
static func _burst(state: BattleState, rec: PackedInt64Array, x: int, y: int, skip: int) -> void:
	var aoe := state.rules.md_aoe[rec[S_MODE]]
	if aoe <= 0:
		return
	var u := state.units
	for urow in u.count():
		if urow == skip or not _foe(state, rec, urow):
			continue
		if Fixed.distance(x, y, u.x[urow], u.y[urow]) <= aoe:
			_hit(state, rec, urow, false)


static func _trace(state: BattleState, rec: PackedInt64Array, x: int, y: int, vrow: int) -> void:
	if not state.trace_shots:
		return
	state.flight_trace.append_array(PackedInt64Array([rec[S_LAUNCH], state.tick, rec[S_SHOOTER], rec[S_FROM_X], rec[S_FROM_Y],
		x, y, state.units.id_at(vrow) if vrow >= 0 else -1, 1 if rec[S_LAND] >= 0 else 0, state.rules.md_aoe[rec[S_MODE]]]))


## Every living unit's position now, for next tick's leads.
static func _remember_positions(state: BattleState) -> void:
	var u := state.units
	var prev := {}
	for urow in u.count():
		if u.hp[urow] > 0:
			prev[u.id_at(urow)] = PackedInt64Array([u.x[urow], u.y[urow]])
	state.prev_pos = prev
