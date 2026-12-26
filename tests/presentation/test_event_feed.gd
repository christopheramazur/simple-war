extends GutTest
## The war room's event feed (sw-mv0m.4, before it the battle alerts of sw-9un):
## turns newest first, what matters at the head of its turn, repeats counted, and
## how long a line stays new.

var _old_path: String


func before_each() -> void:
	_old_path = GameSettings.path
	GameSettings.path = "user://test_alerts.cfg"
	GameSettings._loaded_from = ""


func after_each() -> void:
	DirAccess.remove_absolute(GameSettings.path)
	GameSettings.path = _old_path
	GameSettings._loaded_from = ""


## The rows of each turn shown: [[heading, [texts]]].
func _shown(f: EventFeed, battles: Array = []) -> Array:
	return (f.model(battles)["turns"] as Array).map(func(t: Dictionary) -> Array:
		return [t["heading"], (t["rows"] as Array).map(func(r: Dictionary) -> String: return r["text"])])


func test_turns_come_newest_first_and_what_matters_leads_its_turn() -> void:
	var f := EventFeed.new()
	f.tell(1, "a")
	f.tell(2, "b")
	f.tell(2, "A battle begins.", "start", 7, 40)
	f.tell(2, "c")
	f.tell(2, "Lost 2 squads.", "alert", 7, 40)
	assert_eq(_shown(f), [["Turn 2", ["⚔ A battle begins.", "⚠ Lost 2 squads.", "b", "c"]], ["Turn 1", ["a"]]])
	assert_eq(f.texts(), PackedStringArray(["a", "b", "A battle begins.", "c", "Lost 2 squads."]), "told in this order")


func test_a_line_told_again_that_turn_counts_up() -> void:
	var f := EventFeed.new()
	for i in 3:
		f.tell(4, "A village raised a squad.")
		f.tell(4, "other")
	f.tell(5, "A village raised a squad.")
	assert_eq(_shown(f), [["Turn 5", ["A village raised a squad."]], ["Turn 4", ["A village raised a squad.  ×3", "other  ×3"]]])


func test_a_counted_line_is_told_once_in_its_own_words() -> void:
	var f := EventFeed.new()
	var words := func(n: int) -> String: return "A mine has %d rifle squads ready." % n
	for i in 3:
		f.tell(6, "A mine has a rifle squad ready.", "", -1, 20, false, words)
	assert_eq(_shown(f), [["Turn 6", ["A mine has 3 rifle squads ready."]]], "one row, worded for the count, no ×3")
	assert_eq(f.entries[0]["n"], 3)
	f.tell(7, "A mine has a rifle squad ready.", "", -1, 20, false, words)
	assert_eq(_shown(f)[0][1], ["A mine has a rifle squad ready."], "one is told as it was")


func test_old_turns_make_way() -> void:
	var f := EventFeed.new()
	for t in 100:
		f.tell(t, "line %d" % t)
	assert_eq(f.entries.size(), EventFeed.KEEP)
	var turns := _shown(f)
	assert_eq(turns.size(), EventFeed.SHOWN)
	assert_eq(turns[0][0], "Turn 99")


func test_an_alert_in_an_unwatched_battle_waits_for_the_return() -> void:
	var f := EventFeed.new()
	f.tell(3, "Lost 2 squads.", "alert", 7, 10)
	f.tell(3, "A battle begins.", "start", 8, 11, true)
	f.tell(3, "You took the village.", "", -1, 12)
	assert_eq(f.new_count(), 1, "only what matters in a battle not looked at is new")
	f.seen(8)
	assert_eq(f.new_count(), 1, "looking at another battle changes nothing")
	f.seen(ViewContexts.OVERWORLD)
	assert_eq(f.new_count(), 1, "nor does the overworld")
	f.seen(7)
	assert_eq(f.new_count(), 0, "returning to the battle sees its alert")
	assert_eq(f.entries.size(), 3, "it stays listed")


func test_a_new_line_stands_out_by_more_than_colour() -> void:
	var f := EventFeed.new()
	f.tell(3, "Lost 2 squads.", "alert", 7, 10)
	f.tell(3, "A battle begins.", "start", 8, 11)
	var rows: Array = f.model([7])["turns"][0]["rows"]
	assert_eq(rows.map(func(r: Dictionary) -> String: return r["style"]), ["FeedBadButton", "FeedNewButton"])
	for r: Dictionary in rows:
		assert_true(r["text"][0] in ["⚠", "⚔"], "a symbol says what it is")
	assert_eq(rows.map(func(r: Dictionary) -> String: return r["tip"]), ["Go to this battle", "Show it on the map"], "the second battle is over")
	f.seen_until()
	assert_eq(f.model([])["turns"][0]["rows"].map(func(r: Dictionary) -> String: return r["style"]), ["FeedButton", "FeedButton"])


func test_a_line_about_no_place_leads_nowhere() -> void:
	var f := EventFeed.new()
	f.tell(1, "They scatter.")
	f.tell(1, "Lost.", "alert", 9)
	for r: Dictionary in f.model([])["turns"][0]["rows"]:
		assert_true(r["stays"])
		assert_false(r["goes"])
	assert_true(f.model([9])["turns"][0]["rows"][0]["goes"], "while its battle lasts, there")


func test_what_was_told_by_a_turn_grows_old() -> void:
	var f := EventFeed.new()
	f.tell(2, "Ended.", "end", 1, 5)
	f.tell(3, "Ended.", "end", 2, 6)
	f.seen_until(2)
	assert_eq(f.new_count(), 1)
	assert_true(f.model([], true)["unseen"], "a button marks all as seen, where new lines wait for that")
	assert_false(f.model([], false)["unseen"])
	f.seen_until()
	assert_eq(f.new_count(), 0)
	assert_false(f.model([], true)["unseen"])


func test_the_time_a_line_stays_new_is_the_players() -> void:
	assert_eq(float(GameSettings.value("alert_seconds")), 6.0)
	assert_eq(GameSettings.set_value("alert_seconds", 60.0), "")
	GameSettings._loaded_from = ""  # a fresh start reads the file again
	assert_eq(float(GameSettings.value("alert_seconds")), 60.0)
	assert_true(GameSettings.ALERT_SECONDS.max() >= 60.0, "at least 10x the default")


func test_a_new_line_grows_old_by_itself_in_the_war_room() -> void:
	GameSettings.set_value("alert_seconds", 0.1)
	var w: WarRoom = load("res://src/presentation/war_room/war_room.tscn").instantiate()
	w.record_match = false
	add_child_autofree(w)
	w._refresh()
	w.feed.clear()
	w.feed.tell(w.client.turns_resolved(), "Lost.", "alert", 99, 4)
	w._log_turn = -1  # as if the turn had just resolved
	w._refresh_log()
	assert_gt(w.feed.new_count(), 0)
	await wait_seconds(0.3)
	assert_eq(w.feed.new_count(), 0)
	# Until the player says it is seen, if that is the setting.
	GameSettings.set_value("alert_seconds", 0.0)
	w.feed.tell(w.client.turns_resolved(), "Lost again.", "alert", 99, 4)
	w._log_turn = -1
	w._refresh_log()
	await wait_seconds(0.3)
	assert_gt(w.feed.new_count(), 0)
	(w._events.control_for("events_seen") as Button).pressed.emit()
	assert_eq(w.feed.new_count(), 0)
	assert_null(w._events.control_for("events_seen"), "nothing left to mark")
