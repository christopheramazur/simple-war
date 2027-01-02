extends GutTest
## Fog of war in battles (GDD 02 §2.16 Fog of war, MF1Q11; sw-ln92.12): what a
## side's picture holds, that its routes come from the picture alone, and that
## the picture is state. Where the terrain leaves the sim is checked by
## tests/api/test_fog_leaks.gd.

const ONE := Fixed.ONE

static var _loader: PackageLoader
static var _kept := {}


## Core rules with fog on Crossroads holding only `cells` ([feature, x, y, w,
## h]). Rifle squads are `n` troopers who see `sight` metres.
func _rules(cells: Array, n: int = 5, sight: int = 40, fog: Dictionary = {}) -> BattleRules:
	var key := str([cells, n, sight, fog])
	if _kept.has(key):
		return _kept[key]
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		var v: Dictionary = d["values"]
		match d.get("id"):
			"standard":
				v["movement"] = (v["movement"] as Dictionary).merged({"model": "momentum"}, true)
				v["bodies"] = (v["bodies"] as Dictionary).merged({"blocking": true}, true)
				v["fog"] = (v["fog"] as Dictionary).merged({"enabled": true}, true).merged(fog, true)
			"crossroads_map":
				var all := []
				for w: Array in cells:
					all.append({"feature": w[0], "x": w[1], "y": w[2], "w": w[3], "h": w[4]})
				v["cells"] = all
			"rifle_squad":
				v["members"] = [{"unit": "trooper", "count": n}]
				v["sight"] = sight
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	var r := BattleRules.compile(t, "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	_kept[key] = r
	return r


## A battle with one unarmed rifle squad of player 1 at `a` and, if given, one
## of player 2 at `b` (metres), looked round once.
func _battle(r: BattleRules, a: Array, b: Array = []) -> BattleState:
	var s := BattleState.new(1, r, 1)
	_place(s, 1, a, 0)
	if not b.is_empty():
		_place(s, 2, b, Fixed.ANGLE_HALF)
	VisionSystem.new().run(s)
	return s


func _place(s: BattleState, player: int, at: Array, facing: int) -> void:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index("rifle_squad"), int(at[0] * ONE), int(at[1] * ONE), facing)
	for row in Centroids.units_of(s, s.squads.row_of(sid)):
		s.units.set_value(s.units.id_at(row), &"weapon", -1)
	Centroids.update(s)


func _move(s: BattleState, row: int, x: float, y: float) -> void:
	assert_eq(BattleOrders.apply(s, s.squads.player[row], [{"squad": s.squads.id_at(row), "type": "move", "x": int(x * ONE), "y": int(y * ONE)}]), PackedStringArray())


func _run(s: BattleState, ticks: int, each: Callable = Callable()) -> void:
	var sim := BattleSim.new()
	for _t in ticks:
		sim.runner.step(s)
		if each.is_valid():
			each.call()


func _at(s: BattleState, row: int = 0) -> Vector2:
	return Vector2(s.squads.cx[row], s.squads.cy[row]) / ONE


# --- the planner's lane ---------------------------------------------------------

## A lane that learnt its ground cell by cell, in any order and with things
## changing back, is the lane RouteLane.build makes of the same ground.
func test_a_lane_learnt_piece_by_piece_is_the_lane_of_the_picture() -> void:
	var r := _rules([])
	var rng := SimRng.new(3)
	var kinds := [r.feature_ids.find("wall"), r.feature_ids.find("road"), r.feature_ids.find("forest"), r.feature_ids.find("open")]
	for wide: int in [1, 2, 5]:
		for turned: bool in [false, true]:
			var picture := PackedByteArray()
			picture.resize(r.width * r.height)
			picture.fill(r.fog.ground)
			var lane := SideLane.start(r.rt_cost[0], r.fog.ground, r.width, r.height, wide, turned)
			for step in 3:
				for _k in 25:
					var f: int = kinds[rng.next_below(4)]
					var x := rng.next_below(r.width - 20)
					var y := rng.next_below(r.height - 20)
					var long := 1 + rng.next_below(18)
					var flat := rng.next_below(2) == 0
					for i in long:
						var c := (y + (0 if flat else i)) * r.width + x + (i if flat else 0)
						picture[c] = f
						lane.learn(c, f)
				_same_lane(lane, RouteLane.build(picture, r.rt_cost[0], r.width, r.height, wide, turned), "%d wide, turned %s, step %d" % [wide, turned, step])


