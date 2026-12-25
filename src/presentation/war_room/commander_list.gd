class_name CommanderList
extends RefCounted
## The player's commanders as the Commanders panel lists them (sw-mv0m.4): what
## each does this turn, and which of them wait for orders. It only reads the
## match, through its GameClient and the player's observation.


## The panel's model (data/ui/panels/commanders.json). `can_order`: whether the
## player can give orders now; else nobody is said to have none.
static func model(c: GameClient, obs: Dictionary, contexts: ViewContexts, can_order: bool) -> Dictionary:
	var rows := []
	for cmd in own(c, obs):
		var cid := int(cmd["id"])
		var row := status(c, obs, cmd, can_order)
		if cid == contexts.followed:
			row["status"] = Words.say("commanders.followed", {"status": row["status"]}) if not String(row["status"]).is_empty() \
				else Words.say("commanders.followed.only")
		row.merge({"id": cid, "template": c.rules.commander_ids[int(cmd["tmpl"])], "name": c.names.commander(cid), "on": cid == contexts.selected})
		rows.append(row)
	return {"commanders": rows}


## The player's own commanders, as `obs` lists them.
static func own(c: GameClient, obs: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cmd: Dictionary in obs.get("commanders", []):
		if int(cmd["player"]) == c.player:
			out.append(cmd)
	return out


## The IDs of those that do nothing this turn: no battle, no way to go, and
## nothing planned where they stand.
static func idle(c: GameClient, obs: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	for cmd in own(c, obs):
		if int(cmd["engagement"]) < 0 and _route(obs, int(cmd["id"])).is_empty() and _planned(obs, int(cmd["id"])).is_empty():
			out.append(int(cmd["id"]))
	return out


## What one does this turn, in a word or two: {"status", "style", "tip"}.
static func status(c: GameClient, obs: Dictionary, cmd: Dictionary, can_order: bool) -> Dictionary:
	var cid := int(cmd["id"])
	var route := _route(obs, cid)
	var planned := _planned(obs, cid)
	var says := ""
	var tip := ""
	if int(cmd["engagement"]) >= 0:
		says = Words.say("commanders.in_battle")
		tip = Words.say("commanders.in_battle.tip", {"battle": c.names.battle(int(cmd["engagement"]))})
	elif not route.is_empty():
		says = Words.say("commanders.moving")
		tip = Words.say("commanders.moving.tip", {"place": c.names.place(route[route.size() - 1])})
	elif not planned.is_empty():
		says = Words.say("commanders.does." + planned)
	elif can_order:
		return {"status": Words.say("commanders.no_orders"), "style": "SmallAccentLabel", "tip": Words.say("commanders.no_orders.tip")}
	return {"status": says, "style": "SmallDimLabel", "tip": tip}


static func _route(obs: Dictionary, cid: int) -> PackedInt64Array:
	return (obs.get("routes", {}) as Dictionary).get(cid, PackedInt64Array())


## The activity planned for it ("" for none).
static func _planned(obs: Dictionary, cid: int) -> String:
	return String(((obs.get("activities", {}) as Dictionary).get(cid, {}) as Dictionary).get("activity", ""))
