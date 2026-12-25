extends GutTest
## The sight log (GDD 02 §2.9): who looked from where, when, during the last
## turn. Events are told to whoever saw the hex when they happened, and a
## client plays the fog back from it. Field commanders here see 3 hexes and
## have 60 movement points on open ground (10 a hex).

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _cache: Dictionary = {}


func _s(changes: Dictionary = {}) -> OverworldState:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return Bed.state(_cache[changes])


## [at, id, plot] of every entry.
func _short(entries: Array) -> Array:
	return entries.map(func(e: PackedInt64Array) -> Array:
		return [e[OverworldSightLog.AT], e[OverworldSightLog.ID], e[OverworldSightLog.PLOT]])


func test_every_step_is_logged_at_its_moment() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6)]))
	OverworldTurn.resolve(s)
	assert_eq(s.sight_log.turn, 0)
	assert_eq(_short(s.sight_log.entries), [[0, a, Bed.plot(4, 6)], [10, a, Bed.plot(5, 6)], [20, a, Bed.plot(6, 6)]])


func test_a_taken_site_looks_for_its_new_owner_once_the_turn_is_over() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 5, 6, 2)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6)]))
	OverworldTurn.resolve(s)
	var theirs := s.sight_log.of_players({2: true})
	assert_eq(_short(theirs), [[0, mine, Bed.plot(5, 6)], [OverworldTurn.AFTER_MOVEMENT, mine, OverworldSightLog.GONE]],
		"it stops looking for the side that lost it")
	var ours := s.sight_log.of_players({1: true}).filter(func(e: PackedInt64Array) -> bool:
		return e[OverworldSightLog.KIND] == OverworldSightLog.FEATURE)
	assert_eq(_short(ours), [[OverworldTurn.AFTER_MOVEMENT, mine, Bed.plot(5, 6)]])


## The scout saw hex (8, 6) from (5, 6), then walked back; the raider crossed
## it after that. The scout's memory says "seen this turn", and it did see
## the hex, but not the raider.
func test_what_happens_after_the_scout_has_left_is_not_told() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 12, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(4, 6), Vector2i(3, 6)]))
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(11, 6), Vector2i(10, 6), Vector2i(9, 6), Vector2i(8, 6)]))
	var ev := OverworldTurn.resolve(s)
	assert_eq(OverworldVision.last_seen(s, 1, Bed.plot(8, 6)), 0, "seen this turn")
	var told := Bed.of(OverworldVision.filter_events(s, 1, ev), &"commander_moved").filter(func(e: SimEvent) -> bool:
		return int(e.data["commander"]) == foe)
	assert_eq(told.size(), 0, "nobody was looking when it came")


## Both step at 10: which of the two was put on the map first makes no
## difference to what either is told.
func test_two_steps_at_one_moment_see_each_other() -> void:
	for first in [1, 2]:
		var s := _s()
		var id := {}
		for p: int in [first, 3 - first]:
			id[p] = Bed.commander(s, p, 4 if p == 1 else 9, 6)
		OverworldOrders.set_route(s, 1, id[1], Bed.route([Vector2i(5, 6)]))
		OverworldOrders.set_route(s, 2, id[2], Bed.route([Vector2i(8, 6)]))
		var ev := OverworldTurn.resolve(s)
		for p: int in [1, 2]:
			var told := Bed.of(OverworldVision.filter_events(s, p, ev), &"commander_moved")
			assert_eq(told.size(), 2, "player %d sees both steps, player %d placed first" % [p, first])


func test_a_player_is_given_only_its_own_side_of_the_log() -> void:
	var s := _s()
	s.teams = {1: 1, 2: 2, 3: 1}
	Bed.commander(s, 1, 4, 6)
	Bed.commander(s, 2, 12, 6)
	Bed.commander(s, 3, 4, 2)
	OverworldTurn.resolve(s)
	var watch: Array = OverworldVision.observe(s, 1)["watch"]
	var whose := watch.map(func(e: PackedInt64Array) -> int: return e[OverworldSightLog.PLAYER])
	assert_eq(whose, [1, 3], "its own and its ally's, never where the enemy looks from")


func test_a_save_keeps_it() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6)]))
	OverworldTurn.resolve(s)
	var back := OverworldSightLog.from_data(bytes_to_var(var_to_bytes(s.sight_log.to_data())))
	assert_eq(back.turn, s.sight_log.turn)
	assert_eq(back.entries, s.sight_log.entries)
	assert_eq(OverworldSightLog.from_data({}).turn, -1, "a save from before it was kept")


func test_events_without_a_log_of_their_turn_go_by_memory() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var ev: Array[SimEvent] = [SimEvent.new(&"guard_returned", {"plot": Bed.plot(5, 6)})]
	OverworldVision.update(s)
	assert_eq(OverworldVision.filter_events(s, 1, ev, s.turn).size(), 1, "seen this turn")
	assert_eq(OverworldVision.filter_events(s, 1, ev, s.turn + 1).size(), 0, "not that turn")
