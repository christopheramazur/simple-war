extends GutTest
## The ambience of the places (sound.json "places", AmbienceMix, SoundDeck.place):
## the layers come and go at random, the overworld's wind falls away now and then
## while something else sounds, and no silence lasts longer than the data allows.
## Simulated minutes, a tick of 0.1 s; the targets are what the deck fades to.

const TICK := 0.1


func before_each() -> void:
	SoundDeck.flush()


func _places() -> Array[String]:
	var out: Array[String] = []
	for k: String in SoundTable.part("places"):
		if k != "_doc":
			out.append(k)
	return out


func _spec(place: String) -> Dictionary:
	return SoundTable.part("places")[place]


func _cues_of(place: String) -> Array[String]:
	var out: Array[String] = []
	for l: Dictionary in _spec(place)["layers"]:
		out.append(String(l["cue"]))
	return out


## The targets of each tick of `minutes`, from a mix driven by the RNG of `seed_value`.
func _run(place: String, minutes: float, seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var mix := AmbienceMix.new(place, _spec(place), rng)
	var ticks: Array = []
	for i in int(minutes * 60.0 / TICK):
		mix.step(TICK)
		ticks.append(mix.asked())
	return ticks


func test_the_places_name_cues_with_files_and_sane_ranges() -> void:
	assert_gt(_places().size(), 2, "menu, overworld and battle")
	for place in _places():
		var spec := _spec(place)
		var layers: Array = spec["layers"]
		assert_gt(layers.size(), 0, "%s has layers" % place)
		if layers.size() > 1:
			assert_lt(int(spec["max_at_once"]), layers.size(), "%s: never all at once" % place)
		for l: Dictionary in layers:
			var cue := String(l["cue"])
			assert_true(SoundTable.has(cue), "%s: '%s' is a cue" % [place, cue])
			assert_true(bool(SoundTable.cue(cue)["loop"]), "%s: '%s' loops" % [place, cue])
			var lev: Array = l["level"]
			assert_true(0.0 <= float(lev[0]) and float(lev[0]) <= float(lev[1]) and float(lev[1]) <= 1.0, "%s: %s level in 0..1" % [place, cue])
			var sounding: Array = l["sounding"]
			var resting: Array = l["resting"]
			assert_gt(float(sounding[0]), 0.0, "%s: %s sounds for a while" % [place, cue])
			assert_true(float(resting[0]) >= 0.0 and float(resting[1]) >= float(resting[0]), "%s: %s rests" % [place, cue])


func test_the_overworld_wind_falls_away_now_and_then_while_another_layer_sounds() -> void:
	var ticks := _run("overworld", 10.0, 11)
	var away := 0
	var away_with_other := 0
	var wind := 0
	for asked: Dictionary in ticks:
		if asked.has("air_map"):
			wind += 1
		else:
			away += 1
			if not asked.is_empty():
				away_with_other += 1
	assert_gt(wind, 0, "the wind sounds")
	assert_gt(float(away) / ticks.size(), 0.1, "the wind is away for over a tenth of ten minutes")
	assert_gt(away_with_other, 0, "and something else is heard while it is away")
	# Near silence: the wind's target is off, not a faint tail of it.
	var near_silent := 0
	for asked: Dictionary in ticks:
		if not asked.has("air_map") and not asked.is_empty():
			near_silent += 1
	assert_gt(near_silent, ticks.size() / 20, "for a good while the others sound alone")


func test_something_else_takes_over_across_the_overworld_over_ten_minutes() -> void:
	var heard := {}
	for asked: Dictionary in _run("overworld", 10.0, 12):
		for id: String in asked:
			heard[id] = true
	assert_gt(heard.size(), 3, "more than the wind is heard: %s" % str(heard.keys()))
	for id: String in heard:
		assert_true(_cues_of("overworld").has(id), "'%s' is a layer of the overworld" % id)


func test_silence_never_lasts_longer_than_the_data_allows() -> void:
	for place in _places():
		var quiet := float(_spec(place)["quiet"])
		var longest := 0
		for seed_value in [1, 2, 3]:
			var run := 0
			for asked: Dictionary in _run(place, 10.0, seed_value):
				run = 0 if not asked.is_empty() else run + 1
				longest = maxi(longest, run)
		assert_lte(float(longest) * TICK, quiet + 2.0 * TICK, "%s: the longest silence is about %.1f s" % [place, quiet])


func test_no_more_layers_sound_together_than_the_data_allows() -> void:
	for place in _places():
		var most := 0
		for asked: Dictionary in _run(place, 10.0, 5):
			most = maxi(most, asked.size())
		assert_lte(most, int(_spec(place)["max_at_once"]), "%s: at most %d at once" % [place, most])


func test_the_timing_comes_from_the_rng_it_is_given_not_the_global_one() -> void:
	seed(1)
	var first := _run("overworld", 3.0, 21)
	seed(2)
	var second := _run("overworld", 3.0, 21)
	assert_eq(first, second, "the global random numbers do not change the place")
	assert_ne(first, _run("overworld", 3.0, 22), "another seed hears another place")


func test_the_deck_holds_the_layers_of_the_place_asked_for_and_drops_it_when_nobody_asks() -> void:
	var deck := SoundDeck._on
	assert_not_null(deck, "the autoload is there")
	UiMotion.still = false
	var heard := {}
	for i in 900:
		SoundDeck.place("overworld")
		deck._process(TICK)
		for id: String in deck._loops:
			heard[id] = true
	assert_not_null(deck._mix, "the place has its layers while it is asked for")
	assert_gt(heard.size(), 1, "other loops take over from the wind: %s" % str(heard.keys()))
	for id: String in heard:
		assert_true(_cues_of("overworld").has(id), "'%s' is a layer of the overworld" % id)
	deck._process(TICK)
	assert_null(deck._mix, "nobody asks for a place any more: its layers are dropped")
	for id: String in deck._loops.keys():
		deck._loops[id]["player"].queue_free()
	deck._loops.clear()
	UiMotion.still = true
