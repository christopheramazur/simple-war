extends GutTest
## Claims (GDD 02 §2.9): a commander takes unowned sites within its claim
## radius without entering them. Field commanders here claim 1 hex around
## their path and have 60 movement points on open ground (10 a hex).

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _cache: Dictionary = {}


func _s(changes: Dictionary = {"field_commander": {"claim": 1}}) -> OverworldState:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return Bed.state(_cache[changes])


func _go(s: OverworldState, player: int, cid: int, cells: Array) -> void:
	assert_eq(OverworldOrders.set_route(s, player, cid, Bed.route(cells)), "")


func test_a_site_beside_the_path_is_taken_in_passing() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 7, 6)
	var a := Bed.commander(s, 1, 4, 5)
	_go(s, 1, a, [Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5)])
	var ev := OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 1)
	var took := Bed.of(ev, &"feature_captured")
	assert_eq(took.size(), 1)
	var beside := -1
	for i in 5:
		if beside < 0 and Hex.plot_distance(Bed.plot(5 + i, 5), Bed.plot(7, 6), Bed.W) == 1:
			beside = 10 * (i + 1)
	assert_eq(took[0].at, beside, "when it entered the first hex beside the mine")
	assert_eq(s.commanders.get_value(a, &"plot"), Bed.plot(9, 5), "without stopping or leaving its route")


func test_a_cache_beside_the_path_is_picked_up() -> void:
	var s := _s()
	Bed.feature(s, "hex_supply_cache", 7, 6)
	var a := Bed.commander(s, 1, 4, 6)
	_go(s, 1, a, [Vector2i(5, 6), Vector2i(6, 6)])
	var ev := OverworldTurn.resolve(s)
	assert_eq(Bed.of(ev, &"cache_picked").size(), 1)
	assert_eq(s.value_of(1), 5)


func test_a_commander_that_stands_still_claims_around_it() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 5, 6)
	Bed.commander(s, 1, 4, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 1)


func test_without_the_stat_a_site_has_to_be_entered() -> void:
	var s := _s({})
	var mine := Bed.feature(s, "hex_mine", 5, 6)
	Bed.commander(s, 1, 4, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 0)


func test_an_enemy_site_has_to_be_entered() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 5, 6, 2)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 2)
	_go(s, 1, a, [Vector2i(5, 6)])
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 1)


func test_a_guarded_hex_is_not_claimed() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 5, 6)
	Bed.feature(s, "hex_bandit_camp", 5, 6)
	Bed.commander(s, 1, 4, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 0)


func test_a_garrisoned_hex_is_not_claimed() -> void:
	var s := _s()
	var foe := Bed.commander(s, 2, 5, 6)
	Detachments.drop(s, foe, Bed.plot(5, 6))
	s.commanders.set_value(foe, &"plot", Bed.plot(14, 6))
	var mine := Bed.feature(s, "hex_mine", 5, 6)
	Bed.commander(s, 1, 4, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 0, "player 2's squads stand on it")


func test_the_first_to_come_by_takes_it() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 8, 6)
	var a := Bed.commander(s, 1, 6, 6)
	var b := Bed.commander(s, 2, 12, 6)
	_go(s, 1, a, [Vector2i(7, 6)])
	_go(s, 2, b, [Vector2i(11, 6), Vector2i(10, 6), Vector2i(9, 6)])
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 1, "there at 10 points; the other side at 30")


## Both sides come beside the mine at the same moment: nobody takes it from
## there, whichever commander the engine works out first.
func test_two_sides_there_at_once_leave_it_to_whoever_enters() -> void:
	for first: int in [1, 2]:
		var s := _s()
		var mine := Bed.feature(s, "hex_mine", 8, 6)
		var by := {}
		for p: int in [first, 3 - first]:
			by[p] = Bed.commander(s, p, 6 if p == 1 else 10, 6)
		_go(s, 1, by[1], [Vector2i(7, 6)])
		_go(s, 2, by[2], [Vector2i(9, 6)])
		OverworldTurn.resolve(s)
		assert_eq(Bed.owner_of(s, mine), 0, "player %d's commander has the lower ID" % first)
		_go(s, 1, by[1], [Vector2i(8, 6)])
		OverworldTurn.resolve(s)
		assert_eq(Bed.owner_of(s, mine), 1, "entering it settles it")


func test_leaving_gives_the_claim_to_the_other_side() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 8, 6)
	var a := Bed.commander(s, 1, 7, 6)
	Bed.commander(s, 2, 9, 6)
	_go(s, 1, a, [Vector2i(6, 6)])
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 2)


func test_a_commander_in_a_battle_claims_nothing() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 6, 6)
	Bed.feature(s, "hex_bandit_camp", 5, 6)
	var a := Bed.commander(s, 1, 4, 6)
	_go(s, 1, a, [Vector2i(5, 6)])
	OverworldTurn.resolve(s)
	assert_gte(s.commanders.get_value(a, &"engagement"), 0)
	assert_eq(Bed.owner_of(s, mine), 0)


## An ally's site is not there for the taking; an enemy's is.
func test_entering_a_held_site_takes_it_from_an_enemy_and_leaves_it_to_an_ally() -> void:
	for allied: bool in [false, true]:
		var s := _s()
		if allied:
			s.teams = {1: 1, 2: 1}
		var mine := Bed.feature(s, "hex_mine", 5, 6)
		s.features.set_value(mine, &"owner", 2)
		var a := Bed.commander(s, 1, 4, 6)
		var route := Bed.route([Vector2i(5, 6)])
		_go(s, 1, a, [Vector2i(5, 6)])
		assert_eq(OverworldOutlook.takes(s, 1, a, route).has(mine), not allied, "what the plan says it brings (allied: %s)" % allied)
		OverworldTurn.resolve(s)
		assert_eq(s.commanders.get_value(a, &"plot"), Bed.plot(5, 6), "it went there")
		assert_eq(Bed.owner_of(s, mine), 2 if allied else 1, "who holds it (allied: %s)" % allied)


func test_an_allys_claim_does_not_contest() -> void:
	var s := _s()
	s.teams = {1: 1, 2: 1}
	var mine := Bed.feature(s, "hex_mine", 8, 6)
	Bed.commander(s, 1, 7, 6)
	Bed.commander(s, 2, 9, 6)
	OverworldTurn.resolve(s)
	assert_eq(Bed.owner_of(s, mine), 1, "the lower commander ID, since either will do")
