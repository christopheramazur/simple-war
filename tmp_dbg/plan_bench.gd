extends SceneTree
## Times TargetPolicy.begin_volley (the area plan) alone on the mortar opening.
const N := 2000

func _initialize() -> void:
	for rep in 2:
		var sc := WorkshopScenario.find("fire_range_mortar_rifle")
		var run := WorkshopRun.execute(sc, "focus", false)
		var s := run.state
		CombatSystem.new().run(s)
		for col in [&"reload", &"cooldown"]:
			var c: PackedInt64Array = s.units.take_column(col)
			c.fill(0)
			s.units.put_column(col, c)
		for row in s.squads.count():
			var trow := s.squads.row_of(s.squads.engaged[row])
			if trow < 0:
				continue
			var targets := Centroids.units_of(s, trow)
			var t0 := Time.get_ticks_usec()
			for i in N:
				TargetPolicy.begin_volley(s, row, targets)
			var dt := Time.get_ticks_usec() - t0
			var mine := Centroids.units_of(s, row)
			print("row %d policy %d shooters-units %d targets %d: %.1f usec per begin_volley" % [row, TargetPolicy.squad_policy(s, row), mine.size(), targets.size(), float(dt) / N])
	quit(0)
