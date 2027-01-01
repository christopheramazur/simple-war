class_name FoeDetour
extends RefCounted
## The way round enemies that stand in a squad's way, or through them (GDD 02
## §2.16 Bodies meeting; sw-ln92.4). Routes are planned on ground that never
## changes; this adds the bodies as a local cost on top: a search over the
## cells within bodies.detour_look_m of the anchor, on the squad's own lane.
##
## Only enemies the squad's side sees count, and only those that mean to stay:
## one on its way will be elsewhere by then. What a body does to the cells
## round it is BodyRules' table: solid closes them; one that can be shoved
## makes them dearer, by the pace lost there and push_cost_pct. So a tank
## compares pushing through a line with walking round it, and a rifle squad
## goes round.
##
## The squad it is sent against is no obstacle: it wants to get there.
## With no way round in reach the squad keeps its route and stops at the bodies.
##
## Works in the lane's frame, so mirrored squads go round mirrored ways. Keeps
## no state: SquadMarch stores the leg.

## How far from a closed goal the search may end instead, cells.
const NEAR: int = 6

var _search := BattleRoute.new()


## True if a seen enemy squad stands near enough for a search to matter.
static func near(state: BattleState, row: int) -> bool:
	var sq := state.squads
	if not _solid(state, row):
		return false
	var reach := state.rules.bodies.detour + 16 * Fixed.ONE
	for o in sq.count():
		if _counts(state, row, o) and absi(sq.cx[o] - sq.ax[row]) < reach and absi(sq.cy[o] - sq.ay[row]) < reach:
			return true
	return false


## Whether any of the squad's units is in anyone's way. A cloud of gas is not: it
## passes through enemies, so it walks round none.
static func _solid(state: BattleState, row: int) -> bool:
	if not state.rules.has_plans:
		return true
	var u := state.units
	for k in Centroids.units_of(state, row):
		var plan := state.rules.ut_plan[u.tmpl[k]]
		if u.hp[k] > 0 and (plan == null or plan.solid):
			return true
	return false


static func _counts(state: BattleState, row: int, o: int) -> bool:
	var sq := state.squads
	return sq.is_active(o) and sq.alive[o] > 0 and sq.player[o] != sq.player[row] and sq.moving[o] == 0 \
			and sq.seen_by[o] & BattleSquads.bit(sq.player[row]) != 0 \
			and sq.id_at(o) != sq.target[row] and sq.id_at(o) != sq.engaged[row] \
			and (not state.rules.alt_on or Altitude.level(state, o) == Altitude.level(state, row))


