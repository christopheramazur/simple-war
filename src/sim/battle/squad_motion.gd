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
##     shortens their ways together, or the longer of them when one is home
##     already (`_trade`), so nobody has to pass; in a
##     column the nearest takes the frontmost free place (`_close_up`);
##   - units out of sight of their place queue along their anchor's trail
##     (`_queue`).
##   - one of another squad on a collision course, up to `look` ahead, is
##     passed on the side it is already on, else on the right (`_dodge`). Both
##     work out the same side, so they part instead of mirroring each other;
##   - a unit standing in its own place steps aside for one that passes, not
##     for one that wants the same place.
##
## Enemies are seen where they stood when the tick began, with room for the
## step they may still take. So neither side's order matters (GDD 02 §2.4), and
## two enemies never end on one spot.
##
## Where the ways of two such enemies cross, the one that has the other on its
## right leaves room for the other's step, and the other need not (`_room`): the
## rule reads the same turned half round, so it favours no side.
##
## With bodies.blocking, what enemies do when they meet is BodyRules' table.
## Units then step by weight band, the heaviest of both sides first: a heavy
## unit asks the lighter enemy in its way to move (`_shove`), that one is moved
## when its band's turn comes (`_give_ground`), and the heavy one walks into the
## room the tick after. A light unit sees where the heavy one now stands. So a
## heavy and a light body have an order that no side decides.
##
## A body of several parts (BodyPlan, sw-ln92.5) has its other parts in the same
## columns, in rows past the unit table's, so everyone meets them like any
## body. A chain's first part steps only where the parts it drags meet nobody
## (`_tail_free`), and they follow (`_drag`); loose parts walk to their places
## after their first part (`_part_step`), which slows for the one farthest from
## its place. Only ever the unit itself is shoved or trades places: a heavy
## enemy walks round a chain's parts, and moves loose ones aside.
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
# How near each of _foes the unit may come: the two halves and `_room`.
var _foe_lim := PackedInt64Array()
# 1 where the unit may slide along that enemy (_slides).
var _foe_slides := PackedByteArray()
var _blocker: int = -1
# Weight band by unit, all 0 without bodies.blocking.
var _band := PackedInt64Array()
var _bodies: BodyRules = null  # null without bodies.blocking
# Velocities when the tick began, and where each unit wants to go: a direction
# of any length, (0, 0) = it means to stay.
var _vx0: PackedInt64Array
var _vy0: PackedInt64Array
var _will_x := PackedInt64Array()
var _will_y := PackedInt64Array()
# Per squad row: units of other squads its own may run into.
var _watched: Array[PackedInt64Array] = []
# Shoves asked for: the way ahead of who pushes and the way aside, summed, and
# how far from the pusher.
var _ahead_x := PackedInt64Array()
var _ahead_y := PackedInt64Array()
var _aside_x := PackedInt64Array()
var _aside_y := PackedInt64Array()
var _pushed := {}  # unit row -> metres from who pushes, fixed
# MotionRules.shuffle and trade, where no rules are at hand.
var _shuffle: int = 0
var _trade_by: int = 0
# Whether one of them may overlap it already.
var _touches: bool = false
# Bodies of several parts: unit rows in the table, and per row past it its unit.
var _units: int = 0
var _movement: MovementSystem
var _owner := PackedInt64Array()
# Unit row -> its record (UnitBodies), plan and first part row.
var _body := {}
var _plan := {}
var _parts := {}
# Chains only: unit row -> per part [_near, _foes, _foe_lim, _foe_slides].
var _tail := {}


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
	_vx0 = vx.duplicate()
	_vy0 = vy.duplicate()
	_prepare(state, movement, n)
	if r.has_plans:
		_add_parts(state, n)
	var flat := r.elev.is_empty()
	var level := PackedInt64Array()
	if not flat:
		level.resize(n)
		for row in n:
			level[row] = Elevation.level_at(r, _x[row] - _edge[row], _y[row] - _edge[row])
	var fpos := u.fpos
	var fx := u.fx
	var fy := u.fy
	# Squads on their way step before those that stand, so a stander asked to
	# step aside still has its turn.
	var walkers := PackedInt64Array()
	var standers := PackedInt64Array()
	var turns := {}  # squad row -> its unit rows in the order they step
	var home := {}  # unit rows that stand in their places: they step last
	var lanes := {}
	for srow in sq.count():
		if not sq.is_active(srow) or sq.alive[srow] == 0:
			continue
		if sq.moving[srow] == 1:
			walkers.append(srow)
		else:
			standers.append(srow)
		var all := SquadLayout.of(state, srow)
		var rows: PackedInt64Array = all[SquadLayout.ROWS]
		var pts: PackedInt64Array = all[SquadLayout.POINTS]
		var ways: PackedInt64Array = all[SquadLayout.WAYS]
		var lane := KnownGround.body_lane(state, srow)
		var trail: PackedInt64Array = state.trails.get(sq.id_at(srow), PackedInt64Array())
		if not all[SquadLayout.OPEN]:
			rows = _close_up(state, rows, pts)
		for i in rows.size():
			var row := rows[i]
			var own := fpos[row] == FiringPositions.HAS
			_gx[row] = fx[row] if own else pts[2 * i]
			_gy[row] = fy[row] if own else pts[2 * i + 1]
			# A firing position stays where it is while the squad walks.
			_ux[row] = 0 if own else ways[2 * i]
			_uy[row] = 0 if own else ways[2 * i + 1]
			_will(row, sq.moving[srow] == 1)
		turns[srow] = _queue(state, srow, rows, lane, trail)
		_at_home(turns[srow], went[srow] == 0, home)
		if not _parts.is_empty():
			_parts_will(turns[srow])
		lanes[srow] = KnownGround.true_lane(state, srow)
	walkers.append_array(standers)
	_watch(state, walkers, turns, went)
	for band in _bands(walkers, turns):
		_give_ground(r, band, lanes, vx, vy, speed, moving)
		for stay in 2:
			for srow in walkers:
				var step := went[srow]
				for row: int in turns[srow]:
					if _band[row] != band or _pushed.has(row) or int(home.has(row)) != stay:
						continue
					_step(state, srow, row, _gx[row], _gy[row], Fixed.mul(_ux[row], step) if step != 0 else 0, Fixed.mul(_uy[row], step) if step != 0 else 0, lanes[srow], vx, vy, moving, level)
					speed[row] = Fixed.length(vx[row], vy[row])
					if _parts.has(row) and not _plan[row].chain:
						_parts_step(r, row, lanes[srow])
	_clear_grid()
	if r.has_plans:
		_keep_parts(state)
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
	_movement = movement
	_units = n
	_body.clear()
	_plan.clear()
	_parts.clear()
	_tail.clear()
	_owner.resize(n if r.has_plans else 0)
	if r.has_plans:
		for row in n:
			_owner[row] = row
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
	_bodies = r.bodies if r.bodies_block else null
	_band.resize(n)
	_band.fill(0)
	_will_x.resize(n)
	_will_y.resize(n)
	_will_x.fill(0)
	_will_y.fill(0)
	_ahead_x.resize(n)
	_ahead_y.resize(n)
	_aside_x.resize(n)
	_aside_y.resize(n)
	_pushed.clear()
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
				if r.has_plans and r.ut_plan[t] != null:
					for s in r.ut_plan[t].sizes:
						widest = maxi(widest, 2 * Footprint.reach(Footprint.SQUARE, s / 2))
			_half[row] = half
			if _bodies != null:
				_band[row] = r.ut_band[t]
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
	if row < _units and _parts.has(row):
		_drag(row, x, y)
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
	if want > 0 and apart.is_empty() and not nudged and not _watched[srow].is_empty() and (walking or dist > r.motion.steer):
		var passing := _dodge(state, row, srow, wx, wy, want, top)
		if not passing.is_empty():
			wx = passing[0]
			wy = passing[1]
			want = Fixed.length(wx, wy)
	if not level.is_empty() and want > 0:
		var gain := Elevation.level_at(r, _in_x(r, x - _edge[row] + Fixed.mul_ratio(wx, Fixed.ONE, want)), _in_y(r, y - _edge[row] + Fixed.mul_ratio(wy, Fixed.ONE, want))) - level[row]
		if gain > 0:
			var pct := Elevation.uphill_pct(r, gain, profile)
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
	var shoves := false
	if _bodies != null and want > 0 and not _foes.is_empty() and apart.is_empty():
		var pct := _shove(row, x + nx, y + ny, wx, wy, want)
		if pct < 100:
			shoves = true
			var most := top * pct / 100
			pace = Fixed.length(nx, ny)
			if pace > most:
				nx = Fixed.mul_ratio(nx, most, pace)
				ny = Fixed.mul_ratio(ny, most, pace)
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
		var go := PackedInt64Array()
		if shoves and _blocker >= 0 and _pushed.has(_blocker):
			# Up against who it shoves; it follows once there is room.
			go = _touch(r, lane, row, _blocker, nx, ny)
		if go.is_empty():
			go = _way(state, lane, row, x, y, nx, ny, wx, wy, want, accel, gx, gy, not walking and direct and dist <= r.motion.steer and not nudged)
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
	elif first >= 0 and _bodies != null and locked(first, row):
		return PackedInt64Array([0, 0])
	if waits and first >= 0 and _will_x[first] == 0 and _will_y[first] == 0 and not _taken(row, gx, gy):
		# Who blocks it is there to stay, and its place is free: round it.
		waits = false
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
	# An enemy of its own weight is where it stood when the tick began: it may
	# or may not have stepped, by which side it is on.
	var hand := 1
	var mx := 0
	var my := 0
	if first >= 0:
		var before := _side[first] != _side[row] and _band[first] == _band[row]
		mx = (_x0[first] if before else _x[first]) - x
		my = (_y0[first] if before else _y[first]) - y
	var off_x := mx
	var off_y := my
	if first >= 0:
		var ox := wx
		var oy := wy
		if _bodies != null and _side[first] != _side[row]:
			var l := Fixed.length(_will_x[first], _will_y[first])
			if l == 0:
				# Enemies stand together, so it is their squad's middle: judged
				# by each body in turn, a unit would go back and forth before a
				# line of them.
				mx = state.squads.cx[_squad[first]] - x
				my = state.squads.cy[_squad[first]] - y
			else:
				# Both on their way: read from the way they close on each other
				# (`_dodge`), or both could slide off to the same side for good.
				ox = Fixed.div(wx, want) - Fixed.div(_will_x[first], l)
				oy = Fixed.div(wy, want) - Fixed.div(_will_y[first], l)
		if Fixed.mul(mx, oy) - Fixed.mul(my, ox) < 0:
			hand = -1
	# Up against a body, exactly along its side: any other way round leads a
	# little into it.
	var tx := 0
	var ty := 0
	if first >= 0:
		var go := mini(want, maxi(Fixed.length(nx, ny), accel))
		if absi(off_x) >= absi(off_y):
			ty = go * hand * (1 if ux > 0 or (ux == 0 and off_x > 0) else -1)
		else:
			tx = -go * hand * (1 if uy > 0 or (uy == 0 and off_y > 0) else -1)
		if _free(r, lane, row, x + tx, y + ty):
			return PackedInt64Array([tx, ty])
		if _blocker >= 0 and _side[_blocker] == _side[row]:
			_push(row, _blocker, tx, ty, go)
	for turn in STEER:
		for side in 2:
			var a := turn * hand * (1 if side == 0 else -1)
			var c := Fixed.fcos(a)
			var s := Fixed.fsin(a)
			var hx := Fixed.mul(ux, c) - Fixed.mul(uy, s)
			var hy := Fixed.mul(uy, c) + Fixed.mul(ux, s)
			var carried := maxi(Fixed.mul(nx, hx) + Fixed.mul(ny, hy), 0)
			var go := mini(want, maxi(carried, accel))
			var ax := Fixed.mul(hx, go)
			var ay := Fixed.mul(hy, go)
			if (ax != 0 or ay != 0) and _free(r, lane, row, x + ax, y + ay):
				return PackedInt64Array([ax, ay])
	if (tx != 0 or ty != 0) and _free(r, lane, row, x - tx, y - ty):
		return PackedInt64Array([-tx, -ty])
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
	if _squad[a] != _squad[b] and _will_x[b] == 0 and _will_y[b] == 0 \
			and absi(_gx[a] - _x[b]) < _half[a] + _half[b] and absi(_gy[a] - _y[b]) < _half[a] + _half[b]:
		# It stands in its own place, and `a` wants to stand there: first come.
		return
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
	if b >= _units:
		return
	var u := state.units
	if u.squad[a] != u.squad[b] or u.tmpl[a] != u.tmpl[b] or u.weapon[a] != u.weapon[b] or _traded.has(a) or _traded.has(b) \
			or u.fpos[a] == FiringPositions.HAS or u.fpos[b] == FiringPositions.HAS:
		return
	var now_a := Fixed.distance(_x[a], _y[a], _gx[a], _gy[a])
	var now_b := Fixed.distance(_x[b], _y[b], _gx[b], _gy[b])
	var then_a := Fixed.distance(_x[a], _y[a], _gx[b], _gy[b])
	var then_b := Fixed.distance(_x[b], _y[b], _gx[a], _gy[a])
	# One that stands in its place hands it on and walks to the free one behind
	# it, when that makes the longer of the two walks shorter.
	var home := _will_x[b] == 0 and _will_y[b] == 0
	if then_a + then_b + _trade_by < now_a + now_b or (home and maxi(then_a, then_b) + _trade_by < maxi(now_a, now_b)):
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
			var leg := KnownGround.routes(state, sq.player[srow]).lane_leg(r, r.sq_route_class[sq.tmpl[srow]], lane, lane, _x[row], _y[row], way[0], way[1])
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


