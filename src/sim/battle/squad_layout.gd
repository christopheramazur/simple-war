class_name SquadLayout
extends RefCounted
## Where each unit of a squad belongs under the momentum model (GDD 02 §2.16 A
## squad in motion, sw-ln92.3). Replaces FormationFit there.
##
## With room for the whole formation it stands round its anchor as drawn.
## Otherwise its rows follow the way the anchor came (its trail), each as wide
## as the ground there allows: one row spreads into several where it is narrow
## and closes up again behind. So a squad in a doorway is wide in front of it,
## a file inside it and wide behind it, and a corner is walked round, not cut.
## Rows keep their order and units keep their side, so nobody crosses over.
##
## A squad that turns back turns `about`: its rear row becomes its front, its
## left its right, and every unit starts from where it already stands.
##
## A pure function of the state. The answer is kept per squad with what it was
## asked (BattleRoute.fits, a cache: never saved or hashed). It works in the
## squad's own frame, so mirrored squads stand mirrored ways.

## Metres between the places along the way whose room is measured. No thicker
## than the thinnest wall a body can't pass.
const STEP: int = Fixed.ONE
## The last bit of room is measured this finely.
const FINE: int = Fixed.ONE / 5

enum { ROWS, POINTS, DEPTH, WAYS, OPEN }


## [unit rows, front first; their points [x0, y0, ...] in that order; how far
## behind the anchor the last row stands (fixed); the way each unit walks there
## [ux, uy, ...]; whether it stands as drawn, in the open].
static func of(state: BattleState, row: int) -> Array:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var st := sq.tmpl[row]
	var sid := sq.id_at(row)
	var trail: PackedInt64Array = state.trails.get(sid, PackedInt64Array())
	var asked := PackedInt64Array([st, sq.ax[row], sq.ay[row], sq.facing[row], sq.about[row], sq.moving[row],
		sq.wx[row], sq.wy[row], sq.form_size[row], sq.arranged[row], MovementSystem.coherency_m(state, row), trail.size()])
	asked.append_array(trail)
	var members := PackedInt64Array()
	var hp := u.hp
	var slot := u.slot
	for urow in Centroids.units_of(state, row):
		if hp[urow] > 0:
			members.append(urow)
			asked.append((urow << 32) | slot[urow])
	var fits := KnownGround.routes(state, sq.player[row]).fits
	var kept: Array = fits.get(sid, [])
	if kept.size() == 2 and kept[0] == asked:
		return kept[1]
	var out := _lay(state, row, members, trail)
	fits[sid] = [asked, out]
	return out


## The point of one unit of the squad.
static func point(state: BattleState, urow: int, row: int) -> PackedInt64Array:
	var all := of(state, row)
	var i := (all[ROWS] as PackedInt64Array).find(urow)
	if i < 0:
		return PackedInt64Array([state.squads.ax[row], state.squads.ay[row]])
	return (all[POINTS] as PackedInt64Array).slice(2 * i, 2 * i + 2)


