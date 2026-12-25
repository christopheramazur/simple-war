extends GutTest
## OverworldFilm (GDD 04 §4.8): the last overworld turn as one view saw it
## happen, frame by frame. Field commanders here see 3 hexes and have 60
## movement points on open ground (10 a hex).

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _cache: Dictionary = {}


func _s(changes: Dictionary = {}) -> OverworldState:
	if not _cache.has(changes):
		_cache[changes] = Bed.rules(changes)
	return Bed.state(_cache[changes])


## An observation as the session gives it (it adds the map's size and the
## turn's events).
func _obs(s: OverworldState, view: Variant, events: Array[SimEvent] = []) -> Dictionary:
	var o := OverworldVision.observe(s, view)
	o["width"] = s.rules.width
	o["height"] = s.rules.height
	o["events"] = OverworldVision.filter_events(s, view, events).map(func(e: SimEvent) -> Dictionary: return e.to_dict())
	return o


## Resolves the turn and films it for `view`.
func _film(s: OverworldState, view: Variant = 1) -> OverworldFilm:
	OverworldVision.update(s)
	var before := _obs(s, view)
	var events := OverworldTurn.resolve(s)
	return OverworldFilm.new(before, _obs(s, view, events), s.rules)


func _seen(f: Dictionary, col: int, row: int) -> bool:
	return bool((f["plots"].get(Bed.plot(col, row), {}) as Dictionary).get("visible", false))


func _where(f: Dictionary, cid: int) -> int:
	for c: Dictionary in f["commanders"]:
		if int(c["id"]) == cid:
			return c["plot"]
	return -1


func test_the_fog_lifts_and_closes_as_the_scout_walks() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6)]))
	var film := _film(s)
	assert_eq(film.moments, PackedInt64Array([0, 10, 20, 30, 31]))
	assert_false(film.frame(29.0)["plots"].has(Bed.plot(10, 6)), "column 10 is seen from column 7 only")
	assert_true(_seen(film.frame(30.0), 10, 6), "and shows when the scout is there")
	assert_true(_seen(film.frame(0.0), 1, 6), "column 1 is in sight at first")
	assert_false(_seen(film.frame(10.0), 1, 6), "and out of it after the first step")
	assert_true(film.frame(10.0)["plots"].has(Bed.plot(1, 6)), "but remembered")
	assert_eq(_where(film.frame(25.0), a), Bed.plot(6, 6), "it stands on the last hex it entered")


func test_the_last_frame_is_what_the_player_knows_now() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6)]))
	var film := _film(s)
	assert_eq(film.frame(film.span), _obs(s, 1, s.turn_log))
	assert_eq(film.span, 11 + OverworldFilm.TAIL_MP, "the last step, then a tail for the turn's end")


func test_a_site_changes_hands_when_it_is_taken() -> void:
	var s := _s()
	var mine := Bed.feature(s, "hex_mine", 6, 6, 2)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6)]))
	var film := _film(s)
	var owner := func(at: float) -> int:
		return film.frame(at)["plots"][Bed.plot(6, 6)]["features"].filter(func(f: Dictionary) -> bool: return f["id"] == mine)[0]["owner"]
	assert_eq([owner.call(0.0), owner.call(19.9), owner.call(20.0), owner.call(999.0)], [2, 2, 1, 1])


## The cache was out of sight before the turn, so nothing but the event says
## that it ever lay there.
func test_a_cache_found_on_the_way_lies_there_until_it_is_picked_up() -> void:
	var s := _s()
	Bed.feature(s, "hex_supply_cache", 9, 6)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6)]))
	var film := _film(s)
	var lies := func(at: float) -> bool:
		return film.frame(at)["plots"].get(Bed.plot(9, 6), {"features": []})["features"].any(func(f: Dictionary) -> bool:
			return f["tmpl"] == s.rules.feature_index("hex_supply_cache"))
	assert_eq([lies.call(10.0), lies.call(20.0), lies.call(40.0), lies.call(50.0)], [false, true, true, false])


func test_an_enemy_shows_only_while_somebody_looks() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 9, 6)
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(8, 6), Vector2i(7, 6), Vector2i(8, 6), Vector2i(9, 6)]))
	var film := _film(s)
	assert_eq(_where(film.frame(10.0), foe), -1, "column 8 is out of sight")
	assert_eq(_where(film.frame(20.0), foe), Bed.plot(7, 6), "column 7 is in sight")
	assert_eq(_where(film.frame(30.0), foe), -1, "it stepped back out")
	assert_eq(film.frame(20.0)["contacts"], [])
	assert_eq(film.frame(30.0)["contacts"].map(func(c: Dictionary) -> int: return c["plot"]), [Bed.plot(8, 6)], "and left a mark")
	var walks := film.walkers(15.0)
	assert_eq(walks.size(), 1)
	assert_eq([walks[0]["from"], walks[0]["to"], walks[0]["part"], walks[0]["alpha"]], [Bed.plot(8, 6), Bed.plot(7, 6), 0.5, 0.5],
		"half way in, half faded in")
	assert_almost_eq(float(film.walkers(25.0)[0]["alpha"]), 0.5, 0.001, "and out again")
	assert_eq(film.walkers(35.0).size(), 0, "nobody saw the rest")


func test_a_standing_enemy_is_uncovered_and_left_behind() -> void:
	var s := _s()
	var a := Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 9, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6), Vector2i(5, 6)]))
	var film := _film(s)
	assert_eq([_where(film.frame(10.0), foe), _where(film.frame(20.0), foe), _where(film.frame(30.0), foe)], [-1, Bed.plot(9, 6), -1])


