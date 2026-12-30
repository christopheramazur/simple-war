extends GutTest
## Voluntary switches (sw-l1su.10; arena 01 §2.6, §2.7, build step 5). The
## refusal reasons (A5), the recall and deploy at Reveal, the recall lock (A4),
## the landing window (A1 approximate, and its damage), orders voided (A6), and
## the format's switch block compiled from the scenario. Runs on the arena
## package's format scenarios (core + arena).

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session(scenario: String = "arena_format_2v2") -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, scenario, 11)
	assert_not_null(s, "the arena scenario compiles")
	return s


## The squad id of `player`'s slot `slot` creature (the first one fielded there).
func _in_slot(s: BattleSession, player: int, slot: int) -> int:
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player and s.state.squads.slot[row] == slot:
			return s.state.squads.id_at(row)
	return -1


## Gives the player's `index`-th (0-based) squad field slot `slot`.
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


## Runs the turn to the next Planning: both sides ready through Planning,
## the reaction window (if any) and the intermission.
func _finish_turn(s: BattleSession) -> void:
	s.ready(1)
	s.ready(2)
	for _i in 4:
		if s.phase_name() == "PLANNING" or s.is_over():
			break
		s.ready(1)
		s.ready(2)


func _events(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


func _row(s: BattleSession, sid: int) -> int:
	return s.state.squads.row_of(sid)


# --- the format block ---------------------------------------------------------

## The arena format's switch block reaches the rules; a scenario with no format
## keeps the 01 §2.11 defaults.
func test_the_format_switch_block_is_compiled_into_the_rules() -> void:
	var r := _session().state.rules
	assert_eq(r.format_id, "format_2v2")
	assert_eq(r.switch_per_turn, 1)
	assert_eq(r.switch_lock_turns, 1)
	assert_eq(r.switch_deploy_ticks, 6 * r.beat_ticks)
	assert_eq(r.switch_landing_ticks, 10 * r.beat_ticks)
	assert_eq(r.switch_landing_pct, 175, "raised from 125 by the tournament workshop (sw-l1su.72)")
	assert_eq(r.switch_deploy_per_10m, r.beat_ticks)
	assert_eq(r.switch_landing_instinct_pct, 12)
	assert_eq(r.switch_landing_training_pct, 8)
	assert_true(r.switch_retask)


# --- A5: refusal reasons -------------------------------------------------------

## Each refusal names its reason, and the valid command is accepted.
func test_refusal_reasons_are_returned_to_the_caller() -> void:
	var s := _session()
	var mine := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var bench := _bench(s, 2)
	var fainted := _bench(s, 2)
	s.state.squads.set_value(fainted, &"destroyed", 1)
	var theirs := _bench(s, 1)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": fainted}])
	assert_true("fainted" in err[0], "a fainted creature is refused: %s" % err)
	err = s.submit_handler(2, [{"type": "switch", "slot": 1, "in": _in_slot(s, 2, 2)}])
	assert_true("already on field" in err[0], "a creature on the field is refused: %s" % err)
	err = s.submit_handler(2, [{"type": "switch", "slot": 1, "in": theirs}])
	assert_true("not in roster" in err[0], "the other side's creature is refused: %s" % err)
	err = s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}])
	assert_eq(err, PackedStringArray(), "a bench creature is accepted")


func test_refused_switch_with_no_bench_names_no_bench() -> void:
	var s := _session("arena_format_1v1")  # one creature a side: nothing on the bench
	_field(s, 2, 0, 1)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": _in_slot(s, 1, -1)}])
	assert_true("no bench" in err[0], "a side with no bench is refused: %s" % err)


func test_a_second_switch_in_one_turn_is_refused() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var a := _bench(s, 2)
	var b := _bench(s, 2)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": a}, {"type": "switch", "slot": 2, "in": b}])
	assert_eq(err.size(), 1, "the second switch is refused")
	assert_true("second switch" in err[0])


# --- the switch at Reveal -----------------------------------------------------

