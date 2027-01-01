extends SceneTree
## Persistent aim at a glance (sw-ln92.6): every shot of each squad's first
## unit, in milliradians off true, with where the unit believed true was.
##   hx godot run res://src/tools/look_aim.gd -- --scenario mf1_aim_characters
##       [--variant base] [--squad line,snap] [--shots 30]
## Then per squad: the share of shots within half a metre, the middle of the
## group and its spread (one sigma), the time in each phase, and its pools.


func _initialize() -> void:
	var args := CliArgs.read()
	var sc := WorkshopScenario.find(str(args.get("scenario", "mf1_aim_characters")))
	var run := WorkshopRun.execute(sc, str(args.get("variant", WorkshopScenario.BASE)), true, true)
	for e in run.errors:
		printerr(e)
	var only := PackedStringArray() if not args.has("squad") else str(args["squad"]).split(",")
	for key: String in run.sids:
		if only.is_empty() or key in only:
			_report(run, key, int(args.get("shots", 30)))
	quit(0 if run.is_ok() else 1)


func _report(run: WorkshopRun, key: String, most: int) -> void:
	var fired := []
	var near := 0
	var phases := {}
	for frame: Dictionary in run.debug_frames.values():
		for u: Dictionary in frame["units"]:
			if u["squad"] != run.sids[key] or not u.has("aims"):
				continue
			phases[u["aims"]["phase"]] = int(phases.get(u["aims"]["phase"], 0)) + 1
			var t: PackedFloat32Array = u["aim_log"]
			var i := t.size() - BattleLayers.LOG_STRIDE
			if not is_nan(t[i + 3]) and int(t[i]) == frame["tick"]:
				fired.append([t[i + 3], t[i + 2]])
				if absf(t[i + 3]) / 1000.0 * (u["aims"]["true"] as Vector2).distance_to(u["muzzle"]) <= 0.5:
					near += 1
			break
	if fired.is_empty():
		return
	var pools := PackedStringArray()
	for frame: Dictionary in run.debug_frames.values():
		if int(frame["tick"]) % (5 * run.rules.tps) != 0:
			continue
		for q: Dictionary in frame["squads"]:
			if q["id"] == run.sids[key]:
				var p: Dictionary = q["pools"]
				pools.append("%d/%d/%d/%d" % [p["stamina"][0], p["instinct"][0], p["morale"][0], p["prowess"][0]])
	var mid := 0.0
	for s: Array in fired:
		mid += s[0] / fired.size()
	var spread := 0.0
	for s: Array in fired:
		spread += (s[0] - mid) ** 2 / fired.size()
	print("%s: %d shots, %d%% within 0.5 m, middle %.1f, spread %.1f mrad, %s" % [key, fired.size(), near * 100 / fired.size(), mid, sqrt(spread), phases])
	print("  Stamina/Instinct/Morale/Prowess every 5 s: ", " ".join(pools))
	print("  ", " ".join(fired.slice(0, most).map(func(s: Array) -> String: return "%.0f(%.0f)" % s)))
