extends GutTest
## Altitude and burrow content (sw-l1su.118, .119): who takes wing, who skips
## clear, who shoots into the air, and who burrows or shakes burrowers out.


func _match(mine: Array, theirs: Array) -> ArenaMatch:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(mine), PackedStringArray(theirs), 3)
	m.playback = false
	assert_true(m.start(), m.error)
	return m


func _abilities(id: String) -> Array:
	return BattleCatalog.arena().loader.templates.values_of(id).get("abilities", [])


func test_the_carriers() -> void:
	for id: String in ["blusterhorn", "zephyrkit", "driftmantle", "murkveil"]:
		assert_true(_abilities(id).has("take_wing"), "%s takes wing" % id)
	for id: String in ["glintwing"]:
		assert_true(_abilities(id).has("skip_step"), "%s skips clear" % id)
	assert_true(_abilities("cindermole").has("burrow") and _abilities("cindermole").has("burrow_strike_up"), "Cindermole burrows")
	assert_true(_abilities("quarrymaw").has("tremor"), "Quarrymaw shakes burrowers out")


func test_a_glider_takes_wing_and_a_hunter_reaches_the_air() -> void:
	var m := _match(["zephyrkit"], ["stormquill"])
	var st := m.run.state
	var row := st.squads.row_of(m.run.sids["p1_0"])
	assert_eq(Altitude.level(st, row), 0)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"id": "take_wing", "target": ""}}}), m.error)
	assert_eq(Altitude.level(st, st.squads.row_of(m.run.sids["p1_0"])), 1, "Zephyrkit is aloft")
	var hunter := st.squads.row_of(m.run.sids["p2_0"])
	assert_true(st.rules.sq_keywords[st.squads.tmpl[hunter]].has("reach_air"), "Stormquill shoots into the air")
	assert_true(Altitude.shot_reaches(st, hunter, st.squads.row_of(m.run.sids["p1_0"]), false), "its direct shots reach a flier")


func test_a_burrower_closes_to_strike_from_underground() -> void:
	var m := _match(["cindermole"], ["cragbulk"])
	assert_eq(ArenaAI.closing_reach(m.view(ArenaMatch.HUMAN), "p1_0"), 0.0, "on the surface: no strike from below")
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"id": "burrow", "target": ""}}}), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	assert_gt(ArenaAI.closing_reach(m.view(ArenaMatch.HUMAN), "p1_0"), 0.0, "underground with Burrow Strike ready: it closes in")
