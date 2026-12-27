extends GutTest
## The war room's Commanders and Battles panels as data (sw-mv0m.4), the "without
## orders" button beside End turn, and going to what a row is about.


func before_all() -> void:
	UiPanel.forget()


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	w.record_match = false
	w.use_settings = false
	add_child_autofree(w)
	return w


## The demo room: player 1 in two battles.
func _demo() -> WarRoom:
	var w: WarRoom = load("res://src/presentation/war_room/war_room.tscn").instantiate()
	w.record_match = false
	w.use_settings = false
	add_child_autofree(w)
	return w


func _mine(w: WarRoom) -> Dictionary:
	return CommanderList.own(w.client, w.client.observe())[0]


## A second commander of the player's, on plot `p`.
func _another(w: WarRoom, p: int) -> int:
	var id := w.driver.session.state.commanders.spawn({&"player": 1, &"plot": p, &"tmpl": int(_mine(w)["tmpl"]), &"engagement": -1})
	w.contexts.sync(w.client.observe())
	w.driver.session.touch()  # changed state directly: the war room observes anew
	return id


func _row(w: WarRoom, cid: int) -> Dictionary:
	var rows: Array = CommanderList.model(w.client, w.client.observe(), w.contexts, w.can_order())["commanders"]
	return rows.filter(func(r: Dictionary) -> bool: return r["id"] == cid)[0]


func test_a_commander_says_what_it_does_this_turn() -> void:
	var w := _skirmish()
	var me := _mine(w)
	var cid := int(me["id"])
	assert_eq([_row(w, cid)["status"], _row(w, cid)["style"]], ["No orders", "SmallAccentLabel"], "it stands out")
	w.contexts.select_commander(cid)
	assert_true(_row(w, cid)["on"], "lit while it is selected")
	assert_eq(w.route_to(int(me["plot"]) + 2), "")
	assert_eq([_row(w, cid)["status"], _row(w, cid)["style"]], ["Moving", "SmallDimLabel"])
	assert_string_contains(_row(w, cid)["tip"], "On its way to ")
	w.contexts.follow(cid)
	assert_eq(_row(w, cid)["status"], "Moving, followed")
	w.clear_route()
	assert_eq(_row(w, cid)["status"], "No orders, followed")


func test_a_planned_activity_is_an_order_too() -> void:
	var w := _skirmish()
	var cid := int(_mine(w)["id"])
	w.driver.session.state.value[1] = 30
	w.driver.session.state.commanders.set_value(cid, &"plot", Hex.plot(1, 4, w.client.rules.width))
	w.contexts.select_commander(cid)
	assert_eq(w.set_activity("recruit", "rifle_squad"), "")
	assert_eq(_row(w, cid)["status"], "Recruits")
	assert_eq(CommanderList.idle(w.client, w.client.observe()).size(), 0)


func test_the_button_beside_end_turn_counts_those_without_orders() -> void:
	var w := _skirmish()
	w._refresh()
	assert_true(w._idle_button.visible)
	assert_eq(w._idle_button.text, "1 without orders (N)")
	var first := int(_mine(w)["id"])
	var second := _another(w, int(_mine(w)["plot"]) + 1)
	w._refresh()
	assert_eq(w._idle_button.text, "2 without orders (N)")
	w._idle_button.pressed.emit()
	assert_eq(w.contexts.selected, first)
	w._idle_button.pressed.emit()
	assert_eq(w.contexts.selected, second, "the next one")
	w.keys.actions[&"next_idle"].triggered.emit()
	assert_eq(w.contexts.selected, first, "and round again, by its key too")
	# One with orders is passed over.
	assert_eq(w.route_to(int(_mine(w)["plot"]) + 2), "")
	w._refresh()
	assert_eq(w._idle_button.text, "1 without orders (N)")
	w._idle_button.pressed.emit()
	assert_eq(w.contexts.selected, second)


func test_the_button_waits_while_nothing_can_be_ordered() -> void:
	var w := _skirmish()
	w.turn_seconds = 5.0
	var mover := int(_mine(w)["id"])
	var waits := _another(w, int(_mine(w)["plot"]) + 1)
	w.contexts.select_commander(mover)
	assert_eq(w.route_to(int(_mine(w)["plot"]) + 2), "")
	w._refresh()
	assert_true(w._idle_button.visible, "one waits")
	w.end_turn_requested.emit()
	assert_true(w.playing())
	w._refresh()
	assert_false(w._idle_button.visible, "a turn plays out")
	assert_eq(_row(w, waits)["status"], "", "nobody is said to have no orders then")
	w.keys.actions[&"next_idle"].triggered.emit()
	assert_eq(w.contexts.selected, mover, "nor does the key do anything")


