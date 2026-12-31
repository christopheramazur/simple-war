class_name SquadMarch
extends RefCounted
## How squads (their anchors) walk under the momentum model (GDD 02 §2.16 A
## squad in motion, Narrow gaps; sw-ln92.3). Run by MovementSystem before
## SquadMotion moves the units.
##
## plan(): the leg each squad walks, on ground wide enough for it (GapCheck).
## A squad with no way through or round goes as near as it can and is
## `blocked`. The check is made again when its need changes (casualties), its
## destination moves, or the terrain does.
## Enemies standing on a leg are walked round, or through (FoeDetour); a gap two
## friendly squads want is taken in turn (RightOfWay).
## walk(): the anchor steps at its slowest unit's pace, less as units trail:
## a unit stretched to the coherency radius stops it. It still counts as
## moving while it waits on the way.
##
## A squad sent back the way it came turns about (SquadLayout) rather than
## wheel through itself; for a few steps back it just backs up.

## A turn smaller than this is no corner.
const CORNER: int = Fixed.ANGLE_FULL / 64
## How far round a destination a place to stand is looked for, cells.
const NEAR: int = 8

## Where each squad wants to go this tick, by row (empty: nowhere). Scratch
## from plan to walk.
var _dest: Array[PackedInt64Array] = []
## RightOfWay's answer by row, from plan to walk.
var _turn := PackedByteArray()
var _round := FoeDetour.new()


func plan(state: BattleState, leads: Dictionary, movement: MovementSystem) -> void:
	var r := state.rules
	var sq := state.squads
	var changed := KnownGround.changed(state)
	var on_point := {}
	var planned := {}
	_dest.clear()
	_dest.resize(sq.count())
	for row in sq.count():
		if sq.is_active(row) and sq.alive[row] > 0:
			_dest[row] = movement._destination(state, row)
	_turn = RightOfWay.of(state, _dest)
	for row in sq.count():
		if _turn[row] == RightOfWay.BACK:
			var out := RightOfWay.way_out(state, row)
			if not out.is_empty():
				_dest[row] = out
	var look_round := r.bodies_block and state.tick % r.bodies.detour_ticks == 0
	for row in sq.count():
		var dest := _dest[row]
		if dest.is_empty():
			continue
		if dest[0] == sq.tx[row] and dest[1] == sq.ty[row]:
			on_point[row] = true
		var lane := KnownGround.squad_lane(state, row)
		var here := Fixed.distance(sq.ax[row], sq.ay[row], sq.wx[row], sq.wy[row]) <= MovementSystem.ARRIVE
		var moved := Fixed.distance(dest[0], dest[1], sq.rx[row], sq.ry[row])
		var again := sq.route[row] == 0 or sq.need[row] != lane.wide
		if not again:
			var chasing := sq.order[row] == BattleSquads.Order.ATTACK \
					or (sq.order[row] == BattleSquads.Order.ATTACK_MOVE and sq.engaged[row] >= 0)
			again = moved > (r.route_replan if chasing else 0)
			if here and not again:
				again = sq.route[row] == 1 or moved > (MovementSystem.CHASE_STEP if chasing else MovementSystem.ARRIVE)
			var news: int = changed.get(sq.player[row], KnownGround.SAME)
			if news != KnownGround.SAME and not again:
				# In the fog there is always news: a blocked squad waits its turn.
				again = news == KnownGround.PLAN or (sq.blocked[row] == 1 and state.fog == null) or not lane.clear(sq.ax[row], sq.ay[row], sq.wx[row], sq.wy[row])
			if look_round and not again:
				again = FoeDetour.near(state, row)
		# A cluster member walks beside its lead's leg while it can.
		var lead := MovementSystem._lead_of(state, leads, row)
		if lead >= 0 and on_point.has(row) and on_point.has(lead) and sq.route[lead] == 1 and (again or planned.has(lead)):
			var beside := _beside(state, row, lead, lane)
			if not beside.is_empty():
				_take(state, row, beside[0], beside[1], 1, dest, lane.wide)
				planned[row] = true
				continue
			again = true
		if again or (lead >= 0 and planned.has(lead)):
			_plan_one(state, row, dest, lane)
			planned[row] = true
	KnownGround.planned(state, changed)


