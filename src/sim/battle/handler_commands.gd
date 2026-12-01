class_name HandlerCommands
extends RefCounted
## Handler commands: player-level commands, separate from per-creature orders
## (arena 01 §1.3, §2.5; gaps G14 and G15). Not keyed by squad.
##
## Command dict:
##   {"type": "forfeit"}
##   {"type": "switch", "slot": field slot (1 and up), "in": bench squad id}
##
## Rules checked here: at most one `switch` per handler per turn; `forfeit` is
## not counted against that limit and is refused twice; a forfeit needs a
## two-sided battle; a switch names a fielded creature in its slot and a bench
## creature of the same player. The switch is only validated and held in this
## bead; it is executed by sw-l1su.10. BattleSession holds the turn's list and
## resolves it (forfeit at the end of Execute). Nothing here changes BattleState.

const TYPE_FORFEIT := "forfeit"
const TYPE_SWITCH := "switch"


## Validates one player's full command list for the turn (it replaces the
## earlier list). Returns {"kept": Array of valid command copies, "errors":
## PackedStringArray}. Invalid commands are dropped; valid ones are kept.
static func check(state: BattleState, player: int, commands: Array) -> Dictionary:
	var errors := PackedStringArray()
	var kept := []
	var switches := 0
	var forfeits := 0
	for i in commands.size():
		var c: Variant = commands[i]
		var err := ""
		if typeof(c) != TYPE_DICTIONARY:
			err = "not a command"
		else:
			match str((c as Dictionary).get("type", "")):
				TYPE_FORFEIT:
					if forfeits > 0:
						err = "forfeit given twice"
					elif state.players.size() != 2:
						err = "forfeit needs a two-sided battle"
					else:
						forfeits += 1
				TYPE_SWITCH:
					if switches > 0:
						err = "a second switch in one turn is refused"
					else:
						err = _check_switch(state, player, c)
						if err.is_empty():
							switches += 1
				_:
					err = "unknown handler command '%s'" % str((c as Dictionary).get("type", ""))
		if err.is_empty():
			kept.append((c as Dictionary).duplicate(true))
		else:
			errors.append("command %d: %s" % [i, err])
	return {"kept": kept, "errors": errors}


## The players whose held commands include a forfeit, in player order.
static func forfeiting(held: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	for p in held.keys():
		for c: Variant in held[p]:
			if str((c as Dictionary)["type"]) == TYPE_FORFEIT:
				out.append(int(p))
				break
	out.sort()
	return out


static func _check_switch(state: BattleState, player: int, c: Dictionary) -> String:
	var slot: Variant = c.get("slot", null)
	var into: Variant = c.get("in", null)
	if typeof(slot) != TYPE_INT or typeof(into) != TYPE_INT:
		return "switch needs an integer slot and an integer squad id"
	var sq := state.squads
	var out_row := -1
	for row in sq.count():
		if sq.player[row] == player and sq.slot[row] == slot and sq.is_active(row) and sq.alive[row] > 0:
			out_row = row
	if out_row < 0:
		return "no fielded creature in slot %d" % slot
	var in_row := sq.row_of(int(into))
	if in_row < 0 or sq.player[in_row] != player or not sq.is_bench(in_row):
		return "squad %d is not on this handler's bench" % into
	return ""
