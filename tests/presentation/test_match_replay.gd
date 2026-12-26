extends GutTest
## Match replays (sw-ll4.22): a recorded match is played back turn by turn
## from its match log, reproduces every turn's hash, takes no orders, and
## can be watched from either side in the war room.


## Plays a short skirmish with the match log on. Returns [log folder, the
## played session].
func _record(turns: int = 3, map_id: String = "skirmish_mirror", seed_value: int = 5) -> Array:
	var w := MainMenu.skirmish_room("profile_utility", map_id, seed_value)
	add_child_autofree(w)
	assert_not_null(w.match_log)
	var cid := -1
	for c: Dictionary in w.driver.session.observe(1)["commanders"]:
		if c["player"] == 1:
			cid = c["id"]
	w.contexts.select_commander(cid)
	var reach: Dictionary = w.driver.session.reach(1, cid)["reach"]
	assert_eq(w.route_to(reach.keys()[reach.size() - 1]), "")
	for i in turns:
		w.end_turn_requested.emit()
	return [w.match_log.dir, w.driver.session]


func test_a_recording_replays_turn_by_turn_with_the_same_hashes() -> void:
	var made := _record()
	var played: OverworldSession = made[1]
	var r := MatchReplay.open(made[0])
	assert_not_null(r, MatchReplay.last_error)
	assert_eq(r.turns(), 3)
	assert_eq([r.info["map"], int(r.info["seed"]), r.info["opponent"]], ["skirmish_mirror", 5, "profile_utility"])
	assert_eq(r.session.turns_resolved(), 0, "it starts at turn 1")
	assert_false(r.at_end())
	# It takes no orders, readies or time from outside.
	var cid: int = r.session.state.commanders.ids()[0]
	assert_eq(r.session.set_route(1, cid, PackedInt64Array()), "this is a replay: it takes no orders")
	r.session.ready(1)
	r.session.ready(2)
	assert_eq(r.session.turns_resolved(), 0)
	for i in 3:
		assert_true(r.step())
		assert_eq(r.session.turns_resolved(), i + 1)
		assert_eq(r.session.turn_hashes[i], played.turn_hashes[i], "turn %d is the turn that was played" % (i + 1))
	assert_eq(r.diverged_turn, -1)
	assert_true(r.at_end())
	assert_false(r.step(), "nothing after the last recorded turn")
	assert_true(r.session.locked)
	# The list has it, newest first.
	var found := MatchReplay.list()
	assert_eq(found[0]["dir"], made[0])
	assert_eq([found[0]["map"], found[0]["seed"]], ["skirmish_mirror", 5])
	assert_null(MatchReplay.open("user://no_such_match"))
	assert_string_contains(MatchReplay.last_error, "no recording")


# sw-q7vl: two recordings started in the same second must list newest first,
# even when the newer one sorts lower by map name (mirror < seeded).
func test_recordings_started_in_one_second_list_newest_first() -> void:
	var first := _record(1, "skirmish_seeded", 3)
	var second := _record(1)
	var found := MatchReplay.list()
	assert_true(found.size() >= 2)
	assert_eq(found[0]["dir"], second[0], "the later recording is first")
	assert_eq(found[1]["dir"], first[0])


func test_the_war_room_watches_a_replay_from_either_side() -> void:
	var made := _record()
	var w := MainMenu.replay_room(made[0])
	assert_not_null(w, MatchReplay.last_error)
	add_child_autofree(w)
	assert_null(w.match_log, "a replay is not recorded again")
	assert_eq(w._end_button.text, "Next turn (Space)")
	assert_string_contains(w.hints(), "Replay, watching as player 1 (turn 1 of 3)")
	w.end_turn_requested.emit()
	assert_eq(w.driver.session.turns_resolved(), 1)
	assert_eq(w.driver.stats["turns"], 1, "the tallies follow the replay")
	# Orders are refused, and it can't be saved as a game.
	var cid := -1
	for c: Dictionary in w.driver.session.observe(1)["commanders"]:
		if c["player"] == 1:
			cid = c["id"]
	w.contexts.select_commander(cid)
	var reach: Dictionary = w.driver.session.reach(1, cid)["reach"]
	assert_eq(w.route_to(reach.keys()[0]), "this is a replay: it takes no orders")
	assert_eq(w.save_game(), "")
	# The other side: its own fog and commanders.
	var camera := w.contexts.camera_plot
	w.view_next_player()
	assert_eq(w.player, 2)
	assert_string_contains(w.hints(), "watching as player 2")
	assert_eq(w.contexts.camera_plot, camera, "the camera stays where it was")
	# Playing all runs to the end of the recording and stops.
	w.auto_play = true
	w.end_turn_requested.emit()
	w.end_turn_requested.emit()
	assert_eq(w.driver.session.turns_resolved(), 3)
	w.end_turn_requested.emit()
	assert_eq(w.driver.session.turns_resolved(), 3)
	assert_false(w.auto_play)
	assert_string_contains(w.hints(), "the recording has ended")


