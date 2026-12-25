extends GutTest
## The playable Angelfall scene (sw-cf6): the war room on angelfall_frontier
## with overworld orders (routes, battleforce, supply lines), the message
## log and the mission banner.

const W := 12


func P(col: int, row: int) -> int:
	return Hex.plot(col, row, W)


func _room() -> WarRoom:
	var w: WarRoom = load("res://src/presentation/angelfall/angelfall.tscn").instantiate()
	w.use_settings = false  # the scene plays turns out over the saved time; tests resolve at once
	add_child_autofree(w)
	return w


func test_jeff_disperses_the_blockade_from_the_ui() -> void:
	var w := _room()
	assert_eq(w.driver.session.map_id, "angelfall_frontier")
	var jeff: int = w.driver.session.state.commanders.ids()[0]
	w.contexts.select_commander(jeff)
	assert_eq(w.set_battleforce(OverworldBattleforce.NONE, false), "")
	var start: int = w.driver.session.state.commanders.get_value(jeff, &"plot")
	assert_eq(w.route_to(P(7, 3)), "")
	assert_false((w.driver.session.observe(1)["routes"] as Dictionary).is_empty(), "the route is planned")
	var guard := 0
	while w.driver.session.state.vars.get("angels_dispersed", 0) == 0 and guard < 4:
		guard += 1
		if w.driver.session.state.commanders.get_value(jeff, &"plot") != P(7, 3):
			w.route_to(P(7, 3))
		w.end_turn_requested.emit()
	assert_ne(w.driver.session.state.commanders.get_value(jeff, &"plot"), start)
	assert_eq(w.driver.session.state.vars.get("angels_dispersed", 0), 1)
	await get_tree().process_frame
	assert_true(Array(w.feed.texts()).any(func(m: String) -> bool: return m.contains("They scatter")), str(w.feed.texts()))
	assert_false(w._banner.visible)


func test_supply_lines_and_the_banner() -> void:
	var w := _room()
	var jeff: int = w.driver.session.state.commanders.ids()[0]
	w.contexts.select_commander(jeff)
	await get_tree().process_frame
	assert_not_null(w._selection.control_for("battleforce"), "who fights")
	assert_not_null(w._selection.control_for("summon"), "and the town's supply line")
	var town := w.driver.session.state.features.id_at(w.driver.session.state.feature_row(P(1, 4), w.driver.session.rules.feature_index("hex_frontier_town")))
	assert_eq(w.driver.session.set_supply_line(1, town, -1, jeff), "")
	w.driver.session.state.outcome = {"outcome": "won", "key": "", "text": "Done.", "turn": 1}
	w._refresh()
	assert_false(w._banner.visible, "hidden behind the results screen (sw-nlv4.15)")
	w.results.close()
	w._refresh()
	assert_true(w._banner.visible)
	assert_string_contains(w._banner_text.text, "Mission won")


func test_jeff_briefing_plays_after_the_first_turn() -> void:
	var w := _room()
	w.end_turn_requested.emit()
	await get_tree().process_frame
	assert_eq(w.current_dialogue(), "af_jeff_briefing")
	w._on_dialogue_picked(1)
	assert_eq(w.driver.session.state.dialogues["af_jeff_briefing"], "careful")
	w._on_dialogue_picked(-1)
	w._on_dialogue_picked(-1)
	assert_eq(w.current_dialogue(), "")
	assert_eq(w.driver.session.state.vars.get("briefed_careful", 0), 1)


## GDD 08 §8.6: a dialogue takes Space until it is answered; End turn waits
## and says why; the panel sits in the stage, under any window (sw-nlv4.10).
func test_a_dialogue_holds_the_turn_until_answered() -> void:
	var w := _room()
	w.end_turn_requested.emit()
	await get_tree().process_frame
	assert_eq(w.current_dialogue(), "af_jeff_briefing")
	var turn: int = w.driver.session.state.turn
	assert_true(w._dialogue_panel.has_choices(), "the briefing opens on a choice")
	assert_true(w._end_button.disabled)
	assert_string_contains(w._end_button.tooltip_text, "dialogue")
	w._on_end_turn_key()
	assert_eq(w.driver.session.state.turn, turn, "Space does not end the turn under a choice")
	assert_eq(w.current_dialogue(), "af_jeff_briefing", "nor does it pick for the player")
	w._on_dialogue_picked(1)
	var guard := 0
	while w.current_dialogue() != "" and guard < 6:
		guard += 1
		assert_false(w._dialogue_panel.has_choices())
		w._on_end_turn_key()  # Space goes on from a line
	assert_eq(w.current_dialogue(), "")
	assert_eq(w.driver.session.state.turn, turn, "going through the lines ends no turn")
	assert_false(w._end_button.disabled)
	var stage: Control = w.layout.regions["stage"]
	assert_true(stage.is_ancestor_of(w._dialogue_panel), "the dialogue sits over the map, not the side panel")
	assert_true(w._dialogue_panel.get_index() < w.ui.get_index() or not w._dialogue_panel.get_parent() == w.ui.get_parent(), "windows draw over the dialogue")
	assert_eq(w._dialogue_panel.z_index, 0)
