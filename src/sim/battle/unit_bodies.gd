class_name UnitBodies
extends RefCounted
## Where the parts of a unit are besides the first, which stands at the unit's
## own x and y (BodyPlan; sw-ln92.5). Kept in BattleState.bodies by unit ID,
## battle state like the positions: [x, y of the first part when this was
## written, x, y of each other part, then the corners of the way the first part
## came, newest first]. Written by SquadMotion only.
##
## A unit not in there yet stands as it is laid out at the start: a chain
## straight behind its first part as far as the ground lets it, loose parts in
## their places. One that something else moved (a push, a deployment) since is
## moved along, or laid out again where that would put it into a wall.


## The record of unit row `row` as it stands now; empty for a unit of one part.
static func of(state: BattleState, row: int) -> PackedInt64Array:
	return at(state, row, state.units.x[row], state.units.y[row], state.units.facing[row])


## The same with its first part at (x, y), facing `facing`: for SquadMotion,
## which holds those columns while it runs.
static func at(state: BattleState, row: int, x: int, y: int, facing: int) -> PackedInt64Array:
	var u := state.units
	var plan := state.rules.ut_plan[u.tmpl[row]]
	if plan == null or plan.count() == 0:
		return PackedInt64Array()
	var was: PackedInt64Array = state.bodies.get(u.id_at(row), PackedInt64Array())
	if not was.is_empty() and was[0] == x and was[1] == y:
		return was
	var lane := KnownGround.true_lane(state, state.squads.row_of(u.squad[row]))
	if not was.is_empty():
		var dx := x - was[0]
		var dy := y - was[1]
		var moved := was.duplicate()
		var slack := _slack(state, row)
		var fits := true
		for k in range(0, moved.size(), 2):
			moved[k] += dx
			moved[k + 1] += dy
			fits = fits and _stands(state.rules, lane, moved[k], moved[k + 1], slack)
		if fits:
			return moved
	return _laid(state, row, plan, lane, x, y, facing)


## The places of the other parts: [x, y, ...].
static func points(state: BattleState, row: int) -> PackedInt64Array:
	var b := of(state, row)
	return b.slice(2, 2 + 2 * state.rules.ut_plan[state.units.tmpl[row]].count()) if not b.is_empty() else b


static func _stands(r: BattleRules, lane: RouteLane, x: int, y: int, slack: int) -> bool:
	return x >= 0 and y >= 0 and x < Fixed.from_int(r.width) and y < Fixed.from_int(r.height) and lane.fits(x, y, slack)


static func _slack(state: BattleState, row: int) -> int:
	return GapCheck.slack(state.rules, state.rules.sq_foot[state.squads.tmpl[state.squads.row_of(state.units.squad[row])]])


static func _laid(state: BattleState, row: int, plan: BodyPlan, lane: RouteLane, x: int, y: int, facing: int) -> PackedInt64Array:
	var r := state.rules
	var out := PackedInt64Array([x, y])
	var slack := _slack(state, row)
	if plan.chain:
		var bx := -Fixed.fcos(facing)
		var by := -Fixed.fsin(facing)
		var ex := x
		var ey := y
		for _i in 2 * plan.count() * plan.link / Fixed.ONE:
			if not _stands(r, lane, ex + bx / 2, ey + by / 2, slack):
				break
			ex += bx / 2
			ey += by / 2
		out.append_array(along(plan, x, y, PackedInt64Array([ex, ey])))
		out.append(ex)
		out.append(ey)
		return out
	var turned := -1 if r.turned(state.squads.player[state.squads.row_of(state.units.squad[row])]) else 1
	for i in plan.count():
		var px := x + turned * plan.place_x[i]
		var py := y + turned * plan.place_y[i]
		var ok := _stands(r, lane, px, py, slack) and lane.sees(x, y, px, py)
		out.append(px if ok else x)
		out.append(py if ok else y)
	return out


## Where a chain's parts are with its first at (x, y) and `trail` the way it
## came: each `link` farther back along it, and at its end beyond that.
static func along(plan: BodyPlan, x: int, y: int, trail: PackedInt64Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	var left := plan.link
	var k := 0
	for _i in plan.count():
		while k < trail.size():
			var long := Fixed.distance(x, y, trail[k], trail[k + 1])
			if long > left:
				x += Fixed.mul_ratio(trail[k] - x, left, long)
				y += Fixed.mul_ratio(trail[k + 1] - y, left, long)
				break
			left -= long
			x = trail[k]
			y = trail[k + 1]
			k += 2
		out.append(x)
		out.append(y)
		if k < trail.size():
			left = plan.link
	return out


## The trail after a step from (x, y) to (nx, ny), no longer than `keep`.
static func walked(trail: PackedInt64Array, x: int, y: int, nx: int, ny: int, keep: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	# Straight on: the last corner still is the last.
	var on := not trail.is_empty() and (x - trail[0]) * (ny - y) == (y - trail[1]) * (nx - x) \
			and (x - trail[0]) * (nx - x) + (y - trail[1]) * (ny - y) >= 0
	if not on:
		out.append(x)
		out.append(y)
	out.append_array(trail)
	var long := 0
	var px := nx
	var py := ny
	for k in range(0, out.size(), 2):
		long += Fixed.distance(px, py, out[k], out[k + 1])
		if long >= keep:
			return out.slice(0, k + 2)
		px = out[k]
		py = out[k + 1]
	return out