static func _lay(state: BattleState, row: int, members: PackedInt64Array, trail: PackedInt64Array) -> Array:
	var r := state.rules
	var sq := state.squads
	var st := sq.tmpl[row]
	var slots := MovementSystem._slot_members(state, row)
	var shape := r.sq_shape[st]
	var spacing := r.sq_spacing[st]
	var place := SquadLanes.places(r, shape, slots, spacing, sq.arranged[row])
	var deep := 0
	for k in range(0, place.size(), 2):
		deep = maxi(deep, place[k])
	var about := sq.about[row] == 1
	# Units by how far back their row is, then left to right.
	var keys := PackedInt64Array()
	var drawn := PackedInt64Array()
	var widest := 0
	var slot_of := state.units.slot
	for urow in members:
		var slot := slot_of[urow]
		var back := place[2 * slot]
		var side := place[2 * slot + 1]
		if about:
			back = deep - back
			side = -side
		widest = maxi(widest, absi(side))
		drawn.append(back)
		drawn.append(side)
		# Row, then side, to 1/256 m; then the unit's place in the squad.
		keys.append(((back >> 8) << 32) | (((side >> 8) + (1 << 19)) << 12) | keys.size())
	keys.sort()
	var n := keys.size()
	var rows := PackedInt64Array()
	var backs := PackedInt64Array()
	var sides := PackedInt64Array()
	for key in keys:
		var k := key & 0xFFF
		rows.append(members[k])
		backs.append(drawn[2 * k])
		sides.append(drawn[2 * k + 1])
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var pts := PackedInt64Array()
	pts.resize(2 * n)
	if n == 0:
		return [rows, pts, 0, PackedInt64Array(), true]
	var foot := r.sq_foot[st]
	var lane := KnownGround.body_lane(state, row)
	var c := Fixed.fcos(sq.facing[row])
	var s := Fixed.fsin(sq.facing[row])
	var half := maxi(widest, backs[n - 1])
	var edge := half + foot / 2
	var inside := ax >= edge and ay >= edge and ax <= Fixed.from_int(r.width) - edge and ay <= Fixed.from_int(r.height) - edge
	# Square rings reach farther along a diagonal than half does.
	if inside and (lane.room_at(ax, ay) - 2) * Fixed.ONE >= Fixed.length(widest, backs[n - 1]):
		var ways := PackedInt64Array()
		for i in n:
			ways.append(c)
			ways.append(s)
			pts[2 * i] = ax - Fixed.mul(backs[i], c) - Fixed.mul(sides[i], s)
			pts[2 * i + 1] = ay - Fixed.mul(backs[i], s) + Fixed.mul(sides[i], c)
		return [rows, pts, backs[n - 1], ways, true]
	return _flow(state, row, rows, backs, sides, widest, lane, trail)


