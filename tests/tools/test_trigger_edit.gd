extends GutTest
## The trigger form's edits (sw-ll4.24): TriggerEdit on a trigger's values,
## kept to the closed vocabulary (TriggerRules) and to the events the sim emits.


func _values() -> Dictionary:
	return {"text": "kept", "on": "turn_resolved", "where": {"player": 1},
		"if": [{"check": "turn", "op": ">=", "value": 3}],
		"do": [{"do": "unlock_zone", "zone": "hangar"}]}


func _sources(dir: String) -> String:
	var text := ""
	var d := DirAccess.open(dir)
	for f in d.get_files():
		if f.ends_with(".gd"):
			text += FileAccess.get_file_as_string(dir.path_join(f))
	for sub in d.get_directories():
		text += _sources(dir.path_join(sub))
	return text


func test_context_and_offered_kinds() -> void:
	assert_eq(TriggerEdit.context_of("scenario"), "battle")
	assert_eq(TriggerEdit.context_of("overworld_map"), "overworld")
	assert_eq(TriggerEdit.context_of("trigger"), "")
	assert_true("any" in TriggerEdit.check_kinds("battle"), "any is offered and its checks are edited in the form")
	assert_false("any" in TriggerEdit.inner_check_kinds("battle"), "no any inside an any (one level)")
	assert_true("squad_alive" in TriggerEdit.check_kinds("battle"))
	assert_false("commander_at" in TriggerEdit.check_kinds("battle"))
	assert_true("end_mission" in TriggerEdit.action_kinds("overworld"))
	assert_false("end_mission" in TriggerEdit.action_kinds("battle"))
	assert_true("message" in TriggerEdit.action_kinds("battle"), "common actions are in both contexts")
	assert_eq(TriggerEdit.event_kinds("battle")[0], "turn_resolved")


func test_the_form_covers_the_vocabulary_exactly() -> void:
	var checks: Array = []
	var actions: Array = []
	for ctx: String in ["overworld", "battle"]:
		checks.append_array(TriggerEdit.check_kinds(ctx))
		actions.append_array(TriggerEdit.action_kinds(ctx))
	for k: String in TriggerRules.COMMON_CHECKS:
		assert_true(k in checks, "check %s is offered" % k)
	for k: String in TriggerEdit.CHECK_FIELDS:
		assert_true(k in checks, "check %s has fields and is offered" % k)
	for k: String in TriggerEdit.ACTION_FIELDS:
		assert_true(k in actions, "action %s has fields and is offered" % k)
	for k: String in actions:
		assert_true(TriggerEdit.ACTION_FIELDS.has(k), "action %s has a field list" % k)


func test_every_listed_event_is_emitted_by_the_sim() -> void:
	var sim := {"overworld": _sources("res://src/sim/overworld"), "battle": _sources("res://src/sim/battle")}
	for ctx: String in TriggerEdit.EVENTS:
		for e: String in TriggerEdit.EVENTS[ctx]:
			assert_string_contains(sim[ctx], "push(&\"%s\"" % e, "%s event %s is pushed by the sim" % [ctx, e])


func test_set_event_is_kept_to_the_context() -> void:
	var v := _values()
	assert_ne(TriggerEdit.set_event(v, "battle_resolved", "battle"), "", "an overworld event is refused in battle")
	assert_eq(v["on"], "turn_resolved", "a refused event changes nothing")
	assert_eq(TriggerEdit.set_event(v, "squad_destroyed", "battle"), "")
	assert_eq(v["on"], "squad_destroyed")
	assert_eq(TriggerEdit.set_event(v, "battle_resolved", "overworld"), "")
	assert_eq(TriggerEdit.set_event(v, "turn_resolved", "overworld"), "")


func test_limits_leave_the_defaults_out() -> void:
	var v := _values()
	assert_eq(TriggerEdit.set_limits(v, 0, 2), "")
	assert_eq(v["max_fires"], 0)
	assert_eq(v["after_turns"], 2)
	assert_eq(TriggerEdit.set_limits(v, 1, 0), "")
	assert_false(v.has("max_fires"), "1 fire is the default")
	assert_false(v.has("after_turns"), "no delay is the default")
	assert_ne(TriggerEdit.set_limits(v, -1, 0), "")


func test_rows_are_added_removed_and_moved_in_order() -> void:
	var v := _values()
	assert_eq(TriggerEdit.add_row(v, "do", "add_score", "battle"), "")
	assert_ne(TriggerEdit.add_row(v, "do", "end_mission", "battle"), "", "end_mission is refused in battle")
	assert_eq(TriggerEdit.add_row(v, "if", "squad_alive", "battle"), "")
	assert_ne(TriggerEdit.add_row(v, "if", "value", "battle"), "", "value is refused in battle")
	assert_eq(v["do"].size(), 2)
	assert_eq(TriggerEdit.kind_of("do", v["do"][1]), "add_score")
	assert_eq(TriggerEdit.move_row(v, "do", 1, -1), "")
	assert_eq(TriggerEdit.kind_of("do", v["do"][0]), "add_score")
	assert_eq(TriggerEdit.move_row(v, "do", 0, -1), "", "moving past the top is a no-op")
	assert_eq(TriggerEdit.kind_of("do", v["do"][0]), "add_score")
	assert_eq(TriggerEdit.remove_row(v, "do", 0), "")
	assert_eq(v["do"].size(), 1)
	assert_ne(TriggerEdit.remove_row(v, "do", 5), "")


