extends GutTest
## Turn length is a match option (sw-iqz6.11): the format lists the lengths
## (Short 2 s, Normal 3 s, Long 5 s); the match keeps one from start to
## end, saves it, and a load or a replay plays the same battle. Normal is the
## battle as it was before the option.

const OWN := ["gloamshell", "lurebloom", "cragbulk"]
const FOE := ["breezeling", "stormquill", "flickerfrost"]
const PATH := "user://test_arena_saves/turn_length.arena"
## 4 Normal turns (seed 5, autoplay). Repinned by sw-ln92.1 for 20 ticks per
## second; the hashes from before the option existed still held at 10.
const BEFORE := {
	"format_1v1": "64e3ccde378461e9388d26b8b0203fe928a2499d47df6014977d0a38caac3c97",
	"format_2v2": "613d1b169986806d2bd0822d4114f530d7725e7b9d144a0ffc6d63a637c61832",
}


func _match(fmt: String, seconds: float) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(OWN), PackedStringArray(FOE), 5)
	m.autoplay = true
	m.playback = false
	if seconds > 0.0:
		assert_true(m.set_turn_s(seconds), "%s s is one of the format's lengths" % seconds)
	m.start()
	return m


func _hash(m: ArenaMatch) -> String:
	return m.run.state.state_hash_hex()


func test_format_lists_the_lengths() -> void:
	var secs: Array = []
	for l: Dictionary in ArenaMatch.turn_lengths("format_2v2"):
		secs.append(l["turn_s"])
	assert_eq(secs, [2.0, 3.0, 5.0])
	assert_eq(ArenaMatch.default_turn_s("format_2v2"), 3.0)


func test_default_is_the_battle_as_before() -> void:
	for fmt: String in BEFORE:
		var m := _match(fmt, 0)
		assert_eq(m.turn_s, 3.0)
		for i in 4:
			m.play_turn({})
		assert_eq(m.run.state.tick, 12 * m.run.rules.tps)
		assert_eq(_hash(m), BEFORE[fmt], "%s at Normal hashes as before" % fmt)


func test_each_length_plays_saves_loads_and_replays() -> void:
	for secs: float in [2.0, 3.0, 5.0]:
		var m := _match("format_2v2", secs)
		var t := int(secs) * m.run.rules.tps
		assert_eq(m.run.rules.ticks_per_turn, t, "the rules carry the length")
		for i in 3:
			m.play_turn({})
		assert_eq(m.run.state.tick, 3 * t, "three turns of %d ticks" % t)
		var h := _hash(m)
		assert_true(ArenaSave.write(m, PATH), "saved")
		var replayed := ArenaSave.read(PATH)
		assert_not_null(replayed, "loaded")
		assert_eq(replayed.turn_s, secs)
		assert_eq(_hash(replayed), h, "the replay of %d-tick turns matches" % t)
		var restored := ArenaSave.restore(ArenaSave.data(m), false)
		assert_eq(restored.turn_s, secs)
		assert_eq(_hash(restored), h, "the restore of %d-tick turns matches" % t)
		# A restore without playback goes on the same as the match (sw-yvwn: the
		# battle's modifier caches were not saved, so a turn or two later an
		# ability's cooldown differed); so does the replay.
		for i in 3:
			m.play_turn({})
			replayed.play_turn({})
			restored.play_turn({})
			assert_eq(m.run.state.tick, (4 + i) * t)
			assert_eq(_hash(restored), _hash(m), "the restore goes on the same, turn %d" % (i + 1))
			assert_eq(_hash(replayed), _hash(m), "the replay goes on the same, turn %d" % (i + 1))


## Saves from before 20 ticks per second (sw-ln92.1) are refused, and say why.
func test_an_old_save_is_refused_clearly() -> void:
	var m := _match("format_1v1", 0.0)
	m.play_turn({})
	var d := ArenaSave.data(m)
	d["version"] = 2
	assert_null(ArenaSave.restore(d, false))
	assert_string_contains(ArenaSave.last_error, "older version")


func test_length_is_fixed() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(OWN), PackedStringArray(FOE), 5)
	assert_false(m.set_turn_s(2.5), "2.5 s is not a listed length")
	assert_eq(m.turn_s, 3.0)
	assert_true(m.set_turn_s(5.0))
	m.autoplay = true
	m.start()
	assert_false(m.set_turn_s(2.0), "no change once the match runs")
	assert_eq(m.turn_s, 5.0)
	assert_eq(m.run.rules.ticks_per_turn, 5 * m.run.rules.tps)


func test_forecast_covers_the_whole_turn() -> void:
	for t: float in [2.0, 3.0, 5.0]:
		var m := _match("format_1v1", t)
		var f := ArenaForecast.of(m, {}, {}, {}, true)
		var longest := 0
		for k: String in f["paths"]:
			longest = maxi(longest, (f["paths"][k] as PackedVector2Array).size())
		var want := 1 + int(t * 10.0) / ArenaForecast.SAMPLE_BEATS
		assert_between(longest, want - 1, want + 1, "a %s s forecast samples the whole turn" % t)


func test_recruit_screen_starts_the_chosen_length() -> void:
	var a: CreatureArena = load("res://src/presentation/arena/creature_arena.tscn").instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format("format_1v1")
	for id: String in OWN:
		a.recruit(id)
	assert_true(a.set_turn_length(5.0))
	assert_false(a.set_turn_length(2.5), "not a listed length")
	assert_true(a.start_battle(), "the battle starts")
	assert_eq(a.arena.turn_s, 5.0)


## sw-yvwn: a match restored without playback (seed 5, autoplay) goes on the
## same as the match for three more turns, in both formats.
func test_restore_without_playback_goes_on_the_same() -> void:
	for fmt: String in ["format_1v1", "format_2v2"]:
		var m := _match(fmt, 0)
		for i in 4:
			m.play_turn({})
		var restored := ArenaSave.restore(ArenaSave.data(m), false)
		assert_not_null(restored, "%s restores: %s" % [fmt, ArenaSave.last_error])
		assert_eq(_hash(restored), _hash(m), "%s restores to the same state" % fmt)
		for i in 3:
			m.play_turn({})
			restored.play_turn({})
			assert_eq(_hash(restored), _hash(m), "%s goes on the same, turn %d" % [fmt, i + 1])
