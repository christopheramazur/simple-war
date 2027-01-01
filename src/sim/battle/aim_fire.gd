class_name AimFire
extends RefCounted
## The fire pass of one squad under persistent aim (Aim, GDD 02 §2.16 Trigger
## control): each unit takes a target, keeps it while it can be hit, and fires
## while it thinks its shot is good enough.
##
## - It begins to fire once it thinks it will miss by no more than Aim.steady,
##   goes on until that grows past fire.aim.let_go_pct of it, then lets the
##   weapon settle. After patience_s of waiting it fires all the same.
## - A burst is one attack: once begun it is fired to the end, whatever happens
##   to its target. A charge commits in the same way.
## - A unit whose target is down goes on until it notices (Aim.LOST): in full
##   auto it keeps firing at the spot.
## - Targets come from the squad's targeting policy (TargetPolicy). What counts
##   as covering a victim is the next shot of every squadmate that aims at it.
## - With lane discipline a unit that would fire asks FireLanes first.


static func run(state: BattleState, row: int, trow: int) -> void:
	var r := state.rules
	var a := r.aim
	var sq := state.squads
	var u := state.units
	var sid := sq.id_at(row)
	var tid := sq.id_at(trow)
	var sk := Aim.skills(state, row)
	var targets := Centroids.units_of(state, trow)
	var mine := Centroids.units_of(state, row)
	var volley: TargetPolicy.Volley = null
	var living := PackedInt64Array()
	var aimed := {}  # victim row -> damage the next shots at it do
	var pending := {}
	var shots := 0
	var tired := 0
	var on_move := false
	var creatures := r.creature_of.has(sq.tmpl[row])
	for urow in mine:
		var w := u.weapon[urow]
		if w < 0 or u.hp[urow] <= 0:
			continue
		var ready := u.reload[urow] <= 0 and u.cooldown[urow] <= 0
		var phase := u.aim_state[urow]
		if phase == Aim.LOST or u.aim_burst[urow] > 0:
			if ready and (u.aim_burst[urow] > 0 or (a.md_auto[u.aim_mode[urow]] == 1 and (r.lanes == null or FireLanes.may_fire(state, urow, row, -1, u.aim_mode[urow], targets, false)))):
				tired += _go_on(state, urow, row, sk, pending)
				shots += _leave(r, u.aim_mode[urow])
			continue
		if phase == Aim.OFF and u.aim_wait[urow] > 0 and not (creatures and ready):
			continue  # it has just looked and found nothing
		if (not ready or (r.lanes != null and FireLanes.waits(state, urow))) and phase != Aim.OFF and (on_move or u.moving[urow] == 0):
			# It can't fire, or holds for a friend and looks again later, and its
			# target is there: nothing to decide.
			var at := u.row_of(u.aim_t[urow])
			if at >= 0 and u.hp[at] > 0 and u.squad[at] == tid:
				continue
		if living.is_empty() and u.moving[urow] == 1:
			living = FiringPositions.living_of(state, trow)
		var is_moving := CombatSystem.fires_moving(state, urow, living)
		var m := CombatSystem.fire_mode(state, urow, is_moving)
		if m < 0:
			continue
		if creatures and ready:
			# A creature fires its first usable move instead (sw-mg7p).
			var mv := ArenaMoveFire.fire(state, row, urow, trow, targets)
			if not mv.is_empty():
				shots += 1
				if state.fx_listening.has("attack"):
					Effects.on_event(state, "attack", sid, u.id_at(urow), tid, u.id_at(int(mv["victim"])), Fixed.ONE)
				CombatSystem._after_fire(state, u, urow, row, m, w)
				continue
		var t := u.row_of(u.aim_t[urow]) if phase != Aim.OFF else -1
		if t >= 0 and (u.squad[t] != tid or u.hp[t] <= 0):
			t = -1
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t]) if t >= 0 else 0
		# Whether it can hit what it aims at is asked when it could fire; on the
		# move, one unit's answer is enough to know the squad fires as it goes.
		if t >= 0 and (ready or (is_moving and not on_move)) and CombatSystem.shot_gate(state, urow, t, w, m, d) != CombatSystem.GATE_OK:
			t = -1
		if t < 0:
			if volley == null:
				volley = TargetPolicy.begin_volley(state, row, targets)
				aimed = _aimed(state, mine, tid)
			t = TargetPolicy.pick(state, urow, targets, w, m, TargetPolicy.view(state, urow, aimed, volley), volley)
			if t < 0:
				Aim.put(u, &"aim_state", urow, Aim.OFF)
				Aim.put(u, &"aim_wait", urow, a.look_ticks)
				FireLanes.clear(state, urow)
				continue
			d = Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
			_acquire(state, urow, t, is_moving, d, sk)
			phase = u.aim_state[urow]
			m = u.aim_mode[urow]
			aimed[t] = int(aimed.get(t, 0)) + _preview(state, urow, t, m)
		elif u.aim_mode[urow] != m:
			m = Aim.best_mode(state, urow, is_moving, d, r.ut_hit[u.tmpl[t]] / 2, sk)
			Aim.put(u, &"aim_mode", urow, m)
		if is_moving:
			on_move = true
		if not ready or phase == Aim.SWING:
			continue
		if phase == Aim.CHARGE:
			# Ready, it keeps its charge until its lane is clear.
			if u.aim_wait[urow] > 0 or (r.lanes != null and not FireLanes.may_fire(state, urow, row, t, m, targets, is_moving)):
				continue
			Aim.put(u, &"aim_state", urow, Aim.SETTLE)
		elif not _steady(state, urow, t, m, d, phase, sk):
			continue
		elif r.lanes != null and not FireLanes.may_fire(state, urow, row, t, m, targets, is_moving):
			continue
		elif a.md_charge[m] > 0:
			Aim.put(u, &"aim_state", urow, Aim.CHARGE)
			Aim.put(u, &"aim_wait", urow, a.md_charge[m])
			continue
		if state.fx_listening.has("attack"):
			Effects.on_event(state, "attack", sid, u.id_at(urow), tid, u.id_at(t), Fixed.ONE)
		tired += _shoot(state, urow, row, t, m, w, sk, pending)
		shots += _leave(r, m)
	if on_move:
		Pools.flow(state, row, BattleSquads.INSTINCT, -Fixed.round_div(Fixed.from_int(r.sink("instinct_fire_moving_per_s")), r.tps), &"fire_moving")
	_tire(state, row, tired)
	if shots > 0:
		state.events.push(&"squad_fired", {"squad": sid, "target": tid, "shots": shots, "hits": 0, "victims": pending.size()}, state.tick)


