extends GutTest
## Many squads under the momentum model with solid enemies (GDD 02 §2.16
## Bodies meeting, Narrow gaps; sw-ln92.4): what the crowd grids and the
## mf1_crowd_*, mf1_push_* scenarios can't show. Those check that crowds get
## through; these check that they do it fairly, saved, and on what a side knows.

const ONE := Fixed.ONE

static var _loader: PackageLoader
static var _kept := {}


## Core rules with solid enemies on Crossroads without its features. Rifle
## squads are `n` troopers, scout teams `m` gunners of size `heavy`.
func _rules(n: int, m: int, heavy: String = "medium", walls: Array = [], bodies: Dictionary = {}) -> BattleRules:
	var key := str([n, m, heavy, walls, bodies])
	if _kept.has(key):
		return _kept[key]
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		var v: Dictionary = d["values"]
		match d.get("id"):
			"standard":
				v["movement"] = (v.get("movement", {}) as Dictionary).merged({"model": "momentum"}, true)
				v["bodies"] = (v.get("bodies", {}) as Dictionary).merged({"blocking": true}, true).merged(bodies, true)
			"crossroads_map":
				var cells := []
				for w: Array in walls:
					cells.append({"feature": "wall", "x": w[0], "y": w[1], "w": w[2], "h": w[3]})
				v["cells"] = cells
			"gunner":
				v["size_class"] = heavy
			"rifle_squad":
				v["members"] = [{"unit": "trooper", "count": n}]
			"scout_team":
				v["members"] = [{"unit": "gunner", "count": m}]
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	var r := BattleRules.compile(t, "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	_kept[key] = r
	return r


func _place(s: BattleState, player: int, squad: String, at: Array, facing: int = 0) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index(squad), at[0], at[1], facing)
	for row in Centroids.units_of(s, s.squads.row_of(sid)):
		s.units.set_value(s.units.id_at(row), &"weapon", -1)
	Centroids.update(s)
	return sid


func _move(s: BattleState, player: int, sid: int, to: Array) -> void:
	assert_eq(BattleOrders.apply(s, player, [{"squad": sid, "type": "move", "x": to[0], "y": to[1]}]), PackedStringArray())


func _run(s: BattleState, ticks: int, each: Callable = Callable()) -> void:
	var sim := BattleSim.new()
	for _t in ticks:
		sim.runner.step(s)
		if each.is_valid():
			each.call()


func _m(x: float, y: float) -> Array:
	return [int(x * ONE), int(y * ONE)]


## Pairs of footprints that overlap.
func _overlaps(s: BattleState) -> int:
	var u := s.units
	var n := 0
	for a in u.count():
		for b in range(a + 1, u.count()):
			var lim := (s.rules.ut_foot[u.tmpl[a]] + s.rules.ut_foot[u.tmpl[b]]) / 2
			if absi(u.x[a] - u.x[b]) < lim and absi(u.y[a] - u.y[b]) < lim:
				n += 1
	return n


# --- fair sides ---------------------------------------------------------------

## Each walk is [squad, from, to]; player 2 gets the half-turn image of all.
func _mirrored(r: BattleRules, walks: Array, ticks: int) -> void:
	var c := Centroids.mirror_centre(r)
	var s := BattleState.new(1, r, 1)
	var pairs := []
	for w: Array in walks:
		var a := _place(s, 1, w[0], w[1])
		var b := _place(s, 2, w[0], [2 * c[0] - w[1][0], 2 * c[1] - w[1][1]], Fixed.ANGLE_HALF)
		pairs.append([a, b, w[2]])
	for p: Array in pairs:
		_move(s, 1, p[0], p[2])
		_move(s, 2, p[1], [2 * c[0] - p[2][0], 2 * c[1] - p[2][1]])
	var broke := [-1]
	var overlaps := [0]
	_run(s, ticks, func() -> void:
		overlaps[0] += _overlaps(s)
		if broke[0] >= 0:
			return
		for p: Array in pairs:
			var mine := Centroids.units_of(s, s.squads.row_of(p[0]))
			var theirs := Centroids.units_of(s, s.squads.row_of(p[1]))
			for i in mine.size():
				if s.units.x[mine[i]] + s.units.x[theirs[i]] != 2 * c[0] or s.units.y[mine[i]] + s.units.y[theirs[i]] != 2 * c[1]:
					broke[0] = s.tick
					return)
	assert_eq(broke[0], -1, "the mirror breaks at tick %d" % broke[0])
	assert_eq(overlaps[0], 0, "no two footprints overlap on any tick")


