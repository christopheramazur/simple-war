class_name SquadMotion
extends RefCounted
## How units walk under the momentum model (GDD 02 §2.16 A squad in motion,
## Footprints and bodies; sw-ln92.3). Run by MovementSystem once the anchors
## have moved; writes unit positions and velocities, nothing else does.
##
## Each unit has a velocity that carries over. It wants its squad's velocity
## plus a pull toward its place that grows with the distance, never more than
## its own top speed; what it wants is reached within its acceleration, and a
## step to the side of the way it faces is slower. So a unit in place walks
## with the squad, one that trails hurries as far as it can, and none circles.
##
## No step may end on ground another footprint covers. Units step in turn,
## squad by squad and front first, seeing where friends already went:
##   - blocked, a unit tries along what blocks it, then round it by up to a
##     quarter turn, on the side it is freer; near its place it waits instead;
##   - a friend in its way whose turn comes later gives way (`nudge`);
##   - two alike units of a squad in each other's way trade places when that
##     shortens their ways together (`_trade`), so nobody has to pass; in a
##     column the nearest takes the frontmost free place (`_close_up`);
##   - units out of sight of their place queue along their anchor's trail
##     (`_queue`).
## Enemies are seen where they stood when the tick began, with room for the
## step they may still take. So neither side's order matters (GDD 02 §2.4), and
## two enemies never end on one spot.
##
## Units that already overlap (deployed or pushed onto each other) may only
## step apart, and do.

const STEER: Array[int] = [Fixed.ANGLE_FULL / 12, Fixed.ANGLE_FULL / 6, Fixed.ANGLE_QUARTER]
## A sort key holds a distance above a place in the layout.
const PLACE_BITS: int = 16
const PLACE_MASK: int = (1 << PLACE_BITS) - 1
## Too little to step aside for, metres.
const ASIDE: int = Fixed.ONE / 256

## Steps refused because a footprint stood there, last run (tests, profiling).
var refused: int = 0

# Scratch of one run.
var _x: PackedInt64Array
var _y: PackedInt64Array
var _x0: PackedInt64Array
var _y0: PackedInt64Array
var _half := PackedInt64Array()
var _shape := PackedInt64Array()
var _facing: PackedInt64Array
var _top := PackedInt64Array()
var _squad := PackedInt64Array()  # squad row
var _side := PackedInt64Array()   # player, -1 = not on the field
var _air := PackedInt64Array()
var _slack := PackedInt64Array()
# 1 for a side whose frame is turned half round, else 0. A unit exactly on the
# edge of two cells stands on the farther one in its side's own frame, so the
# cell under it is read this much nearer the map's corner.
var _edge := PackedInt64Array()
var _all_square: bool = true
var _head := PackedInt32Array()
var _next := PackedInt32Array()
var _bucket := PackedInt32Array()
var _cell: int = 0
var _cols: int = 0
var _rows: int = 0
var _gx := PackedInt64Array()
var _gy := PackedInt64Array()
var _ux := PackedInt64Array()
var _uy := PackedInt64Array()
# Where a unit that can't see its place walks for now (-1: it sees it).
var _via_x := PackedInt64Array()
var _via_y := PackedInt64Array()
# Two unit rows each: who trades places this tick.
var _trades := PackedInt64Array()
var _traded := {}
var _nudge_x := PackedInt64Array()
var _nudge_y := PackedInt64Array()
# Neighbours of the unit stepping now: friends and enemies, each in the order
# of the unit table. The grid finds them from the map's corner, and who is
# named first in a unit's way must not depend on that (GDD 02 §2.4).
var _near := PackedInt64Array()
var _foes := PackedInt64Array()
var _blocker: int = -1
# MotionRules.shuffle and trade, where no rules are at hand.
var _shuffle: int = 0
var _trade_by: int = 0
# Whether one of them may overlap it already.
var _touches: bool = false


