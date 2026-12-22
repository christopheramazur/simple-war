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
	assert_true(m.set_deploy("p1_0", Vector2(10, 20)), m.error)
	assert_lt(m.pos_in(m.run.state, "p1_0").distance_to(Vector2(10, 20)), 2.0, "starts where it was placed")
	assert_false(m.set_deploy("p1_1", Vector2(60, 34)), "beyond the arc's reach")
	assert_false(m.set_deploy("p1_2", Vector2(8, 30)), "a benched creature has no lead place")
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
