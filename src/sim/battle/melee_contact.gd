class_name MeleeContact
extends SimSystem
## Melee space (sw-l1su.20; docs/design/arena/05 §2.8): contact, the
## engagement lock and the push. A battle has it only when its ruleset has a
## melee block (BattleRules.melee_reach >= 0); core battles do not.
##
## - Contact (R8.2): a squad is in contact with the nearest foe squad (ties:
##   lowest ID) whose centre is within reach_m plus half of both lead bodies.
##   Per squad, in row order, before movement: the foe and the tick are kept
##   (sparse lock_foe, lock_tick). Logs `melee_contact` {squad, foe} when a
##   contact starts after the lock had lapsed.
## - Lock (R8.4): within lock_release_ticks of its last contact a squad
##   whose anchor steps away from that foe (a step with a negative component
##   toward it) moves at lock_speed_pct (MovementSystem asks slowed()).
##   Moving toward a foe, and attacks, are not slowed.
## - Push (R8.3): the push op moves every living unit of the target squad
##   straight away from the pusher's centre by distance_m x (100 - the
##   ruleset's push_resist_pct for its lead's size class) / 100, onto ground
##   its route class stands on and in sight of where it stood (else half as
##   far, else not at all: `push_held`). A holder of a steady bundle (Brace)
##   is not pushed. Allies never push allies. Logs `pushed` {squad, by, dx,
##   dy}. Elevation.land runs for each unit moved (05 R7.9 knock-off).
## - Contact strikes (has_tag): a strike effect with contact true queues its
##   damage with Health.F_CONTACT; hooks whose condition has has_tag
##   "contact" (or "ranged") fire only for such hits (Effects.on_event).


func system_name() -> StringName:
	return &"melee"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var r := state.rules
	if r.melee_reach < 0:
		return
	var sq := state.squads
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] <= 0:
			continue
		var foe := contact_of(state, row)
		if foe < 0:
			continue
		var sid := sq.id_at(row)
		if not locked(state, row):
			state.events.push(&"melee_contact", {"squad": sid, "foe": sq.id_at(foe)}, state.tick)
		sq.set_value(sid, &"lock_tick", state.tick)
		sq.set_value(sid, &"lock_foe", sq.id_at(foe))


## The foe squad row squad row `row` is in contact with (R8.2), or -1.
static func contact_of(state: BattleState, row: int) -> int:
	var r := state.rules
	var sq := state.squads
	# A hidden squad (burrowed, sw-l1su.28, 05 R5.2) makes and takes no contact.
	var hide := not state.locks.is_empty()
	if hide and Effects.locked(state, sq.id_at(row), Effects.LOCK_HIDE):
		return -1
	var mine := _body(state, row)
	var best := -1
	var best_d := 0
	for o in sq.count():
		if o == row or not sq.is_active(o) or sq.alive[o] <= 0 or sq.player[o] == sq.player[row]:
			continue
		if Altitude.level(state, o) != Altitude.level(state, row):
			continue  # not the same height band (sw-l1su.85)
		if hide and Effects.locked(state, sq.id_at(o), Effects.LOCK_HIDE):
			continue
		var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[o], sq.cy[o])
		if d > r.melee_reach + (mine + _body(state, o)) / 2:
			continue
		if best < 0 or d < best_d or (d == best_d and sq.id_at(o) < sq.id_at(best)):
			best = o
			best_d = d
	return best


static func _body(state: BattleState, row: int) -> int:
	var urow := ProjectileSystem.lead_unit(state, row)
	if urow < 0:
		return 0
	# Bodies that occupy ground come no nearer than their footprints.
	var t := state.units.tmpl[urow]
	return maxi(state.rules.ut_body[t], state.rules.ut_foot[t])


## Whether squad row `row` is locked this tick (a contact within
## lock_release_ticks).
static func locked(state: BattleState, row: int) -> bool:
	var t := state.squads.lock_tick[row]
	return t >= 0 and state.tick - t <= state.rules.lock_release_ticks


