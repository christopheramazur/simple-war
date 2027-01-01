extends SceneTree
## Where the time goes when a squad is picked up, carried and put down in the
## behaviour workshop (sw-ln92.26). It opens the workshop's own screen and
## times the same calls a drop makes, one by one.
##
##   hx godot run res://src/tools/profile_workshop_edit.gd -- --scenario=mf1_body_swarm

const MOVES := 20


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var id := "mf1_body_swarm"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			id = arg.substr(11)
	var w: BehaviourWorkshop = BehaviourWorkshop.new()
	w.scenario_path = id
	root.add_child(w)
	await process_frame
	await process_frame
	if w.run == null:
		print("no run: ", w.error)
		quit(1)
		return
	print("%s: %d squads, %d units, %d frames" % [id, w.run.sids.size(), w.run.state.units.count(), w.frame_count()])
	var sid: int = w.run.sids.values()[0]
	_time("pick up: switch to editing (show frame 0)", func() -> void: w.set_editing(true))
	_time("carry: one mouse move, where the squad lands (first)", func() -> void: w._landing_units(sid, Vector2(1, 0)))
	_time("carry: one mouse move, where the squad lands (mean of %d)" % MOVES, func() -> void:
		for i in MOVES:
			w._landing_units(sid, Vector2(1 + i * 0.1, 0)), MOVES)
	# The scripts' share of a redraw: headless, nothing reaches the graphics card.
	for all_on: bool in [false, true]:
		if all_on:
			for layer in DebugOverlay.LAYERS:
				w.overlay.set_layer(layer, true)
		await process_frame
		var t0 := Time.get_ticks_usec()
		for i in MOVES:
			w._show()
			await process_frame
		print("%9.1f ms  carry: one redraw, %s (mean of %d)" % [(Time.get_ticks_usec() - t0) / 1000.0 / MOVES, "every layer on" if all_on else "the usual layers", MOVES])
	var at := w._spot(sid)
	var spots := {w._key_of(sid): [at[0] + 1.0, at[1], at[2]]}
	_time("drop: check the edit (build the battle, not run)", func() -> void: w.draft.place_all(spots))
	_time("drop: make the edited scenario", func() -> void: w.draft.scenario())
	var sc := w.draft.scenario()
	var name := w.draft.variant_name()
	var bare := _time("   of which the battle alone (sim, no recording)", func() -> void: WorkshopRun.execute(sc, name, true))
	var rec := _time("   with playback recorded", func() -> void: WorkshopRun.execute(sc, name, true, false, null, true))
	var box: Array[WorkshopRun] = []
	var all := _time("drop: run the whole battle as the workshop does", func() -> void: box.append(WorkshopRun.execute(sc, name, true, true)))
	print("   = sim %d ms + playback %d ms + debug layers %d ms" % [bare, rec - bare, all - rec])
	var run: WorkshopRun = box[0]
	_time("drop: build the playback record", func() -> void: run.playback(w.seen_by))
	_time("drop: list the tunable numbers", func() -> void: WorkshopTuning.groups(sc, name))
	var groups := WorkshopTuning.groups(sc, name)
	_time("drop: fill the Tune tab", func() -> void: w._tune.show_groups(groups, name, true, false))
	w.run = run
	_time("drop: measure the probes", func() -> void: w._fill_probes())
	_time("drop: show it", func() -> void: w._shown_frame = -1; w._show())
	_time("TOTAL of a drop, as the screen does it", func() -> void: w._edited(w.draft.place_all(spots)))
	quit()


func _time(what: String, fn: Callable, over: int = 1) -> int:
	var t0 := Time.get_ticks_usec()
	fn.call()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / over
	print("%9.1f ms  %s" % [ms, what])
	return int(ms)
