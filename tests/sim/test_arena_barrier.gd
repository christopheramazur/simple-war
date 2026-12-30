extends GutTest
## Stone Barrier (sw-l1su.26; arena 05 build step 5, R3.1-R3.8, test T8). A
## straight wall of 1 x 1 cells centred on the aim, across the bearing from the
## thrower; each cell has 20 hp and breaks to rubble; the whole line expires
## to rubble after its lifetime. It blocks walking and direct sight, and does
## not soak shots (D3): a shot that would cross it is never fired (BLOCKED).

const ONE := Fixed.ONE
const HALF := Fixed.HALF
const W := 40
const H := 30

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## Core plus arena rules on a W x H open map with `cells` painted on it; the
## ruleset keeps arena_energy. Squads: a one-trooper barrier layer
## (Stone Barrier), a one-trooper walker, a one-trooper target, and one sapper
## (demolish 2).
func _rules(cells: Array = []) -> BattleRules:
	var defs := _l().defs.duplicate()
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": W, "height": H, "base": "open", "cells": cells}})
	var rs: Dictionary = _l().templates.values_of("standard").duplicate(true)
	rs["pools"] = ["arena_energy"]
	defs.append({"id": "t_rules", "kind": "ruleset", "values": rs})
	defs.append({"id": "t_sapper", "parent": "trooper", "values": {"demolish_per_s": 20}})
	defs.append({"id": "t_layer", "parent": "rifle_squad", "values": {"abilities": ["stone_barrier"], "members": [{"unit": "trooper", "count": 1}]}})
	defs.append({"id": "t_one", "parent": "rifle_squad", "values": {"members": [{"unit": "trooper", "count": 1}]}})
	defs.append({"id": "t_sap", "parent": "rifle_squad", "values": {"members": [{"unit": "t_sapper", "count": 1}]}})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "m"
	sc["zones"] = []
	sc["ruleset"] = "t_rules"
	sc["turn_s"] = 3
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	var r := BattleRules.compile(TemplateTable.build(defs), "t")
	assert_eq(r.errors, PackedStringArray())
	return r


## The compiled place_terrain effect of Stone Barrier.
func _barrier(r: BattleRules) -> Dictionary:
	var ab := Array(r.ab_ids).find("stone_barrier")
	for e: Dictionary in r.fx.bundles[r.ab_bundle[ab]]["effects"]:
		if e["op"] == "place_terrain":
			return e
	return {}


func _squad(s: BattleState, tmpl: String, x: int, y: int, player: int = 1) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index(tmpl), x * ONE, y * ONE, 0)
	Centroids.update(s)
	return sid


