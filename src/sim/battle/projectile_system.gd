class_name ProjectileSystem
extends SimSystem
## Simulated projectiles (sw-l1su.65; docs/design/arena/07-projectiles.md,
## option C with a deterministic spread pattern, S1). Under the ruleset's
## fire.resolution "projectile", CombatSystem launches a projectile for every
## shot instead of rolling the accuracy accumulator; this system flies them
## and lands the hits, between fire and health, so a hit queued here applies
## the same tick.
##
## - Start: the weapon's muzzle (Muzzle.point), from the weapon's, unit's and
##   squad's data.
## - Aim: where the target will be when the projectile arrives (the lead),
##   from the target's movement over the last tick; an instant projectile
##   (speed 0) aims at the target.
## - Lead error (sw-l1su.62, ruleset fire.lead_error_pct): a creature
##   misjudges the flight time it leads by up to the percent its Instinct
##   grade gives, over or under, from the same fixed pattern (lead_error):
##   a dull one leads a running foe too far or too short; none in core.
## - Spread: the landing point is the aim point plus the shooter's next point
##   in a fixed pattern (PATTERN, a low-discrepancy normal sample) scaled by
##   the mode's spread (sigma per metre of range, BattleUnitProfiles
##   .spread_per_m): across the line, and along it too for lobbed fire (half
##   again as wide). Firing on the move widens it by Instinct efficacy;
##   proficiency narrows it. No dice (R2Q6): shot n of a unit always takes
##   pattern point n.
## - Direct fire flies along the line each tick and hits the first foe's body
##   (half its body size) its path crosses, or stops at the wall it reaches; with an area
##   it bursts where it lands. Lobbed fire flies over everything and lands at
##   its landing point: the foe whose body it lands on takes the hit, and an
##   area hurts every foe within its radius.
## - Crits count the shooter's landed hits, as before. Allies are not hit.
##
## Friendly fire (ruleset fire.friendly_fire, GDD 02 §2.16): a shot has a width
## (round_m) and hits whatever body it meets first, friend or foe, before its
## target or behind it; only the shooter's own body is passed over. A burst hurts
## everyone in it. Hits on the shooter's own side are tagged
## Health.F_FRIENDLY_FIRE, and count toward no crit.
##
## Delivered abilities (sw-l1su.81, arena 11 1a): an ability with a delivery
## speed flies as a shot record too (launch_ability; S_MODE is -1 - the
## ability index). A squad ability applies its bundle to the foe whose body
## it hits (or misses); a point ability bursts where it lands or stops
## (Abilities.burst_at). Such shots fly in any ruleset.
##
## Shots that interact (sw-l1su.80, arena 11 1b, 1c, 1e):
## - Meeting (ruleset fire.shots_meet): two direct shots of different sides
##   whose paths this tick come within MEET_RADIUS x 2 meet: the lighter is
##   destroyed, the heavier loses the lighter's weight; equal weights destroy
##   both. Lobbed shots never meet. Pairs in record order.
## - Wards (the ward effect op, held): a foe's shot that enters a ward's arc
##   is stopped (block) or sent back as the holder's (reflect), and the ward
##   loses the shot's weight (BattleState.ward_hp); at 0 it breaks (the rest
##   of its bundle is still held). A shot tagged in its breaks_on (lobbed,
##   area, its element) breaks it at once and goes on. Lobbed shots landing inside a ring are blocked, never reflected.
## - Pierce (the pierce op, held): a lighter shot hitting the holder deals
##   cut_pct percent less (a delivered ability does nothing).
##
## Records in BattleState.shots, SHOTS_STRIDE ints each (the S_* offsets).

const SHOTS_STRIDE := 18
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
const S_WEIGHT := 16
const S_COVERED := 17  ## its victim was already doomed when it was fired (overkill)

## A delivered ability that misses flies on this far past its range (%). A
## weapon says how far its own shots do (overfly_m).
const OVERFLY_PCT := 115
## Lobbed fire spreads along the line this much more than across it (%).
const LOB_ALONG_PCT := 150
## The longest lead it will take, in seconds.
const MAX_LEAD_S := 8
## A shot's radius for meeting another (fixed m, 0.4 m).
const MEET_RADIUS := 26214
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


## Where the units stand while this tick's shots fly (a derived cache). Built
## for the first shot that needs it, and again after a delivered ability,
## whose bundle may move or remove units.
var _grid := UnitGrid.new()
var _grid_old: bool = true
## This tick's shots that hit: Vector2i(shooter's squad, squad hit) -> how many.
var _landed: Dictionary = {}


func system_name() -> StringName:
	return &"projectiles"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if not state.rules.fire_projectiles and state.shots.is_empty():
		return
	var n := state.shots.size() / SHOTS_STRIDE
	var dead := PackedByteArray()
	dead.resize(n)
	if state.rules.shots_meet and n > 1:
		_meet(state, dead)
	var wards := _wards(state)
	var kept := PackedInt64Array()
	var s := state.shots
	_grid_old = true
	for i in n:
		if dead[i] == 1:
			continue
		var rec := s.slice(i * SHOTS_STRIDE, (i + 1) * SHOTS_STRIDE)
		if not _fly(state, rec, wards):
			kept.append_array(rec)
	state.shots = kept
	for key: Vector2i in _landed:
		state.events.push(&"shots_landed", {"squad": key.x, "target": key.y, "hits": _landed[key]}, state.tick)
	_landed.clear()
	if state.rules.fire_projectiles:
		_remember_positions(state)
	_prune_wards(state)


