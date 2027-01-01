class_name SquadLanes
extends RefCounted
## Lanes inside a squad (GDD 02 §2.16 Firing lanes and coordination,
## sw-ln92.8): a squad stands so that its units don't block each other.
##
## - Its *arrangement* (BattleSquads.arranged) says how its places differ from
##   the drawn formation: rows staggered sideways, or the squad re-ranked into
##   fewer, wider ranks. Every `every` ticks a squad with a foe in or near reach
##   scores each one it has room for: what its units' clear lanes are worth,
##   less the walking. SquadLayout lays the places out. It is re-ranked only
##   once it fights: before that the front would wait for the rest to come up,
##   and fire later (sw-ln92.8: 2.1 s for a file of ten).
## - Units with different weapons *trade* places when that puts the one that
##   makes more of a lane where the lane is clear.
## - A unit at a firing position behind a squad-mate looks for a better one near
##   by. That is FiringPositions' search, under its cap; the tests are here.
##
## Friends of other squads are FireLanes' business. Pure geometry on true
## positions: a drill, not a judgement.

## An arrangement is 0 (as drawn) or n: its rows take turns in n steps to the
## side. Plus RANKED: it is laid out anew in n ranks first.
const RANKED: int = 16
## Numbers per squad-mate in `mates`.
const M: int = 6


## The places [back, side, ...] (fixed, by slot) of a formation under
## arrangement `code`: how far behind the front and how far to the right. Kept
## per rules while squads arrange themselves (BattleRules.lane_memo, derived).
static func places(r: BattleRules, shape: int, slots: int, spacing: int, code: int) -> PackedInt64Array:
	if r.squad_lanes == null:
		return _places(shape, slots, spacing, code)
	var key := [&"places", shape, slots, spacing, code]
	if not r.lane_memo.has(key):
		r.lane_memo[key] = _places(shape, slots, spacing, code)
	return r.lane_memo[key]


