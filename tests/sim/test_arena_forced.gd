extends GutTest
## Forced switches after a faint (sw-l1su.12; arena 01 §2.8, build step 7): the
## forced prompt in Planning (A12, two faints in one turn, slot by slot), the
## forced timer that caps the side's Planning and the logged roster-order
## timeout default (A8), a mutual faint that is not a loss (A9), the per-turn
## limit (a forced switch is free), and a save taken with the prompt open.
## Runs on the arena package's format scenarios (core + arena).

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session(scenario: String = "arena_format_1v1") -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, scenario, 11)
	assert_not_null(s, "the arena scenario compiles")
	return s


## Gives the player's `index`-th (0-based) squad field slot `slot`; returns its id.
func _field(s: BattleSession, player: int, index: int, slot: int) -> int:
	var rows: Array[int] = []
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player:
			rows.append(row)
	var sid := s.state.squads.id_at(rows[index])
	s.state.squads.set_value(sid, &"slot", slot)
	return sid


## Adds a bench squad for `player`: alive, on the bench, at a far point.
func _bench(s: BattleSession, player: int) -> int:
	var sid := BattleSetup.spawn_squad(s.state, player, s.state.rules.squad_index("rifle_squad"), 100 * ONE, 90 * ONE, 0)
	s.state.squads.set_value(sid, &"slot", BENCH)
	Centroids.update(s.state)
	return sid


## Faints a squad the way the health system does: no units, destroyed.
func _faint(s: BattleSession, sid: int) -> void:
	s.state.squads.set_value(sid, &"alive", 0)
	s.state.squads.set_value(sid, &"destroyed", 1)


## Faints the squads at the first tick of the next Execute, as the sim does
## (a faint comes in Execute, so the Planning after it sees the empty slots).
func _faint_in_execute(s: BattleSession, sids: Array) -> void:
	s.sim.tick_hook = func(st: BattleState) -> void:
		s.sim.tick_hook = Callable()
		for sid: int in sids:
			st.squads.set_value(sid, &"alive", 0)
			st.squads.set_value(sid, &"destroyed", 1)


## Runs the turn to the next Planning: both sides ready through Planning, the
## reaction window and the intermission.
func _finish_turn(s: BattleSession) -> void:
	s.ready(1)
	s.ready(2)
	for _i in 4:
		if s.phase_name() == "PLANNING" or s.is_over():
			break
		s.ready(1)
		s.ready(2)


func _row(s: BattleSession, sid: int) -> int:
	return s.state.squads.row_of(sid)


## The logged forced-switch defaults (kind "forced_default").
func _forced_inputs(s: BattleSession) -> Array:
	return s.input_log.filter(func(i: Dictionary) -> bool: return i["kind"] == "forced_default")