func _plan_one(state: BattleState, row: int, dest: PackedInt64Array, lane: RouteLane) -> void:
	var sq := state.squads
	var way := way_to(state, row, sq.ax[row], sq.ay[row], dest, lane)
	if _turns_about(state, row, way, dest):
		var front := SquadLayout.turn_about(state, row)
		_put(sq, &"ax", row, front[0])
		_put(sq, &"ay", row, front[1])
		_put(sq, &"facing", row, (sq.facing[row] + Fixed.ANGLE_HALF) & Fixed.ANGLE_MASK)
		_put(sq, &"about", row, 1 - sq.about[row])
		way = way_to(state, row, front[0], front[1], dest, lane)
	if state.rules.bodies_block and way[3] != 1 and FoeDetour.near(state, row):
		var aside := _round.leg(state, row, way[0], way[1], lane)
		if not aside.is_empty():
			way = PackedInt64Array([aside[0], aside[1], 0, way[3]])
	way = _on_line(lane, sq.ax[row], sq.ay[row], way)
	_take(state, row, way[0], way[1], 2 if way[2] == 1 else 1, dest, lane.wide)
	if way[3] >= 0 and way[3] != sq.blocked[row]:
		_put(sq, &"blocked", row, way[3])
		if way[3] == 1:
			var gap := GapCheck.report(state, row)
			state.events.push(&"squad_blocked", {"squad": sq.id_at(row), "player": sq.player[row],
				"x": dest[0], "y": dest[1], "need_m": gap["need_m"], "files": gap["files"]}, state.tick)


## A leg is checked from the middle of the squad's cell. From elsewhere in it
## the straight way can cut a corner, and the units that follow the front would
## be led into the wall. Then it goes to the farthest point on the checked line
## that it can walk straight to, and on from there.
static func _on_line(lane: RouteLane, x: int, y: int, way: PackedInt64Array) -> PackedInt64Array:
	if lane.room_at(x, y) == 0 or lane.sees(x, y, way[0], way[1]):
		return way
	var from := lane.point(lane.cell(x, y))
	var long := Fixed.distance(from[0], from[1], way[0], way[1])
	var best := from
	for k in range(1, long / Fixed.ONE + 1):
		var px := from[0] + Fixed.mul_ratio(way[0] - from[0], k * Fixed.ONE, long)
		var py := from[1] + Fixed.mul_ratio(way[1] - from[1], k * Fixed.ONE, long)
		if not lane.sees(x, y, px, py):
			break
		best = PackedInt64Array([px, py])
	if Fixed.distance(x, y, best[0], best[1]) <= MovementSystem.ARRIVE:
		return way
	return PackedInt64Array([best[0], best[1], 0, way[3]])


## The next leg of squad `row` from a point to `dest`: [x, y, final, blocked].
## `blocked` is 1 when it can't get there, -1 when that isn't known yet (it is
## only stepping out of ground too narrow for it).
static func way_to(state: BattleState, row: int, x: int, y: int, dest: PackedInt64Array, lane: RouteLane) -> PackedInt64Array:
	var r := state.rules
	var routes := KnownGround.routes(state, state.squads.player[row])
	var route_class := r.sq_route_class[state.squads.tmpl[row]]
	var body := KnownGround.body_lane(state, row)
	var leg := routes.lane_leg(r, route_class, lane, body, x, y, dest[0], dest[1])
	if leg.is_empty():
		# Deep in ground too narrow for it: one at a time, out of there.
		leg = routes.lane_leg(r, route_class, body, body, x, y, dest[0], dest[1])
		if leg.is_empty():
			return PackedInt64Array([x, y, 1, 1])
		return PackedInt64Array([leg[0], leg[1], leg[2], -1 if leg[2] == 0 else (1 if leg[3] > 0 else 0)])
	if leg.size() == 4:
		return PackedInt64Array([leg[0], leg[1], 0, -1])
	if leg[3] > 0:
		return PackedInt64Array([leg[0], leg[1], leg[2], 0 if _near_enough(lane, body, leg, dest) else 1])
	if r.motion.detour_max > 0:
		var round_way := routes.lane_length(r, route_class, lane, body, x, y, dest[0], dest[1])
		var through := routes.lane_length(r, route_class, body, body, x, y, dest[0], dest[1])
		if round_way > through + r.motion.detour_max:
			var stop := _before_gap(state, row, route_class, lane, body, x, y, dest)
			var to := routes.lane_leg(r, route_class, lane, body, x, y, stop[0], stop[1])
			if to.size() == 6:
				return PackedInt64Array([to[0], to[1], to[2], 1])
	return PackedInt64Array([leg[0], leg[1], leg[2], 0])