# --- other squads -------------------------------------------------------------

## Notes where a unit means to go: on with its squad, and to its place.
func _will(row: int, walking: bool) -> void:
	var dx := _gx[row] - _x0[row]
	var dy := _gy[row] - _y0[row]
	if walking:
		_will_x[row] = dx + 4 * _ux[row]
		_will_y[row] = dy + 4 * _uy[row]
	elif Fixed.length(dx, dy) > _shuffle:
		_will_x[row] = dx
		_will_y[row] = dy


## Notes which units stand in their places. They step after everyone, of any
## squad, that still has somewhere to go, so they can make room. So do those of
## a squad that only `waits`, for its stragglers or for a gap: they would hold
## up the very ones it waits for.
func _at_home(rows: PackedInt64Array, waits: bool, home: Dictionary) -> void:
	for row in rows:
		if (_will_x[row] == 0 and _will_y[row] == 0) or (waits and Fixed.distance(_x[row], _y[row], _gx[row], _gy[row]) <= _shuffle):
			home[row] = true


## The weight bands present, heaviest first.
func _bands(squads: PackedInt64Array, turns: Dictionary) -> Array:
	if _bodies == null:
		return [0]
	var out := {}
	for srow in squads:
		for row: int in turns[srow]:
			out[_band[row]] = true
	var bands := out.keys()
	bands.sort()
	bands.reverse()
	return bands


