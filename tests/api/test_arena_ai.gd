extends GutTest
## The arena AI handler's choices (ArenaAI; sw-l1su.104, .78, .79, .35):
## loadouts from the move library, leads at preview, the landing-window
## target and the matchup switch, all from the handler_ai doctrine.

const C_SHEET := ["twilmantle", "bouldergrudge", "slagbellow", "thistleward", "flarewing", "breezeling"]
const FAST := ["cindermole", "sparkhound", "flarewing", "breezeling", "cindermole", "sparkhound"]


func _match(mine: Array, theirs: Array, fmt: String = "format_2v2", seed_number: int = 4) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	m.playback = false
	assert_true(m.start(), m.error)
	return m


func _row(m: ArenaMatch, key: String) -> int:
	return m.run.state.squads.row_of(m.run.sids[key])


func test_the_doctrine_is_data_with_format_overrides() -> void:
	var d := ArenaAI.doctrine("format_2v2")
	assert_eq(int(d["switch"]["below_pct_delta"]), 0)
	assert_eq(int(ArenaAI.doctrine("format_1v1")["switch"]["matchup_below_pm"]), -2500, "1v1 swaps for matchup only when badly behind (sw-l1su.79)")
	assert_true((d["loadout"]["classes"] as Dictionary).has("damage"))


func test_the_ai_loadout_is_learnable_ordered_and_deterministic() -> void:
	var foes := PackedStringArray(["mossbound", "tidewisp"])
	for cid: String in ["cindermole", "tidewisp", "twilmantle", "bouldergrudge", "mossbound"]:
		var lo := ArenaAI.pick_loadout(cid, foes, 2, "format_2v2")
		assert_between(lo.size(), 1, DataSchema.LOADOUT_MAX, cid)
		var known := BattleCatalog.arena().learnable(cid)
		var seen := {}
		for id in lo:
			assert_true(known.has(id), "%s can learn %s" % [cid, id])
			assert_false(seen.has(id), "no move twice")
			seen[id] = true
		assert_eq(lo, ArenaAI.pick_loadout(cid, foes, 2, "format_2v2"), "deterministic")
		# Its own abilities first in their order, then library moves in cast
		# order (no damaging move before a conditional call).
		var doc := ArenaAI.doctrine("format_2v2")
		var order: Array = doc["loadout"]["cast_order"]
		var own: Array = BattleCatalog.arena().loader.templates.values_of(cid).get("abilities", [])
		var last_own := -1
		var last := -1
		var library := false
		for id in lo:
			if own.has(id):
				assert_false(library, "%s: own %s before the library moves" % [cid, id])
				assert_gt(own.find(id), last_own, "%s: own abilities in their order" % cid)
				last_own = own.find(id)
				continue
			library = true
			var r := order.find(ArenaAI.ability_class(id, doc))
			assert_true(r >= last, "%s: %s is in cast order" % [cid, id])
			last = r


func test_a_sweeper_brings_damage_that_hits_the_foe_sheet() -> void:
	var lo := ArenaAI.pick_loadout("cindermole", PackedStringArray(["mossbound", "mossbound"]), 2, "format_2v2")
	var doc := ArenaAI.doctrine("format_2v2")
	var damage := 0
	for id in lo:
		if ArenaAI.ability_class(id, doc) == "damage":
			damage += 1
	assert_gt(damage, 0, "a sweeper against a weak foe brings damage: %s" % [lo])


func test_a_random_loadout_is_drawn_by_the_seed() -> void:
	var a := ArenaAI.random_loadout("cindermole", 3, "p1_0")
	assert_eq(a.size(), DataSchema.LOADOUT_MAX)
	assert_eq(a, ArenaAI.random_loadout("cindermole", 3, "p1_0"))
	for id in a:
		assert_true(BattleCatalog.arena().learnable("cindermole").has(id))


