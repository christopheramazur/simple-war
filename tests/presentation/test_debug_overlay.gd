extends GutTest
## The workshop debug frames and overlay (sw-tho3.6, U1 B6): frames are plain
## data that leave the battle untouched, and the overlay draws from them
## alone, holding no sim object.

const SCENARIO := "res://data/sim/workshop/rifle_vs_dummy.json"


func _run(variant: String = WorkshopScenario.BASE, debug: bool = true, play: bool = true, viewer: Variant = null) -> WorkshopRun:
	var run := WorkshopRun.execute(WorkshopScenario.load_file(SCENARIO), variant, play, debug, null, false, viewer)
	assert_true(run.is_ok(), "\n".join(run.errors))
	return run


## The player that owns the squad `sid` of `run`.
static func _owner(run: WorkshopRun, sid: int) -> int:
	var sq := run.state.squads
	return sq.player[sq.row_of(sid)]


## Every Object reachable from `v` through Dictionaries and Arrays.
static func _objects(v: Variant, out: Array = []) -> Array:
	match typeof(v):
		TYPE_OBJECT:
			if v != null:
				out.append(v)
		TYPE_DICTIONARY:
			for k: Variant in v:
				_objects(k, out)
				_objects(v[k], out)
		TYPE_ARRAY:
			for e: Variant in v:
				_objects(e, out)
	return out


func test_debug_frames_leave_the_battle_unchanged() -> void:
	var plain := _run(WorkshopScenario.BASE, false)
	var dbg := _run(WorkshopScenario.BASE, true)
	assert_eq(dbg.final_hash, plain.final_hash, "capturing debug frames must not change the battle")
	assert_eq(dbg.turn_hashes, plain.turn_hashes)
	assert_true(plain.debug_frames.is_empty())
	assert_eq(dbg.debug_frames.size(), dbg.frame_turn.size(), "one debug frame per frame")


func test_frames_are_plain_data() -> void:
	var run := _run()
	for f: int in run.debug_frames:
		assert_eq(_objects(run.debug_frames[f]), [], "frame %d holds an object" % f)


func test_frame_holds_fire_victims_and_ranges() -> void:
	var run := _run()
	var fr: Dictionary = run.debug_frames[run.frame_at(1, 10)]
	var rifles: int = run.sids["rifles"]
	var dummy: int = run.sids["dummy"]
	var shot: Array = fr["fire"].filter(func(p: Dictionary) -> bool: return p["from"] == rifles and p["to"] == dummy)
	assert_eq(shot.size(), 1)
	assert_eq(shot[0]["los"], "shot")
	var sq: Dictionary = fr["squads"].filter(func(s: Dictionary) -> bool: return s["id"] == rifles)[0]
	assert_gt(float(sq["range"]), 15.0, "rifle range in metres")
	assert_typeof(sq["activity"], TYPE_STRING)
	var victims := 0
	for u: Dictionary in fr["units"]:
		if u["squad"] == rifles and u["victim"] >= 0:
			victims += 1
	assert_gt(victims, 0, "rifles have victims")


func test_a_moving_squad_shows_its_route() -> void:
	var run := _run("run_away")
	var fr: Dictionary = run.debug_frames[run.frame_at(1, 2)]
	var rifles: int = run.sids["rifles"]
	var rt: Array = fr["routes"].filter(func(r: Dictionary) -> bool: return r["squad"] == rifles)
	assert_eq(rt.size(), 1)
	var pts: PackedVector2Array = rt[0]["points"]
	assert_gte(pts.size(), 2)
	assert_true(rt[0]["final"])
	assert_almost_eq(pts[pts.size() - 1].x, 10.0, 1.0, "ends at the ordered point (10, 70)")


func test_units_on_top_of_each_other_are_a_spacing_violation() -> void:
	var run := _run(WorkshopScenario.BASE, true, false)
	var st := run.state
	var row := st.squads.row_of(run.sids["rifles"])
	var urows := Centroids.units_of(st, row)
	var a := st.units.id_at(urows[0])
	var b := st.units.id_at(urows[1])
	st.units.set_value(b, &"x", st.units.x[urows[0]])
	st.units.set_value(b, &"y", st.units.y[urows[0]])
	var fr := BattleLayers.capture(st, BattleRoute.new())
	var hit: Array = fr["spacing"].filter(func(v: Dictionary) -> bool: return v["a"] in [a, b] and v["b"] in [a, b])
	assert_eq(hit.size(), 1)
	assert_almost_eq(float(hit[0]["gap"]), 0.0, 0.01)