func _same_lane(got: SideLane, want: RouteLane, what: String) -> void:
	got.ready()
	assert_eq(got.costs, want.costs, what + ": costs")
	assert_eq(got.gates.node_cell, want.gates.node_cell, what + ": gates")
	var far := 0
	var apart := 0
	var pair := {}
	var back := {}
	for c in range(0, want.costs.size(), 7):
		var p := want.point(c)
		if got.room_at(p[0], p[1]) != mini(want.room[c], SideLane.FAR):
			far += 1
		var a := got.region_of(c)
		var b := want.regions[c]
		if pair.get_or_add(a, b) != b or back.get_or_add(b, a) != a:
			apart += 1
	assert_eq(far, 0, what + ": room")
	assert_eq(apart, 0, what + ": regions")
	var rng := SimRng.new(8)
	var plans := 0
	for _k in 12:
		var a := rng.next_below(want.costs.size())
		var b := rng.next_below(want.costs.size())
		if want.costs[a] > 0 and want.costs[b] > 0 and got.gates.plan(got.costs, a, b) != want.gates.plan(want.costs, a, b):
			plans += 1
	assert_eq(plans, 0, what + ": plans")


# --- what a side knows ----------------------------------------------------------

func test_a_side_knows_what_its_squads_have_seen() -> void:
	var r := _rules([["wall", 60, 60, 4, 30]])
	var s := _battle(r, [40, 75])
	var side := s.fog.side(1)
	assert_true(side.knows(r, 40, 75))
	assert_true(side.knows(r, 60, 75), "the wall it faces")
	assert_false(side.knows(r, 72, 75), "behind the wall")
	assert_false(side.knows(r, 40, 130), "too far")
	assert_eq(side.picture[75 * r.width + 60], r.feature_ids.find("wall"))
	_move(s, 0, 40, 30)
	_run(s, 20 * 25)
	assert_true(side.knows(r, 40, 75) and not side.has(side.sight, side.block(r, 40, 110)), "explored stays, sight moves on")


func test_a_change_out_of_sight_keeps_its_last_seen_form() -> void:
	var r := _rules([])
	var s := _battle(r, [40, 75])
	var side := s.fog.side(1)
	var wall := r.feature_ids.find("wall")
	var near := 75 * r.width + 60
	var far := 75 * r.width + 200
	s.set_terrain(near, 1, wall, r.fog.ground)
	s.set_terrain(far, 2, wall, r.fog.ground)
	assert_eq(side.picture[near], wall, "in sight: seen at once")
	assert_eq(side.picture[far], r.fog.ground, "unknown: nothing")
	assert_eq(side.epoch, 1, "one change it knows of")
	_move(s, 0, 40, 20)
	_run(s, 20 * 30)
	assert_false(side.has(side.sight, side.block(r, 60, 75)))
	s.clear_terrain(near)
	assert_eq(side.picture[near], wall, "explored: as it was last seen")
	_move(s, 0, 40, 75)
	_run(s, 20 * 30)
	assert_eq(side.picture[near], r.fog.ground, "seen again")


func test_saved_in_the_middle_a_fog_battle_goes_on_the_same() -> void:
	var r := _rules([["wall", 70, 40, 2, 90], ["road", 100, 20, 30, 4]], 5, 30)
	var s := _battle(r, [40, 75], [230, 75])
	_move(s, 0, 150, 75)
	_move(s, 1, 150, 90)
	_run(s, 130)
	var copy := BattleState.new(1, r, 1)
	copy.restore(bytes_to_var(var_to_bytes(s.snapshot())))
	assert_eq(copy.state_hash(), s.state_hash(), "restored")
	var twin := s.clone()
	assert_eq(twin.state_hash(), s.state_hash(), "cloned")
	for t: BattleState in [s, copy, twin]:
		_run(t, 300)
	assert_eq(copy.state_hash(), s.state_hash(), "the restored one goes on the same")
	assert_eq(twin.state_hash(), s.state_hash(), "and the clone")


func test_mirrored_sides_explore_mirrored() -> void:
	var walls := [["wall", 90, 30, 2, 60], ["wall", 120, 70, 2, 50], ["forest", 60, 50, 9, 13]]
	var both := []
	for w: Array in walls:
		both.append(w)
		both.append([w[0], 300 - w[1] - w[3], 150 - w[2] - w[4], w[3], w[4]])
	var r := _rules(both, 7, 37)
	var s := _battle(r, [40.25, 61.5], [300 - 40.25, 150 - 61.5])
	_move(s, 0, 210, 95)
	_move(s, 1, 90, 55)
	var off := [0, -1]
	_run(s, 20 * 45, func() -> void:
		var a := s.fog.side(1)
		var b := s.fog.side(2)
		if off[0] == 0 and (absi(s.squads.ax[0] + s.squads.ax[1] - 300 * ONE) > 0 or absi(s.squads.ay[0] + s.squads.ay[1] - 150 * ONE) > 0 or a.explored != b.explored or a.epoch != b.epoch):
			off[0] = 1
			off[1] = s.tick)
	assert_eq(off, [0, -1], "mirrored every tick (first difference)")
	assert_gt(_at(s).x, 60.0, "and they walked")


# --- finding a way --------------------------------------------------------------

