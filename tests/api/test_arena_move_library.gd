extends GutTest
## The move library (sw-l1su.99, docs/design/arena/13-move-library.md): 58
## generated active abilities per element for all thirteen elements, half
## damaging; each creature's learnable list from its element and role; the
## battle loadout (ArenaMatch.set_loadout, a workshop squad's `loadout`); and
## every library move run once in a battle.

const NEW_ELEMENTS: Array[String] = ["alloy", "blight", "dream", "brawn", "dawn"]


func _t() -> TemplateTable:
	return BattleCatalog.arena().loader.templates


## Library ability IDs by element, in template order.
func _library() -> Dictionary:
	var t := _t()
	var out := {}
	for id: String in t.ids():
		if t.kind_of(id) != "ability" or not (t.values_of(id).get("tags", []) as Array).has("library"):
			continue
		var el := id.get_slice("_", 1)
		var list: PackedStringArray = out.get(el, PackedStringArray())
		list.append(id)
		out[el] = list
	return out


func test_every_element_has_50_to_60_moves_half_of_them_damaging() -> void:
	var t := _t()
	assert_eq(BattleCatalog.arena().loader.errors, PackedStringArray(), "the package loads cleanly")
	var lib := _library()
	assert_eq(lib.size(), DataSchema.element_tags(t).size(), "one library per element")
	for el: String in DataSchema.element_tags(t):
		var ids: PackedStringArray = lib.get(el, PackedStringArray())
		assert_between(ids.size(), 50, 60, "%s has 50 to 60 moves" % el)
		var damaging := 0
		var names := {}
		for id in ids:
			var v := t.values_of(id)
			var tags: Array = v["tags"]
			assert_true(tags.has("creature_active"), id)
			if tags.has("library_damage"):
				damaging += 1
			assert_false(names.has(v["name"]), "%s: the name %s is used once" % [el, v["name"]])
			names[v["name"]] = true
			var text := String(v.get("text", ""))
			assert_true(text.begins_with(String(t.values_of(el)["name"]) + ":"), "%s names its element" % id)
			assert_gt(text.length(), 60, "%s says what it does" % id)
			var act: Dictionary = v["activation"]
			var ready := float(act.get("ready_s", 0))
			assert_true(ready >= 0.3 and ready <= 1.0, "%s winds up 0.3 to 1.0 s" % id)
			assert_gt(float(act.get("cooldown_s", 0)), 0.0, "%s cools down" % id)
			var cost := 0
			for pool: String in act.get("costs", {}):
				assert_true(pool in ["stamina", "instinct", "prowess"], "%s costs the creature's own %s" % [id, pool])
				cost += int(act["costs"][pool])
			assert_between(cost, 5, 14, "%s costs a light, standard or strong tier" % id)
			for e: Dictionary in t.values_of(String(v["bundle"]))["effects"]:
				if e["op"] == "strike":
					assert_eq(String(e["element"]), el, "%s strikes in its own element" % id)
		assert_between(damaging, ids.size() * 2 / 5, ids.size() * 3 / 5, "%s: about half its moves deal damage" % el)


func test_every_creature_learns_twelve_from_its_element() -> void:
	var t := _t()
	var lib := _library()
	for id: String in BattleCatalog.arena().roster():
		var v := t.values_of(id)
		var learn: Array = v.get("learnable", [])
		assert_eq(learn.size(), DataSchema.LEARNABLE_MAX, "%s learns twelve" % id)
		for a: String in learn:
			assert_true((lib[v["element"]] as PackedStringArray).has(a), "%s learns %s from its own element" % [id, a])
			assert_false((v["abilities"] as Array).has(a), "%s: %s is not already its own" % [id, a])
		assert_eq(BattleCatalog.arena().learnable(id).size(), (v["abilities"] as Array).size() + learn.size(), "learnable() is its own then the learnable")


