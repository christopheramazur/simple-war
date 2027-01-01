class_name CombatSystem
extends SimSystem
## Target selection and fire. GDD 02 §2.6, R3Q7, R5Q5, R6Q1, R6Q8.
##
## - A squad engages its ordered attack target if visible, else the nearest
##   visible enemy squad within its longest weapon range. Squads falling back
##   or withdrawing hold fire.
## - Each armed unit picks a fire mode (moving or standing), the nearest living
##   unit of the engaged squad in range and line of sight, and fires. An
##   indirect mode (mortars) needs no line of sight: the engaged squad is
##   already seen by its side, so a spotter's vision is enough.
## - Reload and cooldown run in real time (GDD 02 §2.6, R6Q8): every living
##   armed unit ticks both timers each tick, engaged or not, concurrently.
##   Emptying a magazine sets both at once, so the gap to the next shot is
##   max(reload, cooldown), not their sum.
## - Hits come from an accuracy accumulator: accuracy * proficiency (* Instinct
##   efficacy when firing on the move). No dice (R2Q6). Under the ruleset's
##   fire.resolution "projectile" each shot is a simulated projectile instead
##   (ProjectileSystem, sw-l1su.65): it hits what it reaches.
## - Every Nth hit is a crit (crit_every / crit_bonus_pct) (R5Q5).
## - Hits are queued; HealthSystem applies the tick's hits together (E2Q2), so
##   fire is simultaneous. Units spread fire: a target whose queued damage
##   already covers its HP is skipped while another is in reach. The victim
##   rule is the squad's targeting policy (TargetPolicy: nearest or focus).
## - Floats: Prowess for ambush and intercept on a new engagement (R6Q1);
##   Legend for archetypal actions (R5Q6). Sinks: Instinct for firing on the
##   move (R4Q6), per squad per second (instinct_fire_moving_per_s, sw-txnj.8).
##   Stamina for HP lost and damage Legend: see HealthSystem.
## - A shot's cooldown is the mode's cooldown_ticks through the stat
##   weapon.modes.*.cooldown_ticks (sw-l1su.71), so effects can change the
##   rate of fire (speed fields, sleep). With no modifier it is the base, so
##   battles without such effects are unchanged.

const COOLDOWN_STAT: StringName = &"weapon.modes.*.cooldown_s"


func system_name() -> StringName:
	return &"combat"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var sq := state.squads
	var locks := not state.locks.is_empty()
	for row in sq.count():
		if not BattleSwitch.landing(state, row):
			_engage(state, row)
	_tick_timers(state)
	for row in sq.count():
		var target := sq.engaged[row]
		if BattleSwitch.landing(state, row):  # a landing creature cannot act (sw-l1su.10)
			continue
		var trow := sq.row_of(target) if target >= 0 else -1
		if trow < 0 or not sq.is_active(trow):
			if state.rules.aim != null:
				AimFire.finish(state, row)
			continue
		if locks:
			# Sleep, freeze, stagger hold its fire (sw-l1su.22).
			if Effects.locked(state, sq.id_at(row), Effects.LOCK_FIRE):
				continue
			if Effects.locked(state, sq.id_at(row), Effects.LOCK_CONFUSE):
				trow = _confused_target(state, row, trow)
		_fire_squad(state, row, trow)


## Confusion (arena 04 R2.6.10, sw-l1su.22): a confused squad counts the
## volleys it begins (a tick with a unit ready to fire); every third goes to
## the nearest friendly squad in its reach instead (ties: lowest ID), if any.
func _confused_target(state: BattleState, row: int, trow: int) -> int:
	var sq := state.squads
	var u := state.units
	var ready := false
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0 and u.weapon[urow] >= 0 and u.reload[urow] == 0 and u.cooldown[urow] == 0:
			ready = true
			break
	if not ready:
		return trow
	var n: PackedInt64Array = sq.take_column(&"confuse_n")
	n[row] += 1
	var third := n[row] % 3 == 0
	sq.put_column(&"confuse_n", n)
	if not third:
		return trow
	var best := -1
	var best_d := 0
	for o in sq.count():
		if o == row or not sq.is_active(o) or sq.alive[o] <= 0 or sq.player[o] != sq.player[row]:
			continue
		var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[o], sq.cy[o])
		if d > sq.reach[row]:
			continue
		if best < 0 or d < best_d or (d == best_d and sq.id_at(o) < sq.id_at(best)):
			best = o
			best_d = d
	if best < 0:
		return trow
	state.events.push(&"confused_fire", {"squad": sq.id_at(row), "target": sq.id_at(best)}, state.tick)
	return best