static func _places(shape: int, slots: int, spacing: int, code: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for slot in slots:
		out.append(-Formation.local_x(shape, slot, slots, spacing))
		out.append(Formation.local_y(shape, slot, slots, spacing))
	var n := code % RANKED
	if code >= RANKED:
		out = _ranked(out, slots, spacing, n)
	if n > 1:
		for slot in slots:
			var k := Fixed.round_div(out[2 * slot], spacing) % n
			out[2 * slot + 1] += Fixed.round_div((2 * k - (n - 1)) * spacing, 2 * n)
	return out


## The same units in `n` ranks: the foremost fill the front one, and within a
## rank everybody keeps its side. A file opens from its middle to both sides.
static func _ranked(drawn: PackedInt64Array, slots: int, spacing: int, n: int) -> PackedInt64Array:
	var wide := (slots + n - 1) / n
	var order := []
	for slot in slots:
		order.append([drawn[2 * slot], drawn[2 * slot + 1], slot])
	order.sort()
	var out := PackedInt64Array()
	out.resize(2 * slots)
	for k in n:
		var rank := []
		for i in range(k * wide, mini((k + 1) * wide, slots)):
			rank.append([order[i][1], i if i % 2 == 1 else -i, order[i][2]])
		rank.sort()
		for i in rank.size():
			out[2 * rank[i][2]] = k * spacing
			out[2 * rank[i][2] + 1] = Fixed.round_div((2 * i - (rank.size() - 1)) * spacing, 2)
	return out


## Every squad whose turn it is looks at its arrangement. Run by MovementSystem
## before the firing positions. Squads take turns by their number on their side.
static func run(state: BattleState) -> void:
	var l := state.rules.squad_lanes
	var sq := state.squads
	var number := {}
	for row in sq.count():
		var side := sq.player[row]
		var nth: int = number.get(side, 0)
		number[side] = nth + 1
		if (state.tick + nth) % l.every == 0 and sq.is_active(row) and sq.alive[row] > 1:
			_look(state, row)


static func _look(state: BattleState, row: int) -> void:
	var l := state.rules.squad_lanes
	var sq := state.squads
	if sq.order[row] == BattleSquads.Order.HOLD and sq.held[row] == 1:
		return
	var walks := sq.moving[row] == 1
	if walks and sq.order[row] != BattleSquads.Order.ATTACK \
			and Fixed.distance(sq.ax[row], sq.ay[row], sq.tx[row], sq.ty[row]) < l.freeze:
		return
	var settled := sq.arranged_tick[row] == 0 or state.tick - sq.arranged_tick[row] >= l.settle
	var foe := foe_of(state, row)
	if foe < 0:
		if settled and sq.arranged[row] != 0:
			_arrange(state, row, 0)
		return
	var rows := PackedInt64Array()
	for urow in Centroids.units_of(state, row):
		if state.units.hp[urow] > 0:
			rows.append(urow)
	var needs := _needs(state, row, rows, foe, walks)
	if needs.is_empty():
		return
	var lane := l.lane * l.moving_pct / 100 if walks else l.lane
	if settled:
		var code := _best(state, row, rows, needs, foe, lane)
		if code != sq.arranged[row]:
			_arrange(state, row, code)
	_trade(state, rows, needs, row, foe, lane)


static func _arrange(state: BattleState, row: int, code: int) -> void:
	var sid := state.squads.id_at(row)
	state.squads.set_value(sid, &"arranged", code)
	state.squads.set_value(sid, &"arranged_tick", maxi(state.tick, 1))


## The foe squad `row` arranges itself against: the one it fights, else the one
## it is sent at, else the nearest it sees; -1 with none in reach and `ahead`.
static func foe_of(state: BattleState, row: int) -> int:
	var sq := state.squads
	var me := BattleSquads.bit(sq.player[row])
	for id: int in [sq.engaged[row], sq.target[row] if sq.order[row] == BattleSquads.Order.ATTACK else -1]:
		var t := sq.row_of(id) if id >= 0 else -1
		if t >= 0 and sq.is_active(t) and sq.alive[t] > 0 and sq.seen_by[t] & me != 0 and _far(sq, row, t) <= sq.reach[row] + state.rules.squad_lanes.ahead:
			return t
	var best := -1
	var best_d := sq.reach[row] + state.rules.squad_lanes.ahead
	for t in sq.count():
		if sq.player[t] != sq.player[row] and sq.alive[t] > 0 and sq.seen_by[t] & me != 0 and sq.is_active(t) and _far(sq, row, t) < best_d:
			best_d = _far(sq, row, t)
			best = t
	return best


static func _far(sq: BattleSquads, row: int, t: int) -> int:
	return Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[t], sq.cy[t])


## What a clear lane is worth to each unit, in percent of what it is to the one
## that makes the most of it: half for having one, half for the fire it can keep
## up. 0 for who has no use for one: unarmed, lobbing, unable to fire as it
## moves, or with the foe outside its arc. Empty when that is everybody.
static func _needs(state: BattleState, row: int, rows: PackedInt64Array, foe: int, walks: bool) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var on_move := r.bh_fire_on_move[FiringPositions.bh(state, row)] == 1
	var off := SquadMarch._off(sq.facing[row], Fixed.atan2(sq.cy[foe] - sq.ay[row], sq.cx[foe] - sq.ax[row]))
	var out := PackedInt64Array()
	var most := 0
	for urow in rows:
		var w := u.weapon[urow]
		var m := r.pick_mode(w, walks) if w >= 0 and (on_move or not walks) else -1
		if m >= 0 and r.has_arcs and Muzzle.arc(r, u.tmpl[urow], w) < Fixed.ANGLE_FULL and 2 * off > Muzzle.arc(r, u.tmpl[urow], w):
			m = -1
		var worth := 0
		if m >= 0 and r.md_lobbed[m] == 0 and r.md_indirect[m] == 0:
			# Damage a tick over a whole magazine, by what its user makes of it.
			var shots := maxi(r.md_shots[m], 1)
			var ticks := maxi(r.md_cooldown[m], 1)
			if r.wp_magazine[w] > 0:
				ticks += r.wp_reload[w] * shots / r.wp_magazine[w]
			worth = maxi(Fixed.mul_ratio(r.md_damage[m] * shots, r.ut_proficiency[u.tmpl[urow]], ticks * 100 * Fixed.ONE), 1)
		out.append(worth)
		most = maxi(most, worth)
	if most == 0:
		return PackedInt64Array()
	for i in out.size():
		if out[i] > 0:
			out[i] = 50 + out[i] * 50 / most
	return out


