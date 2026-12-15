extends GutTest
## Order checks any battle makes (sw-4upn.3): BattleOrders.checked and
## BattleSession.check_order resolve intents and give the refusal, a refused
## fall-back holds, and the "use" intent (BattleIntents.USE) closes in on,
## fights or holds as the Creature Arena's use order always did.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _core() -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 11)
	assert_not_null(s, "duel_crossroads compiles")
	return s


func _first(s: BattleSession, player: int) -> int:
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player:
			return s.state.squads.id_at(row)
	return -1


func _match(mine: Array, theirs: Array) -> ArenaMatch:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(mine), PackedStringArray(theirs), 3)
	assert_true(m.start(), m.error)
	return m


func test_a_core_battle_checks_an_order_and_says_why() -> void:
	var s := _core()
	var me := _first(s, 1)
	var foe := _first(s, 2)
	var ok := s.check_order(1, {"squad": me, "type": "hold"})
	assert_eq(String(ok["why"]), "")
	assert_eq(ok["order"], {"squad": me, "type": "hold"}, "a basic order is taken as given")
	var theirs := s.check_order(1, {"squad": foe, "type": "hold"})
	assert_eq(String(theirs["why"]), "not your squad")
	assert_eq(theirs["order"], {}, "a refused order gives none")
	var adv := s.check_order(1, {"squad": me, "type": BattleIntents.ADVANCE})
	assert_eq(String(adv["why"]), "")
	assert_eq(String(adv["order"]["type"]), "attack_move", "an intent comes back as the basic order it stands for")
	assert_eq(s.check_order(9, {"squad": me, "type": "hold"})["why"], "unknown player")


func test_a_refused_fall_back_holds() -> void:
	var s := _core()
	var me := _first(s, 1)
	var fb := BattleOrders.checked(s.state, 1, {"squad": me, "type": "fall_back"})
	assert_eq(String(fb["why"]), "")
	assert_eq(String(fb["order"]["type"]), "fall_back", "a fall-back the battle takes stays one")
	var gone := BattleOrders.checked(s.state, 1, {"squad": 99999, "type": "fall_back"})
	assert_eq(String(gone["why"]), "unknown squad", "the hold's refusal is the one reported")


func test_the_use_intent_closes_in_when_out_of_range() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var st := m.run.state
	var me: int = m.run.sids["p1_0"]
	var foe: int = m.run.sids["p2_0"]
	var row := st.squads.row_of(me)
	# A point burst aimed where the foe stands (as the arena aims it).
	var frow := st.squads.row_of(foe)
	var at := {"id": "flare_burst", "x": roundi(float(st.squads.cx[frow]) / ONE) * ONE, "y": roundi(float(st.squads.cy[frow]) / ONE) * ONE}
	var o := {"squad": me, "type": BattleIntents.USE, "ability": at, "target": foe}
	var reach := BattleIntents.use_reach(st, row, o)
	assert_true(reach["status"] in [OrderReach.APPROACH, OrderReach.FAR], String(reach["status"]))
	var basic: Dictionary = BattleIntents.resolve(st, 1, o)
	if reach["status"] == OrderReach.APPROACH:
		var stand: Vector2 = reach["stand"]
		assert_eq([basic["type"], basic["x"], basic["y"]], ["attack_move", roundi(stand.x) * ONE, roundi(stand.y) * ONE],
			"hostile: attack-moves to the stand point in whole metres")
		var calm := o.duplicate(true)
		calm["hostile"] = false
		assert_eq(String(BattleIntents.resolve(st, 1, calm)["type"]), "move", "not hostile: walks there")
	else:
		assert_true(basic["type"] in ["attack", "attack_move"], "too far to close in: it engages the foe it is aimed at")
	assert_eq(BattleOrders.validate(st, 1, o), "", "any battle takes the use intent")


func test_the_use_intent_holds_with_nothing_to_aim_at() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var st := m.run.state
	var me: int = m.run.sids["p1_0"]
	var none: Variant = BattleIntents.resolve(st, 1, {"squad": me, "type": BattleIntents.USE, "ability": {}})
	assert_eq(none, {"squad": me, "type": "hold"}, "no ability named: hold")
	var unknown: Variant = BattleIntents.resolve(st, 1, {"squad": me, "type": BattleIntents.USE, "ability": {"id": "no_such"}, "target": m.run.sids["p2_0"]})
	assert_eq(String(unknown["type"]), "hold", "an ability it lacks: hold")


func test_the_arena_use_order_is_the_use_intent() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	var use := {"id": "flare_burst", "target": "p2_0"}
	var e := m.order_book().order(ArenaMatch.HUMAN, "p1_0", {"type": ArenaMatch.USE, "ability": use})
	var chk := m.moves().use_check("p1_0", use)
	assert_false(e.is_empty(), "the order is given")
	if chk["status"] == OrderReach.APPROACH:
		var stand: Vector2 = chk["stand"]
		assert_eq([e["type"], e["x"], e["y"]], ["attack_move", roundi(stand.x), roundi(stand.y)], "the entry closes in, in metres")
	else:
		assert_true(e["type"] in ["attack", "attack_move", "hold"], String(e["type"]))
	assert_eq(e["squad"], "p1_0", "entries keep creature keys")