## `went`: how far each anchor went along its heading this tick (SquadMarch).
func run(state: BattleState, went: PackedInt64Array, movement: MovementSystem) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var n := u.count()
	refused = 0
	_x = u.take_column(&"x")
	_y = u.take_column(&"y")
	_facing = u.take_column(&"facing")
	_x0 = _x.duplicate()
	_y0 = _y.duplicate()
	var vx: PackedInt64Array = u.take_column(&"vx")
	var vy: PackedInt64Array = u.take_column(&"vy")
	var speed: PackedInt64Array = u.take_column(&"speed")
	var moving: PackedByteArray = u.take_column(&"moving")
	moving.fill(0)
	_prepare(state, movement, n)
	var flat := r.elev.is_empty()
	var level := PackedInt64Array()
	if not flat:
		level.resize(n)
		for row in n:
			level[row] = Elevation.level_at(r, _x[row] - _edge[row], _y[row] - _edge[row])
	var fpos := u.fpos
	var fx := u.fx
	var fy := u.fy
	for srow in sq.count():
		if not sq.is_active(srow) or sq.alive[srow] == 0:
			continue
		var all := SquadLayout.of(state, srow)
		var rows: PackedInt64Array = all[SquadLayout.ROWS]
		var pts: PackedInt64Array = all[SquadLayout.POINTS]
		var ways: PackedInt64Array = all[SquadLayout.WAYS]
		var lane := KnownGround.body_lane(state, srow)
		var trail: PackedInt64Array = state.trails.get(sq.id_at(srow), PackedInt64Array())
		if not all[SquadLayout.OPEN]:
			rows = _close_up(state, rows, pts)
		var step := went[srow]
		for i in rows.size():
			var row := rows[i]
			var own := fpos[row] == FiringPositions.HAS
			_gx[row] = fx[row] if own else pts[2 * i]
			_gy[row] = fy[row] if own else pts[2 * i + 1]
			# A firing position stays where it is while the squad walks.
			_ux[row] = 0 if own else ways[2 * i]
			_uy[row] = 0 if own else ways[2 * i + 1]
		rows = _queue(state, srow, rows, lane, trail)
		for row in rows:
			_step(state, srow, row, _gx[row], _gy[row], Fixed.mul(_ux[row], step) if step != 0 else 0, Fixed.mul(_uy[row], step) if step != 0 else 0, lane, vx, vy, moving, level)
			speed[row] = Fixed.length(vx[row], vy[row])
	_clear_grid()
	if not _trades.is_empty():
		var slot: PackedInt64Array = u.take_column(&"slot")
		for k in range(0, _trades.size(), 2):
			var mine := slot[_trades[k]]
			slot[_trades[k]] = slot[_trades[k + 1]]
			slot[_trades[k + 1]] = mine
		u.put_column(&"slot", slot)
	u.put_column(&"x", _x)
	u.put_column(&"y", _y)
	u.put_column(&"facing", _facing)
	u.put_column(&"vx", vx)
	u.put_column(&"vy", vy)
	u.put_column(&"speed", speed)
	u.put_column(&"moving", moving)
	if not flat:
		movement._falls(state, level)


## Everything a step reads of the other units, in columns by unit row.
func _prepare(state: BattleState, movement: MovementSystem, n: int) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	_half.resize(n)
	_shape.resize(n)
	_top.resize(n)
	_side.resize(n)
	_squad.resize(n)
	_air.resize(n)
	_slack.resize(n)
	_edge.resize(n)
	_nudge_x.resize(n)
	_nudge_y.resize(n)
	_side.fill(-1)
	_air.fill(0)
	_gx.resize(n)
	_gy.resize(n)
	_ux.resize(n)
	_uy.resize(n)
	_via_x.resize(n)
	_via_y.resize(n)
	_trades.resize(0)
	_traded.clear()
	_nudge_x.fill(0)
	_nudge_y.fill(0)
	_all_square = true
	_shuffle = r.motion.shuffle
	_trade_by = r.motion.trade
	var hp := u.hp
	var tmpl := u.tmpl
	var widest := Fixed.ONE
	var fastest := 0
	for srow in sq.count():
		if not sq.is_active(srow):
			continue
		var player := sq.player[srow]
		var air := Altitude.level(state, srow) if r.alt_on else 0
		var edge := int(r.turned(player))
		var slack := GapCheck.slack(r, r.sq_foot[sq.tmpl[srow]])
		var last := -1
		var half := 0
		var shape := 0
		for row in Centroids.units_of(state, srow):
			if hp[row] <= 0:
				continue
			var t := tmpl[row]
			if t != last:
				last = t
				half = r.ut_foot[t] / 2
				shape = r.ut_foot_shape[t]
				_all_square = _all_square and shape == Footprint.SQUARE
				widest = maxi(widest, 2 * Footprint.reach(shape, half))
			_half[row] = half
			_slack[row] = slack
			_edge[row] = edge
			_shape[row] = shape
			_side[row] = player
			_squad[row] = srow
			_air[row] = air
			var top := movement._unit_max_speed(state, srow, row, r.ut_movement[t], r.feature_at(_x[row] - edge, _y[row] - edge))
			_top[row] = top
			fastest = maxi(fastest, top)
	# Buckets wide enough that whatever a step can meet is in the next one.
	_cell = widest + 2 * fastest + 1
	_cols = Fixed.from_int(r.width) / _cell + 1
	_rows = Fixed.from_int(r.height) / _cell + 1
	if _head.size() != _cols * _rows:
		_head.resize(_cols * _rows)
		_head.fill(-1)
	_next.resize(n)
	_bucket.resize(n)
	_bucket.fill(-1)
	for row in n:
		if _side[row] >= 0:
			_put(row, _bucket_of(_x[row], _y[row]))


