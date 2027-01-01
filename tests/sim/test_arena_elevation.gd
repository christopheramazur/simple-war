extends GutTest
## Elevation (sw-l1su.30; arena 05 §2.7, build steps 14 and 15, tests T11 and
## T12). The ruleset's height.elevation switch is off in core (flat ground,
## no height layer, core hashes unchanged: test_combat_scale's goldens) and on
## in the arena rulesets. Raised ground changes reach (R7.2), blocks sight
## lines below it (R7.4, R7.5), slows walkers going up (R7.7), hurts units
## that drop 2 or more levels (R7.8, R7.9) and lets high observers see
## further (R7.10). Routes ignore height (D8).

const ONE := Fixed.ONE
const HALF := Fixed.HALF
const W := 40
const H := 30

static var _loader: PackageLoader
static var _core: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _core_only() -> PackageLoader:
	if _core == null:
		_core = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _core


## Core plus arena on a W x H open map with `cells` (features, elevation,
## stamps), the arena_height ruleset (elevation on) unless `elevation` is
## false. `extra` templates are added. Squads: t_gun (one trooper with a 12 m
## rifle) and t_one (one plain trooper).
func _rules(cells: Array, elevation: bool = true, extra: Array = []) -> BattleRules:
	var defs := _l().defs.duplicate()
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": W, "height": H, "base": "open", "cells": cells}})
	defs.append_array(extra)
	var rs: Dictionary = _l().templates.values_of("arena_height").duplicate(true)
	rs["height"]["elevation"] = elevation
	defs.append({"id": "t_rules", "kind": "ruleset", "values": rs})
	defs.append({"id": "t_rifle12", "parent": "rifle", "values": {"range": 12}})
	defs.append({"id": "t_gunner", "parent": "trooper", "values": {"weapon": "t_rifle12"}})
	defs.append({"id": "t_gun", "parent": "rifle_squad", "values": {"members": [{"unit": "t_gunner", "count": 1}]}})
	defs.append({"id": "t_one", "parent": "rifle_squad", "values": {"members": [{"unit": "trooper", "count": 1}]}})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "m"
	sc["zones"] = []
	sc["ruleset"] = "t_rules"
	sc["turn_s"] = 3
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	var r := BattleRules.compile(TemplateTable.build(defs), "t")
	assert_eq(r.errors, PackedStringArray())
	return r


func _squad(s: BattleState, tmpl: String, cx: int, cy: int, player: int = 1) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index(tmpl), cx * ONE + HALF, cy * ONE + HALF, 0)
	Centroids.update(s)
	return sid


func _unit(s: BattleState, sid: int) -> int:
	for row in s.units.count():
		if s.units.squad[row] == sid:
			return row
	return -1


## The centre of cell coordinate n, fixed.
func _c(n: int) -> int:
	return n * ONE + HALF


func _rect(level: int, x: int, y: int, w: int = 1, h: int = 1) -> Dictionary:
	return {"elevation": level, "x": x, "y": y, "w": w, "h": h}


func _run(s: BattleState, turns: int) -> void:
	var sim := BattleSim.new()
	for _t in turns:
		sim.execute_turn(s)


# ---- The switch and the layer -------------------------------------------------

func test_core_rules_are_flat_and_keep_no_layer() -> void:
	for l: PackageLoader in [_core_only(), _l()]:
		var r := BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
		assert_eq(r.errors, PackedStringArray())
		assert_false(r.elevation, "core's standard ruleset keeps elevation off (D1)")
		assert_true(r.elev.is_empty(), "no height layer with the switch off")
		var w := r.ut_weapon[Array(r.unit_ids).find("trooper")]
		assert_eq(r.reach(w, 0, 0, 9 * ONE, 9 * ONE), r.wp_range[w], "reach is the plain range")


func test_switch_off_ignores_the_map_heights() -> void:
	var r := _rules([_rect(2, 5, 5, 4, 4)], false)
	assert_true(r.elev.is_empty())
	assert_eq(Elevation.level_at(r, _c(6), _c(6)), 0)


