class_name ArenaRetask
extends SimSystem
## Mid-turn re-tasking (sw-l1su.69): in a format with `retask`, a creature
## does not stand idle for the rest of the turn when what it was doing ends.
##
## - Its attack order's target is no longer on the field (it fainted, to this
##   creature or to an ally, or was recalled): it turns on the nearest foe.
## - It has just finished landing from a switch-in (its act tick is this
##   tick) holding the order a switch-in gets: it starts fighting freely.
##
## "The nearest foe" is the nearest active enemy squad, centre to centre,
## ties lowest row; if the side sees it, an attack order on it, else an
## attack-move to where it stands (as ArenaMatch gives a fight-freely order).
## No foe left: hold. A judged band (`order_keep`) belonged to the old order
## and is dropped. Each change is a `retask` event {squad, reason
## (target_down, target_recalled, landed), target}.
## Runs first in the move phase; with `retask` off it changes nothing.


func system_name() -> StringName:
	return &"arena_retask"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if not state.rules.switch_retask:
		return
	var sq := state.squads
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] <= 0 or BattleSwitch.landing(state, row):
			continue
		var o := sq.order[row]
		var reason := ""
		if o == BattleSquads.Order.ATTACK:
			var trow := sq.row_of(sq.target[row])
			if trow >= 0 and sq.slot[trow] == BattleSquads.BENCH and sq.alive[trow] > 0:
				reason = "target_recalled"
			elif trow < 0 or not sq.is_active(trow) or sq.alive[trow] <= 0:
				reason = "target_down"
		elif o == BattleSquads.Order.HOLD and sq.act_tick[row] == state.tick and sq.switched_turn[row] == state.turn + 1:
			reason = "landed"
		if reason.is_empty():
			continue
		retask(state, row, reason)


## Gives squad row `row` a fight-freely order on the nearest foe (see the
## header); returns the foe's squad id, or -1 (holds).
static func retask(state: BattleState, row: int, reason: String) -> int:
	var sq := state.squads
	var me := sq.player[row]
	var best := -1
	var best_d := 1 << 62
	for r in sq.count():
		if sq.player[r] == me or not sq.is_active(r) or sq.alive[r] <= 0:
			continue
		var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[r], sq.cy[r])
		if d < best_d:
			best_d = d
			best = r
	var sid := sq.id_at(row)
	state.order_keep.erase(sid)
	if best < 0:
		BattleOrders.set_order(state, row, BattleSquads.Order.HOLD, sq.cx[row], sq.cy[row], -1, 0)
	elif sq.seen_by[best] & BattleSquads.bit(me) != 0:
		BattleOrders.set_order(state, row, BattleSquads.Order.ATTACK, sq.cx[best], sq.cy[best], sq.id_at(best), sq.run[row])
	else:
		BattleOrders.set_order(state, row, BattleSquads.Order.ATTACK_MOVE, sq.cx[best], sq.cy[best], -1, sq.run[row])
	var foe := sq.id_at(best) if best >= 0 else -1
	state.events.push(&"retask", {"squad": sid, "reason": reason, "target": foe}, state.tick)
	return foe