## For each squad the units of others it may run into (`_dodge`): friends not
## walking the way it walks, and enemies it sees that it would have to go
## round, near enough to matter.
func _watch(state: BattleState, squads: PackedInt64Array, turns: Dictionary, went: PackedInt64Array) -> void:
	var sq := state.squads
	var look := state.rules.motion.look
	_watched.clear()
	_watched.resize(sq.count())
	if look <= 0 or squads.size() < 2:
		return
	# The ground each squad stands on: left, top, right, bottom.
	var box := {}
	var busy := {}
	for srow in squads:
		var b := PackedInt64Array([1 << 40, 1 << 40, -(1 << 40), -(1 << 40)])
		for row: int in turns[srow]:
			b[0] = mini(b[0], _x0[row])
			b[1] = mini(b[1], _y0[row])
			b[2] = maxi(b[2], _x0[row])
			b[3] = maxi(b[3], _y0[row])
			if _will_x[row] != 0 or _will_y[row] != 0:
				busy[srow] = true
		box[srow] = b
	for a in squads:
		if not busy.has(a):
			continue
		var mine: PackedInt64Array = box[a]
		var bit := BattleSquads.bit(sq.player[a])
		var out := PackedInt64Array()
		for b in sq.count():
			if b == a or not box.has(b):
				continue
			var theirs: PackedInt64Array = box[b]
			if theirs[0] > mine[2] + look or theirs[2] < mine[0] - look or theirs[1] > mine[3] + look or theirs[3] < mine[1] - look:
				continue
			var foe := sq.player[a] != sq.player[b]
			if foe and (_bodies == null or sq.seen_by[b] & bit == 0):
				continue
			if not foe and went[a] > 0 and went[b] > 0:
				var dx := Fixed.mul(Fixed.fcos(sq.facing[a]), went[a]) - Fixed.mul(Fixed.fcos(sq.facing[b]), went[b])
				var dy := Fixed.mul(Fixed.fsin(sq.facing[a]), went[a]) - Fixed.mul(Fixed.fsin(sq.facing[b]), went[b])
				if Fixed.length(dx, dy) * 4 < went[a]:
					continue
			for row: int in turns[b]:
				if _x0[row] <= mine[2] + look and _x0[row] >= mine[0] - look and _y0[row] <= mine[3] + look and _y0[row] >= mine[1] - look:
					if not foe or _bodies.result(state.rules.sq_band[sq.tmpl[a]], _band[row], _will_x[row] != 0 or _will_y[row] != 0) == BodyRules.SOLID:
						out.append(row)
				if not _parts.is_empty() and _parts.has(row):
					for g in range(_parts[row], int(_parts[row]) + _plan[row].count()):
						if not foe or _bodies.result(state.rules.sq_band[sq.tmpl[a]], _band[g], _will_x[g] != 0 or _will_y[g] != 0) == BodyRules.SOLID:
							out.append(g)
		_watched[a] = out


