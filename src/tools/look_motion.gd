extends SceneTree
## Movement scenarios at a glance (sw-ln92.3): one row of movement numbers per
## variant, and on request a picture of the ground every few seconds.
##   hx godot run res://src/tools/look_motion.gd -- --scenario mf1_walk_door
##       [--variant n50,n20] [--every 5] [--from 0] [--squad walkers] [--out FILE]
## Picture: digits and letters are units (their row's last digit), @ the
## anchor, # impassable, 1 m a column and a row.

const COLUMNS: Array[String] = ["arrival", "incoherent", "stuck", "overlap", "overspeed", "blocked", "stretch", "path_ratio"]


var _out: FileAccess


func _say(line: String) -> void:
	print(line)
	if _out != null:
		_out.store_line(line)


func _initialize() -> void:
	var args := CliArgs.read()
	if args.has("out"):
		_out = FileAccess.open(args["out"], FileAccess.WRITE)
	var key: String = args.get("squad", "walkers")
	_say("%-34s %s" % ["scenario/variant", " ".join(COLUMNS.map(func(c: String) -> String: return "%10s" % c))])
	for id: String in str(args.get("scenario", "")).split(","):
		var sc := WorkshopScenario.find(id)
		for e in sc.errors:
			printerr(e)
		if not sc.is_valid():
			continue
		var names: Array = str(args["variant"]).split(",") if args.has("variant") else ["base"] + sc.variants.keys()
		for name: String in names:
			var run := WorkshopRun.execute(sc, name)
			for e in run.errors:
				printerr(e)
			if not run.is_ok():
				continue
			if run.motion == null:
				printerr("%s has no movement probe, so nothing was measured" % id)
				continue
			var frames := PackedInt64Array()
			for f in range(1, (run.motion.samples[key] as PackedInt64Array).size() / WorkshopMotion.STRIDE):
				frames.append(f)
			var row := "%-34s" % ("%s/%s" % [id, name])
			for c in COLUMNS:
				var v: Variant = run.motion.value(run, frames, c, key)
				row += " %10s" % ("-" if v == null else str(float(v) / 1000))
			_say(row)
			if args.has("every"):
				_pictures(run, key, float(args["every"]), float(args.get("from", 0)))
	quit(0)


func _pictures(run: WorkshopRun, key: String, every: float, from: float) -> void:
	var r := run.rules
	var step := maxi(int(every * r.tps), 1)
	var s: PackedInt64Array = run.motion.samples[key]
	for f in range(int(from * r.tps), run.recorder.frames.size(), step):
		var ax := s[f * WorkshopMotion.STRIDE + WorkshopMotion.AX]
		var ay := s[f * WorkshopMotion.STRIDE + WorkshopMotion.AY]
		var cx := Fixed.to_int_floor(ax)
		var cy := Fixed.to_int_floor(ay)
		var at := {}
		var sid: int = run.sids[key]
		var frame := run.recorder.frames[f]
		var i := 0
		for o in range(0, frame.size(), ReplayRecorder.STRIDE):
			if frame[o + ReplayRecorder.F_SQUAD] == sid and frame[o + ReplayRecorder.F_HP] > 0:
				at[Vector2i(Fixed.to_int_floor(frame[o + ReplayRecorder.F_X]), Fixed.to_int_floor(frame[o + ReplayRecorder.F_Y]))] = str(i % 10)
				i += 1
		at[Vector2i(cx, cy)] = "@"
		_say("t=%.1f s anchor (%.1f, %.1f)" % [float(f) / r.tps, float(ax) / Fixed.ONE, float(ay) / Fixed.ONE])
		for y in range(cy - 18, cy + 19):
			var line := ""
			for x in range(cx - 42, cx + 25):
				if x < 0 or y < 0 or x >= r.width or y >= r.height:
					line += " "
				else:
					line += at.get(Vector2i(x, y), "#" if r.rt_cost[r.sq_route_class[run.state.squads.tmpl[run.state.squads.row_of(sid)]]][r.terrain[y * r.width + x]] == 0 else ".")
			_say(line)