## The squad row's engaged target this tick (a squad id), or -1. Ordered
## attack target when visible and in reach; else the sticky previous target
## while it stays valid; else the nearest visible enemy in reach. Pure: reads
## state only, so the read model can ask without running a tick.
static func pick_target(state: BattleState, row: int) -> int:
	var sq := state.squads
	var prev := sq.engaged[row]
	var chosen := -1
	if sq.is_active(row) and sq.alive[row] > 0 and not (sq.order[row] in [BattleSquads.Order.FALL_BACK, BattleSquads.Order.WITHDRAW]):
		var me := sq.player[row]
		if sq.order[row] == BattleSquads.Order.ATTACK:
			var trow := sq.row_of(sq.target[row])
			if trow >= 0 and sq.is_active(trow) and sq.seen_by[trow] & BattleSquads.bit(me) != 0 \
					and in_reach(state, row, trow):
				chosen = sq.target[row]
			elif trow >= 0 and sq.slot[trow] == BattleSquads.BENCH:
				return -1  # its target was recalled: lost, no retarget (arena 01 §2.10 rule 1)
		# Sticky targeting: keep the current target while it stays valid.
		if chosen < 0 and prev >= 0:
			var prow := sq.row_of(prev)
			if prow >= 0 and sq.is_active(prow) and sq.alive[prow] > 0 and sq.seen_by[prow] & BattleSquads.bit(me) != 0 					and in_reach(state, row, prow):
				chosen = prev
		if chosen < 0:
			# Runs for every squad without a target, every tick, over all squads:
			# the columns are read once and the cheapest test (seen by me) comes
			# first. The tests are pure, so the order changes no result; ties
			# still go to the lowest row.
			var best_d := 1 << 62
			var bit_me := BattleSquads.bit(me)
			var player := sq.player
			var alive := sq.alive
			var seen := sq.seen_by
			var destroyed := sq.destroyed
			var withdrawn := sq.withdrawn
			var cx := sq.cx
			var cy := sq.cy
			for t in sq.count():
				if (seen[t] & bit_me) == 0 or player[t] == me or alive[t] == 0 \
						or destroyed[t] != 0 or withdrawn[t] != 0:
					continue
				var d := Fixed.distance(cx[row], cy[row], cx[t], cy[t])
				if d < best_d and in_reach(state, row, t):
					best_d = d
					chosen = sq.id_at(t)
	return chosen


## Whether squad `row` can reach squad `t` (sw-txnj.5, U1Q28): some living
## armed unit of `row` has some living unit of `t` within its weapon range,
## unit to unit, so a squad engages as its first unit comes into range and
## its units open fire one by one, not when the centroids meet the longest
## range. Broadphase: centroids within reach plus both coherency radii.
static func in_reach(state: BattleState, row: int, t: int) -> bool:
	var sq := state.squads
	var r := state.rules
	var broad := sq.reach[row] + MovementSystem.coherency_m(state, row) + MovementSystem.coherency_m(state, t) + Elevation.max_reach_bonus(r)
	if Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[t], sq.cy[t]) > broad:
		return false
	var u := state.units
	var theirs := Centroids.units_of(state, t)
	var hp := u.hp
	var ux := u.x
	var uy := u.y
	var flat := r.elev.is_empty()
	for a in Centroids.units_of(state, row):
		var w := u.weapon[a]
		if hp[a] <= 0 or w < 0:
			continue
		var rng := r.wp_range[w]
		var rng2 := rng * rng
		var ax := ux[a]
		var ay := uy[a]
		for b in theirs:
			if hp[b] <= 0:
				continue
			var dx := ux[b] - ax
			var dy := uy[b] - ay
			if flat:
				if dx * dx + dy * dy <= rng2:
					return true
			else:
				var hr := rng + Elevation.reach_bonus(r, ax, ay, ux[b], uy[b])
				if dx * dx + dy * dy <= hr * hr:
					return true
	return false