## Launches one shot of unit `urow` (squad `row`) at unit `victim` (of squad
## `trow`) with mode `m` of weapon `w` and damage `dmg` (fixed). `doomed`: the
## shots already fired at the victim should kill it.
static func launch(state: BattleState, urow: int, row: int, trow: int, victim: int, m: int, w: int, dmg: int, is_moving: bool, doomed: bool = false) -> void:
	var r := state.rules
	var u := state.units
	var step := Fixed.round_div(r.md_speed[m], r.tps)
	var aim := lead(state, u.x[urow], u.y[urow], victim, step, lead_error(state, row, u.id_at(urow)))
	var ax: int = aim[0]
	var ay: int = aim[1]
	var from := Muzzle.point(state, urow, w, ax, ay)
	var sx := from[0]
	var sy := from[1]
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
	var rec := _record(state, u.id_at(urow), row, m, w, dmg, step, sx, sy, r.md_weight[m])
	rec[S_COVERED] = 1 if doomed else 0
	var dl := Fixed.distance(sx, sy, lx, ly)
	if r.md_lobbed[m] == 1:
		_lob(state, rec, lx, ly, dl, step)
	else:
		_aim_direct(rec, sx, sy, lx, ly, dl,
			dl if r.md_aoe[m] > 0 else maxi(dl + r.ut_hit[u.tmpl[victim]], r.wp_range[w] + r.wp_overfly[w]))
	state.shots.append_array(rec)


## Launches one shot of unit `urow` under persistent aim (Aim): at (ax, ay), the
## omniscient aim, off by `e` across (fixed radians) and, lobbed, by `along` of
## the distance.
static func launch_aimed(state: BattleState, urow: int, row: int, ax: int, ay: int, m: int, w: int, dmg: int, step: int, e: int, along: int, doomed: bool) -> void:
	var r := state.rules
	var from := Muzzle.point(state, urow, w, ax, ay)
	var sx := from[0]
	var sy := from[1]
	var lx := ax + Fixed.mul(ax - sx, along) - Fixed.mul(ay - sy, e)
	var ly := ay + Fixed.mul(ay - sy, along) + Fixed.mul(ax - sx, e)
	var rec := _record(state, state.units.id_at(urow), row, m, w, dmg, step, sx, sy, r.md_weight[m])
	rec[S_COVERED] = 1 if doomed else 0
	var dl := Fixed.distance(sx, sy, lx, ly)
	if r.md_lobbed[m] == 1:
		_lob(state, rec, lx, ly, dl, step)
	else:
		_aim_direct(rec, sx, sy, lx, ly, dl, dl if r.md_aoe[m] > 0 else maxi(dl + Fixed.ONE, r.wp_range[w] + r.wp_overfly[w]))
	state.shots.append_array(rec)


## Launches delivered ability `ab` of squad row `srow` (sw-l1su.81): at squad
## row `trow` (led like a weapon shot), else at the point (px, py) (fixed).
static func launch_ability(state: BattleState, ab: int, srow: int, trow: int, px: int, py: int) -> void:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	var urow := lead_unit(state, srow)
	var sx := u.x[urow] if urow >= 0 else sq.cx[srow]
	var sy := u.y[urow] if urow >= 0 else sq.cy[srow]
	var step := Fixed.round_div(r.ab_speed[ab], r.tps)
	var ax := px
	var ay := py
	var body := 0
	if trow >= 0:
		var vu := lead_unit(state, trow)
		ax = sq.cx[trow]
		ay = sq.cy[trow]
		if vu >= 0:
			var aim := lead(state, sx, sy, vu, step, lead_error(state, srow, u.id_at(urow) if urow >= 0 else -1))
			ax = aim[0]
			ay = aim[1]
			body = r.ut_hit[u.tmpl[vu]]
	if urow >= 0:
		var from := Muzzle.point(state, urow, u.weapon[urow], ax, ay)
		sx = from[0]
		sy = from[1]
	var d := maxi(Fixed.distance(sx, sy, ax, ay), 1)
	var lx := ax
	var ly := ay
	var across := Fixed.mul(d, r.ab_spread[ab])
	if across > 0 and urow >= 0:
		var dx := Fixed.div(ax - sx, d)
		var dy := Fixed.div(ay - sy, d)
		var along := across * LOB_ALONG_PCT / 100 if r.ab_lobbed[ab] == 1 else across
		var p := pattern_point(state, u.id_at(urow))
		lx += Fixed.mul(dx, along * p.x / 1000) - Fixed.mul(dy, across * p.y / 1000)
		ly += Fixed.mul(dy, along * p.x / 1000) + Fixed.mul(dx, across * p.y / 1000)
	var rec := _record(state, u.id_at(urow) if urow >= 0 else -1, srow, -1 - ab, -1, 0, step, sx, sy, r.ab_weight[ab])
	var dl := Fixed.distance(sx, sy, lx, ly)
	if r.ab_lobbed[ab] == 1:
		_lob(state, rec, lx, ly, dl, step)
	else:
		var reach := r.ab_range[ab] if r.ab_range[ab] > 0 else dl
		_aim_direct(rec, sx, sy, lx, ly, dl, maxi(dl + body, reach * OVERFLY_PCT / 100) if trow >= 0 else dl)
	state.shots.append_array(rec)


