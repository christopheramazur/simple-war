class_name SessionSeat
extends BattleSeat
## A seat in one lone BattleSession (sw-4upn.9): the battle screen with no
## overworld behind it (run standalone, a skirmish of one battle, the
## Creature Arena). The battle is named `eid`; there are no reserves or
## arriving squads.

var session: BattleSession
var eid: int = 0


func _init(s: BattleSession, p: int, id: int = 0) -> void:
	session = s
	player = p
	eid = id


func has_battle(id: int) -> bool:
	return id == eid and session != null and not session.is_over()


func battle_ids() -> PackedInt64Array:
	return PackedInt64Array([eid]) if has_battle(eid) else PackedInt64Array()


func is_planning() -> bool:
	return session.clock.phase == PulseClock.Phase.PLANNING and not session.is_over()


func is_reaction() -> bool:
	return session.clock.phase == PulseClock.Phase.REACTION


func phase_name() -> String:
	return session.phase_name()


func turns_resolved() -> int:
	return session.state.turn


func observe(id: int) -> Dictionary:
	return session.observe(player) if id == eid else {}


func rules_of(id: int) -> BattleRules:
	return session.rules if id == eid else null


func telegraphs(id: int) -> Array:
	return session.telegraphs(player) if id == eid else []


func submit_orders(id: int, orders: Array) -> PackedStringArray:
	return session.submit_orders(player, orders) if id == eid else PackedStringArray([NO_SEAT])


func submit_deployment(id: int, placements: Array) -> PackedStringArray:
	return session.submit_deployment(player, placements) if id == eid else PackedStringArray([NO_SEAT])


func forecast(id: int, orders: Array) -> Dictionary:
	return session.forecast(player, orders) if id == eid else {}


## The forecast on a fork of the session, so the worker thread never touches
## the live battle.
func forecast_job(id: int, orders: Array) -> Callable:
	if id != eid or not is_planning():
		return Callable()
	var copy := session.fork()
	var p := player
	return func() -> Dictionary: return copy.forecast(p, orders)


## The session's opportunities, named by this battle's id.
func reaction_opportunities() -> Array:
	var out := []
	for o: Dictionary in session.reaction_opportunities(player):
		var e := o.duplicate()
		e["engagement"] = eid
		out.append(e)
	return out


func submit_reaction(id: int, squad: int, reaction: String, trigger: int) -> String:
	if id != eid:
		return NO_SEAT
	return session.submit_reaction(player, squad, reaction, trigger)


func squad_name(tmpl: int) -> String:
	return EventText.squad_name(session.rules.squad_ids[tmpl])
