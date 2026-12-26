extends GutTest
## Creature Arena playback speed (sw-iqz6.10): a turn plays at 10 ticks a second,
## so a 30-tick turn takes 3 s at 1x; the arena_speed setting (Options, Gameplay)
## scales it, applies during a turn, and changes nothing in the match.

const SCENE := "res://src/presentation/arena/creature_arena.tscn"
const SETTINGS := "user://test_settings_arena_playback.cfg"
const FRAME := 1.0 / 60.0


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""
	GameSettings.set_value("arena_speed", 1.0)


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	GameSettings._loaded_from = ""


func _arena() -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	return a


## One battle turn fought (not yet played out): cindermole against tidewisp.
func _fight_one(a: CreatureArena) -> void:
	a.set_format("format_1v1")
	a.recruit("cindermole")
	a.recruit("tidewisp")
	assert_true(a.start_battle())
	assert_true(a.fight_turn())
	assert_true(a.playing)


## Plays the turn out at 60 frames a second; returns the frames it took.
func _play_out(a: CreatureArena) -> int:
	var frames := 0
	while a.playing and frames < 100000:
		a._process(FRAME)
		frames += 1
	return frames


## A turn plays in 3 s at 1x, whatever its tick count (the pre-turn frame
## included): 180 frames at 60 a second, within one frame.
func test_a_turn_plays_in_three_seconds_by_default() -> void:
	var a := _arena()
	_fight_one(a)
	var frames := _play_out(a)
	assert_almost_eq(float(frames), 180.0, 1.0, "3 s at 60 frames a second, within a frame")


func test_the_arena_speed_scales_the_playback() -> void:
	for speed in [0.25, 0.5, 2.0]:
		GameSettings.set_value("arena_speed", speed)
		var a := _arena()
		_fight_one(a)
		var frames := _play_out(a)
		assert_almost_eq(float(frames), 180.0 / speed, 1.0, "at %sx" % speed)


func test_the_match_is_the_same_at_every_speed() -> void:
	var hashes: Array[String] = []
	for speed in [0.25, 1.0, 2.0]:
		GameSettings.set_value("arena_speed", speed)
		var a := _arena()
		_fight_one(a)
		_play_out(a)
		hashes.append(a.arena.run.state.state_hash_hex())
	assert_eq(hashes[1], hashes[0], "0.25x and 1x give the same match")
	assert_eq(hashes[2], hashes[0], "2x gives the same match")


func test_a_speed_change_applies_during_a_turn() -> void:
	var a := _arena()
	_fight_one(a)
	GameSettings.set_value("arena_speed", 0.5)
	for i in 10:
		a._process(FRAME)
	assert_eq(a.battle.view.clock_rate, 0.5, "the view's clock follows the playback")
	GameSettings.set_value("arena_speed", 2.0)
	a._process(FRAME)
	assert_eq(a.battle.view.clock_rate, 2.0, "a new speed is used at once")
	assert_true(a.playing)
	a.finish_playback()
	a._process(FRAME)
	assert_eq(a.battle.view.clock_rate, 1.0, "idle, the clock runs at 1x")


func test_space_still_skips_to_the_end_at_any_speed() -> void:
	GameSettings.set_value("arena_speed", 0.25)
	var a := _arena()
	_fight_one(a)
	a.finish_playback()
	assert_false(a.playing)
	assert_eq(a.play_pos, float(a.arena.run.frame_turn.size() - 1))
