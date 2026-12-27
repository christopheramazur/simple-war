extends GutTest
## The army window and the squad window (sw-iqz6.2, GDD 08 §8.3a): opened for
## a commander, a garrison and a caravan, listing every squad; a squad's
## window shows its weapons, abilities and items; Previous/Next and Esc work;
## a click on a chip still does "fights"; an enemy army tells nothing beyond
## the observation.


func before_all() -> void:
	UiPanel.forget()


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	w.record_match = false
	w.use_settings = false
	add_child_autofree(w)
	return w


func _mine(w: WarRoom) -> Dictionary:
	for c: Dictionary in w.client.observe()["commanders"]:
		if int(c["player"]) == w.player:
			return c
	return {}


## A band of the player's with two rifle squads on plot `p`, heading to `to`
## (-1: it stands, a garrison).
func _band(w: WarRoom, p: int, to: int = -1) -> int:
	var s := w.driver.session
	var did := s.state.detachments.spawn({&"player": 1, &"plot": p})
	if to >= 0:
		s.state.detachments.set_value(did, &"dest_plot", to)
	var sq := s.rules.squad_index("rifle_squad")
	for i in 2:
		s.state.squads.spawn({&"holder": -1, &"detachment": did, &"tmpl": sq, &"alive": s.rules.sq_size[sq], &"size": s.rules.sq_size[sq]})
	s.touch()  # changed state directly: the war room observes anew
	return did


func _esc(w: WarRoom) -> void:
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.physical_keycode = KEY_ESCAPE
	k.pressed = true
	w.ui._unhandled_input(k)


func test_the_army_window_lists_every_squad_of_a_commander() -> void:
	var w := _skirmish()
	var me := _mine(w)
	var cid := int(me["id"])
	var army := w.actions.open_army("commander", cid)
	assert_not_null(army)
	var want := (me.get("army", []) as Array).map(func(q: Dictionary) -> int: return int(q["id"]))
	assert_false(want.is_empty(), "the commander has an army")
	assert_eq(army.squad_ids(), want, "every squad, in order")
	assert_true(army.model["has_chest"], "a commander's window has its War Chest")
	for sid: int in want:
		assert_not_null(army.panel.control_for("squad_details", [sid]), "a Details button for squad %d" % sid)
	w.actions.open_army("commander", cid)
	await get_tree().process_frame
	assert_null(w.ui.find(&"army"), "the same action closes it again")


func test_the_army_window_opens_for_a_garrison_and_a_caravan() -> void:
	var w := _skirmish()
	var p := int(_mine(w)["plot"])
	for did: int in [_band(w, p + 1), _band(w, p + 2, p + 4)]:
		var army := w.actions.open_army("band", did)
		assert_eq(army.squad_ids().size(), 2, "band %d lists both its squads" % did)
		assert_false(army.model.has("has_chest"), "a band has no War Chest")
		army.close()
		await get_tree().process_frame


func test_a_squad_window_shows_weapons_abilities_and_items_and_steps() -> void:
	var w := _skirmish()
	var p := int(_mine(w)["plot"])
	var did := _band(w, p + 1)
	var army := w.actions.open_army("band", did)
	var ids := army.squad_ids()
	var sq := w.actions.open_squad(int(ids[0]))
	assert_not_null(sq)
	assert_eq(sq.current(), int(ids[0]))
	var d := w.client.inspect_army_squad(sq.current())
	assert_false((d["inspect"]["units"] as Array).is_empty(), "units with their weapons")
	assert_true((d["inspect"] as Dictionary).has("abilities"), "abilities")
	assert_true((d["overworld"] as Dictionary).has("items"), "equipped items")
	assert_not_null(sq.find_child("Details", true, false))
	assert_false(sq._next.disabled, "two squads: Next works")
	sq.step(1)
	assert_eq(sq.current(), int(ids[1]), "Next shows the second squad without closing")
	sq.step(1)
	assert_eq(sq.current(), int(ids[0]), "and wraps round")
	sq.step(-1)
	assert_eq(sq.current(), int(ids[1]), "Previous goes back")
	# Esc goes back one level: the squad window, then the army window.
	_esc(w)
	await get_tree().process_frame
	assert_null(w.ui.find(&"squad_details"), "Esc closes the squad window")
	assert_not_null(w.ui.find(&"army"), "the army window stays")
	_esc(w)
	await get_tree().process_frame
	assert_null(w.ui.find(&"army"), "a second Esc closes the army window")


func test_a_click_on_a_chip_fights_and_a_right_click_opens_its_window() -> void:
	var w := _skirmish()
	var me := _mine(w)
	w.contexts.select_commander(int(me["id"]))
	w._refresh()
	var chips := w._selection.controls().filter(func(c: Control) -> bool: return str(c.get_meta(&"action")) == "fights")
	assert_false(chips.is_empty(), "the commander's chips")
	var chip: BaseButton = chips[0]
	assert_eq(str(chip.get_meta(&"more")), "squad_details", "a chip has a second action")
	var sid := int((chip.get_meta(&"more_args") as Array)[0])
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	chip.gui_input.emit(right)
	var sq := w.ui.find(&"squad_details") as SquadWindow
	assert_not_null(sq, "a right click opens the squad window")
	if sq != null:
		assert_eq(sq.current(), sid)
		assert_eq(sq.ids.size(), (me["army"] as Array).size(), "stepping through the commander's army")


func test_an_enemy_army_tells_nothing_beyond_the_observation() -> void:
	var w := _skirmish()
	var s := w.driver.session
	var obs := w.client.observe()
	for cid: int in s.state.commanders.ids():
		if int(s.state.commanders.get_value(cid, &"player")) == w.player:
			continue
		var m := SelectionModel.new(w.client, obs).army("commander", cid)
		assert_false(m.has("rows"), "no squads of enemy commander %d" % cid)
		assert_false(m.has("has_chest"), "and no War Chest")
		for sid in OverworldArmies.of(s.state, cid):
			assert_eq(w.client.inspect_army_squad(sid), {}, "nothing of enemy squad %d" % sid)
			var sq := w.actions.open_squad(sid)
			assert_eq(sq._title.text, Words.say("squad.window.unknown"), "its window says it is unknown")
			sq.close()
