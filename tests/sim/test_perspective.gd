extends GutTest
## Perspectives (GDD 04 §4.4, sw-45su.3, .6): one player, all players (the
## union of what each saw) and omniscient, for any number of players; guards
## are no player; no number but a player's ID stands for a perspective.

const ONE := Fixed.ONE
const NEUTRAL := Perspective.NEUTRAL

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


## Four sides on an open field: players 1, 2 and 3 and guards (30).
##   "a" (1), "b" (2), "c" (3): each seen by its own side only, except b,
##   which 1 sees, and c, which 2 sees.
##   "known" (guards): 3 sees it. "lost" (guards): nobody does.
func _four_sides() -> Dictionary:
	var defs := _l().defs.duplicate()
	defs.append({"id": "open_m", "kind": "battle_map", "values": {"width": 200, "height": 100, "base": "open", "cells": []}})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "open_m"
	sc["zones"] = []
	defs.append({"id": "open_t", "kind": "scenario", "values": sc})
	var s := BattleState.new(1, BattleRules.compile(TemplateTable.build(defs), "open_t"), 1)
	s.players = PackedInt64Array([1, 2, 3, NEUTRAL])
	for p in s.players:
		s.influence[p] = 0
		s.value_score[p] = 0
	var f := {"s": s}
	var at := {"a": [1, 50], "b": [2, 70], "c": [3, 90], "known": [NEUTRAL, 110], "lost": [NEUTRAL, 130]}
	for k: String in at:
		f[k] = ScenarioBuilder.place(s, at[k][0], "rifle_squad", at[k][1] * ONE, 50 * ONE)
	_see(s, f["b"], 1)
	_see(s, f["c"], 2)
	_see(s, f["known"], 3)
	Centroids.update(s)
	return f


func _see(s: BattleState, sid: int, player: int) -> void:
	s.squads.seen_by[s.squads.row_of(sid)] |= BattleSquads.bit(player)


## Squad ID -> its entry in what `view` sees of the fixture.
func _seen(f: Dictionary, view: Variant) -> Dictionary:
	var out := {}
	for sq: Dictionary in BattleProjection.observe(f["s"], view)["squads"]:
		out[sq["id"]] = sq
	return out


func _ids(f: Dictionary, names: Array) -> Array:
	var out := names.map(func(n: String) -> int: return f[n])
	out.sort()
	return out


func _keys(d: Dictionary) -> Array:
	var out := d.keys()
	out.sort()
	return out


# --- the value --------------------------------------------------------------

func test_a_perspective_is_an_explicit_value() -> void:
	assert_true(Perspective.of(2).equals(Perspective.of_player(2)), "a player's ID names its own perspective")
	assert_eq(Perspective.of_player(0).kind, Perspective.Kind.NOBODY, "0 is no perspective, not all-seeing")
	assert_eq(Perspective.of_player(-1).kind, Perspective.Kind.NOBODY)
	for v: Perspective in [Perspective.of_player(3), Perspective.all_players(), Perspective.omniscient()]:
		assert_true(Perspective.parse(v.key()).equals(v), v.key())
	assert_true(Perspective.parse("2").equals(Perspective.of_player(2)))
	for bad: String in ["0", "", "everyone", "-1"]:
		assert_eq(Perspective.parse(bad).kind, Perspective.Kind.NOBODY, "'%s' names none" % bad)


func test_nobody_sees_nothing() -> void:
	var f := _four_sides()
	assert_eq(_seen(f, Perspective.nobody()), {})
	assert_eq(SquadRelation.facts(f["s"], Perspective.nobody(), f["a"], f["b"]), [])


func test_viewers_take_any_number_of_players_but_no_guards() -> void:
	var many := PackedInt64Array([1, 2, 3, 4, 5, 6, NEUTRAL])
	assert_eq(Array(Perspective.all_players().viewers(many)), [1, 2, 3, 4, 5, 6])
	assert_eq(Array(Perspective.of_player(4).viewers(many)), [4])
	assert_false(Perspective.all_players().full(NEUTRAL))
	assert_true(Perspective.omniscient().full(NEUTRAL))


# --- battles -------------------------------------------------------------------

func test_each_perspective_shows_what_it_could_see() -> void:
	var f := _four_sides()
	assert_eq(_keys(_seen(f, 1)), _ids(f, ["a", "b"]))
	assert_eq(_keys(_seen(f, 2)), _ids(f, ["b", "c"]))
	assert_eq(_keys(_seen(f, 3)), _ids(f, ["c", "known"]))
	assert_eq(_keys(_seen(f, Perspective.all_players())), _ids(f, ["a", "b", "c", "known"]),
		"seen by at least one; a guard squad nobody detected stays hidden")
	assert_eq(_keys(_seen(f, Perspective.omniscient())), _ids(f, ["a", "b", "c", "known", "lost"]))


