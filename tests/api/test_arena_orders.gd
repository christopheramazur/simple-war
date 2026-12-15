extends GutTest
## Creature Arena command semantics (docs/design/arena/12): approach-then-cast
## and the feasibility of an ability's aim (sw-l1su.100), and orderable
## archetype maneuvers (sw-l1su.98).


func _match(mine: Array, theirs: Array, fmt: String = "format_1v1", seed_number: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	assert_true(m.start(), m.error)
	return m


func _row(m: ArenaMatch, key: String) -> int:
	return m.run.state.squads.row_of(m.run.sids[key])


func test_use_check_reads_only_the_positions_and_range_now() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var chk := m.moves().use_check("p1_0", {"id": "flare_burst", "target": "p2_0"})
	var d := m._pos("p1_0").distance_to(m._pos("p2_0"))
	assert_almost_eq(float(chk["dist_m"]), d, 0.2, "the distance between them now")
	assert_eq(float(chk["range_m"]), 14.0)
	assert_gt(d, 14.0, "out of range at the start")
	assert_true(chk["status"] in [OrderReach.APPROACH, OrderReach.FAR], String(chk["status"]))
	assert_eq(bool(chk["ok"]), chk["status"] == OrderReach.APPROACH)
	assert_gt(float(chk["move_m"]), 0.0)
	if chk["status"] == OrderReach.APPROACH:
		assert_string_contains(String(chk["text"]), "closes")
		var stand: Vector2 = chk["stand"]
		assert_lt(stand.distance_to(m._pos("p2_0")), 14.0, "the approach stops inside its range")
	# The same answer whatever the opponent plans: nothing of the match moved.
	assert_eq(m.moves().use_check("p1_0", {"id": "flare_burst", "target": "p2_0"}), chk)
	var self_use := m.moves().use_check("p2_0", {"id": String(m.moves().ability("p2_0")["id"]), "target": ""})
	assert_true(self_use["ok"], "a self ability can go: %s" % [self_use])


func test_use_check_says_why_an_ability_is_not_ready() -> void:
	var m := _match(["shellguard"], ["cindermole"])
	var id := String(m.moves().ability("p1_0")["id"])
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"id": id, "target": ""}}}), m.error)
	var chk := m.moves().use_check("p1_0", {"id": id, "target": ""})
	assert_eq(chk["status"], OrderReach.NOT_READY)
	assert_false(chk["ok"])
	assert_false(String(chk["text"]).is_empty())


func test_a_use_order_closes_in_and_casts_once_in_range() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var start := m._pos("p1_0").distance_to(m._pos("p2_0"))
	var fired := false
	for t in 4:
		var o := {"type": ArenaMatch.USE, "ability": {"id": "flare_burst", "target": "p2_0", "approach": true}}
		var e: Dictionary = m.reading("p1_0", o)["entry"]
		assert_false(e.is_empty(), "the order is given")
		assert_true(m.play_turn({"p1_0": o}), m.error)
		for ev: SimEvent in m.run.state.turn_log:
			fired = fired or (ev.type == &"ability_used" and String(ev.data["ability"]) == "flare_burst" and int(ev.data["squad"]) == m.run.sids["p1_0"])
		if fired or m.is_over():
			break
	assert_lt(m._pos("p1_0").distance_to(m._pos("p2_0")), start, "it closed in")
	assert_true(fired, "the burst went off once it was in range")


func test_an_approach_use_waits_as_a_pending_cast_in_the_sim() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var st := m.run.state
	var row := _row(m, "p1_0")
	var far := m._pos("p2_0")
	var use := {"id": "flare_burst", "x": roundi(far.x) * Fixed.ONE, "y": roundi(far.y) * Fixed.ONE}
	assert_eq(Abilities.validate_use(st, row, use), Abilities.OUT_OF_RANGE, "out of range without approach")
	use["approach"] = true
	assert_eq(Abilities.validate_use(st, row, use), "", "accepted with approach")
	use["approach"] = 1
	assert_ne(Abilities.validate_use(st, row, use), "", "approach must be a bool")
	use["approach"] = true
	var sid: int = m.run.sids["p1_0"]
	var o := {"squad": sid, "type": "hold", "abilities": [use]}
	assert_eq(BattleOrders.apply(st, ArenaMatch.HUMAN, [o]), PackedStringArray())
	assert_true(st.pending_casts.has(sid), "kept as a pending cast")
	var c := st.clone()
	assert_true(c.pending_casts.has(sid), "saved with the state")
	assert_eq(c.state_hash(), st.state_hash())
	# A new order replaces it.
	BattleOrders.apply(st, ArenaMatch.HUMAN, [{"squad": sid, "type": "hold"}])
	assert_false(st.pending_casts.has(sid))


func test_an_ordered_maneuver_is_used_and_a_held_back_one_is_not() -> void:
	var m := _match(["shellguard"], ["cindermole"])
	var man := m.moves().maneuver("p1_0")
	assert_false(man.is_empty(), "it has an archetype maneuver")
	assert_true(String(man["id"]) in ["dodge", "dash", "charge", "brace"], String(man["id"]))
	assert_true(man["maneuver"])
	assert_true(man["ready"])
	var rd := m.reading("p1_0", {"type": ArenaMatch.HOLD, "maneuver": true})
	assert_eq(String(rd["maneuver"]), String(man["id"]), "ordered: used now")
	assert_true(Array(rd["why"]).any(func(w: String) -> bool: return w.contains("ordered")))
	rd = m.reading("p1_0", {"type": ArenaMatch.HOLD, "maneuver": false})
	assert_eq(String(rd["maneuver"]), "", "held back")
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "maneuver": true}}), m.error)
	assert_false(m.moves().maneuver("p1_0")["ready"], "it cools down after use")


func test_dash_and_charge_are_maneuvers_that_move() -> void:
	var t := BattleCatalog.arena().loader.templates
	var seen := {}
	for id: String in BattleCatalog.arena().roster():
		var m := _match([id], ["shellguard"])
		var man := m.moves().maneuver("p1_0")
		if man.is_empty():
			continue
		seen[man["id"]] = man["moves"]
		if seen.size() == 4:
			break
	for id: String in seen:
		assert_eq(bool(seen[id]), id in ["dash", "charge"], "%s moves: %s" % [id, seen[id]])
	assert_true(t.has("dash"))