func test_a_commander_out_of_view_is_brought_in_and_one_in_view_moves_nothing() -> void:
	var w := _skirmish()
	await wait_process_frames(2)
	w._refresh()
	var cid := int(_mine(w)["id"])
	var cam := w._main.hex_camera
	var spot := func() -> Vector2: return (cam.world(int(_mine(w)["plot"])) - cam.goal()) * cam.zoom + cam.size / 2.0
	var open := w._main.free_rect()
	w.actions.run("commander", [cid])
	var before := cam.goal()
	w.actions.run("commander", [cid])
	assert_eq(cam.goal(), before, "it is in view: the map stays")
	w._main.pan_camera(Vector2(1500, 900))
	assert_false(open.has_point(spot.call()), "the player looked elsewhere")
	w.actions.run("commander", [cid])
	assert_true(open.has_point(spot.call()), "brought into the open part of the map")


func test_battles_say_their_whole_name_and_pin_and_leave() -> void:
	var w := _demo()
	w._refresh()
	var eids := w.contexts.battles()
	assert_eq(eids.size(), 2)
	assert_null(w._battles.control_for("exit_battle"), "nothing to leave on the overworld")
	for eid in eids:
		var go := w._battles.control_for("battle", [eid]) as Button
		assert_eq(go.text, w.battle_name(eid))
		assert_ne(go.autowrap_mode, TextServer.AUTOWRAP_OFF, "a long name wraps, it is not cut")
	(w._battles.control_for("pin_battle", [eids[0]]) as Button).pressed.emit()
	w._refresh()
	assert_eq(w.contexts.pips, [eids[0]] as Array[int])
	assert_eq((w._battles.control_for("pin_battle", [eids[0]]) as Button).text, "Unpin")
	(w._battles.control_for("battle", [eids[1]]) as Button).pressed.emit()
	w._refresh()
	assert_eq(w.contexts.focus, eids[1])
	var pin := w._battles.control_for("pin_battle", [eids[1]]) as Button
	assert_true(pin.disabled)
	assert_eq(pin.tooltip_text, "You are in this battle now")
	(w._battles.control_for("exit_battle") as Button).pressed.emit()
	assert_eq(w.contexts.focus, ViewContexts.OVERWORLD)


func test_an_event_leads_to_its_battle_or_its_hex() -> void:
	var w := _demo()
	w._refresh()
	var eid := w.contexts.battles()[0]
	w.feed.clear()
	w.feed.tell(1, "A battle begins.", "start", eid, w.contexts.battle_plot(eid))
	w.feed.tell(1, "You took the village.", "", -1, 5)
	w.log_panel.draw_log()
	assert_eq(w.feed.new_count(), 1)
	(w._events.control_for("go_to", [-1, 5]) as Button).pressed.emit()
	w._refresh()
	assert_eq(w.contexts.selected_plot, 5, "the hex is selected")
	(w._events.control_for("go_to", [eid, w.contexts.battle_plot(eid)]) as Button).pressed.emit()
	w._refresh()
	assert_eq(w.contexts.focus, eid)
	assert_eq(w.feed.new_count(), 0, "looked at: not new any more")
	# From inside a battle, a hex is shown on the overworld.
	(w._events.control_for("go_to", [-1, 5]) as Button).pressed.emit()
	w._refresh()
	assert_eq([w.contexts.focus, w.contexts.camera_plot, w.contexts.selected_plot], [ViewContexts.OVERWORLD, 5, 5])


func test_the_hex_card_keeps_off_the_routes_cost_and_a_dialogue() -> void:
	var w := _skirmish()
	await wait_process_frames(2)
	w.contexts.select_commander(int(_mine(w)["id"]))
	w._main._hover_plot = int(_mine(w)["plot"]) + 2
	w._on_hex_hovered(w._main._hover_plot)
	w._refresh()
	await wait_process_frames(3)
	var cost := w._main.labels.where("route")
	assert_true(cost.has_area(), "the route's cost is said")
	var inside := Rect2(Vector2.ZERO, w._main.size)
	assert_true(inside.encloses(cost))
	assert_true(w.cards.in_the_way().any(func(r: Rect2) -> bool: return r.position.is_equal_approx(w._main.get_global_transform() * cost.position)))
	for r: Rect2 in w._main.covered():
		assert_false(r.intersects(cost), "and not under a panel")
	var before := w.cards.in_the_way().size()
	w._dialogue_panel.show()
	assert_eq(w.cards.in_the_way().size(), before + 1)


func test_the_events_title_says_how_many_are_new() -> void:
	var w := _demo()
	w._refresh()
	w.feed.clear()
	w.feed.tell(3, "You lost 2 squads.", "alert", 99, 4)
	w.log_panel.draw_log()
	var f := w.layout.frames.frame("events")
	assert_eq(f._notes.get(0, ""), "1 new")
	w.log_panel.grow_old(2)
	assert_eq(f._notes.get(0, ""), "1 new", "told after turn 2")
	w.log_panel.grow_old(3)
	assert_eq(f._notes.get(0, ""), "")