func _bucket_of(x: int, y: int) -> int:
	return clampi(y / _cell, 0, _rows - 1) * _cols + clampi(x / _cell, 0, _cols - 1)


func _put(row: int, b: int) -> void:
	_bucket[row] = b
	_next[row] = _head[b]
	_head[b] = row


func _move_to(row: int, x: int, y: int) -> void:
	_x[row] = x
	_y[row] = y
	var b := _bucket_of(x, y)
	var old := _bucket[row]
	if b == old:
		return
	if _head[old] == row:
		_head[old] = _next[row]
	else:
		var k := _head[old]
		while _next[k] != row:
			k = _next[k]
		_next[k] = _next[row]
	_put(row, b)


func _clear_grid() -> void:
	for b in _bucket:
		if b >= 0:
			_head[b] = -1


## One unit's tick.
func _step(state: BattleState, srow: int, row: int, gx: int, gy: int, sx: int, sy: int, lane: RouteLane, vx: PackedInt64Array, vy: PackedInt64Array, moving: PackedByteArray, level: PackedInt64Array) -> void:
	var r := state.rules
	var sq := state.squads
	var x := _x[row]
	var y := _y[row]
	var profile := r.ut_movement[state.units.tmpl[row]]
	var dx := gx - x
	var dy := gy - y
	var walking := sx != 0 or sy != 0
	var nudged := _nudge_x[row] != 0 or _nudge_y[row] != 0
	if not walking and not nudged and dx == 0 and dy == 0:
		vx[row] = 0
		vy[row] = 0
		_settle(state, srow, row, profile)
		return
	var top := _top[row]
	var accel := r.mv_accel[profile]
	var dist := Fixed.length(dx, dy)
	_gather(row, top)
	var apart := _apart(row) if _touches else PackedInt64Array()
	# What it wants: (wx, wy), and the heading of it.
	var wx := 0
	var wy := 0
	var direct := true
	if not apart.is_empty():
		wx = Fixed.mul(apart[0], top)
		wy = Fixed.mul(apart[1], top)
	elif nudged:
		var l := maxi(Fixed.length(_nudge_x[row], _nudge_y[row]), 1)
		wx = Fixed.mul_ratio(_nudge_x[row], top, l)
		wy = Fixed.mul_ratio(_nudge_y[row], top, l)
	else:
		var pull := Fixed.mul(dist, r.motion.pull)
		if not walking:
			# Stops where it belongs: no faster than it can brake from.
			pull = mini(maxi(pull, r.motion.creep), Fixed.isqrt(2 * accel * dist))
		pull = mini(mini(pull, dist), top)
		direct = _via_x[row] < 0
		if direct:
			if dist > 0:
				wx = sx + Fixed.mul_ratio(dx, pull, dist)
				wy = sy + Fixed.mul_ratio(dy, pull, dist)
			else:
				wx = sx
				wy = sy
		else:
			dx = _via_x[row] - x
			dy = _via_y[row] - y
			var l := Fixed.length(dx, dy)
			var go := mini(pull + Fixed.length(sx, sy), top)
			if l > 0:
				wx = Fixed.mul_ratio(dx, go, l)
				wy = Fixed.mul_ratio(dy, go, l)
	var want := Fixed.length(wx, wy)
	if want > top:
		wx = Fixed.mul_ratio(wx, top, want)
		wy = Fixed.mul_ratio(wy, top, want)
		want = top
	if not level.is_empty() and want > 0:
		var gain := Elevation.level_at(r, _in_x(r, x - _edge[row] + Fixed.mul_ratio(wx, Fixed.ONE, want)), _in_y(r, y - _edge[row] + Fixed.mul_ratio(wy, Fixed.ONE, want))) - level[row]
		if gain > 0:
			var pct := Elevation.uphill_pct(r, gain)
			top = Fixed.round_div(top * pct, 100)
			wx = Fixed.round_div(wx * pct, 100)
			wy = Fixed.round_div(wy * pct, 100)
			want = Fixed.round_div(want * pct, 100)
	var shuffle := not walking and direct and dist <= r.motion.shuffle
	if want > 0:
		# Slower to the side of the way it faces and backwards.
		var along := Fixed.mul_ratio(wx, Fixed.fcos(_facing[row]), want) + Fixed.mul_ratio(wy, Fixed.fsin(_facing[row]), want)
		var pct := r.motion.side_pct + Fixed.mul(100 - r.motion.side_pct, maxi(along, 0))
		if pct < 100:
			wx = wx * pct / 100
			wy = wy * pct / 100
			want = want * pct / 100
	# The change it can make in a tick.
	var nx := wx - vx[row]
	var ny := wy - vy[row]
	var change := Fixed.length(nx, ny)
	if change > accel:
		nx = Fixed.mul_ratio(nx, accel, change)
		ny = Fixed.mul_ratio(ny, accel, change)
	nx += vx[row]
	ny += vy[row]
	var pace := Fixed.length(nx, ny)
	if pace > top:
		nx = Fixed.mul_ratio(nx, top, pace)
		ny = Fixed.mul_ratio(ny, top, pace)
	# Close enough to stand on it.
	if not walking and not nudged and apart.is_empty() and direct and dist <= maxi(2 * accel, MovementSystem.unit_arrive(r)) \
			and dist <= top and pace <= 3 * accel and _free(r, lane, row, gx, gy):
		_move_to(row, gx, gy)
		vx[row] = 0
		vy[row] = 0
		_settle(state, srow, row, profile)
		return
	_blocker = -1
	if (nx == 0 and ny == 0) or not _free(r, lane, row, x + nx, y + ny):
		var go := _way(state, lane, row, x, y, nx, ny, wx, wy, want, accel, gx, gy, not walking and direct and dist <= r.motion.steer and not nudged)
		nx = go[0]
		ny = go[1]
	vx[row] = nx
	vy[row] = ny
	if nx == 0 and ny == 0:
		if want == 0 or not walking:
			_settle(state, srow, row, profile)
		else:
			_facing[row] = MovementSystem._turn(_facing[row], Fixed.atan2(wy, wx), r.mv_turn[profile])
		return
	_move_to(row, x + nx, y + ny)
	moving[row] = 1
	if shuffle:
		_settle(state, srow, row, profile)
	else:
		_facing[row] = MovementSystem._turn(_facing[row], Fixed.atan2(ny, nx), r.mv_turn[profile])


