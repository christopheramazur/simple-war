extends GutTest
## Simple aim (GDD 02 §2.16 Simple aim, AimOffsets; sw-ln92.25): every shot down
## the true line hits, each offset makes misses, and each can be turned off.

const DIR := "res://data/sim/workshop/mf1_aim_simple_%s.json"
const Look := preload("res://src/tools/look_offsets.gd")
const KINDS: Array[String] = ["still-still", "still-moving", "moving-still", "moving-moving"]


func _run(name: String, variant: String = WorkshopScenario.BASE, tune: Dictionary = {}) -> WorkshopRun:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR % name))
	for k: String in tune:
		(d["tune"].get_or_add(k, {}) as Dictionary).merge(tune[k], true)
	var run := WorkshopRun.execute(WorkshopScenario.from_dict(d), variant, true, true)
	assert_eq(run.errors, PackedStringArray())
	return run


func test_with_every_offset_off_every_shot_hits() -> void:
	for at: Array in [["1_all_magic", "base"], ["1_all_magic", "ten_ticks"], ["4_both", "debug_zero"]]:
		var got := Look.summary(_run(at[0], at[1]))
		for kind in KINDS:
			assert_gt(int(got[kind][0]), 10, "%s %s: %s is tried" % [at[0], at[1], kind])
			assert_eq(got[kind][0], got[kind][1], "%s %s: %s" % [at[0], at[1], kind])


func test_each_pattern_makes_some_shots_miss_even_standing() -> void:
	for name: String in ["2_recoil", "3_movement", "4_both"]:
		var v: Array = Look.summary(_run(name))["still-still"]
		assert_between(float(v[1]) / v[0], 0.3, 0.8, name)
	var v: Array = Look.summary(_run("3_movement", "moving_only"))["still-still"]
	assert_eq(v[0], v[1], "a pattern of the walk alone leaves a standing shooter steady")


## The recoil pattern and what recoil costs in Stamina are two numbers.
func test_recoil_s_pattern_is_apart_from_its_stamina() -> void:
	# The lowest it gets: between turns it comes back.
	var left := func(run: WorkshopRun) -> float:
		var least := INF
		for frame: Dictionary in run.debug_frames.values():
			least = minf(least, float(frame["squads"][0]["pools"]["stamina"][0]))
		return least
	var calm := _run("1_all_magic")
	var kicked := _run("2_recoil")
	assert_eq(calm.state.shot_trace.size(), kicked.state.shot_trace.size())
	assert_eq(left.call(calm), left.call(kicked), "the pattern costs no Stamina")
	var free := _run("2_recoil", "base", {"magic_laser_rifle": {"handling": {"stamina_per_shot": 0}}})
	assert_eq(Look.summary(free), Look.summary(kicked), "and Stamina does not move the pattern")
	assert_gt(left.call(free), left.call(kicked))


## The error the aim_error layer draws at each shot, in mrad.
func test_the_error_shown_is_the_offsets() -> void:
	for at: Array in [["1_all_magic", 0.0, 0.0], ["4_both", 8.0, 14.1]]:
		var most := 0.0
		for frame: Dictionary in _run(at[0]).debug_frames.values():
			for u: Dictionary in frame["units"]:
				var t: PackedFloat32Array = u.get("aim_log", PackedFloat32Array())
				if not t.is_empty() and not is_nan(t[t.size() - BattleLayers.LOG_STRIDE + 3]):
					most = maxf(most, absf(t[t.size() - BattleLayers.LOG_STRIDE + 3]))
		assert_between(most, float(at[1]), float(at[2]), at[0])
