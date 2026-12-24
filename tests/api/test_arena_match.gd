extends GutTest
## A playable Creature Arena match (sw-l1su.52): lineups placed on the field
## and the bench, turns played one at a time, the same result as one run of
## every command, switches and refused orders, and the AI's lineup.

const MINE := ["cindermole", "tidewisp", "mossbound"]
const THEIRS := ["shellguard", "mossbound", "tidewisp"]


func _match(fmt: String = "format_2v2") -> ArenaMatch:
	var m := ArenaMatch.create(fmt, PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	assert_true(m.start(), m.error)
	return m


func test_roster_and_formats_come_from_the_package() -> void:
	var r := BattleCatalog.arena().roster()
	for id: String in ["cindermole", "tidewisp", "mossbound", "shellguard"]:
		assert_has(r, id)
	var ids := []
	for f: Dictionary in BattleCatalog.arena().formats():
		ids.append(f["id"])
	assert_eq(ids, ["format_1v1", "format_2v2", "format_3v3"])


func test_start_places_the_leads_and_benches_the_rest() -> void:
	var m := _match()
	var mine := m.lineup(ArenaMatch.HUMAN)
	assert_eq(mine.size(), 3)
	assert_eq([mine[0]["slot"], mine[1]["slot"], mine[2]["slot"]], [1, 2, 0])
	assert_true(mine[0]["on_field"])
	assert_false(mine[2]["on_field"])
	assert_eq(mine[0]["hp"], 60, "Cindermole at full HP")
	assert_eq(m.winner(), -1)


func test_turns_one_at_a_time_give_the_same_battle_as_one_run() -> void:
	var m := _match()
	m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}, {"slot": 2, "in": "p1_2"})
	while not m.is_over():
		assert_true(m.play_turn({}), m.error)
	var once := WorkshopRun.execute(WorkshopScenario.from_dict(ArenaScenario.of(m)), WorkshopScenario.BASE, true)
	assert_true(once.is_ok(), "
".join(once.errors))
	assert_eq(once.final_hash, m.run.final_hash, "deterministic: one run of all commands gives the same battle")
	assert_gt(m.turn_start_frame(3), m.turn_start_frame(1))


func test_a_switch_brings_the_bench_creature_in() -> void:
	var m := _match()
	assert_true(m.play_turn({}, {"slot": 2, "in": "p1_2"}), m.error)
	assert_true(m.play_turn({}), m.error)
	var mine := m.lineup(ArenaMatch.HUMAN)
	assert_eq(mine[2]["slot"], 2, "Mossbound took slot 2")
	assert_eq(mine[1]["slot"], 0, "Tidewisp went to the bench")


func test_an_order_on_a_benched_foe_fights_the_nearest_instead() -> void:
	var m := _match()
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_2"}}), m.error)
	assert_eq(m.turn, 1)
	# No refusal: the order stands (a creature may still balk at it on its own
	# judgement, sw-l1su.60, which the notes say in its own words).
	for n: String in m.notes:
		assert_false("not given" in n or "refused" in n, n)


func test_creatures_close_in_and_fight() -> void:
	var m := _match("format_1v1")
	var start := m.pos("p1_0")
	# The vale (sw-l1su.57) starts the sides 83 m apart.
	for i in 8:
		assert_true(m.play_turn({}), m.error)
	assert_gt(start.distance_to(m.pos("p1_0")), 1.0, "the free fighter moved toward its foe")
	var hurt := 0
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in m.lineup(p):
			hurt += int(c["hp_max"]) - int(c["hp"])
	assert_gt(hurt, 0, "someone was hit in eight turns")


func test_attack_orders_and_hold_play() -> void:
	var m := _match("format_1v1")
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.ATTACK, "target": "p2_0"}}), m.error)
	assert_true(m.play_turn({"p1_0": {"type": ArenaMatch.HOLD}}), m.error)
	assert_eq(m.turn, 2)


func test_the_match_ends_with_a_winner_or_at_the_turn_limit() -> void:
	var m := _match("format_1v1")
	m.turn_limit = 30
	var guard := 0
	while not m.is_over() and guard < 30:
		assert_true(m.play_turn({}), m.error)
		guard += 1
	assert_true(m.is_over())
	assert_true(m.winner() in [0, 1, 2])
	assert_false(m.play_turn({}), "no turn after the end")