## The velocity a unit takes that can't take the one it has come to (nx, ny):
## along what blocks it, else round it; [0, 0] when nothing is free. Read right
## after the _free that refused it: `_blocker` is who stands there.
func _way(state: BattleState, lane: RouteLane, row: int, x: int, y: int, nx: int, ny: int, wx: int, wy: int, want: int, accel: int, gx: int, gy: int, waits: bool) -> PackedInt64Array:
	var r := state.rules
	if want <= 0:
		return PackedInt64Array([0, 0])
	var first := _blocker
	refused += 1
	if first >= 0 and _side[first] == _side[row]:
		_push(row, first, wx, wy, want)
		_trade(state, row, first)
	var here := Fixed.distance(x, y, gx, gy)
	# Along the wall or the footprint, the longer way first.
	var level_first := absi(nx) >= absi(ny)
	for k in 2:
		var tx := nx if (k == 0) == level_first else 0
		var ty := 0 if (k == 0) == level_first else ny
		_blocker = -1
		if (tx != 0 or ty != 0) and absi(tx) + absi(ty) > want / 8 and _free(r, lane, row, x + tx, y + ty):
			if not waits or Fixed.distance(x + tx, y + ty, gx, gy) < here:
				return PackedInt64Array([tx, ty])
		if (tx != 0 or ty != 0) and _blocker >= 0 and _blocker != first and _side[_blocker] == _side[row]:
			_push(row, _blocker, tx, ty, absi(tx) + absi(ty))
	var ux := Fixed.div(wx, want)
	var uy := Fixed.div(wy, want)
	if first < 0:
		# A corner it clips: the middle of the cell it is going into always
		# fits, so it steps over to that line and goes on.
		var into := lane.cell(x + ux, y + uy)
		var mid := lane.point(into if lane.costs[into] > 0 else lane.cell(x, y))
		var aside := Fixed.mul(mid[1] - y, ux) - Fixed.mul(mid[0] - x, uy)
		var go := clampi(aside, -want, want)
		if absi(go) > ASIDE and _free(r, lane, row, x - Fixed.mul(uy, go), y + Fixed.mul(ux, go)):
			return PackedInt64Array([-Fixed.mul(uy, go), Fixed.mul(ux, go)])
		if absi(go) > ASIDE and _blocker >= 0 and _side[_blocker] == _side[row]:
			_push(row, _blocker, -Fixed.mul(uy, go), Fixed.mul(ux, go), absi(go))
			return PackedInt64Array([0, 0])
	if waits:
		return PackedInt64Array([0, 0])
	# Round it: on the side away from its middle, else on the right.
	var hand := 1
	if first >= 0 and (_x[first] - x) * wy - (_y[first] - y) * wx < 0:
		hand = -1
	for turn in STEER:
		for side in 2:
			var a := turn * hand * (1 if side == 0 else -1)
			var c := Fixed.fcos(a)
			var s := Fixed.fsin(a)
			var hx := Fixed.mul(ux, c) - Fixed.mul(uy, s)
			var hy := Fixed.mul(uy, c) + Fixed.mul(ux, s)
			var carried := maxi(Fixed.mul(nx, hx) + Fixed.mul(ny, hy), 0)
			var go := mini(want, maxi(carried, accel))
			var tx := Fixed.mul(hx, go)
			var ty := Fixed.mul(hy, go)
			if (tx != 0 or ty != 0) and _free(r, lane, row, x + tx, y + ty):
				return PackedInt64Array([tx, ty])
	return PackedInt64Array([0, 0])


