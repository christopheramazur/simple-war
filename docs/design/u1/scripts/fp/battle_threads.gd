extends "res://docs/design/u1/scripts/fp/los_scale.gd"
## sw-30u8: wall time of k battles of n squads, stepped turn by turn two ways:
## serially (parallel_battles off: BattleSim.execute_turn, one battle after
## another) and on worker threads (parallel_battles on: OverworldSessionClock's
## _start_turn_task, one task per battle, then wait for all). Those are the
## same calls the clock makes in _run_battles, on the game's pipeline
## (BattleSim's default runner), not los_scale's instrumented one. Both modes
## start from the same states, and the final state hashes must match.
##
## --forecasts times the reaction forecasts instead (Reactions.forecast_run on
## a clone, serial, against OverworldSessionClock._start_forecast_task), once
## per battle per turn, with the same comparison of the clones' hashes.
##
## Run: harness/bin/hx godot run docs/design/u1/scripts/fp/battle_threads.gd --timeout 1800 -- \
##   [--squads 160] [--battles 4] [--turns 3] [--reps 3] [--forecasts]
## Reps alternate serial and threaded; the table shows medians. Other agents
## may run Godot at the same time, so expect noise of about 10%.


func _initialize() -> void:
	Fixed.warm()
	loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var args := OS.get_cmdline_user_args()
	var n := 160
	var k := 4
	var turns := 3
	var reps := 3
	var forecasts := false
	var i := 0
	while i < args.size():
		match args[i]:
			"--squads":
				n = int(args[i + 1])
				i += 1
			"--battles":
				k = int(args[i + 1])
				i += 1
			"--turns":
				turns = int(args[i + 1])
				i += 1
			"--reps":
				reps = int(args[i + 1])
				i += 1
			"--forecasts":
				forecasts = true
		i += 1
	var probe := _state(n, false)
	var tpt: int = probe.rules.ticks_per_turn
	var what := "forecasts" if forecasts else "turns"
	print("%s: %d squads, %d battles, %d turns of %d ticks, %d reps, %d logical processors" % [what, n, k, turns, tpt, reps, OS.get_processor_count()])
	var serial_runs := []
	var threaded_runs := []
	for rep in reps:
		var s := _run_mode(n, k, turns, false, forecasts)
		var t := _run_mode(n, k, turns, true, forecasts)
		if s["hashes"] != t["hashes"]:
			push_error("threaded hashes differ from serial on rep %d" % rep)
		serial_runs.append(s)
		threaded_runs.append(t)
	var ms := _median(serial_runs)
	var mt := _median(threaded_runs)
	var per_turn_s := float(ms["wall"]) / 1000.0 / turns
	var per_turn_t := float(mt["wall"]) / 1000.0 / turns
	print("mode          wall ms/turn-all  ms/battle-turn   wall ms (median of %d)" % reps)
	print("serial        %15.1f  %15.1f  %12.1f" % [per_turn_s, per_turn_s / k, float(ms["wall"]) / 1000.0])
	print("threaded      %15.1f  %15.1f  %12.1f" % [per_turn_t, per_turn_t / k, float(mt["wall"]) / 1000.0])
	print("speedup %.2fx (serial / threaded)" % (float(ms["wall"]) / float(mt["wall"])))
	print("final hashes match serial: %s" % str(ms["hashes"] == mt["hashes"]))
	quit(0)


## k fresh battles of n squads, `turns` turns each: serially, or one worker task
## per battle per turn. With `forecast`, each turn is a reaction forecast (on a
## clone) instead of an Execute; the hashes are then the clones'.
func _run_mode(n: int, k: int, turns: int, threaded: bool, forecast: bool) -> Dictionary:
	var states: Array[BattleState] = []
	for b in k:
		states.append(_state(n, false))
	var sim := BattleSim.new()
	var hashes := []
	var t0 := Time.get_ticks_usec()
	for turn in turns:
		if threaded:
			var jobs := []
			for st in states:
				if forecast:
					jobs.append(OverworldSessionClock._start_forecast_task(st))
				else:
					jobs.append(OverworldSessionClock._start_turn_task(st))
			for job in jobs:
				WorkerThreadPool.wait_for_task_completion(job["task"] if forecast else job)
			if forecast:
				hashes = jobs.map(func(j): return j["run"]["state"].state_hash())
		elif forecast:
			hashes = states.map(func(st): return Reactions.forecast_run(st, sim)["state"].state_hash())
		else:
			for st in states:
				sim.execute_turn(st)
	var wall := Time.get_ticks_usec() - t0
	if not forecast:
		for st in states:
			hashes.append(st.state_hash())
	return {"wall": wall, "hashes": hashes}


func _median(runs: Array) -> Dictionary:
	var sorted := runs.duplicate()
	sorted.sort_custom(func(a, b): return a["wall"] < b["wall"])
	return sorted[sorted.size() / 2]