func test_the_new_elements_each_have_two_creatures_on_their_own_moves() -> void:
	var t := _t()
	var by := {}
	for id: String in BattleCatalog.arena().roster():
		var el := String(t.values_of(id)["element"])
		if el in NEW_ELEMENTS:
			by[el] = int(by.get(el, 0)) + 1
			for a: String in t.values_of(id)["abilities"]:
				assert_true(a.begins_with("mv_%s_" % el), "%s fights with its own element's moves" % id)
	for el: String in NEW_ELEMENTS:
		assert_gte(int(by.get(el, 0)), 2, "%s has two creatures" % el)


## A battle with no loadout spawns only the default list: the learnable
## abilities are not there (default battles and tournaments are unchanged).
func test_a_default_battle_spawns_no_learnable_ability() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cragbulk"]), PackedStringArray(["shellguard"]), 3)
	assert_true(m.start(), m.error)
	var t := _t()
	var got := PackedStringArray()
	for a: Dictionary in m.moves().abilities("p1_0"):
		got.append(a["id"])
	assert_eq(got, PackedStringArray(t.values_of("cragbulk")["abilities"]))
	var sid: int = m.run.sids["p1_0"]
	for a: String in t.values_of("cragbulk")["learnable"]:
		assert_eq(Abilities.find(m.run.state, sid, Abilities.index_of(m.run.state, a)), -1, "%s is not spawned" % a)


func test_a_loadout_picks_what_a_creature_brings() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cragbulk"]), PackedStringArray(["shellguard"]), 3)
	assert_true(m.start(), m.error)
	var learn: Array = _t().values_of("cragbulk")["learnable"]
	var pick := PackedStringArray([learn[0], "rockfall_slam", learn[1]])
	assert_eq(m.set_loadout("p1_0", pick), "")
	var got := PackedStringArray()
	for a: Dictionary in m.moves().abilities("p1_0"):
		got.append(a["id"])
	assert_eq(got, pick, "the loadout, in its order")
	var sid: int = m.run.sids["p1_0"]
	assert_eq(Abilities.find(m.run.state, sid, Abilities.index_of(m.run.state, "quake_stomp")), -1, "an own ability left out is not spawned")
	assert_gte(Abilities.find(m.run.state, sid, Abilities.index_of(m.run.state, "charge")), 0, "the archetype's maneuver stays")
	assert_true((ArenaScenario.of(m)["squads"][0] as Dictionary).has("loadout"), "the scenario carries it")
	assert_string_contains(m.set_loadout("p1_0", PackedStringArray(["mv_tide_bolt"])), "cannot learn")
	assert_string_contains(m.set_loadout("p1_0", PackedStringArray([learn[0], learn[0]])), "twice")
	assert_string_contains(m.set_loadout("p1_0", PackedStringArray(learn.slice(0, 5))), "at most 4")
	assert_eq(m.set_loadout("p1_0", PackedStringArray()), "", "empty goes back to the default")
	assert_eq(m.moves().abilities("p1_0").size(), 3)
	assert_true(m.play_turn({}), m.error)
	assert_string_contains(m.set_loadout("p1_0", pick), "before the first turn")


func test_a_workshop_squad_loadout_is_checked() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["cragbulk"]), PackedStringArray(["shellguard"]), 3)
	m.loadouts["p1_0"] = PackedStringArray(["mv_tide_bolt"])
	assert_false(m.start(), "a loadout the template cannot learn is refused")
	assert_string_contains(m.error, "not an ability of this squad")


func _key_of(todo: Dictionary, a: String) -> String:
	for k: String in todo:
		if (todo[k] as PackedStringArray).has(a):
			return k
	return ""


# --- every library move, once, in a battle -----------------------------------------------

## The first roster creature of element `el`.
func _creature_of(el: String) -> String:
	for id: String in BattleCatalog.arena().roster():
		if String(_t().values_of(id)["element"]) == el:
			return id
	return ""


