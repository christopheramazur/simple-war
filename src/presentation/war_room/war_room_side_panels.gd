class_name WarRoomSidePanels
extends RefCounted
## The war room's side panels (sw-4upn.10): the battle pips, and the Battles and
## Commanders panels, projected from the client's observation.

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


func refresh_pips() -> void:
	var shown := []
	for eid: int in room.contexts.pips:
		shown.append([eid, room.contexts.pip_offsets.get(eid, Vector2.ZERO), room.client.battle_summary(eid),
			room._obs_battle(eid), room._battle_rules(eid)])
	if not room._changed(&"pips", shown):
		return
	room._clear(room._pip_layer)
	for i in room.contexts.pips.size():
		var eid := room.contexts.pips[i]
		var pip := PipPanel.new()
		pip.engagement = eid
		pip.size = WarRoom.PIP_SIZE
		pip.view.terrain_colors = room._terrain_colors
		pip.view.art = room._main.art
		var home := Vector2(12, 12 + i * (WarRoom.PIP_SIZE.y + 10))
		pip.position = home + room.contexts.pip_offsets.get(eid, Vector2.ZERO)
		pip.home = home
		pip.chosen.connect(func(e: int) -> void: room.contexts.focus_battle(e))
		pip.moved.connect(func(e: int, off: Vector2) -> void: room.contexts.move_pip(e, off))
		room._pip_layer.add_child(pip)
		var sum := room.client.battle_summary(eid)
		pip.view.title = room.battle_name(eid) + ("" if sum.is_empty() else " · " + EventText.battle_summary(sum))
		pip.view.show_battle(room._obs_battle(eid), {"terrain": room._battle_rules(eid)})


## The Battles panel: the player's battles, how each goes, and the way back.
func show_battles() -> void:
	var rows := []
	for m: Dictionary in room.contexts.menu():
		var eid := int(m["engagement"])
		var sum := room.client.battle_summary(eid)
		var can_join := room.reserves_ready(eid)
		var here: Array = (m["commanders"] as Array).map(room.client.names.commander)
		rows.append({"id": eid, "name": room.battle_name(eid), "on": m["focused"],
			"tip": Words.say("battles.go.tip") if here.is_empty() else Words.say("battles.go.tip.who", {"names": ", ".join(here)}),
			"pin": Words.say("battles.unpin" if m["pinned"] else "battles.pin"), "open": Words.say("battles.pin.open") if m["focused"] else "",
			"summary": "" if sum.is_empty() else EventText.battle_summary(sum), "summary_tip": _summary_tip(eid, sum),
			"reserves": Words.count("battles.reserves", can_join) if can_join > 0 else ""})
	room._battles.show_model(UiPanel.spec("battles"), {"inside": room.contexts.focus != ViewContexts.OVERWORLD, "battles": rows})


func _summary_tip(eid: int, sum: Dictionary) -> String:
	if sum.is_empty():
		return ""
	var was := String(sum["prev_band"])
	return Words.say("warroom.battle.summary.tip", {
		"band": EventText.band_word(String(sum["band"])), "pool": EventText.pool_word(String(sum["pool"])),
		"squad": MapNames.within(room.battle.squad_name(eid, int(sum["squad"]))),
		"prev": "" if was.is_empty() else Words.say("warroom.battle.summary.was", {"band": EventText.band_word(was)})})


## Each of the player's battles' glance summary (battle_summary), for the
## overworld's battle tiles.
func battle_summaries() -> Dictionary:
	var out := {}
	for eid: int in room.contexts.battles():
		var sum := room.client.battle_summary(eid)
		if not sum.is_empty():
			out[eid] = sum
	return out


## The Commanders panel, and how many of them wait for orders (the top bar).
func show_commanders() -> void:
	var can := room.can_order()
	room._commanders.show_model(UiPanel.spec("commanders"), CommanderList.model(room.client, room._obs(), room.contexts, can))
	var n := CommanderList.idle(room.client, room._obs()).size() if can else 0
	room._idle_button.visible = n > 0
	room._idle_button.text = KeyBindings.fill(Words.count("warroom.idle", n))


## The next commander that waits for orders, after the one selected now.
func next_idle() -> void:
	var ids := CommanderList.idle(room.client, room._obs()) if room.can_order() else PackedInt64Array()
	if not ids.is_empty():
		room.camera.show_commander(ids[posmod(ids.find(room.contexts.selected) + 1, ids.size())])
