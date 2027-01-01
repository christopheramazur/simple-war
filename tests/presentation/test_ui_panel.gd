extends GutTest
## Panel content as data (sw-ijp.4): a spec plus a read-only view model builds
## the widgets; buttons emit action ids; a bad spec is refused with reasons.


const SETTINGS := "user://test_ui_panel.cfg"
const USER_DIR := "user://test_ui_panels"


func before_each() -> void:
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""


func after_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	GameSettings._loaded_from = ""
	UiPanel.user_dir = "user://ui_panels"
	UiPanel.forget()


func _shipped() -> Dictionary:
	var out := {}
	for f in DirAccess.get_files_at(UiPanel.SHIPPED_DIR):
		if f.ends_with(".json"):
			out[f.get_basename()] = JSON.parse_string(FileAccess.get_file_as_string("%s/%s" % [UiPanel.SHIPPED_DIR, f]))
	return out


## A panel showing `sections` filled from `model`, in the tree.
func _panel(sections: Array, model: Dictionary, id: String = "t") -> UiPanel:
	var p := UiPanel.new()
	add_child_autofree(p)
	p.show_model({"id": id, "sections": sections}, model)
	return p


func _heard(p: UiPanel) -> Array:
	var got := []
	p.action_invoked.connect(func(a: String, args: Array) -> void: got.append([a, args]))
	return got


func test_shipped_specs_are_valid() -> void:
	var specs := _shipped()
	for id in ["hex_card", "reserves", "squad_card"]:
		assert_has(specs, id)
	for id: String in specs:
		assert_eq(UiPanel.validate(specs[id]), PackedStringArray(), id)


## A shipped spec's words are keys of locales/en.csv, and its styles exist.
func test_shipped_specs_name_real_words_and_styles() -> void:
	var t := UiTheme.build(UiTheme.profile("default"))
	var known := t.get_type_variation_list("Label") + t.get_type_variation_list("Button") + t.get_type_variation_list("Container")
	var specs := _shipped()
	for id: String in specs:
		var named: Array = [specs[id].get("gap", "")]
		for s: Dictionary in UiPanel.sections_of(specs[id]):
			named.append_array([s.get("style", ""), s.get("default_style", ""), s.get("key_style", "")] + (s.get("styles", {}) as Dictionary).values())
			for key: String in [str(s.get("text", "")), str(s.get("tip_text", ""))]:
				if not key.is_empty():
					assert_ne(String(TranslationServer.translate(key)), key, "%s: '%s' is a known text" % [id, key])
		for style: String in named:
			if not style.is_empty():
				assert_has(known, StringName(style), "%s uses %s" % [id, style])


func test_lines_use_tone_styles() -> void:
	var p := UiPanel.build("hex_card", {"lines": [{"text": "A", "tone": "head"}, {"text": "B", "tone": "dim"}, {"text": "C", "tone": "?"}]})
	add_child_autofree(p)
	assert_eq(p.get_child_count(), 3)
	assert_eq((p.get_child(0) as Label).text, "A")
	assert_eq((p.get_child(0) as Label).theme_type_variation, &"CardAccentLabel")
	assert_eq((p.get_child(1) as Label).theme_type_variation, &"CaptionDimLabel")
	assert_eq((p.get_child(2) as Label).theme_type_variation, &"CaptionLabel")


func test_buttons_emit_action_ids_with_bound_args() -> void:
	var model := {"groups": [{"title": "Cmdr", "squads": [
		{"text": "Send in A", "disabled": false, "commander": 7, "squad": 3},
		{"text": "B: no", "disabled": true, "commander": 7, "squad": 4}]}]}
	var p := UiPanel.build("reserves", model)
	add_child_autofree(p)
	var got := []
	p.action_invoked.connect(func(a: String, args: Array) -> void: got.append([a, args]))
	var buttons := p.find_children("*", "Button", true, false)
	assert_eq(buttons.size(), 2)
	assert_true((buttons[1] as Button).disabled)
	(buttons[0] as Button).pressed.emit()
	(buttons[1] as Button).pressed.emit()
	assert_eq(got, [["send_reserve", [7, 3]]])


