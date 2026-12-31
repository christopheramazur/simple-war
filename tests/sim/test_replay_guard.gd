extends GutTest
## Refactor guard (sw-4upn.1): pinned replay hashes for one core skirmish and
## one Creature Arena match. Every later bead in the god-class epic (sw-4upn)
## must keep these green: a change that alters a battle's state by one bit
## fails here, before it reaches a player.
##
## The pins are the hashes the current code produces. If a change is meant to
## change battle results (a rule or balance edit), re-pin the constant in the
## same commit and say why in its message; a refactor must not need to.
##
## Content: the core skirmish runs on the frozen rules fixture
## (tests/fixtures/rules), so its pin does not move when live content is
## rebalanced (tests/fixtures/README.md). The arena match runs on the live
## core package (BattleCatalog.arena), so its pin moves with balance edits;
## re-pin it then.

const CORE_SCENARIO := "duel_crossroads"
const CORE_SEED := 3
const CORE_TURNS := 6
## state_hash_hex after CORE_TURNS turns of HeadlessDuel with the zone controllers.
## Repinned by sw-d5za: centroid ties round away from the deployment-box centre.
## Repinned by sw-mv0m.8: fair sides (GDD 02 §2.4).
const CORE_PIN := "b119ce83d41937171c4d8f4294e4ed3525cca6fb3b5a1313794aca27ee1ce2f3"

const ARENA_MINE := ["cindermole", "tidewisp", "mossbound"]
const ARENA_THEIRS := ["shellguard", "mossbound", "tidewisp"]
const ARENA_SEED := 3
const ARENA_TURNS := 8
## state_hash_hex of the arena match after ARENA_TURNS autoplay turns.
## Repinned by sw-mv0m.8: routes of the side facing 180° read a point between
## two cells from its own end.
## Repinned by sw-mg7p: creatures fire their moves through the strike op.
## Repinned by sw-ln92.1: 20 ticks per second.
const ARENA_PIN := "73a68e086a6252900ed4e42bdbae8b69a01253e7b4bff14f9a0d50eb1c9b2dc0"

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _controllers() -> Dictionary:
	return {1: ZoneController.new(1), 2: ZoneController.new(2, {"fall_back_pct": 60})}


func _core_run() -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, CORE_SCENARIO, CORE_SEED)
	assert_not_null(s, BattleSession.last_error)
	HeadlessDuel.play(s, _controllers(), CORE_TURNS, CORE_TURNS + 1)
	return s


func test_core_skirmish_hash_is_pinned() -> void:
	var s := _core_run()
	assert_eq(s.state.turn, CORE_TURNS, "the run reached its last turn")
	assert_eq(s.state.state_hash_hex(), CORE_PIN, "the core skirmish's state hash")


func test_core_skirmish_replays_from_its_inputs() -> void:
	# A save rebuilds the battle by re-running its input log from the start
	# (BattleSession.rebuild -> replay_inputs); the rebuilt state must match.
	var s := _core_run()
	var back := BattleSession.rebuild(s.save(), _l().templates, _l().data_hash)
	assert_not_null(back, BattleSession.last_error)
	assert_eq(back.state.state_hash_hex(), CORE_PIN, "the replay of the input log gives the pinned hash")
	assert_eq(back.input_log.size(), s.input_log.size(), "every input replayed and logged once")


func test_core_skirmish_is_the_same_run_twice() -> void:
	var a := _core_run()
	var b := _core_run()
	assert_eq(b.state.state_hash_hex(), a.state.state_hash_hex(), "same seed, same controllers, same hash")


func _arena_run() -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(ARENA_MINE), PackedStringArray(ARENA_THEIRS), ARENA_SEED)
	m.autoplay = true
	m.playback = false
	assert_true(m.start(), m.error)
	for i in ARENA_TURNS:
		if m.is_over():
			break
		assert_true(m.play_turn({}), m.error)
	return m


func test_arena_match_hash_is_pinned() -> void:
	var m := _arena_run()
	assert_eq(m.run.state.state_hash_hex(), ARENA_PIN, "the arena match's state hash")


func test_arena_match_replays_from_its_save() -> void:
	# Loading an arena save plays its commands again (see test_arena_session).
	var m := _arena_run()
	var back := ArenaSave.restore(ArenaSave.data(m), false)
	assert_not_null(back, ArenaSave.last_error)
	assert_eq(back.run.state.state_hash_hex(), ARENA_PIN, "the replay of the saved commands gives the pinned hash")