## The outgoing creature keeps its HP and goes to the bench; the incoming one takes
## the slot and lands for deploy + landing ticks from the start of the turn.
func test_switch_recalls_the_outgoing_creature_and_deploys_the_bench_one() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var bench := _bench(s, 2)
	var hp_before := s.state.squads.hp_lost[_row(s, out)]
	var t0 := s.state.tick
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}]), PackedStringArray())
	_finish_turn(s)
	var sq := s.state.squads
	assert_eq(sq.slot[_row(s, out)], BENCH, "the outgoing creature is on the bench")
	assert_eq(sq.hp_lost[_row(s, out)], hp_before, "it keeps its HP")
	assert_true(sq.is_bench(_row(s, out)), "it is alive on the bench")
	assert_eq(sq.slot[_row(s, bench)], 1, "the incoming creature has the slot")
	assert_eq(sq.switched_turn[_row(s, bench)], 1, "it was switched in during turn 1")
	var fl := BattleSwitch.flight_ticks(s.state, 2, _row(s, bench))
	assert_gt(fl, s.state.rules.switch_deploy_ticks, "the stand is away from the arc centre: a longer flight than deploy_s")
	assert_eq(sq.act_tick[_row(s, bench)], t0 + fl + s.state.rules.switch_landing_ticks, "it can act after its flight + landing (not a creature: no Instinct or training)")
	assert_eq(sq.bonus_tick[_row(s, bench)], t0 + fl, "its landing damage bonus starts when it lands")
	var sw := _events(s, &"switch")
	assert_eq(sw.size(), 1, "one switch event")
	assert_eq(sw[0]["out"], out)
	assert_eq(sw[0]["in"], bench)


## A landing creature cannot act until its window ends, and takes the damage
## bonus over the last landing ticks only.
func test_landing_window_blocks_action_and_adds_damage_in_its_last_ticks() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var bench := _bench(s, 2)
	var t0 := s.state.tick
	s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}])
	_finish_turn(s)
	var row := _row(s, bench)
	var lands := s.state.squads.bonus_tick[row]
	var acts := s.state.squads.act_tick[row]
	assert_lt(acts, t0 + s.state.rules.ticks_per_turn, "it lands and can act within turn 1: a partial turn (sw-l1su.69)")
	assert_false(BattleSwitch.landing(s.state, row), "it can act by the end of turn 1")
	s.state.tick = lands - 1
	assert_eq(BattleSwitch.landed_damage(s.state, row, 1000), 1000, "no bonus in flight")
	s.state.tick = lands
	# 175 percent since the tournament workshop (sw-l1su.72; it was 125).
	assert_eq(BattleSwitch.landed_damage(s.state, row, 1000), 1750, "175 percent from the landing tick")
	s.state.tick = acts - 1
	assert_eq(BattleSwitch.landed_damage(s.state, row, 1000), 1750, "175 percent through the last recovery tick")
	s.state.tick = acts
	assert_eq(BattleSwitch.landed_damage(s.state, row, 1000), 1000, "no bonus once it can act")


## A switch voids the outgoing creature's order (A6): it is held and logged void.
func test_a_switch_voids_the_outgoing_orders() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var bench := _bench(s, 2)
	var ord := [{"squad": out, "type": "move", "x": 10, "y": 8}]
	assert_eq(s.submit_orders(2, ord), PackedStringArray(), "the move order is accepted")
	s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}])
	_finish_turn(s)
	var voids := _events(s, &"orders_void")
	assert_eq(voids.size(), 1, "the void order is logged once")
	assert_eq(voids[0]["squad"], out)
	assert_eq(voids[0]["reason"], "switching", "log: orders void: switching")
	assert_eq(s.state.squads.order[_row(s, out)], BattleSquads.Order.HOLD)


# --- A4: recall lock -----------------------------------------------------------

## A creature switched in during turn N cannot be recalled in N+1, and can from
## N+2 on.
func test_recall_lock_refuses_the_turn_after_a_switch_in() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var a := _bench(s, 2)
	var b := _bench(s, 2)
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": a}]), PackedStringArray(), "turn 1: switch in a")
	_finish_turn(s)
	var err := s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b}])
	assert_true("locked: switched in last turn" in err[0], "turn 2: a is locked: %s" % err)
	_finish_turn(s)
	assert_eq(s.submit_handler(2, [{"type": "switch", "slot": 1, "in": b}]), PackedStringArray(), "turn 3: a may be recalled")


# --- save and replay ----------------------------------------------------------

## A switch held at a save is executed after the load, to the same state.
func test_a_switch_survives_a_save_and_replays_to_the_same_state() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var bench := _bench(s, 2)
	s.submit_handler(2, [{"type": "switch", "slot": 1, "in": bench}])
	var loaded := BattleSession.load_save(s.save(), _l().templates, _l().data_hash)
	assert_not_null(loaded, BattleSession.last_error)
	_finish_turn(s)
	_finish_turn(loaded)
	assert_eq(loaded.state.state_hash(), s.state.state_hash(), "same hash after the same inputs")
	assert_eq(loaded.state.squads.slot[_row(loaded, bench)], 1)