func _units(s: BattleState, sid: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for row in s.units.count():
		if s.units.squad[row] == sid:
			out.append(s.units.id_at(row))
	return out


## Puts unit `uid` at the centre of cell (cx, cy).
func _put(s: BattleState, uid: int, cx: int, cy: int) -> void:
	s.units.set_value(uid, &"x", cx * ONE + HALF)
	s.units.set_value(uid, &"y", cy * ONE + HALF)


func _feat(s: BattleState, name: String) -> int:
	return s.rules.feature_ids.find(name)


func _run(s: BattleState, turns: int) -> void:
	var sim := BattleSim.new()
	for _t in turns:
		sim.execute_turn(s)


## Steps only the terrain pass for `ticks` ticks (expiry and demolition).
func _terrain_ticks(s: BattleState, ticks: int) -> void:
	for _i in ticks:
		s.tick += 1
		TerrainSystem.new().run(s)


## Lays a barrier from a caster at (cx, cy) with the aim at (ax, ay), cells.
func _lay(s: BattleState, by: int, ax: int, ay: int, e: Dictionary = {}) -> int:
	var use := e if not e.is_empty() else _barrier(s.rules)
	return ArenaTerrain.place_line(s, by, ax * ONE + HALF, ay * ONE + HALF, use)


## The barrier cells (cell indexes) in the overlay, sorted.
func _barrier_cells(s: BattleState) -> PackedInt64Array:
	var out := PackedInt64Array()
	var bf := _feat(s, "barrier")
	for c: int in s.terrain_overlay:
		if int((s.terrain_overlay[c] as Array)[1]) == bf:
			out.append(c)
	out.sort()
	return out


# ---- Data -------------------------------------------------------------------

func test_barrier_feature_and_ability_compile() -> void:
	var r := _rules()
	var b := r.feature_ids.find("barrier")
	var rb := r.feature_ids.find("rubble")
	assert_true(b >= 0 and rb >= 0)
	assert_eq(r.f_hp[b], 20, "20 hp a cell")
	assert_eq(r.f_hp_shared[b], 0, "each cell breaks on its own (R3.4)")
	assert_eq(r.f_breaks_to[b], rb)
	assert_eq(r.f_blocks_los[b], BattleRules.LOS_DEPTH + 1, "opaque: one cell thick still blocks sight")
	var foot := r.ut_movement[Array(r.unit_ids).find("trooper")]
	assert_eq(r.mv_cost[foot * r.feature_count() + b], 0, "impassable to walkers (R3.3)")
	var e := _barrier(r)
	assert_eq([e["line"], e["length"], e["lifetime_turns"], e["feature"] == b], [true, 12, 3, true])
	assert_eq(Array(r.ab_ids).find("stone_barrier") >= 0, true)


# ---- The line -------------------------------------------------------------------

func test_a_horizontal_bearing_lays_a_vertical_wall_centred_on_the_aim() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var g := _lay(s, by, 15, 15)
	assert_gt(g, 0)
	var cells := _barrier_cells(s)
	assert_eq(cells.size(), 12)
	for y in range(9, 21):
		var c := y * W + 15
		assert_true(cells.has(c), "cell (15, %d) is barrier" % y)
		assert_eq(s.terrain_overlay[c][3], 20, "20 hp a cell")
	assert_false(s.rules.los(5 * ONE + HALF, 15 * ONE + HALF, 25 * ONE + HALF, 15 * ONE + HALF), "a 1 cell wall blocks sight")


func test_a_diagonal_bearing_lays_a_diagonal_wall() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 5)
	_lay(s, by, 15, 15)
	var cells := _barrier_cells(s)
	assert_eq(cells.size(), 12)
	assert_true(cells.has(15 * W + 15), "the aimed cell")
	# Perpendicular to (1, 1): (-1, 1), so k = -6 is (21, 9) and k = 5 is (10, 20).
	assert_true(cells.has(9 * W + 21), "north-east end")
	assert_true(cells.has(20 * W + 10), "south-west end")


func test_the_line_is_clipped_to_the_map() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 10, 1)
	_lay(s, by, 3, 1)
	var cells := _barrier_cells(s)
	assert_eq(cells.size(), 8, "y 0 to 7 of the 12-cell line; the rest is off the map")
	assert_eq(cells[0], 0 * W + 3)


func test_a_unit_or_a_boulder_in_the_line_leaves_a_gap() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var walker := _units(s, _squad(s, "t_one", 30, 25))[0]
	_put(s, walker, 15, 12)
	s.set_terrain(9 * W + 15, 1, _feat(s, "boulder"), _feat(s, "open"), 30, -1)
	var g := _lay(s, by, 15, 15)
	assert_gt(g, 0)
	assert_eq(s.effective_feature(12 * W + 15), _feat(s, "open"), "no barrier under a living unit (R3.2)")
	assert_eq(s.effective_feature(9 * W + 15), _feat(s, "boulder"), "the boulder stays a boulder")
	assert_eq(_barrier_cells(s).size(), 10, "the 12-cell line minus the two gaps")


func test_a_dead_unit_does_not_block_the_line() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var dead := _units(s, _squad(s, "t_one", 30, 25))[0]
	_put(s, dead, 15, 12)
	s.units.set_value(dead, &"hp", 0)
	_lay(s, by, 15, 15)
	assert_eq(s.effective_feature(12 * W + 15), _feat(s, "barrier"))


func test_a_second_line_keeps_the_existing_barrier_cell() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var first := _lay(s, by, 15, 15)
	var by2 := _squad(s, "t_layer", 15, 5)
	var second := _lay(s, by2, 15, 15)
	assert_gt(second, first)
	assert_eq(int(s.terrain_overlay[15 * W + 15][0]), first, "the crossing cell keeps the first barrier's group")
	assert_eq(_barrier_cells(s).size(), 12 + 11, "the crossing cell is not replaced")


