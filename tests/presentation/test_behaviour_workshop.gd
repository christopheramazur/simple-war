extends GutTest
## The behaviour workshop F6 scene (sw-tho3.8, U1 B8): WorkshopRun's
## playback and BattleCursor states, the scene's transport, probes and
## squad card, and that it leaves nothing behind.

const SCENE := "res://src/presentation/workshop/behaviour_workshop.tscn"
const SCENARIO := "res://data/sim/workshop/dps_orders.json"


func _run(variant: String = WorkshopScenario.BASE) -> WorkshopRun:
	var sc := WorkshopScenario.load_file(SCENARIO)
	return WorkshopRun.execute(sc, variant, true, true)


## Unit ID -> Vector2i(x, y) fixed, from a ReplayRecorder frame.
static func _rec_positions(f: PackedInt64Array) -> Dictionary:
	var out := {}
	for o in range(0, f.size(), ReplayRecorder.STRIDE):
		out[f[o + ReplayRecorder.F_ID]] = Vector2i(f[o + ReplayRecorder.F_X], f[o + ReplayRecorder.F_Y])
	return out


static func _state_positions(st: BattleState) -> Dictionary:
	var out := {}
	var u := st.units
	for row in u.count():
		out[u.id_at(row)] = Vector2i(u.x[row], u.y[row])
	return out


func test_debug_run_records_playback_and_cursors() -> void:
	var run := _run()
	assert_true(run.is_ok(), "\n".join(run.errors))
	assert_eq(run.record.frames.size(), run.frame_turn.size(), "a playback frame per frame")
	assert_eq(run.cursor_records.size(), run.turns_run, "a cursor record per turn")
	var rec := run.playback(Perspective.omniscient())
	assert_eq((rec["frames"] as Array).size(), run.frame_turn.size())
	assert_gt((rec["volleys"] as Array).size(), 0, "the rifles' shots are there")


func test_a_plain_run_keeps_no_playback() -> void:
	var sc := WorkshopScenario.load_file(SCENARIO)
	var run := WorkshopRun.execute(sc)
	assert_true(run.record.frames.is_empty())
	assert_true(run.playback(Perspective.omniscient()).is_empty())


func test_debug_recording_leaves_the_hash_alone() -> void:
	var sc := WorkshopScenario.load_file(SCENARIO)
	assert_eq(WorkshopRun.execute(sc, "base", true, true).final_hash, WorkshopRun.execute(sc).final_hash)


func test_cursor_state_matches_every_headless_frame() -> void:
	var run := _run("move_then_attack")
	var fresh := _run("move_then_attack")
	var n := run.frame_turn.size()
	for f in [0, 1, 7, 33, run.frame_at(1, -1), run.frame_at(2, 0), run.frame_at(2, 19), n / 2, n - 2, n - 1]:
		var st := run.state_at(f)
		assert_not_null(st, "frame %d: %s" % [f, run.cursor_reason(f)])
		if st == null:
			continue
		assert_eq(_state_positions(st), _rec_positions(fresh.recorder.frames[f]), "frame %d positions" % f)
	# Backwards after forwards: the cursor restores from a keyframe.
	var back := run.state_at(5)
	assert_eq(_state_positions(back), _rec_positions(fresh.recorder.frames[5]), "seeking back")


# --- the scene -------------------------------------------------------------------

func _scene(variant: String = WorkshopScenario.BASE, path: String = SCENARIO) -> BehaviourWorkshop:
	var w: BehaviourWorkshop = (load(SCENE) as PackedScene).instantiate()
	w.scenario_path = path
	w.variant = variant
	add_child_autofree(w)
	return w


func _fire(w: BehaviourWorkshop, action: StringName) -> void:
	(w.keys.actions[action] as GUIDEAction).triggered.emit()


