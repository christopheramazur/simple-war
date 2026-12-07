extends GutTest
## An order's judged engagement band (sw-l1su.59): an attack order may carry
## "keep" [min, max], which overrides its behaviour's keep_distance for that
## order. The squad stands anywhere inside the band, so a band past its reach
## leaves it standing out of range; a new order without one clears it.


func _match() -> ArenaMatch:
	# Glintwing: a gunboat, barrage reach 24 m. Shellguard holds and bites at 4 m.
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["shellguard"]), 5)
	assert_true(m.start(), m.error)
	return m


## Attack-move on the foe (it is not seen at the start), with `keep`: to its
## spot, or to the point `stand_m` short of it on the line from p1_0 (how
## ArenaJudgement approaches a band: engagement starts only within reach).
func _at_foe(m: ArenaMatch, keep: Array, stand_m: float = 0.0) -> Dictionary:
	var me := m._pos("p1_0")
	var at := m._pos("p2_0")
	at += (me - at).normalized() * stand_m
	return {"squad": "p1_0", "type": "attack_move", "x": roundi(at.x), "y": roundi(at.y), "keep": keep}


func _turns(m: ArenaMatch, mine: Dictionary, n: int) -> void:
	for i in n:
		var list := [ArenaMatch._read_form(mine), {"squad": "p2_0", "type": "hold"}]
		assert_true(m.run.play_next(list), "turn plays: %s" % "\n".join(m.run.errors))


func _gap(m: ArenaMatch) -> float:
	return m._pos("p1_0").distance_to(m._pos("p2_0"))


func test_a_band_past_its_reach_leaves_it_standing_out_of_range() -> void:
	var m := _match()
	_turns(m, _at_foe(m, [30, 34], 32.0), 9)
	var d := _gap(m)
	assert_between(d, 29.0, 35.5, "it stands inside its judged band (%.1f m)" % d)
	assert_eq(m.creature("p2_0")["hp"], m.creature("p2_0")["hp_max"], "out of reach, it never lands a hit")


func test_a_band_inside_its_reach_lets_it_fire_from_the_band() -> void:
	var m := _match()
	_turns(m, _at_foe(m, [17, 22]), 9)
	var d := _gap(m)
	assert_between(d, 16.0, 24.0, "it keeps to its band (%.1f m)" % d)
	assert_lt(m.creature("p2_0")["hp"], m.creature("p2_0")["hp_max"], "in reach, it hits from the band")


func test_the_band_is_stored_hashed_and_cleared_by_the_next_order() -> void:
	var m := _match()
	var sid: int = m.run.sids["p1_0"]
	var before := m.run.state.state_hash_hex()
	_turns(m, _at_foe(m, [17, 22]), 1)
	assert_true(m.run.state.order_keep.has(sid), "the order's band is kept")
	assert_eq((m.run.state.order_keep[sid] as PackedInt64Array)[1], 22 * Fixed.ONE)
	assert_true(m.run.state.state_hash_hex() != before)
	_turns(m, {"squad": "p1_0", "type": "hold"}, 1)
	assert_false(m.run.state.order_keep.has(sid), "an order without a band clears it")


func test_a_bad_band_is_refused() -> void:
	var m := _match()
	var sid: int = m.run.sids["p1_0"]
	var tid: int = m.run.sids["p2_0"]
	var st := m.run.state
	assert_ne(BattleOrders.validate(st, 1, {"squad": sid, "type": "hold", "keep": [0, Fixed.ONE]}), "", "only attack orders")
	assert_ne(BattleOrders.validate(st, 1, {"squad": sid, "type": "attack", "target": tid, "keep": [5 * Fixed.ONE, Fixed.ONE]}), "", "min above max")
	assert_ne(BattleOrders.validate(st, 1, {"squad": sid, "type": "attack", "target": tid, "keep": [0, -1]}), "", "no max")
	assert_eq(BattleOrders.validate(st, 1, {"squad": sid, "type": "attack_move", "x": 50 * Fixed.ONE, "y": 40 * Fixed.ONE,
		"keep": [-1, 20 * Fixed.ONE]}), "", "no min is fine")