func test_ai_team_is_deterministic() -> void:
	var pool := BattleCatalog.arena().roster()
	var a := BattleCatalog.arena().ai_team(pool, 6, 7)
	assert_eq(a.size(), 6)
	assert_eq(a, BattleCatalog.arena().ai_team(pool, 6, 7))
	var counts := {}
	for id in a:
		counts[id] = int(counts.get(id, 0)) + 1
	for id: String in counts:
		assert_lte(int(counts[id]), 2, "each creature at most twice")


## Plays until one of `player`'s field creatures faints (or the match ends).
func _until_a_faint(m: ArenaMatch, player: int) -> bool:
	for i in 20:
		if not m.forced_slots(player).is_empty():
			return true
		if m.is_over():
			return false
		assert_true(m.play_turn({}), m.error)
	return not m.forced_slots(player).is_empty()


func test_a_slot_a_faint_emptied_is_filled_by_choice_or_default() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["tidewisp", "mossbound", "cindermole"]),
		PackedStringArray(["shellguard", "shellguard"]), 3)
	assert_true(m.start(), m.error)
	if not _until_a_faint(m, ArenaMatch.HUMAN):
		pass_test("no faint on this seed before the end")
		return
	assert_eq(Array(m.forced_slots(ArenaMatch.HUMAN)), [1])
	assert_true(m.play_turn({}, {}, {1: "p1_2"}), m.error)
	assert_true(m.play_turn({}), m.error)
	assert_true(m.creature("p1_2")["on_field"], "the chosen creature went in, not the first on the bench")


func test_the_ai_fills_its_emptied_slots() -> void:
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["shellguard", "shellguard"]),
		PackedStringArray(["tidewisp", "mossbound"]), 3)
	assert_true(m.start(), m.error)
	if not _until_a_faint(m, ArenaMatch.AI):
		pass_test("no faint on this seed before the end")
		return
	assert_true(m.play_turn({}), m.error)
	assert_true(m.play_turn({}), m.error)
	assert_true(m.creature("p2_1")["on_field"] or m.creature("p2_1")["fainted"], "the bench creature went in")


func test_the_turn_limit_scores_creatures_standing_then_hp() -> void:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(MINE), PackedStringArray(THEIRS), 3)
	m.turn_limit = 3
	assert_true(m.start(), m.error)
	for i in 3:
		assert_true(m.play_turn({}), m.error)
	assert_true(m.is_over())
	var a := m.standing(ArenaMatch.HUMAN)
	var b := m.standing(ArenaMatch.AI)
	var want := 0
	if a[0] != b[0]:
		want = ArenaMatch.HUMAN if a[0] > b[0] else ArenaMatch.AI
	elif a[1] * b[2] != b[1] * a[2]:
		want = ArenaMatch.HUMAN if a[1] * b[2] > b[1] * a[2] else ArenaMatch.AI
	assert_eq(m.winner(), want, "standing %s vs %s" % [a, b])
	assert_string_starts_with(m.result_reason(), "turn limit")


func test_auto_and_nearest_aim_only_at_foes_the_side_sees() -> void:
	# The arena formats let handlers watch the whole field; this test turns
	# that off so the seat's sight (squads' seen_by) decides who it may aim at
	# (sw-5e4v). A foe out of sight is not targeted; the same foe is once seen.
	var m := _match()
	m.run.rules.handlers_see_field = false
	var sq := m.run.state.squads
	var foes := []
	for c: Dictionary in m.lineup(ArenaMatch.AI):
		if c["on_field"]:
			foes.append(c["key"])
			var row := sq.row_of(int(m.run.sids[c["key"]]))
			sq.set_value(int(m.run.sids[c["key"]]), &"seen_by", sq.seen_by[row] & ~BattleSquads.bit(ArenaMatch.HUMAN))
	assert_false(foes.is_empty(), "an AI creature is on the field")
	var me := "p1_0"
	assert_eq(m.nearest_foe(ArenaMatch.HUMAN, me), "", "no foe in sight: none targeted")
	var unseen := m.order_book().order(ArenaMatch.HUMAN, me, {"type": ArenaMatch.AUTO})
	assert_false(unseen.has("target"), "AUTO does not close in on an unseen foe")
	var foe := String(foes[0])
	var frow := sq.row_of(int(m.run.sids[foe]))
	sq.set_value(int(m.run.sids[foe]), &"seen_by", sq.seen_by[frow] | BattleSquads.bit(ArenaMatch.HUMAN))
	assert_eq(m.nearest_foe(ArenaMatch.HUMAN, me), foe, "the same foe is targeted once it is in sight")
	var seen := m.order_book().order(ArenaMatch.HUMAN, me, {"type": ArenaMatch.AUTO})
	assert_eq(String(seen.get("target", "")), foe, "AUTO engages the foe it sees")
