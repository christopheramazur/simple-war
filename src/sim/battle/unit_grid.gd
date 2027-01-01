class_name UnitGrid
extends RefCounted
## Finds the units near a segment or a point without scanning the battle
## (sw-ln92.1). Living units of active squads, sorted by strip (4 m of y) and
## then by x; a query binary-searches the strips it touches. Derived from the
## units' positions, so never saved or hashed: its owner builds it again after
## anything moves, kills or withdraws a unit.
##
## Answers are exactly those of a scan over every unit in row order: the first
## unit along a segment, and on a tie the lowest row. Integer math. What a shot
## strikes is the unit's hit shape (BattleRules.ut_hit, Footprint).
##
## Separation keeps its own hash: it is built before the pushes, the sidestep
## and forced moves, so its positions are old by the time shots fly.

const STRIP_BITS: int = Fixed.FRAC_BITS + 2  ## 4 m
const ROW_BITS: int = 20
const ROW_MASK: int = (1 << ROW_BITS) - 1
const X_BITS: int = 32
## Room for the rounding of a unit direction over a segment (fixed, 6 cm).
const SLACK: int = Fixed.ONE / 16
## As `skip_player`: nobody's side is passed over (friendly fire).
const EVERYONE: int = -(1 << 30)

var _keys := PackedInt64Array()
# Columns in key order.
var _row := PackedInt64Array()
var _x := PackedInt64Array()
var _y := PackedInt64Array()
var _rad := PackedInt64Array()  ## of the circle round its hit shape
var _half := PackedInt64Array()
var _shape := PackedByteArray()
var _facing := PackedInt64Array()
var _player := PackedInt64Array()
var _air := PackedByteArray()
var _strips: int = 1
var _max_rad: int = 0
## Whether any unit is aloft (Altitude): only then must a query know if its
## shot reaches the air.
var any_air: bool = false
## Whether any unit has several parts (BodyPlan): a unit then has an entry per
## part, all naming its row.
var any_parts: bool = false
## The most any unit moved over the last tick (fixed m), under persistent aim.
var fastest: int = 0


func build(state: BattleState) -> void:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	_strips = maxi((Fixed.from_int(r.height) >> STRIP_BITS) + 1, 1)
	_max_rad = 0
	any_air = false
	fastest = 0
	if r.aim != null:
		for v: PackedInt64Array in [u.aim_vx, u.aim_vy]:
			for c in v:
				fastest = maxi(fastest, absi(c))
		fastest = fastest * 3 / 2  # both ways at once
	_keys.resize(0)
	var ux := u.x
	var uy := u.y
	var uhp := u.hp
	var usq := u.squad
	var utm := u.tmpl
	var facing := u.facing
	# Squad ID -> player, for squads on the field.
	var side := {}
	var aloft := {}
	for row in sq.count():
		if sq.is_active(row):
			side[sq.id_at(row)] = sq.player[row]
			if r.alt_on and Altitude.level(state, row) > 0:
				aloft[sq.id_at(row)] = true
				any_air = true
	for row in u.count():
		if uhp[row] > 0 and side.has(usq[row]):
			var strip := clampi(uy[row] >> STRIP_BITS, 0, _strips - 1)
			_keys.append((((strip << X_BITS) | maxi(ux[row], 0)) << ROW_BITS) | row)
	# The other parts of a body: entries numbered on from the unit table.
	var whose := PackedInt64Array()
	var nth := PackedInt64Array()
	any_parts = false
	if r.has_plans:
		var ux2 := PackedInt64Array()
		var uy2 := PackedInt64Array()
		for row in u.count():
			if uhp[row] <= 0 or not side.has(usq[row]) or r.ut_plan[utm[row]] == null:
				continue
			var pts := UnitBodies.points(state, row)
			for i in range(0, pts.size(), 2):
				var strip := clampi(pts[i + 1] >> STRIP_BITS, 0, _strips - 1)
				_keys.append((((strip << X_BITS) | maxi(pts[i], 0)) << ROW_BITS) | (u.count() + whose.size()))
				whose.append(row)
				nth.append(i / 2)
				ux2.append(pts[i])
				uy2.append(pts[i + 1])
		any_parts = not whose.is_empty()
		if any_parts:
			ux = ux + ux2
			uy = uy + uy2
	_keys.sort()
	var n := _keys.size()
	_row.resize(n)
	_x.resize(n)
	_y.resize(n)
	_rad.resize(n)
	_half.resize(n)
	_shape.resize(n)
	_facing.resize(n)
	_player.resize(n)
	_air.resize(n)
	for k in n:
		var entry := _keys[k] & ROW_MASK
		var row := entry
		if entry >= u.count():
			row = whose[entry - u.count()]
		var shape := r.ut_hit_shape[utm[row]]
		var half := r.ut_hit[utm[row]] / 2
		if entry >= u.count():
			var plan := r.ut_plan[utm[row]]
			shape = plan.hit_shapes[nth[entry - u.count()]]
			half = plan.hits[nth[entry - u.count()]] / 2
		var rad := Footprint.reach(shape, half)
		_shape[k] = shape
		_half[k] = half
		_facing[k] = facing[row]
		_row[k] = row
		_x[k] = ux[entry]
		_y[k] = uy[entry]
		_rad[k] = rad
		_player[k] = side[usq[row]]
		_air[k] = 1 if any_air and aloft.has(usq[row]) else 0
		_max_rad = maxi(_max_rad, rad)


