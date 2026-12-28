extends GutTest
## Turn length is a match option (sw-iqz6.11): the format lists the lengths
## (Short 20, Normal 30, Long 50 ticks); the match keeps one from start to
## end, saves it, and a load or a replay plays the same battle. Normal is the
## battle as it was before the option.

const OWN := ["gloamshell", "lurebloom", "cragbulk"]
const FOE := ["breezeling", "stormquill", "flickerfrost"]
const PATH := "user://test_arena_saves/turn_length.arena"
## 4 turns at 30 ticks before the option existed (seed 5, autoplay).
const BEFORE := {
	"format_1v1": "450129601294f060d10620f0f10263a23f8c52cec14f7e11ccef477d3ca408b9",
	"format_2v2": "72c489d45badabf69f317da7082472ac7553564b69118916de376e8381c58f8b",
}


func _match(fmt: String, ticks: int) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(OWN), PackedStringArray(FOE), 5)
	m.autoplay = true
	m.playback = false
	if ticks > 0:
		assert_true(m.set_ticks_per_turn(ticks), "%d is one of the format's lengths" % ticks)
	m.start()
	return m


func _hash(m: ArenaMatch) -> String:
	return m.run.state.state_hash_hex()


func test_format_lists_the_lengths() -> void:
	var ticks: Array = []
	for l: Dictionary in ArenaMatch.turn_lengths("format_2v2"):
		ticks.append(int(l["ticks"]))
	assert_eq(ticks, [20, 30, 50])
	assert_eq(ArenaMatch.default_ticks("format_2v2"), 30)


func test_default_is_the_battle_as_before() -> void:
	for fmt: String in BEFORE:
		var m := _match(fmt, 0)
		assert_eq(m.ticks_per_turn, 30)
		for i in 4:
			m.play_turn({})
		assert_eq(m.run.state.tick, 120)
		assert_eq(_hash(m), BEFORE[fmt], "%s at Normal hashes as before" % fmt)


func test_each_length_plays_saves_loads_and_replays() -> void:
	for t: int in [20, 30, 50]:
		var m := _match("format_2v2", t)
		assert_eq(m.run.rules.ticks_per_turn, t, "the rules carry the length")
		for i in 3:
			m.play_turn({})
		assert_eq(m.run.state.tick, 3 * t, "three turns of %d ticks" % t)
		var h := _hash(m)
		assert_true(ArenaSave.write(m, PATH), "saved")
		var replayed := ArenaSave.read(PATH)
		assert_not_null(replayed, "loaded")
		assert_eq(replayed.ticks_per_turn, t)
		assert_eq(_hash(replayed), h, "the replay of %d-tick turns matches" % t)
		var restored := ArenaSave.restore(ArenaSave.data(m), false)
		assert_eq(restored.ticks_per_turn, t)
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


func test_old_save_loads_as_normal() -> void:
	var m := _match("format_1v1", 0)
	m.play_turn({})
	var d := ArenaSave.data(m)
	d.erase("ticks_per_turn")
	var old := ArenaSave.restore(d, false)
	assert_eq(old.ticks_per_turn, 30)
	assert_eq(_hash(old), _hash(m))


func test_length_is_fixed() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(OWN), PackedStringArray(FOE), 5)
	assert_false(m.set_ticks_per_turn(25), "25 is not a listed length")
	assert_eq(m.ticks_per_turn, 30)
	assert_true(m.set_ticks_per_turn(50))
	m.autoplay = true
	m.start()
	assert_false(m.set_ticks_per_turn(20), "no change once the match runs")
	assert_eq(m.ticks_per_turn, 50)
	assert_eq(m.run.rules.ticks_per_turn, 50)


func test_forecast_covers_the_whole_turn() -> void:
	for t: int in [20, 30, 50]:
		var m := _match("format_1v1", t)
		var f := ArenaForecast.of(m, {}, {}, {}, true)
		var longest := 0
		for k: String in f["paths"]:
			longest = maxi(longest, (f["paths"][k] as PackedVector2Array).size())
		var want := 1 + t / ArenaForecast.SAMPLE_TICKS
		assert_between(longest, want - 1, want + 1, "a %d-tick forecast samples the whole turn" % t)


func test_recruit_screen_starts_the_chosen_length() -> void:
	var a: CreatureArena = load("res://src/presentation/arena/creature_arena.tscn").instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format("format_1v1")
	for id: String in OWN:
		a.recruit(id)
	assert_true(a.set_turn_length(50))
	assert_false(a.set_turn_length(25), "not a listed length")
	assert_true(a.start_battle(), "the battle starts")
	assert_eq(a.arena.ticks_per_turn, 50)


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