func test_scene_loads_the_scenario_and_its_probes() -> void:
	var w := _scene("hold")
	assert_eq(w.error, "", w.error)
	assert_not_null(w.run)
	assert_eq(w.variant, "hold")
	assert_eq(w.probe_count(), w.run.scenario.probes.size(), "a row per probe")
	assert_eq(w.current_frame(), 0)
	assert_false(w.playing, "opens paused")


func test_seeking_to_a_tick_shows_the_headless_frame() -> void:
	var w := _scene("attack_move")
	var fresh := _run("attack_move")
	for n in [0, 1, 12, 61, w.run.frame_at(1, -1), w.run.frame_at(2, 30), w.frame_count() - 1]:
		w.seek_frame(n)
		assert_eq(w.current_frame(), n)
		var want := {}
		var pos := _rec_positions(fresh.recorder.frames[n])
		for uid: int in pos:
			want[uid] = Vector2(pos[uid]) / float(Fixed.ONE)
		assert_eq(w.shown_positions(), want, "frame %d shows the headless positions" % n)
		assert_eq(w.overlay.frame(), fresh.debug_frames[n], "overlay frame %d" % n)


func test_transport_keys_step_ticks_turns_and_restart() -> void:
	var w := _scene()
	_fire(w, &"workshop_next_tick")
	_fire(w, &"workshop_next_tick")
	assert_eq(w.current_frame(), 2, "period steps a tick on")
	_fire(w, &"workshop_prev_tick")
	assert_eq(w.current_frame(), 1, "comma steps a tick back")
	_fire(w, &"replay_next_turn")
	assert_eq(w.current_turn(), 2, "Right: the next turn")
	assert_eq(w.run.frame_turn[w.current_frame() - 1], 1, "at its first frame")
	_fire(w, &"replay_prev_turn")
	assert_eq(w.current_turn(), 1)
	_fire(w, &"replay_faster")
	assert_eq(w.speed_index, 3)
	_fire(w, &"replay_toggle")
	assert_true(w.playing)
	w._process(0.5)
	assert_gt(w.current_frame(), w.run.frame_at(1, 0), "plays on")
	_fire(w, &"replay_restart")
	assert_eq(w.current_frame(), 0, "Home: the start")
	_fire(w, &"workshop_prev_tick")
	assert_eq(w.current_frame(), 0, "clamped at the start")
	assert_false(w.playing, "stepping pauses")


func test_a_variant_lists_the_bounds_it_has_to_meet() -> void:
	var w := _walk()
	w.load_scenario("res://data/sim/workshop/mf1_walk_open.json", "n5")
	var ids := PackedStringArray()
	for i in w.probe_count():
		ids.append(w.run.scenario.probes[w._probe_index[i]]["id"])
	assert_true(ids.has("arrival_n5"), str(ids))
	assert_false(ids.has("arrival_n1"), "another size's bound is not this one's")


func test_probe_click_seeks_and_inspects_its_squad() -> void:
	var w := _scene("hold")
	var sc := w.run.scenario
	var row := 0
	var want := w.run.frames_over(sc.probes[row]["over"])[0]
	w.pick_probe(row)
	assert_eq(w.current_frame(), want, "seeks to the probe's first tick")
	assert_eq(w.inspected, int(w.run.sids[sc.probes[row]["squad"]]), "inspects the probe's squad")
	w.seek_frame(40)
	assert_true(w._card.visible and not w._card_note.visible, "a SquadCard shows (not a notice)")


func test_card_reads_the_cursor_state_at_the_frame() -> void:
	var w := _scene()
	w.inspect(int(w.run.sids["rifles"]))
	w.seek_frame(25)
	var st := w.run.state_at(25)
	assert_not_null(st)
	assert_eq(st.tick, w.run.frame_abs[25] + 1, "the state after that tick")