## Whether a step (dx, dy) of squad row `row`'s anchor moves away from the
## foe it is locked with, so is slowed to lock_speed_pct.
static func slowed(state: BattleState, row: int, dx: int, dy: int) -> bool:
	if state.rules.melee_reach < 0 or not locked(state, row):
		return false
	var sq := state.squads
	var frow := sq.row_of(sq.lock_foe[row])
	if frow < 0 or not sq.is_active(frow):
		return false
	# From its centre: MovementSystem holds the anchor columns while it asks.
	var fx := sq.cx[frow] - sq.cx[row]
	var fy := sq.cy[frow] - sq.cy[row]
	return Fixed.mul(dx, fx) + Fixed.mul(dy, fy) < 0


## Whether squad `sid` holds a steady bundle (it cannot be pushed).
static func steady(state: BattleState, sid: int) -> bool:
	var fx := state.effects
	for row in fx.count():
		if fx.holder_squad[row] == sid and state.rules.fx.bundles[fx.bundle[row]]["steady"]:
			return true
	return false


## Squad `by` pushes squad `ts` `dist` (fixed m) away from its centre (R8.3).
static func push(state: BattleState, by: int, ts: int, dist: int) -> void:
	var r := state.rules
	var sq := state.squads
	var brow := sq.row_of(by)
	var trow := sq.row_of(ts)
	if brow < 0 or trow < 0 or by == ts or sq.player[brow] == sq.player[trow] or not sq.is_active(trow) or dist <= 0:
		return
	if steady(state, ts):
		state.events.push(&"push_held", {"squad": ts, "by": by, "reason": "steady"}, state.tick)
		return
	var lead := ProjectileSystem.lead_unit(state, trow)
	if lead < 0:
		return
	var u := state.units
	var resist: int = r.push_resist[r.ut_size[u.tmpl[lead]]] if r.ut_size[u.tmpl[lead]] < r.push_resist.size() else 0
	var d := dist * (100 - resist) / 100
	if d <= 0:
		state.events.push(&"push_held", {"squad": ts, "by": by, "reason": "size"}, state.tick)
		return
	var ax := sq.cx[trow] - sq.cx[brow]
	var ay := sq.cy[trow] - sq.cy[brow]
	var l := Fixed.length(ax, ay)
	if l <= 0:
		ax = Fixed.ONE
		ay = 0
		l = Fixed.ONE
	var cls := r.sq_route_class[sq.tmpl[trow]]
	for part in [1, 2]:
		var dx := Fixed.mul_ratio(ax, d / part, l)
		var dy := Fixed.mul_ratio(ay, d / part, l)
		if _can_move(state, trow, cls, dx, dy):
			_move(state, trow, dx, dy)
			state.events.push(&"pushed", {"squad": ts, "by": by, "dx": dx, "dy": dy}, state.tick)
			return
	state.events.push(&"push_held", {"squad": ts, "by": by, "reason": "blocked"}, state.tick)


static func _can_move(state: BattleState, trow: int, cls: int, dx: int, dy: int) -> bool:
	var r := state.rules
	var u := state.units
	var w := Fixed.from_int(r.width)
	var h := Fixed.from_int(r.height)
	for urow in Centroids.units_of(state, trow):
		if u.hp[urow] <= 0:
			continue
		var x := u.x[urow] + dx
		var y := u.y[urow] + dy
		if x < 0 or y < 0 or x >= w or y >= h or not r.routes.passable(r, cls, x, y) or not r.los(u.x[urow], u.y[urow], x, y):
			return false
	return true


static func _move(state: BattleState, trow: int, dx: int, dy: int) -> void:
	var u := state.units
	var moved: Array = []
	var xs: PackedInt64Array = u.take_column(&"x")
	var ys: PackedInt64Array = u.take_column(&"y")
	for urow in Centroids.units_of(state, trow):
		if u.hp[urow] <= 0:
			continue
		moved.append([u.id_at(urow), Elevation.level_at(state.rules, xs[urow], ys[urow])])
		xs[urow] += dx
		ys[urow] += dy
	u.put_column(&"x", xs)
	u.put_column(&"y", ys)
	# The anchor moves with it, so its units do not walk straight back.
	var sq := state.squads
	var axs: PackedInt64Array = sq.take_column(&"ax")
	var ays: PackedInt64Array = sq.take_column(&"ay")
	axs[trow] += dx
	ays[trow] += dy
	sq.put_column(&"ax", axs)
	sq.put_column(&"ay", ays)
	SquadLayout.forget(state, sq.id_at(trow))
	for m: Array in moved:
		var urow := u.row_of(m[0])
		Elevation.land(state, m[0], m[1], u.x[urow], u.y[urow])
