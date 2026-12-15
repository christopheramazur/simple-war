extends GutTest
## The battle screen out of the war room (sw-4upn.9): run standalone (F6) it
## plays one BattleSession through a SessionSeat, with no overworld; its
## planning controller sends the drafts as orders and End turn runs the
## battle to the next Planning. GameClientSeat maps arriving squads' display
## IDs back for submit_arrival.

const SCREEN := "res://src/presentation/battle/battle_screen.tscn"


func _screen() -> BattleScreen:
	var b: BattleScreen = (load(SCREEN) as PackedScene).instantiate()
	add_child_autofree(b)
	b.planning.threaded_forecasts = false
	await get_tree().process_frame
	return b


func test_standalone_plays_a_lone_battle_session() -> void:
	var b := await _screen()
	assert_true(b.seat is SessionSeat, "no overworld: a seat on one BattleSession")
	assert_not_null(b.view, "its own battlefield view")
	assert_eq(b.focus(), 0)
	assert_true(b.seat.has_battle(0))
	assert_true(b.seat.is_planning())
	assert_true(b.find_child("EndTurn", true, false) is Button)


func test_planning_sends_orders_to_the_session() -> void:
	var b := await _screen()
	var pl := b.planning.planner(0)
	assert_false(pl.own_squads().is_empty())
	var notes: Array = []
	b.noted.connect(func(t: String) -> void: notes.append(t))
	pl.select(pl.own_squads())
	pl.order("hold")
	assert_false(pl.orders().is_empty(), "drafts made")
	assert_true(b.planning.forecasts.has(0), "and forecast")
	assert_true(notes.any(func(t: String) -> bool: return t.begins_with("Battle 1 orders:") and not t.contains("refused")),
		"submitted to the session without refusal: %s" % [notes])
	b.refresh_panels()
	assert_gt(b.orders_box.get_child_count(), 1, "the orders panel lists the selection's orders")


func test_end_turn_runs_the_battle_to_the_next_planning() -> void:
	var b := await _screen()
	var before := b.seat.turns_resolved()
	b.end_turn()
	var s := (b.seat as SessionSeat).session
	assert_true(s.is_over() or b.seat.turns_resolved() > before or b.seat.is_reaction(),
		"the turn ran (or waits for the player's reactions)")


func test_orders_are_refused_while_a_turn_plays_out() -> void:
	var b := await _screen()
	b.playing = func() -> bool: return true
	var hud: Array = []
	b.hud_noted.connect(func(t: String) -> void: hud.append(t))
	b.planning.on_command(&"hold", 0)
	assert_eq(hud, [BattleScreen.ORDERS_LOCKED_NOTE])
	assert_true(b.refused_in_playback())


func test_arrival_display_ids_map_back() -> void:
	var shown := [{"squad": GameClientSeat.ARRIVAL_BASE + 7, "x": 1, "y": 2, "facing": 0}]
	var out := GameClientSeat.arrival_placements(shown)
	assert_eq(int(out[0]["squad"]), 7)
	assert_eq(int(shown[0]["squad"]), GameClientSeat.ARRIVAL_BASE + 7, "the planner's copy is unchanged")
	assert_eq(WarRoom.ARRIVAL_BASE, GameClientSeat.ARRIVAL_BASE)