## Where the squad turns off its leg to (wx, wy) to get round what stands on
## it: [x, y], or empty to keep to the leg.
func leg(state: BattleState, row: int, wx: int, wy: int, lane: RouteLane) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var far := Fixed.distance(ax, ay, wx, wy)
	if far < Fixed.ONE:
		return PackedInt64Array()
	var look := mini(far, r.bodies.detour)
	var tx := ax + Fixed.mul_ratio(wx - ax, look, far)
	var ty := ay + Fixed.mul_ratio(wy - ay, look, far)
	# The bodies near the leg, as [x, y, how far they reach, band].
	var own := Fixed.from_int(lane.wide) / 2
	var u := state.units
	var bodies := []
	var on_leg := false
	for o in sq.count():
		if not _counts(state, row, o):
			continue
		for k in Centroids.units_of(state, o):
			if u.hp[k] <= 0:
				continue
			var plan := r.ut_plan[u.tmpl[k]]
			if plan != null and not plan.solid:
				continue
			var at := PackedInt64Array([u.x[k], u.y[k]])
			if plan != null:
				at.append_array(UnitBodies.points(state, k))
			for i in range(0, at.size(), 2):
				var x := at[i]
				var y := at[i + 1]
				if absi(x - ax) > r.bodies.detour or absi(y - ay) > r.bodies.detour:
					continue
				var reach := own + (r.ut_foot[u.tmpl[k]] if i == 0 else plan.sizes[i / 2 - 1]) / 2
				bodies.append([x, y, reach, r.ut_band[u.tmpl[k]]])
				on_leg = on_leg or _off(ax, ay, tx, ty, look, x, y) < reach
	if not on_leg:
		return PackedInt64Array()
	# The window, in the lane's frame.
	var half := r.bodies.detour >> Fixed.FRAC_BITS
	var side := 2 * half + 1
	var at := lane.cell(ax, ay)
	var ox := at % lane.w - half
	var oy := at / lane.w - half
	var costs := PackedInt32Array()
	costs.resize(side * side)
	for cy in range(maxi(-oy, 0), mini(side, lane.h - oy)):
		for cx in range(maxi(-ox, 0), mini(side, lane.w - ox)):
			costs[cy * side + cx] = lane.costs[(oy + cy) * lane.w + ox + cx]
	var plain := costs.duplicate()
	var mine := r.sq_band[sq.tmpl[row]]
	for b: Array in bodies:
		var shoved := r.bodies.result(mine, b[3], false) == BodyRules.SHOVE and r.bodies.pace_pct(b[3]) > 0
		var c := lane.cell(b[0], b[1])
		var reach: int = b[2]
		var ring := (reach >> Fixed.FRAC_BITS) + 1
		for cy in range(maxi(c / lane.w - oy - ring, 0), mini(c / lane.w - oy + ring + 1, side)):
			for cx in range(maxi(c % lane.w - ox - ring, 0), mini(c % lane.w - ox + ring + 1, side)):
				var i := cy * side + cx
				if plain[i] == 0:
					continue
				var p := lane.point((oy + cy) * lane.w + ox + cx)
				if absi(p[0] - b[0]) >= reach or absi(p[1] - b[1]) >= reach:
					continue
				if not shoved:
					costs[i] = 0
				elif costs[i] > 0:
					costs[i] = maxi(costs[i], plain[i] * (100 + r.bodies.push_cost_pct) / r.bodies.pace_pct(b[3]))
	var start := half * side + half
	if costs[start] == 0:
		costs[start] = maxi(plain[start], 100)
	var to := lane.cell(tx, ty)
	var goal := _open(costs, side, to % lane.w - ox, to / lane.w - oy)
	if goal < 0 or goal == start:
		return PackedInt64Array()
	var hit := _search._plan(costs, side, side, start, goal, maxi(lane.min_cost, 1))
	if hit < 0 or hit & 1 == 1:
		return PackedInt64Array()
	var cell := hit >> 1
	return lane.point((oy + cell / side) * lane.w + ox + cell % side)


## The open cell nearest to (cx, cy) in the window, the lowest first; -1 none.
static func _open(costs: PackedInt32Array, side: int, cx: int, cy: int) -> int:
	cx = clampi(cx, 0, side - 1)
	cy = clampi(cy, 0, side - 1)
	var best := -1
	var best_d := 1 << 30
	for y in range(maxi(cy - NEAR, 0), mini(cy + NEAR + 1, side)):
		for x in range(maxi(cx - NEAR, 0), mini(cx + NEAR + 1, side)):
			var d := (x - cx) * (x - cx) + (y - cy) * (y - cy)
			if costs[y * side + x] > 0 and d < best_d:
				best = y * side + x
				best_d = d
	return best


## Distance of (x, y) from the segment (ax, ay)-(bx, by), `long` long.
static func _off(ax: int, ay: int, bx: int, by: int, long: int, x: int, y: int) -> int:
	var along := clampi(Fixed.mul_ratio(x - ax, bx - ax, long) + Fixed.mul_ratio(y - ay, by - ay, long), 0, long)
	return Fixed.distance(x, y, ax + Fixed.mul_ratio(bx - ax, along, long), ay + Fixed.mul_ratio(by - ay, along, long))
