class_name FireLanes
extends RefCounted
## Whether a friend stands in a unit's line of fire, as that unit judges it, and
## what it does when one does (GDD 02 §2.16 Lane discipline, sw-ln92.7; numbers:
## LaneRules). Asked by the fire pass (AimFire) only when a unit would fire, and
## every recheck_s while it is blocked.
##
## - The unit tests the lane with its speculative aim: along the line to where it
##   believes the target is (Aim.belief), as wide as its shot, plus as much of
##   its weapon's own error as it allows for (care_pct). A poor one believes the
##   wrong line, allows for nothing and looks no further ahead than now, so it
##   fires where a good one holds. Nothing else makes it hit friends: there is
##   no chance of it (no dice, R2Q6).
## - Coarse first: the units near the line, from the tick's UnitGrid; only those
##   are tested exactly. `bench_lanes.gd` compares this with other ways.
## - A friend that walks is tested over the time the unit looks ahead, its shot's
##   flight included: LANE_CLOSING.
## - Friends out of the squad's sight (walls, concealment) are not in the test
##   unless they are close enough to be sensed, or remembered: where they were
##   last, moved on along their heading, and thinner as the memory ages. Hitting
##   one tells where it is. A hold
##   for one names nobody (blocker -1).
## - Blocked: it holds at once. After act_s it tries another target of the squad
##   it fights, another fire mode, then a side-step (only under attack orders,
##   whose firing positions it shifts). Meanwhile it asks for less and less room,
##   and after through_s it fires through whoever is there, but never past a friend that charges a weapon: that one will be done soon.

enum { CLEAR, FRIEND, CLOSING, CHARGER }
const HOLDS: Array[int] = [BattleActivity.Hold.NONE, BattleActivity.Hold.FRIEND_IN_LANE, BattleActivity.Hold.LANE_CLOSING, BattleActivity.Hold.WAIT_CHARGING]


## What line() answers: where the unit believes its shot should go, how far that
## is, how far along it the unit looks, and the room it leaves a metre (fixed).
enum { L_X, L_Y, L_DISTANCE, L_LENGTH, L_ERROR }


## The lane unit `urow` looks along for test(). It asks nothing of the other
## units but the target, so a view may ask it at any time.
static func line(state: BattleState, urow: int, t: int, m: int, ox: int, oy: int, care: int = Fixed.ONE) -> PackedInt64Array:
	var r := state.rules
	var u := state.units
	var row := state.squads.row_of(u.squad[urow])
	var sk := Aim.skills(state, row)
	var ls := r.lanes.skills(state, row)
	var ax := u.aim_x[urow]
	var ay := u.aim_y[urow]
	if t >= 0:
		var at := Aim.lead(state, ox, oy, t, Fixed.round_div(r.md_speed[m], r.tps))
		var off := Aim.misread(state, urow, t, m, sk)
		ax = at[0] + Fixed.mul(at[0] - ox, off.y) - Fixed.mul(at[1] - oy, off.x)
		ay = at[1] + Fixed.mul(at[1] - oy, off.y) + Fixed.mul(at[0] - ox, off.x)
	var d := maxi(Fixed.distance(ox, oy, ax, ay), 1)
	return PackedInt64Array([ax, ay, d, d + (0 if r.md_aoe[m] > 0 else ls[LaneRules.PAST]),
		Fixed.mul(_wide(state, urow, m, sk) * ls[LaneRules.CARE] / 1000, care)])


## Aim.wide, kept per skills, kind of unit, mode and support (derived).
static func _wide(state: BattleState, urow: int, m: int, sk: PackedInt64Array) -> int:
	if state.rules.offsets != null or Stats.unit_has_mods(state, urow, Aim.PROFICIENCY):
		return Aim.wide(state, urow, m, sk)
	var key := [sk, state.units.tmpl[urow], m, Aim.support(state, urow)]
	var memo := state.rules.lane_memo
	if not memo.has(key):
		memo[key] = Aim.wide(state, urow, m, sk)
	return memo[key]