func _events(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


# --- A8: the forced timer and the timeout default ---------------------------

## A faint leaves the side a forced prompt: its Planning is capped at the
## format's 30 s. On timeout the first living bench creature in roster order
## is sent in, the choice is logged as a default, and it lands from the turn's
## start (the landing window of a voluntary switch).
func test_A8_timeout_sends_in_the_first_bench_creature_in_roster_order() -> void:
	var s := _session()
	var lead := _field(s, 2, 0, 1)
	var first := _bench(s, 2)
	var second := _bench(s, 2)
	_faint_in_execute(s, [lead])
	_finish_turn(s)
	assert_eq(s.phase_name(), "PLANNING", "turn 2 is in Planning")
	assert_eq(s.state.rules.forced_ms, 30000, "the format's forced timer is 30 s")
	assert_eq(s.clock.remaining_ms(2), 30000, "the side with a forced prompt has 30 s")
	assert_true(s.clock.remaining_ms(1) > 30000, "a side with no forced prompt keeps the normal limit")
	s.advance(30000)
	s.ready(1)
	assert_eq(_forced_inputs(s).size(), 1, "the timeout default is logged")
	assert_eq(_forced_inputs(s)[0]["player"], 2)
	assert_eq(_forced_inputs(s)[0]["payload"][0]["in"], first, "the first bench creature in roster order")
	assert_eq(_forced_inputs(s)[0]["payload"][0]["slot"], 1)
	_finish_turn(s)
	var row := _row(s, first)
	assert_eq(s.state.squads.slot[row], 1, "the default creature takes the slot")
	assert_eq(s.state.squads.slot[_row(s, second)], BENCH, "the other stays on the bench")
	assert_eq(s.state.squads.act_tick[row] - s.state.squads.bonus_tick[row], BattleSwitch.recovery_ticks(s.state, row),
		"it lands for its recovery window")
	assert_false(s.is_over(), "a faint with a bench keeps the side in the battle")
	var sw := _events(s, &"switch")
	assert_eq(sw.size(), 1)
	assert_true(sw[0]["forced"], "the switch event is a forced one")
	assert_eq(sw[0]["out"], -1, "nothing is recalled")
	var hc := _events(s, &"handler_command")
	assert_true(hc.any(func(d: Dictionary) -> bool: return d.get("default", false)), "the reveal marks the default")


## Readying without a choice takes the same default at once.
func test_readying_without_a_choice_takes_the_default() -> void:
	var s := _session()
	var lead := _field(s, 2, 0, 1)
	var only := _bench(s, 2)
	_faint_in_execute(s, [lead])
	_finish_turn(s)
	s.ready(2)
	s.ready(1)
	assert_eq(_forced_inputs(s).size(), 1, "the forced slot gets its default when Planning ends")
	assert_eq(_forced_inputs(s)[0]["payload"][0]["in"], only)


## A faint with no bench left is no forced prompt: the slot stays empty and the
## Planning keeps the normal limit.
func test_a_faint_with_no_bench_is_no_forced_prompt() -> void:
	var s := _session("arena_format_2v2")
	var lead := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	_faint_in_execute(s, [lead])
	_finish_turn(s)
	assert_false(s.is_over(), "the side keeps its creature in slot 2")
	assert_eq(BattleSwitch.forced_slots(s.state, 2).size(), 0)
	assert_true(s.clock.remaining_ms(2) > 30000, "no forced timer without a bench")
	assert_eq(_forced_inputs(s).size(), 0, "no default is logged")


# --- A12: two faints in one turn ---------------------------------------------

## Both slots of a 2v2 side faint: the prompt covers both, slot by slot.
func test_A12_two_faints_give_two_choices_in_slot_order() -> void:
	var s := _session("arena_format_2v2")
	var a := _field(s, 2, 0, 1)
	var b := _field(s, 2, 1, 2)
	var b1 := _bench(s, 2)
	var b2 := _bench(s, 2)
	_faint_in_execute(s, [a, b])
	_finish_turn(s)
	assert_eq(BattleSwitch.forced_slots(s.state, 2), PackedInt64Array([1, 2]), "both slots are forced")
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b1}, {"type": "switch", "slot": 2, "in": b1}])
	assert_eq(err.size(), 1, "the same bench creature cannot fill both slots")
	assert_true(BattleSwitch.ERR_SENT in err[0], "the refusal names the reason: %s" % err)
	err = s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b1}, {"type": "switch", "slot": 2, "in": b2}])
	assert_eq(err, PackedStringArray(), "two forced switches are both accepted")
	_finish_turn(s)
	assert_eq(s.state.squads.slot[_row(s, b1)], 1, "slot 1 takes the first choice")
	assert_eq(s.state.squads.slot[_row(s, b2)], 2, "slot 2 takes the second")
	assert_false(s.is_over())


