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
##
## A forced switch (sw-l1su.12; arena 01 §2.8) fills a slot a faint emptied.
## It recalls nothing, so it has no recall lock or landing check, and it does
## not count against the per-turn limit.

const ERR_NOT_ALLOWED := "switching is not allowed in this format"
const ERR_SECOND := "a second switch in one turn is refused"
const ERR_BAD_TYPES := "switch needs an integer slot and an integer squad id"
const ERR_NO_BENCH := "no bench"
const ERR_FAINTED := "fainted"
const ERR_ON_FIELD := "already on field"
const ERR_NOT_ROSTER := "not in roster"
const ERR_LOCKED := "locked: switched in last turn"
const ERR_LANDING := "landing"
const ERR_SENT := "already sent in this turn"


## The reason the switch `c` is refused now, or "" if it is accepted.
## `switches` counts the voluntary switch commands this handler already gave
## this turn (forced ones are not counted).
static func refusal(state: BattleState, player: int, c: Dictionary, switches: int) -> String:
	var r := state.rules
	var sq := state.squads
	if r.switch_per_turn < 1:
		return ERR_NOT_ALLOWED
	var slot: Variant = c.get("slot", null)
	var into: Variant = c.get("in", null)
	if typeof(slot) != TYPE_INT or typeof(into) != TYPE_INT:
		return ERR_BAD_TYPES
	var forced := is_forced_slot(state, player, int(slot))
	if not forced and switches >= r.switch_per_turn:
		return ERR_SECOND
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
	if forced:
		return ""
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
## outgoing creature's order is logged as void when it had one. A forced
## switch has no outgoing creature (the slot is empty), so nothing is recalled.
static func execute(state: BattleState, player: int, c: Dictionary) -> void:
	var r := state.rules
	var sq := state.squads
	var slot := int(c["slot"])
	var out_row := fielded_row(state, player, slot)
	var in_id := int(c["in"])
	var in_row := sq.row_of(in_id)
	var out_id := -1
	var t := state.tick
	var turn := state.turn + 1
	if out_row >= 0:
		out_id = sq.id_at(out_row)
		if sq.order[out_row] != BattleSquads.Order.HOLD:
			state.events.push(&"orders_void", {"squad": out_id, "reason": "switching"}, t)
		_hold(state, out_row)
		sq.set_value(out_id, &"slot", BattleSquads.BENCH)
		sq.set_value(out_id, &"engaged", -1)
		sq.set_value(out_id, &"reaction", -1)
		sq.set_value(out_id, &"reaction_trigger", -1)
	_hold(state, in_row)
	sq.set_value(in_id, &"slot", slot)
	sq.set_value(in_id, &"bonus_tick", t + r.switch_deploy_ticks)
	sq.set_value(in_id, &"act_tick", t + r.switch_deploy_ticks + r.switch_landing_ticks)
	sq.set_value(in_id, &"switched_turn", turn)
	state.events.push(&"switch", {"player": player, "slot": slot, "out": out_id, "in": in_id,
		"turn": turn, "can_act_tick": sq.act_tick[in_row], "forced": out_row < 0}, t)


## Whether the switch command `c` of `player` is a forced one (its slot is empty
## after a faint, see is_forced_slot). `c["slot"]` must be an int.
static func is_forced_command(state: BattleState, player: int, c: Dictionary) -> bool:
	return is_forced_slot(state, player, int(c["slot"]))


## Whether field slot `slot` of `player` is empty because a creature there
## fainted, with a bench to send in (arena 01 §2.8). Only formats that switch
## have forced slots; a slot with no format is never forced.
static func is_forced_slot(state: BattleState, player: int, slot: int) -> bool:
	var r := state.rules
	return r.switch_per_turn >= 1 and slot >= 1 and slot <= r.format_active \
		and fielded_row(state, player, slot) < 0 and has_bench(state, player)


## The forced slots of `player` in slot order: the prompt at the next Planning
## (arena 01 §2.8 rules 3 and 8). [] when there are none.
static func forced_slots(state: BattleState, player: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for slot in range(1, state.rules.format_active + 1):
		if is_forced_slot(state, player, slot):
			out.append(slot)
	return out


## The timeout default (arena 01 §2.8 rule 6, G11): for each forced slot that
## `held` (the player's commands this turn) does not fill, the first living
## bench creature in roster order that neither `held` nor an earlier default
## sends in. Returns switch commands flagged "default": true; [] when none.
static func forced_defaults(state: BattleState, player: int, held: Array) -> Array:
	var sq := state.squads
	var used := {}
	var filled := {}
	for c: Variant in held:
		if typeof(c) == TYPE_DICTIONARY and str((c as Dictionary).get("type", "")) == "switch":
			used[int(c["in"])] = true
			filled[int(c["slot"])] = true
	var out := []
	for slot: int in forced_slots(state, player):
		if filled.has(slot):
			continue
		for row in sq.count():
			var sid := sq.id_at(row)
			if sq.player[row] == player and sq.is_bench(row) and not used.has(sid):
				used[sid] = true
				out.append({"type": "switch", "slot": slot, "in": sid, "default": true})
				break
	return out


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