## What unit `urow` makes of its lane to unit `t` (-1: to where it last aimed)
## with mode `m`, from (ox, oy), leaving `care` (fixed) of the room it would like: [CLEAR..CHARGER,
## the friend's unit row or -1, 1 if that friend's body itself is in the line].
static func test(state: BattleState, urow: int, t: int, m: int, ox: int, oy: int, care: int = Fixed.ONE) -> PackedInt64Array:
	var r := state.rules
	var u := state.units
	var row := state.squads.row_of(u.squad[urow])
	var ls := r.lanes.skills(state, row)
	var step := Fixed.round_div(r.md_speed[m], r.tps)
	var at := line(state, urow, t, m, ox, oy, care)
	var d := at[L_DISTANCE]
	var error := at[L_ERROR]
	var g := state.units_near()
	var me := state.squads.player[row]
	# How long it has to stay clear: what it looks ahead, its shot's flight and,
	# for who looks ahead at all, the burst or charge it commits to.
	var ahead := 0
	if ls[LaneRules.AHEAD] > 0:
		ahead = ls[LaneRules.AHEAD] * Fixed.ONE / 1000 + (r.aim.md_charge[m] + r.aim.md_interval[m] * maxi(r.md_shots[m] - 1, 0)) * Fixed.ONE
		if step > 0:
			ahead += Fixed.div(d, step)
	var unseen: Dictionary = state.lanes_unseen.get(u.squad[urow], {})
	if r.md_lobbed[m] == 1:
		return _landing(state, urow, me, at[L_X], at[L_Y], r.md_aoe[m] + Fixed.mul(error, d), unseen, ls)
	var dx := Fixed.div(at[L_X] - ox, d)
	var dy := Fixed.div(at[L_Y] - oy, d)
	var length := at[L_LENGTH]
	var half := r.wp_round[u.weapon[urow]] / 2
	var best := PackedInt64Array([CLEAR, -1, 0])
	var best_t := 1 << 62
	for k in g.near_line(ox, oy, dx, dy, length, half + Fixed.mul(error, length) + Fixed.mul(g.fastest, ahead), me):
		var o := g.row_at(k)
		if o == urow:
			continue
		if not unseen.is_empty() and unseen.has(u.squad[o]) and Fixed.distance(ox, oy, u.x[o], u.y[o]) > ls[LaneRules.SENSE]:
			continue
		var cx := g.x_at(k) - ox
		var cy := g.y_at(k) - oy
		var body := g.half_across(k, dx, dy)
		var along := Fixed.mul(cx, dx) + Fixed.mul(cy, dy)
		var lim := body + half + Fixed.mul(error, clampi(along, 0, length))
		var across := Fixed.mul(cx, dy) - Fixed.mul(cy, dx)
		var why := CLEAR
		if absi(across) < lim and along > -body and along < length + body:
			why = FRIEND
		elif ahead > 0 and (u.aim_vx[o] != 0 or u.aim_vy[o] != 0):
			var mx := Fixed.mul(u.aim_vx[o], ahead)
			var my := Fixed.mul(u.aim_vy[o], ahead)
			var along2 := along + Fixed.mul(mx, dx) + Fixed.mul(my, dy)
			var across2 := across + Fixed.mul(mx, dy) - Fixed.mul(my, dx)
			if (absi(across2) < lim or (across2 > 0) != (across > 0)) and maxi(along, along2) > -body and mini(along, along2) < length + body:
				why = CLOSING
		if why == CLEAR or along > best_t or (along == best_t and o > best[1]):
			continue
		if u.aim_state[o] == Aim.CHARGE:
			why = CHARGER
		best = PackedInt64Array([why, o, 1 if why == FRIEND and absi(across) < body + half else 0])
		best_t = along
	if best[0] == CLEAR and not unseen.is_empty():
		for p in _remembered(state, unseen, ls):
			var cx: int = p[0] - ox
			var cy: int = p[1] - oy
			var along := Fixed.mul(cx, dx) + Fixed.mul(cy, dy)
			if along > 0 and along < length and absi(Fixed.mul(cx, dy) - Fixed.mul(cy, dx)) < p[2] + half + Fixed.mul(error, along):
				return PackedInt64Array([FRIEND, -1, 0])
	return best


