extends GutTest
## What commanders, places and squads are called (OverworldNames, GDD 03 §3.5):
## each name once, in an order the seed sets, and for life; and a view is told
## only the names of what it has met.

const Bed := preload("res://tests/support/overworld_bed.gd")
const OFFICERS: Array[String] = ["Ada", "Bo", "Cy"]
const NAMED := {"field_commander": {"names": "bed_officers"}, "hex_village": {"names": "bed_places"}, "hex_mine": {"names": "bed_places"}}

static var _cache: Dictionary = {}


func _rules(changes: Dictionary = NAMED) -> OverworldRules:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return _cache[changes]


func _s(seed_value: int = 7) -> OverworldState:
	return OverworldState.create(1, _rules(), seed_value)


func _officers(s: OverworldState, n: int) -> Array:
	return range(n).map(func(i: int) -> String: return s.names.commanders[Bed.commander(s, 1, 1 + i, 1)])


func test_a_name_is_given_once_and_then_with_a_number() -> void:
	var s := _s()
	var given := _officers(s, 4)
	var first := given.slice(0, 3)
	first.sort()
	assert_eq(first, OFFICERS, "the whole pool before any name again")
	assert_true(OFFICERS.any(func(n: String) -> bool: return given[3] == n + " 2"), str(given))


func test_the_seed_sets_the_order() -> void:
	assert_eq(_officers(_s(3), 3), _officers(_s(3), 3))
	var orders := {}
	for sd in 12:
		orders[_officers(_s(sd), 3)] = true
	assert_gt(orders.size(), 2, "another seed, another order")


func test_naming_takes_nothing_from_the_games_own_chance() -> void:
	var named := _s()
	var plain := OverworldState.create(1, _rules({}), 7)
	for s: OverworldState in [named, plain]:
		_officers(s, 3)
		Bed.feature(s, "hex_village", 5, 5)
	assert_eq(named.rng.next_u32(), plain.rng.next_u32())
	assert_eq(plain.names.places, {}, "no pool, no name")


func test_a_place_keeps_its_name_whatever_becomes_of_its_site() -> void:
	var s := _s()
	var fid := Bed.feature(s, "hex_village", 5, 5)
	var called: String = s.names.places[Bed.plot(5, 5)]
	assert_has(["Ashford", "Ashwick", "Elmford", "Elmwick"], called)
	s.features.set_value(fid, &"owner", 2)
	s.remove_feature(fid)
	Bed.feature(s, "hex_mine", 5, 5)
	assert_eq(s.names.places, {Bed.plot(5, 5): called})


func test_a_map_may_name_its_own() -> void:
	var r := Bed.rules(NAMED.merged({"bed": {
		"passes": [{"op": "fill", "feature": "hex_plains"}, {"op": "place", "feature": "hex_village", "col": 3, "row": 3, "called": "Home"},
			{"op": "place", "feature": "hex_supply_cache", "col": 4, "row": 3, "called": "The old well"}],
		"starts": [{"player": 1, "commander": "field_commander", "col": 3, "row": 3, "called": "Mags"}]}}))
	var s := OverworldState.create(1, r, 7)
	assert_eq(s.names.places, {Bed.plot(3, 3): "Home", Bed.plot(4, 3): "The old well"}, "even a site whose kind gives no name")
	assert_eq(r.starts[0]["called"], "Mags")
	assert_eq(s.names.commanders[Commanders.spawn_index(s, 1, r.starts[0]["commander"], r.starts[0]["plot"], "Mags")], "Mags")


func test_without_a_pool_a_commander_goes_by_its_kind() -> void:
	var s := OverworldState.create(1, _rules({}), 7)
	assert_eq(_officers(s, 3), ["Field commander", "Field commander 2", "Field commander 3"])


func test_squads_are_counted_by_side_and_kind_for_life() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 2, 2)
	var led := Array(OverworldArmies.of(s, a)).filter(func(id: int) -> bool: return s.squads.get_value(id, &"own") == 1)
	assert_eq(led.map(func(id: int) -> int: return s.names.led_by[id]), [a], "its own squad goes by the commander")
	var scouts := s.rules.squad_index("scout_team")
	var first := OverworldArmies.add(s, a, scouts)
	var second := OverworldArmies.add(s, a, scouts)
	var theirs := OverworldArmies.raise(s, 2, scouts, -1, -1)
	assert_eq([first, second, theirs].map(func(id: int) -> int: return s.names.squads[id]), [1, 2, 1])
	s.squads.despawn(first)
	assert_eq(s.names.squads[OverworldArmies.add(s, a, scouts)], 3, "a lost squad's number is not given again")
	var shown := OverworldArmies.view(s, a).filter(func(q: Dictionary) -> bool: return q["tmpl"] == scouts)
	assert_eq(shown.map(func(q: Dictionary) -> int: return q["nth"]), [2, 3])


func test_names_are_saved_and_hashed() -> void:
	var s := _s()
	_officers(s, 2)
	Bed.feature(s, "hex_village", 5, 5)
	var t := OverworldState.new(1, _rules(), 0)
	t.restore(s.snapshot())
	assert_eq([t.names.commanders, t.names.places, t.names.squads, t.names.led_by, t.names.raised],
		[s.names.commanders, s.names.places, s.names.squads, s.names.led_by, s.names.raised])
	assert_eq(t.state_hash_hex(), s.state_hash_hex())
	assert_eq(_officers(t, 2), _officers(s, 2), "and the next names are the same")
	t.names.places[Bed.plot(5, 5)] = "Elsewhere"
	assert_ne(t.state_hash_hex(), s.state_hash_hex())
	assert_ne(s.names.places[Bed.plot(5, 5)], "Elsewhere", "a snapshot is a copy")


# --- who is told ------------------------------------------------------------------

func _told(s: OverworldState, player: int) -> Dictionary:
	return OverworldVision.observe(s, player)["names"]


func test_a_view_is_told_the_names_of_what_it_has_met() -> void:
	var s := _s()
	var mine := Bed.commander(s, 1, 2, 6)
	var foe := Bed.commander(s, 2, 13, 6)
	Bed.feature(s, "hex_village", 3, 6)
	Bed.feature(s, "hex_village", 12, 6)
	OverworldVision.update(s)
	assert_eq(_told(s, 1), {"commanders": {mine: s.names.commanders[mine]}, "places": {Bed.plot(3, 6): s.names.places[Bed.plot(3, 6)]}})
	assert_eq(OverworldVision.observe(s, Perspective.omniscient())["names"], s.names.all())
	s.commanders.set_value(foe, &"plot", Bed.plot(4, 6))
	OverworldVision.update(s)
	assert_eq(_told(s, 1)["commanders"].keys(), [mine, foe], "met")


func test_a_name_stays_known_while_its_bearer_is_a_contact() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 6, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6), Vector2i(10, 6)]))
	OverworldTurn.resolve(s)
	assert_does_not_have(OverworldVision.observe(s, 1)["commanders"].map(func(c: Dictionary) -> int: return c["id"]), foe)
	assert_has(_told(s, 1)["commanders"], foe, "it was seen to leave")


func test_a_fallen_commander_is_named_in_what_is_told_of_it() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 14, 10)
	OverworldVision.update(s)
	var names := _told(s, 1)
	assert_does_not_have(names["commanders"], foe)
	s.commanders.despawn(foe)
	OverworldVision.name_in_events(s, [SimEvent.new(&"commander_defeated", {"commander": foe, "player": 2, "plot": 3})] as Array[SimEvent], names)
	assert_eq(names["commanders"][foe], s.names.commanders[foe])
