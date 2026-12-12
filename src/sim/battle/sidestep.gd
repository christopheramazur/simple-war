class_name Sidestep
extends SimSystem
## The sidestep (sw-l1su.81, arena 11 1d): a squad whose order allows it
## (`dodge`, order "dodge": true; the arena's judgement sets it from
## training) reads a foe's shot in flight and steps out of its line. A battle
## has it only when its ruleset sets fire.sidestep (step_react_ticks >= 0).
##
## Per squad, in row order, after movement: its lead unit watches every foe
## delivered ability (and weapon shot no faster than max_speed_mps; none by
## default) in BattleState.shots that will pass within its body (half its body
## size plus the shot's area) or land on it. It can step once it has watched
## the shot for its reaction time (reaction_ticks: react_ticks, longer for
## low Instinct and training) and the shot has not reached it yet. The step
## is to the side of the line it already stands on (left when on it), by its
## body size plus margin_m past the line, onto ground its route class can
## stand on (else the other side, else it cannot). It pays step_stamina
## Stamina (it needs that much) and waits cooldown_ticks before the next.
## A landing creature cannot step. Logs `sidestep` {squad, dx, dy}.


func system_name() -> StringName:
	return &"sidestep"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var r := state.rules
	if r.step_react_ticks < 0 or state.shots.is_empty():
		return
	var sq := state.squads
	for row in sq.count():
		if sq.dodge[row] == 0 or not sq.is_active(row) or sq.alive[row] <= 0 or BattleSwitch.landing(state, row):
			continue
		if sq.dodge_tick[row] >= 0 and state.tick - sq.dodge_tick[row] < r.step_cooldown_ticks:
			continue
		if Pools.value(state, row, BattleSquads.STAMINA) < r.step_stamina:
			continue
		var urow := ProjectileSystem.lead_unit(state, row)
		if urow >= 0:
			_watch(state, row, urow)


## The ticks squad row `row` takes to read a shot: react_ticks x (100 +
## instinct_pct x (3 - Instinct) + training_pct x (3 - training)) / 100 for a
## creature (as BattleSwitch.recovery_ticks), react_ticks for others.
static func reaction_ticks(state: BattleState, row: int) -> int:
	var r := state.rules
	var info: Dictionary = r.creature_of.get(state.squads.tmpl[row], {})
	if info.is_empty():
		return r.step_react_ticks
	var inst := int((info.get("simpl", {}) as Dictionary).get("instinct", ArenaCreatures.MID_GRADE))
	var trn := clampi(int(info.get("training", ArenaCreatures.MID_GRADE)), 1, 5)
	var pct := 100 + r.step_instinct_pct * (ArenaCreatures.MID_GRADE - inst) + r.step_training_pct * (ArenaCreatures.MID_GRADE - trn)
	return r.step_react_ticks * maxi(pct, 0) / 100


## The first threatening shot squad row `row` has read, by record order; the
## step away from it, if there is ground to stand on.
static func _watch(state: BattleState, row: int, urow: int) -> void:
	var r := state.rules
	var u := state.units
	var sq := state.squads
	var me := sq.player[row]
	var x := u.x[urow]
	var y := u.y[urow]
	var body := r.ut_body[u.tmpl[urow]]
	var react := reaction_ticks(state, row)
	var s := state.shots
	for o in range(0, s.size(), ProjectileSystem.SHOTS_STRIDE):
		var rec := s.slice(o, o + ProjectileSystem.SHOTS_STRIDE)
		if rec[ProjectileSystem.S_PLAYER] == me or state.tick - rec[ProjectileSystem.S_LAUNCH] < react:
			continue
		if not ProjectileSystem.is_ability(rec) and r.md_speed[rec[ProjectileSystem.S_MODE]] > r.step_max_speed:
			continue  # too fast to read (only abilities, unless max_speed_mps)
		var e := ProjectileSystem.eta(state, rec, x, y)
		if e[0] < 0:
			continue
		var reach := body / 2 + ProjectileSystem._aoe(state, rec)
		if e[1] > reach:
			continue
		var to := _step_point(state, row, rec, x, y, body + reach - e[1] + r.step_margin)
		if to.is_empty():
			continue
		_step(state, row, to[0] - x, to[1] - y)
		return


## Where to step: across the shot's line (a lobbed shot: away from its
## landing point) by `d`, on the side the unit stands, else the other; [] if
## neither is ground it can stand on.
static func _step_point(state: BattleState, row: int, rec: PackedInt64Array, x: int, y: int, d: int) -> PackedInt64Array:
	var r := state.rules
	var nx: int
	var ny: int
	if rec[ProjectileSystem.S_LAND] >= 0:
		var ax := x - rec[ProjectileSystem.S_X]
		var ay := y - rec[ProjectileSystem.S_Y]
		var l := Fixed.length(ax, ay)
		if l <= 0:
			ax = Fixed.ONE
			ay = 0
			l = Fixed.ONE
		nx = Fixed.div(ax, l)
		ny = Fixed.div(ay, l)
	else:
		# The left normal of the line; flipped to the side the unit is on.
		nx = -rec[ProjectileSystem.S_DY]
		ny = rec[ProjectileSystem.S_DX]
		var side := Fixed.mul(x - rec[ProjectileSystem.S_X], nx) + Fixed.mul(y - rec[ProjectileSystem.S_Y], ny)
		if side < 0:
			nx = -nx
			ny = -ny
	var cls := r.sq_route_class[state.squads.tmpl[row]]
	for sign in [1, -1]:
		var px: int = x + sign * Fixed.mul(nx, d)
		var py: int = y + sign * Fixed.mul(ny, d)
		if px < 0 or py < 0 or px >= Fixed.from_int(r.width) or py >= Fixed.from_int(r.height):
			continue
		if r.routes.passable(r, cls, px, py) and r.los(x, y, px, py):
			return PackedInt64Array([px, py])
	return PackedInt64Array()


## Moves every unit of squad row `row` by (dx, dy), pays the Stamina and
## starts the cooldown.
static func _step(state: BattleState, row: int, dx: int, dy: int) -> void:
	var u := state.units
	var sq := state.squads
	var xs: PackedInt64Array = u.take_column(&"x")
	var ys: PackedInt64Array = u.take_column(&"y")
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0:
			xs[urow] += dx
			ys[urow] += dy
	u.put_column(&"x", xs)
	u.put_column(&"y", ys)
	var sid := sq.id_at(row)
	sq.set_value(sid, &"dodge_tick", state.tick)
	Pools.flow(state, row, BattleSquads.STAMINA, -state.rules.step_stamina, &"sidestep")
	state.events.push(&"sidestep", {"squad": sid, "dx": dx, "dy": dy}, state.tick)