## Each element's 58 moves split over three copies of one of its creatures in
## a 3v3 against disarmed, sturdy foes. Each copy is given its share as extra
## ability rows (a test-only loadout past the four a battle allows) and is
## ordered to use them one by one as they come into reach. A move counts as
## run when it fires (ability_used) or, for a charge that a hit may break,
## when it is interrupted. Pools are topped up each turn so costs never stall
## the run; a move is tried at most five times, so one that keeps fizzling
## does not starve the rest; with nothing in reach the creature closes in.
func test_every_library_move_runs_in_a_battle() -> void:
	var lib := _library()
	var t := _t()
	var missed := PackedStringArray()
	for el: String in DataSchema.element_tags(t):
		var c := _creature_of(el)
		assert_false(c.is_empty(), "%s has a creature" % el)
		var m := ArenaMatch.create("format_3v3", PackedStringArray([c, c, c]),
			PackedStringArray(["shellguard", "shellguard", "shellguard"]), 11)
		m.playback = false
		assert_true(m.start(), m.error)
		var st := m.run.state
		var todo := {}
		var ids: PackedStringArray = lib[el]
		for i in 3:
			var key := "p1_%d" % i
			var share := PackedStringArray()
			for j in range(i, ids.size(), 3):
				share.append(ids[j])
			var sid: int = m.run.sids[key]
			for a in share:
				var ab := Abilities.index_of(st, a)
				st.abilities.spawn({"squad": sid, "ability": ab, "charges": st.rules.ab_charges[ab]})
			m.loadouts[key] = share
			todo[key] = share
		# Sturdy: the run's own rules (compiled per run) give every body 5000
		# HP, as the effect system resets a unit's maximum to its template's.
		for u in st.rules.ut_hp.size():
			st.rules.ut_hp[u] = 5000 * Fixed.ONE
		for k: String in m.run.sids:
			ScenarioBuilder.set_hp(st, m.run.sids[k], 5000 * Fixed.ONE)
			if k.begins_with("p2_"):
				ScenarioBuilder.disarm(st, m.run.sids[k])
		var done := {}
		var tries := {}
		var why := {}
		var guard := 0
		while done.size() < ids.size() and not m.is_over() and guard < 60:
			guard += 1
			var orders := {}
			for key: String in todo:
				var row := st.squads.row_of(m.run.sids[key])
				for p in BattleRules.SIMPL_POOLS:
					Pools.flow(st, row, p, Pools.capacity(st, row, p) - Pools.value(st, row, p), &"test")
				var foe := m.nearest_foe(ArenaMatch.HUMAN, key)
				var o := {"type": ArenaMatch.ATTACK, "target": foe, "ability": {"none": true}}
				for a: String in todo[key]:
					if done.has(a) or int(tries.get(a, 0)) >= 5:
						continue
					var info := m.moves().ability(key, a)
					if info.is_empty() or not info["ready"]:
						continue
					var reach := float(info["range"]) + float(info["radius"])
					if info["aim"] == "foe" and not foe.is_empty() and m.pos(key).distance_to(m.pos(foe)) > reach - 0.5:
						continue
					var target := foe if info["aim"] in ["foe", "ground"] else ("" if info["aim"] == "self" else key)
					o["ability"] = {"id": a, "target": target}
					# After two fizzles it stands still to cast: a kiting creature can
					# walk out of reach while it winds up (seen once the melee lock of
					# sw-l1su.20 changed where creatures stand).
					if int(tries.get(a, 0)) >= 2:
						o["type"] = ArenaMatch.HOLD
					tries[a] = int(tries.get(a, 0)) + 1
					break
				if o["ability"].has("none") and not foe.is_empty():
					# Nothing in reach: close in on the foe (a kiting creature
					# keeps its distance otherwise).
					var at := m.pos(foe)
					o = {"type": ArenaMatch.MOVE, "x": at.x, "y": at.y}
				orders[key] = o
			assert_true(m.play_turn(orders), m.error)
			st = m.run.state
			# turn_log holds this turn's events; a fizzle is kept as the reason.
			for e: SimEvent in st.turn_log:
				var a := String(e.data.get("ability", ""))
				if not ids.has(a):
					continue
				if e.type == &"ability_used" or e.type == &"ability_interrupted":
					done[a] = true
				elif e.type == &"ability_fizzled":
					why[a] = "fizzled: %s" % e.data["reason"]
		for a in ids:
			if not done.has(a):
				missed.append("%s (%s)" % [a, why.get(a, "never ordered: %s" % m.moves().ability(_key_of(todo, a), a).get("why", "out of reach"))])
	assert_eq(missed, PackedStringArray(), "every library move ran once")
