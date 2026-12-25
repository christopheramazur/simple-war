extends GutTest
## Surveyed ground and high ground (GDD 02 §2.9): beyond its sight a force
## makes out landmarks, never what else is there or who holds it.
## Field commanders here see 3 hexes and survey 2 more.

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _cache: Dictionary = {}


func _s(changes: Dictionary = {"field_commander": {"survey": 2}, "hex_village": {"landmark": true}}) -> OverworldState:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return Bed.state(_cache[changes])


func _known(s: OverworldState, player: int, col: int, row: int) -> Array:
	var e: Dictionary = (OverworldVision.observe(s, player)["surveyed"] as Dictionary).get(Bed.plot(col, row), {})
	return (e.get("features", []) as Array).map(func(f: Dictionary) -> String: return s.rules.feature_ids[f["tmpl"]])


func test_landmarks_are_made_out_beyond_sight() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 9, 6)
	Bed.feature(s, "hex_supply_cache", 9, 6)
	Bed.feature(s, "hex_bandit_camp", 2, 6)
	Bed.commander(s, 1, 5, 6)
	Bed.commander(s, 2, 14, 0)
	OverworldVision.update(s)
	assert_eq(_known(s, 1, 9, 6), ["hex_forest"], "4 hexes away: the forest, not the cache in it")
	assert_eq(_known(s, 1, 2, 6), [], "3 hexes away is in sight, not surveyed")
	assert_true(OverworldVision.explored(s, 1, Bed.plot(2, 6)))
	assert_true((s.surveyed[1] as Dictionary).has(Bed.plot(10, 6)), "5 hexes away: open ground, but known")
	assert_false((s.surveyed[1] as Dictionary).has(Bed.plot(11, 6)), "6 hexes away: unknown")


func test_surveyed_ground_counts_for_routes_not_as_explored() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 9, 6)
	Bed.feature(s, "hex_forest", 12, 6)
	Bed.commander(s, 1, 5, 6)
	OverworldVision.update(s)
	assert_eq(OverworldVision.known_cost(s, 1, Bed.plot(9, 6)), 15, "the forest is known to be slow")
	assert_eq(OverworldVision.known_cost(s, 1, Bed.plot(12, 6)), 10, "the one beyond looks like open ground")
	assert_eq(OverworldVision.known_costs(s, 1)[Bed.plot(9, 6)], 15)
	assert_false(OverworldVision.explored(s, 1, Bed.plot(9, 6)))
	assert_false((OverworldVision.observe(s, 1)["plots"] as Dictionary).has(Bed.plot(9, 6)))
	var ground := OverworldVision.ground_known(s, 1)
	assert_eq([ground[Bed.plot(5, 6)], ground[Bed.plot(9, 6)], ground[Bed.plot(12, 6)]], [1, 1, 0])


func test_a_site_is_made_out_but_not_whose_it_is() -> void:
	var s := _s()
	Bed.feature(s, "hex_village", 9, 6, 2)
	Bed.commander(s, 1, 5, 6)
	OverworldVision.update(s)
	var entry: Dictionary = OverworldVision.observe(s, 1)["surveyed"][Bed.plot(9, 6)]
	var village: Dictionary = entry["features"].back()
	assert_eq(s.rules.feature_ids[village["tmpl"]], "hex_village")
	assert_eq(village["owner"], OverworldSurvey.UNKNOWN_OWNER, "player 2 holds it; from here nobody can tell")


func test_seeing_a_hex_replaces_its_survey() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 9, 6)
	Bed.feature(s, "hex_supply_cache", 9, 6)
	var a := Bed.commander(s, 1, 5, 6)
	OverworldVision.update(s)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(6, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(_known(s, 1, 9, 6), [], "no longer only surveyed")
	var seen: Dictionary = OverworldVision.observe(s, 1)["plots"][Bed.plot(9, 6)]
	assert_eq((seen["features"] as Array).size(), 3, "plains, forest and the cache")


func test_the_way_there_is_surveyed_too() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 13, 6)
	var a := Bed.commander(s, 1, 6, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(7, 6), Vector2i(8, 6), Vector2i(7, 6), Vector2i(6, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(s.commanders.get_value(a, &"plot"), Bed.plot(6, 6), "there and back in one turn")
	assert_eq(_known(s, 1, 13, 6), ["hex_forest"], "made out from the turning point, 5 hexes away")


func test_allies_share_a_survey_and_enemies_do_not() -> void:
	var s := _s()
	s.teams = {1: 1, 2: 1, 3: 2}
	Bed.feature(s, "hex_forest", 9, 6)
	Bed.commander(s, 1, 5, 6)
	Bed.commander(s, 2, 0, 0)
	Bed.commander(s, 3, 15, 11)
	OverworldVision.update(s)
	assert_eq(_known(s, 2, 9, 6), ["hex_forest"], "the ally's survey")
	assert_eq(_known(s, 3, 9, 6), [])


func test_nothing_is_surveyed_without_the_stat() -> void:
	var s := _s({})
	Bed.commander(s, 1, 5, 6)
	OverworldVision.update(s)
	assert_eq(s.surveyed, {})
	assert_eq(OverworldVision.observe(s, 1)["surveyed"], {})


func test_high_ground_sees_further() -> void:
	var s := _s({"hex_hills": {"vantage": 2}})
	Bed.feature(s, "hex_hills", 5, 6)
	var a := Bed.commander(s, 1, 5, 6)
	var on_hill := OverworldStats.sight(s, OverworldStats.COMMANDER, a)
	assert_eq(on_hill["value"], 5)
	assert_eq((on_hill["terms"] as Array).back()["source"], "hex_hills", "the tooltip can say why")
	assert_eq(OverworldVision.sight(s, 1)[Bed.plot(10, 6)], 1)
	s.commanders.set_value(a, &"plot", Bed.plot(4, 6))
	assert_eq(OverworldStats.sight_of(s, OverworldStats.COMMANDER, a), 3, "only from the hill itself")


func test_a_hill_on_the_way_shows_more_mid_turn() -> void:
	var s := _s({"hex_hills": {"vantage": 2}})
	Bed.feature(s, "hex_hills", 6, 6)
	var a := Bed.commander(s, 1, 5, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(6, 6), Vector2i(5, 6)]))
	OverworldTurn.resolve(s)
	assert_true(OverworldVision.explored(s, 1, Bed.plot(11, 6)), "seen from the hill, 5 hexes away")
	assert_eq(OverworldVision.sight(s, 1)[Bed.plot(11, 6)], 0, "and out of sight again")