## True if where the squad must stop is as good as its destination: the point
## lies by a wall, closer than half the squad's width, with nothing between.
static func _near_enough(lane: RouteLane, body: RouteLane, leg: PackedInt64Array, dest: PackedInt64Array) -> bool:
	var spot := _standing(body, dest[0], dest[1])
	if spot.is_empty():
		return false
	var room := Fixed.from_int(lane.wide * 3 / 4 + 1) + Fixed.distance(spot[0], spot[1], dest[0], dest[1])
	return leg[3] <= room and body.clear(leg[4], leg[5], spot[0], spot[1])


## The nearest place to (x, y) a unit stands on, or empty.
static func _standing(body: RouteLane, x: int, y: int) -> PackedInt64Array:
	if body.room_at(x, y) > 0:
		return PackedInt64Array([x, y])
	return BattleRoute._step_out(body, body, x, y, body.cell(x, y), NEAR)


## The last place on a unit's own way that is wide enough for the squad: where
## it waits when the way round is too long.
static func _before_gap(state: BattleState, row: int, route_class: int, lane: RouteLane, body: RouteLane, x: int, y: int, dest: PackedInt64Array) -> PackedInt64Array:
	var r := state.rules
	var routes := KnownGround.routes(state, state.squads.player[row])
	var last := PackedInt64Array([x, y])
	for _leg in 256:
		var leg := routes.lane_leg(r, route_class, body, body, x, y, dest[0], dest[1])
		if leg.is_empty():
			return last
		var far := Fixed.distance(x, y, leg[0], leg[1])
		for k in range(1, far / Fixed.ONE + 1):
			var px := x + Fixed.mul_ratio(leg[0] - x, k * Fixed.ONE, far)
			var py := y + Fixed.mul_ratio(leg[1] - y, k * Fixed.ONE, far)
			if lane.room_at(px, py) == 0:
				return last
			last = PackedInt64Array([px, py])
		x = leg[0]
		y = leg[1]
		if leg[2] == 1:
			break
	return last


## A cluster member's leg beside its lead's: see MovementSystem._follow_leg.
static func _beside(state: BattleState, row: int, lead: int, lane: RouteLane) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	for k in range(MovementSystem.FOLLOW_STEPS, -1, -1):
		var px := sq.wx[lead] + (sq.tx[row] - sq.tx[lead]) * k / MovementSystem.FOLLOW_STEPS
		var py := sq.wy[lead] + (sq.ty[row] - sq.ty[lead]) * k / MovementSystem.FOLLOW_STEPS
		if px < 0 or py < 0 or px >= Fixed.from_int(r.width) or py >= Fixed.from_int(r.height):
			continue
		if lane.room_at(px, py) > 0 and lane.clear(sq.ax[row], sq.ay[row], px, py):
			return PackedInt64Array([px, py])
	return PackedInt64Array()


