extends GutTest
## Turning squads after deployment: an order's "facing" is the way the squad
## faces once it stands. A hold with a facing turns it in place; a move ends
## on it; the units wheel into the turned formation.

const ONE := Fixed.ONE
const SOUTH := Fixed.ANGLE_FULL / 4

static var _rules: BattleRules


func _r() -> BattleRules:
	if _rules == null:
		var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
		_rules = BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	return _rules


func _state() -> Array:
	var s := BattleState.new(1, _r(), 1)
	var sid := BattleSetup.spawn_squad(s, 1, _r().squad_index("rifle_squad"), 60 * ONE, 110 * ONE, 0)
	Centroids.update(s)
	return [s, sid]


func _run(s: BattleState, ticks: int) -> void:
	var sim := BattleSim.new()
	for _t in ticks:
		sim.runner.step(s)


func _unit_spread(s: BattleState, row: int) -> Vector2:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for urow in Centroids.units_of(s, row):
		var p := Vector2(s.units.x[urow], s.units.y[urow]) / ONE
		lo = lo.min(p)
		hi = hi.max(p)
	return hi - lo


func test_a_hold_with_a_facing_turns_the_squad_in_place() -> void:
	var a := _state()
	var s: BattleState = a[0]
	var sid: int = a[1]
	var row := s.squads.row_of(sid)
	var before := Vector2(s.squads.cx[row], s.squads.cy[row]) / ONE
	var wide := _unit_spread(s, row)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": sid, "type": "hold", "facing": SOUTH}]), PackedStringArray())
	_run(s, 60)
	assert_eq(s.squads.facing[row], SOUTH)
	var after := Vector2(s.squads.cx[row], s.squads.cy[row]) / ONE
	assert_lt(before.distance_to(after), 3.0, "it turned where it stood")
	var turned := _unit_spread(s, row)
	assert_gt(turned.x, turned.y, "the line now runs east-west (it ran %s, now %s)" % [wide, turned])


func test_a_move_ends_on_its_facing() -> void:
	var a := _state()
	var s: BattleState = a[0]
	var sid: int = a[1]
	var row := s.squads.row_of(sid)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": sid, "type": "move", "x": 80 * ONE, "y": 110 * ONE, "facing": SOUTH}]), PackedStringArray())
	_run(s, 20)
	assert_ne(s.squads.facing[row], SOUTH, "walking east, it faces its way")
	_run(s, 150)
	assert_eq(s.squads.facing[row], SOUTH, "standing at its point, it takes the order's facing")


func test_a_new_order_without_a_facing_clears_it() -> void:
	var a := _state()
	var s: BattleState = a[0]
	var sid: int = a[1]
	var row := s.squads.row_of(sid)
	BattleOrders.apply(s, 1, [{"squad": sid, "type": "hold", "facing": SOUTH}])
	assert_eq(s.squads.end_facing[row], SOUTH)
	BattleOrders.apply(s, 1, [{"squad": sid, "type": "hold"}])
	assert_eq(s.squads.end_facing[row], -1)


func test_facing_is_checked() -> void:
	var a := _state()
	var s: BattleState = a[0]
	var sid: int = a[1]
	assert_string_contains(BattleOrders.validate(s, 1, {"squad": sid, "type": "hold", "facing": -5}), "facing")
	assert_string_contains(BattleOrders.validate(s, 1, {"squad": sid, "type": "hold", "facing": "south"}), "facing")
	assert_string_contains(BattleOrders.validate(s, 1, {"squad": sid, "type": "fall_back", "facing": SOUTH}), "facing")
	assert_eq(BattleOrders.validate(s, 1, {"squad": sid, "type": "move", "x": ONE, "y": ONE, "facing": SOUTH}), "")


func test_an_unused_facing_leaves_the_hash_alone() -> void:
	var a := _state()
	var b := _state()
	BattleOrders.apply(a[0], 1, [{"squad": a[1], "type": "hold"}])
	BattleOrders.apply(b[0], 1, [{"squad": b[1], "type": "hold", "facing": SOUTH}])
	assert_ne((a[0] as BattleState).state_hash(), (b[0] as BattleState).state_hash(), "a set facing is state")
	var c := _state()
	assert_eq((c[0] as BattleState).state_hash(), (_state()[0] as BattleState).state_hash())