## Whether unit `urow` fires in moving mode this tick (sw-txnj.6, U1Q28). A
## unit that moved this tick and reaches its firing position on it stands:
## under an attack order, with no firing position held before this tick, and
## a standing shot from where it now stands. Walking units without a position
## keep their moving mode. Shared by the fire pass and BattleActivity, so the
## hold reasons and the volley agree.
## `living` is the engaged squad's living positions (FiringPositions.living_of),
## passed by the fire pass so it is read once per squad.
static func fires_moving(state: BattleState, urow: int, living: PackedInt64Array = PackedInt64Array()) -> bool:
	var u := state.units
	var sq := state.squads
	if u.moving[urow] != 1:
		return false
	var row := sq.row_of(u.squad[urow])
	if row < 0 or u.fpos[urow] == FiringPositions.HAS:
		return true
	if not (sq.order[row] in [BattleSquads.Order.ATTACK_MOVE, BattleSquads.Order.ATTACK]):
		return true
	var trow := sq.row_of(sq.engaged[row])
	if trow < 0:
		return true
	return not FiringPositions.point_shot(state, urow, trow, u.x[urow], u.y[urow], living)


## The fire mode unit `urow` uses this tick (moving or standing, per
## fires_moving), or -1: none for that motion, or a moving mode under an
## order whose behaviour forbids fire on the move (bh_fire_on_move,
## sw-txnj.10). Shared by the fire pass and BattleActivity.
static func fire_mode(state: BattleState, urow: int, is_moving: bool) -> int:
	var r := state.rules
	var m := r.pick_mode(state.units.weapon[urow], is_moving)
	if r.aim != null and m >= 0:
		# The one it chose for its target (Aim.best_mode), while that suits how it moves.
		var chosen := state.units.aim_mode[urow]
		if chosen >= 0 and r.md_moving[chosen] == r.md_moving[m]:
			m = chosen
	if m < 0 or r.md_moving[m] == 0:
		return m
	var row := state.squads.row_of(state.units.squad[urow])
	if row >= 0 and r.bh_fire_on_move[FiringPositions.bh(state, row)] == 0:
		return -1
	return m


func _engage(state: BattleState, row: int) -> void:
	var r := state.rules
	var sq := state.squads
	var prev := sq.engaged[row]
	var chosen := pick_target(state, row)
	if chosen == prev:
		return
	var col: PackedInt64Array = sq.take_column(&"engaged")
	col[row] = chosen
	sq.put_column(&"engaged", col)
	if chosen < 0:
		return
	var trow := sq.row_of(chosen)
	var tid := sq.id_at(row)
	state.events.push(&"engagement", {"squad": tid, "target": chosen}, state.tick)
	# Ambush: the target's player cannot see the attacker (R6Q1).
	if sq.seen_by[row] & BattleSquads.bit(sq.player[trow]) == 0:
		Pools.flow(state, row, BattleSquads.PROWESS, Fixed.from_int(r.flt("prowess_ambush")), &"ambush")
		state.events.push(&"ambush", {"squad": tid, "target": chosen}, state.tick)
	# Intercept: charging a squad that is itself charging one of ours (R6Q1).
	if sq.order[row] == BattleSquads.Order.ATTACK and sq.order[trow] == BattleSquads.Order.ATTACK:
		var their := sq.row_of(sq.target[trow])
		if their >= 0 and sq.player[their] == sq.player[row]:
			Pools.flow(state, row, BattleSquads.PROWESS, Fixed.from_int(r.flt("prowess_intercept")), &"intercept")
			state.events.push(&"intercept", {"squad": tid, "target": chosen}, state.tick)


