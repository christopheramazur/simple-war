extends GutTest
## Handler commands and forfeit (sw-l1su.9; arena 01 §1.3, §2.5, §2.9, gaps
## G14 and G15). Tests B5 (forfeit, and forfeit over a same-turn switch) and
## the refusal of a second command in a turn (part of A5). A switch is only
## validated and held here; its execution is sw-l1su.10.

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


## A duel_crossroads session at Planning of turn 1.
func _session() -> BattleSession:
	return BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 11)


## The first fielded squad of `player` (slot -1 in core, not benched).
func _lead(s: BattleSession, player: int) -> int:
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player and s.state.squads.slot[row] != BENCH:
			return s.state.squads.id_at(row)
	return -1


## Puts the player's lead in field slot 1, so a switch can name it.
func _field(s: BattleSession, player: int) -> void:
	s.state.squads.set_value(_lead(s, player), &"slot", 1)


## Adds a bench squad for `player` (alive, on no field slot).
func _bench(s: BattleSession, player: int) -> int:
	var sid := BattleSetup.spawn_squad(s.state, player, s.state.rules.squad_index("rifle_squad"), 100 * ONE, 90 * ONE, 0)
	s.state.squads.set_value(sid, &"slot", BENCH)
	Centroids.update(s.state)
	return sid


## Runs the turn to the next Planning (both sides ready, then through the
## reaction window).
func _finish_turn(s: BattleSession) -> void:
	s.ready(1)
	s.ready(2)
	if s.phase_name() == "REACTION":
		s.ready(1)
		s.ready(2)


func _events(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


# --- B5: forfeit ------------------------------------------------------------

## Player 2 forfeits in turn 1. The battle ends at the end of that turn, with
## reason forfeit and the other side as winner.
func test_B5_forfeit_ends_the_battle_at_the_end_of_the_turn() -> void:
	var s := _session()
	assert_eq(s.submit_handler(2, [{"type": "forfeit"}]), PackedStringArray(), "a forfeit is accepted")
	assert_false(s.is_over(), "nothing ends before Execute")
	_finish_turn(s)
	assert_true(s.is_over())
	assert_eq(s.state.result["winner"], 1)
	assert_eq(s.state.result["reason"], "forfeit")
	assert_eq(s.state.result["turn"], 1, "it ends the turn it was given in")


## B5 variant: a switch and a forfeit in the same turn. The forfeit is accepted,
## the switch is dropped, and the log says so.
func test_B5_forfeit_overrides_a_same_turn_switch() -> void:
	var s := _session()
	_field(s, 2)
	var bench := _bench(s, 2)
	var errors := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}, {"type": "forfeit"}])
	assert_eq(errors, PackedStringArray(), "the switch and the forfeit are both accepted; a forfeit is not counted against the switch limit")
	_finish_turn(s)
	assert_eq(s.state.result["winner"], 1)
	assert_eq(s.state.result["reason"], "forfeit")
	var statuses := {}
	for d: Dictionary in _events(s, &"handler_command"):
		statuses[d["type"]] = d["status"]
	assert_eq(statuses.get("switch"), "dropped", "the switch is dropped by the forfeit")
	assert_eq(statuses.get("forfeit"), "accepted")


## A forfeit by both sides in the same turn is a draw.
func test_both_sides_forfeiting_is_a_draw() -> void:
	var s := _session()
	s.submit_handler(1, [{"type": "forfeit"}])
	s.submit_handler(2, [{"type": "forfeit"}])
	_finish_turn(s)
	assert_true(s.is_over())
	assert_eq(s.state.result["winner"], 0, "a draw")
	assert_eq(s.state.result["reason"], "forfeit")


## A forfeit does not act on the battle before the turn ends: the state hash
## is unchanged by the command, so no hashed state depends on it before Execute.
func test_a_planned_command_does_not_change_the_state_hash() -> void:
	var s := _session()
	var before := s.state.state_hash()
	s.submit_handler(2, [{"type": "forfeit"}])
	assert_eq(s.state.state_hash(), before)


## A forfeit given in a turn that already ended the battle (annihilation during
## Execute) is dropped, not applied over the result.
func test_forfeit_is_dropped_when_the_battle_already_ended() -> void:
	var s := _session()
	s.submit_handler(2, [{"type": "forfeit"}])
	s.state.result = {"winner": 1, "reason": "annihilation", "turn": 0, "scores": {}, "survivors": {}}
	s._end_handler_turn()
	assert_eq(s.state.result["reason"], "annihilation", "the earlier result stands")
	var dropped := _events(s, &"handler_command")
	assert_eq(dropped.size(), 1)
	assert_eq(dropped[0]["status"], "dropped")


