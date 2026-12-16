class_name ArenaShield
extends RefCounted
## The shield op (Shellguard, arena 05 §2.4, D4; sw-l1su.27). A shield is
## temporary HP on the holder's units: it soaks every damage type before HP
## (DamagePipeline) and lasts until the end of the turn it was raised in.
## Shields do not stack: a new one tops the temporary HP up to its amount.
##
## Repeats give less (R4.3, R4.4): a raise within `repeat_turns` turns of the
## squad's last one continues the run, each repeat giving repeat_pct percent
## of the one before (50: 100 %, 50 %, 25 %), and the fourth and later in a run
## give nothing (the ability is still paid). The run lives in the sparse
## squad columns shield_turn and shield_run.

const MAX_RUN: int = 3


## Raises a shield of `amount` (fixed) on squad `squad_id` (or its one unit
## `unit_id`) from effect `e` (repeat_pct, repeat_turns). Returns the
## temporary HP given per unit.
static func raise(state: BattleState, squad_id: int, unit_id: int, amount: int, e: Dictionary) -> int:
	var sq: BattleSquads = state.squads
	var srow := sq.row_of(squad_id)
	if srow < 0:
		return 0
	var turn := state.turn + 1  # the turn being executed
	var run := 1
	if sq.shield_turn[srow] >= 0 and turn - sq.shield_turn[srow] <= int(e.get("repeat_turns", 3)):
		run = sq.shield_run[srow] + 1
	sq.set_value(squad_id, &"shield_turn", turn)
	sq.set_value(squad_id, &"shield_run", run)
	var give := amount
	if run > MAX_RUN:
		give = 0
	else:
		for _i in run - 1:
			give = Fixed.round_div(give * int(e.get("repeat_pct", 50)), 100)
	var u: BattleUnits = state.units
	var tmp: PackedInt64Array = u.take_column(&"temp_hp")
	for uid in Effects._units_of(state, squad_id, unit_id):
		var urow := u.row_of(uid)
		tmp[urow] = maxi(tmp[urow], give)
	u.put_column(&"temp_hp", tmp)
	state.events.push(&"shield", {"squad": squad_id, "amount": give, "run": run}, state.tick)
	return give


## End of turn (TurnResolution, after the turn count moves on): shields raised
## in the turn that just ended run out.
static func turn_end(state: BattleState) -> void:
	var sq: BattleSquads = state.squads
	if sq.shield_turn.count(-1) == sq.shield_turn.size():
		return
	var u: BattleUnits = state.units
	var tmp: PackedInt64Array = u.take_column(&"temp_hp")
	for srow in sq.count():
		if sq.shield_turn[srow] == state.turn:
			for urow in Centroids.units_of(state, srow):
				tmp[urow] = 0
	u.put_column(&"temp_hp", tmp)