## The same for a shot that lands at (x, y) and hurts within `reach`.
static func _landing(state: BattleState, urow: int, me: int, x: int, y: int, reach: int, unseen: Dictionary, ls: PackedInt64Array) -> PackedInt64Array:
	var u := state.units
	for o in state.units_near().within(x, y, reach + Fixed.ONE, UnitGrid.EVERYONE, true):
		if o == urow or state.squads.player[state.squads.row_of(u.squad[o])] != me \
				or Fixed.distance(x, y, u.x[o], u.y[o]) > reach + state.rules.ut_hit[u.tmpl[o]] / 2:
			continue
		if unseen.has(u.squad[o]) and Fixed.distance(u.x[urow], u.y[urow], u.x[o], u.y[o]) > ls[LaneRules.SENSE]:
			continue
		return PackedInt64Array([CHARGER if u.aim_state[o] == Aim.CHARGE else FRIEND, o, 0])
	for p in _remembered(state, unseen, ls):
		if Fixed.distance(x, y, p[0], p[1]) <= reach + p[2]:
			return PackedInt64Array([FRIEND, -1, 0])
	return PackedInt64Array([CLEAR, -1, 0])


## The units a squad remembers of friends it doesn't see: [x, y, half width]
## each, moved on along their heading and the thinner the older the memory.
static func _remembered(state: BattleState, unseen: Dictionary, ls: PackedInt64Array) -> Array[PackedInt64Array]:
	var out: Array[PackedInt64Array] = []
	var recall := ls[LaneRules.RECALL]
	for fid: int in unseen:
		var m: PackedInt64Array = unseen[fid]
		var age := state.tick - m[0]
		if m[0] < 0 or age * 1000 >= recall:
			continue
		var half := m[3] - m[3] * age * 1000 / recall
		for i in range(4, m.size(), 2):
			out.append(PackedInt64Array([m[i] + m[1] * age, m[i + 1] + m[2] * age, half]))
	return out


## Every look_s: which friends within its weapons' reach each squad can't see,
## and what it remembers of them: [tick it saw them last (-1 never), their
## movement a tick x, y, half a body, then x, y of each unit]. A friend that
## wasn't in reach before counts as just seen.
static func look(state: BattleState) -> void:
	var r := state.rules
	state.drop_near()
	if state.tick % r.lanes.look_ticks != 0:
		return
	var sq := state.squads
	var out := {}
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] <= 0 or sq.reach[row] <= 0:
			continue
		var sid := sq.id_at(row)
		var first := not state.lanes_unseen.has(sid)
		var was: Dictionary = state.lanes_unseen.get(sid, {})
		var now := {}
		for f in sq.count():
			if f == row or sq.player[f] != sq.player[row] or not sq.is_active(f) or sq.alive[f] <= 0 \
					or Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[f], sq.cy[f]) > sq.reach[row] + MovementSystem.coherency_m(state, f):
				continue
			if VisionSystem.sees(state, row, f, VisionSystem.concealment_pct(state, f)):
				continue
			var fid := sq.id_at(f)
			now[fid] = was[fid] if was.has(fid) else (PackedInt64Array([-1, 0, 0, 0]) if first else _snapshot(state, f))
		out[sid] = now
	state.lanes_unseen = out


## Squad `sid` has hit friend squad `fid`: if it didn't see it, it knows of it now,
## for as long as it remembers (ProjectileSystem).
static func struck(state: BattleState, sid: int, fid: int) -> void:
	var unseen: Dictionary = state.lanes_unseen.get(sid, {})
	if unseen.has(fid):
		unseen = unseen.duplicate()
		unseen[fid] = _snapshot(state, state.squads.row_of(fid))
		state.lanes_unseen = state.lanes_unseen.merged({sid: unseen}, true)


