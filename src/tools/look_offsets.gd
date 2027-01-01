extends SceneTree
## Simple aim, shot by shot (sw-ln92.25): for each scenario, [shots, hits] of its
## first squad, by who was walking when the shot left (shooter-target).
##   hx godot run res://src/tools/look_offsets.gd -- --scenarios a,b --variants base,no_radar

## Where a flight_trace row says how the flight ended.
const HOW: int = 12
const ALL := "mf1_aim_simple_1_all_magic,mf1_aim_simple_2_recoil,mf1_aim_simple_3_movement,mf1_aim_simple_4_both"


func _initialize() -> void:
	var a := CliArgs.read()
	var ok := true
	for id in str(a.get("scenarios", ALL)).split(","):
		for variant in str(a.get("variants", WorkshopScenario.BASE)).split(","):
			var sc := WorkshopScenario.find(id)
			if variant != WorkshopScenario.BASE and not sc.variants.has(variant):
				continue
			var run := WorkshopRun.execute(sc, variant, true, true)
			for e in run.errors:
				print("%s %s: %s" % [id, variant, e])
				ok = false
			if run.errors.is_empty():
				print("%s %s: %s" % [id, variant, JSON.stringify(summary(run))])
	quit(0 if ok else 1)


static func summary(run: WorkshopRun) -> Dictionary:
	var out := {"all": [0, 0]}
	var key: String = run.scenario.squads[0]["key"]
	var foe: String = run.scenario.squads[1]["key"]
	var me: int = run.unit_key.find_key(key)
	var it: int = run.unit_key.find_key(foe)
	var frame_of := {}
	for f in run.frame_abs.size():
		frame_of[run.frame_abs[f]] = f
	var t := run.state.flight_trace
	for i in range(0, t.size(), BattleState.FLIGHT_STRIDE):
		if t[i + 2] != me or t[i + HOW] == BattleState.END_ALOFT:
			continue
		var kind := "%s-%s" % [_walks(run, frame_of, t[i], me), _walks(run, frame_of, t[i], it)]
		for k: String in ["all", kind]:
			var v: Array = out.get_or_add(k, [0, 0])
			v[0] += 1
			v[1] += 1 if t[i + HOW] == BattleState.END_HIT else 0
	return out


static func _walks(run: WorkshopRun, frame_of: Dictionary, tick: int, uid: int) -> String:
	var f: int = frame_of.get(tick, 0)
	var now := WorkshopProbes._unit_at(run.recorder.frames[f], uid)
	var was := WorkshopProbes._unit_at(run.recorder.frames[maxi(f - 1, 0)], uid)
	return "moving" if now != was else "still"
