extends GutTest
## Bodies of several parts and ways of moving (GDD 02 §2.16 Footprints and
## bodies; sw-ln92.5): BodyPlan, UnitBodies, SquadMotion, UnitGrid and what a
## movement profile crosses. The six bodies of the workshop (mf1_body_*) are
## run by test_workshop_scenarios.gd.

const ONE := Fixed.ONE
const CHAIN := {"parts": [{"size_m": 1, "count": 9}], "link": "chain", "link_m": 0.9}
const LOOSE := {"parts": [{"size_m": 0.5, "count": 12}], "link": "loose", "link_m": 4, "spread_m": 2.5}


func _wall(x: int, y: int, w: int, h: int) -> Dictionary:
	return {"feature": "wall", "x": x, "y": y, "w": w, "h": h}


## A battle with the gunner's body and way of moving set to these.
func _run(footprint: Dictionary, squads: Array, orders: Array, cells: Array = [], more: Dictionary = {}, turns: int = 3) -> WorkshopRun:
	var tune := {"standard": {"movement": {"model": "momentum"}, "bodies": {"blocking": true}},
		"crossroads_map": {"cells": cells}, "engineer_team": {"members": [{"unit": "gunner", "count": 1}]},
		"rifle_squad": {"members": [{"unit": "trooper", "count": 6}], "formation": {"shape": "blob"}},
		"gunner": {"movement": "angel_flight"}, "angel_flight": {"walk": 2, "run": 4, "accel": 6, "turn_deg_per_s": 240}}
	if not footprint.is_empty():
		tune["gunner"]["footprint"] = footprint
	tune.merge(more, true)
	for s: Dictionary in squads:
		s.merge({"facing": 0, "dummy": {"armed": false, "hp": 1000}})
	squads.append({"key": "far", "player": 2, "squad": "mortar_team", "at": [292, 8], "facing": 180, "dummy": {"armed": false, "stationary": true}})
	var sc := WorkshopScenario.from_dict({"id": "t", "component": "movement", "doc": "t", "status": "pending", "package": "core",
		"map": "duel_crossroads", "seed": 1, "turns": turns, "tune": tune, "squads": squads, "script": {"1": orders},
		"probes": [{"id": "parted", "over": "all", "squad": "a", "parted": {"max": 99}}]}, "t")
	assert_true(sc.is_valid(), "\n".join(sc.errors))
	var run := WorkshopRun.execute(sc, WorkshopScenario.BASE, true, true)
	assert_true(run.is_ok(), "\n".join(run.errors))
	return run


func _unit(run: WorkshopRun, key: String) -> int:
	return Centroids.units_of(run.state, run.state.squads.row_of(run.sids[key]))[0]


func _sum(run: WorkshopRun, key: String, of: int) -> int:
	var s: PackedInt64Array = run.motion.samples[key]
	var n := 0
	for o in range(of, s.size(), WorkshopMotion.STRIDE):
		n += s[o]
	return n


func _most(run: WorkshopRun, key: String, of: int) -> int:
	var s: PackedInt64Array = run.motion.samples[key]
	var n := 0
	for o in range(of, s.size(), WorkshopMotion.STRIDE):
		n = maxi(n, s[o])
	return n


## No part of `key`'s unit on ground a body can't stand on, in any frame.
func _on_ground(run: WorkshopRun, key: String) -> int:
	var id := run.state.units.id_at(_unit(run, key))
	var r := run.rules
	var bad := 0
	for f: Dictionary in run.record.parts:
		for p: Vector4 in f.get(id, PackedVector4Array()):
			if r.f_impassable[r.terrain[int(p.y) * r.width + int(p.x)]] == 1:
				bad += 1
	return bad


func test_one_solid_part_has_no_plan() -> void:
	var run := _run({"parts": [{"size_m": 2}]}, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]}], [], [], {}, 1)
	assert_false(run.rules.has_plans)
	assert_true(run.state.bodies.is_empty(), "nothing more to save")


func test_a_chain_follows_its_head_round_a_corner() -> void:
	var cells := [_wall(60, 30, 30, 19), _wall(60, 50, 19, 30), _wall(80, 49, 12, 31)]
	var run := _run(CHAIN, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [56, 49.5]}],
		[{"squad": "a", "type": "move", "x": 79, "y": 78}], cells, {}, 4)
	var u := _unit(run, "a")
	assert_almost_eq(run.state.units.y[u] / float(ONE), 78.0, 0.6, "a 1 m passage is wide enough")
	assert_eq(_on_ground(run, "a"), 0, "no part cut the corner")
	assert_lte(_most(run, "a", WorkshopMotion.PARTED), ONE * 9 / 10 + 2, "every part stays on the one before it")
	assert_gt(run.state.bodies[run.state.units.id_at(u)].size(), 2 + 16, "the way it came is kept")


