extends GutTest
## Creature Arena roster, active abilities and general commands (sw-l1su.54,
## sw-l1su.55, sw-l1su.56, sw-l1su.73): every creature compiles and knows
## two or three active abilities, the player can order one used, its own
## SIMPL pools and cooldowns gate it (sw-l1su.70), a creature fighting freely
## uses it of its own accord, the AI uses its own, and the new orders play.


func _match(mine: Array, theirs: Array, fmt: String = "format_1v1", seed_number: int = 3) -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), seed_number)
	assert_true(m.start(), m.error)
	return m


## Every creature knows two or three active abilities and has targeting
## preferences: the 28 of the competitive lineup (sw-l1su.71,
## test_arena_lineup.gd) and, since sw-l1su.73, the first 26 too.
func test_the_roster_has_64_creatures_each_with_active_abilities() -> void:
	var r := BattleCatalog.arena().roster()
	assert_eq(r.size(), 64, "54, and two for each of the five new elements (sw-l1su.99)")
	var t := BattleCatalog.arena().loader.templates
	var elements := {}
	var roles := {}
	for id: String in r:
		var v := t.values_of(id)
		var n := (v.get("abilities", []) as Array).size()
		assert_true(n >= 2 and n <= 3, "%s has two or three active abilities" % id)
		assert_false((v.get("prefers", []) as Array).is_empty(), "%s has targeting preferences" % id)
		elements[v["element"]] = int(elements.get(v["element"], 0)) + 1
		roles[String(v.get("role", ""))] = true
	for el: String in ["ember", "tide", "bloom", "volt", "stone", "gale", "frost", "shade"]:
		assert_gte(int(elements.get(el, 0)), 3, "%s has at least three creatures" % el)
	for el: String in ["alloy", "blight", "dream", "brawn", "dawn"]:
		assert_gte(int(elements.get(el, 0)), 2, "%s has at least two creatures" % el)
	for role: String in ["sweeper", "tank", "support", "artillery", "controller", "disruptor"]:
		assert_true(roles.has(role), "some creature is a %s" % role)


func test_every_creature_enters_a_battle_with_its_ability() -> void:
	var r := BattleCatalog.arena().roster()
	for i in range(0, r.size(), 3):
		var mine := [r[i], r[mini(i + 1, r.size() - 1)], r[mini(i + 2, r.size() - 1)]]
		var m := _match(mine, mine, "format_3v3")
		for c: Dictionary in m.lineup(ArenaMatch.HUMAN):
			var a := m.moves().ability(c["key"])
			assert_false(a.is_empty(), "%s knows its ability in battle" % c["creature"])
			assert_true(a["aim"] in ["foe", "ally", "self", "ground"])
			assert_gt(int(a["cost"]), 0, "%s has a cost" % a["id"])
			for pool: String in a["costs"]:
				assert_true(pool in ["stamina", "instinct", "morale", "prowess"], "%s costs its own %s" % [a["id"], pool])
			assert_gt(float(a["cooldown_s"]), 0.0)


func test_a_self_ability_spends_its_own_pools_and_cools_down() -> void:
	var m := _match(["shellguard"], ["cindermole"])
	var info := m.moves().ability("p1_0")
	assert_true(info["ready"])
	assert_eq(info["costs"], {"stamina": 5}, "a stance costs Stamina")
	assert_eq(info["cost_text"], "Stamina 5")
	var energy := m.moves().energy(ArenaMatch.HUMAN)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"target": ""}}}), m.error)
	assert_true(", ".join(m.notes).contains("uses Shell Up"), ", ".join(m.notes))
	assert_false(m.moves().ability("p1_0")["ready"], "cooling down after use")
	assert_eq(m.moves().energy(ArenaMatch.HUMAN), energy + 3, "the side's energy is not spent")
	var row := m.run.state.squads.row_of(m.run.sids["p1_0"])
	assert_lt(Pools.value(m.run.state, row, BattleSquads.STAMINA), Pools.capacity(m.run.state, row, BattleSquads.STAMINA),
		"Stamina is below full")