func test_show_hides_a_section() -> void:
	var p := UiPanel.new()
	add_child_autofree(p)
	p.show_model({"sections": [{"kind": "label", "text": "x", "show": "on"}]}, {"on": false})
	assert_eq(p.get_child_count(), 0)
	p.show_model({"sections": [{"kind": "label", "text": "x", "show": "on"}]}, {"on": true})
	assert_eq(p.get_child_count(), 1)


func test_bad_specs_are_refused() -> void:
	assert_false(UiPanel.validate({}).is_empty())
	assert_false(UiPanel.validate({"sections": [{"kind": "script"}]}).is_empty())
	assert_false(UiPanel.validate({"sections": [{"kind": "label", "code": "x"}]}).is_empty())
	assert_false(UiPanel.validate({"sections": [{"kind": "button", "text": "x"}]}).is_empty())
	assert_false(UiPanel.validate({"sections": [{"kind": "list", "bind": "a", "each": [{"kind": "nope"}]}]}).is_empty())
	assert_false(UiPanel.validate({"sections": [{"kind": "section", "sections": []}]}).is_empty(), "a section needs an id")
	assert_false(UiPanel.validate({"sections": [], "colour": "red"}).is_empty())


func test_a_players_own_spec_replaces_the_shipped_one_when_it_is_valid() -> void:
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	UiPanel.user_dir = USER_DIR
	var path := USER_DIR + "/reserves.json"
	for case: Array in [["{\"sections\": [{\"kind\": \"label\", \"text\": \"mine\"}]}", "label"], ["{\"sections\": [{\"kind\": \"nope\"}]}", "list"]]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(case[0])
		f.close()
		UiPanel.forget()
		assert_eq(UiPanel.spec("reserves")["sections"][0]["kind"], case[1])
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(USER_DIR)


func test_bar_kv_progress_and_label_tip() -> void:
	var p := UiPanel.new()
	add_child_autofree(p)
	var spec := {"sections": [
		{"kind": "bar", "bind": "b"},
		{"kind": "kv", "bind": "kv", "key_style": "SmallDimLabel", "styles": {"up": "SmallGoodLabel"}},
		{"kind": "progress", "bind": "pr"},
		{"kind": "label", "bind": "t", "style_bind": "st", "tip": "tip"}]}
	p.show_model(spec, {"b": {"name": "Health", "frac": 0.5, "tone": "Good", "text": "x"},
		"kv": {"key": "K:", "values": [{"text": "v", "tone": "up"}]}, "pr": {"frac": 0.0},
		"t": "hi", "st": "SmallLabel", "tip": "tip text"})
	assert_eq(p.get_child_count(), 4)
	assert_eq(((p.get_child(0) as HBoxContainer).get_child(0) as Label).text, "Health")
	assert_eq(((p.get_child(1) as HBoxContainer).get_child(1) as Label).theme_type_variation, &"SmallGoodLabel")
	assert_eq((p.get_child(3) as Label).tooltip_text, "tip text")


func test_meter_draws_segments_and_ticks() -> void:
	var p := UiPanel.new()
	add_child_autofree(p)
	p.show_model({"sections": [{"kind": "meter", "bind": "m"}]}, {"m": {"pool": "morale", "label": "M", "pct": 50.0,
		"floors": [0, 20, 40, 60, 80], "text": "t", "tip": "ledger"}})
	var row := p.get_child(0) as HBoxContainer
	assert_eq(row.tooltip_text, "ledger")
	var bands := row.find_children("*", "Panel", true, false).filter(func(n: Node) -> bool: return n.has_meta(&"band"))
	assert_eq(bands.size(), 5)


func test_a_long_title_never_widens_a_narrow_column() -> void:
	# sw-nlv4.2: "Commander 0: reserves (room for 1 more)" once made the whole
	# side panel 24 px wider than its column, cutting every row's right edge.
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(160, 0)
	add_child_autofree(col)
	var p := UiPanel.build("reserves", {"groups": [{"title": "Commander 0: reserves (room for 1 more squads than before)",
		"squads": [{"text": "Send in a squad with a very long name indeed", "disabled": false, "commander": 1, "squad": 2}]}]})
	col.add_child(p)
	await wait_process_frames(2)
	assert_lte(p.get_combined_minimum_size().x, 160.0)