static func _record(state: BattleState, shooter: int, row: int, m: int, w: int, dmg: int, step: int, sx: int, sy: int, weight: int) -> PackedInt64Array:
	var rec := PackedInt64Array()
	rec.resize(SHOTS_STRIDE)
	rec[S_SHOOTER] = shooter
	rec[S_SQUAD] = state.squads.id_at(row)
	rec[S_PLAYER] = state.squads.player[row]
	rec[S_MODE] = m
	rec[S_WEAPON] = w
	rec[S_DAMAGE] = dmg
	rec[S_STEP] = step
	rec[S_LAUNCH] = state.tick
	rec[S_FROM_X] = sx
	rec[S_FROM_Y] = sy
	rec[S_WEIGHT] = weight
	return rec


static func _lob(state: BattleState, rec: PackedInt64Array, lx: int, ly: int, dl: int, step: int) -> void:
	rec[S_X] = lx
	rec[S_Y] = ly
	rec[S_LAND] = state.tick + (0 if step <= 0 else (dl + step - 1) / step)


static func _aim_direct(rec: PackedInt64Array, sx: int, sy: int, lx: int, ly: int, dl: int, left: int) -> void:
	var dd := maxi(dl, 1)
	rec[S_X] = sx
	rec[S_Y] = sy
	rec[S_DX] = Fixed.div(lx - sx, dd)
	rec[S_DY] = Fixed.div(ly - sy, dd)
	rec[S_LAND] = -1
	rec[S_LEFT] = left


## The first living unit row of squad row `srow` (its lead), or -1.
static func lead_unit(state: BattleState, srow: int) -> int:
	for urow in Centroids.units_of(state, srow):
		if state.units.hp[urow] > 0:
			return urow
	return -1


## Where to aim from (sx, sy) at unit `victim` for a projectile of `step`
## (fixed m per tick, 0 instant): the target's position after the flight,
## from its movement over the last tick (three refinements of the flight
## time), misjudged by `err_pct` percent (lead_error). [x, y] fixed.
static func lead(state: BattleState, sx: int, sy: int, victim: int, step: int, err_pct: int = 0) -> Array:
	var u := state.units
	var tx := u.x[victim]
	var ty := u.y[victim]
	var prev: Variant = state.prev_pos.get(u.id_at(victim))
	if step <= 0 or prev == null:
		return [tx, ty]
	return lead_by(state, sx, sy, tx, ty, tx - int(prev[0]), ty - int(prev[1]), step, err_pct)


## Where something at (tx, ty) that moves by (vx, vy) a tick is met by a shot of
## `step` metres a tick from (sx, sy).
static func lead_by(state: BattleState, sx: int, sy: int, tx: int, ty: int, vx: int, vy: int, step: int, err_pct: int = 0) -> Array:
	if step <= 0 or (vx == 0 and vy == 0):
		return [tx, ty]
	var cap := Fixed.from_int(MAX_LEAD_S * state.rules.tps)
	var ax := tx
	var ay := ty
	for _i in 3:
		var t := mini(Fixed.div(Fixed.distance(sx, sy, ax, ay), step), cap)
		t = t * (100 + err_pct) / 100
		ax = tx + Fixed.mul(vx, t)
		ay = ty + Fixed.mul(vy, t)
	return [ax, ay]


## How far off (percent, signed) squad row `srow`'s unit `uid` judges the
## flight time of its next shot (sw-l1su.62): the ruleset's lead_error_pct
## for its Instinct grade (the middle grade for a squad that is not a
## creature) times a pattern value in -1..1 picked by the unit's shot count,
## so it is fixed per shot and needs no dice. 0 with no lead_error_pct.
static func lead_error(state: BattleState, srow: int, uid: int) -> int:
	var r := state.rules
	if r.lead_error_pct.is_empty() or uid < 0:
		return 0
	var info: Dictionary = r.creature_of.get(state.squads.tmpl[srow], {})
	var g := clampi(int((info.get("simpl", {}) as Dictionary).get("instinct", ArenaCreatures.MID_GRADE)), 1, r.lead_error_pct.size())
	var cap := r.lead_error_pct[g - 1]
	var v: int = clampi(PATTERN[posmod(_shot_number(state, uid) * 7 + 3, PATTERN.size())], -2000, 2000)
	return cap * v / 2000


## The unit's next point of the spread pattern (thousandths of sigma: x
## along the line, y across), advancing its counter.
static func pattern_point(state: BattleState, uid: int) -> Vector2i:
	var n := _shot_number(state, uid)
	state.aim_n[uid] = n + 1
	var i := posmod(n, PATTERN.size() / 2)
	return Vector2i(PATTERN[2 * i], PATTERN[2 * i + 1])