func test_mid_turn_orders_replay_in_the_cursor() -> void:
	# retarget_mid gives 1@50: the cursor applies it after tick 50 of turn 1.
	var path := "res://data/sim/workshop/dps_retarget.json"
	var sc := WorkshopScenario.load_file(path)
	var run := WorkshopRun.execute(sc, "retarget_mid", true, true)
	var fresh := WorkshopRun.execute(sc, "retarget_mid")
	assert_true(run.is_ok(), "\n".join(run.errors))
	assert_eq((run.cursor_records[1]["orders"] as Dictionary).keys(), [50], "the 1@50 batch is recorded")
	assert_true(run.cursor_of(run.frame_at(1, 0)).verify(), "turn 1 re-simulates to the recorded hashes")
	var n := run.frame_turn.size()
	for f in [run.frame_at(1, 10), run.frame_at(1, 49), run.frame_at(1, 50), run.frame_at(1, 51),
			run.frame_at(1, -1), run.frame_at(2, 0), n - 1]:
		var st := run.state_at(f)
		assert_not_null(st, "frame %d: %s" % [f, run.cursor_reason(f)])
		if st == null:
			continue
		assert_eq(_state_positions(st), _rec_positions(fresh.recorder.frames[f]), "frame %d positions" % f)
	# The card reads the cursor state for a turn with mid-turn orders too.
	var w := _scene("retarget_mid", path)
	assert_eq(w.error, "", w.error)
	w.inspect(int(w.run.sids["rifles"]))
	w.seek_frame(10)
	assert_not_null(w.run.state_at(10))
	assert_true(w._card.visible and not w._card_note.visible, "a SquadCard shows, not a notice")


func test_f5_reloads_at_the_same_frame() -> void:
	var w := _scene()
	var before := w.run
	w.seek_frame(37)
	_fire(w, &"workshop_reload")
	assert_ne(w.run, before, "ran again")
	assert_eq(w.current_frame(), 37, "kept the frame")
	assert_eq(w.run.final_hash, before.final_hash, "same file, same run")


func test_args_and_a_bad_path_report_instead_of_crashing() -> void:
	var w := _scene(WorkshopScenario.BASE, "res://data/sim/workshop/no_such_scenario.json")
	assert_null(w.run)
	assert_ne(w.error, "")
	w.seek_frame(5)
	_fire(w, &"replay_toggle")
	assert_false(w.playing)


func test_keys_come_from_guide_only() -> void:
	var src := (load("res://src/presentation/workshop/behaviour_workshop.gd") as GDScript).source_code
	assert_false(src.contains("KEY_"), "no hard-coded keys")
	assert_false(src.contains("func _input") or src.contains("func _unhandled_input") or src.contains("func _unhandled_key_input"))
	var g := DefaultKeys.workshop()
	assert_eq((g.keys[&"workshop_next_tick"] as Array)[0].key, KEY_PERIOD)
	assert_eq((g.keys[&"workshop_prev_tick"] as Array)[0].key, KEY_COMMA)
	assert_eq((g.keys[&"workshop_reload"] as Array)[0].key, KEY_F5)
	assert_eq(g.actions.size(), DefaultKeys.replay().actions.size() + 3, "the replay transport plus three")


func test_no_orphans_after_freeing() -> void:
	var w: BehaviourWorkshop = (load(SCENE) as PackedScene).instantiate()
	w.scenario_path = SCENARIO
	add_child(w)
	w.inspect(int(w.run.sids["rifles"]))
	w.seek_frame(30)
	w.seek_frame(31)
	remove_child(w)
	w.free()
	await get_tree().process_frame
	assert_no_new_orphans()


# --- tuning (sw-ln92.2) ----------------------------------------------------------

const WALK := "res://data/sim/workshop/mf1_gap_walk.json"
const RADIUS := {"id": "rifle_squad", "path": "formation/coherency"}


## The scene on a copy of the walk, so saving leaves the project alone.
func _walk() -> BehaviourWorkshop:
	DirAccess.copy_absolute(WALK, "user://mf1_gap_walk.json")
	autofree_file("user://mf1_gap_walk.json")
	return _scene(WorkshopScenario.BASE, "user://mf1_gap_walk.json")


