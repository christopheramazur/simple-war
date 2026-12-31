class_name WorkshopPlacing
extends RefCounted
## Where a squad dragged in the workshop's editor may stand. The battle puts
## each unit that starts off the field or in a wall on the nearest open point
## (BattleSetup.spawn_squad), so a squad pushed against an edge starts as a
## pile. `fit` gives the nearest place where its whole formation has room, and
## `units_at` the units' points there, as the battle will spawn them.

## How far from the wanted point a place is looked for, and how finely (m).
const LOOK_M: float = 16.0
const STEP_M: float = 0.5


## The nearest anchor to (x, y) metres where every unit of squad `sid`, facing
## `degrees`, stands on open ground inside the field; (x, y) itself when there
## is none near.
static func fit(state: BattleState, sid: int, at: Vector2, degrees: float) -> Vector2:
	var r := state.rules
	var offs := _offsets(state, sid, degrees)
	var low := Vector2.ZERO
	var high := Vector2.ZERO
	for o: Vector2 in offs.values():
		low = low.min(o)
		high = high.max(o)
	var least := (-low * 10.0).ceil() / 10.0
	var most := ((Vector2(r.width, r.height) - high) * 10.0 - Vector2(0.5, 0.5)).floor() / 10.0
	if least.x > most.x or least.y > most.y:
		return at  # the formation is larger than the field
	var want := at.clamp(least, most).snapped(Vector2(0.1, 0.1))
	var st := state.squads.tmpl[state.squads.row_of(sid)]
	if _stands(r, st, want, offs):
		return want
	var best := at
	var best_d := INF
	for ring in range(1, int(LOOK_M / STEP_M) + 1):
		if best_d <= pow(ring * STEP_M, 2):
			break  # nothing on this ring or beyond is nearer
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var p := want + Vector2(dx, dy) * STEP_M
				var d := p.distance_squared_to(want)
				if d < best_d and p == p.clamp(least, most) and _stands(r, st, p, offs):
					best = p
					best_d = d
	return best


## Unit ID -> its point (metres) with the squad's anchor at `at`.
static func units_at(state: BattleState, sid: int, at: Vector2, degrees: float) -> Dictionary:
	var offs := _offsets(state, sid, degrees)
	for uid: int in offs:
		offs[uid] += at
	return offs


static func _offsets(state: BattleState, sid: int, degrees: float) -> Dictionary:
	var r := state.rules
	var row := state.squads.row_of(sid)
	var st := state.squads.tmpl[row]
	var angle := roundi(degrees * Fixed.ANGLE_FULL / 360.0) & Fixed.ANGLE_MASK
	var out := {}
	var u := state.units
	for urow in u.count():
		if u.squad[urow] == sid:
			var o := Formation.offset(r.sq_shape[st], u.slot[urow], r.sq_members[st].size(), r.sq_spacing[st], angle)
			out[u.id_at(urow)] = Vector2(o[0], o[1]) / float(Fixed.ONE)
	return out


static func _stands(r: BattleRules, st: int, at: Vector2, offs: Dictionary) -> bool:
	if not _open(r, st, at):
		return false
	for o: Vector2 in offs.values():
		if not _open(r, st, at + o):
			return false
	return true


static func _open(r: BattleRules, st: int, p: Vector2) -> bool:
	if r.terrain.size() < r.width * r.height:
		return true
	var costs: PackedInt32Array = r.rt_cost[r.sq_route_class[st]]
	return costs[r.terrain[clampi(int(p.y), 0, r.height - 1) * r.width + clampi(int(p.x), 0, r.width - 1)]] > 0
