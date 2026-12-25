class_name WarRoomSidePanels
extends RefCounted
## The war room's side panels (sw-4upn.10): the battle pips, the menu of
## battles and the commanders list, projected from the client's observation.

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


func refresh_menu() -> void:
	var menu: Array = room.contexts.menu()
	var shown := [room.contexts.focus, menu]
	for m: Dictionary in menu:
		shown.append([room.client.battle_summary(m["engagement"]), room.reserves_ready(m["engagement"])])
	if not room._changed(&"menu", shown):
		return
	room._clear(room._menu)
	for m: Dictionary in menu:
		var line := HBoxContainer.new()
		var go := Button.new()
		go.text = ("▶ " if m["focused"] else "") + WarRoom._tr("warroom.battle.go").format({"name": room.battle_name(m["engagement"]),
			"count": m["commanders"].size(), "s": "" if m["commanders"].size() == 1 else "s"})
		go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		go.pressed.connect(room.contexts.focus_battle.bind(m["engagement"]))
		line.add_child(go)
		var pin := Button.new()
		pin.text = WarRoom._tr("warroom.pin.unpin") if m["pinned"] else WarRoom._tr("warroom.pin.pip")
		pin.disabled = m["focused"]
		pin.pressed.connect(room.contexts.toggle_pin.bind(m["engagement"]))
		line.add_child(pin)
		room._menu.add_child(line)
		var sum := room.client.battle_summary(m["engagement"])
		if not sum.is_empty():
			var l := room._title(EventText.battle_summary(sum))
			l.theme_type_variation = &"SmallAccentLabel"
			l.tooltip_text = WarRoom._tr("warroom.battle.summary.tip").format({
				"band": EventText.band_word(String(sum["band"])), "pool": EventText.pool_word(String(sum["pool"])),
				"squad": MapNames.within(room.battle.squad_name(m["engagement"], int(sum["squad"]))),
				"prev": "" if String(sum["prev_band"]).is_empty() else WarRoom._tr("warroom.battle.summary.was").format({"band": EventText.band_word(String(sum["prev_band"]))})})
			room._menu.add_child(l)
		var can_join := room.reserves_ready(m["engagement"])
		if can_join > 0:
			room._menu.add_child(UiTheme.label(WarRoom._tr("warroom.reserve.join").format({"count": can_join, "s": "" if can_join == 1 else "s"}), "SmallAccentLabel", true))
	# No heading over an empty list (GDD 08 §8.5).
	room._battles_title.visible = room._menu.get_child_count() > 0 or room.contexts.focus != ViewContexts.OVERWORLD
	if room.contexts.focus != ViewContexts.OVERWORLD:
		var back := Button.new()
		back.text = WarRoom._tr("warroom.overworld.exit")
		back.pressed.connect(room.contexts.exit)
		room._menu.add_child(back)
		room._menu.move_child(back, 0)  # first: a long list never scrolls it away


## Each of the player's battles' glance summary (battle_summary), for the
## overworld's battle tiles.
func battle_summaries() -> Dictionary:
	var out := {}
	for eid: int in room.contexts.battles():
		var sum := room.client.battle_summary(eid)
		if not sum.is_empty():
			out[eid] = sum
	return out


func refresh_commanders() -> void:
	# The title's visibility also depends on the focus, so it is in the key.
	var shown := [room.contexts.focus, room.contexts.selected, room.contexts.followed]
	for cmd: Dictionary in room._obs().get("commanders", []):
		if cmd["player"] == room.player:
			shown.append([cmd["id"], cmd["engagement"]])
	if not room._changed(&"commanders", shown):
		return
	room._clear(room._cmds)
	for cmd: Dictionary in room._obs().get("commanders", []):
		if cmd["player"] != room.player:
			continue
		var b := Button.new()
		var tags := []
		if cmd["id"] == room.contexts.selected:
			tags.append(WarRoom._tr("warroom.tag.selected"))
		if cmd["id"] == room.contexts.followed:
			tags.append(WarRoom._tr("warroom.tag.followed"))
		if cmd["engagement"] >= 0:
			tags.append(WarRoom._tr("warroom.tag.in_battle"))
		b.text = WarRoom._tr("warroom.commander.row").format({"name": room.client.names.commander(cmd["id"]), "tags": "" if tags.is_empty() else " (%s)" % ", ".join(tags)})
		b.pressed.connect(room.contexts.select_commander.bind(cmd["id"]))
		room._cmds.add_child(b)
	# No heading over an empty list (GDD 08 §8.5).
	room._commanders_title.visible = room.contexts.focus == ViewContexts.OVERWORLD and room._cmds.get_child_count() > 0
