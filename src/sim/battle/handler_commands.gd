class_name HandlerCommands
extends RefCounted
## Handler commands: player-level commands, separate from per-creature orders
## (arena 01 §1.3, §2.5; gaps G14 and G15). Not keyed by squad.
##
## Command dict:
##   {"type": "forfeit"}
##   {"type": "switch", "slot": field slot (1 and up), "in": bench squad id,
##    "x", "y": optional landing point (fixed), inside the deploy arc}
##
## Rules checked here: `forfeit` is not counted against the switch limit and
## is refused twice; a forfeit needs a two-sided battle. A switch is checked by
## BattleSwitch.refusal (sw-l1su.10: the format's switches per turn, the bench,
## the recall lock, landing). BattleSession holds the turn's list, executes the
## switches at Reveal and resolves a forfeit at the end of Execute.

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
	var sent := {}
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
					err = BattleSwitch.refusal(state, player, c, switches)
					if err.is_empty() and sent.has(int((c as Dictionary)["in"])):
						err = BattleSwitch.ERR_SENT
					if err.is_empty():
						sent[int((c as Dictionary)["in"])] = true
						# A forced switch (a faint-emptied slot) is free of the per-turn limit.
						if not BattleSwitch.is_forced_command(state, player, c):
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
