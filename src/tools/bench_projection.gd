extends SceneTree
## Bench (sw-45su.4, .5): what showing a battle turn costs on the 200 x 100
## comb fixture (24 squads a side, test_battle_cursor): recording the turn,
## building its playback for one player, one live observation, and during
## playback the moment shown, frame by frame (the cursor's step plus the
## projection). Medians of `rounds`. Run with
## `hx godot run res://src/tools/bench_projection.gd -- [rounds]`.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var rounds := int(args[0]) if args.size() > 0 else 5
	var maker: Object = load("res://tests/sim/test_battle_cursor.gd").new()
	var record := []
	var build := []
	var live := []
	var step := []
	var worst := 0.0
	for i in rounds:
		var made: Array = maker.call("_battle", 200, 100, 24, true)
		var st: BattleState = made[0]
		(made[1] as BattleRules).routes.warm(made[1])
		var t := Time.get_ticks_usec()
		var rec := OverworldSession.record_turn(BattleSim.new(), st)
		record.append(_ms(t))
		t = Time.get_ticks_usec()
		var entry := BattleProjection.entry(rec, 1)
		build.append(_ms(t))
		t = Time.get_ticks_usec()
		BattleProjection.observe(st, 1)
		live.append(_ms(t))
		var c := BattleCursor.new(rec["start"], rec["rules"])
		for f in (entry["frames"] as Array).size():
			t = Time.get_ticks_usec()
			BattleProjection.observe(c.seek_unresolved(f), 1, PackedInt64Array(), false)
			step.append(_ms(t))
			worst = maxf(worst, step.back())
	print("record_turn %.1f ms, playback build %.1f ms, live observe %.2f ms, moment %.2f ms (worst %.1f)"
		% [_median(record), _median(build), _median(live), _median(step), worst])
	maker.free()
	quit()


func _ms(since: int) -> float:
	return (Time.get_ticks_usec() - since) / 1000.0


func _median(a: Array) -> float:
	a.sort()
	return a[a.size() / 2]