func test_a_burst_on_a_foe_out_of_reach_is_not_used() -> void:
	var m := _match(["cindermole"], ["shellguard"])
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD, "ability": {"target": "p2_0"}}}), m.error)
	assert_true(", ".join(m.notes).contains("Flare Burst not used"), ", ".join(m.notes))


func test_a_strike_ability_hurts_its_target_more_than_fighting() -> void:
	var plain := _close_in(["sparkhound"], ["glacierback"])
	var used := _close_in(["sparkhound"], ["glacierback"])
	assert_true(plain.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"none": true}}}), plain.error)
	assert_true(used.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0", "ability": {"target": "p2_0"}}}), used.error)
	assert_true(", ".join(used.notes).contains("uses Arc Lunge on Glacierback"), ", ".join(used.notes))
	assert_lt(used.creature("p2_0")["hp"], plain.creature("p2_0")["hp"], "the lunge hurt it")


## A creature fighting freely uses its ability when it sees a use and its
## pools allow (sw-l1su.70); held back, or with its pools low, it does not.
func test_a_creature_fighting_freely_uses_its_ability_on_its_own() -> void:
	var free := _close_in(["sparkhound"], ["glacierback"])
	var held := _close_in(["sparkhound"], ["glacierback"])
	assert_true(free.play_turn({}), free.error)
	assert_true(", ".join(free.notes).contains("Your Sparkhound uses Arc Lunge"), ", ".join(free.notes))
	assert_true(held.play_turn({"p1_0": {"type": ArenaMatch.AUTO, "ability": {"none": true}}}), held.error)
	assert_false(", ".join(held.notes).contains("Your Sparkhound uses"), "held back: " + ", ".join(held.notes))
	var low := _close_in(["sparkhound"], ["glacierback"])
	var st := low.run.state
	var row := st.squads.row_of(low.run.sids["p1_0"])
	Pools.flow(st, row, BattleSquads.STAMINA, -Pools.value(st, row, BattleSquads.STAMINA) + Fixed.from_int(12), &"test")
	assert_false(low.moves().spends_freely("p1_0", low.moves().ability("p1_0")), "paying 5 Stamina from 12 would break it")
	assert_true(low.moves().ability("p1_0")["ready"], "an order could still spend it")


## A 1v1 played forward until the two creatures are within 8 m.
func _close_in(mine: Array, theirs: Array) -> ArenaMatch:
	var m := _match(mine, theirs)
	var guard := 0
	while m.pos("p1_0").distance_to(m.pos("p2_0")) > 8.0 and guard < 20:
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
	var top := m.moves().high_ground("p1_0")
	assert_gt(top.x, 0.0, "the field has high ground")
	var d0 := m.pos("p1_0").distance_to(top)
	for i in 3:
		assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HIGH_GROUND}}), m.error)
	assert_lt(m.pos("p1_0").distance_to(top), d0 - 5.0, "it walked toward the knoll")


func test_the_ai_uses_its_abilities_and_the_match_replays() -> void:
	var m := _match(["sparkhound", "rimefang", "kilnback"], ["shellguard", "pyrestag", "mossbound"], "format_3v3", 5)
	var used := false
	var guard := 0
	while not m.is_over() and guard < 12:
		assert_true(m.play_turn({}), m.error)
		used = used or Array(m.notes).any(func(n: String) -> bool: return n.begins_with("The opponent's") and n.contains(" uses "))
		guard += 1
	assert_true(used, "the AI used an ability in twelve turns")
	var sc := ArenaScenario.of(m)
	sc["turns"] = m.turn
	var once := WorkshopRun.execute(WorkshopScenario.from_dict(sc), WorkshopScenario.BASE, true)
	assert_true(once.is_ok(), "\n".join(once.errors))
	assert_eq(once.final_hash, m.run.final_hash, "one run of the commands, abilities included, gives the same battle")