## A squad with no enemy left to engage: bursts under way are finished and full
## auto goes on until the unit sees that its target is down.
static func finish(state: BattleState, row: int) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	# Nothing outlasts a second since its last shot (AimSystem drops it then).
	if sq.alive[row] <= 0 or state.tick - sq.fired_tick[row] > r.tps \
			or sq.order[row] in [BattleSquads.Order.FALL_BACK, BattleSquads.Order.WITHDRAW]:
		return
	if not state.locks.is_empty() and Effects.locked(state, sq.id_at(row), Effects.LOCK_FIRE):
		return
	var sk := Aim.skills(state, row)
	var shots := 0
	var tired := 0
	var at_squad := -1
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] <= 0 or u.weapon[urow] < 0 or u.reload[urow] > 0 or u.cooldown[urow] > 0:
			continue
		if u.aim_burst[urow] > 0 or (u.aim_state[urow] == Aim.LOST and r.aim.md_auto[u.aim_mode[urow]] == 1
				and (r.lanes == null or FireLanes.may_fire(state, urow, row, -1, u.aim_mode[urow], PackedInt64Array(), false))):
			tired += _go_on(state, urow, row, sk, {})
			shots += _leave(r, u.aim_mode[urow])
			var t := u.row_of(u.aim_t[urow])
			at_squad = u.squad[t] if t >= 0 else at_squad
	_tire(state, row, tired)
	if at_squad >= 0:
		state.events.push(&"squad_fired", {"squad": sq.id_at(row), "target": at_squad, "shots": shots, "hits": 0, "victims": 0}, state.tick)


## The next shot of a burst, or of full auto at a target that is down.
static func _go_on(state: BattleState, urow: int, row: int, sk: PackedInt64Array, pending: Dictionary) -> int:
	var u := state.units
	var t := u.row_of(u.aim_t[urow])
	if t >= 0 and (u.aim_state[urow] == Aim.LOST or u.hp[t] <= 0):
		t = -1
	return _shoot(state, urow, row, t, u.aim_mode[urow], u.weapon[urow], sk, pending)


## How many shots of mode `m` leave at a time: one of a burst, else all.
static func _leave(r: BattleRules, m: int) -> int:
	return 1 if r.aim.md_interval[m] > 0 else r.md_shots[m]


