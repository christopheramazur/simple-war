extends GutTest
## ArenaHandler (sw-4upn.4): the "arena_handler" battle process, data-driven
## by a side's controller profile. Any seat runs it from its BattleView; it
## changes nothing, and the match keeps what it decides (readings, insistence,
## notes) and gives its entries to the battle.


func _match(mine: Array, theirs: Array, fmt: String = "format_2v2") -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(mine), PackedStringArray(theirs), 4)
	m.playback = false
	assert_true(m.start(), m.error)
	return m


func test_the_process_takes_its_params_from_the_profile() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	m.profiles[ArenaMatch.AI] = "arena_handler_careful"
	var h := m.handler(ArenaMatch.AI)
	assert_eq(h.profile_id, "arena_handler_careful")
	assert_eq(int(h.params["heal_below_pct"]), 75, "the careful profile's battle params")
	assert_eq(h.params, m.tuning(ArenaMatch.AI), "the same params the side's tuning reads")
	assert_same(m.handler(ArenaMatch.AI), h, "one process per side while its profile stands")
	m.profiles[ArenaMatch.AI] = "arena_handler_brawler"
	assert_eq(m.handler(ArenaMatch.AI).profile_id, "arena_handler_brawler", "a new profile, a new process")


func test_either_seat_runs_it_and_it_changes_nothing() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var before := m.run.state.state_hash_hex()
	for seat: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		var res := m.handler(seat).commands(m.view(seat))
		var prefix := "p%d_" % seat
		assert_false((res["entries"] as Array).is_empty(), "seat %d's creatures fight" % seat)
		for e: Dictionary in res["entries"]:
			if e.has("squad"):
				assert_true(String(e["squad"]).begins_with(prefix), "only its own creatures")
			else:
				assert_eq(int(e["handler"]), seat, "only its own handler's commands")
		for k: String in res["readings"]:
			assert_true(k.begins_with(prefix), "readings of its own creatures")
			assert_true(res["memory"].has(k), "and their memory")
	assert_eq(m.run.state.state_hash_hex(), before, "deciding leaves the battle as it was")
	assert_true(m.readings.is_empty() and m.insistence.is_empty() and m.notes.is_empty(), "the match keeps nothing until it applies")


func test_the_match_plays_what_the_process_decides() -> void:
	# The same decision twice (the process is deterministic), then the match
	# plays the AI's side: its commands are the process's entries.
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var res := m.handler(ArenaMatch.AI).commands(m.view(ArenaMatch.AI))
	var again := m.handler(ArenaMatch.AI).commands(m.view(ArenaMatch.AI))
	assert_eq(again["entries"], res["entries"], "deterministic")
	assert_true(m.play_turn({}), m.error)
	var played: Array = (m.commands["1"] as Array).filter(func(e: Dictionary) -> bool:
		return e.has("handler") and int(e["handler"]) == ArenaMatch.AI or String(e.get("squad", "")).begins_with("p2_"))
	assert_eq(played, res["entries"], "the AI side's commands are the process's")
	for k: String in res["readings"]:
		assert_eq(m.readings[k], res["readings"][k], "the match keeps its readings")


func test_remember_counts_insistence_on_a_repeated_balked_order() -> void:
	var m := _match(["cindermole", "sparkhound"], ["tidewisp", "mossbound"])
	var v := m.view(ArenaMatch.HUMAN)
	var want := {"type": ArenaMatch.ATTACK, "target": "p2_0"}
	var k := ArenaJudgement.order_key(want)
	assert_eq(ArenaHandler.remember(v, "p1_0", want, {"obey": "balks"}), {"insistence": 1, "last_order": k}, "a first balk")
	m.insistence["p1_0"] = 2
	m.last_order["p1_0"] = k
	v = m.view(ArenaMatch.HUMAN)
	assert_eq(int(ArenaHandler.remember(v, "p1_0", want, {"obey": "balks"})["insistence"]), 3, "the same order again counts up")
	assert_eq(int(ArenaHandler.remember(v, "p1_0", {"type": ArenaMatch.HOLD}, {"obey": "balks"})["insistence"]), 1, "a new order starts again")
	assert_eq(int(ArenaHandler.remember(v, "p1_0", want, {"obey": "obeys"})["insistence"]), 0, "obeying clears it")