var _files: PackedStringArray = PackedStringArray()


func autofree_file(path: String) -> void:
	_files.append(path)


func after_each() -> void:
	for f in _files:
		DirAccess.remove_absolute(f)
	_files.clear()


func test_a_radius_changes_at_the_same_tick_and_saves_the_same_hash() -> void:
	var w := _walk()
	w.seek_frame(150)
	var before := w.run.final_hash
	w._tune.filter("rifle_squad formation/coherency")
	var box := w._tune.control_of("rifle_squad", "formation/coherency") as LineEdit
	assert_not_null(box, "the panel has the radius")
	box.text = "4"
	box.text_submitted.emit("4")
	assert_eq(w.error, "", w.error)
	assert_eq(w.current_frame(), 150, "the same tick")
	assert_ne(w.run.final_hash, before, "another battle")
	var shown := w.run.final_hash
	var squad: Dictionary = w.overlay.frame()["squads"][0]
	assert_eq(squad["coherency"], 4.0, "the overlay reads the new radius")
	w.save_variant("close")
	assert_eq(w.variant, "close")
	assert_eq(w.current_frame(), 150)
	var rep := WorkshopReport.run_all(PackedStringArray(["user://mf1_gap_walk.json"]), "close")
	assert_eq(rep["scenarios"][0]["variants"][0]["hash"], shown, "the command line plays the same battle")


func test_a_refused_value_keeps_the_battle_and_says_why() -> void:
	var w := _walk()
	var before := w.run
	w.set_value({"id": "standard", "path": "coordination/enabled"}, true)
	assert_eq(w.run, before)
	assert_string_contains(w._tune.status(), "sw-ln92.9")
	w._tune.filter("standard fire/aim_model")
	var pick := w._tune.control_of("standard", "fire/aim_model") as OptionButton
	for how: String in ["pattern", "persistent"]:
		assert_false(pick.is_item_disabled(ToolUi.index_of(pick, how)), "a built method can be picked")


func test_two_variants_share_a_clock() -> void:
	var w := _walk()
	w.compare_with("wide")
	assert_true(w.other_view.visible)
	w.seek_frame(90)
	assert_eq(w.other_overlay.frame()["tick"], w.overlay.frame()["tick"])
	assert_eq(w.other_overlay.frame()["squads"][0]["coherency"], 20.0)
	assert_ne(w.overlay.frame()["squads"][0]["coherency"], 20.0)
	w.set_value(RADIUS, 20)
	assert_eq(w.run.final_hash, w.other.final_hash, "the edit has caught up with the variant")
	w.compare_with("")
	assert_false(w.other_view.visible)


func test_the_clock_holds_across_tick_rates() -> void:
	var w := _walk()
	w.seek_frame(w.run.frame_at(2, 40))
	w.set_value({"id": "standard", "path": "ticks_per_second"}, 10)
	assert_eq(w.error, "", w.error)
	assert_eq([w.run.rules.tps, w.current_turn(), w.run.frame_tick[w.current_frame()]], [10, 2, 20])


func test_dragging_facing_and_ordering_make_new_runs() -> void:
	var w := _walk()
	w.seek_frame(60)
	w.set_editing(true)
	var sid: int = w.run.sids["walkers"]
	var before := w.run.final_hash
	w._on_dragged([sid], sid, Vector2(-8, 0))
	assert_eq(w._spot(sid).slice(0, 2), [110.0, 66.0])
	w._on_faced([sid], Vector2(110, 90))
	assert_almost_eq(float(w._spot(sid)[2]), 90.0, 0.01)
	w.inspect(sid)
	w._edit.set_order("attack_move", 1)
	w.draw_order(Vector2(130, 66))
	assert_eq(w._drafted()[sid]["type"], "attack_move")
	assert_ne(w.run.final_hash, before)
	assert_true(w.editing, "still editing")
	w.set_editing(false)
	assert_eq(w.current_frame(), 60, "back at the tick watched before")
	w.undo()
	w.undo()
	w.undo()
	assert_eq(w.run.final_hash, before)


