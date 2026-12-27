extends GutTest
## The Selection panel as data (sw-mv0m.4): what a commander, a band and a hex
## say (SelectionModel), that every action its specs name does something
## (WarRoomActions), and the orders behind its controls.

const LOOKS_ONLY := ["site", "select_band"]


func before_all() -> void:
	UiPanel.forget()


func _skirmish(value: int = 0) -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	w.record_match = false
	w.use_settings = false
	add_child_autofree(w)
	w.driver.session.state.value[1] = value
	return w


func _story() -> WarRoom:
	var w: WarRoom = load("res://src/presentation/angelfall/angelfall.tscn").instantiate()
	w.use_settings = false
	add_child_autofree(w)
	return w


func _mine(w: WarRoom) -> Dictionary:
	for c: Dictionary in w.client.observe()["commanders"]:
		if int(c["player"]) == w.player:
			return c
	return {}


func _model(w: WarRoom) -> Dictionary:
	return SelectionModel.new(w.client).commander(int(_mine(w)["id"]))


## The control for `action`, shown and pressed as a click does it.
func _press(w: WarRoom, action: String, args: Variant = null) -> void:
	w._refresh()
	var c := w._selection.control_for(action, args) as BaseButton
	assert_not_null(c, "a control for %s %s" % [action, str(args)])
	if c != null:
		assert_false(c.disabled, "%s can be pressed: %s" % [action, c.tooltip_text])
		c.pressed.emit()
		w._refresh()


## What the preset list shows as chosen.
func _said(w: WarRoom) -> String:
	var m := _model(w)
	return (m["presets"] as Array).filter(func(p: Dictionary) -> bool: return p["value"] == m["preset"])[0]["text"]


func _village(w: WarRoom) -> Dictionary:
	for p: int in w.client.observe()["plots"]:
		for f: Dictionary in w.client.inspect_plot(p)["features"]:
			if String(f["name"]) == "Village" and int(f["owner"]) == w.player:
				return {"id": int(f["id"]), "plot": p}
	return {}


## A band of the player's with one rifle squad on plot `p`.
func _band(w: WarRoom, p: int) -> int:
	var s := w.driver.session
	var did := s.state.detachments.spawn({&"player": 1, &"plot": p})
	var sq := s.rules.squad_index("rifle_squad")
	s.state.squads.spawn({&"holder": -1, &"detachment": did, &"tmpl": sq, &"alive": s.rules.sq_size[sq], &"size": s.rules.sq_size[sq]})
	s.touch()  # changed state directly: the war room observes anew
	return did


func test_every_action_the_specs_name_does_something() -> void:
	var w := _skirmish()
	var does := w.actions.table()
	var named := {}
	for id in WarRoomActions.SPECS:
		var spec := UiPanel.spec(id)
		assert_false(spec.is_empty(), "%s is a valid spec" % id)
		for s: Dictionary in UiPanel.sections_of(spec):
			for k: String in ["action", "hover", "more"]:
				if s.has(k):
					named[str(s[k])] = id
	assert_gt(named.size(), 10, "the specs name actions")
	for a: String in named:
		assert_true(does.has(a) and (does[a] as Callable).is_valid(), "%s (%s) has a handler" % [a, named[a]])
	for a: String in does:
		assert_true(named.has(a), "%s is used by a panel" % a)


func test_every_key_the_specs_say_is_a_word() -> void:
	for id in WarRoomActions.SPECS:
		for s: Dictionary in UiPanel.sections_of(UiPanel.spec(id)):
			for k: String in ["text", "tip_text"]:
				if s.has(k):
					assert_ne(Words.say(str(s[k])), str(s[k]), "%s in %s" % [s[k], id])


