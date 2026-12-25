extends GutTest
## Every overworld event says when in the turn it happened (SimEvent.at, GDD
## 04 §4.3): during movement the points spent by then, after it
## OverworldTurn.AFTER_MOVEMENT. Playback shows the turn by it.
## Field commanders have 60 movement points; open ground costs 10 a hex, a
## forest 15.

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _rules_cache: OverworldRules


func _s() -> OverworldState:
	if _rules_cache == null:
		_rules_cache = Bed.rules()
	return Bed.state(_rules_cache)


func _at(events: Array[SimEvent]) -> Array:
	return events.map(func(e: SimEvent) -> int: return e.at)


func test_moves_and_captures_carry_the_points_spent() -> void:
	var s := _s()
	Bed.feature(s, "hex_forest", 6, 6)
	Bed.feature(s, "hex_mine", 6, 6)
	var a := Bed.commander(s, 1, 4, 6)
	OverworldOrders.set_route(s, 1, a, Bed.route([Vector2i(5, 6), Vector2i(6, 6), Vector2i(7, 6)]))
	var ev := OverworldTurn.resolve(s)
	assert_eq(_at(Bed.of(ev, &"commander_moved")), [10, 25, 35])
	assert_eq(_at(Bed.of(ev, &"feature_captured")), [25], "taken on entering it")


func test_what_follows_movement_is_marked_so() -> void:
	var s := _s()
	Bed.feature(s, "hex_mine", 0, 0, 1)
	Bed.commander(s, 1, 4, 6)
	var ev := OverworldTurn.resolve(s)
	assert_eq(_at(Bed.of(ev, &"value_changed")), [OverworldTurn.AFTER_MOVEMENT], "income comes after everyone has moved")
	assert_eq(s.events.at, 0, "the next tick starts from 0")


func test_times_never_run_backwards() -> void:
	var s := OverworldState.create(1, Bed.rules({"field_commander": {"claim": 1}}, "test_vale"), 7)
	var a := Bed.commander(s, 1, 2, 6)
	var b := Bed.commander(s, 2, 13, 5)
	OverworldOrders.set_route(s, 1, a, OverworldPath.find(s, Bed.plot(2, 6), Bed.plot(8, 6)).slice(0, 5))
	OverworldOrders.set_route(s, 2, b, OverworldPath.find(s, Bed.plot(13, 5), Bed.plot(8, 6)).slice(0, 5))
	var last := 0
	for e in OverworldTurn.resolve(s):
		assert_gte(e.at, last, "%s" % e.type)
		last = e.at


func test_the_time_is_kept_in_a_save() -> void:
	var e := SimEvent.new(&"commander_moved", {"commander": 1})
	e.at = 25
	assert_eq(SimEvent.from_dict(e.to_dict()).at, 25)
	var old := e.to_dict()
	old.erase("at")
	assert_eq(SimEvent.from_dict(old).at, 0, "a save from before events had a time")