func test_an_unchanged_model_keeps_the_controls() -> void:
	var sections := [{"kind": "button", "bind": "name", "action": "go"}]
	var spec := {"id": "t", "sections": sections}
	var p := UiPanel.new()
	add_child_autofree(p)
	p.show_model(spec, {"name": "a", "deep": [{"n": 1}]})
	var was := p.get_child(0)
	p.show_model(spec, {"name": "a", "deep": [{"n": 1}]})
	assert_eq(p.get_child(0), was)
	p.show_model({"id": "t", "sections": sections}, {"name": "a"})
	assert_ne(p.get_child(0), was, "another spec builds it again")


## A panel that follows a battle changes many times a second: what is pressed,
## folded or pointed at must outlive that (sw-ln92.27).
func test_a_control_that_does_the_same_stays_as_the_numbers_change() -> void:
	var sections := [{"kind": "label", "bind": "n"},
		{"kind": "section", "id": "more", "text": "More", "folded": true, "sections": [
			{"kind": "button", "bind": "n", "action": "go", "args": ["id"], "disabled": "no"}]}]
	var p := _panel(sections, {"n": "1", "id": 4, "no": false})
	var got := _heard(p)
	var fold := p.get_child(1) as UiFold
	var b := p.control_for("go")
	fold.head().button_down.emit()
	p.show_model(p._spec, {"n": "2", "id": 4, "no": false})
	assert_eq(p.get_child(1), fold)
	assert_eq(p.control_for("go"), b)
	assert_eq([(p.get_child(0) as Label).text, (b as Button).text], ["2", "2"])
	fold.head().pressed.emit()
	p.show_model(p._spec, {"n": "3", "id": 4, "no": false})
	assert_false(fold.is_folded(), "as the player left it")
	(b as Button).pressed.emit()
	assert_eq(got, [["go", [4]]], "once")
	p.show_model(p._spec, {"n": "3", "id": 5, "no": false})
	assert_ne(p.control_for("go"), b, "it does something else now")
	p.show_model(p._spec, {"n": "3", "id": 5, "no": true})
	assert_true((p.control_for("go") as Button).disabled)


func test_a_toggle_shows_what_the_model_says_not_that_it_was_pressed() -> void:
	var p := _panel([{"kind": "button", "bind": "name", "on": "chosen", "action": "choose", "args": ["id"]}], {"name": "a", "chosen": false, "id": 4})
	var got := _heard(p)
	var b := p.get_child(0) as Button
	assert_true(b.toggle_mode)
	b.button_pressed = true
	b.pressed.emit()
	await wait_process_frames(2)
	assert_eq(got, [["choose", [4]]])
	assert_false(b.button_pressed, "the order may have been refused")


func test_a_disabled_control_says_why_and_a_lock_stops_orders_only() -> void:
	var sections := [
		{"kind": "button", "text": "Buy", "disabled": "why", "action": "buy", "tip_text": "Pays now"},
		{"kind": "button", "text": "Look", "action": "look", "inspect": true, "tip_text": "Shows it"},
		{"kind": "check", "text": "Lead", "on": "lead", "action": "lead"},
		{"kind": "pick", "bind": "all", "value": "now", "action": "pick"}]
	var spec := {"id": "t", "sections": sections}
	var model := {"why": "too expensive", "lead": true, "all": [{"text": "One", "value": 1}], "now": 1}
	var p := UiPanel.new()
	add_child_autofree(p)
	p.show_model(spec, model)
	var buy := p.control_for("buy") as Button
	assert_true(buy.disabled)
	assert_eq(buy.tooltip_text, "too expensive")
	assert_false((p.control_for("lead") as BaseButton).disabled)
	p.locked_reason = "Available in Planning"
	p.show_model(spec, model)
	for c in p.controls():
		var looks := str(c.get_meta(&"action")) == "look"
		assert_eq((c as BaseButton).disabled, not looks, str(c.get_meta(&"action")))
		assert_eq(c.tooltip_text, "Shows it" if looks else "Available in Planning")


