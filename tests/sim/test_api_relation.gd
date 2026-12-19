extends GutTest
## Game API relations (sw-bafi.4, U1 C4): BattleSession.relation and
## OverworldSession.battle_relation give SquadRelation.facts for the player,
## plus the forecast contact in Planning (from the player's last forecast,
## cleared on a draft change, carrying the caveat) and the reaction fact in
## the reaction window. A player not in the battle gets [].

static var _loader: PackageLoader
static var _core: PackageLoader

const W := 16


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _c() -> PackageLoader:
	if _core == null:
		_core = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _core


## The duel in Planning with a squad of each side in sight (the sides start
## about 165 cells apart, so player 1 marches on the enemy's start). With
## `contact`, also until an attack order forecasts a contact (about 45 turns).
func _duel(contact: bool = false) -> BattleSession:
	var s := BattleSession.create(_c().templates, _c().data_hash, "duel_crossroads", 11)
	for i in 120:
		if s.phase_name() == "PLANNING":
			if _seen_both(s) and (not contact or not _find_contact(s).is_empty()):
				break
			var orders := []
			for q: Dictionary in s.observe(1)["squads"]:
				if q["player"] == 1:
					orders.append({"squad": q["id"], "type": "attack_move", "x": 182 * Fixed.ONE, "y": 50 * Fixed.ONE})
			s.submit_orders(1, orders)
			for p in s.players():
				s.ready(p)
		else:
			s.advance(5000)
	return s


func _seen_both(s: BattleSession) -> bool:
	var seen := {}
	for q: Dictionary in s.observe(1)["squads"]:
		seen[q["player"]] = true
	return seen.has(1) and seen.has(2)


## The first forecast contact of an own squad with an enemy squad under an
## attack order: {"orders", "own", "foe", "contact"}, or {} if none. The last
## forecast() is the one returned, so the cache holds it.
func _find_contact(s: BattleSession) -> Dictionary:
	var squads: Array = s.observe(1)["squads"]
	for own: Dictionary in squads:
		if own["player"] != 1:
			continue
		for foe: Dictionary in squads:
			if foe["player"] == 1:
				continue
			var orders := [{"squad": own["id"], "type": "attack", "target": foe["id"]}]
			for ct: Dictionary in s.forecast(1, orders).get("contacts", []):
				if ct["squad"] == own["id"] and ct["target"] == foe["id"]:
					return {"orders": orders, "own": own["id"], "foe": foe["id"], "contact": ct}
	return {}


func _contact_facts(facts: Array) -> Array:
	return facts.filter(func(f: Dictionary) -> bool: return f["kind"] == RelationFacts.CONTACT_KIND)


func _reaction_facts(facts: Array) -> Array:
	return facts.filter(func(f: Dictionary) -> bool: return f["kind"] == RelationFacts.REACTION_KIND)


func test_battle_relation_is_the_sim_read_model_for_the_player() -> void:
	var s := _duel()
	var ids := []
	for q: Dictionary in s.observe(1)["squads"]:
		ids.append(q["id"])
	var some := false
	for a: int in ids:
		for b: int in ids:
			if a == b:
				continue
			var api := s.relation(1, a, b)
			assert_eq(api, SquadRelation.facts(s.state, 1, a, b), "%d about %d" % [a, b])
			some = some or not api.is_empty()
	assert_true(some, "some pair of visible squads has facts")


func test_a_player_not_in_the_battle_gets_nothing() -> void:
	var s := _duel()
	var ids: Array = s.observe(1)["squads"].map(func(q: Dictionary) -> int: return q["id"])
	assert_gt(ids.size(), 1)
	assert_eq(s.relation(3, ids[0], ids[1]), [], "player 3 is not in the battle")


