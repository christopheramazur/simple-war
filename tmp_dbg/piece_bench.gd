extends SceneTree
## Splits the area plan cost: _reach build (no volley), and cold preview per target.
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
	var m := CombatSystem.fire_mode(s, urow, CombatSystem.fires_moving(s, urow))
	var radius: int = s.rules.md_aoe[m]
	for rep in 2:
		var t0 := Time.get_ticks_usec()
		for i in N:
			TargetPolicy._reach(s, null, targets, radius)
		var t1 := Time.get_ticks_usec()
		for i in N:
			for v in targets:
				DamagePipeline.preview(s, v, 100 * Fixed.ONE, 0)
		var t2 := Time.get_ticks_usec()
		for i in N:
			TargetPolicy.begin_volley(s, row, targets)
		var t3 := Time.get_ticks_usec()
		print("radius %d targets %d: reach %.1f us, preview x%d %.1f us, begin_volley %.1f us" % [radius, targets.size(), float(t1-t0)/N, targets.size(), float(t2-t1)/N, float(t3-t2)/N])
	quit(0)
