extends GutTest
## ArenaSeat (sw-4upn.11): the BattleSeat port over a Creature Arena match.


func _match() -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", ["cindermole", "tidewisp"], ["shellguard", "glintwing"], 7)
	assert_true(m.start(), m.error)
	return m


func test_the_seat_reads_the_match() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	assert_eq(s.player, ArenaMatch.HUMAN)
	assert_true(s.has_battle(0))
	assert_false(s.has_battle(1))
	assert_eq(s.battle_ids(), PackedInt64Array([0]))
	assert_true(s.is_planning())
	assert_false(s.is_reaction())
	assert_eq(s.turns_resolved(), 0)
	assert_eq(s.observe(0), m.observe(Perspective.of_player(ArenaMatch.HUMAN)))
	assert_not_null(s.rules_of(0))
	assert_true(m.play_turn({}))
	assert_eq(s.turns_resolved(), 1)


func test_planner_orders_stage_as_arena_orders() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var mine := int(m.run.sids["p1_0"])
	var other := int(m.run.sids["p1_1"])
	var foe := int(m.run.sids["p2_0"])
	var refused := s.submit_orders(0, [
		{"squad": mine, "type": "move", "x": 12 * Fixed.ONE, "y": 20 * Fixed.ONE},
		{"squad": other, "type": "attack", "target": foe},
		{"squad": other, "type": "withdraw"}])
	assert_eq(s.staged["p1_0"], {"type": ArenaMatch.MOVE, "x": 12, "y": 20})
	assert_eq(s.staged["p1_1"], {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_eq(refused.size(), 1, "withdraw has no arena counterpart")
	assert_eq(s.submit_orders(3, []), PackedStringArray([BattleSeat.NO_SEAT]))


func test_deployment_goes_through_the_match() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var lead := int(m.run.sids["p1_0"])
	var arc := m.deploy_arc(ArenaMatch.HUMAN)
	var foe := int(m.run.sids["p2_0"])
	var bad := s.submit_deployment(0, [{"squad": foe, "x": 0, "y": 0}])
	assert_eq(bad.size(), 1, "the foe's creature is not ours to place")
	var far := s.submit_deployment(0, [{"squad": lead, "x": 9999 * Fixed.ONE, "y": 9999 * Fixed.ONE}])
	assert_eq(far.size(), 1, "outside the arc is refused")
	assert_false(m.deploy.has("p1_0"))
	var c: Vector2 = arc["centre"]
	var ok := s.submit_deployment(0, [{"squad": lead, "x": roundi(c.x) * Fixed.ONE, "y": roundi(c.y) * Fixed.ONE}])
	assert_eq(ok, PackedStringArray(), "inside the arc lands")
	assert_eq(m.deploy.get("p1_0"), Vector2(roundi(c.x), roundi(c.y)), "the match keeps the draft")


func test_the_seat_supplies_its_own_vocabulary() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	assert_true(s.order_vocabulary() is ArenaPlan, "the arena seat plans in arena orders")
	assert_null(BattleSeat.new().order_vocabulary(), "a plain seat takes the planner's orders")
	assert_false(BattleSeat.new().end_turn())
	s.submit_orders(0, [{"squad": int(m.run.sids["p1_0"]), "type": "hold"}])
	assert_eq(s.orders.plan["p1_0"], {"type": ArenaMatch.HOLD}, "staged orders are the plan")


func test_the_seat_ends_the_turn_with_its_plan() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	s.orders.order("p1_0", {"type": ArenaMatch.HOLD})
	s.orders.set_when("p1_0", 0, {"if": "foe_in_reach", "then": "hold", "n": 0})
	assert_eq(s.orders.when_of("p1_0", 0)["if"], "foe_in_reach")
	s.orders.order("p1_0", {"type": ArenaMatch.ADVANCE})
	assert_false(s.orders.when_of("p1_0", 0).is_empty(), "a new order keeps the triggers")
	(s.orders.plan["p1_0"] as Dictionary)["maneuver"] = true
	assert_true(s.end_turn(), s.orders.error)
	assert_eq(m.turn, 1)
	assert_false((s.orders.plan["p1_0"] as Dictionary).has("maneuver"), "a maneuver is for one turn")
	assert_eq(String(s.orders.plan["p1_0"]["type"]), ArenaMatch.ADVANCE, "an order stands")
	assert_true(s.orders.plan_switch.is_empty())


func test_the_battle_screen_ends_an_arena_turn_through_the_seat() -> void:
	var m := _match()
	var screen: BattleScreen = (load("res://src/presentation/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child_autofree(screen)
	screen.seat = ArenaSeat.new(m)
	screen.end_turn()
	assert_eq(m.turn, 1, "BattleScreen.end_turn plays the arena turn")


func test_a_refused_turn_says_why() -> void:
	var p := ArenaPlan.new()
	assert_false(p.play())
	assert_false(p.error.is_empty())
	assert_eq(ArenaPlan.trigger_words("foe_winds_up", 15), "a foe winds up within 15 m")