## With no choice, the default fills each slot in slot order with a different
## bench creature.
func test_A12_defaults_fill_each_forced_slot_with_its_own_creature() -> void:
	var s := _session("arena_format_2v2")
	var a := _field(s, 2, 0, 1)
	var b := _field(s, 2, 1, 2)
	var b1 := _bench(s, 2)
	var b2 := _bench(s, 2)
	_faint_in_execute(s, [a, b])
	_finish_turn(s)
	s.ready(1)
	s.ready(2)
	var defaults: Array = _forced_inputs(s)[0]["payload"]
	assert_eq(defaults.size(), 2, "one default per forced slot")
	assert_eq(defaults[0]["slot"], 1)
	assert_eq(defaults[0]["in"], b1)
	assert_eq(defaults[1]["slot"], 2)
	assert_eq(defaults[1]["in"], b2, "the next bench creature, not the same one")


## A forced switch is free of the per-turn limit: a voluntary switch can go
## alongside it in the same turn.
func test_a_forced_switch_does_not_use_up_the_voluntary_limit() -> void:
	var s := _session("arena_format_2v2")
	var a := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var b1 := _bench(s, 2)
	var b2 := _bench(s, 2)
	_faint_in_execute(s, [a])
	_finish_turn(s)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b1}, {"type": "switch", "slot": 2, "in": b2}])
	assert_eq(err, PackedStringArray(), "the forced slot 1 and one voluntary switch in slot 2 are both accepted")
	assert_eq(BattleSwitch.forced_slots(s.state, 2).size(), 1)


## A forced choice is the same switch as a voluntary one, so the same
## refusals apply: a fainted creature cannot be chosen.
func test_a_forced_choice_is_refused_for_a_fainted_creature() -> void:
	var s := _session("arena_format_2v2")
	var a := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var dead := _bench(s, 2)
	_bench(s, 2)
	_faint(s, dead)
	_faint_in_execute(s, [a])
	_finish_turn(s)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": dead}])
	assert_true("fainted" in err[0], "a fainted bench creature is refused: %s" % err)


# --- A9: mutual faint ---------------------------------------------------------

## Both leads faint: both sides get a forced prompt at the next Planning, and
## neither side loses while it has a creature on the bench.
func test_A9_mutual_faint_gives_both_sides_a_forced_switch_and_no_loss() -> void:
	var s := _session()
	var a := _field(s, 1, 0, 1)
	var b := _field(s, 2, 0, 1)
	var b1 := _bench(s, 1)
	var b2 := _bench(s, 2)
	_faint_in_execute(s, [a, b])
	_finish_turn(s)
	assert_false(s.is_over(), "neither side is out")
	assert_eq(s.phase_name(), "PLANNING")
	assert_eq(BattleSwitch.forced_slots(s.state, 1).size(), 1, "side 1 has a forced slot")
	assert_eq(BattleSwitch.forced_slots(s.state, 2).size(), 1, "side 2 has a forced slot")
	assert_eq(s.submit_handler(1, [{"type": "switch", "slot": 1, "in": b1}]), PackedStringArray())
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b2}]), PackedStringArray())
	_finish_turn(s)
	assert_false(s.is_over(), "the battle goes on")
	assert_eq(s.state.squads.slot[_row(s, b1)], 1)
	assert_eq(s.state.squads.slot[_row(s, b2)], 1)


# --- the forced prompt in a save ----------------------------------------------

## A save taken with the prompt open keeps the forced timer and the slot.
func test_a_save_with_a_forced_prompt_keeps_the_timer() -> void:
	var s := _session()
	var lead := _field(s, 2, 0, 1)
	_bench(s, 2)
	_faint_in_execute(s, [lead])
	_finish_turn(s)
	var loaded := BattleSession.load_save(s.save(), _l().templates, _l().data_hash)
	assert_not_null(loaded, "the save loads: %s" % BattleSession.last_error)
	assert_eq(loaded.clock.remaining_ms(2), 30000, "the forced cap survives the save")
	assert_eq(BattleSwitch.forced_slots(loaded.state, 2), PackedInt64Array([1]))