func test_every_arena_scenario_runs_with_elevation_on() -> void:
	var core_ids := _core_only().templates.ids()
	var n := 0
	for tid in _l().templates.ids():
		if core_ids.has(tid) or _l().templates.kind_of(tid) != "scenario":
			continue
		var r := BattleRules.compile(_l().templates, tid, _l().data_hash)
		assert_eq(r.errors, PackedStringArray(), tid)
		assert_true(r.elevation, "%s: elevation on" % tid)
		assert_eq(r.elev.size(), r.width * r.height, "%s: a height layer" % tid)
		n += 1
	assert_gt(n, 5, "the arena formats and labs")


func test_the_arena_map_carries_its_hill() -> void:
	var r := BattleRules.compile(_l().templates, "arena_format_1v1", _l().data_hash)
	# arena_vale (sw-l1su.57): a three-level plateau in the middle of 120 x 80.
	assert_eq(r.el_max, 3)
	assert_eq(Elevation.level_of_cell(r, 0, 0), 0)
	assert_eq(Elevation.level_of_cell(r, 48, 28), 1, "the plateau")
	assert_eq(Elevation.level_of_cell(r, 71, 51), 1)
	assert_eq(Elevation.level_of_cell(r, 54, 34), 2, "its second level, painted later")
	assert_eq(Elevation.level_of_cell(r, 58, 38), 3, "its peak")
	assert_eq(Elevation.level_of_cell(r, 72, 52), 0)
	assert_eq(r.terrain[38 * r.width + 58], r.feature_ids.find("open"), "an elevation entry paints no feature")


func test_a_stamp_carries_its_heights_and_turns_them() -> void:
	var inner := {"id": "m_inner", "kind": "battle_map", "values": {"width": 4, "height": 2, "base": "open",
		"cells": [_rect(1, 0, 0)]}}
	var r := _rules([{"stamp": "m_inner", "x": 10, "y": 10, "rotate": 90}], true, [inner])
	# A quarter turn clockwise sends (x, y) on a 4 x 2 grid to (1 - y, x).
	assert_eq(Elevation.level_of_cell(r, 11, 10), 1)
	assert_eq(Elevation.level_of_cell(r, 10, 10), 0)


func test_the_layer_is_hashed_only_with_elevation_on() -> void:
	var flat := _rules([], false)
	var on := _rules([])
	var a := BattleState.new(1, flat, 1)
	var b := BattleState.new(1, on, 1)
	assert_true(flat.elev.is_empty())
	assert_eq(on.elev.size(), W * H)
	assert_ne(a.state_hash(), b.state_hash(), "the layer is part of the state hash when on")
	var b2 := BattleState.new(1, _rules([_rect(1, 3, 3)]), 1)
	assert_ne(b.state_hash(), b2.state_hash(), "and a different hill hashes differently")


# ---- R7.2 reach: T11 ----------------------------------------------------------

func test_t11_height_changes_reach() -> void:
	var r := _rules([_rect(2, 5, 10), _rect(2, 19, 20)])
	var s := BattleState.new(1, r, 1)
	var a := _squad(s, "t_gun", 5, 10)
	var a_tgt := _squad(s, "t_one", 19, 10, 2)
	var b := _squad(s, "t_gun", 5, 20)
	var b_tgt := _squad(s, "t_one", 19, 20, 2)
	var w := int(r.weapon_index["t_rifle12"])
	assert_eq(r.wp_range[w], 12 * ONE)
	assert_eq(r.reach(w, _c(5), _c(10), _c(19), _c(10)), 16 * ONE, "2 levels above: +4 m")
	assert_eq(r.reach(w, _c(5), _c(20), _c(19), _c(20)), 8 * ONE, "2 levels below: -4 m")
	var ua := _unit(s, a)
	var ub := _unit(s, b)
	var m := r.pick_mode(w, false)
	var d := 14 * ONE
	assert_eq(CombatSystem.shot_gate(s, ua, _unit(s, a_tgt), w, m, d), CombatSystem.GATE_OK, "A has the shot")
	assert_eq(CombatSystem.shot_gate(s, ub, _unit(s, b_tgt), w, m, d), CombatSystem.GATE_OUT_OF_RANGE, "B is out of range")


