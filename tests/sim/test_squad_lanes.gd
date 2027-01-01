extends GutTest
## Lanes inside a squad (GDD 02 §2.16, sw-ln92.8): how a squad arranges itself so
## its units don't block each other, and who is left alone. Fair sides:
## test_fair_sides.gd.

const ONE := Fixed.ONE
const SCENARIO := "res://data/sim/workshop/mf1_squad_lanes.json"
const ARENA := "res://data/sim/workshop/mf1_arena_squad_lanes.json"
const ON := {"aim_model": "persistent", "friendly_fire": true, "lane_discipline": true, "squad_lanes": true}


func _rules(fire: Dictionary = {}) -> BattleRules:
	var defs := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).defs.duplicate(true)
	for d: Dictionary in defs:
		if d.get("id") == "standard":
			(d["values"]["fire"] as Dictionary).merge(ON, true)
			(d["values"]["fire"] as Dictionary).merge(fire, true)
			(d["values"]["movement"] as Dictionary)["model"] = "momentum"
	var r := BattleRules.compile(TemplateTable.build(defs), "duel_crossroads")
	assert_eq(r.errors, PackedStringArray())
	return r


## A squad of side 1 in file facing one of side 2, `gap` metres away.
func _pair(r: BattleRules, gap: int = 30) -> BattleState:
	var s := BattleState.new(1, r, 1)
	var y := r.height * ONE / 2
	r.sq_shape[r.squad_index("rifle_squad")] = Formation.COLUMN
	BattleSetup.spawn_squad(s, 1, r.squad_index("rifle_squad"), 100 * ONE, y, 0)
	BattleSetup.spawn_squad(s, 2, r.squad_index("rifle_squad"), (100 + gap) * ONE, y, Fixed.ANGLE_HALF)
	Centroids.update(s)
	return s


func test_every_arrangement_gives_each_slot_its_own_place() -> void:
	var r := _rules()
	for shape in 3:
		for slots: int in [2, 5, 10, 50]:
			for code: int in [0, 2, 3, SquadLanes.RANKED + 1, SquadLanes.RANKED + 2, SquadLanes.RANKED + 3]:
				var at := SquadLanes.places(r, shape, slots, 2 * ONE, code)
				var seen := {}
				for k in range(0, at.size(), 2):
					seen[Vector2i(at[k], at[k + 1])] = true
				assert_eq(seen.size(), slots, "shape %d, %d units, arrangement %d" % [shape, slots, code])


func test_places_are_the_drawn_ones_without_the_switch() -> void:
	var r := _rules({"squad_lanes": false})
	assert_null(r.squad_lanes)
	var at := SquadLanes.places(r, 0, 10, 2 * ONE, 0)
	for slot in 10:
		assert_eq(at[2 * slot], -Formation.local_x(0, slot, 10, 2 * ONE))
		assert_eq(at[2 * slot + 1], Formation.local_y(0, slot, 10, 2 * ONE))


func test_who_stands_behind_a_mate_has_no_lane() -> void:
	var s := _pair(_rules())
	var rows := Centroids.units_of(s, 0).slice(0, 3)
	var y := 50 * ONE
	# The target is to the east: the second stands behind the first, the third
	# beside them.
	assert_eq(SquadLanes.clear_from(s, rows, PackedInt64Array([100 * ONE, 98 * ONE, 98 * ONE]),
		PackedInt64Array([y, y, y + 3 * ONE]), 140 * ONE, y), PackedInt64Array([1, 0, 1]))


## Told to hold, a squad keeps its places; otherwise the same squad does not.
func test_an_ordered_hold_is_left_as_drawn() -> void:
	var arranged := []
	for held: int in [0, 1]:
		var s := _pair(_rules())
		var sid := s.squads.id_at(0)
		s.squads.set_value(sid, &"order", BattleSquads.Order.HOLD)
		s.squads.set_value(sid, &"held", held)
		var sim := BattleSim.new()
		var any := false
		for _t in 4 * s.rules.tps:
			sim.runner.step(s)
			any = any or s.squads.arranged[0] != 0
		arranged.append(any)
	assert_eq(arranged, [true, false])


func _run(path: String, variant: String) -> WorkshopRun:
	var run := WorkshopRun.execute(WorkshopScenario.load_file(path), variant)
	assert_eq(run.errors, PackedStringArray())
	return run


func test_a_squad_of_one_plays_as_before() -> void:
	var on := _run(ARENA, WorkshopScenario.BASE)
	var off := _run(ARENA, "fixed")
	assert_gt(on.state.tick, 0)
	for c: StringName in [&"x", &"y", &"hp", &"facing"]:
		assert_eq(on.state.units.get(c), off.state.units.get(c), "creatures are squads of one: %s" % c)


## Done when (prompt 9): more units have a clear lane than in fixed places, and
## the first volley comes no later. At 10 ticks a second too.
func test_more_lanes_and_no_later_first_shot() -> void:
	var fixed := _values("fixed")
	for variant: String in [WorkshopScenario.BASE, "ten_ticks"]:
		var on := _values(variant)
		for n: String in ["block", "file", "mixed", "fifty"]:
			var of := "%s, %s: " % [variant, n]
			assert_gt(on[n + "_lanes_clear"], 1.1 * fixed[n + "_lanes_clear"], of + "lanes")
			assert_gt(on[n + "_shots"], 1.2 * fixed[n + "_shots"], of + "shots")
			assert_lt(on[n + "_first_shot"], fixed[n + "_first_shot"] + 0.3, of + "first shot")


func _values(variant: String) -> Dictionary:
	var run := _run(SCENARIO, variant)
	var out := {}
	for p: Dictionary in run.scenario.probes:
		var m := WorkshopProbes.measure(run, p)
		assert_eq(m["error"], "")
		out[p["id"]] = float(str(WorkshopProbes.to_json(p["kind"], m["value"])))
	return out


## A battle saved in the middle of it goes on as it would have.
func test_an_arranged_squad_is_saved() -> void:
	var r := _rules()
	var s := _pair(r)
	var sim := BattleSim.new()
	while s.squads.arranged[0] == 0 and s.tick < 10 * r.tps:
		sim.runner.step(s)
	assert_ne(s.squads.arranged[0], 0, "it arranged itself")
	var twin := BattleState.new(1, r, 1)
	twin.restore(s.snapshot())
	assert_eq(twin.state_hash(), s.state_hash())
	var other := BattleSim.new()
	for _t in 5 * r.tps:
		sim.runner.step(s)
		other.runner.step(twin)
	assert_eq(twin.state_hash(), s.state_hash())
