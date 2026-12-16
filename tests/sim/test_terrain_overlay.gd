extends GutTest
## Runtime terrain overlay (sw-l1su.5, arena 05 build steps 1 and 2): the
## overlay records and epoch are hashed and saved; a battle that never changes
## terrain hashes as before; route caches and the line-of-sight field follow
## the effective grid (test T16); a squad re-plans a leg a new wall cuts (R9.3).

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


## Rules for a width x height open field with `cells` painted on it.
func _rules(cells: Array, width: int = 60, height: int = 40) -> BattleRules:
	var defs := _l().defs.duplicate()
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": width, "height": height, "base": "open", "cells": cells}})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "m"
	sc["zones"] = []
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	var r := BattleRules.compile(TemplateTable.build(defs), "t")
	assert_eq(r.errors, PackedStringArray())
	return r


func _squad(s: BattleState, x: int, y: int, player: int = 1) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index("rifle_squad"), x * ONE, y * ONE, 0)
	Centroids.update(s)
	return sid


func _rand(seed: int) -> int:
	return (seed * 1103515245 + 12345) & 0x7FFFFFFF


func _cell_point(cell: int, w: int) -> Array:
	@warning_ignore("integer_division")
	return [Fixed.from_int(cell % w) + ONE / 2, Fixed.from_int(cell / w) + ONE / 2]


## Runs `turns` turns of the battle.
func _run(s: BattleState, turns: int) -> void:
	var sim := BattleSim.new()
	for _t in turns:
		sim.execute_turn(s)


func test_a_battle_without_terrain_changes_saves_and_hashes_as_before() -> void:
	var r := _rules([])
	var s := BattleState.new(1, r, 1)
	var snap := s.snapshot()
	assert_false(snap["battle"].has("terrain"), "no terrain block until the first change")
	assert_eq(s.terrain_epoch, 0)
	var h0 := s.state_hash()
	s.set_terrain(5 * 60 + 5, 1, r.feature_ids.find("wall"), r.feature_ids.find("open"))
	assert_ne(s.state_hash(), h0, "a change moves the hash")
	s.clear_terrain(5 * 60 + 5)
	assert_eq(s.terrain_epoch, 2, "each change bumps the epoch")
	assert_eq(s.effective_feature(5 * 60 + 5), r.feature_ids.find("open"), "the cell shows its base again")
	assert_eq(r.terrain[5 * 60 + 5], r.feature_ids.find("open"), "the rules' grid is back to base")


func test_terrain_changes_do_not_leak_to_other_holders_of_the_rules() -> void:
	var r := _rules([])
	var a := BattleState.new(1, r, 1)
	var b := BattleState.new(2, r, 1)
	var wall := r.feature_ids.find("wall")
	var cell := 10 * 60 + 10
	a.set_terrain(cell, 1, wall, r.feature_ids.find("open"))
	assert_eq(a.effective_feature(cell), wall)
	assert_eq(b.effective_feature(cell), r.feature_ids.find("open"), "the other state's grid is untouched")
	assert_eq(r.terrain[cell], r.feature_ids.find("open"), "the shared rules are untouched")
	assert_eq(b.rules.terrain[cell], r.feature_ids.find("open"))


func test_save_and_reload_keeps_the_overlay() -> void:
	var r := _rules([])
	var s := BattleState.new(1, r, 1)
	var sid := _squad(s, 5, 20)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": sid, "type": "move", "x": 50 * ONE, "y": 20 * ONE}]).size(), 0)
	var wall := r.feature_ids.find("wall")
	var open := r.feature_ids.find("open")
	s.set_terrain(30 * 60 + 18, 1, wall, open, 0, 1000000)
	s.set_terrain(30 * 60 + 19, 1, wall, open, 0, 1000000)
	_run(s, 2)
	var t := BattleState.new(1, r, 1)
	t.copy_from(s)
	assert_eq(t.state_hash(), s.state_hash(), "a reloaded battle hashes like the one it came from")
	assert_eq(t.terrain_epoch, s.terrain_epoch)
	assert_eq(t.legs_epoch, s.legs_epoch)
	_run(s, 3)
	_run(t, 3)
	assert_eq(t.state_hash(), s.state_hash(), "and runs on to the same hash")
	var fresh := BattleState.new(1, _rules([]), 1)
	fresh.copy_from(s)
	assert_eq(fresh.effective_feature(30 * 60 + 18), wall, "a fresh rules copy shows the overlay")


