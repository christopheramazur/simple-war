extends GutTest
## Weapon geometry (Muzzle, sw-ln92.15): where shots leave, what a weapon can
## bear on, which way a unit turns for it, and that the battle's own flights
## start there and are drawn as recorded.

const ONE := Fixed.ONE
const PATH := "res://data/sim/workshop/mf1_firing_arcs.json"


## The arcs scenario's base with `tune` on top, placed or played.
func _run(tune: Dictionary = {}, play: bool = false) -> WorkshopRun:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	d["variants"] = {}
	d["probes"] = []
	if not tune.is_empty():
		d["tune"] = tune
	var run := WorkshopRun.execute(WorkshopScenario.from_dict(d), WorkshopScenario.BASE, play, false, null, true)
	assert_true(run.is_ok(), "\n".join(run.errors))
	return run


## Rows of the machine gunners.
func _gunners(st: BattleState) -> Array:
	return range(st.units.count()).filter(func(i: int) -> bool:
		return st.rules.unit_ids[st.units.tmpl[i]] == "gunner")


func test_a_shot_leaves_from_the_muzzle_in_the_direction_it_is_aimed() -> void:
	var st := _run({"lmg": {"muzzle": {"forward_m": 2, "side_m": 1}}}).state
	var g: int = _gunners(st)[0]
	var w := st.units.weapon[g]
	var x := st.units.x[g]
	var y := st.units.y[g]
	var east := Muzzle.point(st, g, w, x + 30 * ONE, y)
	assert_almost_eq(float(east[0] - x) / ONE, 2.0, 0.01, "forward, toward what it aims at")
	assert_almost_eq(float(east[1] - y) / ONE, 1.0, 0.01, "side is to its right (y grows down)")
	var south := Muzzle.point(st, g, w, x, y + 30 * ONE)
	assert_almost_eq(float(south[0] - x) / ONE, -1.0, 0.01)
	assert_almost_eq(float(south[1] - y) / ONE, 2.0, 0.01)
	var near := Muzzle.point(st, g, w, x + ONE, y)
	assert_almost_eq(float(near[0] - x) / ONE, 0.5, 0.01, "never past half the way to its target")


func test_the_mount_turns_with_the_body_and_limits_the_arc() -> void:
	var st := _run({"gunner": {"mount": {"forward_m": 1, "side_m": 0, "facing_deg": 90, "arc_deg": 90}}}).state
	var g: int = _gunners(st)[0]
	st.units.set_value(st.units.id_at(g), &"facing", 0)
	var m := Muzzle.mount(st, g)
	assert_almost_eq(float(m[0] - st.units.x[g]) / ONE, 1.0, 0.01)
	assert_almost_eq(Muzzle.rest(st, g) / float(Fixed.ANGLE_FULL), 0.25, 0.001, "a side mount looks right")
	var w := st.units.weapon[g]
	assert_true(Muzzle.bears(st, g, w, m[0], m[1] + 20 * ONE))
	assert_false(Muzzle.bears(st, g, w, m[0] + 20 * ONE, m[1]), "ahead is outside its 90 degrees")


func test_all_round_weapons_bear_on_everything() -> void:
	var st := _run().state
	assert_false(st.rules.has_arcs, "the shipped weapons swing all round")
	var g: int = _gunners(st)[0]
	assert_true(Muzzle.bears(st, g, st.units.weapon[g], 0, 0))


## The frame a variant's machine guns first fire on, -1 for never.
func _first_shot(variant: String) -> int:
	var run := WorkshopRun.execute(WorkshopScenario.load_file(PATH), variant, true, false, null, true)
	assert_true(run.is_ok(), "\n".join(run.errors))
	var guns := _gunners(run.state).map(func(i: int) -> int: return run.state.units.id_at(i))
	var at := []
	for f: Array in run.playback(Perspective.omniscient())["flights"]:
		if f[2] in guns:
			at.append(f[0])
	return at.min() if not at.is_empty() else -1


func test_a_narrow_gun_turns_first_unless_its_place_already_looks_there() -> void:
	var free := _first_shot(WorkshopScenario.BASE)
	var narrow := _first_shot("narrow_arc")
	var rear := _first_shot("rear_guard")
	assert_gt(free, 0, "the shipped gun fires")
	assert_gt(narrow, free, "a narrow gun turns its body first")
	assert_gt(rear, 0)
	assert_lt(rear, narrow, "a place that looks at the enemy need not")


func test_flights_are_drawn_from_where_the_sim_launched_them_to_where_they_ended() -> void:
	var rec := _run({}, true).playback(Perspective.omniscient())
	var flights: Array = rec["flights"]
	assert_false(flights.is_empty())
	var hurt := {}
	for h: Array in rec["hits"]:
		hurt["%d|%d" % [h[0], h[1]]] = true
	var fx := BattleFx.from_playback(rec)
	assert_eq(fx.shots.size(), flights.size())
	for i in flights.size():
		var f: Array = flights[i]
		if f[5] >= 0:
			assert_true(hurt.has("%d|%d" % [f[1], f[5]]), "a flight that ends on a unit hurts it on that frame")
		assert_eq([fx.shots[i]["from"], fx.shots[i]["to"]], [f[3], f[4]])