func test_leads_read_the_foe_sheet_and_keep_the_inversion_with_slow_partners() -> void:
	var t := BattleCatalog.arena().loader.templates
	var vs_fast := ArenaAI.pick_leads(PackedStringArray(C_SHEET), PackedStringArray(FAST), 2, "format_2v2")
	assert_eq(vs_fast.size(), C_SHEET.size())
	for c: String in C_SHEET:
		assert_true(vs_fast.has(c), "a reordering of the same sheet")
	assert_eq(vs_fast, ArenaAI.pick_leads(PackedStringArray(C_SHEET), PackedStringArray(FAST), 2, "format_2v2"))
	# Against a fast sheet, Short Hours (Twilmantle) leads, and not beside a
	# fast creature its own field would slow.
	assert_true(vs_fast.slice(0, 2).has("twilmantle"), "the inversion leads against fast foes: %s" % [vs_fast])
	for c in vs_fast.slice(0, 2):
		assert_ne(String(t.values_of(c).get("pace", "")), "fast", "no fast partner inside its own Short Hours: %s" % [vs_fast])


func test_leads_ignore_the_foe_sheet_order() -> void:
	var foes := PackedStringArray(FAST)
	var rev := foes.duplicate()
	rev.reverse()
	assert_eq(ArenaAI.pick_leads(PackedStringArray(C_SHEET), foes, 2), ArenaAI.pick_leads(PackedStringArray(C_SHEET), rev, 2))


func test_prepare_ai_sets_leads_and_loadouts_and_the_match_replays() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(FAST), PackedStringArray(C_SHEET), 5)
	m.playback = false
	m.autoplay = true
	m.turn_limit = 3
	assert_eq(m.prepare_ai(ArenaMatch.AI), "")
	assert_eq(m.prepare_ai(ArenaMatch.HUMAN, ArenaAI.RANDOM, false), "")
	assert_true(m.start(), m.error)
	assert_true((m.teams[ArenaMatch.AI] as PackedStringArray).slice(0, 2).has("twilmantle"))
	for k: String in m.keys[ArenaMatch.AI]:
		assert_false(m.loadout(k).is_empty(), k)
		assert_true(m.loadouts.has(k), "an AI loadout for %s" % k)
	while not m.is_over():
		assert_true(m.play_turn({}), m.error)
	var once := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(m)), WorkshopScenario.BASE, true)
	assert_eq(once.final_hash, m.run.final_hash, "a match with AI loadouts and leads replays from its scenario")


func test_a_foe_still_landing_within_reach_is_fought_first() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var st := m.run.state
	var at := m.pos("p1_0") + Vector2(4, 0)
	BattleDeploy.place(st, m.run.sids["p2_1"], roundi(at.x) * Fixed.ONE, roundi(at.y) * Fixed.ONE, 0,
		PackedInt64Array([0, 0, Fixed.from_int(m.run.rules.width), Fixed.from_int(m.run.rules.height)]))
	Centroids.update(st)
	assert_eq(ArenaAI.landing_target(m.view(ArenaMatch.HUMAN), "p1_0"), "", "no one is landing")
	var act: PackedInt64Array = st.squads.take_column(&"act_tick")
	act[_row(m, "p2_1")] = st.tick + 20
	st.squads.put_column(&"act_tick", act)
	var far := false
	assert_eq(ArenaAI.landing_target(m.view(ArenaMatch.HUMAN), "p1_0"), "" if far else "p2_1")
	# Landed in the turn just played (it already acts): still the window.
	act[_row(m, "p2_1")] = st.tick
	st.squads.put_column(&"act_tick", act)
	var sw: PackedInt64Array = st.squads.take_column(&"switched_turn")
	sw[_row(m, "p2_1")] = st.turn
	st.squads.put_column(&"switched_turn", sw)
	assert_eq(ArenaAI.landing_target(m.view(ArenaMatch.HUMAN), "p1_0"), "" if far else "p2_1")


func test_a_creature_that_balked_guards_an_ally_and_a_drilled_one_is_held_to_its_order() -> void:
	var m := _match(["tidewisp", "mossbound"], ["cindermole", "sparkhound"])
	assert_eq(ArenaAI.order_for(m.view(ArenaMatch.HUMAN), "p1_0"), {"type": ArenaMatch.AUTO}, "fights freely by default")
	m.readings["p1_0"] = {"obey": "balks"}
	var o := ArenaAI.order_for(m.view(ArenaMatch.HUMAN), "p1_0")
	var t := BattleCatalog.arena().loader.templates
	if int(t.values_of("tidewisp").get("training", 3)) <= int(ArenaAI.doctrine(m.format_id)["temperament"]["guard_max_training"]):
		assert_eq(o, {"type": ArenaMatch.GUARD, "target": "p1_1"}, "after a balk it guards its ally")
	else:
		assert_eq(o, {"type": ArenaMatch.AUTO}, "a drilled creature is held to its order")
	assert_true(m.play_turn({}), m.error)