func test_the_union_has_the_most_detail_any_player_had() -> void:
	var f := _four_sides()
	var all := _seen(f, Perspective.all_players())
	for k: String in ["a", "b", "c"]:
		assert_true(all[f[k]]["full"], "%s as its own side knows it" % k)
		assert_true(all[f[k]].has("order") and all[f[k]].has("pools"))
	assert_false(all[f["known"]]["full"], "guards only as they were seen")
	assert_false(all[f["known"]].has("order"))
	assert_true(_seen(f, Perspective.omniscient())[f["known"]].has("order"))
	# Each squad's lines of fire are about what its own side saw.
	assert_eq(all[f["a"]]["fire"].keys() + all[f["a"]]["sees"], _seen(f, 1)[f["a"]]["fire"].keys() + _seen(f, 1)[f["a"]]["sees"])


func test_two_things_show_together_only_when_one_player_saw_both() -> void:
	var f := _four_sides()
	var s: BattleState = f["s"]
	var all := Perspective.all_players()
	assert_ne(SquadRelation.facts(s, all, f["a"], f["b"]), [], "player 1 sees both")
	assert_ne(SquadRelation.facts(s, all, f["b"], f["c"]), [], "player 2 sees both")
	assert_eq(SquadRelation.facts(s, all, f["a"], f["c"]), [], "1 sees a, 2 and 3 see c: nobody saw the pair")
	assert_ne(SquadRelation.facts(s, Perspective.omniscient(), f["a"], f["c"]), [])
	# The same for a recorded shot between them.
	var rec := {"rules": s.rules, "players": s.players, "owners": BattleProjection.owners(s),
		"frames": [BattleProjection.frame(s)], "volleys": []}
	var unit := func(k: String) -> int: return s.units.id_at(Array(s.units.squad).find(f[k]))
	for pair: Array in [["a", "b"], ["a", "c"], ["c", "lost"]]:
		rec["volleys"].append([0, unit.call(pair[0]), unit.call(pair[1]), true, false])
	assert_eq(BattleProjection.entry(rec, all)["volleys"], [rec["volleys"][0]])
	assert_eq((BattleProjection.entry(rec, Perspective.omniscient())["volleys"] as Array).size(), 3)
	assert_eq(BattleProjection.entry(rec, 3)["volleys"], [], "player 3 saw neither shot whole")


func test_events_and_messages_reach_the_players_they_are_for() -> void:
	var f := _four_sides()
	var s: BattleState = f["s"]
	var said := func(view: Perspective, e: SimEvent) -> bool:
		var sight := {}
		for row in s.squads.count():
			var b := BattleSight.of(s, view, view.mask(s.players), row)
			if b != 0:
				sight[s.squads.id_at(row)] = b
		return BattleProjection.event_visible(e, view, s.players, sight)
	var to_two := SimEvent.new(&"trigger_message", {"to": 2, "text": "hold"})
	var to_guards := SimEvent.new(&"trigger_message", {"to": NEUTRAL, "text": "x"})
	var spotted := SimEvent.new(&"squad_revealed", {"player": 2, "squad": f["c"]})
	var unseen := SimEvent.new(&"unit_killed", {"squad": f["lost"], "unit": 1, "by": f["lost"]})
	var all := Perspective.all_players()
	for row: Array in [[to_two, [2], true], [to_guards, [], false], [spotted, [2], true], [unseen, [], false]]:
		for p in [1, 2, 3]:
			assert_eq(said.call(Perspective.of_player(p), row[0]), (row[1] as Array).has(p), "%s to player %d" % [row[0].type, p])
		assert_eq(said.call(all, row[0]), row[2], "%s to all players" % row[0].type)
		assert_true(said.call(Perspective.omniscient(), row[0]))


func test_deployment_is_hidden_from_the_others_but_not_from_the_union() -> void:
	var f := _four_sides()
	(f["s"] as BattleState).deploying = true
	assert_eq(_keys(_seen(f, 1)), _ids(f, ["a"]), "nobody else's squads while deploying")
	var allied := {}
	for sq: Dictionary in BattleProjection.observe(f["s"], 1, PackedInt64Array([2]))["squads"]:
		allied[sq["id"]] = true
	assert_eq(_keys(allied), _ids(f, ["a", "b"]), "an ally's are shown")
	assert_eq(_keys(_seen(f, Perspective.all_players())), _ids(f, ["a", "b", "c"]), "each side's own; no guards")


func test_handler_pools_are_those_of_the_sides_shown_in_full() -> void:
	var f := _four_sides()
	assert_eq(BattleProjection.observe(f["s"], 2)["handlers"].keys(), [2])
	assert_eq(BattleProjection.observe(f["s"], Perspective.all_players())["handlers"].keys(), [1, 2, 3])
	assert_eq(BattleProjection.observe(f["s"], Perspective.all_players())["player"], Perspective.NO_PLAYER)