## Where unit `uid` is in the pattern. Units start at different points of it,
## by the order their side's units first fired in (counted under -1 - player):
## not by unit ID, which would give the two sides of an even battle different
## luck (GDD 02 §2.4, test_fair_sides.gd).
static func _shot_number(state: BattleState, uid: int) -> int:
	if not state.aim_n.has(uid):
		var urow := state.units.row_of(uid)
		var srow := state.squads.row_of(state.units.squad[urow]) if urow >= 0 else -1
		var side := -1 - (state.squads.player[srow] if srow >= 0 else 0)
		var k: int = state.aim_n.get(side, 0)
		state.aim_n[side] = k + 1
		state.aim_n[uid] = k * 17
	return state.aim_n[uid]


## Whether record `rec` is a delivered ability (sw-l1su.81).
static func is_ability(rec: PackedInt64Array) -> bool:
	return rec[S_MODE] < 0


## The ability index of a delivered ability record.
static func ability_of(rec: PackedInt64Array) -> int:
	return -1 - rec[S_MODE]


## The ticks until record `rec` reaches the point along its line nearest
## (x, y), and how far from it it passes then (fixed): [eta, miss]; a lobbed
## shot: [ticks to its landing, distance of its landing point]. [-1, 0] when
## it is past the point or instant.
static func eta(state: BattleState, rec: PackedInt64Array, x: int, y: int) -> PackedInt64Array:
	if rec[S_LAND] >= 0:
		return PackedInt64Array([rec[S_LAND] - state.tick, Fixed.distance(rec[S_X], rec[S_Y], x, y)])
	if rec[S_STEP] <= 0:
		return PackedInt64Array([-1, 0])
	var cx := x - rec[S_X]
	var cy := y - rec[S_Y]
	var t := Fixed.mul(cx, rec[S_DX]) + Fixed.mul(cy, rec[S_DY])
	if t < 0 or t > rec[S_LEFT]:
		return PackedInt64Array([-1, 0])
	var qx := Fixed.mul(rec[S_DX], t) - cx
	var qy := Fixed.mul(rec[S_DY], t) - cy
	return PackedInt64Array([t / rec[S_STEP], Fixed.length(qx, qy)])


## One tick of flight for record `rec` (run's copy, kept when this returns
## false); true when it is done.
func _fly(state: BattleState, rec: PackedInt64Array, wards: Array) -> bool:
	var r := state.rules
	if rec[S_LAND] >= 0:
		if state.tick < rec[S_LAND]:
			return false
		var lx := rec[S_X]
		var ly := rec[S_Y]
		var w := _ward_over(state, rec, wards, lx, ly)
		if w >= 0 and _ward_meets(state, rec, wards[w], lx, ly) != 0:
			_trace(state, rec, lx, ly, -1, BattleState.END_WARD)
			return true
		_land(state, rec, _body_at(state, rec, lx, ly), lx, ly)
		return true
	var seg := rec[S_LEFT] if rec[S_STEP] <= 0 else mini(rec[S_STEP], rec[S_LEFT])
	var x0 := rec[S_X]
	var y0 := rec[S_Y]
	var crossed := _first_crossed(state, rec, x0, y0, seg)
	# A wall before the body, or before the end of the tick's path, stops it there.
	var reach: int = crossed[1] if crossed[0] >= 0 else seg
	var wall := -1
	if not r.los(x0, y0, x0 + Fixed.mul(rec[S_DX], reach), y0 + Fixed.mul(rec[S_DY], reach)):
		wall = _wall_at(r, rec, x0, y0, reach)
		crossed = [-1, 0]
	if not wards.is_empty():
		var wc := _first_ward(state, rec, wards, x0, y0, seg)
		if wc[0] >= 0 and (crossed[0] < 0 or wc[1] <= crossed[1]) and (wall < 0 or wc[1] <= wall):
			var ex := x0 + Fixed.mul(rec[S_DX], wc[1])
			var ey := y0 + Fixed.mul(rec[S_DY], wc[1])
			match _ward_meets(state, rec, wards[wc[0]], ex, ey):
				1:
					_trace(state, rec, ex, ey, -1, BattleState.END_WARD)
					return true
				2:
					return false  # sent back: it flies on from the ward next tick
	if crossed[0] >= 0:
		var t: int = crossed[1]
		_land(state, rec, crossed[0], x0 + Fixed.mul(rec[S_DX], t), y0 + Fixed.mul(rec[S_DY], t))
		return true
	if wall >= 0:
		_land(state, rec, -1, x0 + Fixed.mul(rec[S_DX], wall), y0 + Fixed.mul(rec[S_DY], wall), BattleState.END_WALL)
		return true
	var x1 := x0 + Fixed.mul(rec[S_DX], seg)
	var y1 := y0 + Fixed.mul(rec[S_DY], seg)
	rec[S_X] = x1
	rec[S_Y] = y1
	rec[S_LEFT] -= seg
	if rec[S_LEFT] <= 0:
		_land(state, rec, -1, x1, y1)
		return true
	return false