## True if the squad should turn about: its way leads back, and is long enough
## that its rear, now its front, does not overshoot.
static func _turns_about(state: BattleState, row: int, way: PackedInt64Array, dest: PackedInt64Array) -> bool:
	var sq := state.squads
	var dx := way[0] - sq.ax[row]
	var dy := way[1] - sq.ay[row]
	if Fixed.length(dx, dy) <= MovementSystem.ARRIVE or _off(sq.facing[row], Fixed.atan2(dy, dx)) <= Fixed.ANGLE_QUARTER:
		return false
	return Fixed.distance(sq.ax[row], sq.ay[row], dest[0], dest[1]) >= 2 * SquadLayout.of(state, row)[SquadLayout.DEPTH]


static func _off(a: int, b: int) -> int:
	return absi(((b - a + Fixed.ANGLE_HALF) & Fixed.ANGLE_MASK) - Fixed.ANGLE_HALF)


## Takes a new leg; a turn on the way joins the trail.
static func _take(state: BattleState, row: int, x: int, y: int, route: int, dest: PackedInt64Array, need: int) -> void:
	var sq := state.squads
	var dx := x - sq.ax[row]
	var dy := y - sq.ay[row]
	if Fixed.length(dx, dy) > MovementSystem.ARRIVE:
		var off := _off(sq.facing[row], Fixed.atan2(dy, dx))
		if off > CORNER and off <= Fixed.ANGLE_QUARTER:
			SquadLayout.corner(state, row)
	for v: Array in [[&"wx", x], [&"wy", y], [&"route", route], [&"rx", dest[0]], [&"ry", dest[1]], [&"need", need]]:
		_put(sq, v[0], row, v[1])


static func _put(sq: BattleSquads, column: StringName, row: int, value: int) -> void:
	var col: Variant = sq.take_column(column)
	col[row] = value
	sq.put_column(column, col)


## Steps every anchor. Returns how far each went along its heading, by squad
## row (fixed metres, negative while it backs up).
func walk(state: BattleState, leads: Dictionary, movement: MovementSystem) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var n := sq.count()
	var went := PackedInt64Array()
	went.resize(n)
	var walks := PackedByteArray()
	walks.resize(n)
	var speeds := PackedInt64Array()
	speeds.resize(n)
	var pace := {}
	var lagging := {}
	var stragglers := {}
	var waits := {}
	for row in n:
		if not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var dest := _dest[row]
		if dest.is_empty():
			continue
		walks[row] = 1
		if Fixed.distance(sq.ax[row], sq.ay[row], sq.wx[row], sq.wy[row]) <= MovementSystem.ARRIVE:
			continue
		if _turn[row] == RightOfWay.STAND or (_turn[row] == RightOfWay.WAIT and _at_the_gap(state, row, dest)):
			# It lets another through, and holds up nobody it walks with.
			waits[row] = true
			continue
		# On the edge of two cells: the farther one in the side's own frame.
		var edge := int(r.turned(sq.player[row]))
		speeds[row] = Fixed.mul(movement._squad_speed(state, row, sq.ax[row] - edge, sq.ay[row] - edge), slack(state, row))
		var c := MovementSystem._cluster_of(state, leads, row)
		if c < 0:
			continue
		pace[c] = mini(pace.get(c, speeds[row]), speeds[row])
		var lead: int = leads[c]
		if lead != row and dest[0] == sq.tx[row] and dest[1] == sq.ty[row] and MovementSystem.straggles(state, row, lead):
			lagging[c] = true
			stragglers[row] = true
	for row in n:
		var was := sq.moving[row]
		var on := 0
		if walks[row] == 1:
			var dx := sq.wx[row] - sq.ax[row]
			var dy := sq.wy[row] - sq.ay[row]
			var dist := Fixed.length(dx, dy)
			if dist > MovementSystem.ARRIVE:
				on = 1
				var speed := speeds[row]
				var c := MovementSystem._cluster_of(state, leads, row)
				if pace.has(c) and not waits.has(row):
					speed = pace[c]
					if lagging.has(c) and not stragglers.has(row):
						speed = speed / 2
				if r.melee_reach >= 0 and MeleeContact.slowed(state, row, dx, dy):
					speed = speed * r.lock_speed_pct / 100
				var step := mini(speed, dist)
				if step > 0:
					var heading := Fixed.atan2(dy, dx)
					var back := _off(sq.facing[row], heading) > Fixed.ANGLE_QUARTER
					_put(sq, &"ax", row, sq.ax[row] + Fixed.mul_ratio(dx, step, dist))
					_put(sq, &"ay", row, sq.ay[row] + Fixed.mul_ratio(dy, step, dist))
					if back:
						SquadLayout.back_past(state, row)
					else:
						_put(sq, &"facing", row, heading)
					went[row] = -step if back else step
					if sq.run[row] == 1:
						Pools.flow(state, row, BattleSquads.STAMINA, -Fixed.round_div(Fixed.from_int(r.sink("stamina_run_per_s")), r.tps), &"running")
			elif sq.order[row] == BattleSquads.Order.WITHDRAW and sq.route[row] == 2 and sq.blocked[row] == 0:
				movement._withdraw(state, row)
		if on != was:
			_put(sq, &"moving", row, on)
		if on == 0 and sq.end_facing[row] >= 0 and sq.facing[row] != sq.end_facing[row] and sq.is_active(row) and sq.alive[row] > 0:
			SquadLayout.forget(state, sq.id_at(row))
			_put(sq, &"facing", row, sq.end_facing[row])
	return went


