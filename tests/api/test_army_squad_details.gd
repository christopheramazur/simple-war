extends GutTest
## GameClient.inspect_army_squad (sw-iqz6.2): the full details of one of the
## player's overworld squads, as it would enter a battle; nothing for an army
## the player may not see in full.


func _demo() -> Array:
	var d := MatchDriver.new(MatchDriver.demo_session(), 1)
	return [d.session, d.client(1), d.client(2)]


func _army_of(s: OverworldSession, player: int) -> PackedInt64Array:
	for cid: int in s.state.commanders.ids():
		if int(s.state.commanders.get_value(cid, &"player")) == player:
			var a := OverworldArmies.of(s.state, cid)
			var alive := PackedInt64Array()
			for id in a:
				if s.state.squads.get_value(id, &"alive") > 0:
					alive.append(id)
			if not alive.is_empty():
				return alive
	return PackedInt64Array()


func test_an_own_squad_has_units_weapons_and_pools() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	var ids := _army_of(s, 1)
	assert_false(ids.is_empty(), "player 1 has an army")
	for id in ids:
		var d := me.inspect_army_squad(id)
		assert_false(d.is_empty(), "squad %d has details" % id)
		var q: Dictionary = d["squad"]
		assert_eq(int(q["id"]), id, "named by its overworld ID")
		assert_eq(int(q["alive"]), int(s.state.squads.get_value(id, &"alive")), "units alive")
		assert_true(q.has("pools"), "SIMPL pools, as at the start of a battle")
		var insp: Dictionary = d["inspect"]
		assert_false((insp["units"] as Array).is_empty(), "its units")
		assert_true(insp.has("abilities"), "its abilities")
		assert_not_null(d["rules"])
		assert_true((d["overworld"] as Dictionary).has("items"), "its equipped items")


func test_an_enemy_squad_tells_nothing() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	var them: GameClient = r[2]
	for id in _army_of(s, 2):
		assert_eq(me.inspect_army_squad(id), {}, "an enemy squad shows nothing beyond the observation")
		assert_false(them.inspect_army_squad(id).is_empty(), "its owner sees it")
	assert_eq(me.inspect_army_squad(-1), {})
