extends GutTest
## Boulder Toss and demolition (sw-l1su.25; arena 05 build steps 3 and 4,
## R1.4, R2.2-R2.6, R3.5-R3.6, tests T6 and T7). The boulder lands on the
## aimed cell (no scatter: the owner dropped random draws), crushes units in
## and around it, pushes units out of it, blocks sight and walkers, and breaks
## to rubble when demolished; rubble returns to the base feature after 2 turns.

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
## ruleset keeps arena_energy, and three test squads: a one-trooper tosser
## with Boulder Toss, three sappers (demolish_per_s 20) and a one-trooper target.
func _rules(cells: Array = []) -> BattleRules:
	var defs := _l().defs.duplicate()
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": W, "height": H, "base": "open", "cells": cells}})
	var rs: Dictionary = _l().templates.values_of("standard").duplicate(true)
	rs["pools"] = ["arena_energy"]
	defs.append({"id": "t_rules", "kind": "ruleset", "values": rs})
	defs.append({"id": "t_sapper", "parent": "trooper", "values": {"demolish_per_s": 20}})
	defs.append({"id": "t_tosser", "parent": "rifle_squad", "values": {"abilities": ["boulder_toss"], "members": [{"unit": "trooper", "count": 1}]}})
	defs.append({"id": "t_sappers", "parent": "rifle_squad", "values": {"members": [{"unit": "t_sapper", "count": 3}]}})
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


## The compiled place_terrain effect of Boulder Toss.
func _toss(r: BattleRules) -> Dictionary:
	var ab := Array(r.ab_ids).find("boulder_toss")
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


## Damage queued on unit `uid`, in whole points.
func _queued_on(s: BattleState, uid: int) -> int:
	var total := 0
	var q := s.damage_queue
	for i in range(0, q.size(), Health.STRIDE):
		if q[i + Health.Q_VICTIM] == uid:
			total += q[i + Health.Q_DAMAGE] / ONE
	return total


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


# ---- Data -------------------------------------------------------------------

func test_boulder_and_rubble_features_compile() -> void:
	var r := _rules()
	var b := r.feature_ids.find("boulder")
	var rb := r.feature_ids.find("rubble")
	assert_true(b >= 0 and rb >= 0)
	assert_eq(r.f_hp[b], 30)
	assert_eq(r.f_hp_shared[b], 1)
	assert_eq(r.f_breaks_to[b], rb)
	assert_eq(r.f_blocks_los[b], BattleRules.LOS_DEPTH + 1, "opaque: blocks on its own")
	assert_eq(r.f_blocks_los[rb], 0)
	assert_eq(r.f_life_turns[rb], 2)
	var foot := r.ut_movement[Array(r.unit_ids).find("trooper")]
	assert_eq(r.mv_cost[foot * r.feature_count() + b], 0, "a boulder is impassable to walkers")
	assert_eq(r.mv_cost[foot * r.feature_count() + rb], 150, "rubble costs 150% (its cost_pct)")
	var e := _toss(r)
	assert_eq([e["size"], e["crush_in"], e["crush_ring"], e["lifetime_turns"]], [2, 8, 3, 0])
	assert_eq(r.ut_demolish[Array(r.unit_ids).find("trooper")], 0)
	assert_eq(r.ut_demolish[Array(r.unit_ids).find("t_sapper")], 20)


# ---- Landing ------------------------------------------------------------------

func test_landing_places_a_shared_hp_boulder_on_the_aimed_cell() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var g := ArenaTerrain.place(s, by, 10 * ONE + HALF / 2, 10 * ONE + HALF, _toss(r))
	assert_gt(g, 0)
	for c in [10 * W + 10, 10 * W + 11, 11 * W + 10, 11 * W + 11]:
		var rec: Array = s.terrain_overlay[c]
		assert_eq(rec, [g, _feat(s, "boulder"), _feat(s, "open"), 30, -1], "cell %d" % c)
	assert_eq(s.terrain_overlay.size(), 4, "the footprint is 2 x 2 from the aimed cell")
	assert_eq(s.terrain_epoch, 4, "each cell is a terrain change")


func test_a_footprint_on_a_boulder_moves_to_the_nearest_free_cell() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, _toss(r))
	var g2 := ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, _toss(r))
	assert_gt(g2, 0)
	# Ring 1 top-lefts all overlap the first boulder; ring 2's lowest index is (8, 8).
	for c in [8 * W + 8, 8 * W + 9, 9 * W + 8, 9 * W + 9]:
		assert_eq(int(s.terrain_overlay[c][0]), g2, "cell %d" % c)
	assert_eq(s.terrain_overlay.size(), 8)


