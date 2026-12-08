extends GutTest
## The planning forecast (sw-l1su.66): ArenaMatch.forecast runs the coming
## turn on a scratch copy with the same judged orders for both sides, so its
## paths, HP, shots and abilities are what the turn then plays, and the
## match itself is untouched.


func _match() -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(["glintwing", "sparkhound"]),
		PackedStringArray(["shellguard", "rimefang"]), 4)
	assert_true(m.start(), m.error)
	return m


func test_the_forecast_is_the_turn_that_plays() -> void:
	var m := _match()
	for t in 4:
		var plan := {"p1_1": {"type": ArenaMatch.ADVANCE}}
		var hash_before := m.run.state.state_hash_hex()
		var fc := m.forecast(plan)
		assert_false(fc.is_empty())
		assert_eq(m.run.state.state_hash_hex(), hash_before, "the match is untouched")
		assert_true(m.play_turn(plan), m.error)
		for k: String in fc["paths"]:
			var path: PackedVector2Array = fc["paths"][k]
			assert_eq(path.size(), 1 + 30 / ArenaMatch.SAMPLE_TICKS, "where it stands, then every few ticks")
			if m.creature(k)["on_field"]:
				assert_almost_eq(path[path.size() - 1].distance_to(m._pos(k)), 0.0, 0.01, "%s ends where forecast (turn %d)" % [k, t + 1])
			assert_eq(int(fc["hp"][k][1]), maxi(int(m.creature(k)["hp"]), 0), "%s HP as forecast" % k)
		if m.is_over():
			break


func test_the_forecast_carries_shots_and_leaves_no_notes() -> void:
	var m := _match()
	var shots := 0
	for t in 5:
		var notes_before := m.notes.duplicate()
		var readings_before := m.readings.duplicate(true)
		var fc := m.forecast({})
		assert_eq(m.notes, notes_before, "no notes from a forecast")
		assert_eq(m.readings.size(), readings_before.size(), "readings as they were")
		shots += (fc["shots"] as Array).size()
		for s: Dictionary in fc["shots"]:
			assert_true(String(s["from"]).begins_with("p"), "a shot names its shooter")
		m.play_turn({})
		if m.is_over():
			break
	assert_gt(shots, 0, "shots forecast")