## How far along the record's direction from (x0, y0) its way is clear (fixed,
## to 6 cm), when it is not clear for `length`.
static func _wall_at(r: BattleRules, rec: PackedInt64Array, x0: int, y0: int, length: int) -> int:
	var lo := 0
	var hi := length
	while hi - lo > Fixed.ONE / 16:
		var mid := (lo + hi) / 2
		if r.los(x0, y0, x0 + Fixed.mul(rec[S_DX], mid), y0 + Fixed.mul(rec[S_DY], mid)):
			lo = mid
		else:
			hi = mid
	return lo


## The record ends at (x, y), on unit `vrow` (-1 none): its hit, burst or
## delivered ability, and its trace.
func _land(state: BattleState, rec: PackedInt64Array, vrow: int, x: int, y: int, how: int = BattleState.END_MISS) -> void:
	if is_ability(rec):
		_ability_lands(state, rec, vrow, x, y)
		_grid_old = true
	else:
		if vrow >= 0:
			_hit(state, rec, vrow, true)
			var key := Vector2i(rec[S_SQUAD], state.units.squad[vrow])
			_landed[key] = int(_landed.get(key, 0)) + 1
		_burst(state, rec, x, y, vrow)
	_trace(state, rec, x, y, vrow, BattleState.END_HIT if vrow >= 0 else how)


## A delivered ability ends (sw-l1su.81): a point ability bursts there; a
## squad ability applies its bundle to the squad of the unit it hit, from its
## user, unless that squad pierces it; with no body hit it missed.
static func _ability_lands(state: BattleState, rec: PackedInt64Array, vrow: int, x: int, y: int) -> void:
	var r := state.rules
	var ab := ability_of(rec)
	var user := rec[S_SQUAD]
	if BattleRules.TARGETING[r.ab_targeting[ab]] == "point":
		var n := Abilities.burst_at(state, ab, user, x, y)
		state.events.push(&"ability_landed", {"squad": user, "ability": r.ab_ids[ab], "x": x, "y": y, "hit": n}, state.tick)
		return
	if vrow < 0:
		state.events.push(&"ability_missed", {"squad": user, "ability": r.ab_ids[ab], "x": x, "y": y}, state.tick)
		return
	var vs := state.units.squad[vrow]
	var pc := pierce_of(state, vs)
	if not pc.is_empty() and int(pc["weight"]) > rec[S_WEIGHT]:
		state.events.push(&"shot_pierced", {"squad": vs, "by": user, "ability": r.ab_ids[ab]}, state.tick)
		return
	Effects.apply(state, r.ab_bundle[ab], vs, -1, user)
	state.events.push(&"ability_hit", {"squad": user, "ability": r.ab_ids[ab], "target": vs}, state.tick)


## The grid of where units stand now.
func _units(state: BattleState) -> UnitGrid:
	if _grid_old:
		# The fire pass may have built it already; what an effect or a creature's
		# move may have shoved since is looked up again.
		if state.rules.lanes != null and state.fx_listening.is_empty() and state.rules.creature_of.is_empty():
			_grid = state.units_near()
		else:
			_grid = UnitGrid.new()
			_grid.build(state)
		_grid_old = false
	return _grid


## Whether the record's shot can hit a squad that is aloft (sw-l1su.85): a
## direct shot from the ground passes under it. Ask after _units.
func _reaches_air(state: BattleState, rec: PackedInt64Array) -> bool:
	return not _grid.any_air or rec[S_LAND] >= 0 or Altitude.reaches_air(state, state.squads.row_of(rec[S_SQUAD]))


## The side the record's shot can't hurt.
static func _passes_over(state: BattleState, rec: PackedInt64Array) -> int:
	return UnitGrid.EVERYONE if state.rules.friendly_fire else rec[S_PLAYER]


## The living foe unit (of any side under friendly fire) whose body the
## segment from (x0, y0) along the record's direction, `length` long, reaches
## first: [unit row, distance along (fixed)], or [-1, 0].
func _first_crossed(state: BattleState, rec: PackedInt64Array, x0: int, y0: int, length: int) -> Array:
	var g := _units(state)
	var r := state.rules
	if not r.friendly_fire:
		return g.first_crossed(x0, y0, rec[S_DX], rec[S_DY], length, rec[S_PLAYER], _reaches_air(state, rec), r.hit_by_centre)
	return g.first_crossed(x0, y0, rec[S_DX], rec[S_DY], length, UnitGrid.EVERYONE, _reaches_air(state, rec), r.hit_by_centre,
		(r.wp_round[rec[S_WEAPON]] if rec[S_WEAPON] >= 0 else r.round_size) / 2, state.units.row_of(rec[S_SHOOTER]))


## The living foe whose body covers (x, y), the nearest centre first; -1.
func _body_at(state: BattleState, rec: PackedInt64Array, x: int, y: int) -> int:
	var g := _units(state)
	return g.body_at(state, x, y, _passes_over(state, rec), _reaches_air(state, rec))


