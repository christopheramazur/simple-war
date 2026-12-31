extends GutTest
## One squad under the momentum movement model (GDD 02 §2.16, sw-ln92.3): what
## the workshop scenarios mf1_walk_* and mf1_door_* can't show. Those check how
## it walks; these check that it is fair, saved, and told to the right side.

const ONE := Fixed.ONE
const HEIGHT := 150

static var _loader: PackageLoader
static var _kept := {}


## Core rules with the momentum model on Crossroads, `walls` built in
## ([x, y, w, h] each) and the rifle squad `n` strong.
func _rules(walls: Array = [], n: int = 10, movement: Dictionary = {"model": "momentum"}) -> BattleRules:
	var key := str([walls, n, movement])
	if _kept.has(key):
		return _kept[key]
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		match d.get("id"):
			"standard":
				d["values"]["movement"] = (d["values"].get("movement", {}) as Dictionary).merged(movement, true)
			"crossroads_map":
				var cells: Array = d["values"].get("cells", [])
				for w: Array in walls:
					cells.append({"feature": "wall", "x": w[0], "y": w[1], "w": w[2], "h": w[3]})
				d["values"]["cells"] = cells
			"rifle_squad":
				d["values"]["members"] = [{"unit": "trooper", "count": n}]
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	var r := BattleRules.compile(t, "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	_kept[key] = r
	return r


## The momentum model with troopers `foot` m across and `clear` m between them.
func _sized(foot: Variant, clear: Variant) -> Dictionary:
	return {"model": "momentum", "footprint_m": {"small": foot, "medium": foot, "large": foot, "huge": foot}, "clear_ground_m": clear}


## A wall right across the map at x = 90, with a door `wide` m wide from y.
func _wall(y: int, wide: int) -> Array:
	return [[90, 0, 2, y], [90, y + wide, 2, HEIGHT - y - wide]]


func _place(s: BattleState, player: int, x: int, y: int, facing: int = 0) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index("rifle_squad"), x, y, facing)
	for row in Centroids.units_of(s, s.squads.row_of(sid)):
		s.units.set_value(s.units.id_at(row), &"weapon", -1)
	Centroids.update(s)
	return sid


func _run(s: BattleState, ticks: int, each: Callable = Callable()) -> void:
	var sim := BattleSim.new()
	for _t in ticks:
		sim.runner.step(s)
		if each.is_valid():
			each.call()


func _order(s: BattleState, player: int, o: Dictionary) -> PackedStringArray:
	return BattleOrders.apply(s, player, [o])


# --- fair sides ---------------------------------------------------------------

## Two squads with mirrored orders, over ground that is its own mirror image,
## stay each other's mirror image.
func _mirrored(walls: Array, n: int, from: Array, to: Array, ticks: int, movement: Dictionary = {"model": "momentum"}) -> void:
	var r := _rules(walls, n, movement)
	var c := Centroids.mirror_centre(r)
	var s := BattleState.new(1, r, 1)
	var a := _place(s, 1, from[0] * ONE, from[1] * ONE)
	var b := _place(s, 2, 2 * c[0] - from[0] * ONE, 2 * c[1] - from[1] * ONE, Fixed.ANGLE_HALF)
	assert_eq(_order(s, 1, {"squad": a, "type": "move", "x": to[0] * ONE, "y": to[1] * ONE}), PackedStringArray())
	assert_eq(_order(s, 2, {"squad": b, "type": "move", "x": 2 * c[0] - to[0] * ONE, "y": 2 * c[1] - to[1] * ONE}), PackedStringArray())
	var mine := Centroids.units_of(s, s.squads.row_of(a))
	var theirs := Centroids.units_of(s, s.squads.row_of(b))
	var start := s.units.x[mine[0]]
	var broke := [-1]
	_run(s, ticks, func() -> void:
		if broke[0] >= 0:
			return
		for i in mine.size():
			if s.units.x[mine[i]] + s.units.x[theirs[i]] != 2 * c[0] or s.units.y[mine[i]] + s.units.y[theirs[i]] != 2 * c[1]:
				broke[0] = s.tick
				return)
	assert_eq(broke[0], -1, "the mirror breaks at tick %d (%s)" % [broke[0], movement])
	assert_gt(absi(s.units.x[mine[0]] - start), 10 * ONE, "they walked")


## At every size, tight and wide: a crowd in a door has more than one unit in a
## unit's way, and places on whole metres stand on the edge of two cells.
func test_mirrored_squads_walk_mirrored_through_a_door() -> void:
	for body: Array in [["0.5", "0.5"], [1, 1], ["1.5", 1], [2, 0], [2, 2]]:
		for wide in [3, 4]:
			var movement := _sized(body[0], body[1])
			var r := _rules([], 10, movement)
			var walls := _wall(73, wide)
			for w: Array in _wall(73, wide):
				walls.append([r.width - w[0] - w[2], HEIGHT - w[1] - w[3], w[2], w[3]])
			_mirrored(walls, 10, [70, 75], [110, 75], 10 * r.tps, movement)