func test_the_painter_paints_this_variant_only() -> void:
	var w := _walk()
	var before := w.run.final_hash
	w.open_painter()
	var painter := w.find_children("*", "MapPainter", true, false)[0] as MapPainter
	assert_eq(painter.canvas.id, "crossroads_map")
	painter.canvas.begin()
	painter.canvas.rect(125, 55, 135, 85, painter.canvas.features.find("forest"), 0)
	(w.find_child("Use", true, false) as Button).pressed.emit()
	assert_eq(w.error, "", w.error)
	assert_ne(w.run.final_hash, before)
	assert_true(w.draft.changes["tune"].has("crossroads_map"))


func test_a_grid_row_opens_its_run() -> void:
	var w := _walk()
	w._grid.show_grid(WorkshopGrid.DIR.path_join("mf1_rifle_lanes.json"))
	w._grid.run_next()
	assert_eq(w._grid.rows.size(), 1)
	w._grid.open_row(0)
	assert_eq(w.error, "", w.error)
	assert_eq(w.run.final_hash, w._grid.rows[0]["hash"])


func test_layer_styles_and_movement_layers() -> void:
	var w := _walk()
	w.seek_frame(150)
	w.inspect(int(w.run.sids["walkers"]))
	for layer in DebugOverlay.LAYERS:
		(w.find_child("Layer_" + layer, true, false) as CheckBox).button_pressed = true
	w.overlay.set_style("slots", 0.4, 2.0)
	await wait_frames(3)
	assert_almost_eq((w.overlay._canvas["slots"] as Control).modulate.a, 0.4, 0.001)
	assert_false(w.overlay._ground.is_empty(), "the inspected squad's clearance")
	var unit: Dictionary = w.overlay.frame()["units"][0]
	for k in ["velocity", "goal", "slot", "foot", "hit", "apart"]:
		assert_true(unit.has(k), k)


# --- the playtest of 2026-12 (sw-ln92.13) ------------------------------------------

const ARENA_WALK := "res://data/sim/workshop/mf1_arena_walk.json"


func _edit_arena() -> BehaviourWorkshop:
	var w := _scene(WorkshopScenario.BASE, ARENA_WALK)
	w.set_editing(true)
	return w


static func _closest(points: Array) -> float:
	var least := INF
	for i in points.size():
		for j in i:
			least = minf(least, (points[i] as Vector2).distance_to(points[j]))
	return least


func test_a_squad_dragged_off_the_field_keeps_its_formation() -> void:
	var w := _edit_arena()
	var sid: int = w.run.sids["rifles"]
	var was := _closest(w._landing_units(sid, Vector2.ZERO).values())
	assert_gt(was, 0.5)
	for delta: Vector2 in [Vector2(200, 0), Vector2(0, 200), Vector2(-200, -200)]:
		var at := w._landing_units(sid, delta)
		assert_almost_eq(_closest(at.values()), was, 0.01, "no pile at the edge: %s" % delta)
		for p: Vector2 in at.values():
			assert_true(Rect2(0, 0, w.run.rules.width, w.run.rules.height).has_point(p), "%s is on the field" % p)


func test_a_drop_stands_where_the_drag_showed_it() -> void:
	var w := _edit_arena()
	var sid: int = w.run.sids["rifles"]
	var shown := w._landing_units(sid, Vector2(200, 200))
	w._on_dragged([sid], sid, Vector2(200, 200))
	assert_eq(w.error, "", w.error)
	var st := w.run.state_at(0)
	var seen := 0
	for row in st.units.count():
		var uid := st.units.id_at(row)
		if shown.has(uid):
			seen += 1
			var at := Vector2(st.units.x[row], st.units.y[row]) / float(Fixed.ONE)
			assert_almost_eq(at.distance_to(shown[uid]), 0.0, 0.3, "unit %d spawned where it was shown" % uid)
	assert_eq(seen, shown.size())