## The arrangement squad `row` does best with against squad `foe`.
static func _best(state: BattleState, row: int, rows: PackedInt64Array, needs: PackedInt64Array, foe: int, lane: int) -> int:
	var r := state.rules
	var l := r.squad_lanes
	var sq := state.squads
	var slot_of := state.units.slot
	var now := sq.arranged[row]
	var shape := r.sq_shape[sq.tmpl[row]]
	var spacing := r.sq_spacing[sq.tmpl[row]]
	var slots := MovementSystem._slot_members(state, row)
	# On its way to a place with a facing it arranges for how it will end.
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var facing := sq.facing[row]
	if sq.moving[row] == 1 and sq.end_facing[row] >= 0:
		ax = sq.tx[row]
		ay = sq.ty[row]
		facing = sq.end_facing[row]
	var c := Fixed.fcos(facing)
	var s := Fixed.fsin(facing)
	var most := mini((KnownGround.body_lane(state, row).room_at(ax, ay) - 2) * Fixed.ONE, MovementSystem.coherency_m(state, row) - r.motion.lag_full)
	var fights := sq.moving[row] == 0 or sq.order[row] in [BattleSquads.Order.ATTACK, BattleSquads.Order.ATTACK_MOVE]
	var codes := PackedInt64Array([0])
	for n in l.ranks:
		if n > 1:
			codes.append(n)
		if now == RANKED + n or (fights and sq.engaged[row] == sq.id_at(foe)):
			codes.append(RANKED + n)
	var was := places(r, shape, slots, spacing, now)
	var best := 0
	var best_score := -(1 << 62)
	for code in codes:
		var at := places(r, shape, slots, spacing, code)
		var xs := PackedInt64Array()
		var ys := PackedInt64Array()
		var far := 0
		var deep := 0
		var walk := 0
		for k in range(0, at.size(), 2):
			deep = maxi(deep, at[k])
		for urow in rows:
			var k := 2 * slot_of[urow]
			var back := at[k]
			var side := at[k + 1]
			walk += Fixed.length(back - was[k], side - was[k + 1])
			far = maxi(far, Fixed.length(back, side))
			if sq.about[row] == 1:
				back = deep - back
				side = -side
			xs.append(ax - Fixed.mul(back, c) - Fixed.mul(side, s))
			ys.append(ay - Fixed.mul(back, s) + Fixed.mul(side, c))
		if code != 0 and far > most:
			continue
		var clear := clear_from(state, rows, xs, ys, sq.cx[foe], sq.cy[foe])
		var score := -walk - (0 if code == now else l.swap * rows.size() / 2)
		for i in rows.size():
			score += clear[i] * needs[i] * lane / 100
		if score > best_score or (score == best_score and code == now):
			best = code
			best_score = score
	return best