func test_loose_parts_go_round_a_pillar_and_come_back() -> void:
	var run := _run(LOOSE, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]}],
		[{"squad": "a", "type": "move", "x": 80, "y": 50}], [_wall(64, 49, 2, 2)], {}, 3)
	assert_eq(_on_ground(run, "a"), 0)
	var id := run.state.units.id_at(_unit(run, "a"))
	var over := false
	var under := false
	for f: Dictionary in run.record.parts:
		for p: Vector4 in f[id]:
			if p.x > 64 and p.x < 66:
				over = over or p.y < 49
				under = under or p.y > 51
	assert_true(over and under, "it parted: some each side")
	var u := run.state.units
	var row := _unit(run, "a")
	var plan := run.rules.ut_plan[u.tmpl[row]]
	var at := UnitBodies.points(run.state, row)
	for i in plan.count():
		assert_lt(Fixed.distance(at[2 * i] - u.x[row], at[2 * i + 1] - u.y[row], plan.place_x[i], plan.place_y[i]), ONE / 8, "part %d is in its place again" % i)


## Not on exactly opposed ways: equal enemies on those may stay locked. Enemies
## may stall for a few seconds before they get past (sw-karc).
func test_nobody_overlaps_a_body_of_parts() -> void:
	for body: Dictionary in [CHAIN, LOOSE]:
		for side in [1, 2]:
			var run := _run(body, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]},
				{"key": "b", "player": side, "squad": "rifle_squad", "at": [68, 50], "facing": 180}],
				[{"squad": "a", "type": "move", "x": 85, "y": 50}, {"squad": "b", "type": "move", "x": 40, "y": 55}], [], {}, 4)
			for key in ["a", "b"]:
				assert_eq(_sum(run, key, WorkshopMotion.OVERLAP), 0, "%s, %s, side %d" % [body["link"], key, side])
				if side == 1:
					assert_eq(_sum(run, key, WorkshopMotion.DEADLOCK), 0, "%s, %s, side %d: nobody is stuck" % [body["link"], key, side])
			var st := run.state
			assert_gt(st.units.x[_unit(run, "a")], 80 * ONE, "%s, side %d: it got past" % [body["link"], side])
			assert_lt(st.squads.ax[st.squads.row_of(run.sids["b"])], 45 * ONE, "%s, side %d: so did they" % [body["link"], side])


func test_a_body_that_is_not_solid_blocks_nobody_but_walls_stop_it() -> void:
	var run := _run({"parts": [{"size_m": 5}], "solid": false, "narrow_m": 1}, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]},
		{"key": "b", "player": 2, "squad": "rifle_squad", "at": [60, 50]}], [{"squad": "a", "type": "move", "x": 90, "y": 50}], [_wall(75, 20, 2, 60)], {}, 2)
	var x := run.state.units.x[_unit(run, "a")] / float(ONE)
	assert_gt(x, 60.0, "straight through them")
	var all: PackedInt64Array = run.motion.samples["b"]
	assert_eq(all[WorkshopMotion.AX], all[all.size() - WorkshopMotion.STRIDE + WorkshopMotion.AX], "they stood where they were")


## The same battle turned half round plays the same, turned.
func test_bodies_are_fair_to_both_sides() -> void:
	for body: Dictionary in [CHAIN, LOOSE]:
		var out := []
		for turned in [false, true]:
			var at := func(x: int, y: int) -> Array: return [300 - x, 150 - y] if turned else [x, y]
			var goal: Array = at.call(80, 52)
			var back: Array = at.call(52, 50)
			var run := _run(body, [{"key": "a", "player": 2 if turned else 1, "squad": "engineer_team", "at": at.call(50, 50), "facing": 180 if turned else 0},
				{"key": "b", "player": 1 if turned else 2, "squad": "rifle_squad", "at": at.call(70, 51), "facing": 0 if turned else 180}],
				[{"squad": "a", "type": "move", "x": goal[0], "y": goal[1]}, {"squad": "b", "type": "move", "x": back[0], "y": back[1]}],
				[_wall(60, 45, 2, 3), _wall(238, 102, 2, 3)], {}, 2)
			var u := _unit(run, "a")
			var pts := UnitBodies.of(run.state, u).slice(0, 2 + 2 * run.rules.ut_plan[run.state.units.tmpl[u]].count())
			if turned:
				for k in range(0, pts.size(), 2):
					pts[k] = 300 * ONE - pts[k]
					pts[k + 1] = 150 * ONE - pts[k + 1]
			out.append(pts)
		for k in out[0].size():
			assert_almost_eq(out[0][k], out[1][k], 64, "%s, number %d" % [body["link"], k])