func test_ground_is_made_out_ahead_of_being_seen() -> void:
	var s := _s({"field_commander": {"survey": 2}})
	Bed.feature(s, "hex_forest", 9, 6)
	Bed.feature(s, "hex_supply_cache", 9, 6)
	var a := Bed.commander(s, 1, 3, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(4, 6), Vector2i(5, 6), Vector2i(6, 6)]))
	var film := _film(s)
	var p := Bed.plot(9, 6)
	assert_false(film.frame(0.0)["surveyed"].has(p))
	assert_eq(film.frame(10.0)["surveyed"][p]["features"].map(func(f: Dictionary) -> Array: return [f["tmpl"], f["owner"]]),
		[[s.rules.feature_index("hex_forest"), OverworldSurvey.UNKNOWN_OWNER]], "the forest, not the cache in it")
	assert_false(film.frame(10.0)["plots"].has(p))
	assert_true(film.frame(30.0)["plots"].has(p), "then it is in sight")
	assert_false(film.frame(30.0)["surveyed"].has(p))


func test_steps_take_what_the_ground_costs() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 6, 6)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6)]))
	var film := _film(s)
	assert_almost_eq(float(film.walkers(2.5)[0]["part"]), 0.25, 0.001)
	assert_almost_eq(float(film.walkers(13.0)[0]["part"]), 0.2, 0.001, "15 points into the forest")
	assert_eq(film.place_of(a, 26.0), [Bed.plot(6, 6), Bed.plot(6, 6), 0.0], "then it stands")


func test_a_turn_without_a_step_is_still() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	assert_true(_film(s).is_still())
	var t := _s()
	var a := Bed.commander(t, 1, 4, 6)
	OverworldOrders.set_route(t, 1, a, Bed.route([Vector2i(5, 6)]))
	assert_false(_film(t).is_still())


func test_whoever_sees_everything_sees_all_of_it() -> void:
	var s := _s()
	Bed.commander(s, 1, 4, 6)
	var foe := Bed.commander(s, 2, 12, 6)
	OverworldOrders.set_route(s, 2, foe, Bed.route([Vector2i(11, 6), Vector2i(10, 6)]))
	var film := _film(s, Perspective.omniscient())
	assert_eq(_where(film.frame(10.0), foe), Bed.plot(11, 6))
	assert_eq(film.frame(10.0)["plots"].values().filter(func(e: Dictionary) -> bool: return not e["visible"]).size(), 0)


func test_events_are_handed_out_once_in_their_order() -> void:
	var s := _s()
	Bed.feature(s, "hex_mine", 5, 6)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6)]))
	var film := _film(s)
	var types := []
	var from := -1.0
	while from < film.span:
		types.append_array(film.events_between(from, from + 7.0).map(func(e: Dictionary) -> StringName: return e["type"]))
		from += 7.0
	assert_eq(types, [&"commander_moved", &"feature_captured", &"commander_moved", &"value_changed"])


## The film works the turn's end out for itself from what it was told, and
## has to arrive at what the rules say: AI against AI, every kind of view.
## The mirror match has battles that lift the fog's own sources, forces that
## step out of sight at the moment the scout turns away, and old contacts.
func test_its_own_ending_is_the_real_one() -> void:
	for game: Array in [["skirmish_seeded", 1, 6], ["skirmish_mirror", 1, 14]]:
		var x := MatchDriver.play_session(game[0], game[1])
		x.open_view = true
		var seats := MatchDriver.opponents(x, -1, "profile_utility", game[1])
		var views: Array[Perspective] = [Perspective.of_player(1), Perspective.of_player(2), Perspective.all_players(), Perspective.omniscient()]
		var steps := 0
		for turn in int(game[2]):
			var before := views.map(func(v: Perspective) -> Dictionary: return x.observe(v))
			HeadlessOverworld.play(x, seats, turn + 1)
			if x.turns_resolved() != turn + 1:
				break
			for i in views.size():
				var after := x.observe(views[i])
				var film := OverworldFilm.new(before[i], after, x.rules)
				var n := film.moments.size()
				steps += n - 2
				var made := film._make(n - 1, film.frame_of(maxi(n - 2, 0)))
				var where := "%s, turn %d, view %s" % [game[0], turn, views[i].key()]
				assert_eq(_visible(made), _visible(after), "in sight, " + where)
				assert_eq(_owners(made), _owners(after), "sites, " + where)
				# Contacts grow old when the turn ends, which only the last frame shows.
				var oldest := turn - x.rules.contact_turns
				assert_eq(_places(made, oldest), _places(after, oldest), "forces, " + where)
		assert_gt(steps, 20, "the players did move")


func _visible(o: Dictionary) -> Array:
	var out: Array = o["plots"].keys().filter(func(p: int) -> bool: return o["plots"][p]["visible"])
	out.sort()
	return out


## "plot:feature:owner" of everything known.
func _owners(o: Dictionary) -> Array:
	var out := []
	for p: int in o["plots"]:
		for f: Dictionary in o["plots"][p]["features"]:
			out.append("%d:%d:%d" % [p, f["id"], f["owner"]])
	out.sort()
	return out


## Every force shown, and every contact newer than turn `oldest`.
func _places(o: Dictionary, oldest: int) -> Array:
	var out := []
	for c: Dictionary in o["commanders"]:
		out.append("c%d@%d" % [c["id"], c["plot"]])
	for d: Dictionary in o["detachments"]:
		out.append("d%d@%d" % [d["id"], d["plot"]])
	for c: Dictionary in o["contacts"]:
		if int(c["turn"]) > oldest:
			out.append("?%s%d@%d" % [c["kind"], c["id"], c["plot"]])
	out.sort()
	return out
