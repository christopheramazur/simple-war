extends GutTest
## A Creature Arena match on a BattleSession (sw-l1su.95.4, SessionRun): the
## match's commands, run as one workshop scenario (scenario()), give the same
## battle turn by turn as the match played through the Game API any battle
## uses; the session saves and loads like any battle's.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]


func _match(fmt: String = "format_2v2") -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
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
		var m := _match(fmt)
		assert_true(m.run is SessionRun)
		_play(m, 12)
		var w := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(m), "arena_match"))
		assert_true(w.is_ok(), "
".join(w.errors))
		var played := m.run.turn_hashes
		assert_eq(w.turn_hashes.slice(0, played.size()), played, "%s: the same battle, turn by turn" % fmt)


func test_the_session_logs_every_turn_and_saves() -> void:
	var m := _match("format_1v1")
	_play(m, 3)
	var s: BattleSession = (m.run as SessionRun).session
	assert_eq(s.phase_name(), "PLANNING", "each turn ends back in Planning")
	var kinds := {}
	for i: Dictionary in s.input_log:
		kinds[i["kind"]] = true
	assert_true(kinds.has("orders") and kinds.has("ready"), "orders and readies go through the Game API: %s" % [kinds.keys()])
	var back := BattleSession.load_save(s.save(), BattleCatalog.arena().loader.templates, BattleCatalog.arena().loader.data_hash)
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
	assert_true(ArenaSave.write(m, path), ArenaSave.last_error)
	var back := ArenaSave.read(path)
	assert_not_null(back, ArenaSave.last_error)
	assert_eq(back.turn, 2)
	assert_eq(back.profiles[ArenaMatch.AI], "arena_handler_careful")
	assert_eq(back.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "the save replays to the same battle")
	assert_gt(back.run.frame_turn.size(), 1, "with the frames of the turns played")
	for x: ArenaMatch in [m, back]:
		assert_true(x.play_turn({"p1_1": {"type": ArenaMatch.AUTO}}), x.error)
	assert_eq(back.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "and goes on as the saved one would have")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())
	var bad := ArenaSave.data(m)
	bad["data_hash"] = "other"
	assert_null(ArenaSave.restore(bad), "other content is refused")
	assert_ne(ArenaSave.last_error, "")


## Without playback (sw-4upn.6), the match's battle loads from its own Game
## API save (BattleSession.restore_save): nothing is played again, and the
## loaded match goes on as the saved one. A version 1 save (no session) still
## loads by playing its commands.
func test_a_match_loads_from_its_session_save_without_playing() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	assert_true(m.start(), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ADVANCE}}, {"slot": 2, "in": "p1_2"}), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	var data := ArenaSave.data(m)
	assert_true(data["session"] is PackedByteArray and not (data["session"] as PackedByteArray).is_empty(), "the session's save rides along")
	var fast := ArenaSave.restore(data, false)
	assert_not_null(fast, ArenaSave.last_error)
	assert_eq(fast.turn, 2)
	assert_eq(fast.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "the session loads where it was left")
	assert_eq(fast.run.session.input_log.size(), m.run.session.input_log.size(), "with its input log")
	var old := data.duplicate()
	old["version"] = 1
	old.erase("session")
	var replayed := ArenaSave.restore(old, false)
	assert_not_null(replayed, ArenaSave.last_error)
	assert_eq(replayed.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "a version 1 save plays its commands")
	for x: ArenaMatch in [m, fast, replayed]:
		assert_true(x.play_turn({"p1_1": {"type": ArenaMatch.AUTO}}), x.error)
	assert_eq(fast.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "and goes on as the saved one would have")
	assert_eq(replayed.run.state.state_hash_hex(), m.run.state.state_hash_hex())
	var bad := data.duplicate()
	var other := ArenaMatch.create("format_2v2", PackedStringArray(MINE), PackedStringArray(THEIRS), 9)
	assert_true(other.start(), other.error)
	bad["session"] = other.run.session.save()
	assert_null(ArenaSave.restore(bad, false), "another battle's session is refused")