func test_a_commander_says_its_movement_and_who_fights() -> void:
	var w := _skirmish()
	var me := _mine(w)
	var m := _model(w)
	assert_eq(m["spec"], "selection_commander")
	assert_eq(m["movement"]["text"], "0 of %d planned" % int(w.client.reach(int(me["id"]))["budget"]))
	assert_eq(m["movement"]["frac"], 0.0)
	assert_eq(m["route"], "")
	assert_eq((m["chips"] as Array).size(), (me["army"] as Array).size(), "a chip a squad")
	assert_eq(m["army"], "Army: its own squad and 2 of 6 others", "the three chips, and how many more fit")
	for c: Dictionary in m["chips"]:
		assert_eq(c["on"], (me["battleforce"] as PackedInt64Array).has(int(c["id"])), "lit when it would fight")
	w.contexts.select_commander(int(me["id"]))
	assert_eq(w.route_to(int(me["plot"]) + 1), "")
	m = _model(w)
	assert_eq(m["route"], "Clear route (1 hex)")
	assert_gt(float(m["movement"]["frac"]), 0.0)
	_press(w, "clear_route")
	assert_eq(_model(w)["route"], "")


func test_a_click_on_a_chip_chooses_who_fights() -> void:
	var w := _skirmish()
	var cid := int(_mine(w)["id"])
	w.contexts.select_commander(cid)
	var chips: Array = _model(w)["chips"]
	var own: Dictionary = chips.filter(func(c: Dictionary) -> bool: return c["mark"] != "")[0]
	var rest := chips.filter(func(c: Dictionary) -> bool: return c["mark"] == "")
	assert_gt(rest.size(), 1, "it has squads of its own to choose from")
	var plan := func() -> Dictionary: return _mine(w)["battleforce_plan"]
	# The commander's own squad stays out; the preset stays.
	_press(w, "fights", [own["id"], false])
	assert_false(bool(plan.call()["lead"]))
	assert_true((plan.call()["squads"] as PackedInt64Array).is_empty(), "nothing else was picked by hand")
	_press(w, "fights", [own["id"], true])
	# The others are put out one by one: only its own squad is left.
	for c: Dictionary in rest:
		if c["on"]:
			_press(w, "fights", [c["id"], false])
	assert_eq(_mine(w)["battleforce"], PackedInt64Array([own["id"]]))
	assert_eq(_said(w), "Only its own squad")
	# Then the one that stayed out is picked by hand.
	var spare: Dictionary = rest.filter(func(c: Dictionary) -> bool: return not c["on"])[0]
	_press(w, "fights", [spare["id"], true])
	assert_eq(_mine(w)["battleforce"], PackedInt64Array([own["id"], spare["id"]]))
	assert_eq(_said(w), "Picked by hand")
	# One more than the cap is refused, and the chips stay as they are.
	var over: Dictionary = rest.filter(func(c: Dictionary) -> bool: return c["on"])[0]
	var most := w.client.rules.bf_cap_value
	assert_string_ends_with(_model(w)["fighting"], "strength %d of %d" % [2 * SelectionModel.new(w.client).strength({"tmpl": w.client.rules.squad_index("rifle_squad"), "alive": 8, "size": 8}), most])
	_press(w, "fights", [over["id"], true])
	assert_string_contains(w._hud_note, "cap")
	assert_false((_mine(w)["battleforce"] as PackedInt64Array).has(over["id"]))
	assert_false((w._selection.control_for("fights", [over["id"], true]) as BaseButton).button_pressed)


func test_a_preset_takes_the_place_of_picking_by_hand() -> void:
	var w := _skirmish()
	var cid := int(_mine(w)["id"])
	w.contexts.select_commander(cid)
	var rest := (_model(w)["chips"] as Array).filter(func(x: Dictionary) -> bool: return x["mark"] == "")
	rest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["on"] and not b["on"])
	_press(w, "fights", [rest[0]["id"], false])
	_press(w, "fights", [rest[-1]["id"], true])
	assert_eq(w.orders.choose_preset(SelectionModel.HAND), "", "what it is already")
	assert_eq(_model(w)["preset"], SelectionModel.HAND)
	assert_eq(w.orders.choose_preset(OverworldBattleforce.NONE), "")
	assert_true((_mine(w)["battleforce"] as PackedInt64Array).is_empty(), "none at all: Angels disperse")
	assert_eq(w.orders.choose_preset(""), "")
	assert_eq(_model(w)["preset"], "")
	assert_true(bool(_mine(w)["battleforce_plan"]["lead"]), "its own squad fights again")