## The rows laid along the trail (see the class).
static func _flow(state: BattleState, row: int, rows: PackedInt64Array, backs: PackedInt64Array, sides: PackedInt64Array, widest: int, lane: RouteLane, trail: PackedInt64Array) -> Array:
	var r := state.rules
	var sq := state.squads
	var st := sq.tmpl[row]
	var foot := r.sq_foot[st]
	var file := foot + r.motion.file_gap
	var rank := foot + r.motion.rank_gap
	var n := rows.size()
	# The places along the way: ahead on the leg first, the anchor, then back
	# down the trail. px, py the place; ux, uy the way it is walked.
	var px := PackedInt64Array()
	var py := PackedInt64Array()
	var ux := PackedInt64Array()
	var uy := PackedInt64Array()
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var c := Fixed.fcos(sq.facing[row])
	var s := Fixed.fsin(sq.facing[row])
	var first := 0
	if sq.moving[row] == 1 and SquadMarch._off(sq.facing[row], Fixed.atan2(sq.wy[row] - ay, sq.wx[row] - ax)) <= Fixed.ANGLE_QUARTER:
		var to := Fixed.distance(ax, ay, sq.wx[row], sq.wy[row])
		var ahead := mini(widest, to) / STEP
		for k in range(ahead, 0, -1):
			px.append(ax + Fixed.mul_ratio(sq.wx[row] - ax, k * STEP, to))
			py.append(ay + Fixed.mul_ratio(sq.wy[row] - ay, k * STEP, to))
			ux.append(c)
			uy.append(s)
		first = ahead
	var need := mini(maxi(backs[n - 1] + widest, (n - 1) * rank), r.sq_coherency[st] + 4 * Fixed.ONE) / STEP + 1
	_back(px, py, ux, uy, ax, ay, c, s, trail, need)
	# The room on each side of every place, then narrowed towards the narrow
	# ones at 45 degrees, so a squad draws in on its way there.
	var left := PackedInt64Array()
	var right := PackedInt64Array()
	var count := px.size()
	left.resize(count)
	right.resize(count)
	var last := count
	for i in count:
		if i > first and not _stands(r, lane, foot, px[i], py[i]):
			last = i
			break
		left[i] = _side(r, lane, foot, px[i], py[i], uy[i], -ux[i], widest)
		right[i] = _side(r, lane, foot, px[i], py[i], -uy[i], ux[i], widest)
	for i in range(1, last):
		left[i] = mini(left[i], left[i - 1] + STEP)
		right[i] = mini(right[i], right[i - 1] + STEP)
	for i in range(last - 2, -1, -1):
		left[i] = mini(left[i], left[i + 1] + STEP)
		right[i] = mini(right[i], right[i + 1] + STEP)
	var out_rows := PackedInt64Array()
	var ways_out := PackedInt64Array()
	var pts := PackedInt64Array()
	var radius := MovementSystem.coherency_m(state, row)
	var hold := maxi(radius - r.motion.lag_full, 0)
	var slim := (GapCheck.width(r, foot, GapCheck.files(r, foot, n, radius)) - foot) / 2
	var at := 0  # metres behind the anchor
	var carry := 0  # how much farther back than drawn the rows have come
	var i := 0
	var rest_of := PackedInt64Array()  # of a folded row, short of a full rank
	while i < n:
		var back := backs[i]
		var queue := PackedInt64Array()  # indices, left to right
		while i < n and backs[i] == back:
			queue.append(i)
			i += 1
		at = maxi(at, back + carry)
		var folded := false
		while not queue.is_empty() or not rest_of.is_empty():
			var p := mini(first + at / STEP, last - 1)
			# Inside the coherency circle, with room to stretch.
			var lim_l := mini(left[p], maxi(_within(px[p] - ax, py[p] - ay, uy[p], -ux[p], hold), slim))
			var lim_r := mini(right[p], maxi(_within(px[p] - ax, py[p] - ay, -uy[p], ux[p], hold), slim))
			if not rest_of.is_empty():
				# The rank fills up from the middle of the row behind.
				var more := clampi((lim_l + lim_r) / file + 1 - rest_of.size(), 0, queue.size())
				var from := _middle(sides, queue, more) if more > 0 else 0
				var rank_of := _by_side(sides, rest_of + queue.slice(from, from + more))
				var behind := queue.slice(0, from) + queue.slice(from + more)
				rest_of = PackedInt64Array()
				_rank(rank_of, sides, lim_l, lim_r, r.sq_spacing[st], rows, px, py, ux, uy, p, at - (p - first) * STEP if p < last - 1 else 0, out_rows, pts, ways_out)
				queue = behind
				folded = true
				if not queue.is_empty():
					at += rank
				continue
			var m := queue.size()
			var lo := sides[queue[0]]
			var hi := sides[queue[m - 1]]
			var past := at - (p - first) * STEP if p < last - 1 else 0
			if hi - lo <= lim_l + lim_r:
				# As drawn, moved aside if one side is short of room.
				var aside := maxi(-lim_l - lo, 0) - maxi(hi - lim_r, 0)
				for q in queue:
					_place(rows[q], px[p], py[p], ux[p], uy[p], past, sides[q] + aside, out_rows, pts, ways_out)
				break
			var fit := mini((lim_l + lim_r) / file + 1, m)
			if folded and m < fit and i < n:
				rest_of = queue
				break
			# The middle ones go first, the wings fold in behind them.
			var from := _middle(sides, queue, fit)
			_rank(queue.slice(from, from + fit), sides, lim_l, lim_r, r.sq_spacing[st], rows, px, py, ux, uy, p, past, out_rows, pts, ways_out)
			queue = queue.slice(0, from) + queue.slice(from + fit)
			if not queue.is_empty():
				folded = true
				if queue.size() < fit and i < n:
					rest_of = queue
					break
				at += rank
		if i < n:
			# A row that folded is followed closely, one that did not as drawn.
			at += rank
			carry = maxi(at - backs[i], 0) if folded else maxi(carry, at - backs[i])
	return [out_rows, pts, at, ways_out, false]


## How far from the point (dx, dy) one can go along the unit vector (nx, ny)
## and stay within `hold` of the origin.
static func _within(dx: int, dy: int, nx: int, ny: int, hold: int) -> int:
	var along := Fixed.mul(dx, nx) + Fixed.mul(dy, ny)
	return Fixed.isqrt(maxi(along * along + hold * hold - dx * dx - dy * dy, 0)) - along


## The places of squad `row` by formation slot, `members` of them; the anchor
## where nobody has the slot.
static func by_slot(state: BattleState, row: int, members: int) -> PackedInt64Array:
	var all := of(state, row)
	var rows: PackedInt64Array = all[ROWS]
	var pts: PackedInt64Array = all[POINTS]
	var out := PackedInt64Array()
	for _i in members:
		out.append(state.squads.ax[row])
		out.append(state.squads.ay[row])
	for i in rows.size():
		var slot := state.units.slot[rows[i]]
		if slot >= 0 and slot < members:
			out[2 * slot] = pts[2 * i]
			out[2 * slot + 1] = pts[2 * i + 1]
	return out