func test_crush_damage_in_the_footprint_and_the_ring_and_push_out() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var inside := _units(s, _squad(s, "t_one", 30, 20, 2))[0]
	var ring := _units(s, _squad(s, "t_one", 30, 25, 2))[0]
	var outside := _units(s, _squad(s, "t_one", 30, 28, 2))[0]
	_put(s, inside, 10, 10)
	_put(s, ring, 12, 11)
	_put(s, outside, 13, 11)
	ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, _toss(r))
	assert_eq(_queued_on(s, inside), 8, "8 crush in the footprint")
	assert_eq(_queued_on(s, ring), 3, "3 crush in the ring")
	assert_eq(_queued_on(s, outside), 0, "nothing two cells out")
	var crush := s.rules.damage_types.find("crush")
	assert_eq(s.damage_queue[Health.Q_TYPE], crush, "crush damage")
	# From the centre of (10, 10): (10, 9) and (9, 10) are 1 m away; (10, 9) has the lower index.
	var row := s.units.row_of(inside)
	assert_eq([s.units.x[row], s.units.y[row]], [10 * ONE + HALF, 9 * ONE + HALF], "pushed to (10, 9)")
	assert_eq(s.units.x[s.units.row_of(ring)], 12 * ONE + HALF, "a unit in the ring stays")


# ---- T6: the doorway -------------------------------------------------------------

## A wall down x = 20 with a 6 m doorway at y 12 to 17.
func _doorway() -> Array:
	return [{"feature": "wall", "x": 20, "y": 0, "w": 1, "h": 12}, {"feature": "wall", "x": 20, "y": 18, "w": 1, "h": 12}]


func test_t6_boulder_through_the_ability_blocks_the_doorway() -> void:
	var r := _rules(_doorway())
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 12, 14)
	var a := {"id": "boulder_toss", "x": 20 * ONE, "y": 14 * ONE}
	var srow := s.squads.row_of(by)
	var stamina := r.pool_ids.find("stamina")
	var before := Pools.value(s, srow, stamina)
	assert_true(s.rules.los(15 * ONE, 15 * ONE, 25 * ONE, 15 * ONE), "sight runs through the open doorway")
	assert_eq(Abilities.validate_use(s, srow, a), "")
	Abilities.apply_use(s, srow, a)
	assert_eq(before - Pools.value(s, srow, stamina), Abilities.cost(s, srow, Abilities.index_of(s, "boulder_toss"), stamina),
		"Boulder Toss costs its thrower Stamina (sw-l1su.70)")
	assert_gt(before - Pools.value(s, srow, stamina), 0)
	assert_eq(s.effective_feature(14 * W + 20), _feat(s, "boulder"))
	assert_eq(s.effective_feature(15 * W + 21), _feat(s, "boulder"))
	assert_false(s.rules.los(15 * ONE, 15 * ONE, 25 * ONE, 15 * ONE), "direct sight through the boulder is blocked")
	assert_true(s.rules.los(15 * ONE, 12 * ONE + HALF, 25 * ONE, 12 * ONE + HALF), "the doorway's edge is still open")
	assert_ne(Abilities.validate_use(s, srow, a), "", "it is cooling down")


func test_t6_a_walker_routes_round_the_boulder() -> void:
	var r := _rules(_doorway())
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var sid := _squad(s, "t_one", 8, 15)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": sid, "type": "move", "x": 34 * ONE, "y": 15 * ONE}]).size(), 0)
	ArenaTerrain.place(s, by, 20 * ONE, 14 * ONE, _toss(r))
	var cls: int = s.rules.sq_route_class[s.squads.tmpl[s.squads.row_of(sid)]]
	assert_false(s.rules.routes.straight_clear(s.rules, cls, 15 * ONE, 15 * ONE, 25 * ONE, 15 * ONE), "the straight leg is cut")
	_run(s, 6)
	var row := s.squads.row_of(sid)
	assert_gt(Fixed.to_int_floor(s.squads.ax[row]), 28, "it got through the doorway beside the boulder")


# ---- T7: demolition, rubble, expiry ----------------------------------------------

