extends SceneTree
## Times the plan's inner primitives on the mortar opening (row 0 shooters, all targets).
const N := 2000

func _initialize() -> void:
	var sc := WorkshopScenario.find("fire_range_mortar_rifle")
	var run := WorkshopRun.execute(sc, "focus", false)
	var s := run.state
	CombatSystem.new().run(s)
	for col in [&"reload", &"cooldown"]:
		var c: PackedInt64Array = s.units.take_column(col)
		c.fill(0)
		s.units.put_column(col, c)
	var row := 0
	var trow := s.squads.row_of(s.squads.engaged[row])
	var targets := Centroids.units_of(s, trow)
	var urow: int = Centroids.units_of(s, row)[0]
	var w: int = s.units.weapon[urow]
	var m := CombatSystem.fire_mode(s, urow, CombatSystem.fires_moving(s, urow))
	var radius: int = s.rules.md_aoe[m]
	var dmg := TargetPolicy.hit_damage(s, urow, m)
	var dtype: int = s.rules.wp_type[w]
	var u := s.units
	var reach := TargetPolicy._reach(s, null, targets, radius)
	var ex := {}
	var planned := {}
	for rep in 2:
		var t0 := Time.get_ticks_usec()
		for i in N:
			for v in targets:
				var d := Fixed.distance(u.x[urow], u.y[urow], u.x[v], u.y[v])
				TargetPolicy._in_range(s.rules, w, d, u.x[urow], u.y[urow], u.x[v], u.y[v])
		var t1 := Time.get_ticks_usec()
		for i in N:
			for v in targets:
				CombatSystem.shot_gate(s, urow, v, w, m, 0)
		var t2 := Time.get_ticks_usec()
		for i in N:
			for v in targets:
				TargetPolicy._area_score(s, reach[v], dmg, dtype, planned, ex)
		var t3 := Time.get_ticks_usec()
		for i in N:
			TargetPolicy._best_area(s, urow, targets, w, m, dmg, planned, reach, ex)
		var t4 := Time.get_ticks_usec()
		print("per call (8 targets): range %.1f us, shot_gate %.1f us, area_score %.1f us, best_area %.1f us" % [float(t1-t0)/N, float(t2-t1)/N, float(t3-t2)/N, float(t4-t3)/N])
	quit(0)