# --- switch: validation and refusal --------------------------------------

## A second switch in one turn is refused (A5); the first one is kept.
func test_a_second_switch_in_one_turn_is_refused() -> void:
	var s := _session()
	_field(s, 2)
	var bench_a := _bench(s, 2)
	var bench_b := _bench(s, 2)
	var errors := s.submit_handler(2, [
		{"type": "switch", "slot": 1, "in": bench_a},
		{"type": "switch", "slot": 1, "in": bench_b},
	])
	assert_eq(errors.size(), 1)
	assert_true(errors[0].contains("second switch"), errors[0])
	assert_eq((s.input_log[-1]["payload"] as Array).size(), 1, "the first switch is kept")


## A switch names a fielded slot and a bench squad of the same handler.
func test_a_switch_must_name_a_fielded_slot_and_its_own_bench() -> void:
	var s := _session()
	_field(s, 2)
	var mine := _bench(s, 2)
	var theirs := _bench(s, 1)
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 2, "in": mine}]).size(), 1, "slot 2 has no creature")
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": _lead(s, 2)}]).size(), 1, "the lead is not on the bench")
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": theirs}]).size(), 1, "the other side's bench")
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": mine}]), PackedStringArray(), "a valid switch")


func test_a_switch_is_held_as_pending_until_it_is_executed() -> void:
	var s := _session()
	_field(s, 2)
	var bench := _bench(s, 2)
	s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}])
	_finish_turn(s)
	assert_false(s.is_over(), "a switch alone does not end the battle")
	var statuses := _events(s, &"handler_command")
	assert_eq(statuses.size(), 1)
	assert_eq(statuses[0]["status"], "executed", "a switch is executed at Reveal (sw-l1su.10)")


# --- refusals and validation --------------------------------------------

func test_forfeit_given_twice_is_refused() -> void:
	var s := _session()
	var errors := s.submit_handler(2, [{"type": "forfeit"}, {"type": "forfeit"}])
	assert_eq(errors.size(), 1)
	assert_true(errors[0].contains("twice"), errors[0])


func test_an_unknown_handler_command_is_refused() -> void:
	var s := _session()
	var errors := s.submit_handler(2, [{"type": "surrender"}])
	assert_eq(errors.size(), 1)
	assert_true(errors[0].contains("unknown"), errors[0])


## Handler commands are a Planning input: once both sides have readied, they
## are refused in the reaction window.
func test_handler_commands_are_refused_outside_planning() -> void:
	var s := _session()
	s.ready(1)
	s.ready(2)
	assert_eq(s.phase_name(), "REACTION")
	assert_eq(s.submit_handler(2, [{"type": "forfeit"}]).size(), 1)
	_finish_turn(s)
	assert_false(s.is_over(), "the refused forfeit did not end the battle")


func test_an_empty_list_clears_the_turns_commands() -> void:
	var s := _session()
	s.submit_handler(2, [{"type": "forfeit"}])
	s.submit_handler(2, [])
	_finish_turn(s)
	assert_false(s.is_over(), "the forfeit was withdrawn before Reveal")


# --- save and replay ---------------------------------------------------------

## A forfeit held at a save survives the load and ends the battle on the
## loaded session.
func test_a_saved_forfeit_is_applied_after_load() -> void:
	var s := _session()
	s.submit_handler(2, [{"type": "forfeit"}])
	var loaded := BattleSession.load_save(s.save(), _l().templates, _l().data_hash)
	assert_not_null(loaded, BattleSession.last_error)
	_finish_turn(loaded)
	assert_true(loaded.is_over())
	assert_eq(loaded.state.result["reason"], "forfeit")
	assert_eq(loaded.state.result["winner"], 1)


## Rebuilding a save from its input log reproduces the forfeit and its hash.
func test_replay_reproduces_a_forfeit() -> void:
	var s := _session()
	s.submit_handler(2, [{"type": "forfeit"}])
	_finish_turn(s)
	var rebuilt := BattleSession.rebuild(s.save(), _l().templates, _l().data_hash)
	assert_not_null(rebuilt, BattleSession.last_error)
	assert_true(rebuilt.is_over())
	assert_eq(rebuilt.state.result["reason"], "forfeit")
	assert_eq(rebuilt.state.state_hash(), s.state.state_hash())