## Which of the units `rows`, standing at (xs, ys), have a lane to (tx, ty) past
## each other: 1 or 0 each. Seen from the target, a body hides what is behind it.
static func clear_from(state: BattleState, rows: PackedInt64Array, xs: PackedInt64Array, ys: PackedInt64Array, tx: int, ty: int) -> PackedInt64Array:
	var r := state.rules
	var u := state.units
	var n := rows.size()
	var order := PackedInt64Array()
	var mx := 0
	var my := 0
	for i in n:
		mx += xs[i]
		my += ys[i]
		# Nearest the target first, to 1/256 m; then by row.
		order.append(((Fixed.distance(xs[i], ys[i], tx, ty) >> 8) << 10) | i)
	order.sort()
	var d := maxi(Fixed.distance(mx / n, my / n, tx, ty), 1)
	var dx := Fixed.div(mx / n - tx, d)
	var dy := Fixed.div(my / n - ty, d)
	var out := PackedInt64Array()
	out.resize(n)
	out.fill(1)
	var from := PackedInt64Array()
	var to := PackedInt64Array()
	for key in order:
		var i := key & 1023
		var along := Fixed.mul(xs[i] - tx, dx) + Fixed.mul(ys[i] - ty, dy)
		if along < Fixed.ONE:
			continue  # it is among them
		var w := u.weapon[rows[i]]
		var at := Fixed.div(Fixed.mul(ys[i] - ty, dx) - Fixed.mul(xs[i] - tx, dy), along)
		for k in from.size():
			if at > from[k] and at < to[k]:
				out[i] = 0
				break
		var half := Fixed.div(r.ut_hit[u.tmpl[rows[i]]] / 2 + (r.wp_round[w] / 2 if w >= 0 else 0) + r.squad_lanes.spare, along)
		from.append(at - half)
		to.append(at + half)
	return out


## The two units that gain most from each other's places trade them, if they
## gain enough: a lane, or the way to where their weapon reaches, less the
## walking. At most one pair a look, and nobody leaves a firing position.
static func _trade(state: BattleState, rows: PackedInt64Array, needs: PackedInt64Array, row: int, foe: int, lane: int) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var kind := PackedInt64Array()
	var mixed := false
	for urow in rows:
		kind.append((u.tmpl[urow] << 16) | (u.weapon[urow] + 1) | (1 << 40 if u.fpos[urow] == FiringPositions.HAS else 0))
		mixed = mixed or kind[kind.size() - 1] != kind[0]
	if not mixed:
		return
	var all := SquadLayout.of(state, row)
	var laid: PackedInt64Array = all[SquadLayout.ROWS]
	var pts: PackedInt64Array = all[SquadLayout.POINTS]
	var xs := PackedInt64Array()
	var ys := PackedInt64Array()
	var far := PackedInt64Array()
	for urow in rows:
		var i := laid.find(urow)
		xs.append(pts[2 * i])
		ys.append(pts[2 * i + 1])
		far.append(Fixed.distance(pts[2 * i], pts[2 * i + 1], sq.cx[foe], sq.cy[foe]))
	var clear := clear_from(state, rows, xs, ys, sq.cx[foe], sq.cy[foe])
	var best := r.squad_lanes.swap
	var pair := PackedInt64Array()
	for i in rows.size():
		if kind[i] >> 40 != 0:
			continue
		var a := rows[i]
		for j in range(i + 1, rows.size()):
			if kind[i] == kind[j] or kind[j] >> 40 != 0:
				continue
			var b := rows[j]
			var gain := (clear[j] - clear[i]) * (needs[i] - needs[j]) * lane / 100 \
					+ _short(r, u.weapon[a], far[i]) - _short(r, u.weapon[a], far[j]) \
					+ _short(r, u.weapon[b], far[j]) - _short(r, u.weapon[b], far[i])
			if gain <= best:
				continue
			gain -= maxi(Fixed.distance(u.x[a], u.y[a], xs[j], ys[j]) + Fixed.distance(u.x[b], u.y[b], xs[i], ys[i]) \
					- Fixed.distance(u.x[a], u.y[a], xs[i], ys[i]) - Fixed.distance(u.x[b], u.y[b], xs[j], ys[j]), 0)
			if gain > best:
				best = gain
				pair = PackedInt64Array([a, b])
	if pair.is_empty():
		return
	var slot := u.slot[pair[0]]
	u.set_value(u.id_at(pair[0]), &"slot", u.slot[pair[1]])
	u.set_value(u.id_at(pair[1]), &"slot", slot)


## How far past weapon `w`'s range a foe `far` away is.
static func _short(r: BattleRules, w: int, far: int) -> int:
	return maxi(far - r.wp_range[w], 0) if w >= 0 else 0