func test_checks_and_dropdowns_add_what_was_chosen() -> void:
	var p := _panel([
		{"kind": "check", "text": "Lead", "on": "lead", "action": "lead", "args": ["id"]},
		{"kind": "pick", "bind": "all", "value": "now", "action": "pick", "args": ["id"]}],
		{"id": 7, "lead": true, "all": [{"text": "One", "value": "a"}, {"text": "Two", "value": "b"}], "now": "b"})
	var got := _heard(p)
	var pick := p.get_child(1) as OptionButton
	assert_eq(pick.selected, 1, "the value in the model is shown")
	pick.item_selected.emit(0)
	(p.get_child(0) as CheckBox).button_pressed = false
	assert_eq(got, [["pick", [7, "a"]], ["lead", [7, false]]])
	await wait_process_frames(2)
	assert_true((p.get_child(0) as CheckBox).button_pressed, "until the model changes")


func test_chips_are_toggles_with_their_words_in_the_tooltip() -> void:
	var p := _panel([{"kind": "chips", "bind": "army", "action": "toggle", "args": ["id"]}], {"army": [
		{"id": 3, "picture": "rifle_squad", "name": "Rifle squad", "frac": 0.8, "on": true, "tip": "Rifle squad, 4 of 5"},
		{"id": 4, "picture": "no_such_squad", "name": "Civilian group", "frac": 1.0, "on": false, "tip": "Civilians"}]})
	var got := _heard(p)
	var chips := p.controls()
	assert_eq(chips.size(), 2)
	assert_true((chips[0] as Button).button_pressed)
	assert_eq(chips[0].tooltip_text, "Rifle squad, 4 of 5")
	(chips[1] as Button).pressed.emit()
	assert_eq(got, [["toggle", [4]]])
	assert_eq(UiIcon.initials("Civilian group"), "CG", "what has no picture shows its initials")


func test_a_section_stays_as_the_player_left_it() -> void:
	var sections := [{"kind": "section", "id": "army", "text": "Army", "note": "n", "folded": true, "sections": [{"kind": "label", "text": "x"}]}]
	var p := UiPanel.new()
	p.remember = true
	add_child_autofree(p)
	p.show_model({"id": "t", "sections": sections}, {"n": "2 of 6"})
	var f := p.get_child(0) as UiFold
	assert_true(f.is_folded(), "as the spec says at first")
	f.head().pressed.emit()
	assert_false(f.is_folded())
	p.show_model({"id": "t", "sections": sections}, {"n": "3 of 6"})
	assert_false((p.get_child(0) as UiFold).is_folded(), "through a rebuild")
	GameSettings._loaded_from = ""  # a new session
	var again := UiPanel.new()
	again.remember = true
	add_child_autofree(again)
	again.show_model({"id": "t", "sections": sections}, {"n": "2 of 6"})
	assert_false((again.get_child(0) as UiFold).is_folded(), "and the next session")


func test_the_keyboard_stays_on_the_same_control_through_a_rebuild() -> void:
	var sections := [{"kind": "list", "bind": "rows", "each": [{"kind": "button", "bind": "name", "action": "go", "args": ["id"]}]}]
	var p := _panel(sections, {"rows": [{"name": "a", "id": 1}, {"name": "b", "id": 2}]})
	p.control_for("go", [2]).grab_focus()
	p.show_model({"id": "t", "sections": sections}, {"rows": [{"name": "c", "id": 3}, {"name": "a", "id": 1}, {"name": "b!", "id": 2}]})
	assert_true(p.control_for("go", [2]).has_focus())


func test_hovering_is_told_and_ends_with_the_control() -> void:
	var sections := [{"kind": "button", "text": "Site", "action": "select", "args": ["id"], "hover": "point"}]
	var p := _panel(sections, {"id": 5})
	var got := _heard(p)
	p.get_child(0).emit_signal("mouse_entered")
	assert_eq(got, [["point", [5, true]]])
	p.show_model({"id": "t", "sections": sections}, {"id": 6})
	assert_eq(got.back(), ["point", [5, false]], "a control that goes stops pointing")
	p.point_at("select", [6])
	assert_true(p.is_lit("select", [6]), "and the map can point at one here")
	assert_eq((p.get_child(0) as Control).modulate, UiPanel.LIT)
	p.point_at()
	assert_eq((p.get_child(0) as Control).modulate, Color.WHITE)