static func _snapshot(state: BattleState, row: int) -> PackedInt64Array:
	var u := state.units
	var out := PackedInt64Array([state.tick, 0, 0, 0])
	var n := 0
	for o in Centroids.units_of(state, row):
		if u.hp[o] <= 0:
			continue
		n += 1
		out[1] += u.aim_vx[o]
		out[2] += u.aim_vy[o]
		out[3] = maxi(out[3], state.rules.ut_hit[u.tmpl[o]] / 2)
		out.append(u.x[o])
		out.append(u.y[o])
	out[1] = Fixed.round_div(out[1], maxi(n, 1))
	out[2] = Fixed.round_div(out[2], maxi(n, 1))
	return out


## Whether unit `urow`, about to fire mode `m` at unit `t` (-1: on at where its
## target fell), does. If its lane is blocked it holds, and once it has had time
## to act it takes another target or mode or shifts its firing position, and
## fires from there on a later tick.
static func may_fire(state: BattleState, urow: int, row: int, t: int, m: int, targets: PackedInt64Array, is_moving: bool) -> bool:
	var r := state.rules
	var l := r.lanes
	var u := state.units
	if waits(state, urow):
		return false
	var held := state.tick - u.lane_since[urow] if u.lane[urow] != CLEAR else 0
	var ls := l.skills(state, row)
	# The longer it waits, the less room it asks for, down to a bare gap. With a
	# body in the line and nobody moving, no gap can have opened: no new test.
	var at := PackedInt64Array([u.lane[urow], u.row_of(u.lane_by[urow]), 1])
	var from := PackedInt64Array()
	if held == 0 or u.lane_by[urow] < 0 or u.lane_mark[urow] != _mark(u, urow, t, at[1]):
		from = Muzzle.point(state, urow, u.weapon[urow], u.x[t] if t >= 0 else u.aim_x[urow], u.y[t] if t >= 0 else u.aim_y[urow])
		at = test(state, urow, t, m, from[0], from[1], Fixed.ONE - mini(Fixed.div(held * 1000, maxi(ls[LaneRules.THROUGH], 1)), Fixed.ONE))
		Aim.put(u, &"lane_by", urow, u.id_at(at[1]) if at[2] == 1 else -1)
		Aim.put(u, &"lane_mark", urow, _mark(u, urow, t, at[1]) if at[2] == 1 else 0)
	if at[0] == CLEAR:
		# Through a narrow gap it goes on asking for little room; once the lane is
		# as wide as it likes, the hold is over.
		if held == 0 or test(state, urow, t, m, from[0], from[1])[0] == CLEAR:
			clear(state, urow)
		return true
	var act := maxi(ls[LaneRules.ACT] * l.wp_act[u.weapon[urow]] / 100 * (l.moving_act_pct if is_moving else 100) / 100 / 1000, 1)
	if u.lane[urow] == CLEAR:
		Aim.put(u, &"lane_since", urow, state.tick)
		Aim.put(u, &"lane_next", urow, state.tick + act)
		held = 0
	Aim.put(u, &"lane", urow, at[0])
	if t < 0 or at[0] == CHARGER:
		return false
	if held * 1000 >= ls[LaneRules.THROUGH]:
		return true
	if state.tick >= u.lane_next[urow]:
		Aim.put(u, &"lane_next", urow, state.tick + act)
		if not _other_target(state, urow, row, t, m, targets, is_moving) and not _other_mode(state, urow, t, m):
			if is_moving or not _side_step(state, urow, row, t, m, at[1]):
				Aim.put(u, &"lane_next", urow, state.tick + maxi(act, l.search_ticks))
	return false


## Where the three of a blocked lane stand, as one number that changes when one
## of them moves (or the unit takes another target).
static func _mark(u: BattleUnits, urow: int, t: int, o: int) -> int:
	var out := t + 2
	for row: int in [urow, t, o]:
		if row >= 0:
			out = (out * 1000003) ^ u.x[row]
			out = (out * 1000003) ^ u.y[row]
	return out & 0xFFFFFFFFFFFF


static func clear(state: BattleState, urow: int) -> void:
	if state.units.lane[urow] != CLEAR:
		Aim.put(state.units, &"lane", urow, CLEAR)


## Whether unit `urow` holds for a friend and doesn't look again this tick.
static func waits(state: BattleState, urow: int) -> bool:
	var u := state.units
	return u.lane[urow] != CLEAR and (state.tick - u.lane_since[urow]) % state.rules.lanes.recheck_ticks != 0