func _fire_squad(state: BattleState, row: int, trow: int) -> void:
	var r := state.rules
	if r.aim != null:
		AimFire.run(state, row, trow)
		return
	var sq := state.squads
	var u := state.units
	var targets := Centroids.units_of(state, trow)
	var shots_total := 0
	var hits_total := 0
	# Moving fire sinks Instinct per squad per second, accrued each tick the
	# squad is firing on the move, not per unit volley (sw-txnj.8): a big
	# squad would otherwise decay faster than a small one.
	var fired_moving := false
	# unit row -> damage already queued on it this volley
	var pending := {}
	# The squad's targeting policy, expected-damage memo and area plan
	# (TargetPolicy, sw-pd2l.4).
	var volley := TargetPolicy.begin_volley(state, row, targets)
	# Positions and HP of the target squad do not change during this pass
	# (hits are only queued), so its living positions are read once.
	var living := FiringPositions.living_of(state, trow)
	var staged := sq.stg_atk[row] != 0 or sq.stg_acc[row] != 0
	var creatures := not r.creature_of.is_empty() and r.creature_of.has(sq.tmpl[row])
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] <= 0:
			continue
		var w := u.weapon[urow]
		if w < 0:
			continue
		var is_moving := fires_moving(state, urow, living)
		var m := fire_mode(state, urow, is_moving)
		if m < 0:
			continue
		# Any target in reach, under either policy: a focus pick is -1 exactly
		# when nearest is, and nearest is the cheap test.
		var near := -1
		var ready := u.reload[urow] <= 0 and u.cooldown[urow] <= 0
		# One that can't fire yet only tells whether the squad has a target in
		# reach on the move, so once one unit has, the rest need not look.
		if is_moving and (ready or not fired_moving):
			near = TargetPolicy.nearest(state, urow, targets, w, m, pending)
			if near >= 0:
				fired_moving = true
		# Readiness gate: the timer pass already ticked this tick; a timer
		# that reached 0 means the unit may fire now. Never tick here too.
		if not ready:
			continue
		if creatures:
			# A creature fires its first usable move instead (sw-mg7p).
			var mv := ArenaMoveFire.fire(state, row, urow, trow, targets)
			if not mv.is_empty():
				shots_total += 1
				if int(mv["damage"]) > 0:
					hits_total += 1
				var vic: int = mv["victim"]
				if state.fx_listening.has("attack"):
					Effects.on_event(state, "attack", sq.id_at(row), u.id_at(urow), sq.id_at(trow), u.id_at(vic), Fixed.ONE)
				pending[vic] = int(pending.get(vic, 0)) + int(mv["damage"]) * Fixed.ONE
				_after_fire(state, u, urow, row, m, w)
				continue
		# What this unit sees of the squad's queued hits (prowess coordination;
		# every other policy sees them all).
		var view := TargetPolicy.view(state, urow, pending, volley)
		# Nearest policy: pick is nearest over the same pending, so the scan
		# above already holds the answer.
		var victim := near if is_moving and volley.policy == TargetPolicy.NEAREST 			else TargetPolicy.pick(state, urow, targets, w, m, view, volley)
		if victim < 0:
			continue
		var accuracy := Stats.unit(state, urow, &"weapon.modes.*.accuracy", r.md_accuracy[m])
		var prof := Stats.unit(state, urow, &"unit.proficiency_pct", Fixed.from_int(r.ut_proficiency[u.tmpl[urow]]))
		var acc := Fixed.mul_ratio(accuracy, prof, 100 * Fixed.ONE)
		var base_dmg := Stats.unit(state, urow, &"weapon.modes.*.damage", r.md_damage[m])
		if staged:
			# Attack and accuracy stages (sw-l1su.18) scale the body weapon too.
			base_dmg = ArenaStages.apply(state, row, ArenaStages.Stat.ATTACK, base_dmg)
			acc = ArenaStages.apply(state, row, ArenaStages.Stat.ACCURACY, acc)
		if is_moving:
			acc = Fixed.mul(acc, Pools.efficacy(state, row, BattleSquads.INSTINCT, Fixed.ONE / 2, Fixed.ONE))
		for _s in r.md_shots[m]:
			if TargetPolicy.covered(u, victim, view):
				var next := TargetPolicy.pick(state, urow, targets, w, m, view, volley)
				if next >= 0:
					victim = next
			shots_total += 1
			if state.fx_listening.has("attack"):
				Effects.on_event(state, "attack", sq.id_at(row), u.id_at(urow), sq.id_at(trow), u.id_at(victim), Fixed.ONE)
			if r.fire_projectiles:
				# Simulated projectile (sw-l1su.65): it hits or misses where it
				# lands. The squad still counts it as covering its victim.
				# Covered as on the hits path below: the victim's queued damage
				# before this shot's own preview is queued.
				var doomed := TargetPolicy.covered(u, victim, pending)
				ProjectileSystem.launch(state, urow, row, trow, victim, m, w, base_dmg, is_moving, doomed)
				if state.trace_shots:
					state.shot_trace.append_array(PackedInt64Array([state.tick, u.id_at(urow), u.id_at(victim), 0, 1 if doomed else 0]))
				pending[victim] = int(pending.get(victim, 0)) + DamagePipeline.preview(state, victim, base_dmg, r.wp_type[w])
				continue
			var hit := _roll_hit(u, urow, acc)
			if state.trace_shots:
				# Covered: the victim's queued damage (before this shot's own
				# hit is queued) already reached its HP, so the shot is overkill.
				var doomed := TargetPolicy.covered(u, victim, pending)
				state.shot_trace.append_array(PackedInt64Array([state.tick, u.id_at(urow), u.id_at(victim), 1 if hit else 0, 1 if doomed else 0]))
				# A hit roll flies nothing: its shot is the line to its victim.
				var from := Muzzle.point(state, urow, w, u.x[victim], u.y[victim])
				state.flight_trace.append_array(PackedInt64Array([state.tick, state.tick, u.id_at(urow), from[0], from[1],
					u.x[victim], u.y[victim], u.id_at(victim) if hit else -1, 0, r.md_aoe[m] if hit else 0, 0, 1 if doomed else 0,
					BattleState.END_HIT if hit else BattleState.END_MISS, sq.player[row]]))
			if not hit:
				continue
			hits_total += 1
			var dmg := base_dmg
			var hits_col: PackedInt64Array = u.take_column(&"hits")
			hits_col[urow] += 1
			var nth := hits_col[urow]
			u.put_column(&"hits", hits_col)
			if r.md_crit_every[m] > 0 and nth % r.md_crit_every[m] == 0:
				dmg += Fixed.round_div(dmg * r.md_crit_bonus[m], 100)
			_queue(state, urow, row, trow, victim, dmg, r.wp_type[w], pending)
			if r.md_aoe[m] > 0:
				for other in targets:
					if other == victim or u.hp[other] <= 0:
						continue
					if Fixed.distance(u.x[victim], u.y[victim], u.x[other], u.y[other]) <= r.md_aoe[m]:
						_queue(state, urow, row, trow, other, dmg, r.wp_type[w], pending)
		_after_fire(state, u, urow, row, m, w)
	if fired_moving:
		var cost := Fixed.round_div(Fixed.from_int(r.sink("instinct_fire_moving_per_s")), r.tps)
		Pools.flow(state, row, BattleSquads.INSTINCT, -cost, &"fire_moving")
	if shots_total > 0:
		state.events.push(&"squad_fired", {"squad": sq.id_at(row), "target": sq.id_at(trow),
			"shots": shots_total, "hits": hits_total, "victims": pending.size()}, state.tick)