func test_reach_bonus_caps_at_two_levels() -> void:
	var r := _rules([_rect(3, 5, 5)])
	assert_eq(Elevation.reach_bonus(r, _c(5), _c(5), _c(9), _c(5)), 4 * ONE)
	assert_eq(Elevation.reach_bonus(r, _c(9), _c(5), _c(5), _c(5)), -4 * ONE)
	assert_eq(Elevation.max_reach_bonus(r), 4 * ONE)


# ---- R7.4 to R7.6 sight lines: T12 --------------------------------------------

func test_t12_a_ridge_blocks_from_the_ground_not_from_above() -> void:
	var r := _rules([_rect(1, 7, 5), _rect(2, 2, 25), _rect(1, 7, 25)])
	assert_false(r.los(_c(2), _c(5), _c(12), _c(5)), "eyes at 150 cm, ridge top 200 cm: BLOCKED")
	assert_true(r.los(_c(2), _c(15), _c(12), _c(15)), "no ridge: clear")
	assert_true(r.los(_c(2), _c(25), _c(12), _c(25)), "shooter eye 550 cm over the ridge: SHOT")
	assert_false(r.los(_c(12), _c(5), _c(2), _c(5)), "the same both ways")


func test_t12_through_line_of_fire() -> void:
	var r := _rules([_rect(1, 7, 5), _rect(2, 2, 25), _rect(1, 7, 25)])
	var s := BattleState.new(1, r, 1)
	var low := _squad(s, "t_one", 2, 5)
	var low_tgt := _squad(s, "t_one", 12, 5, 2)
	var high := _squad(s, "t_one", 2, 25)
	var high_tgt := _squad(s, "t_one", 12, 25, 2)
	var w := r.ut_weapon[Array(r.unit_ids).find("trooper")]
	var m := r.pick_mode(w, false)
	assert_eq(CombatSystem.shot_gate(s, _unit(s, low), _unit(s, low_tgt), w, m, 10 * ONE), CombatSystem.GATE_NO_LOS)
	assert_eq(CombatSystem.shot_gate(s, _unit(s, high), _unit(s, high_tgt), w, m, 10 * ONE), CombatSystem.GATE_OK)


func test_height_sight_agrees_with_a_reference_walk() -> void:
	# Elevation.clear against a plain float walk over the same cells
	# (LineOfSights.jump's closed form), on a map of mixed levels.
	var cells := []
	for i in 30:
		cells.append(_rect((i * 7) % 4, (i * 13) % W, (i * 11) % H, 1 + i % 3, 1 + (i * 5) % 3))
	var r := _rules(cells)
	var checked := 0
	for k in 400:
		var x0 := (k * 17) % W
		var y0 := (k * 29) % H
		var x1 := (k * 31 + 7) % W
		var y1 := (k * 23 + 3) % H
		if x0 == x1 and y0 == y1:
			continue
		assert_eq(Elevation.clear(r, x0, y0, x1, y1), _reference(r, x0, y0, x1, y1), "(%d,%d)->(%d,%d)" % [x0, y0, x1, y1])
		checked += 1
	assert_gt(checked, 350)


func _reference(r: BattleRules, x0: int, y0: int, x1: int, y1: int) -> bool:
	var es := 150.0 + 200.0 * r.elev[y0 * W + x0]
	var et := 150.0 + 200.0 * r.elev[y1 * W + x1]
	var a := absi(x1 - x0)
	var b := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var n := maxi(a, b)
	for i in range(1, n):
		var cx: int
		var cy: int
		if a >= b:
			cx = x0 + sx * i
			cy = y0 + sy * int((2 * b * i + a) / (2 * a))
		else:
			cy = y0 + sy * i
			cx = x0 + sx * int((2 * a * i + b) / (2 * b))
		if 200.0 * r.elev[cy * W + cx] > es + (et - es) * float(i) / float(n) + 1e-9:
			return false
	return true


# ---- R7.10 sight -------------------------------------------------------------