func test_a_saved_battle_goes_on_with_the_same_bodies() -> void:
	var run := _run(CHAIN, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]}], [{"squad": "a", "type": "move", "x": 90, "y": 60}], [], {}, 1)
	var copy := run.state.clone()
	assert_eq(copy.bodies, run.state.bodies)
	assert_eq(copy.state_hash_hex(), run.state.state_hash_hex())
	copy.bodies[copy.units.id_at(_unit(run, "a"))][2] += ONE
	assert_ne(copy.state_hash_hex(), run.state.state_hash_hex(), "where a part is, is hashed")
	assert_eq(run.state.clone().state_hash_hex(), run.state.state_hash_hex(), "and a copy's is its own")


func test_a_shot_hits_a_body_once_wherever_it_hits() -> void:
	var run := _run(CHAIN, [{"key": "a", "player": 2, "squad": "engineer_team", "at": [50, 50]}], [], [], {}, 1)
	var g := UnitGrid.new()
	g.build(run.state)
	var u := _unit(run, "a")
	# Its tail lies to the west of it. A line across the tail, 5 m behind.
	var hit := g.first_crossed(45 * ONE, 40 * ONE, 0, ONE, 20 * ONE, 1, false)
	assert_eq(hit[0], u, "a part is the unit")
	assert_almost_eq(hit[1] / float(ONE), 9.5, 0.05, "where that part's side is")
	assert_eq(g.within(46 * ONE, 50 * ONE, 4 * ONE, 1, false), PackedInt64Array([u]), "a burst over many parts finds it once")
	assert_eq(g.body_at(run.state, 44 * ONE, 50 * ONE, 1, false), u)
	assert_eq(g.body_at(run.state, 44 * ONE, 52 * ONE, 1, false), -1)


func test_a_body_something_moved_comes_along_or_is_laid_out_again() -> void:
	var run := _run(CHAIN, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]}], [], [_wall(40, 60, 20, 4)], {}, 1)
	var st := run.state
	var u := _unit(run, "a")
	var id := st.units.id_at(u)
	var was := UnitBodies.points(st, u)
	st.units.set_value(id, &"y", 52 * ONE)
	assert_eq(UnitBodies.points(st, u)[1], was[1] + 2 * ONE, "moved along")
	st.units.set_value(id, &"x", 62 * ONE)
	st.units.set_value(id, &"y", 62 * ONE)
	var at := UnitBodies.points(st, u)
	for k in range(0, at.size(), 2):
		assert_gt(at[k], 60 * ONE, "not into the wall behind it")


func test_what_a_way_of_moving_crosses() -> void:
	var feature := {"height_m": 2, "opening_m": 0.5}
	var cost := func(crosses: Array, cruise: int = 0, f: Dictionary = feature) -> int: return BattleUnitProfiles._crossing(0, f, crosses, cruise * ONE)
	assert_eq(cost.call([]), 0, "closed")
	assert_eq(cost.call([{"height_m": 1, "cost_pct": 100}]), 0, "too tall to step over")
	assert_eq(cost.call([{"height_m": 1, "cost_pct": 100}, {"height_m": 3, "cost_pct": 300}]), 300, "climbed")
	assert_eq(cost.call([{"opening_m": 0.4, "cost_pct": 120}, {"height_m": 3, "cost_pct": 300}]), 120, "the cheapest way")
	assert_eq(cost.call([{"opening_m": 0.6, "cost_pct": 120}]), 0, "openings too small")
	assert_eq(cost.call([], 5), 100, "flown over")
	assert_eq(cost.call([], 1), 0, "too low")
	assert_eq(cost.call([{"height_m": 9, "cost_pct": 100}], 0, {}), 0, "a feature that names no height can't be climbed")


func test_a_flyer_is_in_the_air_for_bodies_and_shots() -> void:
	var run := _run({}, [{"key": "a", "player": 1, "squad": "engineer_team", "at": [50, 50]}, {"key": "b", "player": 2, "squad": "rifle_squad", "at": [60, 50]}],
		[{"squad": "a", "type": "move", "x": 75, "y": 50}], [], {"angel_flight": {"walk": 3, "run": 4, "accel": 6, "cruise_m": 8}}, 1)
	var st := run.state
	assert_eq(Altitude.level(st, st.squads.row_of(run.sids["a"])), 1)
	assert_eq(Altitude.level(st, st.squads.row_of(run.sids["b"])), 0)
	assert_gt(st.units.x[_unit(run, "a")], 74 * ONE, "over them, straight")
	var g := UnitGrid.new()
	g.build(st)
	assert_eq(g.first_crossed(75 * ONE, 40 * ONE, 0, ONE, 20 * ONE, 2, false)[0], -1, "a shot from the ground passes under it")
	assert_eq(g.first_crossed(75 * ONE, 40 * ONE, 0, ONE, 20 * ONE, 2, true)[0], _unit(run, "a"), "one that reaches the air does not")