## Asks friend `b` to get out of `a`'s way: aside when it stands beside the way
## (wx, wy; `want` long), on when it is ahead; one of the squad that is
## going that way already does better on its own way, round a corner say. Heeded
## if its turn is yet to come: only who has less way left may ask.
func _push(a: int, b: int, wx: int, wy: int, want: int) -> void:
	var ox := _x[b] - _x[a]
	var oy := _y[b] - _y[a]
	var along := Fixed.mul_ratio(ox, wx, want) + Fixed.mul_ratio(oy, wy, want)
	var px := ox - Fixed.mul_ratio(wx, along, want)
	var py := oy - Fixed.mul_ratio(wy, along, want)
	var beside := Fixed.length(px, py) > absi(along)
	if not beside and _squad[a] == _squad[b]:
		var tx := (_via_x[b] if _via_x[b] >= 0 else _gx[b]) - _x[b]
		var ty := (_via_y[b] if _via_x[b] >= 0 else _gy[b]) - _y[b]
		if Fixed.length(tx, ty) > _shuffle and Fixed.mul(tx, wx) + Fixed.mul(ty, wy) > 0:
			return
	if not beside and _squad[a] != _squad[b]:
		# Another squad's stands in its place and would come back to it: aside,
		# to the side it is on already.
		beside = true
		if px == 0 and py == 0:
			px = -wy
			py = wx
	_nudge_x[b] = px if beside else wx
	_nudge_y[b] = py if beside else wy