func test_layers_move_with_a_dragged_squad() -> void:
	var w := _edit_arena()
	await wait_frames(2)
	var sid: int = w.run.sids["rifles"]
	var v := w.view
	var k := v.battle_area().size.x / float(w.run.rules.width)
	v._drag_kind = "squad"
	v._drag_ids = [sid]
	v._press_at = v.battle_area().get_center()
	v._drag_at = v._press_at + Vector2(-4, 0) * k
	v.queue_redraw()
	await wait_frames(2)
	assert_true(v.carried().has(sid), "it is being dragged")
	var at := v.unit_points()
	var frame := w.overlay.live()
	for u: Dictionary in frame["units"]:
		assert_almost_eq(Vector2(u["x"], u["y"]).distance_to(at[u["id"]]), 0.0, 0.01, "each unit's layers are on the unit")
	for i in frame["squads"].size():
		var s: Dictionary = frame["squads"][i]
		var was: Dictionary = w.overlay.frame()["squads"][i]
		var moved: float = (s["anchor"] as Vector2).distance_to(was["anchor"])
		if s["id"] == sid:
			assert_almost_eq(moved, 4.0, 0.6, "its squad marks go along")
		else:
			assert_lt(moved, 0.5, "the others stay")


func test_the_battlefield_keeps_its_width_as_numbers_change() -> void:
	var w := _scene(WorkshopScenario.BASE, ARENA_WALK)
	w.set_anchors_preset(Control.PRESET_TOP_LEFT)
	w.size = Vector2(1600, 900)
	w.inspect(int(w.run.sids["creature"]))
	await wait_frames(3)
	var width := w.view.size.x
	var first := []
	for f in range(0, w.frame_count(), 12):
		w.seek_frame(f)
		await wait_frames(2)
		assert_eq(w.view.size.x, width, "frame %d" % f)
		var lengths := []
		for p: Node in w._card.find_children("*", "Panel", true, false):
			if p.has_meta(&"band") and int(p.get_meta(&"band")) == 0:
				lengths.append((p.get_parent() as Control).size.x)
		assert_false(lengths.is_empty())
		if first.is_empty():
			first = lengths
		assert_eq(lengths, first, "frame %d: the bars keep their length" % f)


func test_it_zooms_out_past_the_field() -> void:
	var w := _scene()
	for i in 20:
		w.view.zoom_camera(0.8, w.view.size * 0.5)
	assert_almost_eq(w.view._cam_zoom, BehaviourWorkshop.ZOOM_OUT, 0.001)


func test_clicks_leave_no_picker_focused() -> void:
	var kids := _scene().get_children(true).filter(func(n: Node) -> bool: return n is ClickFocus)
	assert_eq(kids.size(), 1, "the war room's and the arena's ClickFocus, here too (test_click_focus.gd)")


func test_shots_show_on_the_tick_they_are_fired() -> void:
	var w := _scene(WorkshopScenario.BASE, "res://data/sim/workshop/archetype_rifle_line.json")
	var fx := BattleFx.from_playback(w._rec)
	var by_frame := {}
	for v: Array in w._rec["volleys"]:
		by_frame.get_or_add(int(v[0]), []).append(v[1])
	assert_false(by_frame.is_empty())
	var f: int = by_frame.keys().min()
	assert_eq(fx.projectiles(f - 1.01).size(), 0, "nothing flies before the first shot is fired")
	var drawn := []
	for p: Dictionary in fx.projectiles(float(f)):
		drawn.append(p["shooter"])
	drawn.sort()
	(by_frame[f] as Array).sort()
	assert_eq(drawn, by_frame[f], "one flight per shot, from the units that fired")
	var sums := {}
	for h: Array in w._rec["hits"]:
		if int(h[0]) == f:
			sums[h[1]] = int(sums.get(h[1], 0)) + int(h[2])
	var hits := fx.floaters(float(f)).filter(func(t: Dictionary) -> bool: return not t["miss"])
	assert_eq(hits.size(), sums.size(), "one number per unit hit")