func test_mirrored_crowds_cross_mirrored() -> void:
	var r := _rules(6, 4)
	var x := r.width / 2.0
	var y := r.height / 2.0
	# Nearly head on, at two slants, and across each other's ways.
	for w: Array in [[-5, 4, 6, -9], [0, 1, 7, 7], [-3, -3, 8, -14], [-14, 14, 14, -14]]:
		_mirrored(r, [["rifle_squad", _m(x - 15, y + w[0]), _m(x + 15, y + w[1])], ["scout_team", _m(x - 13, y + w[2]), _m(x + 14, y + w[3])]], 18 * r.tps)


func test_mirrored_heavies_shove_mirrored() -> void:
	var r := _rules(6, 1, "huge")
	var x := r.width / 2.0
	var y := r.height / 2.0
	_mirrored(r, [["scout_team", _m(x - 15, y), _m(x + 16, y + 1)], ["rifle_squad", _m(x - 8, y - 5), _m(x + 12, y - 1)]], 20 * r.tps)


# --- saving -------------------------------------------------------------------

func test_a_battle_saved_in_a_crowd_goes_on_the_same() -> void:
	var r := _rules(6, 4)
	var s := BattleState.new(1, r, 1)
	var a := _place(s, 1, "rifle_squad", _m(135, 75))
	var b := _place(s, 1, "rifle_squad", _m(165, 75), Fixed.ANGLE_HALF)
	var c := _place(s, 2, "scout_team", _m(150, 60), Fixed.ANGLE_QUARTER)
	_move(s, 1, a, _m(165, 75))
	_move(s, 1, b, _m(135, 75))
	_move(s, 2, c, _m(150, 90))
	_run(s, 6 * r.tps)
	var copy := BattleState.new(1, r.forecast_copy(), 1)
	copy.restore(s.snapshot())
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "saved whole")
	_run(s, 10 * r.tps)
	_run(copy, 10 * r.tps)
	assert_eq(copy.state_hash_hex(), s.state_hash_hex(), "and plays on the same, with cold caches")


# --- bodies meeting -----------------------------------------------------------

func test_the_table_decides_what_bodies_do() -> void:
	var b := _rules(6, 1).bodies
	assert_eq(b.result(3, 1, false), BodyRules.SHOVE, "heavier shoves lighter")
	assert_eq(b.result(3, 1, true), BodyRules.SHOVE)
	assert_eq(b.result(1, 1, false), BodyRules.SOLID, "similar and still is solid")
	assert_eq(b.result(1, 1, true), BodyRules.SLIDE, "similar and moving slides past")
	assert_eq(b.result(1, 3, true), BodyRules.SOLID, "lighter goes round")
	assert_lt(b.pace_pct(2), b.pace_pct(1), "the heavier who is pushed, the slower")
	var stone := {"lighter": "solid", "similar_still": "solid", "similar_moving": "solid", "heavier": "solid"}
	assert_eq(_rules(6, 1, "medium", [], {"meeting": stone}).bodies.result(3, 1, false), BodyRules.SOLID, "it is data")