## A share of the recoil for each unit, so a big squad does not tire sooner.
static func _tire(state: BattleState, row: int, tired: int) -> void:
	if tired > 0:
		Pools.flow(state, row, BattleSquads.STAMINA, -Fixed.round_div(tired, maxi(state.squads.alive[row], 1)), &"recoil")


## What the next shots of the squad's units do to the units they aim at.
static func _aimed(state: BattleState, mine: PackedInt64Array, tid: int) -> Dictionary:
	var u := state.units
	var out := {}
	for urow in mine:
		if u.hp[urow] <= 0 or u.weapon[urow] < 0 or u.aim_state[urow] == Aim.OFF or u.aim_state[urow] == Aim.LOST:
			continue
		var t := u.row_of(u.aim_t[urow])
		if t >= 0 and u.squad[t] == tid:
			out[t] = int(out.get(t, 0)) + _preview(state, urow, t, u.aim_mode[urow])
	return out


static func _preview(state: BattleState, urow: int, t: int, m: int) -> int:
	return DamagePipeline.preview(state, t, TargetPolicy.hit_damage(state, urow, m), state.rules.wp_type[state.units.weapon[urow]])


## Unit `urow` turns to unit `t`, `d` metres away.
static func _acquire(state: BattleState, urow: int, t: int, is_moving: bool, d: int, sk: PackedInt64Array) -> void:
	var r := state.rules
	var a := r.aim
	var u := state.units
	var w := u.weapon[urow]
	var p := ProjectileSystem.pattern_point(state, u.id_at(urow))
	var most := Aim.cap(a, u.tmpl[urow], w)
	var m := Aim.best_mode(state, urow, is_moving, d, r.ut_hit[u.tmpl[t]] / 2, sk)
	Aim.put(u, &"aim_t", urow, u.id_at(t))
	Aim.put(u, &"aim_read", urow, state.aim_n[u.id_at(urow)])
	Aim.put(u, &"aim_hold", urow, 0)
	Aim.put(u, &"aim_face", urow, u.facing[urow])
	Aim.put(u, &"aim_mode", urow, m)
	var e := u.aim_e[urow]
	if r.offsets != null:
		e = 0
	elif not a.carry:
		e = sk[AimRules.ACQUIRE] * Aim.off(p.y) / 1000
		Aim.put(u, &"aim_b", urow, 0)
		Aim.put(u, &"aim_rb", urow, 0)
		Aim.put(u, &"aim_r", urow, sk[AimRules.ACQUIRE] * Aim.off(p.x) / 1000 if r.md_lobbed[m] == 1 else 0)
	var phase := Aim.SETTLE
	if a.wp_swing[w] > 0:
		var to := Fixed.atan2(u.y[t] - u.y[urow], u.x[t] - u.x[urow])
		var was := u.aim_dir[urow] if u.aim_dir[urow] >= 0 else Muzzle.rest(state, urow)
		var by := absi(posmod(to - was + Fixed.ANGLE_HALF, Fixed.ANGLE_FULL) - Fixed.ANGLE_HALF)
		Aim.put(u, &"aim_dir", urow, to)
		if by > 0:
			phase = Aim.SWING
			Aim.put(u, &"aim_wait", urow, (by + a.wp_swing[w] - 1) / a.wp_swing[w])
			var push := a.turn * by * 360 / Fixed.ANGLE_FULL if r.offsets == null else 0
			e += push if e >= 0 else -push
	Aim.put(u, &"aim_e", urow, clampi(e, -most, most))
	Aim.put(u, &"aim_state", urow, phase)
	FireLanes.clear(state, urow)


## Whether the unit fires now, by its own idea of its shot.
static func _steady(state: BattleState, urow: int, t: int, m: int, d: int, phase: int, sk: PackedInt64Array) -> bool:
	var u := state.units
	if state.rules.offsets != null:
		if phase != Aim.FIRE:
			Aim.put(u, &"aim_state", urow, Aim.FIRE)
		return true  # simple aim: it fires whenever it can
	var bound := Aim.steady(state, urow, t, m, sk)
	if Aim.seen_miss(u, urow, d) <= (bound * state.rules.aim.let_go / 1000 if phase == Aim.FIRE else bound):
		if phase != Aim.FIRE:
			Aim.put(u, &"aim_state", urow, Aim.FIRE)
			Aim.put(u, &"aim_hold", urow, 0)
		return true
	if phase == Aim.FIRE:
		Aim.put(u, &"aim_state", urow, Aim.SETTLE)
	var held := u.aim_hold[urow] + 1
	var out := held * 1000 > sk[AimRules.PATIENCE]
	Aim.put(u, &"aim_hold", urow, 0 if out else held)
	return out


