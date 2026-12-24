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


func test_the_vocabulary_builds_rings_and_resolves_keys() -> void:
	var m := _match()
	var v: ArenaPlan = ArenaSeat.new(m).order_vocabulary()
	var own := v.ring("p1_0", "p1_0")
	assert_eq(own.size(), ArenaPlan.SLOTS)
	assert_eq(own[ArenaPlan.SLOT_SOUTH]["act"], {"order": {"type": ArenaMatch.HOLD}})
	var at_foe := v.ring("p1_0", "p2_0")
	assert_eq(at_foe[ArenaPlan.SLOT_MAIN]["act"], {"order": {"type": ArenaMatch.ATTACK, "target": "p2_0"}})
	assert_eq(v.ring("p1_0", ""), [], "no target, no point: no ring")
	assert_eq(v.ring_title("p1_0", ""), "cindermole → here")
	assert_eq(v.key_act(&"hold", 0, "", "", Vector2.ZERO, false), {"key": "p1_0", "act": {"order": {"type": ArenaMatch.HOLD}}},
		"none selected: the first on the field")
	assert_eq(v.key_act(&"select", 1, "", "", Vector2.ZERO, false), {"pick": "p1_1"})
	assert_eq(v.key_act(&"attack", 0, "p1_1", "p2_0", Vector2.ZERO, true)["act"],
		{"order": {"type": ArenaMatch.ATTACK, "target": "p2_0"}}, "quick cast on the foe under the pointer")
	assert_eq(v.key_act(&"attack", 0, "p1_1", "p2_0", Vector2.ZERO, false)["act"], {"aim": {"kind": "attack"}},
		"not hovering: the next click is armed")
	assert_eq(v.drag_act("p1_0", "p1_1", Vector2.ZERO), {"order": {"type": ArenaMatch.GUARD, "target": "p1_1"}})


func test_the_battle_screen_opens_a_vocabulary_ring_and_sends_the_act_up() -> void:
	var m := _match()
	var screen := BattleScreen.new()
	screen.seat = ArenaSeat.new(m)
	add_child_autofree(screen)
	screen.add_child(screen.radial)
	autofree(screen.orders_box)
	autofree(screen.reactions_box)
	assert_true(screen.open_creature_ring("p1_0", "p1_0", null, Vector2(100, 100)), "a creature's own ring opens")
	assert_true(screen.radial.is_open())
	watch_signals(screen)
	screen.radial.picked.emit(ArenaPlan.SLOT_SOUTH)
	assert_signal_emitted_with_parameters(screen, "creature_acted", ["p1_0", {"order": {"type": ArenaMatch.HOLD}}])
	(screen.seat.order_vocabulary() as ArenaPlan).key_pressed.emit(&"hold", 0)
	assert_signal_emitted_with_parameters(screen, "creature_key", [&"hold", 0])
	var plain := BattleScreen.new()
	plain.seat = BattleSeat.new()
	add_child_autofree(plain)
	autofree(plain.orders_box)
	autofree(plain.reactions_box)
	autofree(plain.radial)
	assert_false(plain.open_creature_ring("p1_0", "p1_0", null, Vector2.ZERO), "a seat without a vocabulary has no rings")