func test_a_missing_number_is_named() -> void:
	var r := BattleRules.new()
	r.motion = MotionRules.new()
	r.tps = 20
	BodyRules.compile(r, {"bodies": {"blocking": true}})
	for name: String in ["push_resist_pct.small", "meeting.lighter", "opposed_deg", "push_chain", "push_cost_pct", "detour_look_m"]:
		assert_string_contains("\n".join(r.errors), "bodies.%s is missing" % name)


## A tank shoves a rifleman out of its way; the rifleman goes back.
func test_a_heavy_shoves_a_light_that_returns() -> void:
	var r := _rules(1, 1, "huge", [[130, 60, 40, 13], [130, 77, 40, 13]])
	var s := BattleState.new(1, r, 1)
	var tank := _place(s, 1, "scout_team", _m(135, 75))
	var man := _place(s, 2, "rifle_squad", _m(150, 75), Fixed.ANGLE_HALF)
	_move(s, 1, tank, _m(165, 75))
	var row := Centroids.units_of(s, s.squads.row_of(man))[0]
	var heavy := Centroids.units_of(s, s.squads.row_of(tank))[0]
	var start := [s.units.x[row], s.units.y[row]]
	var far := [0, 0]
	_run(s, 20 * r.tps, func() -> void:
		far[0] = maxi(far[0], Fixed.distance(s.units.x[row], s.units.y[row], start[0], start[1]))
		far[1] += _overlaps(s))
	assert_gt(far[0], ONE, "shoved out of the way")
	assert_eq(far[1], 0, "never into each other")
	assert_lt(Fixed.distance(s.units.x[row], s.units.y[row], start[0], start[1]), ONE, "and back in its place")
	assert_gt(s.units.x[heavy], 160 * ONE, "the tank is through")


func test_equals_do_not_get_through_a_rank() -> void:
	for player in [1, 2]:
		var r := _rules(4, 1, "medium", [[130, 60, 40, 11], [130, 79, 40, 11]])
		var s := BattleState.new(1, r, 1)
		var one := _place(s, 1, "scout_team", _m(135, 75))
		for y in [72, 74, 76, 78]:
			_place(s, player, "scout_team", _m(150, y), Fixed.ANGLE_HALF)
		_move(s, 1, one, _m(165, 75))
		_run(s, 20 * r.tps)
		var x := s.units.x[Centroids.units_of(s, s.squads.row_of(one))[0]]
		if player == 1:
			assert_gt(x, 160 * ONE, "friends pass")
		else:
			assert_lt(x, 150 * ONE, "enemies don't")


# --- what a side knows ----------------------------------------------------------

func test_unseen_enemies_do_not_bend_a_route() -> void:
	var r := _rules(4, 4)
	var s := BattleState.new(1, r, 1)
	var a := _place(s, 1, "rifle_squad", _m(135, 75))
	var b := _place(s, 2, "scout_team", _m(143, 75), Fixed.ANGLE_HALF)
	_move(s, 1, a, _m(165, 75))
	var row := s.squads.row_of(a)
	var lane := KnownGround.squad_lane(s, row)
	s.squads.set_value(b, &"seen_by", BattleSquads.bit(1) | BattleSquads.bit(2))
	assert_true(FoeDetour.near(s, row))
	assert_false(FoeDetour.new().leg(s, row, 165 * ONE, 75 * ONE, lane).is_empty(), "seen: it goes round")
	s.squads.set_value(b, &"seen_by", BattleSquads.bit(2))
	assert_false(FoeDetour.near(s, row), "unseen: nothing to go round")
	assert_true(FoeDetour.new().leg(s, row, 165 * ONE, 75 * ONE, lane).is_empty(), "and the way gives nothing away")


# --- gaps, pace, deadlocks ------------------------------------------------------

func _in_gap(s: BattleState, sid: int) -> bool:
	for k in Centroids.units_of(s, s.squads.row_of(sid)):
		if absi(s.units.x[k] - 150 * ONE) < ONE:
			return true
	return false


