extends GutTest
## Intent orders (sw-l1su.95.1, BattleIntents): engage, advance, high ground
## and guard are BattleOrders kinds any battle takes. Each resolves against the
## state into a basic order; a session accepts and applies them; the Creature
## Arena's planning kinds give the same orders through them.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session(scenario: String) -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, scenario, 11)
	assert_not_null(s, "%s compiles" % scenario)
	return s


func _squads(s: BattleSession, player: int) -> Array[int]:
	var out: Array[int] = []
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player:
			out.append(s.state.squads.id_at(row))
	return out


func _place(s: BattleSession, sid: int, x: int, y: int) -> void:
	BattleDeploy.place(s.state, sid, x * ONE, y * ONE, 0,
		PackedInt64Array([0, 0, Fixed.from_int(s.state.rules.width), Fixed.from_int(s.state.rules.height)]))
	Centroids.update(s.state)


func _arena() -> BattleSession:
	var s := _session("arena_format_2v2")
	for p: int in [1, 2]:
		var i := 0
		for sid in _squads(s, p):
			i += 1
			s.state.squads.set_value(sid, &"slot", i)
	s.state.deploying = false
	return s


func test_the_arena_formats_let_handlers_see_the_field() -> void:
	assert_true(_arena().rules.handlers_see_field, "an arena format watches the whole field")
	assert_false(_session("duel_crossroads").rules.handlers_see_field, "a core battle does not")


func test_advance_attack_moves_on_the_nearest_foe() -> void:
	var s := _arena()
	var me := _squads(s, 1)[0]
	var far := _squads(s, 2)[0]
	var near := _squads(s, 2)[1]
	_place(s, me, 20, 40)
	_place(s, far, 90, 40)
	_place(s, near, 50, 30)
	var o: Dictionary = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "advance", "run": true})
	var row := s.state.squads.row_of(near)
	assert_eq(o["type"], "attack_move")
	assert_eq([o["x"], o["y"]], [s.state.squads.cx[row], s.state.squads.cy[row]], "on the nearest foe")
	assert_true(o["run"], "the order's other fields ride along")
	assert_eq(BattleOrders.validate(s.state, 1, {"squad": me, "type": "advance"}), "", "a valid order")


func test_engage_attacks_a_named_foe_and_falls_back_to_the_nearest() -> void:
	var s := _arena()
	var me := _squads(s, 1)[0]
	var a := _squads(s, 2)[0]
	var b := _squads(s, 2)[1]
	_place(s, me, 20, 40)
	_place(s, a, 26, 40)
	_place(s, b, 30, 46)
	for sid in [a, b]:
		s.state.squads.set_value(sid, &"seen_by", BattleSquads.bit(1))
	assert_eq(BattleOrders.validate(s.state, 1, {"squad": me, "type": "attack", "target": b}), "", "b can be attacked")
	var o: Dictionary = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "engage", "target": b})
	assert_eq([o["type"], o.get("target")], ["attack", b], "the named foe")
	o = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "engage"})
	assert_eq([o["type"], o.get("target")], ["attack", a], "no target: the nearest")
	o = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "engage", "target": _squads(s, 1)[1]})
	assert_eq(o.get("target"), a, "an ally is no target: the nearest foe")


func test_engage_on_a_foe_not_seen_attack_moves_on_it_when_handlers_see_the_field() -> void:
	var s := _arena()
	var me := _squads(s, 1)[0]
	var foe := _squads(s, 2)[0]
	_place(s, me, 10, 40)
	_place(s, foe, 110, 40)
	var row := s.state.squads.row_of(foe)
	s.state.squads.set_value(foe, &"seen_by", 0)
	var o: Dictionary = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "engage", "target": foe})
	assert_eq(o["type"], "attack_move", "unseen: it closes in")
	assert_eq([o["x"], o["y"]], [s.state.squads.cx[row], s.state.squads.cy[row]])


func test_without_the_field_in_sight_an_intent_only_aims_at_foes_its_side_sees() -> void:
	var s := _arena()
	s.rules.handlers_see_field = false
	var me := _squads(s, 1)[0]
	_place(s, me, 10, 40)
	for sid in _squads(s, 2):
		s.state.squads.set_value(sid, &"seen_by", 0)
	var o: Dictionary = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "engage", "target": _squads(s, 2)[0]})
	assert_eq(o["type"], "hold", "no foe it knows of: it holds")
	o = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "advance"})
	assert_eq([o["x"], o["y"]], [Fixed.from_int(s.rules.width) / 2, Fixed.from_int(s.rules.height) / 2], "advance: the field's centre")


func test_guard_goes_to_the_ally_and_high_ground_to_the_top_level() -> void:
	var s := _arena()
	var me := _squads(s, 1)[0]
	var ally := _squads(s, 1)[1]
	_place(s, me, 10, 20)
	_place(s, ally, 14, 60)
	var o: Dictionary = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "guard", "target": ally})
	var row := s.state.squads.row_of(ally)
	assert_eq([o["type"], o["x"], o["y"]], ["attack_move", s.state.squads.cx[row], s.state.squads.cy[row]])
	o = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "guard", "target": _squads(s, 2)[0]})
	var mine := s.state.squads.row_of(me)
	assert_eq([o["x"], o["y"]], [s.state.squads.cx[mine], s.state.squads.cy[mine]], "a foe is no ward: it guards its own spot")
	o = BattleIntents.resolve(s.state, 1, {"squad": me, "type": "high_ground"})
	var top := 0
	for v in s.rules.elev:
		top = maxi(top, v)
	assert_gt(top, 0, "the vale has a plateau")
	assert_eq(o["type"], "move")
	assert_eq(Elevation.level_at(s.rules, o["x"], o["y"]), top, "a cell of the top level")


func test_a_session_takes_intents_and_logs_them_as_given() -> void:
	var s := _arena()
	var me := _squads(s, 1)[0]
	var errs := s.submit_orders(1, [{"squad": me, "type": "advance"}, {"squad": _squads(s, 1)[1], "type": "fly"}])
	assert_eq(errs.size(), 1, "the unknown kind is refused, the intent kept: %s" % [errs])
	assert_eq(s.input_log[-1]["payload"][0]["type"], "advance", "the log keeps the intent, resolved at Reveal")
	var st := s.state.clone()
	assert_eq(BattleOrders.apply(st, 1, [{"squad": me, "type": "advance"}]).size(), 0)
	assert_eq(st.squads.order[st.squads.row_of(me)], BattleSquads.Order.ATTACK_MOVE, "applied as an attack-move")


func test_an_arena_match_gives_the_same_order_through_the_intent() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["shellguard"]), 5)
	assert_true(m.start(), m.error)
	var e := m.order_book().order(ArenaMatch.HUMAN, "p1_0", {"type": ArenaMatch.ADVANCE})
	var foe := m.pos("p2_0")
	assert_eq([e["type"], e["x"], e["y"]], ["attack_move", roundi(foe.x), roundi(foe.y)], "advance: on the foe, in whole metres")
	e = m.order_book().order(ArenaMatch.HUMAN, "p1_0", {"type": ArenaMatch.AUTO})
	assert_true(e["type"] in ["attack", "attack_move"], "fighting freely engages")
