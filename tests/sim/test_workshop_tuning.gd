extends GutTest
## The movement and firing workshop's data side (sw-ln92.2): tuning as
## content, the panel's fields from the schema, drafts, saving, promoting,
## grids and the movement and fire probes.

const WALK := "res://data/sim/workshop/mf1_gap_walk.json"
const ARENA := "res://data/sim/workshop/mf1_arena_walk.json"
const GRID := "res://data/sim/workshop/grids/mf1_rifle_lanes.json"
const TMP := "user://test_workshop_tuning"


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(TMP)


func after_each() -> void:
	_remove(TMP)
	WorkshopRun.forget()


static func _remove(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_remove(dir.path_join(d))
	DirAccess.remove_absolute(dir)


static func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		if f.ends_with(".json"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from):
		_copy(from.path_join(d), to.path_join(d))


## A one-turn walk, cheap to run.
func _base() -> Dictionary:
	return {
		"id": "t", "component": "test", "open": true, "turns": 1, "squads": [
			{"key": "a", "player": 1, "squad": "rifle_squad", "at": [50, 70]},
			{"key": "b", "player": 2, "squad": "scout_team", "at": [150, 70], "dummy": {"armed": false, "stationary": true}}],
		"script": {"1": [{"squad": "a", "type": "move", "x": 58, "y": 70}]},
	}


func _field(sc: WorkshopScenario, variant: String, id: String, path: String) -> Dictionary:
	for g in WorkshopTuning.groups(sc, variant):
		for f: Dictionary in g["fields"]:
			if f["id"] == id and f["path"] == path:
				return f
	return {}


func test_a_tune_reaches_the_rules_and_the_data_hash() -> void:
	var d := _base()
	d["variants"] = {"wide": {"tune": {"rifle_squad": {"formation": {"coherency": 12.5}}}}}
	var sc := WorkshopScenario.from_dict(d)
	assert_true(sc.is_valid(), "\n".join(sc.errors))
	var plain := WorkshopRun.execute(sc)
	var wide := WorkshopRun.execute(sc, "wide")
	assert_true(wide.is_ok(), "\n".join(wide.errors))
	assert_eq(plain.data_hash, WorkshopRun.loader_for("rules-fixture").data_hash, "no tune: the package as shipped")
	assert_ne(wide.data_hash, plain.data_hash)
	assert_eq(MovementSystem.coherency_m(wide.state, wide.state.squads.row_of(wide.sids["a"])), 25 * Fixed.HALF)
	assert_eq(WorkshopRun.execute(sc, "wide").final_hash, wide.final_hash)


func test_a_variant_tune_merges_over_the_base_one() -> void:
	var d := _base()
	d["tune"] = {"rifle_squad": {"formation": {"coherency": 9, "spacing": 3}}}
	d["variants"] = {"v": {"tune": {"rifle_squad": {"formation": {"coherency": 11}}}}}
	assert_eq(WorkshopScenario.from_dict(d).tune_of("v"), {"rifle_squad": {"formation": {"coherency": 11, "spacing": 3}}})


func test_a_bad_tune_says_why() -> void:
	for case: Array in [[{"nobody": {"x": 1}}, "nobody"], [{"rifle_squad": {"formation": {"radius": 1}}}, "formation/radius"],
			[{"standard": {"coordination": {"enabled": true}}}, "sw-ln92.9"]]:
		var d := _base()
		d["tune"] = case[0]
		var run := WorkshopRun.execute(WorkshopScenario.from_dict(d))
		assert_false(run.is_ok())
		assert_string_contains("\n".join(run.errors), case[1])


func test_the_panel_lists_the_schema() -> void:
	var sc := WorkshopScenario.from_dict(_base())
	var kinds := {}
	for g in WorkshopTuning.groups(sc, "base"):
		kinds[g["kind"]] = true
	for k in ["ruleset", "squad", "behaviour", "unit", "movement", "weapon"]:
		assert_true(kinds.has(k), k)
	# Every movement field of the schema is there, whether or not it is set.
	for f: String in DataSchema.KINDS["movement"]:
		if DataSchema.KINDS["movement"][f]["type"] in ["int", "fixed"]:
			assert_false(_field(sc, "base", "foot", f).is_empty(), "foot/" + f)
	var model := _field(sc, "base", "standard", "movement/model")
	assert_eq(model["choices"], ["anchor", "momentum"])
	assert_eq(model.get("unbuilt", {}), {}, "both are built")
	assert_eq(_field(sc, "base", "standard", "fire/aim_model").get("unbuilt", {}), {}, "both aims are built")
	assert_eq(_field(sc, "base", "standard", "coordination/enabled")["unbuilt"], {"true": "sw-ln92.9"}, "a method nobody built names its bead")
	assert_eq(_field(sc, "base", "standard", "bodies/blocking").get("unbuilt", {}), {}, "solid enemies are built")
	assert_eq(_field(sc, "base", "rifle_squad", "formation/spacing")["from"], "humanity_squad")


func test_every_unbuilt_switch_is_in_the_panel() -> void:
	var sc := WorkshopScenario.from_dict(_base())
	for key: String in Mf1Switches.UNBUILT:
		var f := _field(sc, "base", "standard", key.get_slice("=", 0).replace(".", "/"))
		assert_true((f.get("unbuilt", {}) as Dictionary).has(key.get_slice("=", 1)), key)


func test_typed_values() -> void:
	var sc := WorkshopScenario.from_dict(_base())
	var radius := _field(sc, "base", "rifle_squad", "formation/coherency")
	assert_eq(WorkshopTuning.parse(radius, "8.5"), {"value": "8.5", "error": ""})
	assert_eq(WorkshopTuning.parse(radius, "8")["value"], 8)
	assert_eq(WorkshopTuning.parse(radius, "")["value"], null)
	assert_ne(WorkshopTuning.parse(radius, "-1")["error"], "")
	assert_ne(WorkshopTuning.parse(radius, "far")["error"], "")
	assert_eq(WorkshopTuning.decimal(1250), "1.25")
	assert_eq(WorkshopTuning.decimal(-500), "-0.5")


func test_a_value_inside_a_list_keeps_the_rest_of_it() -> void:
	var sc := WorkshopScenario.from_dict(_base())
	var draft := WorkshopDraft.of(sc, "base")
	var field := {}
	for g in WorkshopTuning.groups(sc, "base"):
		for f: Dictionary in g["fields"]:
			if f["label"] == "firing_position/stand_off_m":
				field = f
	assert_false(field.is_empty(), "a behaviour component is tunable")
	var before: Array = WorkshopRun.loader_for("rules-fixture").templates.values_of(field["id"])["components"]
	assert_eq(draft.set_value(field, 7), PackedStringArray())
	var after: Array = draft.changes["tune"][field["id"]]["components"]
	assert_eq(after.size(), before.size())
	assert_eq(after[field["path"].get_slice("/", 1).to_int()]["stand_off_m"], 7)


func test_a_draft_refuses_what_cannot_run_and_undoes() -> void:
	var sc := WorkshopScenario.from_dict(_base())
	var draft := WorkshopDraft.of(sc, "base")
	assert_eq(draft.variant_name(), "base")
	var model := _field(sc, "base", "standard", "coordination/enabled")
	assert_string_contains("\n".join(draft.set_value(model, true)), "not built yet")
	assert_false(draft.is_dirty(), "a refused edit changes nothing")
	assert_eq(draft.set_value(_field(sc, "base", "rifle_squad", "formation/coherency"), 9), PackedStringArray())
	assert_eq(draft.variant_name(), WorkshopDraft.EDITED)
	assert_eq(draft.place("a", 40.04, 60, 450), PackedStringArray())
	var run := WorkshopRun.execute(draft.scenario(), draft.variant_name(), false)
	var row := run.state.squads.row_of(run.sids["a"])
	assert_eq(run.state.squads.ax[row], 40 * Fixed.ONE)
	assert_eq(run.state.squads.facing[row], Fixed.ANGLE_QUARTER)
	draft.undo()
	draft.undo()
	assert_eq(draft.changes, {})


func test_a_drawn_order_keeps_the_turns_other_orders() -> void:
	var d := _base()
	d["squads"].append({"key": "c", "player": 1, "squad": "scout_team", "at": [50, 90]})
	d["script"]["1"].append({"squad": "c", "type": "move", "x": 60, "y": 90})
	d["script"]["1@3s"] = [{"squad": "c", "type": "hold"}]
	var draft := WorkshopDraft.of(WorkshopScenario.from_dict(d), "base")
	assert_eq(draft.order(1, {"squad": "a", "type": "attack_move", "x": 70, "y": 70}), PackedStringArray())
	var script: Dictionary = draft.scenario().resolved("edited")["script"]
	assert_eq(script[1].map(func(o: Dictionary) -> String: return o["squad"] + " " + o["type"]), ["c move", "a attack_move"])
	assert_true(script.has(Vector2i(1, 3000)))


func test_saving_a_variant_changes_only_its_lines_and_keeps_the_hash() -> void:
	var file := TMP.path_join("mf1_gap_walk.json")
	DirAccess.copy_absolute(WALK, file)
	var before := FileAccess.get_file_as_string(file)
	var draft := WorkshopDraft.of(WorkshopScenario.load_file(file), "base")
	assert_eq(draft.set_value({"id": "rifle_squad", "path": "formation/coherency"}, "6.5"), PackedStringArray())
	var shown := WorkshopRun.execute(draft.scenario(), draft.variant_name())
	assert_eq(draft.save_as("mine"), PackedStringArray())
	var saved := WorkshopScenario.load_file(file)
	assert_true(saved.is_valid(), "\n".join(saved.errors))
	assert_eq(WorkshopRun.execute(saved, "mine").final_hash, shown.final_hash, "the file plays the battle that was on screen")
	var lines := FileAccess.get_file_as_string(file).split("\n")
	var old := before.split("\n")
	assert_eq(lines.size(), old.size() + 1)
	assert_eq(Array(lines).filter(func(l: String) -> bool: return not l in old).size(), 2, "the new line, and the comma before it")
	assert_ne(draft.save_as("base"), PackedStringArray())
	assert_eq(draft.save_scenario("walk_copy", TMP), PackedStringArray())
	assert_eq(WorkshopRun.execute(WorkshopScenario.load_file(TMP.path_join("walk_copy.json")), "edited").final_hash, shown.final_hash)


func test_promoting_shows_the_diff_first_and_writes_the_same_content() -> void:
	_copy(WorkshopScenario.PACKAGES["rules-fixture"], TMP.path_join("rules"))
	var dirs := PackedStringArray([TMP.path_join("rules")])
	var file := dirs[0].path_join("defs/humanity.json")
	var before := FileAccess.get_file_as_string(file)
	var draft := WorkshopDraft.of(WorkshopScenario.from_dict(_base()), "base")
	draft.set_value({"id": "rifle_squad", "path": "formation/coherency"}, 9)
	var tuned := WorkshopRun.execute(draft.scenario(), draft.variant_name(), false).data_hash
	var plan := draft.promotion(dirs)
	assert_eq(plan["errors"], PackedStringArray())
	assert_eq(plan["items"].size(), 1)
	assert_string_contains("\n".join(WorkshopDraft.diff(plan["items"][0])), "\"coherency\": 9")
	assert_eq(FileAccess.get_file_as_string(file), before, "looking writes nothing")
	assert_eq(WorkshopDraft.promote(plan), PackedStringArray())
	assert_eq(PackageLoader.load_dirs(dirs).data_hash, tuned, "the package now holds what was tuned")
	assert_ne(WorkshopDraft.promote(plan), PackedStringArray(), "a stale comparison is refused")


func test_promoting_leaves_out_the_scenarios_staging_and_painted_ground() -> void:
	var d := _base()
	d["tune"] = {"trooper": {"hp": 1}}
	var draft := WorkshopDraft.of(WorkshopScenario.from_dict(d), "base")
	assert_eq(draft.set_terrain("crossroads_map", "open", []), PackedStringArray())
	assert_eq(draft.promotable(), {})
	draft.set_value({"id": "rifle_squad", "path": "formation/coherency"}, 9)
	assert_eq(draft.promotable(), {"rifle_squad": {"formation": {"coherency": 9}}})


func test_json_text_sets_one_value() -> void:
	assert_eq(JsonText.set_at('{"a": 1, "b": {"c": [1, 2]}}', ["b", "c"], 3.0), '{"a": 1, "b": {"c": 3}}')
	assert_eq(JsonText.set_at("{}", ["x", "y"], 0.5), '{"x": {"y": 0.5}}')
	assert_eq(JsonText.set_at('{\n\t"a": "}, \\" {"\n}', ["b"], true), '{\n\t"a": "}, \\" {",\n\t"b": true\n}')
	assert_eq(JsonText.set_at('{"a": 5}', ["a", "b"], 1), '{"a": {"b": 1}}')


func test_painted_ground_is_the_variants_own() -> void:
	var d := _base()
	d["open"] = false
	var draft := WorkshopDraft.of(WorkshopScenario.from_dict(d), "base")
	assert_eq(draft.set_terrain("crossroads_map", "open", [{"feature": "road", "x": 0, "y": 0, "w": 3, "h": 1}]), PackedStringArray())
	var rules := WorkshopRun.execute(draft.scenario(), "edited", false).rules
	assert_eq(rules.feature_ids[rules.terrain[2]], "road")
	assert_eq(rules.feature_ids[rules.terrain[3]], "open")


func test_a_grid_cell_is_an_ordinary_scenario() -> void:
	var g := WorkshopGrid.load_file(GRID)
	assert_true(g.is_valid(), "\n".join(g.errors))
	assert_eq(g.cells.size(), 24)
	var name := "units=1,prowess=90,distance=30,blockers=1"
	var sc := WorkshopScenario.find("mf1_rifle_lanes#" + name)
	assert_true(sc.is_valid(), "\n".join(sc.errors))
	assert_eq(sc.squads.size(), 3)
	assert_eq(sc.squads[1]["x"], 130 * Fixed.ONE)
	var row := g.run_cell(name)
	assert_eq(row["error"], "")
	assert_eq(row["hash"], WorkshopRun.execute(sc).final_hash)
	assert_gt(float(row["values"]["shots"]), 0.0)
	assert_not_null(row["values"]["aim_error"], "projectiles leave flights to measure")
	assert_eq(g.table([row]).size(), 2)
	assert_false(WorkshopScenario.find("mf1_rifle_lanes#nope").is_valid())


func test_a_bad_grid_says_why() -> void:
	var g := WorkshopGrid.from_dict({"id": "g", "shooter": {"squad": "rifle_squad", "at": [1, 1]}, "target": {"squad": "rifle_squad"},
		"axes": {"units": [1], "wind": [2], "blockers": [1]}})
	var all := "\n".join(g.errors)
	for want in ["axes.wind", "blocker:", "unit:", "target.squad"]:
		assert_string_contains(all, want)


func test_movement_probes_measure_the_walk() -> void:
	var d := _base()
	d["probes"] = [
		{"id": "arrival", "over": "all", "squad": "a", "arrival": {"min": 1, "max": 9.9}},
		{"id": "path", "over": "all", "squad": "a", "path_ratio": {"min": 0.7, "max": 1.4}},
		{"id": "stretch", "over": "all", "squad": "a", "stretch": {"min": 1, "max": 20}},
		{"id": "together", "over": "all", "squad": "a", "incoherent": 0},
		{"id": "stuck", "over": "all", "squad": "a", "stuck": {"max": 5}},
		{"id": "turning", "over": "all", "squad": "a", "turning": {"min": 0}},
		{"id": "held", "over": "all", "squad": "a", "held": {"RELOADING": 0}},
		{"id": "own", "over": "all", "squad": "a", "friendly_hits": 0},
		{"id": "aim", "over": "all", "squad": "a", "aim_error": null}]
	var rep := WorkshopReport.run(WorkshopScenario.from_dict(d))
	assert_eq(rep["result"], "pass", "\n".join(WorkshopReport.text(rep, true)))
	d["tune"] = {"rifle_squad": {"formation": {"coherency": 1}}}
	d["probes"][3]["incoherent"] = {"min": 5}
	d["probes"][1].erase("path_ratio")
	d["probes"][1]["moved"] = null
	assert_eq(WorkshopReport.run(WorkshopScenario.from_dict(d))["result"], "pass", "a 1 m radius is never kept")


func test_an_arena_scenario_tunes_the_same_way() -> void:
	var sc := WorkshopScenario.load_file(ARENA)
	var ids := WorkshopTuning.groups(sc, "base").map(func(g: Dictionary) -> String: return g["id"])
	assert_true("pebblewarden" in ids and "rifle_squad" in ids, str(ids))
	var draft := WorkshopDraft.of(sc, "base")
	assert_eq(draft.set_value({"id": "rifle_squad", "path": "formation/coherency"}, 4), PackedStringArray())
	assert_true(WorkshopRun.execute(draft.scenario(), "edited").is_ok())


## A switch brings what it needs, in a package that lacks it too (the frozen
## rules have no fire.aim and no projectiles): one edit, one undo.
func test_a_switch_brings_what_it_needs() -> void:
	for case: Array in [["fire/aim_model", "persistent", "fire/resolution"], ["movement/model", "momentum", "movement/pull_per_s"],
			["bodies/blocking", true, "movement/model"]]:
		var sc := WorkshopScenario.from_dict(_base())
		var draft := WorkshopDraft.of(sc, "base")
		assert_eq(draft.set_value(_field(sc, "base", "standard", case[0]), case[1]), PackedStringArray(), case[0])
		assert_has(draft.also, case[2], "%s: and it says so" % case[0])
		draft.undo()
		assert_eq(draft.changes, {}, "%s: one undo takes it all back" % case[0])
	# Where the package has it all, nothing else is set.
	var d := _base()
	d["package"] = "core"
	var own := WorkshopScenario.from_dict(d)
	var plain := WorkshopDraft.of(own, "base")
	assert_eq(plain.set_value(_field(own, "base", "standard", "fire/aim_model"), "persistent"), PackedStringArray())
	assert_eq(plain.also, PackedStringArray())
