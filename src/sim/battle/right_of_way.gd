class_name RightOfWay
extends RefCounted
## Who goes first where two friendly squads want through one gap (GDD 02 §2.16
## Narrow gaps, Opposite flows in one gap; sw-ln92.4). Asked by SquadMarch
## every tick; it keeps no state, so it can't disagree with a saved battle.
##
## A squad looks along its route, up to gap_look_m, for a stretch of ground too
## narrow for it and a friend side by side, and follows that stretch to its
## end. Where the stretches of two squads share ground, the one with less way
## left to its own exit goes first (ties: the lower row). The other stands
## gap_wait_m before its entry:
##   - against the first one's way: until all of the first are out;
##   - behind it, going the same way: until all of the first are in.
## A squad that already stands in the gap and must let another through backs
## out of it (`way_out`).
##
## In the open two squads pass through each other, but ground where three or more
## cross holds only so many bodies. So squads are let on to it one by one, those
## already in it first, then by row: one that would make it more than
## cross_units with two or more others stands where it is until some are through
## (`_crossings`). The first in line never waits, so somebody always goes.

## The longest stretch followed, metres.
const LONGEST: int = 96
## Two places this near are the same ground.
const SHARED: int = Fixed.ONE * 3 / 2

enum { GO, WAIT, BACK, STAND }

## A stretch: metres to its entry and to its exit along the way (fixed), its
## places a metre apart [x0, y0, ...], and its least width in cells.
enum { ENTRY, EXIT, POINTS, WIDTH }


## What each squad does this tick, by row. `dests` as SquadMarch.plan has them.
static func of(state: BattleState, dests: Array[PackedInt64Array]) -> PackedByteArray:
	var sq := state.squads
	var n := sq.count()
	var out := PackedByteArray()
	out.resize(n)
	var sides := {}
	for row in n:
		if dests[row].is_empty() or not sq.is_active(row) or sq.alive[row] == 0:
			continue
		if sq.blocked[row] == 1 and sq.moving[row] == 0:
			continue  # it has gone as far as it can, and wants through nothing
		if not sides.has(sq.player[row]):
			sides[sq.player[row]] = []
		sides[sq.player[row]].append(row)
	for rows: Array in sides.values():
		if rows.size() < 2:
			continue
		var needs := {}
		var widest := 0
		for row: int in rows:
			needs[row] = GapCheck.need(state, row)
			widest = maxi(widest, needs[row])
		var gaps := {}
		for row: int in rows:
			var gap := stretch(state, row, dests[row], needs[row] + widest)
			if not gap.is_empty():
				gaps[row] = gap
		_crossings(state, rows, dests, out)
		for row: int in gaps:
			for other: int in rows:
				if other != row and _yields(state, row, other, gaps, needs):
					out[row] = BACK if gaps[row][ENTRY] == 0 else maxi(out[row], WAIT)
					break
	return out


static func _crossings(state: BattleState, rows: Array, dests: Array[PackedInt64Array], out: PackedByteArray) -> void:
	var r := state.rules
	var sq := state.squads
	if rows.size() < 3 or r.motion.cross_units <= 0:
		return
	# Who crosses whose way, and who is at it already.
	var meets := {}
	var inside := {}
	for row: int in rows:
		meets[row] = []
	for i in rows.size():
		for k in range(i + 1, rows.size()):
			var a: int = rows[i]
			var b: int = rows[k]
			var far := _crossing(state, a, b, dests)
			if far < 0:
				continue
			meets[a].append(b)
			meets[b].append(a)
			if far == 0:
				inside[a] = true
				inside[b] = true
	var let_on := {}
	for row: int in inside:
		let_on[row] = true
	for row: int in rows:
		if let_on.has(row):
			continue
		var others := 0
		var bodies := sq.alive[row]
		for other: int in meets[row]:
			if let_on.has(other):
				others += 1
				bodies += sq.alive[other]
		if others >= 2 and bodies > r.motion.cross_units:
			out[row] = STAND
		else:
			let_on[row] = true