## The first unit, not of `skip_player`, whose body the segment from (x0, y0)
## along (dx, dy) (a unit vector, fixed), `length` long, enters: [unit row,
## distance along to where it enters (fixed)], or [-1, 0]. Aloft units count
## only with `reaches_air`. `by_centre` is the order before sw-ln92.14, kept to
## compare with (ruleset fire.hit_order): the body whose centre the segment
## passes first, at that point. What flies is `2 * wide` across, and never meets
## unit row `skip_unit`, who fired it.
func first_crossed(x0: int, y0: int, dx: int, dy: int, length: int, skip_player: int, reaches_air: bool, by_centre: bool = false, wide: int = 0, skip_unit: int = -1) -> Array:
	var best := -1
	var best_t := 0
	var pad := _max_rad + wide + SLACK
	var x1 := x0 + Fixed.mul(dx, length)
	var y1 := y0 + Fixed.mul(dy, length)
	var x_lo := mini(x0, x1)
	var x_hi := maxi(x0, x1)
	var first := clampi((mini(y0, y1) - pad) >> STRIP_BITS, 0, _strips - 1)
	var last := clampi((maxi(y0, y1) + pad) >> STRIP_BITS, 0, _strips - 1)
	var n := _keys.size()
	# A nearly level segment is as wide in every strip it touches.
	var steep := absi(dy) > Fixed.ONE / 64
	for s in range(first, last + 1):
		var lo := x_lo
		var hi := x_hi
		# The outer strips also hold what stands off the map, so never cut them.
		if steep and s > 0 and s < _strips - 1:
			var a := x0 + ((s << STRIP_BITS) - pad - y0) * dx / dy
			var b := x0 + (((s + 1) << STRIP_BITS) + pad - y0) * dx / dy
			lo = maxi(lo, mini(a, b))
			hi = mini(hi, maxi(a, b))
			if lo > hi + pad:
				continue
		var k := _keys.bsearch(((s << X_BITS) | maxi(lo - pad, 0)) << ROW_BITS)
		var stop := (((s << X_BITS) | maxi(hi + pad, 0)) << ROW_BITS) | ROW_MASK
		while k < n and _keys[k] <= stop:
			var i := k
			k += 1
			if _player[i] == skip_player or _row[i] == skip_unit or (_air[i] == 1 and not reaches_air):
				continue
			var rad := _rad[i] + wide
			var cx := _x[i] - x0
			var cy := _y[i] - y0
			if absi(cx * dy - cy * dx) > (rad + SLACK) << Fixed.FRAC_BITS:
				continue
			var t := Fixed.mul(cx, dx) + Fixed.mul(cy, dy)
			if t < -rad or t > length + rad:
				continue
			var tc := clampi(t, 0, length)
			if _shape[i] != Footprint.CIRCLE:
				var enters := Footprint.entry_square(_shape[i], _half[i] + wide, _facing[i], cx, cy, dx, dy, length)
				if enters < 0:
					continue
				if not by_centre:
					tc = enters
			elif Fixed.length(Fixed.mul(dx, tc) - cx, Fixed.mul(dy, tc) - cy) > rad:
				continue
			elif not by_centre:
				tc = clampi(t - half_chord(rad, cx, cy, dx, dy), 0, length)
			if best >= 0 and (tc > best_t or (tc == best_t and _row[i] > best)):
				continue
			best = _row[i]
			best_t = tc
	return [best, best_t]