## Too narrow for two files; a wider gap takes one each way side by side.
func test_one_way_goes_first_through_a_gap() -> void:
	var r := _rules(8, 8, "medium", [[149, 0, 2, 74], [149, 76, 2, 74]])
	var s := BattleState.new(1, r, 1)
	var a := _place(s, 1, "rifle_squad", _m(135, 75))
	var b := _place(s, 1, "rifle_squad", _m(168, 75), Fixed.ANGLE_HALF)
	_move(s, 1, a, _m(170, 75))
	_move(s, 1, b, _m(130, 75))
	var both := [0]
	_run(s, 40 * r.tps, func() -> void:
		both[0] += int(_in_gap(s, a) and _in_gap(s, b)))
	assert_eq(both[0], 0, "never both in the gap")
	assert_eq(s.squads.moving[s.squads.row_of(a)] + s.squads.moving[s.squads.row_of(b)], 0, "both are through")


func test_a_shared_order_keeps_one_pace_or_each_its_own() -> void:
	var r := _rules(4, 4)
	for pace: String in ["same", "own"]:
		var s := BattleState.new(1, r, 1)
		var a := _place(s, 1, "rifle_squad", _m(120, 70))
		var b := _place(s, 1, "scout_team", _m(120, 80))
		assert_eq(BattleOrders.apply(s, 1, [
			{"squad": a, "type": "move", "x": 160 * ONE, "y": 70 * ONE, "cluster": 1, "pace": pace},
			{"squad": b, "type": "move", "x": 160 * ONE, "y": 80 * ONE, "cluster": 1, "pace": pace}]), PackedStringArray())
		_run(s, 8 * r.tps)
		var ahead := s.squads.ax[s.squads.row_of(a)] - s.squads.ax[s.squads.row_of(b)]
		if pace == "same":
			assert_lt(absi(ahead), ONE, "side by side")
		else:
			assert_gt(ahead, 2 * ONE, "the quick one ahead")
	var t := BattleState.new(1, r, 1)
	var c := _place(t, 1, "rifle_squad", _m(120, 70))
	assert_ne(BattleOrders.apply(t, 1, [{"squad": c, "type": "move", "x": 90 * ONE, "y": 70 * ONE, "pace": "fast"}]), PackedStringArray(), "a pace nobody knows is refused")


func test_an_opposed_pair_is_reported_as_locked() -> void:
	var r := _rules(1, 1)
	var s := BattleState.new(1, r, 1)
	var a := _place(s, 1, "rifle_squad", _m(140, 75))
	var b := _place(s, 2, "scout_team", _m(160, 75), Fixed.ANGLE_HALF)
	_move(s, 1, a, _m(160, 75))
	_move(s, 2, b, _m(140, 75))
	var watch := StuckGroups.new()
	var last := [[], 0]
	_run(s, 15 * r.tps, func() -> void:
		var before := s.state_hash_hex()
		last[0] = watch.feed(s)
		last[1] += int(s.state_hash_hex() != before))
	assert_eq(last[1], 0, "watching changes nothing")
	assert_eq(last[0].size(), 1)
	if last[0].size() == 1:
		assert_true(last[0][0]["locked"])
		assert_eq(last[0][0]["squads"], [a, b])


## A cloud passes through enemies, so it walks round none (sw-ln92.28).
func test_gas_drifts_straight_through_the_enemy() -> void:
	var run := WorkshopRun.execute(WorkshopScenario.load_file("res://data/sim/workshop/mf1_body_gas.json"), WorkshopScenario.BASE, true, true)
	assert_eq(run.errors, PackedStringArray())
	var most := 0.0
	for f: int in run.debug_frames:
		for s: Dictionary in run.debug_frames[f]["squads"]:
			if s["id"] == run.sids["mover"]:
				most = maxf(most, absf(float(s["y"]) - 75.0))
	assert_lt(most, 1.0, "metres off its line")
