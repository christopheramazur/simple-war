class_name AimSystem
extends SimSystem
## Moves every unit's aim one tick (Aim, GDD 02 §2.16): what pushes it off, the
## corrections, and the waits of a swing, a charge and a kill not yet noticed.
## Runs before the fire pass, which chooses targets and fires (AimFire). Does
## nothing without fire.aim_model "persistent".


func system_name() -> StringName:
	return &"aim"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var a := state.rules.aim
	if a == null:
		return
	var r := state.rules
	var u := state.units
	var sq := state.squads
	var turned := _velocities(state)
	if r.lanes != null:
		FireLanes.look(state)
	var any_turned := not turned.is_empty()
	var hp := u.hp
	var weapons := u.weapon
	var tmpl := u.tmpl
	var squad := u.squad
	var aim_t := u.aim_t
	var aim_b := u.aim_b
	var mode := u.aim_mode
	var vx := u.aim_vx
	var vy := u.aim_vy
	var facing := u.facing
	var still: PackedInt64Array = u.take_column(&"aim_still")
	var face: PackedInt64Array = u.take_column(&"aim_face")
	var phase: PackedInt64Array = u.take_column(&"aim_state")
	var wait: PackedInt64Array = u.take_column(&"aim_wait")
	var e: PackedInt64Array = u.take_column(&"aim_e")
	var rg: PackedInt64Array = u.take_column(&"aim_r")
	var acc: PackedInt64Array = u.take_column(&"aim_acc")
	var burst: PackedInt64Array = u.take_column(&"aim_burst")
	var fired := u.fired_tick
	var rate := a.wp_rate
	var engaged := sq.engaged
	var still_ticks := a.still_ticks
	var has_arcs := r.has_arcs
	var simple := r.offsets != null
	var due := PackedInt64Array()
	# The squad of the unit at hand, read once a squad.
	var at_squad := -1
	var srow := -1
	for i in hp.size():
		var w := weapons[i]
		if w < 0 or hp[i] <= 0:
			continue
		var moved := vx[i] != 0 or vy[i] != 0
		if moved:
			still[i] = 0
		elif still[i] < still_ticks:
			still[i] += 1
		var now := phase[i]
		if now == Aim.OFF:
			if wait[i] > 0:
				wait[i] -= 1
			continue
		if squad[i] != at_squad:
			at_squad = squad[i]
			srow = sq.row_of(at_squad)
		if wait[i] > 0:
			wait[i] -= 1
		if burst[i] > 0 and state.tick - fired[i] > a.md_interval[mode[i]] + 1:
			burst[i] = 0  # something stopped it: orders, a lock
		if now == Aim.LOST:
			if wait[i] == 0:
				phase[i] = Aim.OFF
			continue
		var t := u.row_of(aim_t[i])
		if t < 0 or hp[t] <= 0:
			# It goes on as before until it sees that its target is down.
			phase[i] = Aim.LOST
			wait[i] = maxi(Fixed.round_div(Aim.skills(state, srow)[AimRules.RECOGNISE], 1000), 1)
			continue
		if engaged[srow] < 0:
			phase[i] = Aim.OFF
			continue
		if now == Aim.SWING and wait[i] == 0:
			phase[i] = Aim.SETTLE
		if simple:
			continue  # no error to grow or correct (AimOffsets)
		if moved or (has_arcs and facing[i] != face[i]):
			var ui := tmpl[i]
			var push := 0
			if moved:
				var bits := (a.wp_support[w] | a.ut_support[ui]) & ~AimRules.BRACED
				push = Fixed.mul(a.wp_walk[w], Fixed.length(vx[i], vy[i])) * a.ut_walk[ui] / 100 \
					* a.support[bits * AimRules.S_COUNT + AimRules.S_WALK] / 1000
			if has_arcs and facing[i] != face[i]:
				if Muzzle.arc(r, ui, w) < Fixed.ANGLE_FULL:
					push += a.turn * absi(posmod(facing[i] - face[i] + Fixed.ANGLE_HALF, Fixed.ANGLE_FULL) - Fixed.ANGLE_HALF) * 360 / Fixed.ANGLE_FULL
				face[i] = facing[i]
			var most := Aim.cap(a, ui, w)
			e[i] = clampi(e[i] + (push if e[i] >= aim_b[i] else -push), -most, most)
		if any_turned and turned.has(t):
			# Its new course moves the true direction by what the change comes to
			# while the shot flies and the unit still follows the old one.
			var dv: Vector2i = turned[t]
			var dx := u.x[t] - u.x[i]
			var dy := u.y[t] - u.y[i]
			var d := maxi(Fixed.length(dx, dy), Fixed.ONE)
			var step := Fixed.round_div(r.md_speed[mode[i]], r.tps)
			var flight := Fixed.div(d, step) if step > 0 else 0
			var ticks := Fixed.round_div(Aim.skills(state, srow)[AimRules.REACT] * Fixed.ONE, 1000) + Fixed.mul(flight, Aim.now_share(a, flight))
			var most := Aim.cap(a, tmpl[i], w)
			var across := Fixed.div(Fixed.mul(dx, dv.y) - Fixed.mul(dy, dv.x), d)
			e[i] = clampi(e[i] - Fixed.div(Fixed.mul(across, ticks), d), -most, most)
			if r.md_lobbed[mode[i]] == 1:
				var along := Fixed.div(Fixed.mul(dx, dv.x) + Fixed.mul(dy, dv.y), d)
				rg[i] = clampi(rg[i] - Fixed.div(Fixed.mul(along, ticks), d), -most, most)
		var n := acc[i] + rate[w]
		if n >= Fixed.ONE:
			n -= Fixed.ONE
			due.append(i)
			due.append(t)
			due.append(srow)
		acc[i] = n
	u.put_column(&"aim_still", still)
	u.put_column(&"aim_face", face)
	u.put_column(&"aim_state", phase)
	u.put_column(&"aim_wait", wait)
	u.put_column(&"aim_e", e)
	u.put_column(&"aim_r", rg)
	u.put_column(&"aim_acc", acc)
	u.put_column(&"aim_burst", burst)
	if not due.is_empty():
		_correct(state, due)