## The way to a door nobody has seen: along the wall, round the dead end in
## front of it, and without turning back on itself.
func test_a_squad_finds_a_door_it_has_not_seen() -> void:
	var r := _rules([["wall", 100, 0, 2, 100], ["wall", 100, 104, 2, 46]], 5, 30)
	var s := _battle(r, [60, 50])
	_move(s, 0, 140, 50)
	var backs := _walk(s, 20 * 120, Vector2(140, 50))
	assert_almost_eq(_at(s).distance_to(Vector2(140, 50)), 0.0, 3.0, "it got there")
	assert_lt(backs, 3, "without going back and forth")


func test_with_no_way_left_to_try_it_is_blocked() -> void:
	var r := _rules([["wall", 100, 0, 2, 150]], 5, 60)
	var s := _battle(r, [60, 75])
	_move(s, 0, 140, 75)
	assert_eq(s.squads.blocked[0], 0)
	_run(s, 20)
	assert_eq(s.squads.blocked[0], 0, "it has not seen the ends of the wall")
	_run(s, 20 * 150)
	assert_eq(s.squads.blocked[0], 1, "it has now")
	assert_true(s.fog.side(1).knows(r, 99, 2) and s.fog.side(1).knows(r, 99, 147))


## Runs until squad 0 stands or `ticks` pass; how often its anchor turned back
## on the way it went 5 s before.
func _walk(s: BattleState, ticks: int, to: Vector2) -> int:
	var trail := []
	var backs := [0]
	_run(s, ticks, func() -> void:
		if s.tick % 100 != 0 or _at(s).distance_to(to) < 5.0:
			return
		trail.append(_at(s))
		var n := trail.size()
		if n >= 3:
			var a: Vector2 = trail[n - 2] - trail[n - 3]
			var b: Vector2 = trail[n - 1] - trail[n - 2]
			if a.length() > 2.0 and b.length() > 2.0 and a.dot(b) < -0.5 * a.length() * b.length():
				backs[0] += 1)
	return backs[0]


## The sim tells views how to show what changes (sw-ln92.30).
func test_what_changes_is_told_with_its_times() -> void:
	var l := WorkshopRun.execute(WorkshopScenario.load_file("res://data/sim/workshop/mf1_fog_wall.json"), WorkshopScenario.BASE, true, true)
	var ticks: int = l.rules.fog.reveal_ticks
	assert_eq(ticks, l.rules.tps, "the ruleset's 1 s")
	var lasts := {}
	var was := PackedByteArray()
	var told := 0
	for f in l.record.fog.size():
		var fog: Dictionary = l.record.fog[f][1]
		var list: PackedInt64Array = fog["reveals"]
		var ends := {}
		for o in range(0, list.size(), FogSide.REVEAL_STRIDE):
			lasts[list[o + 4] - list[o + 3]] = true
			ends[list[o]] = list[o + 2]
		var now := FogSide.mask(fog)
		if was.is_empty():
			assert_true(ends.is_empty(), "the first look shows at once")
		elif now != was:
			for c in now.size():
				if now[c] != was[c]:
					told += 1
					if ends.get(c, -1) != now[c] * 1000:
						assert_eq(ends.get(c, -1), now[c] * 1000, "frame %d cell %d" % [f, c])
		was = now
	assert_gt(told, 100)
	assert_has(lasts, 27, "as long as the walk from one fog cell to the next")
	assert_lte(int(lasts.keys().max()), l.rules.fog.reveal_most)


func test_a_reveal_keeps_the_pace_of_the_walk() -> void:
	var l := WorkshopRun.execute(WorkshopScenario.load_file("res://data/sim/workshop/mf1_fog_wall.json"), WorkshopScenario.BASE, false, false)
	var s := FogSide.new()
	s.w = 10
	s.h = 10
	assert_eq(s.pace(l.rules, 1, 33, 100), 20, "its first look")
	assert_eq(s.pace(l.rules, 1, 34, 130), 20, "nothing to go by yet")
	assert_eq(s.pace(l.rules, 1, 35, 157), 27, "another column 27 ticks on")
	assert_eq(s.pace(l.rules, 1, 45, 160), 20, "its first row")
	assert_eq(s.pace(l.rules, 1, 46, 184), 27, "columns and rows apart")
	assert_eq(s.pace(l.rules, 1, 47, 900), 20, "it stood a while")


## A cell that turns back half way goes on from where it is.
func test_a_change_cut_short_goes_on_from_there() -> void:
	var s := FogSide.new()
	s.w = 4
	s.h = 1
	s.words = 1
	s.explored = PackedInt64Array([1])
	s.sight = PackedInt64Array([1])
	s._tell(PackedInt64Array([0]), 100, 20)
	assert_eq(s.reveals, PackedInt64Array([0, 2000, 1000, 100, 120]))
	s.sight = PackedInt64Array([0])
	s._tell(PackedInt64Array([1]), 110, 20)
	assert_eq(s.reveals, PackedInt64Array([0, 1500, 2000, 110, 130]))
	s.sight = PackedInt64Array([1])
	s._tell(PackedInt64Array([0]), 140, 0)
	assert_eq(s.reveals, PackedInt64Array(), "at once: nothing to tell")
