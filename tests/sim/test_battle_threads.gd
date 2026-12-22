extends GutTest
## Battles step on worker threads, one battle per task (sw-bwnd). Battles share
## nothing, so a game played with threads must give the serial game's hashes
## turn by turn. The headless games here meet battles (the outriders fight),
## so the threaded path runs in them.

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _session(seed_value: int, threaded: bool) -> OverworldSession:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", seed_value)
	s.parallel_battles = threaded
	return s


func _controllers() -> Dictionary:
	return {1: ExpandController.new(1), 2: ExpandController.new(2)}


func test_threaded_battles_match_the_serial_game() -> void:
	for seed_value in [7, 8, 9]:
		var serial := HeadlessOverworld.play(_session(seed_value, false), _controllers(), 8)
		var threaded := HeadlessOverworld.play(_session(seed_value, true), _controllers(), 8)
		assert_eq(serial.threaded_turns, 0, "seed %d: the serial game never threads" % seed_value)
		assert_eq(threaded.turn_hashes, serial.turn_hashes, "seed %d: every turn hash matches" % seed_value)
		assert_eq(threaded.kept_turns, serial.kept_turns, "seed %d: the same turns come from the forecast" % seed_value)


func test_threaded_game_runs_battle_turns_on_workers() -> void:
	var threaded := HeadlessOverworld.play(_session(7, true), _controllers(), 8)
	assert_gt(threaded.threaded_turns, 0, "the outriders' battle ran on a worker thread")
