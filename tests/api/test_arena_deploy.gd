extends GutTest
## Deploy arcs (sw-l1su.68): each side places its first creatures and its
## switch-ins inside a half-disc from the middle of its own edge, with a reach
## set by its handler's command grade.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]


func _match(command: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	m.handlers[ArenaMatch.HUMAN] = {"command": command}
	assert_true(m.start(), m.error)
	return m


func test_command_sets_the_reach_of_the_arc() -> void:
	assert_almost_eq(float(_match(1).deploy_arc(ArenaMatch.HUMAN)["radius"]), 26.0, 0.01)
	assert_almost_eq(float(_match(5).deploy_arc(ArenaMatch.HUMAN)["radius"]), 50.0, 0.01)
	var m := _match(3)
	assert_almost_eq(float(m.deploy_arc(ArenaMatch.AI)["radius"]), 38.0, 0.01, "the AI at grade 3")
	var mine: Vector2 = m.deploy_arc(ArenaMatch.HUMAN)["centre"]
	var theirs: Vector2 = m.deploy_arc(ArenaMatch.AI)["centre"]
	assert_eq(mine.x, 0.0, "the first side's arc grows from the west edge")
	assert_gt(theirs.x, mine.x, "the other side's from the east edge")
	assert_eq(mine.y, theirs.y)


func test_a_lead_is_placed_inside_the_arc_before_the_first_turn() -> void:
	var m := _match()
	var stand := m.pos_in(m.run.state, "p1_0")
	assert_true(m.set_deploy("p1_0", Vector2(10, 20)), m.error)
	assert_eq(m.pos_in(m.run.state, "p1_0"), stand, "the placement waits, hidden, for turn 1's Reveal")
	assert_false(m.set_deploy("p1_1", Vector2(60, 34)), "beyond the arc's reach")
	assert_false(m.deploy.has("p1_1"), "a refused point is not kept")
	assert_false(m.set_deploy("p1_2", Vector2(8, 30)), "a benched creature has no lead place")
	var after := _match()
	assert_true(after.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), after.error)
	var unplaced := after.pos_in(after.run.state, "p1_0")
	var placed := m.deploy["p1_0"] as Vector2
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	var at := m.pos_in(m.run.state, "p1_0")
	assert_lt(at.distance_to(placed), at.distance_to(unplaced), "turn 1 starts from the placed point")
	assert_true(m.play_turn({}), m.error)
	assert_false(m.set_deploy("p1_0", Vector2(12, 20)), "the leads are fixed once the first turn is played")


func test_a_switch_in_lands_on_the_chosen_point() -> void:
	var m := _match()
	var e: Array = m.turn_entries({}, {"slot": 2, "in": "p1_2", "at": Vector2(6, 10)}, {})
	var sw: Dictionary = e.filter(func(x: Dictionary) -> bool: return x["type"] == "switch" and x["handler"] == ArenaMatch.HUMAN)[0]
	assert_eq([sw["x"], sw["y"]], [6, 10])
	e = m.turn_entries({}, {"slot": 2, "in": "p1_2", "at": Vector2(66, 10)}, {})
	sw = e.filter(func(x: Dictionary) -> bool: return x["type"] == "switch" and x["handler"] == ArenaMatch.HUMAN)[0]
	assert_false(sw.has("x"), "a point outside the arc falls back to the slot's stand")
	assert_true(m.play_turn({}, {"slot": 2, "in": "p1_2", "at": Vector2(6, 10)}), m.error)
	assert_true(m.play_turn({}), m.error)
	assert_eq(m.creature("p1_2")["slot"], 2, "Mossbound came in")


func test_the_sim_refuses_a_landing_outside_the_arc() -> void:
	var m := _match(1)
	var st := m.run.state
	var into := -1
	for row in st.squads.count():
		if st.squads.player[row] == ArenaMatch.HUMAN and st.squads.slot[row] == BattleSquads.BENCH:
			into = st.squads.id_at(row)
	var c := {"slot": 2, "in": into, "x": 30 * Fixed.ONE, "y": 34 * Fixed.ONE}
	assert_eq(BattleSwitch.refusal(st, ArenaMatch.HUMAN, c, 0), BattleSwitch.ERR_OUTSIDE_ARC, "30 m is beyond grade 1's 26 m")
	c["x"] = 20 * Fixed.ONE
	assert_ne(BattleSwitch.refusal(st, ArenaMatch.HUMAN, c, 0), BattleSwitch.ERR_OUTSIDE_ARC)


# sw-4upn.18: a placement is the side's turn-1 deployment on the session
# (BattleSession.submit_deployment): inside the arc it is taken, outside it is
# refused, and neither restarts the match.
func test_a_placement_is_submitted_to_the_session_without_a_restart() -> void:
	var m := _match()
	var run := m.run
	assert_true(run.state.deploying, "turn 1's Planning is the deployment")
	var h := run.state.state_hash_hex()
	assert_true(m.set_deploy("p1_0", Vector2(10, 20)), "inside the arc: taken")
	assert_false(m.set_deploy("p1_1", Vector2(60, 34)), "outside the arc: refused")
	assert_same(m.run, run, "the same run: no restart")
	assert_eq(run.state.state_hash_hex(), h, "the battle is untouched until the Reveal")
	var kinds := []
	for i: Dictionary in run.session.input_log:
		kinds.append(i["kind"])
	assert_has(kinds, "battle_deploy", "the placement went through the Game API")
	var st := BattleSetup.create(1, run.rules, 3)
	assert_true(BattleDeploy.in_area(st, ArenaMatch.HUMAN, 10 * Fixed.ONE, 20 * Fixed.ONE, BattleDeploy.area(st, ArenaMatch.HUMAN)), "the arc is the area")


# The match's scenario carries the placements as turn-1 entries, so replaying
# it gives the battle the session played.
func test_the_scenario_replays_a_placed_match() -> void:
	var m := _match()
	assert_true(m.set_deploy("p1_0", Vector2(10, 20)), m.error)
	for i in 3:
		assert_true(m.play_turn({}), m.error)
	var w := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(m), "arena_match"))
	assert_true(w.is_ok(), "; ".join(w.errors))
	assert_eq(w.turn_hashes.slice(0, m.run.turn_hashes.size()), m.run.turn_hashes, "the same battle, turn by turn")
	var back := ArenaSave.restore(ArenaSave.data(m), false)
	assert_not_null(back, ArenaSave.last_error)
	assert_eq(back.run.state.state_hash_hex(), m.run.state.state_hash_hex(), "a save replays its placements")