func test_what_the_routes_end_offers_is_lit_when_planned_and_off_when_pressed_again() -> void:
	var w := _skirmish(30)
	var village := _village(w)
	var cid := int(_mine(w)["id"])
	w.driver.session.state.commanders.set_value(cid, &"plot", village["plot"])
	w.driver.session.touch()
	w.contexts.select_commander(cid)
	var offers: Dictionary = _model(w)["offers"]
	assert_false(offers.is_empty(), "the village offers something")
	var rows: Array = offers["rows"]
	var recruit: Dictionary = rows.filter(func(r: Dictionary) -> bool: return r["do"] == "recruit")[0]
	assert_string_contains(recruit["text"], "Recruit a rifle squad: ")
	assert_eq(recruit["why"], "")
	_press(w, "activity", ["recruit", recruit["with"]])
	assert_eq(String(w.client.observe()["activities"][cid]["option"]), recruit["with"])
	var lit := (_model(w)["offers"]["rows"] as Array).filter(func(r: Dictionary) -> bool: return r["on"])
	assert_eq(lit.size(), 1)
	assert_eq(lit[0]["text"], recruit["text"])
	_press(w, "activity", ["", ""])
	assert_false((w.client.observe()["activities"] as Dictionary).has(cid), "pressed again: not planned")


func test_what_cannot_be_done_says_why_and_an_order_agrees() -> void:
	var w := _skirmish(0)
	var village := _village(w)
	var cid := int(_mine(w)["id"])
	w.driver.session.state.commanders.set_value(cid, &"plot", village["plot"])
	w.driver.session.touch()
	var offers := w.client.activity_offers(cid)
	assert_gt(offers.size(), 1)
	for o: Dictionary in offers:
		assert_eq(w.client.set_activity(cid, o["activity"], o["option"]), o["why"], "%s %s: the offer and the order say the same" % [o["activity"], o["option"]])
	for r: Dictionary in _model(w)["offers"]["rows"]:
		if r["do"] == "recruit":
			assert_string_contains(r["why"], "you have 0")


func test_a_plan_its_route_no_longer_reaches_can_still_be_cancelled() -> void:
	var w := _skirmish(30)
	var village := _village(w)
	var me := _mine(w)
	var cid := int(me["id"])
	w.driver.session.state.commanders.set_value(cid, &"plot", village["plot"])
	w.driver.session.touch()
	w.contexts.select_commander(cid)
	assert_eq(w.set_activity("recruit", "rifle_squad"), "")
	assert_eq(w.route_to(int(village["plot"]) + 1), "")
	var rows: Array = _model(w)["offers"]["rows"]
	assert_true(rows[0]["on"])
	assert_string_contains(rows[0]["text"], "its route no longer ends there")
	_press(w, "activity", ["", ""])
	assert_false((w.client.observe()["activities"] as Dictionary).has(cid))


func test_reinforcements_are_folded_and_called_and_halted_by_the_same_row() -> void:
	var w := _skirmish()
	var me := _mine(w)
	var cid := int(me["id"])
	var did := _band(w, int(me["plot"]) + 2)
	w.contexts.select_commander(cid)
	var rows := func() -> Array: return (_model(w)["help"] as Array).filter(func(r: Dictionary) -> bool: return r["kind"] == "band" and r["id"] == did)
	assert_eq(rows.call().size(), 1)
	assert_false(rows.call()[0]["on"])
	w._refresh()
	var fold := w._selection.control_for("fold") as Button
	assert_true((fold.get_parent() as UiFold).is_folded(), "folded, with how many are inside")
	w.actions.run("summon", ["band", did, cid, "the garrison"])
	assert_true(rows.call()[0]["on"], "it is on its way")
	assert_eq(rows.call()[0]["to"], -1, "again: it halts")
	w.actions.run("summon", ["band", did, rows.call()[0]["to"], "the garrison"])
	assert_false(rows.call()[0]["on"])