func test_barrier_road_is_silent_until_the_wall_falls() -> void:
	var sc := WorkshopScenario.load_file("res://data/sim/workshop/arena_barrier_road.json")
	var run := WorkshopRun.execute(sc, WorkshopScenario.BASE, true, true)
	assert_true(run.is_ok(), "\n".join(run.errors))
	var shots: Array = run.playback(Perspective.omniscient())["volleys"]
	assert_false(shots.is_empty())
	var first: int = shots.map(func(v: Array) -> int: return v[0]).min()
	assert_eq(first, run.frame_at(4, 0), "the first shot is on the first tick of turn 4")


## sw-ln92.12: a run with fog opens as player 1 sees it, and the picker changes
## whose eyes it is watched with.
func test_a_battle_in_the_fog_is_watched_as_a_player() -> void:
	var w: BehaviourWorkshop = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(w)
	w.load_scenario("res://data/sim/workshop/mf1_fog_wall.json")
	assert_true(w.seen_by.is_player(), "player 1's view")
	assert_false((w.run.moment(w.seen_by, 0)["fog"] as Dictionary).is_empty(), "with its fog")
	w.watch_as("")
	assert_false(w.seen_by.is_player(), "everything")
	w.watch_as("2")
	assert_eq(w.seen_by.key(), Perspective.of_player(2).key())


func test_a_script_changes_the_ground() -> void:
	var sc := WorkshopScenario.load_file("res://data/sim/workshop/mf1_fog_closed.json")
	assert_true(sc.is_valid(), "\n".join(sc.errors))
	var run := WorkshopRun.execute(sc)
	assert_true(run.is_ok(), "\n".join(run.errors))
	var c := 39 * run.rules.width + 101
	assert_eq(run.state.rules.feature_ids[run.state.rules.terrain[c]], "wall", "the door is walled up")
	var f := run.state.fog.side(1)
	assert_gt(f.share(), 0)


## The ground is drawn as it was at the frame shown, and for a player as that
## player knew it (sw-ln92.27, mf1_fog_closed: a door that is walled up later).
func test_the_ground_is_the_shown_frame_s() -> void:
	var run := WorkshopRun.execute(WorkshopScenario.load_file("res://data/sim/workshop/mf1_fog_closed.json"), WorkshopScenario.BASE, true, true)
	for view: Variant in [Perspective.omniscient(), 1]:
		var rec := run.playback(view)
		assert_gt((rec["grounds"] as Array).size(), 1, "it changes")
		var first := BattleRecord.ground_at(rec, 0)
		var last := BattleRecord.ground_at(rec, run.frame_turn.size() - 1)
		assert_ne(first.terrain, last.terrain)
		assert_eq(last.terrain, (rec["rules"] as BattleRules).terrain)
	assert_eq(BattleRecord.ground_at(run.playback(Perspective.omniscient()), 0).terrain, run.rules.terrain, "the true ground at the start")


func test_a_right_click_gives_an_order_from_the_edit_tab_only() -> void:
	var w := _scene()
	w.inspect(w.run.sids.values()[0])
	var hash_was := w.run.final_hash
	w._on_pressed(Vector2(130, 66), MOUSE_BUTTON_RIGHT, false, false, false, false)
	assert_false(w.editing)
	assert_string_contains(w._hud.text, "Edit tab")
	var tabs := w.find_child("Tabs", true, false) as TabContainer
	tabs.current_tab = tabs.get_tab_idx_from_control(w._edit)
	w._on_pressed(Vector2(130, 66), MOUSE_BUTTON_RIGHT, false, false, false, false)
	assert_true(w.editing, "it starts editing by itself")
	assert_ne(w.run.final_hash, hash_was, "and the squad goes there")