func test_mirrored_squads_meet_mirrored() -> void:
	var r := _rules()
	var y := r.height / 2
	_mirrored([], 5, [r.width / 2 - 25, y - 2], [r.width / 2 + 20, y + 1], 14 * r.tps)


# --- saving -------------------------------------------------------------------

func test_a_battle_saved_in_a_doorway_goes_on_the_same() -> void:
	var r := _rules(_wall(73, 4))
	var s := BattleState.new(1, r, 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	assert_eq(_order(s, 1, {"squad": sid, "type": "move", "x": 105 * ONE, "y": 75 * ONE,
		"then": [{"type": "stop"}, {"type": "move", "x": 105 * ONE, "y": 90 * ONE}]}), PackedStringArray())
	_run(s, 5 * r.tps)
	var copy := BattleState.new(1, r.forecast_copy(), 1)
	copy.restore(s.snapshot())
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "saved whole")
	assert_true(copy.order_queue.has(sid), "the chain is saved")
	_run(s, 15 * r.tps)
	_run(copy, 15 * r.tps)
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "and plays on the same, with cold caches")


func test_the_layout_is_the_same_from_a_cold_cache() -> void:
	var r := _rules(_wall(73, 4))
	var s := BattleState.new(1, r, 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	_order(s, 1, {"squad": sid, "type": "move", "x": 105 * ONE, "y": 75 * ONE})
	var row := s.squads.row_of(sid)
	var bad := [0]
	_run(s, 10 * r.tps, func() -> void:
		var warm := SquadLayout.of(s, row).duplicate(true)
		r.routes.fits.clear()
		bad[0] += int(SquadLayout.of(s, row) != warm))
	assert_eq(bad[0], 0)


func test_a_chain_is_part_of_the_hash() -> void:
	var s := BattleState.new(1, _rules(), 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	_order(s, 1, {"squad": sid, "type": "move", "x": 105 * ONE, "y": 75 * ONE})
	var plain := s.state_hash_hex()
	OrderChain.add(s, sid, [{"type": "stop"}])
	assert_ne(s.state_hash_hex(), plain)


# --- orders -------------------------------------------------------------------

func test_what_a_chain_may_hold() -> void:
	var s := BattleState.new(1, _rules(), 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	var go := {"type": "move", "x": 90 * ONE, "y": 75 * ONE}
	var said := func(then: Variant, type: String = "move") -> String:
		return BattleOrders.validate(s, 1, {"squad": sid, "type": type, "x": 90 * ONE, "y": 75 * ONE, "then": then})
	assert_eq(said.call([{"type": "stop"}, go, {"type": "hold"}]), "")
	assert_ne(said.call([{"type": "hold"}, go]), "", "nothing follows a hold")
	assert_ne(said.call([go], "hold"), "", "nor one that comes first")
	assert_ne(said.call([{"type": "dance"}]), "", "no such order")
	assert_ne(said.call([go.merged({"abilities": []})]), "", "a link takes no abilities")
	assert_ne(said.call("stop"), "", "a list")
	var long := []
	for i in OrderChain.MOST + 1:
		long.append(go)
	assert_ne(said.call(long), "", "a chain has an end")


func test_the_old_model_refuses_what_it_cannot_do() -> void:
	var s := BattleState.new(1, _rules([], 10, {"model": "anchor"}), 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	var go := {"squad": sid, "type": "move", "x": 90 * ONE, "y": 75 * ONE}
	assert_ne(BattleOrders.validate(s, 1, {"squad": sid, "type": "stop"}), "")
	assert_ne(BattleOrders.validate(s, 1, go.merged({"then": [{"type": "stop"}]})), "")
	assert_eq(BattleOrders.validate(s, 1, go), "")


func test_idle_holding_and_stop() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	var row := s.squads.row_of(sid)
	assert_eq(BattleOrders.order_name(s, row), "idle", "no order yet")
	_order(s, 1, {"squad": sid, "type": "hold"})
	assert_eq(BattleOrders.order_name(s, row), "hold")
	_order(s, 1, {"squad": sid, "type": "move", "x": 120 * ONE, "y": 75 * ONE, "then": [{"type": "move", "x": 120 * ONE, "y": 95 * ONE}]})
	assert_eq(BattleOrders.order_name(s, row), "move")
	_run(s, 3 * r.tps)
	_order(s, 1, {"squad": sid, "type": "stop"})
	assert_eq(BattleOrders.order_name(s, row), "idle")
	assert_false(s.order_queue.has(sid), "the rest of the chain is dropped")
	var at := s.squads.ax[row]
	_run(s, 3 * r.tps)
	assert_eq(s.squads.ax[row], at, "it stays where it stopped")


# --- blocked ------------------------------------------------------------------

func test_a_blocked_squad_says_so_once_and_to_its_own_side() -> void:
	var r := _rules(_wall(75, 1), 20)
	var s := BattleState.new(1, r, 1)
	var sid := _place(s, 1, 80 * ONE, 75 * ONE)
	var row := s.squads.row_of(sid)
	var o := {"squad": sid, "type": "move", "x": 110 * ONE, "y": 75 * ONE}
	assert_true(sid in IntentForecast.run(s, BattleSim.new(), 1, [o])["blocked"], "the forecast shows it in planning")
	assert_false(sid in IntentForecast.run(s, BattleSim.new(), 2, [])["blocked"], "not to the other side")
	_order(s, 1, o)
	var told := [0]
	_run(s, 8 * r.tps, func() -> void:
		for e in s.turn_log:
			told[0] += int(e.type == &"squad_blocked")
		s.turn_log.clear())
	assert_eq(s.squads.blocked[row], 1)
	assert_eq(told[0], 1, "one alert")
	assert_lt(s.squads.ax[row], 90 * ONE, "it waits before the wall")
	_order(s, 1, {"squad": sid, "type": "move", "x": 60 * ONE, "y": 75 * ONE})
	_run(s, 2)
	assert_eq(s.squads.blocked[row], 0, "a way it can go")


# --- footprints ---------------------------------------------------------------

func test_shapes_overlap_as_drawn() -> void:
	var sq := Footprint.SQUARE
	var ts := Footprint.TURNING_SQUARE
	var ci := Footprint.CIRCLE
	assert_false(Footprint.overlap(sq, ONE, 0, sq, ONE, 0, 2 * ONE, 0), "side by side")
	assert_true(Footprint.overlap(sq, ONE, 0, sq, ONE, 0, 2 * ONE - 1, 2 * ONE - 1), "corner in corner")
	assert_false(Footprint.overlap(ci, ONE, 0, ci, ONE, 0, 3 * ONE / 2, 3 * ONE / 2), "circles have no corners")
	assert_true(Footprint.overlap(ts, ONE, Fixed.ANGLE_FULL / 8, sq, ONE, 0, 9 * ONE / 4, 0), "a turned corner reaches out")
	assert_false(Footprint.overlap(ts, ONE, 0, sq, ONE, 0, 9 * ONE / 4, 0))


func test_a_new_squad_stands_apart() -> void:
	for n: int in [5, 20, 50]:
		var s := BattleState.new(1, _rules([], n), 1)
		_place(s, 1, 80 * ONE, 75 * ONE)
		var u := s.units
		var near := 1 << 62
		for a in u.count():
			for b in a:
				near = mini(near, maxi(absi(u.x[a] - u.x[b]), absi(u.y[a] - u.y[b])))
		assert_true(near >= 2 * ONE, "%d units: %.2f m between the nearest two" % [n, float(near) / ONE])


# --- sizes are data ----------------------------------------------------------

## Footprint, spacing, coherency and the gap a squad needs all follow the
## ruleset's two numbers; no other data and no code knows a size.
func test_everything_follows_the_size_in_the_ruleset() -> void:
	var before := 0
	for foot in [1, 2, 3]:
		var r := _rules([], 10, _sized(foot, foot))
		var t := r.squad_index("rifle_squad")
		assert_eq(r.sq_foot[t], foot * ONE)
		assert_eq(r.sq_spacing[t], 2 * foot * ONE)
		assert_eq(r.ut_hit[r.sq_members[t][0]], foot * ONE, "shots hit what stands there")
		assert_eq(r.sq_coherency[t], 9 * foot * ONE + r.motion.coherency_room, "nine half spacings to the end of the line")
		var files := GapCheck.files(r, r.sq_foot[t], 50, 20 * ONE)
		var need := GapCheck.cells(r, GapCheck.width(r, r.sq_foot[t], files))
		assert_gt(need, before, "a bigger body needs a wider gap")
		before = need


func test_a_ruleset_that_leaves_a_number_out_is_told_which() -> void:
	var r := _rules()
	var whole: Dictionary = {}
	for d: Dictionary in _loader.defs:
		if d.get("id") == "standard":
			whole = d["values"]["movement"]
	r.errors = PackedStringArray()
	MotionRules.compile(r, whole)
	assert_eq(r.errors, PackedStringArray(), "core sets them all")
	for key: String in whole:
		if key == "model":
			continue
		var less := whole.duplicate(true)
		less.erase(key)
		r.errors = PackedStringArray()
		MotionRules.compile(r, less)
		assert_string_contains("\n".join(r.errors), "movement." + key)
	r.errors = PackedStringArray()