func test_a_creature_losing_its_matchup_is_switched_for_one_that_wins_it() -> void:
	var m := _match(["cindermole", "cindermole"], ["tidewisp", "tidewisp", "sparkhound"])
	var sw := ArenaAI.plan_switch(m.view(ArenaMatch.AI))
	assert_eq(String(sw.get("why", "")), "matchup", "tide against ember is a losing matchup (the arena chart)")
	assert_eq(String(sw.get("in", "")), "p2_2", "the volt creature wins it")
	assert_true(ArenaAI.plan_switch(m.view(ArenaMatch.HUMAN)).is_empty(), "the winning side keeps its creatures")


func test_a_time_field_is_held_when_it_would_help_the_foe() -> void:
	# Short Hours speeds slow creatures and slows fast ones, of either side
	# (sw-l1su.115): Twilmantle beside a fast partner holds it against two
	# slow foes, and casts it against two fast ones.
	var slow := _match(["twilmantle", "flarewing"], ["cragbulk", "thistleward"])
	assert_false(ArenaAI.field_worth(slow.view(ArenaMatch.HUMAN), "p1_0", "short_hours"), "held against slow foes")
	var fast := _match(["twilmantle", "bouldergrudge"], ["flarewing", "sparkhound"])
	assert_true(ArenaAI.field_worth(fast.view(ArenaMatch.HUMAN), "p1_0", "short_hours"), "cast against fast foes")


func _put(m: ArenaMatch, key: String, at: Vector2) -> void:
	BattleDeploy.place(m.run.state, m.run.sids[key], roundi(at.x) * Fixed.ONE, roundi(at.y) * Fixed.ONE, 0,
		PackedInt64Array([0, 0, Fixed.from_int(m.run.rules.width), Fixed.from_int(m.run.rules.height)]))
	Centroids.update(m.run.state)


func test_a_burst_is_centred_between_two_foes_by_its_judged_size() -> void:
	# sw-l1su.117: a burst of 5 m at one of two foes 7 m apart is centred
	# between them (any error of up to 30% still thinks 3.5 m covers both and
	# 7 m does not), and on the target when the other is far.
	var m := _match(["coilback", "sparkhound"], ["tidewisp", "mossbound"])
	var me := m.pos("p1_0")
	var a := me + Vector2(14, 0)
	_put(m, "p2_0", a)
	_put(m, "p2_1", a + Vector2(0, 7))
	var p := ArenaAI.burst_point(m.view(ArenaMatch.HUMAN), "p1_0", "p2_0", 5.0, 30.0)
	assert_almost_eq(p.distance_to(m.pos("p2_0")), 3.5, 0.6, "centred between them")
	_put(m, "p2_1", a + Vector2(0, 25))
	assert_eq(ArenaAI.burst_point(m.view(ArenaMatch.HUMAN), "p1_0", "p2_0", 5.0, 30.0), m.pos("p2_0"), "on the target")
	var e := ArenaAI.burst_error_pct(m.view(ArenaMatch.HUMAN), "p1_0")
	assert_between(e, -30, 30, "within the dullest grade's error")
	assert_eq(e, ArenaAI.burst_error_pct(m.view(ArenaMatch.HUMAN), "p1_0"), "deterministic")


func test_terrain_waits_until_the_fight_is_close() -> void:
	# sw-l1su.79: no walls in a standoff; terrain once a foe is within the
	# creature's reach plus ground_within_m.
	var m := _match(["twilmantle", "sparkhound"], ["tidewisp", "mossbound"])
	var me := m.pos("p1_0")
	_put(m, "p2_0", me + Vector2(60, 0))
	_put(m, "p2_1", me + Vector2(0, 60))
	assert_false(ArenaAI.ground_now(m.view(ArenaMatch.HUMAN), "p1_0"), "foes far off")
	_put(m, "p2_0", me + Vector2(m.moves().reach_m("p1_0"), 0))
	assert_true(ArenaAI.ground_now(m.view(ArenaMatch.HUMAN), "p1_0"), "a foe in reach")