func test_a_band_says_where_it_goes_and_halts() -> void:
	var w := _skirmish()
	var p := int(_mine(w)["plot"])
	var did := _band(w, p + 1)
	w.contexts.select_detachment(did)
	w._refresh()
	var m := SelectionModel.new(w.client).band(did)
	assert_eq(m["spec"], "selection_band")
	assert_eq(m["going"], "Holding this hex.")
	assert_false(m["halts"], "it goes nowhere")
	assert_eq(w.steer_to(p + 3), "")
	m = SelectionModel.new(w.client).band(did)
	assert_string_contains(m["going"], "Heading to ")
	assert_true(m["halts"])
	_press(w, "halt_band")
	assert_eq(SelectionModel.new(w.client).band(did)["going"], "Holding this hex.")
	_press(w, "send_band")
	assert_eq(w.orders.target["kind"], "rally", "the next hex clicked is where it goes")


func test_a_hex_with_one_site_shows_it_without_selecting_it() -> void:
	var w := _skirmish()
	var village := _village(w)
	w.contexts.select_hex(village["plot"])
	var m := SelectionModel.new(w.client).hex(village["plot"])
	assert_eq((m["sites"] as Array).size(), 1)
	assert_string_contains(m["ground"], "movement", "the ground is one line")
	var s: Dictionary = m["sites"][0]
	assert_true(s["open"], "its only site is shown whole")
	assert_false(s["on"], "but not selected: a right click sets no rally point")
	assert_gt((s["lines"] as Array).size(), 0)
	assert_eq(w._rally_feature(), -1)
	_press(w, "site")
	assert_eq(w.contexts.selected_feature, village["id"])


func test_only_the_selected_of_several_sites_is_open() -> void:
	var w := _skirmish()
	var village := _village(w)
	var s := w.driver.session
	s.state.add_feature(village["plot"], s.rules.feature_index("hex_depot"), 1)
	var sites: Array = SelectionModel.new(w.client).hex(village["plot"])["sites"]
	assert_eq(sites.size(), 2)
	assert_eq(sites.filter(func(x: Dictionary) -> bool: return x["open"]).size(), 0)
	sites = SelectionModel.new(w.client).hex(village["plot"], village["id"])["sites"]
	assert_eq(sites.filter(func(x: Dictionary) -> bool: return x["open"]).map(func(x: Dictionary) -> int: return x["id"]), [village["id"]])


func test_unexplored_ground_says_only_that() -> void:
	var w := _skirmish()
	var obs := w.client.observe()
	for p in w.client.rules.plot_count():
		if not (obs["plots"] as Dictionary).has(p) and not (obs["surveyed"] as Dictionary).has(p):
			var m := SelectionModel.new(w.client).hex(p)
			assert_eq(m["notes"], ["Unexplored."])
			assert_eq(m["sites"], [])
			return
	fail_test("the map has unexplored ground")


func test_looking_still_works_while_a_turn_plays() -> void:
	var w := _story()
	w._refresh()
	for p: int in w.client.observe()["plots"]:
		w.contexts.select_hex(p)
		w.show_selection(WarRoom.PLANNING_ONLY_NOTE)
		for c in w._selection.controls():
			var looks: bool = str(c.get_meta(&"action")) in LOOKS_ONLY
			assert_eq((c as BaseButton).disabled, not looks, "%s on plot %d" % [c.get_meta(&"action"), p])
	w.show_selection()


func test_nothing_selected_shows_nothing() -> void:
	var w := _skirmish()
	w.contexts.deselect_all()
	w._refresh()
	assert_eq(w._selection.get_child_count(), 0, "so its frame hides")