## The way (wx, wy) bent to pass the unit it would run into first, or empty.
## Seen from either of the two the other lies on the same side of the way they
## close on each other, so each bends away from it and they part; dead ahead,
## both go to their right.
func _dodge(state: BattleState, row: int, srow: int, wx: int, wy: int, want: int, top: int) -> PackedInt64Array:
	var r := state.rules
	var look := r.motion.look
	var x := _x[row]
	var y := _y[row]
	var soonest := 1 << 40
	var bend := 0
	var bx := 0
	var by := 0
	for k in _watched[srow]:
		if _air[k] != _air[row]:
			continue
		var friend := _side[k] == _side[row]
		var px := (_x[k] if friend else _x0[k]) - x
		var py := (_y[k] if friend else _y0[k]) - y
		if absi(px) > look or absi(py) > look:
			continue
		var rx := wx - _vx0[k]
		var ry := wy - _vy0[k]
		var closing := px * rx + py * ry
		if closing <= 0:
			continue
		var fast := Fixed.length(rx, ry)
		if fast * 8 < want:
			continue
		var ticks := closing / (fast * fast)
		if ticks >= soonest:
			continue
		var miss := (px * ry - py * rx) / fast
		var clear := (_half[row] + _half[k]) * (absi(rx) + absi(ry)) / fast + r.motion.pass_gap
		if absi(miss) >= clear:
			continue
		soonest = ticks
		# Aside, away from it; half each when both can. Enemies that stand
		# are passed on one side of their squad, as in _way.
		var hand := -1 if miss < 0 else 1
		if not friend and _will_x[k] == 0 and _will_y[k] == 0:
			var mid := (state.squads.cx[_squad[k]] - x) * ry - (state.squads.cy[_squad[k]] - y) * rx
			hand = -1 if mid < 0 else 1
		bend = clear - hand * miss
		if friend and (_will_x[k] != 0 or _will_y[k] != 0):
			bend = (bend + 1) / 2
		bx = -Fixed.mul_ratio(ry, hand * Fixed.ONE, fast)
		by = Fixed.mul_ratio(rx, hand * Fixed.ONE, fast)
	if bend == 0:
		return PackedInt64Array()
	var aside := mini(bend / maxi(soonest, 1), top)
	var nx := wx + Fixed.mul(bx, aside)
	var ny := wy + Fixed.mul(by, aside)
	var fast := Fixed.length(nx, ny)
	if fast > top:
		nx = Fixed.mul_ratio(nx, top, fast)
		ny = Fixed.mul_ratio(ny, top, fast)
	return PackedInt64Array([nx, ny])