## True once a squad that lets another through is gap_wait_m from the gap.
static func _at_the_gap(state: BattleState, row: int, dest: PackedInt64Array) -> bool:
	var gap := RightOfWay.stretch(state, row, dest, 2 * GapCheck.need(state, row) + 1)
	return gap.is_empty() or gap[RightOfWay.ENTRY] <= state.rules.motion.gap_wait


## The share of its pace the front keeps, fixed: all of it while everyone is
## in place, none once a unit that trails is a metre short of as far from the
## anchor as coherency lets it be. Units that do not even see their place, for walls
## between, slow it by their number, down to `unseen` once half the squad is
## out of sight: running on would leave them to find their own way through,
## all at once. A unit walking to its own firing position has left
## its place on purpose.
static func slack(state: BattleState, row: int) -> int:
	var r := state.rules
	var u := state.units
	var ax := state.squads.ax[row]
	var ay := state.squads.ay[row]
	var radius := MovementSystem.coherency_m(state, row)
	var all := SquadLayout.of(state, row)
	var rows: PackedInt64Array = all[SquadLayout.ROWS]
	var pts: PackedInt64Array = all[SquadLayout.POINTS]
	var lane := KnownGround.body_lane(state, row)
	var share := Fixed.ONE
	var hidden := 0
	var fpos := u.fpos
	var xs := u.x
	var ys := u.y
	# d <= near without the square root (Fixed.distance rounds to nearest).
	var near := r.motion.lag_slack * r.motion.lag_slack + r.motion.lag_slack
	for i in rows.size():
		var urow := rows[i]
		if fpos[urow] == FiringPositions.HAS:
			continue
		var dx := pts[2 * i] - xs[urow]
		var dy := pts[2 * i + 1] - ys[urow]
		if dx * dx + dy * dy <= near:
			continue
		var place := Fixed.distance(pts[2 * i], pts[2 * i + 1], ax, ay)
		var most := mini(maxi(radius - r.motion.lag_stop, place + r.motion.lag_full), radius - r.motion.lag_keep)
		var now := Fixed.distance(u.x[urow], u.y[urow], ax, ay)
		if now >= most:
			return 0
		if now > place:
			share = mini(share, Fixed.div(most - now, most - place))
		if not lane.sees(u.x[urow], u.y[urow], pts[2 * i], pts[2 * i + 1]):
			hidden += 1
	return mini(share, maxi(Fixed.ONE - 2 * Fixed.ONE * hidden / maxi(rows.size(), 1), r.motion.unseen))
