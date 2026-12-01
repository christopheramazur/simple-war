class_name BattleSwitch
extends RefCounted
## Voluntary switches in the arena (sw-l1su.10; arena 01 §2.6, §2.7, build
## step 5). A `switch` handler command is checked when it is given (refusal,
## with the reason the caller gets back) and executed at Reveal, after the
## turn's orders (execute).
##
## Version 1 approximation (01 §2.6, build note): the recall and the deploy
## both happen at the start of the turn, not at tick 0 and tick 30. The
## incoming creature is placed with a landing window that stops its actions
## for deploy_ticks + landing_ticks ticks, and takes landing_pct percent of
## damage over the last landing_ticks of that window. Tick-exact entry is
## step 8 (gap G6). Recall, landing and the bonus are per squad columns
## (BattleSquads.act_tick, bonus_tick, switched_turn), hashed only once set.
##
## Refusal reasons are the 01 §2.7 codes, returned as the command's error
## text: "fainted", "already on field", "not in roster", "no bench",
## "no fielded creature in slot N", "locked: switched in last turn",
## "landing", "a second switch in one turn is refused", and
## "switching is not allowed in this format".

const ERR_NOT_ALLOWED := "switching is not allowed in this format"
const ERR_SECOND := "a second switch in one turn is refused"
const ERR_BAD_TYPES := "switch needs an integer slot and an integer squad id"
const ERR_NO_BENCH := "no bench"
const ERR_FAINTED := "fainted"
const ERR_ON_FIELD := "already on field"
const ERR_NOT_ROSTER := "not in roster"
const ERR_LOCKED := "locked: switched in last turn"
const ERR_LANDING := "landing"


## The reason the switch `c` is refused now, or "" if it is accepted.
## `switches` counts the switch commands this handler already gave this turn.
static func refusal(state: BattleState, player: int, c: Dictionary, switches: int) -> String:
	var r := state.rules
	var sq := state.squads
	if r.switch_per_turn < 1:
		return ERR_NOT_ALLOWED
	if switches >= r.switch_per_turn:
		return ERR_SECOND
	var slot: Variant = c.get("slot", null)
	var into: Variant = c.get("in", null)
	if typeof(slot) != TYPE_INT or typeof(into) != TYPE_INT:
		return ERR_BAD_TYPES
	if not has_bench(state, player):
		return ERR_NO_BENCH
	var in_row := sq.row_of(int(into))
	if in_row < 0 or sq.player[in_row] != player:
		return ERR_NOT_ROSTER
	if sq.destroyed[in_row] != 0:
		return ERR_FAINTED
	if sq.slot[in_row] == BattleSquads.BENCH:
		if not sq.is_bench(in_row):
			return ERR_NOT_ROSTER
	elif sq.slot[in_row] > 0:
		return ERR_ON_FIELD
	else:
		return ERR_NOT_ROSTER
	var out_row := fielded_row(state, player, int(slot))
	if out_row < 0:
		return "no fielded creature in slot %d" % int(slot)
	if sq.switched_turn[out_row] >= 0 and (state.turn + 1) - sq.switched_turn[out_row] <= r.switch_lock_turns:
		return ERR_LOCKED
	if sq.act_tick[out_row] >= 0 and state.tick < sq.act_tick[out_row]:
		return ERR_LANDING
	return ""


## Executes an accepted switch at Reveal: the slot's creature is recalled to
## the bench (keeping its HP and pools, its readying lost), the benched one
## takes the slot and lands. Both creatures' orders are held, and the
## outgoing creature's order is logged as void when it had one.
static func execute(state: BattleState, player: int, c: Dictionary) -> void:
	var r := state.rules
	var sq := state.squads
	var slot := int(c["slot"])
	var out_row := fielded_row(state, player, slot)
	var in_id := int(c["in"])
	var in_row := sq.row_of(in_id)
	var out_id := sq.id_at(out_row)
	var t := state.tick
	var turn := state.turn + 1
	if sq.order[out_row] != BattleSquads.Order.HOLD:
		state.events.push(&"orders_void", {"squad": out_id, "reason": "switching"}, t)
	_hold(state, out_row)
	_hold(state, in_row)
	sq.set_value(out_id, &"slot", BattleSquads.BENCH)
	sq.set_value(out_id, &"engaged", -1)
	sq.set_value(out_id, &"reaction", -1)
	sq.set_value(out_id, &"reaction_trigger", -1)
	sq.set_value(in_id, &"slot", slot)
	sq.set_value(in_id, &"bonus_tick", t + r.switch_deploy_ticks)
	sq.set_value(in_id, &"act_tick", t + r.switch_deploy_ticks + r.switch_landing_ticks)
	sq.set_value(in_id, &"switched_turn", turn)
	state.events.push(&"switch", {"player": player, "slot": slot, "out": out_id, "in": in_id,
		"turn": turn, "can_act_tick": sq.act_tick[in_row]}, t)


## The squad row of `player`'s creature fielded in `slot`, or -1.
static func fielded_row(state: BattleState, player: int, slot: int) -> int:
	var sq := state.squads
	var out := -1
	for row in sq.count():
		if sq.player[row] == player and sq.slot[row] == slot and sq.is_active(row) and sq.alive[row] > 0:
			out = row
	return out


## Whether `player` has a living creature on the bench.
static func has_bench(state: BattleState, player: int) -> bool:
	var sq := state.squads
	for row in sq.count():
		if sq.player[row] == player and sq.is_bench(row):
			return true
	return false


## Whether squad row `row` is landing this tick: it is on the field but cannot act.
static func landing(state: BattleState, row: int) -> bool:
	var at := state.squads.act_tick[row]
	return at >= 0 and state.tick < at


## The damage a hit on squad row `trow` deals this tick: the landing bonus
## (landing_pct percent) over the last landing ticks of its window, else `dmg`.
static func landed_damage(state: BattleState, trow: int, dmg: int) -> int:
	var sq := state.squads
	var from := sq.bonus_tick[trow]
	if from < 0 or state.tick < from or state.tick >= sq.act_tick[trow]:
		return dmg
	return dmg * state.rules.switch_landing_pct / 100


## Holds a squad's orders (BattleOrders.set_order): no move, no target.
static func _hold(state: BattleState, row: int) -> void:
	var sq := state.squads
	BattleOrders.set_order(state, row, BattleSquads.Order.HOLD, sq.cx[row], sq.cy[row], -1, 0)