## The room a unit leaves an enemy of its own band for the step that one may
## take this tick: all of it, or none when their ways cross and that one leaves
## the room.
func _room(row: int, k: int) -> int:
	if _bodies == null or _band[k] != _band[row]:
		return _top[k]
	var px := _x0[k] - _x0[row]
	var py := _y0[k] - _y0[row]
	var mine := Fixed.mul(_will_x[row], py) - Fixed.mul(_will_y[row], px)
	var theirs := Fixed.mul(_will_y[k], px) - Fixed.mul(_will_x[k], py)
	return 0 if mine < 0 and theirs > 0 else _top[k]


## True if a unit may walk along the side of an enemy it already stands beside:
## then only the axis that keeps them apart must not shrink. Both read it from
## where they stood when the tick began, so whatever each does, that axis only
## grows. Not for one that owes the other room: that one may come right up.
func _slides(row: int, k: int) -> bool:
	if _bodies == null:
		return false
	var px := _x0[k] - _x0[row]
	var py := _y0[k] - _y0[row]
	var mine := Fixed.mul(_will_x[row], py) - Fixed.mul(_will_y[row], px)
	var theirs := Fixed.mul(_will_y[k], px) - Fixed.mul(_will_x[k], py)
	return not (mine > 0 and theirs < 0)


## True if two enemies in each other's way stay there: alike in weight, both on
## their way, and those ways exactly opposed.
func locked(a: int, b: int) -> bool:
	if a >= _units or b >= _units:
		return false
	var moves := (_will_x[a] != 0 or _will_y[a] != 0) and (_will_x[b] != 0 or _will_y[b] != 0)
	if not moves or _bodies.result(_band[b], _band[a], true) != BodyRules.SLIDE:
		return false
	# The way of its squad, or its own when it only walks to its place.
	var own_a := _ux[a] == 0 and _uy[a] == 0
	var own_b := _ux[b] == 0 and _uy[b] == 0
	return opposed(_bodies, _will_x[a] if own_a else _ux[a], _will_y[a] if own_a else _uy[a],
			_will_x[b] if own_b else _ux[b], _will_y[b] if own_b else _uy[b])


## True if two ways run exactly against each other (BodyRules.opposed).
static func opposed(rules: BodyRules, ax: int, ay: int, bx: int, by: int) -> bool:
	var la := Fixed.length(ax, ay)
	var lb := Fixed.length(bx, by)
	if la == 0 or lb == 0:
		return false
	var ux := Fixed.div(ax, la)
	var uy := Fixed.div(ay, la)
	var vx := Fixed.div(bx, lb)
	var vy := Fixed.div(by, lb)
	return Fixed.mul(ux, vx) + Fixed.mul(uy, vy) < 0 and absi(Fixed.mul(ux, vy) - Fixed.mul(uy, vx)) <= rules.opposed


## Asks every lighter enemy that a step to (nx, ny) would touch to get out of
## the way. Returns the share of its pace the unit keeps, percent: what the
## heaviest of them leaves it.
func _shove(row: int, nx: int, ny: int, wx: int, wy: int, want: int) -> int:
	var pct := 100
	for k in _foes:
		if _bodies.result(_band[row], _band[k], false) != BodyRules.SHOVE:
			continue
		var lim := _half[row] + _half[k] + ASIDE
		if absi(_x[k] - nx) >= lim or absi(_y[k] - ny) >= lim:
			continue
		var ox := _x[k] - _x[row]
		var oy := _y[k] - _y[row]
		if Fixed.mul(ox, wx) + Fixed.mul(oy, wy) <= 0:
			continue
		if k >= _units and _plan[_owner[k]].chain:
			continue
		pct = mini(pct, _bodies.pace_pct(_band[k]))
		var ux := Fixed.div(wx, want)
		var uy := Fixed.div(wy, want)
		var off := Fixed.mul(ux, oy) - Fixed.mul(uy, ox)
		var hand := -1 if off < 0 else 1
		if k >= _units:
			_nudge_x[k] += ux - hand * uy
			_nudge_y[k] += uy + hand * ux
			continue
		_demand(row, k, ux, uy, -hand * uy, hand * ux, _bodies.chain)
	return pct


## Unit `k` is to move on along (ux, uy) and aside along (sx, sy), and so are
## friends of it that stand in its way there, up to `more` in a row.
func _demand(by: int, k: int, ux: int, uy: int, sx: int, sy: int, more: int) -> void:
	if not _pushed.has(k):
		_ahead_x[k] = 0
		_ahead_y[k] = 0
		_aside_x[k] = 0
		_aside_y[k] = 0
	_ahead_x[k] += ux
	_ahead_y[k] += uy
	_aside_x[k] += sx
	_aside_y[k] += sy
	_pushed[k] = maxi(_pushed.get(k, 0), Fixed.distance(_x[k], _y[k], _x[by], _y[by]))
	if more <= 1:
		return
	var dx := ux + sx
	var dy := uy + sy
	for c in _beside(k, _top[k]):
		if c < _units and _side[c] == _side[k] and _band[c] <= _band[k] and not _pushed.has(c) \
				and Fixed.mul(_x[c] - _x[k], dx) + Fixed.mul(_y[c] - _y[k], dy) > 0:
			_demand(by, c, ux, uy, sx, sy, more - 1)


