class_name BattleActivity
extends RefCounted
## What a squad is doing and why an armed unit is not firing (sw-ll4.27.2,
## GDD 02 §2.6 "Shown"). Read-only: every code comes from the same state and
## rules functions the combat systems use (CombatSystem.shot_gate,
## BattleRules.pick_mode, the same los), so presentation never guesses and
## the reasons cannot disagree with the simulation. Nothing here is
## fog-filtered: the API layers decide what each viewer may see.
##
## Ticks: a tick's events are observed after it ends (state.tick has already
## advanced), so "fired this tick" means fired_tick == state.tick - 1.


## Squad activity. ENGAGED means it fired on the last completed tick; READY
## means it holds an engagement but did not fire (the units' hold reasons
## say why). HOLDING is the hold-position order (which still fires);
## FALLING_BACK / WITHDRAWING hold fire. BLOCKED: it stands because it can't get
## through to where it was sent, nor round (SquadMarch).
enum Squad { IDLE, MOVING, CLOSING_IN, ENGAGED, READY, HOLDING, FALLING_BACK, WITHDRAWING, BLOCKED }

## Why an armed unit did not fire on the last completed tick. NONE = it
## fired, or nothing stops it (e.g. its squad has not engaged yet).
## MOVING_TO_FIRE (sw-txnj.5): under an attack order it is walking to its
## firing position and has no shot on the way (GDD 02 §2.15). TARGET_LOST
## (sw-iase, arena 01 §2.10 rule 1): the squad's attack target was recalled.
## OUT_OF_ARC: its weapon cannot swing that far (Muzzle). Persistent aim (Aim.hold):
## SETTLING: it thinks its shot is not good enough yet; SWINGING: its weapon is
## on its way to a new target; CHARGING: it has committed to a shot that takes
## a while; KILL_UNSEEN: it has not seen yet that its target is down. Lane
## discipline (FireLanes): FRIEND_IN_LANE: it thinks it would hit a friend;
## LANE_CLOSING: one is about to walk in; WAIT_CHARGING: the one in its way
## charges a weapon, so it waits for that.
enum Hold { NONE, UNARMED, FALLING_BACK, RELOADING, COOLDOWN,
	NO_MOVING_FIRE, MIN_RANGE, OUT_OF_RANGE, NO_LOS, NOT_SPOTTED, NO_TARGET, MOVING_TO_FIRE, LANDING, TARGET_LOST, OUT_OF_ARC,
	SETTLING, SWINGING, CHARGING, KILL_UNSEEN,
	FRIEND_IN_LANE, LANE_CLOSING, WAIT_CHARGING }


static func squad(state: BattleState, row: int) -> int:
	var sq := state.squads
	if not sq.is_active(row) or sq.alive[row] == 0:
		return Squad.IDLE
	if sq.blocked[row] == 1 and sq.moving[row] == 0 and not fired_last_tick(sq.fired_tick[row], state.tick):
		return Squad.BLOCKED
	match sq.order[row]:
		BattleSquads.Order.FALL_BACK:
			return Squad.FALLING_BACK
		BattleSquads.Order.WITHDRAW:
			return Squad.WITHDRAWING
	if sq.engaged[row] >= 0 and fired_last_tick(sq.fired_tick[row], state.tick):
		return Squad.ENGAGED
	if sq.moving[row] == 1:
		return Squad.MOVING if sq.order[row] == BattleSquads.Order.MOVE else Squad.CLOSING_IN
	if sq.engaged[row] >= 0:
		return Squad.READY
	return Squad.HOLDING if BattleOrders.order_name(state, row) == "hold" else Squad.IDLE


## What any viewer may infer from an enemy's behaviour alone: no orders or
## engagement internals leak. Fired on the last tick, moving, or standing.
static func squad_seen(state: BattleState, row: int) -> int:
	var sq := state.squads
	if not sq.is_active(row) or sq.alive[row] == 0:
		return Squad.IDLE
	if fired_last_tick(sq.fired_tick[row], state.tick):
		return Squad.ENGAGED
	return Squad.MOVING if sq.moving[row] == 1 else Squad.IDLE