## Stands the units of squad `sid` in their places (a squad just put on the
## field): on ground each has room on, none on top of another.
static func stand(state: BattleState, sid: int) -> void:
	if state.rules.motion == null:
		return
	forget(state, sid)
	Centroids.update(state)
	var all := of(state, state.squads.row_of(sid))
	var rows: PackedInt64Array = all[ROWS]
	var pts: PackedInt64Array = all[POINTS]
	var u := state.units
	for i in rows.size():
		var uid := u.id_at(rows[i])
		u.set_value(uid, &"x", pts[2 * i])
		u.set_value(uid, &"y", pts[2 * i + 1])


## One rank spread evenly over the room there, no wider than drawn.
static func _rank(who: PackedInt64Array, sides: PackedInt64Array, lim_l: int, lim_r: int, spacing: int, rows: PackedInt64Array, px: PackedInt64Array, py: PackedInt64Array, ux: PackedInt64Array, uy: PackedInt64Array, p: int, past: int, out_rows: PackedInt64Array, pts: PackedInt64Array, ways: PackedInt64Array) -> void:
	var m := who.size()
	var pitch := mini((lim_l + lim_r) / maxi(m - 1, 1), spacing)
	# In the middle of the room, but no farther from the way than it must be.
	var half := (m - 1) * pitch / 2
	var mid := maxi(half - lim_l, 0) - maxi(half - lim_r, 0)
	for k in m:
		_place(rows[who[k]], px[p], py[p], ux[p], uy[p], past, mid + (2 * k - (m - 1)) * pitch / 2, out_rows, pts, ways)


static func _place(urow: int, x: int, y: int, dx: int, dy: int, past: int, side: int, out_rows: PackedInt64Array, pts: PackedInt64Array, ways: PackedInt64Array) -> void:
	out_rows.append(urow)
	pts.append(x - Fixed.mul(dx, past) - Fixed.mul(dy, side))
	pts.append(y - Fixed.mul(dy, past) + Fixed.mul(dx, side))
	ways.append(dx)
	ways.append(dy)


## Indices by the side they stand on, left to right.
static func _by_side(sides: PackedInt64Array, who: PackedInt64Array) -> PackedInt64Array:
	var keys := PackedInt64Array()
	for k in who:
		keys.append(((sides[k] + (1 << 30)) << 16) | k)
	keys.sort()
	for k in keys.size():
		keys[k] = keys[k] & 0xFFFF
	return keys


## Where the `fit` units nearest the middle start in a row, left to right.
static func _middle(sides: PackedInt64Array, queue: PackedInt64Array, fit: int) -> int:
	var best := 0
	var best_far := 1 << 60
	for from in queue.size() - fit + 1:
		var far := absi(sides[queue[from]] + sides[queue[from + fit - 1]])
		if far < best_far:
			best = from
			best_far = far
	return best


## Places every STEP from the anchor back down the trail, `need` of them, and
## on past its end the way it last ran.
static func _back(px: PackedInt64Array, py: PackedInt64Array, ux: PackedInt64Array, uy: PackedInt64Array, ax: int, ay: int, c: int, s: int, trail: PackedInt64Array, need: int) -> void:
	var x := ax
	var y := ay
	var into := 0  # how far past (x, y) the next place lies
	var left := need
	var dx := c
	var dy := s
	for k in range(0, trail.size(), 2):
		var len := Fixed.distance(trail[k], trail[k + 1], x, y)
		if len <= 0:
			continue
		dx = Fixed.div(x - trail[k], len)
		dy = Fixed.div(y - trail[k + 1], len)
		while into < len and left > 0:
			px.append(x - Fixed.mul(dx, into))
			py.append(y - Fixed.mul(dy, into))
			ux.append(dx)
			uy.append(dy)
			into += STEP
			left -= 1
		into -= len
		x = trail[k]
		y = trail[k + 1]
	while left > 0:
		px.append(x - Fixed.mul(dx, into))
		py.append(y - Fixed.mul(dy, into))
		ux.append(dx)
		uy.append(dy)
		into += STEP
		left -= 1


