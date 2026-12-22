class_name ArenaPreview
extends RefCounted
## Creature Arena preview, picks, leads and disclosure (sw-l1su.11; arena 01
## §1.2, §2.3, §2.4, gaps G1 and G2). Pure rules over BattleRules and
## BattleState; BattleSession runs the phase (its timer, the inputs, the end).
##
## - A team sheet (BattleRules.teams) is checked by team_error when the battle
##   is built. While the battle previews (BattleState.previewing), every team
##   creature waits on the bench, so nothing moves, sees or is targeted.
## - A pick is {"lead": [creature IDs, slot order], "roster": [creature IDs]}
##   ("roster" only when the format picks). pick_error checks it; a missing or
##   refused pick gets default_pick: the first `roster` creatures in team order,
##   the first `active` of them leading. No random choice is ever made.
## - apply places the leads on their slots' stands (slot 1 is the lead), keeps
##   the rest of the roster on the bench, and takes a creature left out of the
##   roster out of the battle (withdrawn).
## - Disclosure (cards): every player sees each team's creature names,
##   elements, Value and size. Stats never show for an opponent's creature, and
##   an opponent's move shows only once revealed: the first time it is used
##   (reveal_move, BattleState.revealed_moves). Until moves run in the sim
##   (sw-l1su.16), a creature uses its strike move when it fires (reveal_fired).


## Why a team sheet cannot enter the battle (01 §2.2 rule 1, §3.2), "" if it can.
static func team_error(r: BattleRules, team: PackedStringArray) -> String:
	if team.size() < r.format_active:
		return "a team of %d creatures is below the format's %d active" % [team.size(), r.format_active]
	if r.format_brought > 0 and team.size() > r.format_brought:
		return "a team of %d creatures is above the format's %d brought" % [team.size(), r.format_brought]
	var seen := {}
	for cid in team:
		var st := r.squad_index(cid)
		if st < 0 or not r.creature_of.has(st):
			return "'%s' is not a creature that can enter a battle" % cid
		if seen.has(cid):
			return "creature '%s' is brought twice" % cid
		seen[cid] = true
	return ""


## How many creatures of `team` enter: the format's roster, at most the team.
static func roster_size(r: BattleRules, team: PackedStringArray) -> int:
	return mini(r.format_roster, team.size()) if r.format_roster > 0 else team.size()


## Why a pick is refused (01 §2.3 rule 4), "" if it is valid. A format without
## picking takes no "roster" other than the whole team.
static func pick_error(r: BattleRules, team: PackedStringArray, pick: Variant) -> String:
	if typeof(pick) != TYPE_DICTIONARY:
		return "a pick is an object with a lead list"
	var d: Dictionary = pick
	for k: String in d:
		if not k in ["lead", "roster"]:
			return "unknown pick field '%s'" % k
	var roster := team
	if d.has("roster"):
		var err := _list_error(d["roster"], "roster")
		if not err.is_empty():
			return err
		roster = PackedStringArray(d["roster"])
		if not r.preview_pick and roster != team:
			return "this format has no pick: the roster is the whole team"
		if roster.size() != roster_size(r, team):
			return "the roster needs %d creatures, has %d" % [roster_size(r, team), roster.size()]
		for cid in roster:
			if not team.has(cid):
				return "'%s' is not in the team" % cid
	elif r.preview_pick and roster_size(r, team) < team.size():
		return "this format picks: the roster is missing"
	if not d.has("lead"):
		return "the lead list is missing"
	var lerr := _list_error(d["lead"], "lead")
	if not lerr.is_empty():
		return lerr
	var lead := PackedStringArray(d["lead"])
	if lead.size() != r.format_active:
		return "the lead list needs %d creatures, has %d" % [r.format_active, lead.size()]
	for cid in lead:
		if not roster.has(cid):
			return "lead '%s' is not in the roster" % cid
	return ""


## A list of distinct creature IDs, or why not.
static func _list_error(v: Variant, what: String) -> String:
	if typeof(v) != TYPE_ARRAY and typeof(v) != TYPE_PACKED_STRING_ARRAY:
		return "the %s is a list of creature IDs" % what
	var seen := {}
	for cid: Variant in v:
		if typeof(cid) != TYPE_STRING:
			return "the %s is a list of creature IDs" % what
		if seen.has(cid):
			return "creature '%s' is twice in the %s" % [cid, what]
		seen[cid] = true
	return ""


## The timeout default (01 §1.2 rule 5, §2.3 rule 5): the first `roster`
## creatures in team order, the first `active` of them leading, in that order.
static func default_pick(r: BattleRules, team: PackedStringArray) -> Dictionary:
	var roster := team.slice(0, roster_size(r, team))
	return {"roster": roster, "lead": roster.slice(0, r.format_active)}


## The pick as applied: the roster filled in (the whole team without a pick).
static func normalized(r: BattleRules, team: PackedStringArray, pick: Dictionary) -> Dictionary:
	var roster := PackedStringArray(pick["roster"]) if pick.has("roster") else team.slice(0, roster_size(r, team))
	return {"roster": roster, "lead": PackedStringArray(pick["lead"])}


## Opens the preview on a freshly built battle with teams: every team creature
## waits on the bench. Called by BattleSetup.create.
static func open(state: BattleState) -> void:
	var sq := state.squads
	for row in sq.count():
		if state.rules.teams.has(sq.player[row]) and state.rules.creature_of.has(sq.tmpl[row]):
			sq.set_value(sq.id_at(row), &"slot", BattleSquads.BENCH)
	state.previewing = true