## Turns to a unit of the squad it fights that it has a clear lane to: the
## nearest, of the few nearest it considers.
static func _other_target(state: BattleState, urow: int, row: int, t: int, m: int, targets: PackedInt64Array, is_moving: bool) -> bool:
	var u := state.units
	var w := u.weapon[urow]
	var near := []
	for i in targets.size():
		var o := targets[i]
		if o != t and u.hp[o] > 0:
			near.append([Fixed.distance(u.x[urow], u.y[urow], u.x[o], u.y[o]), i, o])
	near.sort()
	for c: Array in near.slice(0, state.rules.lanes.targets):
		if CombatSystem.shot_gate(state, urow, c[2], w, m, c[0]) == CombatSystem.GATE_OK and test(state, urow, c[2], m, u.x[urow], u.y[urow])[0] == CLEAR:
			AimFire._acquire(state, urow, c[2], is_moving, c[0], Aim.skills(state, row))
			return true
	return false


## Takes a fire mode that keeps to the lane: one that scatters less.
static func _other_mode(state: BattleState, urow: int, t: int, m: int) -> bool:
	var r := state.rules
	var u := state.units
	var w := u.weapon[urow]
	for o in range(r.wp_mode_start[w], r.wp_mode_start[w] + r.wp_mode_count[w]):
		if o == m or r.md_moving[o] != r.md_moving[m] or test(state, urow, t, o, u.x[urow], u.y[urow])[0] != CLEAR:
			continue
		Aim.put(u, &"aim_mode", urow, o)
		return true
	return false


## Shifts its firing position up to four steps across the line, first to the side
## it already stands on of who is in the way (else its right), to where it has a
## shot, a clear lane and room.
static func _side_step(state: BattleState, urow: int, row: int, t: int, m: int, blocker: int) -> bool:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	if not sq.order[row] in [BattleSquads.Order.ATTACK, BattleSquads.Order.ATTACK_MOVE] or u.fpos[urow] != FiringPositions.HAS:
		return false
	var x := u.x[urow]
	var y := u.y[urow]
	var d := maxi(Fixed.distance(x, y, u.x[t], u.y[t]), 1)
	var nx := -Fixed.div(u.y[t] - y, d)
	var ny := Fixed.div(u.x[t] - x, d)
	if blocker >= 0 and Fixed.mul(u.x[blocker] - x, nx) + Fixed.mul(u.y[blocker] - y, ny) > 0:
		nx = -nx
		ny = -ny
	var cls := r.sq_route_class[sq.tmpl[row]]
	var radius := MovementSystem.coherency_m(state, row)
	var g := state.units_near()
	for k in 4:
		for side in [1, -1]:
			var px: int = x + side * (k + 1) * Fixed.mul(nx, r.lanes.step)
			var py: int = y + side * (k + 1) * Fixed.mul(ny, r.lanes.step)
			if px < 0 or py < 0 or px >= Fixed.from_int(r.width) or py >= Fixed.from_int(r.height) \
					or Fixed.distance(px, py, sq.ax[row], sq.ay[row]) > radius \
					or not r.routes.passable(r, cls, px, py) or not r.los(x, y, px, py):
				continue
			var free := true
			for o in g.within(px, py, r.ut_foot[u.tmpl[urow]], UnitGrid.EVERYONE, false):
				free = free and o == urow
			if free and CombatSystem.shot_gate(state, urow, t, u.weapon[urow], m, Fixed.distance(px, py, u.x[t], u.y[t])) == CombatSystem.GATE_OK \
					and r.los(px, py, u.x[t], u.y[t]) and test(state, urow, t, m, px, py)[0] == CLEAR:
				FiringPositions.shift(state, urow, px, py)
				return true
	return false


## The hold reason of unit `urow`'s lane, as the fire pass left it.
static func hold(state: BattleState, urow: int) -> int:
	return HOLDS[state.units.lane[urow]] if state.rules.lanes != null else BattleActivity.Hold.NONE
