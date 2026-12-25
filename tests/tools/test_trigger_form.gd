extends GutTest
## The trigger form beside the trigger graph (sw-ll4.24): the War Data panel
## loads a trigger, writes its edits through PackageEditor, and leaves the
## file as it was when an edit is refused. Edits run on a copy of the core
## package in user://.

const CORE := "res://data/packages/core"
## Unique per process: concurrent GUT runs share user:// (sw-yxd2).
var copy := PkgCopyHelper.unique("user://test_pkg_trigger_form")


func before_each() -> void:
	PkgCopyHelper.copy(CORE, copy)


func after_all() -> void:
	PkgCopyHelper.remove(copy)


func _copy(from: String, to: String) -> void:
	_remove(to)
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f in d.get_files():
		if not f.ends_with(".import"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy(from.path_join(sub), to.path_join(sub))


func _remove(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in d.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _panel() -> WarDataPanel:
	var p := WarDataPanel.new()
	p.package_dir = copy
	add_child_autofree(p)
	return p


func _loaded(trigger: String, owner: String) -> WarDataPanel:
	var p := _panel()
	p.show_triggers(owner)
	await get_tree().process_frame
	p.open_trigger(trigger)
	return p


func test_the_form_loads_a_trigger_with_its_rows() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	assert_true(p._tf_body.visible)
	assert_eq(p._tf_context, "battle")
	assert_eq(p._tf_on.get_item_text(p._tf_on.selected), "turn_resolved")
	assert_eq(p._tf_if.get_child_count(), 1, "one check")
	assert_eq(p._tf_do.get_child_count(), 2, "two actions")
	assert_eq(int(p._tf_max.value), 1, "the default fire limit")
	assert_eq(p._tf_result.text, "")


func test_loading_changes_nothing() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	var before := p.model.definition_text("drill_hangar_opens")
	p.apply_trigger()
	assert_eq(p._tf_result.text, "No change.")
	assert_eq(p.model.definition_text("drill_hangar_opens"), before)


func test_an_edit_is_written_and_drawn_again() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	p._tf_max.value = 0
	p._tf_after.value = 1
	assert_eq(TriggerEdit.add_row(p._tf_values(), "if", "strength", "battle"), "")
	p._render_trigger_rows()
	p._set_row_field("2", "if", 1, "value")
	p._set_row_field("1", "if", 1, "player")
	var errs := p.apply_trigger()
	assert_eq(errs, PackedStringArray(), "the package stays valid")
	assert_string_contains(p._tf_result.text, "Saved to")
	var v := p.model.templates.values_of("drill_hangar_opens")
	assert_eq(v["max_fires"], 0)
	assert_eq(v["after_turns"], 1)
	assert_eq(v["if"].size(), 2)
	assert_eq(v["if"][1]["check"], "strength")
	assert_eq(v["text"], "The planetary AI opens the hangar on turn 3.", "the text is kept")
	var written := p.model.definition_text("drill_hangar_opens")
	assert_false(written.contains("3.0"), "whole numbers are written as ints")
	assert_string_contains(written, "\"value\": 3")


func test_a_refused_edit_leaves_the_file_as_it_was() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	var before := JSON.stringify(p.model.templates.values_of("drill_hangar_opens"))
	assert_eq(TriggerEdit.add_row(p._tf_values(), "do", "unlock_zone", "battle"), "")
	p._render_trigger_rows()
	p._set_row_field("nowhere", "do", 2, "zone")
	var errs := p.apply_trigger()
	assert_gt(errs.size(), 0, "an unknown zone is refused by the package")
	assert_string_starts_with(p._tf_result.text, "Not saved:")
	assert_eq(JSON.stringify(p.model.templates.values_of("drill_hangar_opens")), before, "nothing is written")


func test_an_action_of_the_other_context_is_refused_by_the_form() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	assert_ne(TriggerEdit.add_row(p._tf_values(), "do", "end_mission", p._tf_context), "")
	assert_false("end_mission" in TriggerEdit.action_kinds(p._tf_context), "the picker does not offer it")


func test_removing_and_moving_rows_redraws_them() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	p._move_row("do", 0, 1)
	assert_eq(TriggerEdit.kind_of("do", p._tf_values()["do"][0]), "message")
	p._remove_row("do", 0)
	assert_eq(p._tf_do.get_child_count(), 1)
	var errs := p.apply_trigger()
	assert_eq(errs, PackedStringArray())
	assert_eq(p.model.templates.values_of("drill_hangar_opens")["do"].size(), 1)


func test_a_trigger_that_is_not_in_this_package_is_not_edited() -> void:
	var p := await _loaded("no_such_trigger", "hangar_drill")
	assert_false(p._tf_body.visible)
	assert_string_contains(p._tf_result.text, "Not saved:")
	assert_eq(p.apply_trigger(), PackedStringArray())


func test_the_form_needs_a_map_or_scenario_first() -> void:
	var p := _panel()
	p.open_trigger("drill_hangar_opens")
	assert_false(p._tf_body.visible)
	assert_string_contains(p._tf_head.text, "Choose a map or scenario")


func test_selecting_a_trigger_node_loads_the_form_and_stays_on_the_tab() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	p.open_trigger("drill_hangar_held")
	p._tabs.current_tab = 0
	var node := WarGraphNode.new(1)
	node.kind = "trigger"
	node.node_name = "drill_hangar_opens"
	p._on_graph_selected({"graph_element": node})
	assert_eq(p._tf_id, "drill_hangar_opens", "the form shows the node's trigger")
	assert_eq(p._tabs.current_tab, p._trig_page.get_index(), "the Triggers tab stays shown")


func test_a_where_filter_is_added_saved_and_loaded_back() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	var filters := p._tf_where.get_child_count()
	p._tf_where_key.text = "player"
	p._tf_where_value.text = "2"
	p._add_where()
	assert_eq(p._tf_result.text, "", "the filter is accepted")
	assert_eq(p._tf_where.get_child_count(), filters + 1, "the filter is drawn")
	assert_eq(p.apply_trigger(), PackedStringArray(), "the package stays valid")
	assert_eq(PackageEditor.open(copy).templates.values_of("drill_hangar_opens")["where"]["player"], 2, "saved in the file")
	var q := await _loaded("drill_hangar_opens", "hangar_drill")
	assert_eq(q._tf_where.get_child_count(), filters + 1, "the saved filter is drawn when the trigger is loaded")
	assert_eq(q._tf_values()["where"]["player"], 2, "its value is typed as it was saved")


func test_a_check_inside_an_any_is_added_saved_and_loaded_back() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	var checks := p._tf_if.get_child_count()
	assert_eq(TriggerEdit.add_row(p._tf_values(), "if", "any", p._tf_context), "")
	p._render_trigger_rows()
	var index: int = p._tf_values()["if"].size() - 1
	p._add_sub_row(index, "turn")
	assert_eq(p._tf_result.text, "", "the inner check is accepted")
	p._set_sub_field("2", index, 0, "value")
	assert_eq(p.apply_trigger(), PackedStringArray(), "the package stays valid")
	var saved: Array = PackageEditor.open(copy).templates.values_of("drill_hangar_opens")["if"]
	assert_eq(saved[index]["check"], "any")
	assert_eq(saved[index]["of"][0]["check"], "turn", "the inner check is saved inside the any")
	assert_eq(saved[index]["of"][0]["value"], 2)
	var q := await _loaded("drill_hangar_opens", "hangar_drill")
	assert_eq(q._tf_if.get_child_count(), checks + 1, "the any is drawn when the trigger is loaded")
	assert_eq(q._tf_values()["if"][index]["of"].size(), 1, "its inner check is read back")
	assert_eq(q._tf_values()["if"][index]["of"][0]["value"], 2)


func test_a_new_trigger_is_added_to_the_owner_and_loaded_back() -> void:
	var p := await _loaded("drill_hangar_opens", "hangar_drill")
	p._new_trigger()
	var id := p._tf_id
	assert_eq(id, "hangar_drill_trigger", "named after its owner")
	assert_true(p._tf_body.visible, "the form opens on the new trigger")
	assert_string_contains(p._tf_result.text, "Added to hangar_drill")
	var saved := PackageEditor.open(copy)
	assert_true(saved.templates.has(id), "the trigger is saved in the package")
	assert_true(id in saved.templates.values_of("hangar_drill")["triggers"], "the owner lists it")
	assert_eq(saved.templates.values_of(id)["on"], TriggerEdit.event_kinds("battle")[0], "with the first event")
	p._new_trigger()
	assert_eq(p._tf_id, "hangar_drill_trigger_2", "a taken ID gets a number")
	var q := await _loaded(id, "hangar_drill")
	assert_true(q._tf_body.visible, "the saved trigger loads in the form")
	assert_eq(q._tf_values()["do"], [], "with no actions yet")