func _queue(state: BattleState, urow: int, row: int, trow: int, victim: int, dmg: int, dtype: int, pending: Dictionary) -> void:
	var u := state.units
	var sq := state.squads
	dmg = BattleSwitch.landed_damage(state, trow, dmg)  # a landing target takes more (sw-l1su.10)
	Health.queue(state, u.id_at(urow), sq.id_at(row), u.id_at(victim), sq.id_at(trow), dmg, dtype)
	# Shooters see expected effective damage (GDD 02 §2.6 Remaining HP): the
	# hit through the victim's defences, without evasion and block.
	pending[victim] = int(pending.get(victim, 0)) + DamagePipeline.preview(state, victim, dmg, dtype)


## Real-time weapon timers (GDD 02 §2.6): every living armed unit's reload
## and cooldown tick down once per tick, concurrently, whether or not its
## squad is engaged (holding fire or moving included). A reload reaching 0
## refills the magazine. Row order and integer math keep it deterministic.
func _tick_timers(state: BattleState) -> void:
	var u := state.units
	var r := state.rules
	var rl: PackedInt64Array = u.take_column(&"reload")
	var cd: PackedInt64Array = u.take_column(&"cooldown")
	var ammo: PackedInt64Array = u.take_column(&"ammo")
	for urow in u.count():
		if u.hp[urow] <= 0 or u.weapon[urow] < 0:
			continue
		if rl[urow] > 0:
			rl[urow] -= 1
			if rl[urow] == 0:
				ammo[urow] = r.wp_magazine[u.weapon[urow]]
		if cd[urow] > 0:
			cd[urow] -= 1
	u.put_column(&"reload", rl)
	u.put_column(&"cooldown", cd)
	u.put_column(&"ammo", ammo)


