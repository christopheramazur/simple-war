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