func test_fields_are_typed_when_they_are_json() -> void:
	var v := _values()
	assert_eq(TriggerEdit.set_field(v, "do", 0, "amount", "3"), "")
	assert_eq(v["do"][0]["amount"], 3)
	assert_eq(typeof(v["do"][0]["amount"]), TYPE_INT, "a whole number is an int")
	TriggerEdit.set_field(v, "do", 0, "run", "true")
	assert_eq(v["do"][0]["run"], true)
	TriggerEdit.set_field(v, "do", 0, "zone", "hangar_2")
	assert_eq(v["do"][0]["zone"], "hangar_2", "a name is a string")
	TriggerEdit.set_field(v, "do", 0, "zone", "$zone")
	assert_eq(v["do"][0]["zone"], "$zone", "a field read from the event stays a string")
	TriggerEdit.set_field(v, "do", 0, "zone", "")
	assert_false(v["do"][0].has("zone"), "empty text removes the field")
	TriggerEdit.set_field(v, "if", 0, "not", "true")
	assert_eq(v["if"][0]["not"], true, "a check can be inverted")
	assert_ne(TriggerEdit.set_field(v, "do", 9, "zone", "x"), "")


func test_text_of_shows_strings_as_they_are() -> void:
	assert_eq(TriggerEdit.text_of("hangar"), "hangar")
	assert_eq(TriggerEdit.text_of(3), "3")
	assert_eq(TriggerEdit.text_of(null), "")
	assert_eq(TriggerEdit.text_of([1, 2]), "[1,2]")


func test_normalize_writes_whole_numbers_as_ints() -> void:
	var out: Dictionary = TriggerEdit.normalize({"a": 1.0, "b": [2.0, 2.5], "c": {"d": 4.0}})
	assert_eq(typeof(out["a"]), TYPE_INT)
	assert_eq(typeof(out["b"][0]), TYPE_INT)
	assert_eq(typeof(out["b"][1]), TYPE_FLOAT)
	assert_eq(typeof(out["c"]["d"]), TYPE_INT)


func test_unshown_fields_are_kept() -> void:
	var v := _values()
	TriggerEdit.add_row(v, "if", "turn", "battle")
	TriggerEdit.set_field(v, "if", 1, "value", "2")
	TriggerEdit.move_row(v, "if", 1, -1)
	assert_eq(v["text"], "kept")
	assert_eq(v["where"], {"player": 1})
	assert_eq(v["if"][0]["check"], "turn")


func test_where_filters_are_set_and_removed() -> void:
	var v := _values()
	assert_eq(TriggerEdit.set_where(v, "feature", "$feature"), "")
	assert_eq(v["where"], {"player": 1, "feature": "$feature"}, "a filter is added beside the others")
	assert_eq(TriggerEdit.set_where(v, "player", "2"), "")
	assert_eq(v["where"]["player"], 2, "a filter's value is typed like a field")
	assert_eq(TriggerEdit.set_where(v, "player", ""), "")
	assert_false(v["where"].has("player"), "empty text removes the filter")
	assert_eq(TriggerEdit.set_where(v, "feature", ""), "")
	assert_false(v.has("where"), "the where dict goes with its last filter")
	assert_ne(TriggerEdit.set_where(v, " ", "1"), "", "a filter needs a field name")
	assert_false(v.has("where"), "a refused filter changes nothing")


func test_any_holds_checks_edited_one_level_deep() -> void:
	var v := _values()
	assert_eq(TriggerEdit.add_row(v, "if", "any", "battle"), "")
	assert_eq(v["if"][1], {"check": "any", "of": []}, "a new any starts with no checks")
	assert_eq(TriggerEdit.add_sub_row(v, 1, "turn", "battle"), "")
	assert_eq(TriggerEdit.add_sub_row(v, 1, "squad_alive", "battle"), "")
	assert_ne(TriggerEdit.add_sub_row(v, 1, "any", "battle"), "", "no any inside an any")
	assert_ne(TriggerEdit.add_sub_row(v, 0, "turn", "battle"), "", "row 0 is not an any")
	assert_eq(TriggerEdit.set_sub_field(v, 1, 0, "value", "5"), "")
	assert_eq(v["if"][1]["of"][0]["value"], 5)
	assert_eq(TriggerEdit.move_sub_row(v, 1, 1, -1), "")
	assert_eq(v["if"][1]["of"][0]["check"], "squad_alive")
	assert_eq(TriggerEdit.remove_sub_row(v, 1, 0), "")
	assert_eq(v["if"][1]["of"].size(), 1)
	assert_ne(TriggerEdit.remove_sub_row(v, 1, 5), "")
	assert_eq(v["if"][0]["check"], "turn", "the top-level checks are kept")
	assert_eq(v["text"], "kept")


func test_fields_offered_per_kind() -> void:
	assert_true("name" in TriggerEdit.fields_of("if", "var"))
	assert_true("not" in TriggerEdit.fields_of("if", "var"), "every check can be inverted")
	assert_false("not" in TriggerEdit.fields_of("do", "set_var"), "actions cannot")
	assert_eq(TriggerEdit.fields_of("do", "unknown_kind"), [] as Array[String])