## How far off the ways of two squads cross, metres (fixed): 0 when they are at
## it, -1 when they don't, or not within gap_look_m.
static func _crossing(state: BattleState, a: int, b: int, dests: Array[PackedInt64Array]) -> int:
	var sq := state.squads
	var r := state.rules
	var ax := sq.wx[a] - sq.cx[a]
	var ay := sq.wy[a] - sq.cy[a]
	var bx := sq.wx[b] - sq.cx[b]
	var by := sq.wy[b] - sq.cy[b]
	var la := Fixed.length(ax, ay)
	var lb := Fixed.length(bx, by)
	if la < Fixed.ONE or lb < Fixed.ONE:
		return -1
	var vx := Fixed.div(ax, la) - Fixed.div(bx, lb)
	var vy := Fixed.div(ay, la) - Fixed.div(by, lb)
	var v := Fixed.length(vx, vy)
	if v < Fixed.HALF:
		return -1  # the same way, more or less
	var px := sq.cx[b] - sq.cx[a]
	var py := sq.cy[b] - sq.cy[a]
	var room := (r.sq_footprint[sq.tmpl[a]] + r.sq_footprint[sq.tmpl[b]]) / 2
	if Fixed.length(px, py) < room:
		return 0
	# Metres each has walked when they are nearest.
	var on := Fixed.div(Fixed.div(Fixed.mul(px, vx) + Fixed.mul(py, vy), v), v)
	if on <= 0 or on > r.motion.gap_look or on > room + mini(Fixed.distance(sq.ax[a], sq.ay[a], dests[a][0], dests[a][1]), Fixed.distance(sq.ax[b], sq.ay[b], dests[b][0], dests[b][1])):
		return -1
	return on if Fixed.length(px - Fixed.mul(vx, on), py - Fixed.mul(vy, on)) < room else -1


static func _yields(state: BattleState, row: int, other: int, gaps: Dictionary, needs: Dictionary) -> bool:
	var sq := state.squads
	var mine: Array = gaps[row]
	if mine[WIDTH] >= needs[row] + needs[other]:
		return false
	var pts: PackedInt64Array = mine[POINTS]
	var last := pts.size() - 2
	var dx := pts[last] - pts[0]
	var dy := pts[last + 1] - pts[1]
	if last == 0:
		dx = pts[0] - sq.ax[row]
		dy = pts[1] - sq.ay[row]
	if gaps.has(other):
		var theirs: Array = gaps[other]
		if _share(pts, theirs[POINTS]):
			if theirs[EXIT] > mine[EXIT] or (theirs[EXIT] == mine[EXIT] and other > row):
				return false
			var q: PackedInt64Array = theirs[POINTS]
			var ex := q[q.size() - 2] - (q[0] if q.size() > 2 else sq.ax[other])
			var ey := q[q.size() - 1] - (q[1] if q.size() > 2 else sq.ay[other])
			if Fixed.mul(ex, dx) + Fixed.mul(ey, dy) < 0:
				return true
			# Behind it: once in, there is nothing to wait for.
			return mine[ENTRY] > 0 and _outside(state, other, pts)
	# Its front is through: its rear may still be in there.
	var against := Fixed.mul(Fixed.fcos(sq.facing[other]), dx) + Fixed.mul(Fixed.fsin(sq.facing[other]), dy) < 0
	return against and _inside(state, other, pts)


static func _share(a: PackedInt64Array, b: PackedInt64Array) -> bool:
	for i in range(0, a.size(), 2):
		for k in range(0, b.size(), 2):
			if absi(a[i] - b[k]) < SHARED and absi(a[i + 1] - b[k + 1]) < SHARED:
				return true
	return false


## True if a unit of the squad stands in the stretch.
static func _inside(state: BattleState, row: int, pts: PackedInt64Array) -> bool:
	var u := state.units
	for k in Centroids.units_of(state, row):
		if u.hp[k] > 0:
			for i in range(0, pts.size(), 2):
				if absi(u.x[k] - pts[i]) < SHARED and absi(u.y[k] - pts[i + 1]) < SHARED:
					return true
	return false