# --- the overworld (sw-45su.7) ------------------------------------------------------

func test_the_overworld_union_is_what_each_player_saw() -> void:
	var s := MatchDriver.demo_session()
	s.open_view = true
	for p in s.players():
		s.ready(p)
	var all := s.observe(Perspective.all_players())
	var every := s.observe(Perspective.omniscient())
	var plots := {}
	var cmds := {}
	var events := {}
	for p in s.players():
		var o := s.observe(p)
		for plot: int in o["plots"]:
			var known: Dictionary = o["plots"][plot]
			if not plots.has(plot) or int(known["turn"]) > int(plots[plot]["turn"]) or (known["visible"] and not plots[plot]["visible"]):
				plots[plot] = known
		for c: Dictionary in o["commanders"]:
			if not cmds.has(c["id"]) or c.size() > (cmds[c["id"]] as Dictionary).size():
				cmds[c["id"]] = c
		for e: Dictionary in o["events"]:
			events[e["seq"] if e.has("seq") else str(e)] = true
		assert_eq(all["values"][p], o["value"], "player %d's own Value" % p)
	assert_eq(_keys(all["plots"]), _keys(plots), "explored by at least one")
	for plot: int in plots:
		assert_eq(all["plots"][plot], plots[plot], "the newest knowledge of plot %d" % plot)
	assert_eq((all["commanders"] as Array).size(), cmds.size())
	for c: Dictionary in all["commanders"]:
		assert_eq(c, cmds[c["id"]], "commander %d with the most detail a player had" % c["id"])
	assert_eq((every["plots"] as Dictionary).size(), s.rules.plot_count())
	assert_eq((every["commanders"] as Array).size(), s.state.commanders.count())
	assert_eq(OverworldVision.sight(s.state, Perspective.omniscient()).count(1), s.rules.plot_count())
	for p in s.rules.plot_count():
		var any := 0
		for q in s.players():
			any |= OverworldVision.sight(s.state, q)[p]
		assert_eq(OverworldVision.sight(s.state, Perspective.all_players())[p], any)


func test_an_event_is_told_as_the_one_who_knows_most() -> void:
	var s := MatchDriver.demo_session().state
	var lost := SimEvent.new(&"squads_lost", {"player": 2, "engagement": 1, "plot": 5, "count": 2, "squads": PackedStringArray(["rifle_squad"])})
	s.memory = {1: {5: PackedInt64Array([s.turn])}, 2: {}}
	var events: Array[SimEvent] = [lost]
	assert_false(OverworldVision.filter_events(s, 1, events, s.turn)[0].data.has("squads"), "an onlooker learns how many")
	assert_true(OverworldVision.filter_events(s, 2, events, s.turn)[0].data.has("squads"), "the owner which")
	assert_true(OverworldVision.filter_events(s, Perspective.all_players(), events, s.turn)[0].data.has("squads"))


# --- who may ask (GDD 04 §4.4) --------------------------------------------------------

func test_a_running_match_shows_a_player_only_their_own_view() -> void:
	var s := MatchDriver.demo_session()
	s.keep_playback = true
	var eid: int = s.battles.keys()[0]
	var me := GameClient.new(s, 1)
	for v: Perspective in [Perspective.all_players(), Perspective.omniscient()]:
		assert_false(me.view_as(v), "refused: %s" % v.key())
		assert_eq(s.observe(v), {}, "also at the session: %s" % v.key())
		assert_eq(s.observe_battle(v, eid), {})
		assert_eq(s.inspect_battle(v, eid, int(s.observe_battle(1, eid)["squads"][0]["id"])), {})
		assert_eq(s.playback(v), {})
		assert_eq(me.observe_as(v), {})
	assert_false(me.view_as(2), "another player's view is refused to a client")
	assert_eq(me.player, 1, "and nothing changed")
	assert_true(me.view_as(1))
	s.state.outcome = {"outcome": "won", "winner": 1}
	assert_true(me.view_as(2), "the match is over")
	assert_true(me.view_as(Perspective.omniscient()))
	assert_eq(me.player, Perspective.NO_PLAYER)
	assert_false(me.view_as(Perspective.of_player(9)), "no such player")


func test_a_running_battle_refuses_the_same() -> void:
	var b := BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 1)
	assert_eq(b.observe(Perspective.omniscient()), {})
	assert_eq(b.inspect(Perspective.all_players(), b.state.squads.id_at(0)), {})
	assert_false(b.observe(1).is_empty())
	b.open_view = true
	assert_false(b.observe(Perspective.omniscient()).is_empty(), "a tool may ask")