## The unit's hold-fire reason, in the order the fire pass checks: the
## hold-fire orders, the weapon timers, the fire mode, then the target
## itself. The hold-position order does not hold fire, so it is no reason.
static func hold(state: BattleState, urow: int) -> int:
	var u := state.units
	var sq := state.squads
	var r := state.rules
	if u.hp[urow] <= 0:
		return Hold.NONE
	var w := u.weapon[urow]
	if w < 0:
		return Hold.UNARMED
	if fired_last_tick(u.fired_tick[urow], state.tick):
		return Hold.NONE
	var row := sq.row_of(u.squad[urow])
	if row >= 0 and sq.is_arriving(row):  # in flight to its slot (sw-l1su.13)
		return Hold.LANDING
	if row < 0 or not sq.is_active(row):
		return Hold.NONE
	if BattleSwitch.landing(state, row):  # a switched-in creature cannot act (sw-l1su.10)
		return Hold.LANDING
	if sq.order[row] in [BattleSquads.Order.FALL_BACK, BattleSquads.Order.WITHDRAW]:
		return Hold.FALLING_BACK
	if u.reload[urow] > 0:
		return Hold.RELOADING
	if u.cooldown[urow] > 0:
		return Hold.COOLDOWN
	var walking := moving_to_fire(state, urow)
	var m := CombatSystem.fire_mode(state, urow, CombatSystem.fires_moving(state, urow))
	if m < 0:
		return Hold.MOVING_TO_FIRE if walking else Hold.NO_MOVING_FIRE
	# Before the engagement: pick_target gives a recalled target no retarget,
	# so no other foe in reach changes this reason.
	if _target_recalled(state, row):
		return Hold.TARGET_LOST
	var trow := sq.row_of(sq.engaged[row])
	if trow >= 0 and sq.is_active(trow):
		var th := _target_hold(state, urow, trow, w, m)
		if th == Hold.NONE:
			th = Aim.hold(state, urow)
		return Hold.MOVING_TO_FIRE if walking and th != Hold.NONE else th
	# No engagement: is there anything in weapon reach, and is it spotted?
	var me := BattleSquads.bit(sq.player[row])
	var in_reach := false
	var spotted := false
	for t in sq.count():
		if sq.player[t] == sq.player[row] or not sq.is_active(t) or sq.alive[t] == 0:
			continue
		if Fixed.distance(u.x[urow], u.y[urow], sq.cx[t], sq.cy[t]) > r.reach(w, u.x[urow], u.y[urow], sq.cx[t], sq.cy[t]):
			continue
		in_reach = true
		if sq.seen_by[t] & me != 0:
			spotted = true
	if not in_reach:
		return Hold.NO_TARGET
	return Hold.NOT_SPOTTED if not spotted else Hold.NONE


## Every reason unit `urow` has not to fire, one bit (1 << Hold) each: the one
## hold() names and those behind it. 0: it fires, or nothing stops it.
static func mask(state: BattleState, urow: int) -> int:
	var first := hold(state, urow)
	if first == Hold.NONE:
		return 0
	var u := state.units
	var out := 1 << first
	if first in [Hold.UNARMED, Hold.LANDING]:
		return out
	if u.reload[urow] > 0:
		out |= 1 << Hold.RELOADING
	if u.cooldown[urow] > 0:
		out |= 1 << Hold.COOLDOWN
	var aimed := Aim.hold(state, urow)
	if aimed != Hold.NONE:
		out |= 1 << aimed
	var phase := Aim.phase_hold(state, urow)
	return out if phase == Hold.NONE else out | 1 << phase