## In a column the units close up like a queue: front to back, a place nobody
## stands on goes to the nearest alike unit from farther back, which hands its
## own on, when that makes the longer of their two walks shorter. Otherwise
## units knot up at a gap: each waits for a place that is behind another. Returns the units in the order of the places.
func _close_up(state: BattleState, rows: PackedInt64Array, pts: PackedInt64Array) -> PackedInt64Array:
	var u := state.units
	var out := rows.duplicate()
	var slot := PackedInt64Array()
	for i in out.size() - 1:
		var a := out[i]
		var dx := _x[a] - pts[2 * i]
		var dy := _y[a] - pts[2 * i + 1]
		var far := Fixed.length(dx, dy)
		if far <= Fixed.ONE or u.fpos[a] == FiringPositions.HAS:
			continue
		var best := far - _trade_by
		var who := -1
		for j in range(i + 1, out.size()):
			var b := out[j]
			dx = absi(_x[b] - pts[2 * i])
			dy = absi(_y[b] - pts[2 * i + 1])
			if dx >= best or dy >= best or u.tmpl[a] != u.tmpl[b] or u.weapon[a] != u.weapon[b] or u.fpos[b] == FiringPositions.HAS:
				continue
			var near := Fixed.length(dx, dy)
			if near < best and Fixed.distance(_x[a], _y[a], pts[2 * j], pts[2 * j + 1]) < maxi(far, Fixed.distance(_x[b], _y[b], pts[2 * j], pts[2 * j + 1])) - _trade_by:
				best = near
				who = j
		if who >= 0:
			if slot.is_empty():
				slot = u.slot.duplicate()
			var mine := slot[a]
			slot[a] = slot[out[who]]
			slot[out[who]] = mine
			out[i] = out[who]
			out[who] = a
	if not slot.is_empty():
		u.take_column(&"slot")
		u.put_column(&"slot", slot)
	return out


func _trade(state: BattleState, a: int, b: int) -> void:
	var u := state.units
	if u.squad[a] != u.squad[b] or u.tmpl[a] != u.tmpl[b] or u.weapon[a] != u.weapon[b] or _traded.has(a) or _traded.has(b) \
			or u.fpos[a] == FiringPositions.HAS or u.fpos[b] == FiringPositions.HAS:
		return
	var now := Fixed.distance(_x[a], _y[a], _gx[a], _gy[a]) + Fixed.distance(_x[b], _y[b], _gx[b], _gy[b])
	var then := Fixed.distance(_x[a], _y[a], _gx[b], _gy[b]) + Fixed.distance(_x[b], _y[b], _gx[a], _gy[a])
	if then + _trade_by < now:
		_traded[a] = true
		_traded[b] = true
		_trades.append(a)
		_trades.append(b)


