extends GutTest
## The planning forecast (sw-l1su.66): ArenaForecast.of runs the coming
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
		var fc := ArenaForecast.of(m, plan, {}, {}, true)
		assert_false(fc.is_empty())
		assert_eq(m.run.state.state_hash_hex(), hash_before, "the match is untouched")
		assert_true(m.play_turn(plan), m.error)
		for k: String in fc["paths"]:
			var path: PackedVector2Array = fc["paths"][k]
			assert_eq(path.size(), 1 + 30 / ArenaForecast.SAMPLE_TICKS, "where it stands, then every few ticks")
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
		var fc := ArenaForecast.of(m, {})
		assert_eq(m.notes, notes_before, "no notes from a forecast")
		assert_eq(m.readings.size(), readings_before.size(), "readings as they were")
		shots += (fc["shots"] as Array).size()
		for s: Dictionary in fc["shots"]:
			assert_true(String(s["from"]).begins_with("p"), "a shot names its shooter")
		m.play_turn({})
		if m.is_over():
			break
	assert_gt(shots, 0, "shots forecast")


## Fog of intent (sw-l1su.82): by default the opponent's ghosts are a guess
## built from the field (each fights freely, no ability, no switch), never
## its handler's real plan; own creatures keep their exact judged orders.
func test_the_opponents_plan_is_a_prediction_not_its_real_orders() -> void:
	var m := _match()
	var plan := {"p1_0": {"type": ArenaMatch.ADVANCE}}
	var fog := ArenaForecast.of(m, plan)
	var real := ArenaForecast.of(m, plan, {}, {}, true)
	assert_eq((fog["predicted"] as Array).size(), 2, "both opponent creatures on the field are guessed")
	assert_true((real["predicted"] as Array).is_empty(), "an exact forecast guesses nothing")
	var guess := ArenaForecast.predicted(m, ArenaMatch.AI)
	var theirs := []
	var mine_fog := []
	var mine_real := []
	for e: Dictionary in fog["entries"]:
		if e.has("handler"):
			assert_ne(int(e["handler"]), ArenaMatch.AI, "no opponent switch is forecast")
		elif String(e["squad"]).begins_with("p2_"):
			theirs.append(e)
			assert_false(e.has("abilities") or e.has("ability"), "no opponent ability call is forecast")
		else:
			mine_fog.append(e)
	for e: Dictionary in real["entries"]:
		if not e.has("handler") and String(e["squad"]).begins_with("p1_"):
			mine_real.append(e)
	assert_eq(theirs, guess, "the opponent's entries are the prediction")
	assert_eq(mine_fog, mine_real, "own orders are as exact as ever")


## Matchup chips read the element chart (sw-l1su.39): Ember doubles on Bloom,
## Bloom is halved on Ember.
func test_matchup_reads_the_element_chart() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cindermole"]), PackedStringArray(["mossbound"]), 4)
	assert_true(m.start(), m.error)
	assert_eq(m.matchup("p1_0", "p2_0"), 2000, "Ember on Bloom")
	assert_eq(m.matchup("p2_0", "p1_0"), 500, "Bloom on Ember")


func test_the_prediction_reads_nothing_of_the_opponents_handler() -> void:
	var m := _match()
	var before := ArenaForecast.predicted(m, ArenaMatch.AI)
	# The opponent's handler state (its judgement readings and insistence)
	# changes nothing in the guess.
	m.readings["p2_0"] = {"entry": {"squad": "p2_0", "type": "hold"}}
	m.insistence["p2_0"] = 5
	assert_eq(ArenaForecast.predicted(m, ArenaMatch.AI), before)



## sw-l1su.112: the forecast's HP after the turn is rounded as creature()
## shows it (whole HP rounded up over the creature's units), so a
## multi-unit creature is not a point off; and the turn played is the one
## forecast (a fork of the session, sw-4upn.6). This match was a point off
## on three creatures with per-unit rounding.
func test_the_forecast_hp_reads_as_the_played_turn_shows_it() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(["dawnmane", "blazerunner", "duskvolley"]),
		PackedStringArray(["torrentail", "snapshade", "eddyfin"]), 5)
	m.playback = false
	assert_true(m.start(), m.error)
	for t in 6:
		var fc := ArenaForecast.of(m, {}, {}, {}, true)
		assert_false(fc.is_empty())
		assert_true(m.play_turn({}), m.error)
		assert_eq(str(m.commands[str(m.turn)]), str(fc["entries"]), "the entries forecast are the ones played (turn %d)" % m.turn)
		for k: String in fc["hp"]:
			assert_eq(int(fc["hp"][k][1]), maxi(int(m.creature(k)["hp"]), 0), "%s HP as forecast (turn %d)" % [k, m.turn])
		if m.is_over():
			break
