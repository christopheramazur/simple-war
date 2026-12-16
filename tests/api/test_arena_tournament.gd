extends GutTest
## The tournament workshop's match rules (sw-l1su.72): autoplay plays the
## human side by the AI handler's rules, HP left counts heals, the handler
## lands a switch-in in the place of the creature it recalls, and a cornered
## creature fights instead of falling back.

const A := ["gloamshell", "lurebloom", "cragbulk"]
const B := ["breezeling", "stormquill", "flickerfrost"]


func _match(mine: Array, theirs: Array, fmt: String = "format_2v2", seed_number: int = 4) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	m.playback = false
	assert_true(m.start(), m.error)
	return m


func _row(m: ArenaMatch, key: String) -> int:
	return m.run.state.squads.row_of(m.run.sids[key])


## Sets creature `key` to `pct` percent of its HP (its unit's own HP).
func _set_hp(m: ArenaMatch, key: String, pct: int) -> void:
	var st := m.run.state
	var hp: PackedInt64Array = st.units.take_column(&"hp")
	for urow in Centroids.units_of(st, _row(m, key)):
		hp[urow] = st.units.hp_max[urow] * pct / 100
	st.units.put_column(&"hp", hp)


func _place(m: ArenaMatch, key: String, at: Vector2) -> void:
	var st := m.run.state
	BattleDeploy.place(st, m.run.sids[key], roundi(at.x) * Fixed.ONE, roundi(at.y) * Fixed.ONE, 0,
		PackedInt64Array([0, 0, Fixed.from_int(m.run.rules.width), Fixed.from_int(m.run.rules.height)]))
	Centroids.update(st)


func test_autoplay_gives_both_sides_their_own_calls_and_replays_alike() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(A), PackedStringArray(B), 4)
	m.turn_limit = 4
	m.autoplay = true
	assert_true(m.start(), m.error)
	while not m.is_over():
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	var by_side := {1: 0, 2: 0}
	for t: String in m.commands:
		for e: Dictionary in m.commands[t]:
			if e.has("squad"):
				by_side[1 if String(e["squad"]).begins_with("p1_") else 2] += 1
				if String(e["squad"]) == "p1_0":
					assert_ne(String(e.get("type", "")), ArenaMatch.HOLD, "autoplay ignores the orders given")
	assert_gt(by_side[1], 0, "the human side's creatures act on their own")
	assert_gt(by_side[2], 0)
	var once := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(m)), WorkshopScenario.BASE, true)
	assert_eq(once.final_hash, m.run.final_hash, "the match replays from its commands")


func test_hp_left_counts_heals() -> void:
	var m := _match(A, B)
	var st := m.run.state
	var row := _row(m, "p1_1")
	# Damage taken and then healed: hp_lost keeps the damage, the unit is whole.
	var lost: PackedInt64Array = st.squads.take_column(&"hp_lost")
	lost[row] = st.squads.hp_max[row] / 2
	st.squads.put_column(&"hp_lost", lost)
	assert_eq(m.creature("p1_1")["hp"], m.creature("p1_1")["hp_max"], "a healed creature shows its HP back")
	_set_hp(m, "p1_1", 40)
	assert_almost_eq(m.creature("p1_1")["hp"], m.creature("p1_1")["hp_max"] * 40 / 100, 1, "40 % of its HP, to the point")


func test_the_handler_lands_a_switch_in_where_the_recalled_creature_stood() -> void:
	var m := _match(A, B)
	var arc := m.deploy_arc(ArenaMatch.AI)
	var spot := Vector2(float(arc["centre"].x) - 20.0, 30.0)
	_place(m, "p2_0", spot)
	_set_hp(m, "p2_0", 20)
	assert_eq(m.landing_spot(ArenaMatch.AI, "p2_0"), spot)
	assert_true(m.play_turn({}), m.error)
	var sw := {}
	for e: Dictionary in m.commands["1"]:
		if e.get("handler", 0) == ArenaMatch.AI and e.get("type", "") == "switch":
			sw = e
	assert_eq(sw.get("in", ""), "p2_2", "the healthy bench creature comes in")
	assert_eq(Vector2(sw.get("x", -1), sw.get("y", -1)), spot, "in the recalled creature's place")
	# Far out of the arc, the spot is pulled onto its edge.
	_place(m, "p2_1", Vector2(10, 40))
	var p: Vector2 = m.landing_spot(ArenaMatch.AI, "p2_1")
	assert_true(m.in_deploy_arc(ArenaMatch.AI, p))
	assert_lt(p.x, float(arc["centre"].x) - float(arc["radius"]) + 3.0)


func test_traps_aim_at_the_foe_handlers_landing_ground() -> void:
	var m := _match(["screeback", "lurebloom", "cragbulk"], B)
	assert_eq(m.moves().landing_point(ArenaMatch.HUMAN, "p1_0"), m.landing_spot(ArenaMatch.AI, "p2_0") if \
		m.pos("p1_0").distance_squared_to(m.landing_spot(ArenaMatch.AI, "p2_0")) <= m.pos("p1_0").distance_squared_to(m.landing_spot(ArenaMatch.AI, "p2_1")) \
		else m.landing_spot(ArenaMatch.AI, "p2_1"))


func test_a_cornered_creature_fights_instead_of_falling_back() -> void:
	# Tidewisp (Warden, withdraws) against Mossbound, whose Bloom is strong on Tide.
	var m := _match(["tidewisp"], ["mossbound"], "format_1v1", 2)
	_place(m, "p1_0", Vector2(30, 40))
	_place(m, "p2_0", Vector2(52, 40))
	_set_hp(m, "p1_0", 30)
	var rd := m.reading("p1_0", {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_gt(int(rd["danger"]), int(rd["nerve"]))
	assert_eq(rd["obey"], "balks", "with room behind it, it withdraws")
	_place(m, "p1_0", Vector2(1, 40))
	_place(m, "p2_0", Vector2(23, 40))
	var cornered := m.reading("p1_0", {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_eq(cornered["obey"], "cornered", "its back is to the edge")
	assert_ne(cornered["act"], ArenaMatch.FALL_BACK)
	assert_eq(String(cornered["entry"].get("type", "")) in ["attack", "attack_move"], true, "it fights")