## Units that can't see their place, for walls between, walk the way their
## anchor came: each to the point of it nearest the anchor that it sees. They
## go as a queue, in as many files as the squad needs in a gap: the one with
## the least way left first, the next to a point behind it, or they would all
## press for one spot and lock in an arch before a door. Returns the units in
## the order they step: the least way from the anchor first, so whoever is in a
## gap goes on and those behind make room for it.
func _queue(state: BattleState, srow: int, rows: PackedInt64Array, lane: RouteLane, trail: PackedInt64Array) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	# Way left to the anchor, then place in the layout, as one number.
	var order := PackedInt64Array()
	var hidden := PackedInt64Array()
	for i in rows.size():
		var row := rows[i]
		_via_x[row] = -1
		if lane.sees(_x[row], _y[row], _gx[row], _gy[row]):
			order.append((Fixed.distance(_x[row], _y[row], sq.ax[srow], sq.ay[srow]) << PLACE_BITS) | i)
		else:
			hidden.append(i)
	if hidden.is_empty():
		return _in_order(order, rows)
	var way := PackedInt64Array([sq.ax[srow], sq.ay[srow]])
	if trail.is_empty():
		# No corner yet: it came the way it faces (SquadLayout).
		var far := MovementSystem.coherency_m(state, srow)
		way.append(way[0] - Fixed.mul(Fixed.fcos(sq.facing[srow]), far))
		way.append(way[1] - Fixed.mul(Fixed.fsin(sq.facing[srow]), far))
	else:
		way.append_array(trail)
	var length := 0
	for k in range(2, way.size(), 2):
		length += Fixed.distance(way[k - 2], way[k - 1], way[k], way[k + 1])
	var queue := PackedInt64Array()
	var sees_at := {}
	for i in hidden:
		var row := rows[i]
		var back := 0
		while back <= length:
			var p := _along(way, back)
			if lane.sees(_x[row], _y[row], p[0], p[1]):
				_via_x[row] = p[0]
				_via_y[row] = p[1]
				queue.append(((back + Fixed.distance(_x[row], _y[row], p[0], p[1])) << PLACE_BITS) | i)
				sees_at[i] = back
				break
			back += Fixed.ONE
		if _via_x[row] < 0:
			# Off the way altogether: the route planner brings it back.
			var leg := r.routes.lane_leg(r, r.sq_route_class[sq.tmpl[srow]], lane, lane, _x[row], _y[row], way[0], way[1])
			_via_x[row] = leg[0] if not leg.is_empty() else way[0]
			_via_y[row] = leg[1] if not leg.is_empty() else way[1]
			order.append(((length + Fixed.distance(_x[row], _y[row], way[0], way[1])) << PLACE_BITS) | i)
	queue.sort()
	var foot := r.sq_foot[sq.tmpl[srow]]
	var files := GapCheck.files(r, foot, sq.alive[srow], MovementSystem.coherency_m(state, srow))
	for k in queue.size():
		var i := queue[k] & PLACE_MASK
		var row := rows[i]
		order.append(queue[k])
		if k < files:
			continue
		var behind := (queue[k - files] >> PLACE_BITS) + foot + r.motion.rank_gap
		if behind > sees_at[i]:
			var p := _along(way, behind)
			if lane.sees(_x[row], _y[row], p[0], p[1]):
				_via_x[row] = p[0]
				_via_y[row] = p[1]
	return _in_order(order, rows)


static func _in_order(order: PackedInt64Array, rows: PackedInt64Array) -> PackedInt64Array:
	order.sort()
	var out := PackedInt64Array()
	for o in order:
		out.append(rows[o & PLACE_MASK])
	return out


## The point `back` metres down a way of points, or its end.
static func _along(way: PackedInt64Array, back: int) -> PackedInt64Array:
	for k in range(2, way.size(), 2):
		var long := Fixed.distance(way[k - 2], way[k - 1], way[k], way[k + 1])
		if back <= long and long > 0:
			return PackedInt64Array([way[k - 2] + Fixed.mul_ratio(way[k] - way[k - 2], back, long),
				way[k - 1] + Fixed.mul_ratio(way[k + 1] - way[k - 1], back, long)])
		back -= long
	return way.slice(way.size() - 2)


## A unit in its place looks where its place in the squad looks, or toward the
## squad it fights when its weapon can't swing all round.
func _settle(state: BattleState, srow: int, row: int, profile: int) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var look := (sq.facing[srow] + r.sq_looks[sq.tmpl[srow]][u.slot[row]]) & Fixed.ANGLE_MASK
	if r.has_arcs and sq.engaged[srow] >= 0 and u.weapon[row] >= 0 and Muzzle.arc(r, u.tmpl[row], u.weapon[row]) < Fixed.ANGLE_FULL:
		var foe := sq.row_of(sq.engaged[srow])
		if foe >= 0 and sq.is_active(foe):
			look = Muzzle.facing_to(r, u.tmpl[row], _x[row], _y[row], sq.cx[foe], sq.cy[foe])
	if look != _facing[row]:
		_facing[row] = MovementSystem._turn(_facing[row], look, r.mv_turn[profile])


# --- footprints --------------------------------------------------------------