func test_a_player_view_draws_what_that_player_snapshot_shows() -> void:
	var all := _run("run_away")
	var mine := _owner(all, all.sids["rifles"])
	assert_ne(mine, _owner(all, all.sids["dummy"]), "the rifles and the dummy are on different sides")
	var last := all.frame_turn.size() - 1
	var view := _run("run_away", true, true, mine)
	var fr: Dictionary = view.debug_frames[last]
	var seen: Array = []
	for s: Dictionary in BattleProbe.snapshot(view.state, mine)["squads"]:
		seen.append(s["id"])
	var drawn: Array = []
	for s: Dictionary in fr["squads"]:
		drawn.append(s["id"])
	seen.sort()
	drawn.sort()
	assert_eq(drawn, seen, "the frame holds exactly the squads the viewer's snapshot shows")
	assert_lte(drawn.size(), all.debug_frames[last]["squads"].size())
	for p: Dictionary in fr["fire"]:
		assert_eq(_owner(view, p["from"]), mine, "fire is drawn from the viewer's own squads only")
	for r: Dictionary in fr["routes"]:
		assert_eq(_owner(view, r["squad"]), mine, "routes of the viewer's own squads only")
	for v: Dictionary in fr["spacing"]:
		assert_eq(_owner(view, v["squad"]), mine, "spacing of the viewer's own squads only")
	for u: Dictionary in fr["units"]:
		if u["player"] != mine:
			assert_eq(u["victim"], -1, "an enemy unit's victim is not shown")
			assert_eq(u["hold"], "", "an enemy unit's hold reason is not shown")


func test_an_enemy_route_is_hidden_from_the_other_side() -> void:
	var all := _run("run_away")
	var theirs := _owner(all, all.sids["dummy"])
	var at := all.frame_at(1, 2)
	var own := _run("run_away", true, true, _owner(all, all.sids["rifles"]))
	var own_routes: Array = own.debug_frames[at]["routes"].filter(func(r: Dictionary) -> bool: return r["squad"] == own.sids["rifles"])
	assert_eq(own_routes.size(), 1, "the rifles see their own route")
	var enemy := _run("run_away", true, true, theirs)
	var hidden: Array = enemy.debug_frames[at]["routes"].filter(func(r: Dictionary) -> bool: return r["squad"] == enemy.sids["rifles"])
	assert_eq(hidden, [], "the dummy's side does not see the rifles' route")


func test_overlay_holds_no_sim_object_and_drawing_changes_nothing() -> void:
	var run := _run()
	var before := run.state.state_hash_hex()
	var view := ContextView.new()
	view.size = Vector2(800, 500)
	add_child_autofree(view)
	view.show_battle(BattleSession.observe_state(run.state, Perspective.omniscient()), {})
	var o := DebugOverlay.new()
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.add_child(o)
	o.attach(view)
	o.set_layer("labels", true)
	o.show_frame(run.debug_frames[run.frame_turn.size() - 1])
	await wait_frames(3)
	assert_gt(o.draws, 0, "the overlay drew")
	assert_eq(run.state.state_hash_hex(), before, "drawing must not touch the battle")
	for p: Dictionary in o.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		for obj: Object in _objects(o.get(p["name"])):
			assert_true(obj == view or (obj is Control and (obj as Control).get_parent() == o), "%s holds %s" % [p["name"], obj])


func test_overlay_frame_is_a_copy() -> void:
	var run := _run()
	var fr: Dictionary = run.debug_frames[0]
	var o := DebugOverlay.new()
	autofree(o)
	o.show_frame(fr)
	(fr["squads"] as Array).clear()
	assert_false((o.frame()["squads"] as Array).is_empty())


func test_layers_switch() -> void:
	var o := DebugOverlay.new()
	autofree(o)
	watch_signals(o)
	o.set_layer("ranges", false)
	assert_false(o.is_layer_on("ranges"))
	assert_signal_emit_count(o, "layers_changed", 1)
	o.set_layer("ranges", false)
	o.set_layer("nonsense", true)
	assert_signal_emit_count(o, "layers_changed", 1, "no change, no signal")
	assert_false(o.is_layer_on("nonsense"))
	assert_eq(o.mouse_filter, Control.MOUSE_FILTER_IGNORE)


## Every layer has marks in the table, each with a known shape, and words for
## the legend (sw-ln92.13).
func test_every_layer_has_its_marks_and_words() -> void:
	for layer: String in DebugOverlay.LAYERS:
		var marks := DebugMarks.of(layer)
		assert_between(marks.size(), 1, LayerLegend.MOST, layer)
		for mark: String in marks:
			assert_true(marks[mark]["shape"] in Array(DebugMarks.SHAPES), "%s.%s" % [layer, mark])
			assert_false(LayerLegend.words(layer, mark).contains("workshop."), "%s.%s has words" % [layer, mark])


func test_the_overlay_has_no_colour_or_shape_of_its_own() -> void:
	var src := (load("res://src/presentation/battle/layers/debug_overlay.gd") as GDScript).source_code
	for own: String in ["Color(\"", "draw_line", "draw_arc", "draw_circle", "draw_string"]:
		assert_false(src.contains(own), "%s belongs in DebugMarks" % own)


## What a unit makes for moves along with it between two frames (sw-ln92.27).
func test_goals_ease_toward_the_next_frame_unless_the_slot_changed() -> void:
	var o := DebugOverlay.new()
	add_child_autofree(o)
	var at := func(a: Vector2, b: Vector2, slot: int) -> Dictionary: return {"units": [{"id": 1, "goal": a, "slot": 0}, {"id": 2, "goal": b, "slot": slot}], "squads": []}
	o.show_frame(at.call(Vector2(10, 10), Vector2(0, 0), 1), at.call(Vector2(11, 10), Vector2(2, 0), 2), 0.5)
	assert_eq(o.frame()["units"][0]["goal"], Vector2(10.5, 10))
	assert_eq(o.frame()["units"][1]["goal"], Vector2(0, 0), "the battle gave it another slot")