func test_forecast_contact_matches_the_forecast_and_carries_the_caveat() -> void:
	var s := _duel(true)
	var found := _find_contact(s)
	assert_false(found.is_empty(), "the duel has a forecast contact under attack orders")
	if found.is_empty():
		return
	var ct: Dictionary = found["contact"]
	var api := s.relation(1, found["own"], found["foe"])
	var cs := _contact_facts(api)
	assert_eq(cs.size(), 1, "one contact fact")
	var f: Dictionary = cs[0]
	assert_eq(f["from"], found["own"], "from is the own squad")
	assert_eq(f["to"], found["foe"], "to is the enemy")
	assert_eq(f["data"]["tick"], ct["tick"], "tick")
	assert_eq(f["data"]["dealt"], ct["dealt"], "dealt")
	assert_eq(f["data"]["taken"], ct["taken"], "taken")
	assert_eq(f["data"]["caveat"], Telegraph.CAVEAT, "the caveat the planner shows")
	assert_eq(api.slice(0, api.size() - 1), SquadRelation.facts(s.state, 1, found["own"], found["foe"]),
		"the sim facts come first, unchanged")


func test_an_order_draft_clears_the_forecast_contact() -> void:
	var s := _duel(true)
	var found := _find_contact(s)
	assert_false(found.is_empty())
	if found.is_empty():
		return
	assert_false(_contact_facts(s.relation(1, found["own"], found["foe"])).is_empty())
	assert_eq(s.submit_orders(1, found["orders"]), PackedStringArray(), "the same draft is valid")
	assert_eq(_contact_facts(s.relation(1, found["own"], found["foe"])), [], "cleared on draft change")
	assert_eq(s.relation(1, found["own"], found["foe"]), SquadRelation.facts(s.state, 1, found["own"], found["foe"]))


func test_no_forecast_means_no_contact_fact() -> void:
	var s := _duel()
	var ids: Array = s.observe(1)["squads"].map(func(q: Dictionary) -> int: return q["id"])
	for a: int in ids:
		for b: int in ids:
			if a != b:
				assert_eq(_contact_facts(s.relation(1, a, b)), [], "nothing forecast yet")


func test_reaction_fact_joins_the_offer_and_the_queue_for_own_squads_only() -> void:
	var s := _duel()
	var own := -1
	var foe := -1
	for q: Dictionary in s.observe(1)["squads"]:
		if q["player"] == 1 and own < 0:
			own = q["id"]
		if q["player"] != 1 and foe < 0:
			foe = q["id"]
	assert_gt(own, 0)
	assert_gt(foe, 0)
	# The window's offer.
	var opps := [{"squad": own, "player": 1, "trigger": foe, "tick": 3, "reactions": ["brace"]}]
	var rs := _reaction_facts(RelationFacts.facts(s.state, Perspective.of_player(1), own, foe, PulseClock.Phase.REACTION, [], opps))
	assert_eq(rs.size(), 1, "the offer is one reaction fact")
	assert_eq(rs[0]["value"], "available")
	assert_eq(rs[0]["from"], own)
	assert_eq(rs[0]["to"], foe)
	assert_eq(rs[0]["data"]["reactions"], ["brace"])
	assert_eq(rs[0]["data"]["queued"], "")
	# A reaction queued on the own squad (the columns the sim reads).
	var row := s.state.squads.row_of(own)
	var col: PackedInt64Array = s.state.squads.take_column(&"reaction")
	col[row] = 0
	s.state.squads.put_column(&"reaction", col)
	var trig: PackedInt64Array = s.state.squads.take_column(&"reaction_trigger")
	trig[row] = foe
	s.state.squads.put_column(&"reaction_trigger", trig)
	var qs := _reaction_facts(RelationFacts.facts(s.state, Perspective.of_player(1), own, foe, PulseClock.Phase.REACTION, [], []))
	assert_eq(qs.size(), 1)
	assert_eq(qs[0]["value"], "queued")
	assert_eq(qs[0]["data"]["queued"], s.rules.ab_ids[0])
	# An enemy's queue is never shown.
	var rev := _reaction_facts(RelationFacts.facts(s.state, Perspective.of_player(1), foe, own, PulseClock.Phase.REACTION, [], []))
	assert_eq(rev.filter(func(f: Dictionary) -> bool: return f["from"] == foe), [], "an enemy's reaction is hidden")