# --- spots at firing positions --------------------------------------------------

## Where the living units of squad `row` stand or are about to, M numbers each:
## the unit's row, x, y, half its body, then the point it fires at. The columns
## are FiringPositions' own, half written in its pass.
static func mates(state: BattleState, row: int, tgt: PackedInt64Array, fpos: PackedByteArray, fx: PackedInt64Array, fy: PackedInt64Array) -> PackedInt64Array:
	var u := state.units
	var out := PackedInt64Array()
	for o in Centroids.units_of(state, row):
		if u.hp[o] <= 0:
			continue
		var has := fpos[o] == FiringPositions.HAS
		var x := fx[o] if has else u.x[o]
		var y := fy[o] if has else u.y[o]
		var at := aim_point(state, o, x, y, tgt) if u.weapon[o] >= 0 else PackedInt64Array([x, y])
		out.append_array([o, x, y, state.rules.ut_hit[u.tmpl[o]] / 2, at[0], at[1]])
	return out


## The point unit `urow` fires at from (x, y): its target, else the nearest of
## the foes at `tgt`.
static func aim_point(state: BattleState, urow: int, x: int, y: int, tgt: PackedInt64Array) -> PackedInt64Array:
	var u := state.units
	var t := u.row_of(u.aim_t[urow]) if u.aim_t[urow] >= 0 else -1
	if t >= 0 and u.hp[t] > 0:
		return PackedInt64Array([u.x[t], u.y[t]])
	var best := 0
	var best_d := 1 << 62
	for i in range(0, tgt.size(), 2):
		var dx := tgt[i] - x
		var dy := tgt[i + 1] - y
		if dx * dx + dy * dy < best_d:
			best_d = dx * dx + dy * dy
			best = i
	return PackedInt64Array([tgt[best], tgt[best + 1]])


## Whether a body `half` wide at (x, y) stands in the line from (ox, oy) to
## (tx, ty).
static func in_line(x: int, y: int, half: int, ox: int, oy: int, tx: int, ty: int) -> bool:
	var lx := tx - ox
	var ly := ty - oy
	var along := (x - ox) * lx + (y - oy) * ly
	if along <= 0 or along >= lx * lx + ly * ly:
		return false
	return absi((x - ox) * ly - (y - oy) * lx) < half * Fixed.length(lx, ly)


## Whether a squad-mate (mates) stands in unit `urow`'s lane from (x, y) to
## (tx, ty), leaving `spare` beside it.
static func blocked(state: BattleState, urow: int, x: int, y: int, tx: int, ty: int, others: PackedInt64Array, spare: int) -> bool:
	var more := state.rules.wp_round[state.units.weapon[urow]] / 2 + spare
	for k in range(0, others.size(), M):
		if others[k] != urow and in_line(others[k + 1], others[k + 2], others[k + 3] + more, x, y, tx, ty):
			return true
	return false


## How many squad-mates unit `urow`, `half` wide at (x, y), stands in the way of.
static func hides(urow: int, x: int, y: int, half: int, others: PackedInt64Array) -> int:
	var n := 0
	for k in range(0, others.size(), M):
		n += int(others[k] != urow and in_line(x, y, half, others[k + 1], others[k + 2], others[k + 4], others[k + 5]))
	return n


## Of the armed units of squad `row`, how many have a lane past their squad-mates
## to what they fire at in squad `foe`: [clear, armed]. Where they stand now.
static func count(state: BattleState, row: int, foe: int) -> PackedInt64Array:
	var u := state.units
	var out := PackedInt64Array([0, 0])
	var tgt := FiringPositions.living_of(state, foe)
	if tgt.is_empty():
		return out
	var others := mates(state, row, tgt, u.fpos, u.x, u.y)
	for k in range(0, others.size(), M):
		if u.weapon[others[k]] >= 0:
			out[1] += 1
			out[0] += int(not blocked(state, others[k], others[k + 1], others[k + 2], others[k + 4], others[k + 5], others, 0))
	return out