## Lands the record's damage on unit `vrow`; `direct` counts it for crits.
static func _hit(state: BattleState, rec: PackedInt64Array, vrow: int, direct: bool) -> void:
	var r := state.rules
	var u := state.units
	var m := rec[S_MODE]
	var dmg := rec[S_DAMAGE]
	var srow := u.row_of(rec[S_SHOOTER])
	var vs := u.squad[vrow]
	var friend := state.squads.player[state.squads.row_of(vs)] == rec[S_PLAYER]
	if friend and r.lanes != null:
		FireLanes.struck(state, rec[S_SQUAD], vs)
	if direct and srow >= 0 and not friend:
		var hits_col: PackedInt64Array = u.take_column(&"hits")
		hits_col[srow] += 1
		var nth := hits_col[srow]
		u.put_column(&"hits", hits_col)
		if r.md_crit_every[m] > 0 and nth % r.md_crit_every[m] == 0:
			dmg += Fixed.round_div(dmg * r.md_crit_bonus[m], 100)
	var pc := pierce_of(state, vs)
	if not pc.is_empty() and int(pc["weight"]) > rec[S_WEIGHT]:
		dmg = dmg * (100 - int(pc["cut"])) / 100
		state.events.push(&"shot_pierced", {"squad": vs, "by": rec[S_SQUAD]}, state.tick)
	dmg = BattleSwitch.landed_damage(state, state.squads.row_of(vs), dmg)
	Health.queue(state, rec[S_SHOOTER], rec[S_SQUAD], u.id_at(vrow), vs, dmg, r.wp_type[rec[S_WEAPON]], 0, Health.F_FRIENDLY_FIRE if friend else 0)


## An area mode's burst at (x, y): every other foe within its radius, and every
## friend under friendly fire.
func _burst(state: BattleState, rec: PackedInt64Array, x: int, y: int, skip: int) -> void:
	var aoe := state.rules.md_aoe[rec[S_MODE]]
	if aoe <= 0:
		return
	var g := _units(state)
	for urow in g.within(x, y, aoe, _passes_over(state, rec), _reaches_air(state, rec)):
		if urow != skip:
			_hit(state, rec, urow, false)


## The record's area radius (fixed): its mode's, or a point ability's burst.
static func _aoe(state: BattleState, rec: PackedInt64Array) -> int:
	if not is_ability(rec):
		return state.rules.md_aoe[rec[S_MODE]]
	var ab := ability_of(rec)
	return state.rules.ab_radius[ab] if BattleRules.TARGETING[state.rules.ab_targeting[ab]] == "point" else 0


static func _trace(state: BattleState, rec: PackedInt64Array, x: int, y: int, vrow: int, how: int) -> void:
	if state.trace_shots:
		state.flight_trace.append_array(_flight(state, rec, state.tick, x, y, vrow, how))


## A flight_trace row (BattleState.FLIGHT_STRIDE).
static func _flight(state: BattleState, rec: PackedInt64Array, end: int, x: int, y: int, vrow: int, how: int) -> PackedInt64Array:
	return PackedInt64Array([rec[S_LAUNCH], end, rec[S_SHOOTER], rec[S_FROM_X], rec[S_FROM_Y],
		x, y, state.units.id_at(vrow) if vrow >= 0 else -1, 1 if rec[S_LAND] >= 0 else 0, _aoe(state, rec),
		rec[S_STEP], rec[S_COVERED], how, rec[S_PLAYER]])


## The shots in the air between two ticks, as flight_trace rows: each to where
## its line leads if nothing stops it (END_ALOFT), at the tick it gets there.
static func in_flight(state: BattleState) -> PackedInt64Array:
	var out := PackedInt64Array()
	for o in range(0, state.shots.size(), SHOTS_STRIDE):
		var rec := state.shots.slice(o, o + SHOTS_STRIDE)
		var end := rec[S_LAND]
		var x := rec[S_X]
		var y := rec[S_Y]
		if end < 0:
			end = state.tick + maxi((rec[S_LEFT] - 1) / maxi(rec[S_STEP], 1), 0)
			x += Fixed.mul(rec[S_DX], rec[S_LEFT])
			y += Fixed.mul(rec[S_DY], rec[S_LEFT])
		out.append_array(_flight(state, rec, end, x, y, -1, BattleState.END_ALOFT))
	return out


## Every living unit's position now, for next tick's leads.
static func _remember_positions(state: BattleState) -> void:
	var u := state.units
	var prev := {}
	for urow in u.count():
		if u.hp[urow] > 0:
			prev[u.id_at(urow)] = PackedInt64Array([u.x[urow], u.y[urow]])
	state.prev_pos = prev


# --- shots meet (sw-l1su.80) ------------------------------------------------

static func _meets(state: BattleState, s: PackedInt64Array, o: int) -> bool:
	if s[o + S_LAND] >= 0 or s[o + S_STEP] <= 0:
		return false
	var m := s[o + S_MODE]
	return (state.rules.md_meets[m] if m >= 0 else state.rules.ab_meets[-1 - m]) == 1