## Range and line-of-fire gate for one target at distance d, shared by the
## fire pass and the hold-fire reasons (BattleActivity) so they can never
## disagree (sw-ll4.27.2).
enum { GATE_OK, GATE_OUT_OF_RANGE, GATE_MIN_RANGE, GATE_NO_LOS, GATE_OUT_OF_ARC }


static func shot_gate(state: BattleState, urow: int, t: int, w: int, m: int, d: int) -> int:
	var r := state.rules
	var u := state.units
	if d > r.reach(w, u.x[urow], u.y[urow], u.x[t], u.y[t]):
		return GATE_OUT_OF_RANGE
	if d < r.wp_min_range[w]:
		return GATE_MIN_RANGE
	if not Muzzle.bears(state, urow, w, u.x[t], u.y[t]):
		return GATE_OUT_OF_ARC
	if r.md_indirect[m] == 0 and not r.los(u.x[urow], u.y[urow], u.x[t], u.y[t]):
		return GATE_NO_LOS
	return GATE_OK


func _roll_hit(u: BattleUnits, urow: int, acc: int) -> bool:
	var col: PackedInt64Array = u.take_column(&"acc_hit")
	col[urow] += acc
	var hit := col[urow] >= Fixed.ONE
	if hit:
		col[urow] -= Fixed.ONE
	u.put_column(&"acc_hit", col)
	return hit


## Mode cooldown `base` (ticks) with the unit's modifiers, in ticks. Percent
## modifiers scale the ticks themselves; only a flat or an override, which is
## written in seconds, needs the seconds.
static func _cooldown(state: BattleState, urow: int, base: int) -> int:
	var tps := state.rules.tps
	for mod: StatModifier in Stats.unit_mods(state, urow, COOLDOWN_STAT):
		if mod.kind == StatModifier.Kind.FLAT or mod.kind == StatModifier.Kind.OVERRIDE:
			return maxi(Fixed.to_int_round(Stats.unit(state, urow, COOLDOWN_STAT, Fixed.from_ratio(base, tps)) * tps), 1)
	return maxi(Fixed.to_int_round(Stats.unit(state, urow, COOLDOWN_STAT, Fixed.from_int(base))), 1)


static func _after_fire(state: BattleState, u: BattleUnits, urow: int, row: int, m: int, w: int) -> void:
	var r := state.rules
	var cd: PackedInt64Array = u.take_column(&"cooldown")
	cd[urow] = r.md_cooldown[m]
	if Stats.unit_has_mods(state, urow, COOLDOWN_STAT):
		cd[urow] = _cooldown(state, urow, r.md_cooldown[m])
	u.put_column(&"cooldown", cd)
	if r.wp_magazine[w] > 0:
		var ammo: PackedInt64Array = u.take_column(&"ammo")
		ammo[urow] -= r.md_shots[m]
		var empty := ammo[urow] <= 0
		u.put_column(&"ammo", ammo)
		if empty:
			var rl: PackedInt64Array = u.take_column(&"reload")
			rl[urow] = maxi(r.wp_reload[w], 1)
			u.put_column(&"reload", rl)
	var ft: PackedInt64Array = u.take_column(&"fired_tick")
	ft[urow] = state.tick
	u.put_column(&"fired_tick", ft)
	var sft: PackedInt64Array = state.squads.take_column(&"fired_tick")
	sft[row] = state.tick
	state.squads.put_column(&"fired_tick", sft)
