extends GutTest
## Contacts (GDD 02 §2.9): where hostile forces were last seen. Field
## commanders here see 3 hexes and have 60 movement points on open ground
## (10 a hex); a sighting is remembered for 3 turns.

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _cache: Dictionary = {}


func _s(changes: Dictionary = {}) -> OverworldState:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return Bed.state(_cache[changes])


func _contacts(s: OverworldState, player: int) -> Array:
	return OverworldVision.observe(s, player)["contacts"]


func test_a_force_that_leaves_sight_leaves_a_contact() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 6, 6)
	OverworldVision.update(s)
	assert_eq(_contacts(s, 1), [], "in sight: it is shown itself")
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6), Vector2i(10, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1).map(func(c: Dictionary) -> int: return c["plot"]), [Bed.plot(8, 6)],
		"sight ends at column 7: it was seen to step on to 8, and no further")


func test_a_force_walked_away_from_leaves_a_contact() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 7, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1), [{"kind": "commander", "id": foe, "player": 2, "tmpl": s.rules.commander_index("field_commander"),
		"plot": Bed.plot(7, 6), "turn": 0}], "where it stood, and nothing about its army")


func test_scouting_past_a_standing_force_leaves_a_contact() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 9, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6), Vector2i(5, 6), Vector2i(4, 6)]))
	OverworldTurn.resolve(s)
	var seen := _contacts(s, 1)
	assert_eq(seen.size(), 1)
	assert_eq([seen[0]["id"], seen[0]["plot"]], [foe, Bed.plot(9, 6)], "glimpsed from the turning point")


## The raider comes into sight while the scout still looks, and both turn
## away at once: it was seen to set out for column 8, and nobody saw where
## it went from there. Both see the same of it, whoever was put on the map
## first: a moment has no order.
func test_a_passing_force_is_placed_where_it_was_last_seen() -> void:
	for scout_first in [true, false]:
		var s := _s()
		var foe := -1 if scout_first else Bed.commander(s, 2, 9, 6)
		var a := Bed.commander(s, 1, 4, 6)
		if scout_first:
			foe = Bed.commander(s, 2, 9, 6)
		OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(4, 6), Vector2i(3, 6), Vector2i(2, 6)]))
		OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(8, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6)]))
		OverworldTurn.resolve(s)
		assert_eq(_contacts(s, 1).map(func(c: Dictionary) -> int: return c["plot"]), [Bed.plot(8, 6)], "scout first: %s" % scout_first)
		assert_eq(_contacts(s, 2).map(func(c: Dictionary) -> int: return c["plot"]), [Bed.plot(3, 6)], "and the scout, as the raider saw it")


func test_a_contact_is_dropped_once_its_hex_is_seen_empty() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 7, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1).size(), 1)
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(8, 6), Vector2i(9, 6), Vector2i(10, 6), Vector2i(11, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1).size(), 1, "it left unseen: the mark stays, wrong as it is")
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(4, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1), [], "the hex is in sight, and empty")
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_contacts(s, 1), [], "it does not come back when the hex goes dark")


func test_a_contact_grows_old() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	Bed.commander(s, 2, 7, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6), Vector2i(2, 6)]))
	OverworldTurn.resolve(s)
	var ages := []
	for i in 4:
		ages.append(_contacts(s, 1).map(func(c: Dictionary) -> int: return s.turn - int(c["turn"])))
		OverworldTurn.resolve(s)
	assert_eq(ages, [[1], [2], [3], []], "kept through contact_turns turns of planning")


func test_a_force_lost_out_of_sight_keeps_its_contact() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 7, 6)
	Bed.commander(s, 2, 15, 0)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6), Vector2i(2, 6)]))
	OverworldTurn.resolve(s)
	s.commanders.despawn(foe)  # someone else's battle, unseen
	OverworldVision.update(s)
	assert_eq(_contacts(s, 1).size(), 1, "losing the mark would say what happened there")


func test_a_map_without_contacts_keeps_none() -> void:
	var s := _s({"bed": {"contact_turns": 0}})
	Bed.commander(s, 1, 4, 6)
	Bed.commander(s, 2, 6, 6)
	OverworldVision.update(s)
	assert_eq(s.contacts, {})


func test_allies_are_never_contacts_and_share_them() -> void:
	var s := _s()
	s.teams = {1: 1, 2: 1, 3: 2}
	var a := Bed.commander(s, 1, 4, 6)
	Bed.commander(s, 2, 0, 0)
	var foe := Bed.commander(s, 3, 7, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6)]))
	OverworldTurn.resolve(s)
	for p in [1, 2]:
		assert_eq(_contacts(s, p).map(func(c: Dictionary) -> int: return c["id"]), [foe], "player %d" % p)


func test_contacts_survive_a_save_and_enter_the_hash() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	Bed.commander(s, 2, 7, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(3, 6)]))
	OverworldTurn.resolve(s)
	var t := Bed.state(s.rules)
	t.restore(s.snapshot())
	assert_eq(_contacts(t, 1), _contacts(s, 1))
	assert_eq(t.state_hash_hex(), s.state_hash_hex())
	t.contacts.clear()
	assert_ne(t.state_hash_hex(), s.state_hash_hex())