## True if a unit of the squad is still on the near side of the stretch.
static func _outside(state: BattleState, row: int, pts: PackedInt64Array) -> bool:
	var u := state.units
	var last := pts.size() - 2
	var dx := pts[last] - pts[0]
	var dy := pts[last + 1] - pts[1]
	if last == 0:
		dx = pts[0] - state.squads.ax[row]
		dy = pts[1] - state.squads.ay[row]
	for k in Centroids.units_of(state, row):
		if u.hp[k] > 0 and Fixed.mul(u.x[k] - pts[0], dx) + Fixed.mul(u.y[k] - pts[1], dy) < 0:
			return true
	return false


## The first stretch of the squad's way narrower than `wide` cells, or empty.
static func stretch(state: BattleState, row: int, dest: PackedInt64Array, wide: int) -> Array:
	var r := state.rules
	var sq := state.squads
	var body := KnownGround.body_lane(state, row)
	var cells := body.wide - 1
	# So much room all round and nothing near is narrow.
	var enough := (wide - cells) / 2 + 1
	var x := sq.ax[row]
	var y := sq.ay[row]
	if (body.room_at(x, y) - enough) * Fixed.ONE > r.motion.gap_look:
		return []
	var lane := KnownGround.squad_lane(state, row)
	var cls := r.sq_route_class[sq.tmpl[row]]
	var pts := PackedInt64Array()
	var least := 1 << 20
	var entry := 0
	var gone := 0
	var tx := sq.wx[row]
	var ty := sq.wy[row]
	var final := sq.route[row] == 2
	while true:
		var long := Fixed.distance(x, y, tx, ty)
		var on := 0
		while on <= long:
			var px := x if long == 0 else x + Fixed.mul_ratio(tx - x, on, long)
			var py := y if long == 0 else y + Fixed.mul_ratio(ty - y, on, long)
			var room := body.room_at(px, py)
			var width := 2 * room - 1 + cells
			if width < wide:
				if pts.is_empty():
					entry = gone + on
				pts.append(px)
				pts.append(py)
				least = mini(least, width)
				if pts.size() >= 2 * LONGEST:
					return [entry, gone + on, pts, least]
				on += Fixed.ONE
			elif not pts.is_empty():
				return [entry, gone + on, pts, least]
			else:
				on += maxi(room - enough, 1) * Fixed.ONE
				if gone + on > r.motion.gap_look:
					return []
		gone += long
		if final:
			break
		x = tx
		y = ty
		var next := KnownGround.routes(state, sq.player[row]).lane_leg(r, cls, lane, body, x, y, dest[0], dest[1])
		if next.size() != 6 or (next[0] == x and next[1] == y):
			break
		tx = next[0]
		ty = next[1]
		final = next[2] == 1
	return [entry, gone, pts, least] if not pts.is_empty() else []


## The nearest place back along the way the squad came that is wide enough to
## let another through, and gap_wait_m on; empty with none.
static func way_out(state: BattleState, row: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var body := KnownGround.body_lane(state, row)
	var trail: PackedInt64Array = state.trails.get(sq.id_at(row), PackedInt64Array())
	var way := PackedInt64Array([sq.ax[row], sq.ay[row]])
	if trail.is_empty():
		way.append(way[0] - Fixed.mul(Fixed.fcos(sq.facing[row]), LONGEST * Fixed.ONE))
		way.append(way[1] - Fixed.mul(Fixed.fsin(sq.facing[row]), LONGEST * Fixed.ONE))
	else:
		way.append_array(trail)
	var wide := 2 * GapCheck.need(state, row) + body.wide
	for back in LONGEST:
		var p := SquadMotion._along(way, back * Fixed.ONE)
		if 2 * body.room_at(p[0], p[1]) - 1 + body.wide - 1 >= wide:
			var on := SquadMotion._along(way, back * Fixed.ONE + r.motion.gap_wait)
			return on if body.room_at(on[0], on[1]) > 0 else p
	return PackedInt64Array()