func test_an_aim_on_the_thrower_places_nothing() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 15, 15)
	var g := ArenaTerrain.place_line(s, by, s.squads.cx[s.squads.row_of(by)], s.squads.cy[s.squads.row_of(by)], _barrier(r))
	assert_eq(g, -1, "no bearing, no line")
	assert_true(s.terrain_overlay.is_empty())


# ---- T8: expiry on the tick -------------------------------------------------------

func test_t8_a_six_cell_barrier_expires_to_rubble_on_the_tick() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var e := _barrier(r).duplicate()
	e["length"] = 6
	_lay(s, by, 15, 15, e)
	var cells := _barrier_cells(s)
	assert_eq(cells.size(), 6, "a six-cell road block")
	var tpt := s.rules.ticks_per_turn
	_terrain_ticks(s, 3 * tpt - 1)
	for c in cells:
		assert_eq(s.effective_feature(c), _feat(s, "barrier"), "still blocked one tick before expiry")
	assert_false(s.rules.los(5 * ONE + HALF, 15 * ONE + HALF, 25 * ONE + HALF, 15 * ONE + HALF), "and it blocks sight")
	_terrain_ticks(s, 1)
	for c in cells:
		assert_eq(s.effective_feature(c), _feat(s, "rubble"), "rubble on the expiry tick")
		assert_eq(int(s.terrain_overlay[c][4]), s.tick + 2 * tpt, "the rubble lasts 2 turns")
	assert_true(s.rules.los(5 * ONE + HALF, 15 * ONE + HALF, 25 * ONE + HALF, 15 * ONE + HALF), "rubble does not block sight")
	assert_gt(s.rules.mv_cost[s.rules.ut_movement[Array(s.rules.unit_ids).find("trooper")] * s.rules.feature_count() + _feat(s, "rubble")], 0, "rubble is passable")
	_terrain_ticks(s, 2 * tpt)
	assert_true(s.terrain_overlay.is_empty(), "the rubble is gone after its 2 turns")


# ---- Demolition ---------------------------------------------------------------------

func test_a_sapper_breaks_one_cell_in_a_second_and_leaves_the_rest() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	_lay(s, by, 15, 15)
	var sapper := _units(s, _squad(s, "t_sap", 30, 25))[0]
	_put(s, sapper, 14, 15)
	_terrain_ticks(s, 9 * s.rules.beat_ticks)
	assert_eq(int(s.terrain_overlay[15 * W + 15][3]), 2, "20 a second off its own 20 hp")
	_terrain_ticks(s, s.rules.beat_ticks)
	assert_eq(s.effective_feature(15 * W + 15), _feat(s, "rubble"), "the struck cell is rubble after a second")
	assert_eq(s.effective_feature(16 * W + 15), _feat(s, "barrier"), "its neighbours along the line still stand")
	assert_eq(s.effective_feature(16 * W + 15), _feat(s, "barrier"))


# ---- Through the ability -----------------------------------------------------------

func test_stone_barrier_through_the_ability_costs_energy_and_blocks_the_line() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var a := {"id": "stone_barrier", "x": 15 * ONE + HALF, "y": 15 * ONE + HALF}
	var srow := s.squads.row_of(by)
	var stamina := r.pool_ids.find("stamina")
	var before := Pools.value(s, srow, stamina)
	assert_eq(Abilities.validate_use(s, srow, a), "")
	Abilities.apply_use(s, srow, a)
	assert_eq(before - Pools.value(s, srow, stamina), Abilities.cost(s, srow, Abilities.index_of(s, "stone_barrier"), stamina),
		"Stone Barrier costs its layer Stamina (sw-l1su.70)")
	assert_gt(before - Pools.value(s, srow, stamina), 0)
	assert_eq(_barrier_cells(s).size(), 12)
	assert_ne(Abilities.validate_use(s, srow, a), "", "it is cooling down")


func test_a_barrier_saves_reloads_and_runs_to_the_same_hash() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_layer", 5, 15)
	var walker := _squad(s, "t_one", 2, 25)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": walker, "type": "move", "x": 34 * ONE, "y": 25 * ONE}]).size(), 0)
	_lay(s, by, 15, 15)
	_run(s, 1)
	var t := BattleState.new(1, r, 1)
	t.copy_from(s)
	assert_eq(t.state_hash(), s.state_hash(), "a reloaded battle hashes like the one it came from")
	_run(s, 3)
	_run(t, 3)
	assert_eq(t.state_hash(), s.state_hash(), "and runs on to the same hash")
