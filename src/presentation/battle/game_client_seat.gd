class_name GameClientSeat
extends BattleSeat
## The war room's battles through the overworld's GameClient (sw-4upn.9).
## Also where the overworld's arriving squads meet the battle view: in
## Planning, observe merges this player's arrivals in under display IDs
## (ARRIVAL_BASE + overworld ID, so they never meet a battle squad's ID) and
## submit_arrival maps them back.

## Display IDs of arriving squads start here.
const ARRIVAL_BASE: int = 1 << 48

var client: GameClient


func _init(c: GameClient) -> void:
	client = c
	player = c.player


func has_battle(eid: int) -> bool:
	return client.has_battle(eid)


func battle_ids() -> PackedInt64Array:
	return client.battle_ids()


func is_planning() -> bool:
	return client.is_planning()


func is_reaction() -> bool:
	return client.is_reaction()


func phase_name() -> String:
	return client.phase_name()


func turns_resolved() -> int:
	return client.turns_resolved()


## observe_battle with, in Planning, the squads of the player's arriving at
## the next Reveal merged in (merge_arrival).
func observe(eid: int) -> Dictionary:
	return merge_arrival(eid, client.observe_battle(eid))


func rules_of(eid: int) -> BattleRules:
	return client.battle_rules(eid)


func telegraphs(eid: int) -> Array:
	return client.telegraphs(eid)


func submit_orders(eid: int, orders: Array) -> PackedStringArray:
	return client.submit_battle_orders(eid, orders)


func submit_deployment(eid: int, placements: Array) -> PackedStringArray:
	return client.submit_battle_deployment(eid, placements)


func submit_arrival(eid: int, placements: Array) -> PackedStringArray:
	return client.submit_arrival(eid, arrival_placements(placements))


func forecast(eid: int, orders: Array) -> Dictionary:
	return client.forecast_battle(eid, orders)


func forecast_job(eid: int, orders: Array) -> Callable:
	return client.forecast_job(eid, orders)


func reaction_opportunities() -> Array:
	return client.reaction_opportunities()


func submit_reaction(eid: int, squad: int, reaction: String, trigger: int) -> String:
	return client.submit_reaction(eid, squad, reaction, trigger)


func reserves(eid: int) -> Array:
	return client.reserves(eid)


func reinforce(commander: int, squad: int) -> String:
	return client.reinforce(commander, squad)


func squad_name(tmpl: int) -> String:
	return client.names.kind(tmpl)


func battle_name(eid: int) -> String:
	return client.names.battle(eid)


func commander_name(cid: int) -> String:
	return client.names.commander(cid)


## Adds this player's arrivals in Planning (sw-bafi.18 joiners, sw-bafi.19
## reinforcements of a side already fighting) to a battle observation: the
## squads of session.arrival as own squads at their shown places, marked
## "arriving", under display IDs, and the area as "arrival_area". The planner
## places them like deployment; submit_arrival maps the IDs back. A joiner's
## view (no observation) is built from the arrival alone and marked
## "arrival", so it sends no orders. `obs` unchanged when nothing of this
## player's arrives there in Planning.
func merge_arrival(eid: int, obs: Dictionary) -> Dictionary:
	if not client.is_planning():
		return obs
	var a := client.arrival(eid)
	var r := rules_of(eid)
	if a.is_empty() or r == null:
		return obs
	var squads := []
	for q: Dictionary in a["squads"]:
		var st := int(q["tmpl"])
		var size: int = r.sq_members[st].size()
		squads.append({"id": ARRIVAL_BASE + int(q["squad"]), "player": player, "template": r.squad_ids[st],
			"name": r.sq_names[st], "size": size, "alive": size, "destroyed": false, "withdrawn": false,
			"abilities": [], "x": q["x"], "y": q["y"], "facing": q["facing"], "placed": q["placed"], "arriving": true})
	var out := obs.duplicate()
	if obs.is_empty():
		out = {"engagement": eid, "player": player, "phase": client.phase_name(), "arrival": true,
			"width": r.width, "height": r.height, "deploying": false, "areas": [], "squads": [], "units": []}
	out["squads"] = (out.get("squads", []) as Array) + squads
	out["arrival_area"] = a["area"]
	return out


## Arrival placements from the planner (display IDs) for submit_arrival
## (overworld IDs).
static func arrival_placements(placements: Array) -> Array:
	var out := []
	for d: Dictionary in placements:
		var e := d.duplicate()
		e["squad"] = int(d["squad"]) - ARRIVAL_BASE
		out.append(e)
	return out