## The unit's current victim: the nearest living unit of its engaged squad
## that range and line of fire allow (what it aims at), or -1.
static func victim(state: BattleState, urow: int) -> int:
	var u := state.units
	var sq := state.squads
	var r := state.rules
	var w := u.weapon[urow]
	if w < 0 or u.hp[urow] <= 0:
		return -1
	var row := sq.row_of(u.squad[urow])
	if row < 0:
		return -1
	var trow := sq.row_of(sq.engaged[row])
	if trow < 0 or not sq.is_active(trow):
		return -1
	var m := CombatSystem.fire_mode(state, urow, CombatSystem.fires_moving(state, urow))
	if m < 0:
		return -1
	if r.aim != null and u.aim_state[urow] != Aim.OFF:
		var at := u.row_of(u.aim_t[urow])
		return at if at >= 0 and u.hp[at] > 0 else -1
	var best := -1
	var best_d := 1 << 62
	for t in Centroids.units_of(state, trow):
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		if d < best_d and CombatSystem.shot_gate(state, urow, t, w, m, d) == CombatSystem.GATE_OK:
			best_d = d
			best = t
	return best


## The own-unit weapon report for observe/inspect: the hold reason, weapon,
## ammo / magazine, reload and cooldown left, current victim and its distance
## (raw fixed). Never shown for enemy units (fog).
static func unit_report(state: BattleState, urow: int) -> Dictionary:
	var u := state.units
	var r := state.rules
	var w := u.weapon[urow]
	var v := victim(state, urow)
	return {
		"hold": hold(state, urow),
		"weapon": String(r.weapon_index.find_key(w)) if w >= 0 else "",
		"ammo": u.ammo[urow], "magazine": r.wp_magazine[w] if w >= 0 else 0,
		"reload": u.reload[urow], "cooldown": u.cooldown[urow],
		"victim": u.id_at(v) if v >= 0 else -1,
		"victim_dist": Fixed.distance(u.x[urow], u.y[urow], u.x[v], u.y[v]) if v >= 0 else 0,
	}


## True if the unit holds a firing position it has not reached yet.
static func moving_to_fire(state: BattleState, urow: int) -> bool:
	var u := state.units
	return u.fpos[urow] == FiringPositions.HAS 		and Fixed.distance(u.x[urow], u.y[urow], u.fx[urow], u.fy[urow]) > MovementSystem.unit_arrive(state.rules)


## True when a unit or squad fired on the last completed tick (the tick
## number the fire pass stamped is state.tick - 1 once the tick has ended).
static func fired_last_tick(fired: int, tick: int) -> bool:
	return tick > 0 and fired == tick - 1


## True when squad `row` attacks a creature recalled to the bench (arena 01
## §2.10 rule 1). The same test CombatSystem.pick_target uses to give no
## target. It reads state rather than the one-off target_lost event, so the
## reason holds on every tick the target stays on the bench (sw-iase).
static func _target_recalled(state: BattleState, row: int) -> bool:
	var sq := state.squads
	if sq.order[row] != BattleSquads.Order.ATTACK:
		return false
	var trow := sq.row_of(sq.target[row])
	return trow >= 0 and sq.slot[trow] == BattleSquads.BENCH


## The engaged squad's nearest blocker: a valid target means nothing holds
## the unit (it fired, or spread fire skipped it); else the nearest living
## target's gate is the reason. No living target: NO_TARGET.
static func _target_hold(state: BattleState, urow: int, trow: int, w: int, m: int) -> int:
	var u := state.units
	var nearest := -1
	var nearest_d := 1 << 62
	var gate := CombatSystem.GATE_OK
	for t in Centroids.units_of(state, trow):
		if u.hp[t] <= 0:
			continue
		var d := Fixed.distance(u.x[urow], u.y[urow], u.x[t], u.y[t])
		var g := CombatSystem.shot_gate(state, urow, t, w, m, d)
		if g == CombatSystem.GATE_OK:
			return Hold.NONE
		if d < nearest_d:
			nearest_d = d
			nearest = t
			gate = g
	if nearest < 0:
		return Hold.NO_TARGET
	match gate:
		CombatSystem.GATE_MIN_RANGE:
			return Hold.MIN_RANGE
		CombatSystem.GATE_NO_LOS:
			return Hold.NO_LOS
		CombatSystem.GATE_OUT_OF_ARC:
			return Hold.OUT_OF_ARC
	return Hold.OUT_OF_RANGE
