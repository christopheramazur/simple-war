extends GutTest
## A Creature Arena match on a BattleSession (sw-l1su.95.4, SessionRun): the
## same lineups, seed and commands give the same battle as the workshop run,
## turn by turn, through the Game API any battle uses; the session saves and
## loads like any battle's.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]


func _match(on_session: bool, fmt: String = "format_2v2") -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	m.on_session = on_session
	m.autoplay = true
	m.playback = false
	assert_true(m.start(), m.error)
	return m


func _play(m: ArenaMatch, turns: int) -> void:
	for i in turns:
		if m.is_over():
			return
		assert_true(m.play_turn({}), m.error)


func test_the_session_plays_the_same_battle_as_the_workshop_run() -> void:
	for fmt: String in ["format_1v1", "format_2v2"]:
		var a := _match(false, fmt)
		var b := _match(true, fmt)
		assert_true(b.run is SessionRun)
		assert_eq(b.run.state.state_hash_hex(), a.run.state.state_hash_hex(), "%s: the same start" % fmt)
		_play(a, 12)
		_play(b, 12)
		assert_eq(b.run.turn_hashes, a.run.turn_hashes, "%s: the same battle, turn by turn" % fmt)
		assert_eq(b.commands, a.commands, "%s: the same commands" % fmt)


func test_the_session_logs_every_turn_and_saves() -> void:
	var m := _match(true, "format_1v1")
	_play(m, 3)
	var s: BattleSession = (m.run as SessionRun).session
	assert_eq(s.phase_name(), "PLANNING", "each turn ends back in Planning")
	var kinds := {}
	for i: Dictionary in s.input_log:
		kinds[i["kind"]] = true
	assert_true(kinds.has("orders") and kinds.has("ready"), "orders and readies go through the Game API: %s" % [kinds.keys()])
	var back := BattleSession.load_save(s.save(), ArenaMatch.loader().templates, ArenaMatch.loader().data_hash)
	assert_not_null(back, BattleSession.last_error)
	assert_eq(back.state.state_hash_hex(), s.state.state_hash_hex(), "the save loads where it was left")


## A match saves and loads (sw-l1su.95.5): loading plays its commands again,
## so the save is also its replay; the loaded match goes on as the saved one.
func test_a_match_saves_loads_and_goes_on_identically() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	m.profiles[ArenaMatch.AI] = "arena_handler_careful"
	assert_true(m.start(), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ADVANCE}}, {"slot": 2, "in": "p1_2"}), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	var path := "user://test_arena_saves/match.arena"
	assert_true(m.save_to(path), ArenaMatch.last_error)
	var back := ArenaMatch.load_from(path)
	assert_not_null(back, ArenaMatch.last_error)
	assert_eq(back.turn, 2)
	assert_eq(back.profiles[ArenaMatch.AI], "arena_handler_careful")
	assert_eq(back.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "the save replays to the same battle")
	assert_gt(back.run.frame_turn.size(), 1, "with the frames of the turns played")
	for x: ArenaMatch in [m, back]:
		assert_true(x.play_turn({"p1_1": {"type": ArenaMatch.AUTO}}), x.error)
	assert_eq(back.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "and goes on as the saved one would have")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())
	var bad := m.save_data()
	bad["data_hash"] = "other"
	assert_null(ArenaMatch.from_save(bad), "other content is refused")
	assert_ne(ArenaMatch.last_error, "")