## Fires mode `m` at unit `t` (-1: where its target fell); returns the Stamina it
## costs the unit. One shot of a burst with an interval; without one all of the
## mode's leave together, spread by its scatter (its own spread if it names
## none), and kick once.
static func _shoot(state: BattleState, urow: int, row: int, t: int, m: int, w: int, sk: PackedInt64Array, pending: Dictionary) -> int:
	var r := state.rules
	var a := r.aim
	var u := state.units
	var uid := u.id_at(urow)
	var dmg := Stats.unit(state, urow, &"weapon.modes.*.damage", r.md_damage[m])
	if state.squads.stg_atk[row] != 0:
		dmg = ArenaStages.apply(state, row, ArenaStages.Stat.ATTACK, dmg)
	var step := Fixed.round_div(r.md_speed[m], r.tps)
	var ax := u.aim_x[urow]
	var ay := u.aim_y[urow]
	if t >= 0:
		var at := Aim.lead(state, u.x[urow], u.y[urow], t, step)
		ax = at[0]
		ay = at[1]
		Aim.put(u, &"aim_x", urow, ax)
		Aim.put(u, &"aim_y", urow, ay)
		if a.wp_swing[w] > 0:
			Aim.put(u, &"aim_dir", urow, Fixed.atan2(ay - u.y[urow], ax - u.x[urow]))
	var n := _leave(r, m)
	var scatter := a.md_scatter[m] if a.md_scatter[m] > 0 or n == 1 else r.md_spread[m]
	var kick := Aim.recoil(state, urow, m, sk)
	var loose := a.wp_recoil_cap[w]
	var most := Aim.cap(a, u.tmpl[urow], w)
	var e := u.aim_e[urow]
	var b := u.aim_b[urow]
	var rg := u.aim_r[urow]
	if r.offsets != null:
		AimOffsets.begin(state, urow)
		var to := AimOffsets.total(state, urow, t)
		e = to.x
		rg = to.y
		kick = 0
	var preview := DamagePipeline.preview(state, t, dmg, r.wp_type[w]) if t >= 0 else 0
	for _i in n:
		var doomed := t < 0 or TargetPolicy.covered(u, t, pending)
		var p := ProjectileSystem.pattern_point(state, uid)
		var off := e + scatter * p.x / 1000
		ProjectileSystem.launch_aimed(state, urow, row, ax, ay, m, w, dmg, step, off, rg, doomed)
		Aim.put(u, &"aim_shot", urow, off)
		if state.trace_shots:
			state.shot_trace.append_array(PackedInt64Array([state.tick, uid, u.aim_t[urow], 0, 1 if doomed else 0]))
		if t >= 0:
			pending[t] = int(pending.get(t, 0)) + preview
	if kick > 0:
		# Recoil alone takes it no farther than the weapon's own bound.
		var p := ProjectileSystem.pattern_point(state, uid)
		e = clampi(e + kick * clampi(p.y, -2000, 2000) / 1000, mini(b - loose, e), maxi(b + loose, e))
		e = clampi(e, -most, most)
		if r.md_lobbed[m] == 1:
			rg = clampi(rg + kick * clampi(p.x, -2000, 2000) / 1000, -most, most)
	if r.offsets == null:
		Aim.put(u, &"aim_e", urow, e)
		Aim.put(u, &"aim_r", urow, rg)
	var left := 0
	if a.md_interval[m] > 0:
		left = (u.aim_burst[urow] if u.aim_burst[urow] > 0 else r.md_shots[m]) - 1
		Aim.put(u, &"aim_burst", urow, left)
	if left > 0:
		Aim.put(u, &"cooldown", urow, a.md_interval[m])
		Aim.put(u, &"fired_tick", urow, state.tick)
		state.squads.set_value(state.squads.id_at(row), &"fired_tick", state.tick)
	else:
		CombatSystem._after_fire(state, u, urow, row, m, w)
		if a.md_interval[m] > 0:
			# The mode's cooldown runs from the first shot of the burst.
			Aim.put(u, &"cooldown", urow, maxi(u.cooldown[urow] - (r.md_shots[m] - 1) * a.md_interval[m], a.md_interval[m]))
	var cost := a.wp_stamina[w] * a.ut_stamina[u.tmpl[urow]] / 100 * n
	return cost * a.support[Aim.support(state, urow) * AimRules.S_COUNT + AimRules.S_STAMINA] / 1000