func test_t7_three_sappers_break_the_boulder_in_half_a_second() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var sappers := _units(s, _squad(s, "t_sappers", 30, 25))
	ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, _toss(r))
	_put(s, sappers[0], 9, 10)
	_put(s, sappers[1], 12, 10)
	_put(s, sappers[2], 10, 12)
	_terrain_ticks(s, 4 * s.rules.beat_ticks)
	assert_eq(int(s.terrain_overlay[10 * W + 10][3]), 6, "60 hp a second off the shared pool")
	assert_eq(int(s.terrain_overlay[11 * W + 11][3]), 6, "every cell of the group shows the same hp")
	_terrain_ticks(s, s.rules.beat_ticks)
	var rubble := _feat(s, "rubble")
	for c in [10 * W + 10, 10 * W + 11, 11 * W + 10, 11 * W + 11]:
		assert_eq(s.effective_feature(c), rubble, "rubble after half a second, cell %d" % c)
		assert_eq(int(s.terrain_overlay[c][4]), s.tick + 2 * s.rules.ticks_per_turn, "rubble lasts 2 turns")
	assert_true(s.rules.los(8 * ONE, 10 * ONE + HALF, 14 * ONE, 10 * ONE + HALF), "rubble does not block sight")
	_terrain_ticks(s, 2 * s.rules.ticks_per_turn - 1)
	assert_eq(s.effective_feature(10 * W + 10), rubble, "still rubble just before")
	_terrain_ticks(s, 1)
	assert_true(s.terrain_overlay.is_empty(), "the rubble is gone after 2 turns")
	assert_eq(s.effective_feature(10 * W + 10), _feat(s, "open"), "back to the base feature")


func test_a_unit_without_demolish_or_out_of_reach_does_nothing() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var plain := _units(s, _squad(s, "t_one", 30, 25))[0]
	var sapper := _units(s, _squad(s, "t_sappers", 30, 20))
	ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, _toss(r))
	_put(s, plain, 9, 10)
	for uid in sapper:
		_put(s, uid, 14, 10)  # 2 m and more from the boulder's edge
	_terrain_ticks(s, 10 * s.rules.beat_ticks)
	assert_eq(int(s.terrain_overlay[10 * W + 10][3]), 30)


func test_a_boulder_with_a_lifetime_expires_to_rubble() -> void:
	var r := _rules()
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 2, 2)
	var e := _toss(r).duplicate()
	e["lifetime_turns"] = 1
	ArenaTerrain.place(s, by, 10 * ONE, 10 * ONE, e)
	_terrain_ticks(s, s.rules.ticks_per_turn - 1)
	assert_eq(s.effective_feature(10 * W + 10), _feat(s, "boulder"))
	_terrain_ticks(s, 1)
	assert_eq(s.effective_feature(10 * W + 10), _feat(s, "rubble"), "a standing obstacle expires to rubble")


# ---- Determinism ------------------------------------------------------------------

func test_a_landing_saves_reloads_and_runs_to_the_same_hash() -> void:
	var r := _rules(_doorway())
	var s := BattleState.new(1, r, 1)
	var by := _squad(s, "t_tosser", 12, 14)
	var sap := _squad(s, "t_sappers", 18, 14)
	var walker := _squad(s, "t_one", 8, 15)
	assert_eq(BattleOrders.apply(s, 1, [{"squad": walker, "type": "move", "x": 34 * ONE, "y": 15 * ONE}]).size(), 0)
	ArenaTerrain.place(s, by, 20 * ONE, 14 * ONE, _toss(r))
	for uid in _units(s, sap):
		_put(s, uid, 19, 14)
	_run(s, 1)
	var t := BattleState.new(1, r, 1)
	t.copy_from(s)
	assert_eq(t.state_hash(), s.state_hash(), "a reloaded battle hashes like the one it came from")
	_run(s, 3)
	_run(t, 3)
	assert_eq(t.state_hash(), s.state_hash(), "and runs on to the same hash")


func test_opaque_cells_jump_walk_agrees_with_the_blocker_walk() -> void:
	var r := _rules([{"feature": "forest", "x": 5, "y": 5, "w": 3, "h": 20}])
	var s := BattleState.new(1, r, 1)
	var boulder := _feat(s, "boulder")
	var open := _feat(s, "open")
	var seed := 7
	for i in 40:
		seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
		s.set_terrain(seed % (W * H), 1, boulder, open)
	var rr := s.rules
	rr.los_ready()
	for i in 400:
		seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
		var a := seed % (W * H)
		seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF
		var b := seed % (W * H)
		@warning_ignore("integer_division")
		var want := LineOfSights.walk(rr, a % W, a / W, b % W, b / W)
		@warning_ignore("integer_division")
		assert_eq(LineOfSights.jump(rr, a % W, a / W, b % W, b / W), want, "cells %d -> %d" % [a, b])
