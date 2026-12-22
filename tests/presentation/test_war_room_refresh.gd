extends GutTest
## War room refresh (sw-w8x): a panel rebuilds only when what it shows changed,
## and a changed panel still shows the new state.


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	w.record_match = false
	add_child_autofree(w)
	return w


func _ids(parent: Node) -> Array:
	var out := []
	for c in parent.get_children():
		out.append(c.get_instance_id())
	return out


func _texts(parent: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	if parent is Button:
		out.append((parent as Button).text)
	for c in parent.get_children():
		_texts(c, out)
	return out


func test_an_unchanged_refresh_keeps_the_panel_nodes() -> void:
	var w := _skirmish()
	w._refresh()
	var cmds := _ids(w._cmds)
	var menu := _ids(w._menu)
	var orders := _ids(w.battle.orders_box)
	assert_gt(cmds.size(), 0, "the player has commanders to list")
	w._refresh()
	assert_eq(_ids(w._cmds), cmds, "commander buttons are kept when nothing changed")
	assert_eq(_ids(w._menu), menu, "battle menu is kept when nothing changed")
	assert_eq(_ids(w.battle.orders_box), orders, "orders are kept when nothing changed")


func test_a_selected_commander_is_redrawn_as_selected() -> void:
	var w := _skirmish()
	w._refresh()
	var cid := -1
	for c: Dictionary in w.client.observe()["commanders"]:
		if c["player"] == 1:
			cid = c["id"]
			break
	assert_gt(cid, -1)
	w.contexts.select_commander(cid)
	w._refresh()
	var found := false
	for t: String in _texts(w._cmds):
		if t.contains("selected"):
			found = true
	assert_true(found, "the selected commander's button says so after the refresh")


func test_the_battle_menu_follows_a_new_battle() -> void:
	var w := _skirmish()
	var guard := 0
	while w.contexts.battles().is_empty() and guard < 60:
		guard += 1
		w.end_turn_requested.emit()
	if w.contexts.battles().is_empty():
		pending("no battle arose on this seed")
		return
	w._refresh()
	var menu_text := ""
	for t: String in _texts(w._menu):
		menu_text += t
	assert_true(menu_text.contains(WarRoom.battle_name(w.contexts.battles()[0])),
		"the menu lists the battle once it exists")


## The demo room, which starts with a battle to focus and pin.
func _demo() -> WarRoom:
	var w: WarRoom = load("res://src/presentation/war_room/war_room.tscn").instantiate()
	w.record_match = false
	add_child_autofree(w)
	var guard := 0
	while w.contexts.battles().is_empty() and guard < 60:
		guard += 1
		w.end_turn_requested.emit()
		w.skip_playback()
	assert_false(w.contexts.battles().is_empty(), "the demo has a battle")
	return w


func test_orders_follow_the_selection_and_are_kept_otherwise() -> void:
	var w := _demo()
	var eid: int = w.contexts.battles()[0]
	w.contexts.focus_battle(eid)
	w._refresh()
	var before := _ids(w.battle.orders_box)
	assert_gt(before.size(), 0, "orders show in a focused battle")
	w._refresh()
	assert_eq(_ids(w.battle.orders_box), before, "kept when nothing changed")
	var own := -1
	for sq: Dictionary in w.client.observe_battle(eid)["squads"]:
		if sq["player"] == w.player and sq["alive"] > 0:
			own = sq["id"]
			break
	w.planner(eid).select([own])
	w._refresh()
	assert_ne(_ids(w.battle.orders_box), before, "a selection rebuilds the orders")


func test_a_reset_view_rebuilds_panels_whose_data_is_the_same() -> void:
	var w := _demo()
	w.contexts.focus_battle(w.contexts.battles()[0])
	w._refresh()
	var eid := w.contexts.focus
	var menu := _ids(w._menu)
	var cmds := _ids(w._cmds)
	var orders := _ids(w.battle.orders_box)
	w._reset_view()
	w.contexts.focus_battle(eid)
	w._refresh()
	assert_ne(_ids(w._menu), menu, "the battle buttons call the new contexts")
	assert_ne(_ids(w._cmds), cmds, "so do the commander buttons")
	assert_ne(_ids(w.battle.orders_box), orders, "the order buttons call the new planner")


func test_a_changed_setting_rebuilds_the_panels() -> void:
	var w := _demo()
	w.contexts.focus_battle(w.contexts.battles()[0])
	w._refresh()
	var panel := _ids(w._battle_box)
	w._refresh()
	assert_eq(_ids(w._battle_box), panel, "the battle panel is kept when nothing changed")
	w.open_options()
	(w.ui.find(&"options") as OptionsScreen).setting_changed.emit("team_palette")
	w._refresh()
	assert_ne(_ids(w._battle_box), panel, "side colours are drawn again")


func test_pips_leave_the_playback_when_it_ends() -> void:
	var w := _demo()
	var eid: int = w.contexts.battles()[0]
	w.contexts.exit()
	w.turn_seconds = 5.0  # a turn is recorded only if it plays out
	var guard := 0
	while not w.client.playback().has(eid) and guard < 6:
		guard += 1
		w.end_turn_requested.emit()
		w.skip_playback()
	w.contexts.pin(eid)
	w._refresh()
	var pips := _ids(w._pip_layer)
	assert_eq(pips.size(), 1, "the battle is pinned")
	w._refresh()
	assert_eq(_ids(w._pip_layer), pips, "kept when nothing changed")
	# A playback of a battle whose observation does not change.
	w._play = {"t": 0.5, "obs": w.client.observe(), "walks": {"commanders": {}, "detachments": {}, "gone": [], "span": 1},
		"battles": w.client.playback(), "turn": 1}
	assert_true((w._play["battles"] as Dictionary).has(eid), "the battle has a turn to play")
	w._show_play()
	assert_false((w._pip_layer.get_child(0) as PipPanel).view._play.is_empty(), "the view shows the playback")
	w.skip_playback()
	w._refresh()
	assert_true((w._pip_layer.get_child(0) as PipPanel).view._play.is_empty(), "the view shows the present again")