## True if one of the units a step could meet stands on the point (x, y).
func _taken(row: int, x: int, y: int) -> bool:
	for k in _near:
		if absi(_x[k] - x) < _half[row] + _half[k] and absi(_y[k] - y) < _half[row] + _half[k]:
			return true
	for k in _foes:
		# Where it stood when the tick began, or who steps second knows more.
		if absi(_x0[k] - x) < _half[row] + _half[k] and absi(_y0[k] - y) < _half[row] + _half[k]:
			return true
	return false


## Units whose footprint is within `gap` of this one's, in row order.
func _beside(row: int, gap: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var cx := clampi(_x[row] / _cell, 0, _cols - 1)
	var cy := clampi(_y[row] / _cell, 0, _rows - 1)
	for by in range(maxi(cy - 1, 0), mini(cy + 2, _rows)):
		for bx in range(maxi(cx - 1, 0), mini(cx + 2, _cols)):
			var k := _head[by * _cols + bx]
			while k >= 0:
				var lim := _half[row] + _half[k] + gap
				if k != row and _air[k] == _air[row] and absi(_x[k] - _x[row]) < lim and absi(_y[k] - _y[row]) < lim:
					out.append(k)
				k = _next[k]
	out.sort()
	return out


## Moves the units of a band that were shoved, the farthest from who pushes
## first, so each makes room for the next: on and aside, else only aside, else
## only on, else past the other side. No faster than they can go themselves.
func _give_ground(r: BattleRules, band: int, lanes: Dictionary, vx: PackedInt64Array, vy: PackedInt64Array, speed: PackedInt64Array, moving: PackedByteArray) -> void:
	if _pushed.is_empty():
		return
	var order := []
	for row: int in _pushed:
		if _band[row] == band:
			order.append([-int(_pushed[row]), row])
	order.sort()
	for o: Array in order:
		var row: int = o[1]
		var lane: RouteLane = lanes[_squad[row]]
		_gather(row, _top[row])
		vx[row] = 0
		vy[row] = 0
		for way: Array in [[1, 1], [0, 1], [1, 0], [1, -1], [0, -1]]:
			var dx: int = way[0] * _ahead_x[row] + way[1] * _aside_x[row]
			var dy: int = way[0] * _ahead_y[row] + way[1] * _aside_y[row]
			var l := Fixed.length(dx, dy)
			if l == 0:
				continue
			var tx := Fixed.mul_ratio(dx, _top[row], l)
			var ty := Fixed.mul_ratio(dy, _top[row], l)
			if not _free(r, lane, row, _x[row] + tx, _y[row] + ty):
				tx /= 2
				ty /= 2
				if not _free(r, lane, row, _x[row] + tx, _y[row] + ty):
					continue
			_move_to(row, _x[row] + tx, _y[row] + ty)
			vx[row] = tx
			vy[row] = ty
			moving[row] = 1
			break
		speed[row] = Fixed.length(vx[row], vy[row])


## The part of a step (nx, ny) that brings a unit up against `k`; empty when it
## already is and `k` found no room to go last tick, so it had better go round.
func _touch(r: BattleRules, lane: RouteLane, row: int, k: int, nx: int, ny: int) -> PackedInt64Array:
	var lim := _half[row] + _half[k]
	var part := 0
	for axis in 2:
		var off := (_x[k] - _x[row]) if axis == 0 else (_y[k] - _y[row])
		var step := nx if axis == 0 else ny
		if step != 0 and signi(off) == signi(step) and absi(off) >= lim:
			part = maxi(part, mini(Fixed.div(absi(off) - lim, absi(step)), Fixed.ONE))
	var tx := Fixed.mul(nx, part)
	var ty := Fixed.mul(ny, part)
	if (tx != 0 or ty != 0) and _free(r, lane, row, _x[row] + tx, _y[row] + ty):
		return PackedInt64Array([tx, ty])
	return PackedInt64Array([0, 0]) if _vx0[k] != 0 or _vy0[k] != 0 else PackedInt64Array()


# --- footprints --------------------------------------------------------------

## The units a step of `top` could meet.
func _gather(row: int, top: int) -> void:
	if _tail.has(row):
		var all := []
		for g in range(_parts[row], int(_parts[row]) + _plan[row].count()):
			_gather(g, top)
			all.append([_near.duplicate(), _foes.duplicate(), _foe_lim.duplicate(), _foe_slides.duplicate()])
		_tail[row] = all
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
	if _owner.size() > _units:
		_near = _not_own(row, _near)
	if _near.size() > 1:
		_near.sort()
	if _foes.size() > 1:
		_foes.sort()
	_foe_lim.resize(_foes.size())
	_foe_slides.resize(_foes.size())
	for i in _foes.size():
		_foe_slides[i] = int(_slides(row, _foes[i]))
		_foe_lim[i] = half + _half[_foes[i]] + _room(row, _foes[i])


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
	for i in _foes.size():
		var k := _foes[i]
		if _band[k] != _band[row]:
			# One of them has stepped before the other: it is where it is.
			var clear := ha + _half[k]
			var ex := absi(_x[k] - nx)
			var ey := absi(_y[k] - ny)
			if ex < clear and ey < clear:
				var ox := absi(_x[k] - x)
				var oy := absi(_y[k] - y)
				if ox < clear and oy < clear and maxi(ex, ey) > maxi(ox, oy):
					continue
				_blocker = k
				return false
			continue
		# Where it stood, and the step it may still take.
		var lim := _foe_lim[i]
		var dx := absi(_x0[k] - nx)
		var dy := absi(_y0[k] - ny)
		if dx < lim and dy < lim:
			var ox := absi(_x0[k] - x)
			var oy := absi(_y0[k] - y)
			var along := _foe_slides[i] == 1 and maxi(ox, oy) >= ha + _half[k]
			if (dx < ox and (not along or ox >= oy)) or (dy < oy and (not along or oy >= ox)):
				_blocker = k
				return false
	return _tail.is_empty() or not _tail.has(row) or _tail_free(r, lane, row, nx, ny)


# --- bodies of several parts ---------------------------------------------------

## Gives every other part of a body a row past the unit table's, and a body
## nobody is blocked by a height of its own.
func _add_parts(state: BattleState, n: int) -> void:
	var u := state.units
	var r := state.rules
	for row in n:
		if _side[row] < 0:
			continue
		var plan := r.ut_plan[u.tmpl[row]]
		if plan == null:
			continue
		if not plan.solid:
			_air[row] = -1 - row
		if plan.count() == 0:
			continue
		# Read from the columns this run holds: the unit table's are out.
		var record := UnitBodies.at(state, row, _x[row], _y[row], _facing[row])
		_plan[row] = plan
		_parts[row] = _owner.size()
		_body[row] = record
		if plan.chain:
			_tail[row] = []
		else:
			# The farther its farthest part is from its place, the slower.
			var far := 0
			for i in plan.count():
				var at := _place(r, row, i)
				far = maxi(far, Fixed.distance(record[2 + 2 * i], record[3 + 2 * i], at[0], at[1]))
			far = clampi(far - plan.link / 4, 0, plan.link)
			_top[row] = Fixed.mul_ratio(_top[row], plan.link - far, plan.link)
		for i in plan.count():
			_owner.append(row)
			var x := record[2 + 2 * i]
			var y := record[3 + 2 * i]
			_x.append(x)
			_y.append(y)
			_x0.append(x)
			_y0.append(y)
			_facing.append(_facing[row])
			_half.append(plan.sizes[i] / 2)
			_shape.append(plan.shapes[i])
			_all_square = _all_square and plan.shapes[i] == Footprint.SQUARE
			_top.append(_part_top(state, row))
			_squad.append(_squad[row])
			_side.append(_side[row])
			_air.append(_air[row])
			_slack.append(_slack[row])
			_edge.append(_edge[row])
			_band.append(_band[row])
			_vx0.append(_vx0[row])
			_vy0.append(_vy0[row])
			_nudge_x.append(0)
			_nudge_y.append(0)
			_will_x.append(0)
			_will_y.append(0)
			_gx.append(0)
			_gy.append(0)
			_ux.append(0)
			_uy.append(0)
			_via_x.append(-1)
			_via_y.append(-1)
			_next.append(-1)
			_bucket.append(-1)
			_put(_x.size() - 1, _bucket_of(x, y))


## The pace of a loose part: the unit's own, not slowed for the parts.
func _part_top(state: BattleState, row: int) -> int:
	return _movement._unit_max_speed(state, _squad[row], row, state.rules.ut_movement[state.units.tmpl[row]],
			state.rules.feature_at(_x[row] - _edge[row], _y[row] - _edge[row]))


## Notes where the other parts of these units mean to go: with the first.
func _parts_will(rows: PackedInt64Array) -> void:
	for row in rows:
		if _parts.has(row):
			for g in range(_parts[row], int(_parts[row]) + _plan[row].count()):
				_will_x[g] = _will_x[row]
				_will_y[g] = _will_y[row]
				_gx[g] = _x[g]
				_gy[g] = _y[g]


func _not_own(row: int, list: PackedInt64Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for k in list:
		if _owner[k] != _owner[row]:
			out.append(k)
	return out


## True if a chain's other parts meet nobody when its first steps to (nx, ny);
## else _blocker is who they meet. The ground needs no look: the first part was
## there.
func _tail_free(r: BattleRules, lane: RouteLane, row: int, nx: int, ny: int) -> bool:
	var all: Array = _tail[row]
	if all.is_empty():
		return true
	var to := UnitBodies.along(_plan[row], nx, ny, _trail(row, nx, ny))
	var near := _near
	var foes := _foes
	var lim := _foe_lim
	var slides := _foe_slides
	var free := true
	for i in all.size():
		_near = all[i][0]
		_foes = all[i][1]
		_foe_lim = all[i][2]
		_foe_slides = all[i][3]
		if (not _near.is_empty() or not _foes.is_empty()) and not _free(r, lane, int(_parts[row]) + i, to[2 * i], to[2 * i + 1]):
			free = false
			break
	_near = near
	_foes = foes
	_foe_lim = lim
	_foe_slides = slides
	return free


## The way a body's first part came, once it has stepped to (nx, ny).
func _trail(row: int, nx: int, ny: int) -> PackedInt64Array:
	var plan: BodyPlan = _plan[row]
	var keep := plan.link * plan.count() if plan.chain else plan.span + 2 * plan.link
	return UnitBodies.walked((_body[row] as PackedInt64Array).slice(2 + 2 * plan.count()), _x[row], _y[row], nx, ny, keep)


## Brings a body along as its first part steps to (nx, ny).
func _drag(row: int, nx: int, ny: int) -> void:
	if nx == _x[row] and ny == _y[row]:
		return
	var plan: BodyPlan = _plan[row]
	var trail := _trail(row, nx, ny)
	var out := PackedInt64Array([nx, ny])
	if plan.chain:
		var to := UnitBodies.along(plan, nx, ny, trail)
		for i in plan.count():
			_move_to(int(_parts[row]) + i, to[2 * i], to[2 * i + 1])
		out.append_array(to)
	else:
		out.append_array((_body[row] as PackedInt64Array).slice(2, 2 + 2 * plan.count()))
	out.append_array(trail)
	_body[row] = out


## Where loose part `i` belongs.
func _place(r: BattleRules, row: int, i: int) -> PackedInt64Array:
	var plan: BodyPlan = _plan[row]
	var turned := -1 if _edge[row] == 1 else 1
	return PackedInt64Array([clampi(_x[row] + turned * plan.place_x[i], 0, Fixed.from_int(r.width) - 1),
		clampi(_y[row] + turned * plan.place_y[i], 0, Fixed.from_int(r.height) - 1)])


## One tick of a unit's loose parts.
func _parts_step(r: BattleRules, row: int, lane: RouteLane) -> void:
	for i in _plan[row].count():
		_part_step(r, row, i, lane)


## A loose part walks to its place when it sees it, else to the first part,
## else the way that one came, round whatever stands between. So a swarm parts
## before a pillar and runs through a gap, and none of it is left behind.
func _part_step(r: BattleRules, row: int, i: int, lane: RouteLane) -> void:
	var g: int = int(_parts[row]) + i
	var plan: BodyPlan = _plan[row]
	var x := _x[g]
	var y := _y[g]
	var top := _top[g]
	var place := _place(r, row, i)
	var tx := place[0]
	var ty := place[1]
	if _nudge_x[g] != 0 or _nudge_y[g] != 0:
		tx = x + _nudge_x[g]
		ty = y + _nudge_y[g]
		var l := maxi(Fixed.length(tx - x, ty - y), 1)
		tx = x + Fixed.mul_ratio(tx - x, top, l)
		ty = y + Fixed.mul_ratio(ty - y, top, l)
	elif not (lane.fits(tx, ty, _slack[g]) and lane.sees(x, y, tx, ty)):
		var way := PackedInt64Array([_x[row], _y[row]])
		way.append_array((_body[row] as PackedInt64Array).slice(2 + 2 * plan.count()))
		for k in range(0, way.size(), 2):
			tx = way[k]
			ty = way[k + 1]
			if lane.sees(x, y, tx, ty):
				break
	var far := Fixed.distance(x, y, tx, ty)
	if far == 0:
		return
	var go := mini(far, top)
	var ux := Fixed.mul_ratio(tx - x, Fixed.ONE, far)
	var uy := Fixed.mul_ratio(ty - y, Fixed.ONE, far)
	_gather(g, top)
	var dx := Fixed.mul_ratio(tx - x, go, far)
	var dy := Fixed.mul_ratio(ty - y, go, far)
	if not _may(r, lane, g, place, plan.link, x + dx, y + dy):
		# Round it, on the side its place is, else on the right.
		var hand := -1 if Fixed.mul(ux, place[1] - y) - Fixed.mul(uy, place[0] - x) < 0 else 1
		var found := false
		for turn in STEER:
			for side in [hand, -hand]:
				var c := Fixed.fcos(turn * side)
				var s := Fixed.fsin(turn * side)
				dx = Fixed.mul(Fixed.mul(ux, c) - Fixed.mul(uy, s), go)
				dy = Fixed.mul(Fixed.mul(uy, c) + Fixed.mul(ux, s), go)
				if (dx != 0 or dy != 0) and _may(r, lane, g, place, plan.link, x + dx, y + dy):
					found = true
					break
			if found:
				break
		if not found:
			return
	_move_to(g, x + dx, y + dy)


## True if a loose part may step there: free, and no farther than `link` from
## its place unless that is nearer than now.
func _may(r: BattleRules, lane: RouteLane, g: int, place: PackedInt64Array, link: int, nx: int, ny: int) -> bool:
	var then := Fixed.distance(nx, ny, place[0], place[1])
	if then > link and then > Fixed.distance(_x[g], _y[g], place[0], place[1]):
		return false
	return _free(r, lane, g, nx, ny)


## Writes the bodies back, and gives the columns their own length again.
func _keep_parts(state: BattleState) -> void:
	var u := state.units
	state.bodies.clear()
	for row: int in _parts:
		var record: PackedInt64Array = _body[row]
		for i in _plan[row].count():
			record[2 + 2 * i] = _x[int(_parts[row]) + i]
			record[3 + 2 * i] = _y[int(_parts[row]) + i]
		state.bodies[u.id_at(row)] = record
	_x.resize(_units)
	_y.resize(_units)
	_facing.resize(_units)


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