func test_a_replay_jumps_to_a_turn_steps_back_and_sees_everything() -> void:
	var made := _record()
	var played: OverworldSession = made[1]
	var r := MatchReplay.open(made[0])
	assert_false(r.seek(2), "going forward keeps the session")
	assert_eq(r.session.turns_resolved(), 2)
	var old := r.session
	assert_true(r.seek(1), "going back starts a fresh session")
	assert_ne(r.session, old)
	assert_eq(r.session.turns_resolved(), 1)
	assert_eq(r.session.turn_hashes[0], played.turn_hashes[0])
	r.seek(99)
	assert_true(r.at_end())
	assert_eq(r.session.turn_hashes[2], played.turn_hashes[2], "the same state again")
	assert_eq(r.diverged_turn, -1)
	# Omniscient sees the whole map and every commander.
	var all := r.session.observe(Perspective.omniscient())
	var fog := r.session.observe(1)
	assert_eq(all["plots"].size(), r.session.rules.plot_count())
	assert_true(all["commanders"].size() >= fog["commanders"].size())
	assert_eq(all["commanders"].size(), r.session.state.commanders.count())


func test_the_war_room_replay_goes_back_and_drops_the_fog() -> void:
	var made := _record()
	var w := MainMenu.replay_room(made[0])
	add_child_autofree(w)
	w.go_to_turn(3)
	assert_eq(w.driver.session.turns_resolved(), 2)
	w.step_back()
	assert_eq(w.driver.session.turns_resolved(), 1)
	assert_eq(w.driver.session, w.replay.session)
	assert_eq(w.driver.session, w.driver.session)
	w.view_as(Perspective.omniscient())
	assert_eq(w.player, Perspective.NO_PLAYER)
	assert_string_contains(w.hints(), "with no fog")
	assert_eq(w.client.observe()["commanders"].size(), w.driver.session.state.commanders.count())
	w.end_turn_requested.emit()
	assert_eq(w.driver.session.turns_resolved(), 2)
	w.go_to_turn(2)
	assert_true(w.client.view.is_omniscient(), "going back keeps the view")
	w.view_as(1)
	assert_eq(w.player, 1)
	w.go_to_turn(1)
	assert_eq(w.driver.session.turns_resolved(), 0)


func test_the_main_menu_lists_replays() -> void:
	var made := _record(1)
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	assert_not_null(m.find_child("Replays", true, false))
	var over := m.open_replays()
	var first := MenuList.item_of(over.find_child("List", true, false).get_child(0))
	assert_string_contains(first.text, "vs Balanced")
	assert_string_contains(first.tooltip_text, "seed 5", "the seed is on hover, not at rest")
	assert_true(String(made[0]).begins_with(MatchLog.root_dir()))


# --- the perspective picker (sw-45su.8) --------------------------------------

func _picker(w: WarRoom) -> PerspectivePicker:
	return w.find_child("PerspectivePicker", true, false)


func test_the_picker_offers_every_player_all_players_and_omniscient() -> void:
	var made := _record(1)
	var w := MainMenu.replay_room(made[0])
	add_child_autofree(w)
	var p := _picker(w)
	assert_not_null(p)
	var texts := []
	for i in p.item_count:
		texts.append(p.get_item_text(i))
	assert_eq(texts, ["Player 1 (you)", "Player 2 (Balanced)", "All players", "Omniscient"])
	assert_eq(p.selected, 0)
	# V goes round the list; the picker and the status line say whose view it is.
	for want: String in ["as player 2", "what all players saw", "with no fog", "as player 1"]:
		w.view_next_player()
		assert_string_contains(w.hints(), "watching " + want)
		assert_true(p.views[p.selected].equals(w.client.view))
	p.item_selected.emit(2)
	assert_true(w.client.view.is_all_players(), "choosing in the list changes the view")


func test_a_running_match_has_no_picker_and_refuses_other_views() -> void:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 5)
	w.record_match = false
	add_child_autofree(w)
	assert_null(_picker(w))
	w.view_as(Perspective.omniscient())
	assert_eq(w.player, 1, "only the player's own view")
	w.view_as(2)
	assert_eq(w.player, 1)


func test_changing_the_view_during_playback_keeps_the_moment() -> void:
	var made := _record()
	var w := MainMenu.replay_room(made[0])
	add_child_autofree(w)
	w.turn_seconds = 5.0
	w.use_settings = false
	w.end_turn_requested.emit()
	assert_true(w.playing())
	w.set_process(false)
	w.playback.t = 0.4
	var moment := w.playback.points()
	var camera := w.contexts.camera_plot
	var turns := w.driver.session.turns_resolved()
	for v: Perspective in [Perspective.of_player(2), Perspective.all_players(), Perspective.omniscient(), Perspective.of_player(1)]:
		w.view_as(v)
		assert_true(w.playing(), v.key())
		assert_almost_eq(w.playback.points(), moment, 0.01, "the same moment")
		assert_eq(w.contexts.camera_plot, camera, "the same camera")
		assert_eq(w.driver.session.turns_resolved(), turns)
		assert_eq(w.playback.obs()["perspective"], v.key(), "projected again for the new view")
		w._show_play()
		assert_string_contains(w._phase_text.text, PerspectivePicker.phrase(v))
		assert_true(w.feed.entries.is_empty(), "the turn's events wait for its end")
	# Once it has played out, the feed is told for the view shown: nobody is "you".
	w.view_as(Perspective.omniscient())
	w.skip_playback()
	w._refresh()
	for line: String in w.feed.texts():
		assert_false(line.contains("You"), line)