func test_no_reaction_fact_outside_the_window() -> void:
	var s := _duel()
	var ids: Array = s.observe(1)["squads"].map(func(q: Dictionary) -> int: return q["id"])
	var opps := [{"squad": ids[0], "player": 1, "trigger": ids[1], "tick": 1, "reactions": ["brace"]}]
	var out := RelationFacts.facts(s.state, Perspective.of_player(1), ids[0], ids[1], PulseClock.Phase.PLANNING, [], opps)
	assert_eq(_reaction_facts(out), [])


# --- overworld battles ---------------------------------------------------------

## A commander marching on a battle (as in test_playback_relation), driven by
## ZoneController for player 1. Returns [session, engagement] for the first
## battle in Planning that player 1 is in, [session, -1] if none.
func _battle_session() -> Array:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	var a := Commanders.spawn(s.state, 1, "field_commander", Hex.plot(12, 4, W))
	assert_eq(s.set_route(1, a, PackedInt64Array([Hex.plot(11, 3, W)])), "")
	var fighter := ZoneController.new(1)
	for i in 40:
		if s.clock.phase == PulseClock.Phase.PLANNING and not s.battles.is_empty():
			var eid: int = s.battles.keys()[0]
			if (s.battles[eid] as OverworldBattle).state.players.has(1):
				return [s, eid]
			s.submit_battle_orders(1, eid, fighter.orders(s.observe_battle(1, eid)))
		for p in s.players():
			s.ready(p)
	return [s, -1]


func _ids(st: BattleState) -> Array:
	var out := []
	for row in st.squads.count():
		out.append(st.squads.id_at(row))
	return out


## The fixture's battle has no enemy in sight in Planning, so every pair's
## facts are [] here; equality over all pairs still holds, and the duel above
## covers non-empty facts.
func test_battle_relation_matches_the_battle_state_and_refuses_outsiders() -> void:
	var r := _battle_session()
	var s: OverworldSession = r[0]
	var eid: int = r[1]
	assert_ne(eid, -1, "a battle in Planning")
	if eid == -1:
		return
	var st := (s.battles[eid] as OverworldBattle).state
	var ids := _ids(st)
	for a: int in ids:
		for b: int in ids:
			if a != b:
				assert_eq(s.battle_relation(1, eid, a, b), SquadRelation.facts(st, 1, a, b), "%d about %d" % [a, b])
	assert_eq(s.battle_relation(9, eid, ids[0], ids[1]), [], "not in the battle")
	assert_eq(s.battle_relation(1, eid + 1000, ids[0], ids[1]), [], "no such battle")


## The overworld forecast keeps the last result per player and battle, and any
## draft change in that battle clears it (battle_relation joins its contacts).
## The fixture's enemy is never in sight, so no contact is forecast here: the
## contact join itself is covered through BattleSession above.
func test_overworld_forecast_is_cached_per_battle_and_cleared_by_a_draft() -> void:
	var r := _battle_session()
	var s: OverworldSession = r[0]
	var eid: int = r[1]
	assert_ne(eid, -1, "a battle in Planning")
	if eid == -1:
		return
	var st := (s.battles[eid] as OverworldBattle).state
	var own: int = _ids(st)[0]
	s.forecast_battle(1, eid, [{"squad": own, "type": "hold"}])
	assert_true(s._forecasts.has(eid), "the forecast is kept for the battle")
	assert_true((s._forecasts[eid] as Dictionary).has(1), "and for the player")
	s.submit_battle_orders(1, eid, [{"squad": own, "type": "hold"}])
	assert_false(s._forecasts.has(eid), "an order draft clears it")
	assert_eq(s.battle_relation(1, eid, own, _ids(st)[1]),
		SquadRelation.facts(st, 1, own, _ids(st)[1]), "no contact fact without a forecast")