static func _stands(r: BattleRules, lane: RouteLane, foot: int, x: int, y: int) -> bool:
	return x >= foot / 2 and y >= foot / 2 and x <= Fixed.from_int(r.width) - foot / 2 \
			and y <= Fixed.from_int(r.height) - foot / 2 and lane.fits(x, y, GapCheck.slack(r, foot))


## How far to one side of a place a body still stands, at most `most`.
static func _side(r: BattleRules, lane: RouteLane, foot: int, x: int, y: int, dx: int, dy: int, most: int) -> int:
	var t := 0
	while t < most:
		var qx := x + Fixed.mul(dx, t)
		var qy := y + Fixed.mul(dy, t)
		var next := mini(t + maxi(lane.room_at(qx, qy) - 2, 1) * Fixed.ONE, most)
		if not _stands(r, lane, foot, x + Fixed.mul(dx, next), y + Fixed.mul(dy, next)):
			for k in 5:
				var fine := mini(t + FINE, most)
				if fine == t or not _stands(r, lane, foot, x + Fixed.mul(dx, fine), y + Fixed.mul(dy, fine)):
					return t
				t = fine
			continue
		t = next
	return most


# --- the trail ---------------------------------------------------------------

## The squad turns where its anchor stands: the corner joins its trail, which
## keeps as much of the way as the squad can stretch over.
static func corner(state: BattleState, row: int) -> void:
	var sq := state.squads
	var sid := sq.id_at(row)
	var x := sq.ax[row]
	var y := sq.ay[row]
	var keep := state.rules.sq_coherency[sq.tmpl[row]] + 8 * Fixed.ONE
	var old: PackedInt64Array = state.trails.get(sid, PackedInt64Array())
	if old.is_empty():
		# It came the way it faces.
		old = PackedInt64Array([x - Fixed.mul(Fixed.fcos(sq.facing[row]), keep), y - Fixed.mul(Fixed.fsin(sq.facing[row]), keep)])
	elif Fixed.distance(old[0], old[1], x, y) < Fixed.ONE:
		return
	var out := PackedInt64Array([x, y])
	out.append_array(old)
	var total := 0
	for k in range(2, out.size(), 2):
		total += Fixed.distance(out[k - 2], out[k - 1], out[k], out[k + 1])
		if total >= keep:
			out = out.slice(0, k + 2)
			break
	state.trails[sid] = out


## The squad backs down its own trail: a corner it has reached is behind it no
## longer.
static func back_past(state: BattleState, row: int) -> void:
	var sq := state.squads
	var sid := sq.id_at(row)
	var old: PackedInt64Array = state.trails.get(sid, PackedInt64Array())
	if old.size() >= 2 and Fixed.distance(old[0], old[1], sq.ax[row], sq.ay[row]) < Fixed.ONE:
		if old.size() == 2:
			state.trails.erase(sid)
		else:
			state.trails[sid] = old.slice(2)


## The squad turns about: [x, y] of its new front, where its last row is. Its
## trail becomes the way from there to its old front.
static func turn_about(state: BattleState, row: int) -> PackedInt64Array:
	var sq := state.squads
	var sid := sq.id_at(row)
	var all := of(state, row)
	var left: int = all[DEPTH]
	var trail: PackedInt64Array = PackedInt64Array() if all[OPEN] else state.trails.get(sid, PackedInt64Array())
	var x := sq.ax[row]
	var y := sq.ay[row]
	if left <= 0:
		state.trails.erase(sid)
		return PackedInt64Array([x, y])
	var dx := Fixed.fcos(sq.facing[row])
	var dy := Fixed.fsin(sq.facing[row])
	var out := PackedInt64Array([x, y])
	for k in range(0, trail.size(), 2):
		var long := Fixed.distance(trail[k], trail[k + 1], x, y)
		if long <= 0:
			continue
		dx = Fixed.div(x - trail[k], long)
		dy = Fixed.div(y - trail[k + 1], long)
		if long >= left:
			break
		left -= long
		x = trail[k]
		y = trail[k + 1]
		out = PackedInt64Array([x, y]) + out
	state.trails[sid] = out
	return PackedInt64Array([x - Fixed.mul(dx, left), y - Fixed.mul(dy, left)])


## Something other than its own legs moved the squad.
static func forget(state: BattleState, sid: int) -> void:
	state.trails.erase(sid)