## Marks in `dead` the shots that meet a heavier one this tick (see header);
## survivors keep the weight they have left.
static func _meet(state: BattleState, dead: PackedByteArray) -> void:
	var s := state.shots
	var n := dead.size()
	var reach := 2 * MEET_RADIUS
	for i in n:
		var oi := i * SHOTS_STRIDE
		if dead[i] == 1 or not _meets(state, s, oi):
			continue
		var si := mini(s[oi + S_STEP], s[oi + S_LEFT])
		var vix := Fixed.mul(s[oi + S_DX], si)
		var viy := Fixed.mul(s[oi + S_DY], si)
		for j in range(i + 1, n):
			var oj := j * SHOTS_STRIDE
			if dead[i] == 1:
				break
			if dead[j] == 1 or s[oi + S_PLAYER] == s[oj + S_PLAYER] or not _meets(state, s, oj):
				continue
			var sj := mini(s[oj + S_STEP], s[oj + S_LEFT])
			var wx := vix - Fixed.mul(s[oj + S_DX], sj)
			var wy := viy - Fixed.mul(s[oj + S_DY], sj)
			var rx := s[oi + S_X] - s[oj + S_X]
			var ry := s[oi + S_Y] - s[oj + S_Y]
			var ww := Fixed.mul(wx, wx) + Fixed.mul(wy, wy)
			var at := 0
			if ww > 0:
				at = clampi(Fixed.div(-(Fixed.mul(rx, wx) + Fixed.mul(ry, wy)), ww), 0, Fixed.ONE)
			if Fixed.length(rx + Fixed.mul(wx, at), ry + Fixed.mul(wy, at)) > reach:
				continue
			var mx := s[oi + S_X] + Fixed.mul(vix, at)
			var my := s[oi + S_Y] + Fixed.mul(viy, at)
			var wi := s[oi + S_WEIGHT]
			var wj := s[oj + S_WEIGHT]
			if wi >= wj:
				dead[j] = 1
				_trace(state, s.slice(oj, oj + SHOTS_STRIDE), mx, my, -1, BattleState.END_MET)
			if wj >= wi:
				dead[i] = 1
				_trace(state, s.slice(oi, oi + SHOTS_STRIDE), mx, my, -1, BattleState.END_MET)
			s[oi + S_WEIGHT] = maxi(wi - wj, 0)
			s[oj + S_WEIGHT] = maxi(wj - wi, 0)
			state.events.push(&"shots_met", {"a": s[oi + S_SQUAD], "b": s[oj + S_SQUAD], "x": mx, "y": my,
				"survivor": s[oi + S_SQUAD] if wi > wj else (s[oj + S_SQUAD] if wj > wi else -1)}, state.tick)
	state.shots = s


# --- wards and pierce (sw-l1su.80) ------------------------------------------

## The held wards this tick: dictionaries {eid, squad, player, x, y, radius,
## arc, facing, reflect, breaks_on, hp, unit}, in effect row order. [] when
## no bundle of the battle has a ward.
static func _wards(state: BattleState) -> Array:
	var out := []
	var fx := state.effects
	var sq := state.squads
	for row in fx.count():
		var w: Dictionary = state.rules.fx.bundles[fx.bundle[row]]["ward"]
		if w.is_empty():
			continue
		if int(state.ward_hp.get(fx.id_at(row), 1)) <= 0:
			continue  # broken
		var srow := sq.row_of(fx.holder_squad[row])
		if srow < 0 or not sq.is_active(srow) or sq.alive[srow] <= 0:
			continue
		var urow := lead_unit(state, srow)
		out.append({"eid": fx.id_at(row), "squad": sq.id_at(srow), "player": sq.player[srow],
			"x": state.units.x[urow] if urow >= 0 else sq.cx[srow], "y": state.units.y[urow] if urow >= 0 else sq.cy[srow],
			"radius": w["radius"], "arc": w["arc"], "facing": sq.facing[srow], "reflect": w["mode"] == "reflect",
			"breaks_on": w["breaks_on"], "hp": w["hp"], "unit": state.units.id_at(urow) if urow >= 0 else -1, "gone": false})
	return out


## Whether ward `w` covers the bearing from its holder to (x, y).
static func _in_arc(w: Dictionary, x: int, y: int) -> bool:
	var arc: int = w["arc"]
	if arc <= 0 or arc >= 360:
		return true
	var ang := Fixed.atan2(y - int(w["y"]), x - int(w["x"]))
	var diff := posmod(ang - int(w["facing"]) + Fixed.ANGLE_HALF, Fixed.ANGLE_FULL) - Fixed.ANGLE_HALF
	return absi(diff) * 360 <= arc * Fixed.ANGLE_FULL / 2