func test_raised_observers_see_further() -> void:
	var r := _rules([_rect(2, 5, 5), _rect(3, 6, 6)])
	assert_eq(Elevation.sight_bonus(r, _c(5), _c(5), _c(9), _c(9)), 2 * ONE, "2 levels above: +2 m")
	assert_eq(Elevation.sight_bonus(r, _c(6), _c(6), _c(9), _c(9)), 2 * ONE, "capped at 2 levels")
	assert_eq(Elevation.sight_bonus(r, _c(9), _c(9), _c(5), _c(5)), 0, "low ground does not shorten sight")


# ---- R7.7 uphill, R7.8 falls ---------------------------------------------------

func test_uphill_speed_numbers() -> void:
	var r := _rules([])
	assert_eq([-1, 0, 1, 2, 3].map(func(gain: int) -> int: return Elevation.uphill_pct(r, gain, 0)), [100, 100, 85, 70, 60])
	r.mv_uphill[0] = 5
	assert_eq(Elevation.uphill_pct(r, 2, 0), 90, "a movement profile's own number (sw-ln92.5)")


func test_walking_up_a_step_is_slower_than_the_flat() -> void:
	var r := _rules([_rect(2, 8, 2, 30, 5)])
	var s := BattleState.new(1, r, 1)
	var up := _squad(s, "t_one", 2, 4)
	var flat := _squad(s, "t_one", 2, 14)
	assert_eq(BattleOrders.apply(s, 1, [
		{"squad": up, "type": "move", "x": _c(36), "y": _c(4)},
		{"squad": flat, "type": "move", "x": _c(36), "y": _c(14)}]), PackedStringArray())
	_run(s, 1)
	var xu := s.units.x[_unit(s, up)]
	var xf := s.units.x[_unit(s, flat)]
	assert_gt(xu, 8 * ONE, "the climber reached the step")
	assert_lt(xu, xf, "climbing 2 levels costs speed (R7.7)")


func test_falls_hurt_from_two_levels_not_from_one() -> void:
	var r := _rules([_rect(2, 2, 2, 8, 5), _rect(1, 2, 12, 8, 5)])
	var s := BattleState.new(1, r, 1)
	var drop2 := _squad(s, "t_one", 8, 4)
	var drop1 := _squad(s, "t_one", 8, 14)
	var u2 := s.units.id_at(_unit(s, drop2))
	var hp1 := s.units.hp[_unit(s, drop1)]
	assert_eq(BattleOrders.apply(s, 1, [
		{"squad": drop2, "type": "move", "x": _c(16), "y": _c(4)},
		{"squad": drop1, "type": "move", "x": _c(16), "y": _c(14)}]), PackedStringArray())
	var fell := []
	for _t in 2:
		_run(s, 1)
		for e: SimEvent in s.turn_log:
			if e.type == &"unit_fell":
				fell.append(e)
	assert_eq(fell.size(), 1, "one fall: the 2-level drop")
	if fell.size() == 1:
		assert_eq(int(fell[0].data["unit"]), u2)
		assert_eq(int(fell[0].data["levels"]), 2)
		assert_eq(int(fell[0].data["damage"]), 6, "3 a level (R7.8)")
	assert_eq(s.units.hp[_unit(s, drop1)], hp1, "a 1-level drop costs nothing")
	assert_true(Elevation.level_at(r, s.units.x[_unit(s, drop2)], s.units.y[_unit(s, drop2)]) == 0, "the faller is down")


func test_fall_damage_table_and_land() -> void:
	var r := _rules([_rect(3, 5, 5)])
	assert_eq([Elevation.fall_damage(r, 0), Elevation.fall_damage(r, 1), Elevation.fall_damage(r, 2), Elevation.fall_damage(r, 3), Elevation.fall_damage(r, 5)],
		[0, 0, 6, 9, 12])
	var s := BattleState.new(1, r, 1)
	var sid := _squad(s, "t_one", 9, 9)
	var uid := s.units.id_at(_unit(s, sid))
	var queued := s.damage_queue.size()
	Elevation.land(s, uid, 3, _c(9), _c(9))
	assert_eq(s.events.of_type(&"unit_fell").size(), 1, "a push off a 3-level ledge falls (R7.9)")
	assert_gt(s.damage_queue.size(), queued, "its impact is queued")
	Elevation.land(s, uid, 1, _c(9), _c(9))
	assert_eq(s.events.of_type(&"unit_fell").size(), 1, "one level: no fall")
