class_name RelationFacts
extends RefCounted
## Relation facts for the Game API (sw-bafi.4, U1 C4; GDD 04 Game API). The
## API answer for one pair of squads, as one player sees it:
##   - every SquadRelation.facts fact (the sim's own read model, fog-filtered
##     for the viewer), and
##   - the two facts only a session can join: `contact` in Planning, from the
##     player's last forecast (IntentForecast contacts: tick, dealt, taken),
##     and `reaction` in the reaction window, from reaction_opportunities and
##     the reaction queued on the squad.
## Both battle sessions (BattleSession, OverworldSession.battle_relation) use
## this one function, so they cannot disagree. Read-only.
##
## Empty when either squad is unseen by the player (the SquadRelation rule),
## so no joined fact can leak an unseen squad; also empty for a squad the
## player does not own, when the join needs its queue.

const CONTACT_KIND := "contact"
const REACTION_KIND := "reaction"
const RULE_CONTACT := "02 §2.2 Forecast"
const RULE_REACTION := "02 §2.2 Reaction window"


## `contacts`: the player's last forecast's contacts for this battle (empty
## when none). `opportunities`: the player's reaction opportunities in this
## battle ([{"squad", "trigger", "reactions", ...}]). Both are only read in
## their own phase.
static func facts(state: BattleState, view: Perspective, a: int, b: int, phase: int, contacts: Array, opportunities: Array) -> Array:
	var out := SquadRelation.facts(state, view, a, b)
	if out.is_empty():
		return []
	if phase == PulseClock.Phase.PLANNING:
		for ct: Dictionary in contacts:
			if (ct["squad"] == a and ct["target"] == b) or (ct["squad"] == b and ct["target"] == a):
				out.append(_contact(ct))
				break
	elif phase == PulseClock.Phase.REACTION:
		for pair: Array in [[a, b], [b, a]]:
			var f := _reaction(state, view, pair[0], pair[1], opportunities)
			if not f.is_empty():
				out.append(f)
	return out


static func _contact(ct: Dictionary) -> Dictionary:
	return {"kind": CONTACT_KIND, "value": "forecast", "from": ct["squad"], "to": ct["target"], "rule": RULE_CONTACT,
		"data": {"tick": ct["tick"], "dealt": ct["dealt"], "taken": ct["taken"],
			"kills_dealt": ct["kills_dealt"], "kills_taken": ct["kills_taken"],
			"reactions": ct["reactions"], "caveat": IntentForecast.CAVEAT}}


## `x`'s reaction against `y`: "queued" when that reaction is set on the
## squad, else "available" when the window offers it. Only own squads: the
## queue of an enemy is hidden.
static func _reaction(state: BattleState, view: Perspective, x: int, y: int, opportunities: Array) -> Dictionary:
	var sq := state.squads
	var row := sq.row_of(x)
	if row < 0 or not view.full(sq.player[row]):
		return {}
	var names: Array = []
	for o: Dictionary in opportunities:
		if o["squad"] == x and o["trigger"] == y:
			names = o["reactions"]
			break
	var queued := ""
	if sq.reaction[row] >= 0 and sq.reaction_trigger[row] == y:
		queued = state.rules.ab_ids[sq.reaction[row]]
	if names.is_empty() and queued.is_empty():
		return {}
	return {"kind": REACTION_KIND, "value": "queued" if not queued.is_empty() else "available",
		"from": x, "to": y, "rule": RULE_REACTION, "data": {"reactions": names, "queued": queued}}
