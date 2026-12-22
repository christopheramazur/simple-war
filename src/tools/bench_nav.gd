extends SceneTree
## Measures battlefield navigation: what baking a map costs, and how squads
## hold together walking round obstacles. Run with
## `hx godot run res://src/tools/bench_nav.gd -- [bake|walk|all]`.
##
## Walk columns: `turns` until every unit stands by its slot (- = never);
## `off` mean metres between a walking squad's units and their slots; `far`
## the farthest a unit got from its anchor; `stall` percent of unit-ticks off
## the slot and hardly moving; `wind` degrees turned per metre walked;
## `under` pairs closer than their separation at the end; `ms` per tick.

const ONE := Fixed.ONE
const MAX_TURNS := 14
const PILLARS := [[20, 8, 3, 3], [20, 18, 3, 3], [20, 28, 3, 3], [28, 13, 3, 3], [28, 23, 3, 3], [36, 8, 3, 3], [36, 18, 3, 3], [36, 28, 3, 3]]
const FOUR := [[8, 8], [8, 16], [8, 24], [8, 32]]
## Name -> [walls [x, y, w, h], where each squad starts, the shared goal].
const WALKS := {
	"open": [[], [[8, 20]], [50, 20]],
	"door6": [[[30, 0, 2, 17], [30, 23, 2, 17]], [[10, 12]], [50, 28]],
	"door3": [[[30, 0, 2, 19], [30, 22, 2, 18]], [[10, 12]], [50, 28]],
	"corner": [[[20, 14, 18, 26]], [[10, 32]], [46, 32]],
	"block": [[[26, 14, 8, 12]], [[8, 20]], [52, 20]],
	"pillars": [PILLARS, [[8, 20]], [52, 21]],
	"corridor": [[[18, 0, 24, 18], [18, 23, 24, 17]], [[8, 10]], [52, 30]],
	"four_door6": [[[30, 0, 2, 17], [30, 23, 2, 17]], FOUR, [50, 20]],
	"four_block": [[[26, 14, 8, 12]], FOUR, [50, 20]],
	"four_pillars": [PILLARS, FOUR, [52, 21]],
}

var _l: PackageLoader


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var what := a[0] if not a.is_empty() else "all"
	_l = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	if what != "walk":
		_bake()
	if what != "bake":
		print("%-14s %-9s %5s %6s %6s %6s %6s %6s %6s" % ["walk", "order", "turns", "off", "far", "stall", "wind", "under", "ms"])
		for id: String in WALKS:
			for together: bool in ([true, false] if (WALKS[id][1] as Array).size() > 1 else [false]):
				_walk(id, together)
	quit()


func _bake() -> void:
	print("%-22s %9s %7s %9s %9s %9s" % ["scenario", "cells", "classes", "warm ms", "plan ms", "again us"])
	for id in _l.templates.ids():
		if _l.templates.kind_of(id) != "scenario" or _l.templates.is_abstract(id):
			continue
		var r := BattleRules.compile(_l.templates, id)
		if not r.errors.is_empty():
			continue
		var t := Time.get_ticks_usec()
		r.routes.warm(r)
		var warm := Time.get_ticks_usec() - t
		var rng := SimRng.new(7)
		var pts := []
		for i in 40:
			pts.append([rng.next_below(r.width) * ONE, rng.next_below(r.height) * ONE, rng.next_below(r.width) * ONE, rng.next_below(r.height) * ONE])
		t = Time.get_ticks_usec()
		for p: Array in pts:
			r.routes.next_waypoint(r, 0, p[0], p[1], p[2], p[3])
		var plan := Time.get_ticks_usec() - t
		t = Time.get_ticks_usec()
		for p: Array in pts:
			r.routes.next_waypoint(r, 0, p[0], p[1], p[2], p[3])
		print("%-22s %9d %7d %9.1f %9.2f %9.1f" % [id, r.width * r.height, r.rt_cost.size(), warm / 1000.0, plan / 40000.0, (Time.get_ticks_usec() - t) / 40.0])


