extends GutTest
## Creature Arena roster, active abilities and general commands (sw-l1su.54,
## sw-l1su.55, sw-l1su.56): every creature compiles and knows one active
## ability, the player can order it used, energy and cooldowns gate it, the AI
## uses its own, and the new orders play.


func _match(mine: Array, theirs: Array, fmt: String = "format_1v1", seed_number: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	assert_true(m.start(), m.error)
	return m


func test_the_roster_has_26_creatures_each_with_one_active_ability() -> void:
	var r := ArenaMatch.roster()
	assert_eq(r.size(), 26)
	var t := ArenaMatch.loader().templates
	var elements := {}
	var roles := {}
	for id: String in r:
		var v := t.values_of(id)
		assert_eq((v.get("abilities", []) as Array).size(), 1, "%s has one active ability" % id)
		elements[v["element"]] = int(elements.get(v["element"], 0)) + 1
		roles[String(v.get("role", ""))] = true
	for el: String in ["ember", "tide", "bloom", "volt", "stone", "gale", "frost", "shade"]:
		assert_gte(int(elements.get(el, 0)), 3, "%s has at least three creatures" % el)
	for role: String in ["sweeper", "tank", "support", "artillery", "controller", "disruptor"]:
		assert_true(roles.has(role), "some creature is a %s" % role)


func test_every_creature_enters_a_battle_with_its_ability() -> void:
	var r := ArenaMatch.roster()
	for i in range(0, r.size(), 3):
		var mine := [r[i], r[mini(i + 1, r.size() - 1)], r[mini(i + 2, r.size() - 1)]]
		var m := _match(mine, mine, "format_3v3")
		for c: Dictionary in m.lineup(ArenaMatch.HUMAN):
			var a := m.ability(c["key"])
			assert_false(a.is_empty(), "%s knows its ability in battle" % c["creature"])
			assert_true(a["aim"] in ["foe", "ally", "self", "ground"])
			assert_gt(int(a["cost"]), 0, "%s costs energy" % a["id"])


func test_a_self_ability_spends_energy_and_cools_down() -> void:
	var m := _match(["shellguard"], ["cindermole"])
	var before := m.energy(ArenaMatch.HUMAN)
	assert_gt(before, 0, "the arena battles keep handler energy")
	assert_true(m.ability("p1_0")["ready"])
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"target": ""}}}), m.error)
	assert_true(", ".join(m.notes).contains("uses Shell Up"), ", ".join(m.notes))
	var a := m.ability("p1_0")
	assert_false(a["ready"], "cooling down after use")
	# +3 energy at the start of turn 2 (R-EN1): what it was, less the cost, plus 3.
	assert_eq(m.energy(ArenaMatch.HUMAN), before - 1 + 3)


func test_a_burst_on_a_foe_out_of_reach_is_not_used() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"target": "p2_0"}}}), m.error)
	assert_true(", ".join(m.notes).contains("Flare Burst not used"), ", ".join(m.notes))
	assert_eq(m.energy(ArenaMatch.HUMAN), 6 + 3, "no energy spent (6, plus 3 at the start of turn 2)")


func test_a_strike_ability_hurts_its_target_more_than_fighting() -> void:
	var plain := _close_in(["sparkhound"], ["glacierback"])
	var used := _close_in(["sparkhound"], ["glacierback"])
	assert_true(plain.play_turn({}), plain.error)
	assert_true(used.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"target": "p2_0"}}}), used.error)
	assert_true(", ".join(used.notes).contains("uses Arc Lunge on Glacierback"), ", ".join(used.notes))
	assert_lt(used.creature("p2_0")["hp"], plain.creature("p2_0")["hp"], "the lunge hurt it")


## A 1v1 played forward until the two creatures are within 8 m.
func _close_in(mine: Array, theirs: Array) -> ArenaMatch:
	var m := _match(mine, theirs)
	var guard := 0
	while m._pos("p1_0").distance_to(m._pos("p2_0")) > 8.0 and guard < 20:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ADVANCE}}), m.error)
		guard += 1
	assert_lt(guard, 20, "they closed in")
	return m


func test_general_commands_play() -> void:
	var m := _match(["cindermole", "tidewisp"], ["shellguard", "mossbound"], "format_2v2")
	for kind: String in [ArenaMatch.ADVANCE, ArenaMatch.FALL_BACK, ArenaMatch.HIGH_GROUND, ArenaMatch.HOLD]:
		assert_true(m.play_turn({"p1_0": {"type": kind}, "p1_1": {"type": ArenaMatch.GUARD, "target": "p1_0"}}), m.error)
		assert_eq(Array(m.notes).filter(func(n: String) -> bool: return n.contains("order not given")), [], "%s: %s" % [kind, ", ".join(m.notes)])


func test_high_ground_climbs_toward_the_top_level() -> void:
	var m := _match(["shellguard"], ["mossbound"])
	var top := m.high_ground("p1_0")
	assert_gt(top.x, 0.0, "the field has high ground")
	var d0 := m._pos("p1_0").distance_to(top)
	for i in 3:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HIGH_GROUND}}), m.error)
	assert_lt(m._pos("p1_0").distance_to(top), d0 - 5.0, "it walked toward the knoll")


func test_the_ai_uses_its_abilities_and_the_match_replays() -> void:
	var m := _match(["sparkhound", "rimefang", "kilnback"], ["shellguard", "pyrestag", "mossbound"], "format_3v3", 5)
	var used := false
	var guard := 0
	while not m.is_over() and guard < 12:
		assert_true(m.play_turn({}), m.error)
		used = used or Array(m.notes).any(func(n: String) -> bool: return n.begins_with("The opponent's") and n.contains(" uses "))
		guard += 1
	assert_true(used, "the AI used an ability in twelve turns")
	var sc := m.scenario()
	sc["turns"] = m.turn
	var once := WorkshopRun.execute(WorkshopScenario.from_dict(sc), WorkshopScenario.BASE, true)
	assert_true(once.is_ok(), "\n".join(once.errors))
	assert_eq(once.final_hash, m.run.final_hash, "one run of the commands, abilities included, gives the same battle")