func test_a_squad_walks_round_a_wall_built_after_it_set_off() -> void:
	var r := _rules([])
	var s := BattleState.new(1, r, 1)
	var sid := _squad(s, 5, 20)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": sid, "type": "move", "x": 50 * ONE, "y": 20 * ONE}]).size(), 0)
	_run(s, 1)
	var wall := s.rules.feature_ids.find("wall")
	var open := s.rules.feature_ids.find("open")
	for y in range(5, 36):
		s.set_terrain(y * 60 + 35, 1, wall, open)
	var row := s.squads.row_of(sid)
	assert_gt(s.terrain_epoch, 0)
	_run(s, 8)
	var at := Vector2i(Fixed.to_int_floor(s.squads.ax[row]), Fixed.to_int_floor(s.squads.ay[row]))
	assert_gt(at.x, 40, "it got past the wall (at %s)" % at)
	assert_eq(s.legs_epoch, s.terrain_epoch, "the legs were checked after the change")
	assert_eq(s.squads.row_of(sid), row)


func test_t16_cache_equality_after_many_changes() -> void:
	# A 200 x 100 map: 20 random terrain changes, then 1000 random pairs of
	# cells. Route answers and line of sight must equal those of a planner and
	# a walk that never saw the earlier terrain (T16, arena 05 section 7).
	var r0 := _rules([], 200, 100)
	var s := BattleState.new(1, r0, 1)
	var open := r0.feature_ids.find("open")
	var kinds := [r0.feature_ids.find("wall"), r0.feature_ids.find("forest"), r0.feature_ids.find("ruins"), r0.feature_ids.find("water")]
	var n := r0.width * r0.height
	# The first change copies the rules for this state (a shared map is never
	# written in place); the caches under test are the state's own.
	s.set_terrain(0, 99, kinds[0], open)
	s.clear_terrain(0)
	var r := s.rules
	var seed := 7
	# Warm every route class and the line-of-sight field on the open map.
	for i in 300:
		seed = _rand(seed)
		var a := seed % n
		seed = _rand(seed)
		var b := seed % n
		var pa := _cell_point(a, r.width)
		var pb := _cell_point(b, r.width)
		for cls in r.rt_cost.size():
			r.routes.next_waypoint(r, cls, pa[0], pa[1], pb[0], pb[1])
		r.los(pa[0], pa[1], pb[0], pb[1])
	var builds_before := r.los_builds
	# 20 changes in one batch: boulders, barriers, rubble, tunnels, as records.
	for i in 20:
		seed = _rand(seed)
		var c := seed % n
		seed = _rand(seed)
		var feat: int = kinds[seed % kinds.size()]
		if i % 5 == 4:
			s.clear_terrain(c)
		else:
			s.set_terrain(c, i, feat, open, 0, -1)
	assert_eq(r.los_builds, builds_before, "the line-of-sight field is rebuilt lazily, not per change")
	# Shared with the state: the rules this state reads are the ones it wrote.
	assert_eq(s.rules, r)
	var wrong_routes := 0
	var wrong_los := 0
	var fresh := BattleRoute.new()
	var distance_sq_limit := BattleRules.AWARENESS_SQ_LIMIT
	for i in 1000:
		seed = _rand(seed)
		var a := seed % n
		seed = _rand(seed)
		var b := seed % n
		var pa := _cell_point(a, r.width)
		var pb := _cell_point(b, r.width)
		var cls := i % r.rt_cost.size()
		var got := r.routes.next_waypoint(r, cls, pa[0], pa[1], pb[0], pb[1])
		var want := fresh.next_waypoint(r, cls, pa[0], pa[1], pb[0], pb[1])
		if got != want:
			wrong_routes += 1
		var ex: int = pb[0] - pa[0]
		var ey: int = pb[1] - pa[1]
		var near := ex * ex + ey * ey <= distance_sq_limit
		var walk_says := near or r._walk_los(a % r.width, a / r.width, b % r.width, b / r.width)
		if r.los(pa[0], pa[1], pb[0], pb[1]) != walk_says:
			wrong_los += 1
	assert_eq(r.los_builds, builds_before + 1, "one rebuild for the batch, at the first line-of-sight query")
	assert_eq(wrong_routes, 0, "next_waypoint equals a fresh planner on the changed terrain")
	assert_eq(wrong_los, 0, "los equals the reference walk on the changed terrain")
	# Rebuild cost on the 200 x 100 map (arena 05 R9.4; recorded in
	# docs/design/u1/firing-positions-los.md).
	var t0 := Time.get_ticks_usec()
	var field := LineOfSights.distance_field(r)
	var micros := Time.get_ticks_usec() - t0
	print("sw-l1su.5 LoS field rebuild 200x100: %d us (%d cells)" % [micros, field.size()])
	assert_eq(field.size(), n)