## The entries (row_at, x_at, y_at, half_across) of `player`'s units whose body
## comes within `pad` of the segment from (x0, y0) along (dx, dy), in no order
## that means anything. Coarse: a caller tests them exactly.
func near_line(x0: int, y0: int, dx: int, dy: int, length: int, pad: int, player: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var far := _max_rad + pad + SLACK
	var x1 := x0 + Fixed.mul(dx, length)
	var y1 := y0 + Fixed.mul(dy, length)
	var lo := maxi(mini(x0, x1) - far, 0)
	var hi := maxi(maxi(x0, x1) + far, 0)
	var n := _keys.size()
	for s in range(clampi((mini(y0, y1) - far) >> STRIP_BITS, 0, _strips - 1), clampi((maxi(y0, y1) + far) >> STRIP_BITS, 0, _strips - 1) + 1):
		var k := _keys.bsearch(((s << X_BITS) | lo) << ROW_BITS)
		var stop := (((s << X_BITS) | hi) << ROW_BITS) | ROW_MASK
		while k < n and _keys[k] <= stop:
			if _player[k] == player:
				var cx := _x[k] - x0
				var cy := _y[k] - y0
				if absi(cx * dy - cy * dx) <= far << Fixed.FRAC_BITS:
					var t := (cx * dx + cy * dy) >> Fixed.FRAC_BITS
					if t > -far and t < length + far:
						out.append(k)
			k += 1
	return out


func row_at(k: int) -> int:
	return _row[k]


func x_at(k: int) -> int:
	return _x[k]


func y_at(k: int) -> int:
	return _y[k]


## Half of how wide entry `k`'s body is across the direction (dx, dy).
func half_across(k: int, dx: int, dy: int) -> int:
	match _shape[k]:
		Footprint.CIRCLE:
			return _half[k]
		Footprint.TURNING_SQUARE:
			var c := Fixed.fcos(_facing[k])
			var s := Fixed.fsin(_facing[k])
			return Fixed.mul(_half[k], absi(Fixed.mul(dx, c) + Fixed.mul(dy, s)) + absi(Fixed.mul(dy, c) - Fixed.mul(dx, s)))
	return Fixed.mul(_half[k], absi(dx) + absi(dy))


## Half the length of the line along (dx, dy) that lies inside a circle of
## radius `rad` round (cx, cy) from the line's start; 0 when it only grazes it.
static func half_chord(rad: int, cx: int, cy: int, dx: int, dy: int) -> int:
	var miss := Fixed.mul(cx, dy) - Fixed.mul(cy, dx)
	return Fixed.isqrt(maxi(rad * rad - miss * miss, 0))


## The rows of the units, not of `skip_player`, whose centre (any part's) is
## within `reach` (fixed) of (x, y), in row order.
func within(x: int, y: int, reach: int, skip_player: int, reaches_air: bool) -> PackedInt64Array:
	var out := PackedInt64Array()
	var n := _keys.size()
	var first := clampi((y - reach) >> STRIP_BITS, 0, _strips - 1)
	var last := clampi((y + reach) >> STRIP_BITS, 0, _strips - 1)
	for s in range(first, last + 1):
		var k := _keys.bsearch(((s << X_BITS) | maxi(x - reach, 0)) << ROW_BITS)
		var stop := (((s << X_BITS) | maxi(x + reach, 0)) << ROW_BITS) | ROW_MASK
		while k < n and _keys[k] <= stop:
			if _player[k] != skip_player and (_air[k] == 0 or reaches_air) \
					and Fixed.distance(x, y, _x[k], _y[k]) <= reach:
				out.append(_row[k])
			k += 1
	out.sort()
	if any_parts:
		# Each unit once, however many of its parts are in there.
		var once := PackedInt64Array()
		for row in out:
			if once.is_empty() or once[-1] != row:
				once.append(row)
		return once
	return out


## The unit, not of `skip_player`, whose body covers (x, y), the nearest
## centre first (ties by row); -1 none.
func body_at(state: BattleState, x: int, y: int, skip_player: int, reaches_air: bool) -> int:
	var u := state.units
	var best := -1
	var best_d := 0
	if any_parts:
		for k in _keys.size():
			if _player[k] == skip_player or (_air[k] == 1 and not reaches_air):
				continue
			var d := Fixed.distance(x, y, _x[k], _y[k])
			if (best < 0 or d < best_d or (d == best_d and _row[k] < best)) and Footprint.covers(_shape[k], _half[k], _facing[k], x - _x[k], y - _y[k]):
				best = _row[k]
				best_d = d
		return best
	for urow in within(x, y, _max_rad, skip_player, reaches_air):
		var d := Fixed.distance(x, y, u.x[urow], u.y[urow])
		var t := u.tmpl[urow]
		if (best < 0 or d < best_d) and Footprint.covers(state.rules.ut_hit_shape[t], state.rules.ut_hit[t] / 2, u.facing[urow], x - u.x[urow], y - u.y[urow]):
			best = urow
			best_d = d
	return best
