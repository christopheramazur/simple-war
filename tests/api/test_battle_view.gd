extends GutTest
## BattleView (sw-4upn.2): what one seat of a Creature Arena battle may see,
## the only thing ArenaAI and ArenaJudgement decide from. Foes count only as
## the seat knows them (BattleIntents.knows), so a decision cannot reach an
## unseen foe's true position (sw-5e4v) unless the format lets handlers watch
## the whole field, as the arena formats do.


func _match(mine: Array, theirs: Array, fmt: String = "format_2v2") -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), 4)
	m.playback = false
	assert_true(m.start(), m.error)
	return m


## Hides `player`'s foes from it: no handler watch, and none of its side sees them.
func _fog(m: ArenaMatch) -> void:
	m.run.state.rules.handlers_see_field = false
	for key: String in m.run.sids:
		if key.begins_with("p2_"):
			m.run.state.squads.set_value(m.run.sids[key], &"seen_by", 0)


func test_the_arena_formats_let_a_seat_know_every_foe_on_the_field() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	assert_true(m.run.state.rules.handlers_see_field, "arena formats: handlers watch the field (GDD 02)")
	var v := m.view(ArenaMatch.HUMAN)
	assert_eq(v.player, ArenaMatch.HUMAN)
	assert_eq(v.foe, ArenaMatch.AI)
	var keys := v.foes_on_field().map(func(c: Dictionary) -> String: return c["key"])
	assert_eq(keys, ["p2_0", "p2_1"], "both foes on the field")
	assert_true(v.knows("p2_0"))
	assert_eq(v.nearest_foe_m("p1_0"), minf(m._pos("p1_0").distance_to(m._pos("p2_0")), m._pos("p1_0").distance_to(m._pos("p2_1"))))
	assert_eq(v.own_on_field().size(), 2, "its own creatures on the field")


func test_without_the_field_in_sight_unseen_foes_are_not_in_the_view() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	_fog(m)
	var v := m.view(ArenaMatch.HUMAN)
	assert_true(v.foes_on_field().is_empty(), "no foe it knows of")
	assert_false(v.knows("p2_0"))
	assert_false(bool(v.creature("p2_0")["on_field"]), "an unseen foe reads as off the field")
	assert_true(bool(v.creature("p2_0").get("unseen", false)))
	assert_eq(v.nearest_foe_m("p1_0"), INF)
	assert_true(bool(v.creature("p1_0")["on_field"]), "its own creatures stay in full")
	# One foe seen by the human's side comes back into the view.
	m.run.state.squads.set_value(m.run.sids["p2_1"], &"seen_by", BattleSquads.bit(ArenaMatch.HUMAN))
	v = m.view(ArenaMatch.HUMAN)
	assert_eq(v.foes_on_field().map(func(c: Dictionary) -> String: return c["key"]), ["p2_1"])
	# The other seat's view is its own: it still knows the human's creatures
	# only as its side sees them.
	assert_eq(m.view(ArenaMatch.AI).player, ArenaMatch.AI)


func test_a_landing_is_public_even_unseen() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	_fog(m)
	var st := m.run.state
	var row := st.squads.row_of(m.run.sids["p2_1"])
	var act: PackedInt64Array = st.squads.take_column(&"act_tick")
	act[row] = st.tick + 20
	st.squads.put_column(&"act_tick", act)
	var v := m.view(ArenaMatch.HUMAN)
	assert_eq(v.landing_foes().map(func(c: Dictionary) -> String: return c["key"]), ["p2_1"])
	assert_eq(v.foes_on_field(true).size(), 1, "with landings")
	assert_true(v.foes_on_field().is_empty(), "without")


func test_judgement_cannot_aim_at_a_foe_its_seat_does_not_know() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var seen := ArenaJudgement.judge(m.view(ArenaMatch.HUMAN), "p1_0", {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_eq(String(seen["target"]), "p2_0", "a known foe: the handler's target")
	_fog(m)
	var rd := ArenaJudgement.judge(m.view(ArenaMatch.HUMAN), "p1_0", {"type": ArenaMatch.ATTACK, "target": "p2_0"})
	assert_eq(String(rd["target"]), "", "no foe it knows of to go for")
	var e: Dictionary = rd["entry"]
	assert_ne(String(e.get("target", "")), "p2_0", "the entry does not aim at the unseen foe")
	assert_false(e.has("x") and Vector2(float(e["x"]), float(e["y"])).distance_to(m._pos("p2_0")) < 1.0,
		"nor at where it really stands")
	# The doctrine's choices see the same: no foe, no ground, no field matchup.
	var v := m.view(ArenaMatch.HUMAN)
	assert_eq(ArenaAI.field_matchup(v, "p1_0", ArenaAI.chart()), 0.0, "no foes on the field it knows of")
	assert_eq(ArenaAI.burst_point(v, "p1_0", "p1_1", 5.0, 30.0), m._pos("p1_1"), "nothing to centre a burst on")


func test_a_view_changes_nothing() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var before := m.run.state.state_hash_hex()
	var v := m.view(ArenaMatch.AI)
	ArenaJudgement.judge(v, "p2_0", {"type": ArenaMatch.AUTO})
	ArenaAI.plan_switch(v)
	ArenaAI.order_for(v, "p2_0")
	assert_eq(m.run.state.state_hash_hex(), before, "judging from a view leaves the battle as it was")
	assert_true(m.insistence.is_empty(), "the match keeps insistence itself (ArenaMatch._remember)")
