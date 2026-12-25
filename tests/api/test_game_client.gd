extends GutTest
## GameClient (sw-i2ug): one player's handle on a match. Own units only,
## battles the player can see, and the player filled in on every command.


func _demo() -> Array:
	var d := MatchDriver.new(MatchDriver.demo_session(), 1)
	return [d.session, d.client(1), d.client(2)]


func test_own_commanders_only() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	var them: GameClient = r[2]
	for cid: int in s.state.commanders.ids():
		var own: int = s.state.commanders.get_value(cid, &"player")
		var c := me.own_commander(cid)
		assert_eq(c.is_empty(), own != 1, "player 1 sees its own commander %d only" % cid)
		if own == 1:
			assert_eq(int(c["plot"]), int(s.state.commanders.get_value(cid, &"plot")))
		assert_eq(them.own_commander(cid).is_empty(), own != 2)
	assert_eq(me.own_commander(-1), {})


func test_battles_it_can_see_and_their_rules() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	assert_false(s.battles.is_empty(), "the demo starts battles")
	assert_eq(me.battle_ids().size(), s.battles.size(), "player 1 fights in every demo battle")
	for eid: int in me.battle_ids():
		assert_true(me.has_battle(eid))
		assert_not_null(me.battle_rules(eid))
		assert_false(me.observe_battle(eid).is_empty())
	assert_false(me.has_battle(-5))
	assert_null(me.battle_rules(-5))


func test_own_squads_in_battle_go_by_their_names() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	me.observe()
	var eid: int = me.battle_ids()[0]
	var o := me.observe_battle(eid)
	for sq: Dictionary in o["squads"]:
		var plain: String = me.battle_rules(eid).sq_names[me.battle_rules(eid).squad_index(sq["template"])]
		if int(sq["player"]) != 1:
			assert_eq(sq["name"], plain, "how many of a kind the enemy raised is not told")
			continue
		var id: int = o["links"][int(sq["id"])]
		var led_by := int(s.state.names.led_by.get(id, -1))
		assert_eq(sq["name"], me.names.squad_called(plain, int(s.state.names.squads.get(id, 0)), led_by))
		assert_ne(sq["name"], plain)
		assert_eq(me.inspect_battle(eid, int(sq["id"]))["name"], sq["name"], "the same in its card")


func test_inspect_own_as_reads_own_squads_only() -> void:
	var r := _demo()
	var me: GameClient = r[1]
	var eid: int = me.battle_ids()[0]
	assert_false((me.observe_battle(eid)["squads"] as Array).is_empty())
	for sq: Dictionary in me.observe_battle(eid)["squads"]:
		var shown := me.inspect_own_as(2, eid, int(sq["id"]))
		if int(sq["player"]) != 1:
			assert_eq(shown, {}, "an enemy squad is never read through another player's eyes")


func test_commands_fill_in_the_player() -> void:
	var r := _demo()
	var s: OverworldSession = r[0]
	var me: GameClient = r[1]
	var them: GameClient = r[2]
	var mine := -1
	for cid: int in s.state.commanders.ids():
		if s.state.commanders.get_value(cid, &"player") == 1 and int(s.state.commanders.get_value(cid, &"engagement")) < 0:
			mine = cid
	if mine < 0:
		pass_test("no free commander in the demo")
		return
	assert_ne(them.set_route(mine, PackedInt64Array()), "", "player 2 cannot route player 1's commander")
	assert_eq(me.set_route(mine, PackedInt64Array()), s.set_route(1, mine, PackedInt64Array()))


func test_view_as_switches_the_player() -> void:
	var r := _demo()
	var me: GameClient = r[1]
	(r[0] as OverworldSession).locked = true  # a replay: any side may be watched
	assert_true(me.view_as(2))
	assert_eq(me.player, 2)
	assert_eq(me.observe()["phase"], me.phase_name())
	assert_true(me.is_planning() or me.phase() != PulseClock.Phase.PLANNING)