## Every unit's movement over this tick, kept for the next, and its usual
## course, which follows it over fire.aim.course_s; returns the units
## whose course changed: row -> Vector2i (the change, fixed m a tick).
static func _velocities(state: BattleState) -> Dictionary:
	var u := state.units
	var moving := u.moving
	var x := u.x
	var y := u.y
	var vx: PackedInt64Array = u.take_column(&"aim_vx")
	var vy: PackedInt64Array = u.take_column(&"aim_vy")
	var ux: PackedInt64Array = u.take_column(&"aim_ux")
	var uy: PackedInt64Array = u.take_column(&"aim_uy")
	var over := state.rules.aim.course_ticks
	var least := state.rules.aim.course_step
	var turned := {}
	for i in x.size():
		if moving[i] == 0 and vx[i] == 0 and vy[i] == 0 and ux[i] == 0 and uy[i] == 0:
			continue
		var was: Variant = state.prev_pos.get(u.id_at(i))
		var nx := x[i] - int(was[0]) if was != null else 0
		var ny := y[i] - int(was[1]) if was != null else 0
		var ex := absi(nx - vx[i])
		var ey := absi(ny - vy[i])
		if ex >= least or ey >= least or ((ex > 0 or ey > 0) and nx == 0 and ny == 0):
			turned[i] = Vector2i(nx - vx[i], ny - vy[i])
			vx[i] = nx
			vy[i] = ny
		nx = vx[i]
		ny = vy[i]
		if ux[i] == 0 and uy[i] == 0:
			ux[i] = nx
			uy[i] = ny
		elif ux[i] != nx or uy[i] != ny:
			# What is left of it once it is too little to shrink is dropped.
			var bx := Fixed.round_div(nx - ux[i], over)
			var by := Fixed.round_div(ny - uy[i], over)
			ux[i] = nx if bx == 0 else ux[i] + bx
			uy[i] = ny if by == 0 else uy[i] + by
	u.put_column(&"aim_vx", vx)
	u.put_column(&"aim_vy", vy)
	u.put_column(&"aim_ux", ux)
	u.put_column(&"aim_uy", uy)
	return turned


## The corrections due this tick: [unit row, its target's row, its squad's row]
## each.
static func _correct(state: BattleState, due: PackedInt64Array) -> void:
	var u := state.units
	var r := state.rules
	var a := r.aim
	var truth: PackedInt64Array = u.take_column(&"aim_truth")
	var e: PackedInt64Array = u.take_column(&"aim_e")
	var b: PackedInt64Array = u.take_column(&"aim_b")
	var rg: PackedInt64Array = u.take_column(&"aim_r")
	var rb: PackedInt64Array = u.take_column(&"aim_rb")
	var srow := -1
	var sk := PackedInt64Array()
	for k in range(0, due.size(), 3):
		var i := due[k]
		if due[k + 2] != srow:
			srow = due[k + 2]
			sk = Aim.skills(state, srow)
		var ui := u.tmpl[i]
		var m := u.aim_mode[i]
		truth[i] += mini(sk[AimRules.TRUTH] * a.ut_truth[ui] / 100, 1000)
		var true_one := truth[i] >= 1000
		if true_one:
			truth[i] -= 1000
		var to := Vector2i.ZERO if true_one else Aim.misread(state, i, due[k + 1], m, sk)
		var left := 1000 - mini(sk[AimRules.CLOSE] * a.ut_close[ui] / 100, 1000)
		var p := ProjectileSystem.pattern_point(state, u.id_at(i))
		var rest := Aim.settled(state, i, m, sk)
		var most := Aim.cap(a, ui, u.weapon[i])
		b[i] = clampi(to.x + rest * p.y / 1000, -most, most)
		e[i] = clampi(b[i] + (e[i] - to.x) * left / 1000, -most, most)
		if r.md_lobbed[m] == 1:
			rb[i] = clampi(to.y + rest * a.along_pct / 100 * p.x / 1000, -most, most)
			rg[i] = clampi(rb[i] + (rg[i] - to.y) * left / 1000, -most, most)
	u.put_column(&"aim_truth", truth)
	u.put_column(&"aim_e", e)
	u.put_column(&"aim_b", b)
	u.put_column(&"aim_r", rg)
	u.put_column(&"aim_rb", rb)
