extends GutTest
## Navigation data (sw-pjrr, GDD 02 §2.14): the saved bake is the fresh one,
## is never stale, is shared, and formations fit the ground they stand on.

const ONE := Fixed.ONE
const DIR := "user://test_nav"
const BLOCK := [{"feature": "wall", "x": 26, "y": 14, "w": 8, "h": 12}]
const DOOR := [{"feature": "wall", "x": 29, "y": 0, "w": 2, "h": 18}, {"feature": "wall", "x": 29, "y": 22, "w": 2, "h": 18}]
const PILLAR := [{"feature": "wall", "x": 30, "y": 18, "w": 3, "h": 3}]

static var _loader: PackageLoader


func after_all() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR.path_join(f))
		DirAccess.remove_absolute(DIR)


func _rules(cells: Array) -> BattleRules:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	var defs := _loader.defs.duplicate()
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": 60, "height": 40, "base": "open", "cells": cells}})
	var sc: Dictionary = _loader.templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "m"
	sc["zones"] = []
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	var r := BattleRules.compile(TemplateTable.build(defs), "t")
	assert_eq(r.errors, PackedStringArray())
	return r


func _squad(s: BattleState, x: int, y: int, facing: int = 0) -> int:
	var sid := BattleSetup.spawn_squad(s, 1, s.rules.squad_index("rifle_squad"), x * ONE, y * ONE, facing)
	Centroids.update(s)
	return s.squads.row_of(sid)


func _slots(s: BattleState, row: int) -> Array:
	var out := []
	for u in s.units.count():
		if s.squads.row_of(s.units.squad[u]) == row:
			var p := MovementSystem.slot_point(s, u, row)
			out.append(Vector2i(p[0], p[1]))
	return out


func test_a_saved_bake_is_the_fresh_one() -> void:
	var r := _rules(BLOCK + DOOR)
	var a := BattleNav.bake(r.terrain, r.rt_cost[0], r.width, r.height)
	var path := DIR.path_join("a.nav")
	assert_true(a.write(path))
	var b := BattleNav.read(path, r.width, r.height)
	assert_not_null(b)
	assert_eq([b.min_cost, b.clearance, b.costs, b.regions], [a.min_cost, a.clearance, a.costs, a.regions])
	for i in 2:
		for k: String in ["node_cell", "node_sector", "node_partner", "node_cross_cost", "node_tree", "sector_nodes", "intra_to", "intra_cost"]:
			assert_true(a.gates[i].get(k) == b.gates[i].get(k), "frame %d %s" % [i, k])
	assert_null(BattleNav.read(path, r.width, r.height + 1), "a bake of another size")


func test_an_edited_map_never_finds_the_old_bake() -> void:
	var r := _rules([])
	var key := BattleNav.key_of(r.terrain, r.rt_cost[0], r.width, r.height)
	var t := r.terrain.duplicate()
	t[70] = 255 - t[70]
	assert_ne(BattleNav.key_of(t, r.rt_cost[0], r.width, r.height), key)
	var costs := r.rt_cost[0].duplicate()
	costs[0] += 1
	assert_ne(BattleNav.key_of(r.terrain, costs, r.width, r.height), key)


func test_every_shipped_battlefield_has_its_bake() -> void:
	for dir in BattleNav.SHIPPED:
		for w: Array in BattleNav.wanted(dir.get_base_dir()):
			var path := dir.path_join(BattleNav.key_of(w[0], w[1], w[2], w[3]) + ".nav")
			assert_true(FileAccess.file_exists(path), "a battlefield changed: run `hx godot run res://src/tools/bake_nav.gd`")


func test_battles_and_forecasts_share_one_bake() -> void:
	var r := _rules(BLOCK)
	r.routes.warm(r)
	var made := BattleNav.bakes
	var c := r.forecast_copy()
	c.routes.warm(c)
	var again := _rules(BLOCK)
	again.routes.warm(again)
	assert_eq(BattleNav.bakes, made)
	assert_true(is_same(c.routes.nav(c, 0), again.routes.nav(again, 0)))


func test_clearance_counts_walls_but_not_pillars() -> void:
	var r := _rules(BLOCK)
	var nav := r.routes.nav(r, 0)
	assert_eq(nav.clearance[20 * 60 + 30], 0)
	assert_eq(nav.clearance[20 * 60 + 20], 60, "6 m west of the block")
	var p := _rules(PILLAR)
	assert_eq(p.routes.nav(p, 0).clearance[19 * 60 + 29], BattleNav.CLEAR_MAX)


func test_a_formation_with_room_is_left_alone() -> void:
	var s := BattleState.new(1, _rules(BLOCK), 1)
	var row := _squad(s, 10, 20)
	assert_true(FormationFit.points(s, row, 8, ONE, 0).is_empty())


func test_slots_stay_on_open_ground_and_apart() -> void:
	for cells: Array in [BLOCK, DOOR, PILLAR]:
		var s := BattleState.new(1, _rules(cells), 1)
		for at: Array in [[31, 20], [24, 20], [31, 12], [36, 19], [28, 27]]:
			if not s.rules.routes.passable(s.rules, 0, at[0] * ONE, at[1] * ONE):
				continue
			for facing: int in [0, Fixed.ANGLE_HALF, Fixed.ANGLE_HALF / 2, Fixed.ANGLE_HALF / 3]:
				var row := _squad(s, at[0], at[1], facing)
				var spots := {}
				for p: Vector2i in _slots(s, row):
					spots[p] = true
					assert_true(s.rules.routes.passable(s.rules, 0, p.x, p.y), "%s facing %d" % [at, facing])
				assert_gt(spots.size(), 4, "%s facing %d: not heaped on one spot" % [at, facing])


func test_the_fit_mirrors_with_the_map() -> void:
	# The door is the same after a half turn, so the fitted slots are too.
	var s := BattleState.new(1, _rules(DOOR), 1)
	var a := _slots(s, _squad(s, 28, 19, 0))
	var b := _slots(s, _squad(s, 32, 21, Fixed.ANGLE_HALF))
	for i in a.size():
		assert_almost_eq(float(a[i].x + b[i].x) / ONE, 60.0, 0.6)
		assert_almost_eq(float(a[i].y + b[i].y) / ONE, 40.0, 0.6)


## Before the fit, slots inside the block sent units round it for good.
func test_squads_sent_to_one_point_past_a_block_settle() -> void:
	var s := BattleState.new(1, _rules(BLOCK), 1)
	var orders := []
	for y: int in [8, 16, 24, 32]:
		var row := _squad(s, 8, y)
		orders.append({"squad": s.squads.id_at(row), "type": "move", "x": 50 * ONE, "y": 20 * ONE})
	BattleOrders.apply(s, 1, orders)
	var sim := BattleSim.new()
	for i in 5:
		sim.execute_turn(s)
	assert_eq(s.units.moving.count(1), 0, "everyone stands")


func test_a_kept_overworld_search_answers_like_a_new_one() -> void:
	var rng := SimRng.new(11)
	var costs := PackedInt64Array()
	for i in 30 * 20:
		costs.append([-1, 2, 7, 7, 12][rng.next_below(5)])
	var avoid := PackedByteArray()
	avoid.resize(600)
	for i in 30:
		avoid[rng.next_below(600)] = 1
	var battles := PackedInt64Array([100, 333])
	var kept := HexSearch.new(305, 30, 20, costs, avoid, battles)
	for i in 80:
		var to := rng.next_below(600)
		if to != 305:
			assert_eq(kept.path_to(to), HexSearch.new(305, 30, 20, costs, avoid, battles).path_to(to), "to %d" % to)