## Applies one player's pick (already valid, normalized): leads to their
## stands and slots, the rest of the roster to the bench, the others out.
## Pushes the public "preview_pick" event (the lead and roster squad IDs and
## whether the default was used).
static func apply(state: BattleState, player: int, pick: Dictionary, was_default: bool) -> void:
	var r := state.rules
	var sq := state.squads
	var by_creature := squads_of(state, player)
	var roster: PackedStringArray = pick["roster"]
	var lead: PackedStringArray = pick["lead"]
	var mirror := _side_index(r, player) > 0
	var lead_ids := []
	for i in lead.size():
		var sid: int = by_creature[lead[i]]
		var at := stand(r, i + 1, mirror)
		BattleDeploy.place(state, sid, at[0], at[1], _side_facing(r, player), BattleDeploy.area(state, player))
		sq.set_value(sid, &"slot", i + 1)
		lead_ids.append(sid)
	var roster_ids := []
	for cid: String in by_creature:
		var sid: int = by_creature[cid]
		if roster.has(cid):
			roster_ids.append(sid)
		else:
			sq.set_value(sid, &"withdrawn", 1)
	state.events.push(&"preview_pick", {"player": player, "lead": lead_ids, "roster": roster_ids,
		"default": was_default}, state.tick)


## The stand point [x, y] (fixed) of slot `slot`; a mirrored side takes the
## half-turn of the field (01 §3.1 stand_sides).
static func stand(r: BattleRules, slot: int, mirror: bool) -> PackedInt64Array:
	var p := r.stands[slot - 1]
	if not mirror:
		return p
	return PackedInt64Array([Fixed.from_int(r.width) - p[0], Fixed.from_int(r.height) - p[1]])


## creature ID -> squad ID of `player`'s team creatures.
static func squads_of(state: BattleState, player: int) -> Dictionary:
	var sq := state.squads
	var out := {}
	for row in sq.count():
		if sq.player[row] == player and state.rules.creature_of.has(sq.tmpl[row]):
			out[state.rules.creature_of[sq.tmpl[row]]["id"]] = sq.id_at(row)
	return out


static func _side_index(r: BattleRules, player: int) -> int:
	for i in r.sides.size():
		if int(r.sides[i]["player"]) == player:
			return i
	return -1


static func _side_facing(r: BattleRules, player: int) -> int:
	var i := _side_index(r, player)
	return int(r.sides[i]["facing"]) if i >= 0 else 0


# --- disclosure ---------------------------------------------------------------

## The team cards `view` sees (01 §1.1 rule 3, §1.2 rule 1, §2.3 rule 2):
## [{"player", "count", "cards": [...]}] by player. A card has "creature",
## "name", "element", "value", "fainted", "out" (left out of the roster, shown
## once the preview ends) and "moves". Own cards list every move, add "squad",
## "slot", "hp_max", "hp_lost" and "revealed"; an opponent's card lists only
## its revealed moves and no stats. `view`: a Perspective, or a player's ID.
static func cards(state: BattleState, of_view: Variant) -> Array:
	var view := Perspective.of(of_view)
	var r := state.rules
	var sq := state.squads
	var out := []
	var players: Array = r.teams.keys()
	players.sort()
	for p: int in players:
		var own := view.full(p)
		var by_creature := squads_of(state, p)
		var list := []
		for cid: String in r.teams[p]:
			var sid: int = by_creature.get(cid, -1)
			var row := sq.row_of(sid)
			if row < 0:
				continue
			var info: Dictionary = r.creature_of[sq.tmpl[row]]
			var revealed: PackedStringArray = state.revealed_moves.get(sid, PackedStringArray())
			var c := {"creature": cid, "name": r.sq_names[sq.tmpl[row]], "element": info["element"],
				"value": info["value"], "fainted": sq.destroyed[row] == 1,
				"out": not state.previewing and sq.withdrawn[row] == 1,
				"moves": Array(info["moves"] if own else revealed)}
			if own:
				c["squad"] = sid
				c["slot"] = sq.slot[row]
				c["hp_max"] = sq.hp_max[row]
				c["hp_lost"] = sq.hp_lost[row]
				c["revealed"] = Array(revealed)
			list.append(c)
		out.append({"player": p, "count": (r.teams[p] as PackedStringArray).size(), "cards": list})
	return out


## Records that squad `sid` used move `move_id`: from now on every handler
## sees it on the creature's card. Pushes "move_revealed" the first time.
static func reveal_move(state: BattleState, sid: int, move_id: String) -> void:
	var row := state.squads.row_of(sid)
	if row < 0 or move_id.is_empty():
		return
	var list: PackedStringArray = state.revealed_moves.get(sid, PackedStringArray())
	if list.has(move_id):
		return
	list.append(move_id)
	state.revealed_moves[sid] = list
	state.events.push(&"move_revealed", {"squad": sid, "player": state.squads.player[row], "move": move_id}, state.tick)


## After a turn: every creature that fired this turn used its strike move
## (the stand-in until moves run in the sim, sw-l1su.16). Reads the turn log;
## the new events join it.
static func reveal_fired(state: BattleState) -> void:
	var sq := state.squads
	for e: SimEvent in state.turn_log.duplicate():
		if e.type != &"squad_fired":
			continue
		var sid: int = e.data["squad"]
		var row := sq.row_of(sid)
		if row >= 0 and state.rules.creature_of.has(sq.tmpl[row]):
			reveal_move(state, sid, state.rules.creature_of[sq.tmpl[row]]["strike"])
	state.turn_log.append_array(state.events.drain())