## The units a step of `top` could meet.
func _gather(row: int, top: int) -> void:
	_near.resize(0)
	_foes.resize(0)
	_touches = not _all_square
	var half := _half[row]
	var x := _x[row]
	var y := _y[row]
	var cx := clampi(x / _cell, 0, _cols - 1)
	var cy := clampi(y / _cell, 0, _rows - 1)
	var mine := Footprint.reach(_shape[row], _half[row]) + top
	for by in range(maxi(cy - 1, 0), mini(cy + 2, _rows)):
		for bx in range(maxi(cx - 1, 0), mini(cx + 2, _cols)):
			var k := _head[by * _cols + bx]
			while k >= 0:
				if k != row and _air[k] == _air[row]:
					var lim := mine + _half[k] + _top[k]
					if _shape[k] != Footprint.SQUARE:
						lim += _half[k]
					var dx := absi(_x[k] - x)
					var dy := absi(_y[k] - y)
					if dx < lim and dy < lim:
						if _side[k] == _side[row]:
							_near.append(k)
						else:
							_foes.append(k)
						if dx < half + _half[k] and dy < half + _half[k]:
							_touches = true
				k = _next[k]
	if _near.size() > 1:
		_near.sort()
	if _foes.size() > 1:
		_foes.sort()


## True if the unit may stand at (nx, ny); else _blocker is who stands there
## (-1: the ground).
func _free(r: BattleRules, lane: RouteLane, row: int, nx: int, ny: int) -> bool:
	_blocker = -1
	var ha := _half[row]
	if nx < 0 or ny < 0 or nx >= Fixed.from_int(r.width) or ny >= Fixed.from_int(r.height):
		return false
	var x := _x[row]
	var y := _y[row]
	# Ground it can't stand on is only ever left.
	if not lane.fits(nx, ny, _slack[row]) and lane.fits(x, y, _slack[row]):
		return false
	for k in _near:
		if _all_square:
			var lim := ha + _half[k]
			var dx := absi(_x[k] - nx)
			var dy := absi(_y[k] - ny)
			if dx < lim and dy < lim:
				var ox := absi(_x[k] - x)
				var oy := absi(_y[k] - y)
				if ox < lim and oy < lim and maxi(dx, dy) > maxi(ox, oy):
					continue
				_blocker = k
				return false
		elif _over(row, k, nx, ny) and not (_over(row, k, x, y) and Fixed.distance(nx, ny, _x[k], _y[k]) > Fixed.distance(x, y, _x[k], _y[k])):
			_blocker = k
			return false
	for k in _foes:
		# Where it stood, and the step it may still take.
		var lim := ha + _half[k] + _top[k]
		var dx := absi(_x0[k] - nx)
		var dy := absi(_y0[k] - ny)
		if dx < lim and dy < lim and (dx < absi(_x0[k] - x) or dy < absi(_y0[k] - y)):
			_blocker = k
			return false
	return true


func _over(row: int, k: int, x: int, y: int) -> bool:
	return Footprint.overlap(_shape[row], _half[row], _facing[row], _shape[k], _half[k], _facing[k], _x[k] - x, _y[k] - y)


## The way out for a unit that overlaps others: a direction, or empty. Two on
## one spot part along the later one's right.
func _apart(row: int) -> PackedInt64Array:
	var ox := 0
	var oy := 0
	var found := false
	for k in _near + _foes:
		if _over(row, k, _x[row], _y[row]):
			found = true
			var dx := _x[row] - _x[k]
			var dy := _y[row] - _y[k]
			var l := Fixed.length(dx, dy)
			if l == 0:
				dx = -Fixed.fsin(_facing[row])
				dy = Fixed.fcos(_facing[row])
				l = Fixed.ONE
			ox += Fixed.div(dx, l)
			oy += Fixed.div(dy, l)
	if not found:
		return PackedInt64Array()
	var total := Fixed.length(ox, oy)
	if total == 0:
		return PackedInt64Array([-Fixed.fsin(_facing[row]), Fixed.fcos(_facing[row])])
	return PackedInt64Array([Fixed.div(ox, total), Fixed.div(oy, total)])


static func _in_x(r: BattleRules, x: int) -> int:
	return clampi(x, 0, Fixed.from_int(r.width) - 1)


static func _in_y(r: BattleRules, y: int) -> int:
	return clampi(y, 0, Fixed.from_int(r.height) - 1)