## The first foe ward the record's segment from (x0, y0), `length` long,
## enters from outside: [index in `wards`, distance along (fixed)], or [-1, 0].
static func _first_ward(state: BattleState, rec: PackedInt64Array, wards: Array, x0: int, y0: int, length: int) -> Array:
	var best := -1
	var best_t := 0
	for i in wards.size():
		var w: Dictionary = wards[i]
		if w["gone"] or int(w["player"]) == rec[S_PLAYER]:
			continue
		var rad: int = w["radius"]
		var cx: int = int(w["x"]) - x0
		var cy: int = int(w["y"]) - y0
		if Fixed.length(cx, cy) <= rad:
			continue  # already inside: its holder's own shots, or one sent back
		var t := Fixed.mul(cx, rec[S_DX]) + Fixed.mul(cy, rec[S_DY])
		if t < 0 or t > length + rad:
			continue
		var q := Fixed.length(Fixed.mul(rec[S_DX], t) - cx, Fixed.mul(rec[S_DY], t) - cy)
		if q > rad:
			continue
		var te := t - Fixed.fsqrt(maxi(Fixed.mul(rad, rad) - Fixed.mul(q, q), 0))
		if te < 0 or te > length:
			continue
		if not _in_arc(w, x0 + Fixed.mul(rec[S_DX], te), y0 + Fixed.mul(rec[S_DY], te)):
			continue
		if best < 0 or te < best_t:
			best = i
			best_t = te
	return [best, best_t]


## The first foe ward whose ring holds the landing point (x, y), or -1.
static func _ward_over(state: BattleState, rec: PackedInt64Array, wards: Array, x: int, y: int) -> int:
	for i in wards.size():
		var w: Dictionary = wards[i]
		if w["gone"] or int(w["player"]) == rec[S_PLAYER]:
			continue
		if Fixed.distance(x, y, w["x"], w["y"]) <= int(w["radius"]) and _in_arc(w, x, y):
			return i
	return -1


## The tags a shot carries for breaks_on: lobbed, area, and its element.
static func _tags(state: BattleState, rec: PackedInt64Array) -> PackedStringArray:
	var r := state.rules
	var out := PackedStringArray()
	if rec[S_LAND] >= 0:
		out.append("lobbed")
	if _aoe(state, rec) > 0:
		out.append("area")
	if not is_ability(rec):
		if rec[S_WEAPON] >= 0 and r.wp_type[rec[S_WEAPON]] >= 0:
			out.append(r.damage_types[r.wp_type[rec[S_WEAPON]]])
	else:
		var b := r.ab_bundle[ability_of(rec)]
		if b >= 0:
			for e: Dictionary in r.fx.bundles[b]["effects"]:
				if e["op"] == "strike" and not String(e["element"]).is_empty():
					out.append(e["element"])
	return out


## Record `rec` reaches ward `w` at (x, y): 0 it broke the ward and goes on,
## 1 it is stopped, 2 it is sent back (rec now flies for the holder).
static func _ward_meets(state: BattleState, rec: PackedInt64Array, w: Dictionary, x: int, y: int) -> int:
	var eid: int = w["eid"]
	for tag in _tags(state, rec):
		if (w["breaks_on"] as PackedStringArray).has(tag):
			_break_ward(state, w, rec[S_SQUAD], tag)
			return 0
	var hp := int(state.ward_hp.get(eid, w["hp"])) - rec[S_WEIGHT]
	if hp <= 0:
		_break_ward(state, w, rec[S_SQUAD], "spent")
	else:
		state.ward_hp[eid] = hp
	if bool(w["reflect"]) and rec[S_LAND] < 0:
		state.events.push(&"shot_reflected", {"squad": w["squad"], "by": rec[S_SQUAD], "x": x, "y": y}, state.tick)
		_trace(state, rec, x, y, -1, BattleState.END_WARD)
		rec[S_DX] = -rec[S_DX]
		rec[S_DY] = -rec[S_DY]
		rec[S_LEFT] = maxi(Fixed.distance(rec[S_FROM_X], rec[S_FROM_Y], x, y), 1)
		rec[S_PLAYER] = w["player"]
		rec[S_SQUAD] = w["squad"]
		rec[S_SHOOTER] = w["unit"]
		rec[S_X] = x
		rec[S_Y] = y
		rec[S_FROM_X] = x
		rec[S_FROM_Y] = y
		rec[S_LAUNCH] = state.tick + 1  # it flies on from here in the next tick
		return 2
	state.events.push(&"shot_warded", {"squad": w["squad"], "by": rec[S_SQUAD], "x": x, "y": y}, state.tick)
	return 1


## The ward is broken: its hp is kept at 0 while its bundle is held (the rest
## of the bundle, a buff say, goes on).
static func _break_ward(state: BattleState, w: Dictionary, by: int, why: String) -> void:
	w["gone"] = true
	state.ward_hp[w["eid"]] = 0
	state.events.push(&"ward_broken", {"squad": w["squad"], "by": by, "reason": why}, state.tick)


## Drops the remembered hp of wards that ended.
static func _prune_wards(state: BattleState) -> void:
	if state.ward_hp.is_empty():
		return
	for eid: int in state.ward_hp.keys():
		if state.effects.row_of(eid) < 0:
			state.ward_hp.erase(eid)


## The strongest pierce squad `sid` holds ({"weight", "cut"}), or {}.
static func pierce_of(state: BattleState, sid: int) -> Dictionary:
	var fx := state.effects
	var best := {}
	for row in fx.count():
		if fx.holder_squad[row] != sid:
			continue
		var p: Dictionary = state.rules.fx.bundles[fx.bundle[row]]["pierce"]
		if not p.is_empty() and (best.is_empty() or int(p["weight"]) > int(best["weight"])):
			best = p
	return best