func _rules(walls: Array) -> BattleRules:
	var defs := _l.defs.duplicate()
	var cells := []
	for w: Array in walls:
		cells.append({"feature": "wall", "x": w[0], "y": w[1], "w": w[2], "h": w[3]})
	defs.append({"id": "bn_m", "kind": "battle_map", "values": {"width": 60, "height": 40, "base": "open", "cells": cells}})
	var sc: Dictionary = _l.templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "bn_m"
	sc["zones"] = []
	defs.append({"id": "bn_t", "kind": "scenario", "values": sc})
	return BattleRules.compile(TemplateTable.build(defs), "bn_t")


func _walk(id: String, together: bool) -> void:
	var w: Array = WALKS[id]
	var r := _rules(w[0])
	if not r.errors.is_empty():
		print(id, " ", r.errors)
		return
	var s := BattleState.new(1, r, 1)
	var orders := []
	for at: Array in w[1]:
		var sid := BattleSetup.spawn_squad(s, 1, r.squad_index("rifle_squad"), at[0] * ONE, at[1] * ONE, 0)
		# Together: one multi-select move, offsets kept. Each: all to one point.
		var o := {"squad": sid, "type": "move", "x": w[2][0] * ONE, "y": w[2][1] * ONE + ((int(at[1]) - 20) * ONE if together else 0)}
		if together:
			o["cluster"] = 1
		orders.append(o)
	Centroids.update(s)
	BattleOrders.apply(s, 1, orders)
	var m := {"off": 0.0, "n": 0, "far": 0.0, "stall": 0, "turned": 0.0, "walked": 0.0, "done": -1, "tick": 0}
	var last := {}
	var sim := BattleSim.new()
	sim.tick_hook = _measure.bind(m, last)
	var t := Time.get_ticks_usec()
	for i in MAX_TURNS:
		sim.execute_turn(s)
		if m["done"] >= 0:
			break
	var ms := (Time.get_ticks_usec() - t) / 1000.0 / maxi(m["tick"], 1)
	var under := 0
	for a in s.units.count():
		for b in range(a + 1, s.units.count()):
			if Fixed.distance(s.units.x[a], s.units.y[a], s.units.x[b], s.units.y[b]) < r.ut_sep[s.units.tmpl[a]] * 9 / 10:
				under += 1
	print("%-14s %-9s %5s %6.2f %6.1f %6.1f %6.1f %6d %6.2f" % [id, "together" if together else "each",
		"%.1f" % (float(m["done"]) / r.ticks_per_turn) if m["done"] >= 0 else "-", m["off"] / maxi(m["n"], 1), m["far"],
		100.0 * m["stall"] / maxi(m["n"], 1), m["turned"] / maxf(m["walked"], 0.01), under, ms])


## One tick: `last` is unit row -> [x, y, heading or null].
func _measure(st: BattleState, m: Dictionary, last: Dictionary) -> void:
	m["tick"] += 1
	var u := st.units
	var there := true
	for row in u.count():
		var srow := st.squads.row_of(u.squad[row])
		var slot := MovementSystem.slot_point(st, row, srow)
		var off := float(Fixed.distance(u.x[row], u.y[row], slot[0], slot[1])) / ONE
		m["far"] = maxf(m["far"], float(Fixed.distance(u.x[row], u.y[row], st.squads.ax[srow], st.squads.ay[srow])) / ONE)
		if off > 1.0 or st.squads.moving[srow] == 1:
			there = false
			m["off"] += off
			m["n"] += 1
		if not last.has(row):
			last[row] = [u.x[row], u.y[row], null]
			continue
		var was: Array = last[row]
		var step := float(Fixed.distance(u.x[row], u.y[row], was[0], was[1])) / ONE
		m["walked"] += step
		if step > 0.02:
			var h := atan2(float(u.y[row] - was[1]), float(u.x[row] - was[0]))
			if was[2] != null:
				m["turned"] += absf(rad_to_deg(angle_difference(was[2], h)))
			last[row] = [u.x[row], u.y[row], h]
		elif off > 1.0:
			m["stall"] += 1
	if not there:
		m["done"] = -1
	elif m["done"] < 0 and m["tick"] > 5:
		m["done"] = m["tick"]
