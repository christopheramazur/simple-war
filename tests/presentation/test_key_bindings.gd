extends GutTest
## Rebinding keys (sw-ll4.10, GDD 08 §8.6): KeyBindings saves one key per
## action, contexts built later and open ones both use it, and the Controls
## tab's KeyRebindList captures a key, offers swaps and refuses fixed keys.

const KEYS := "user://test_keys_rebinding.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(KEYS)
	KeyBindings.path = KEYS
	KeyBindings._loaded_from = ""


func after_all() -> void:
	DirAccess.remove_absolute(KEYS)
	KeyBindings.path = "user://keys.cfg"
	KeyBindings._loaded_from = ""


func _press(k: Key, shift: bool = false) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	e.shift_pressed = shift
	return e


func test_a_saved_key_replaces_the_primary_key_of_contexts_built_later() -> void:
	assert_eq(DefaultKeys.war_room().text_of(&"follow"), "F")
	assert_eq(KeyBindings.set_key("War room", &"follow", GuideKeys.key(KEY_G)), "")
	var k := DefaultKeys.war_room()
	assert_eq(k.text_of(&"follow"), "G")
	assert_true(KeyBindings.is_rebound("War room", &"follow"))
	KeyBindings._loaded_from = ""
	assert_eq(DefaultKeys.war_room().text_of(&"follow"), "G", "kept in the file")
	KeyBindings.set_key("Replay viewer", &"replay_faster", GuideKeys.key(KEY_X))
	var faster: Array = DefaultKeys.replay().keys[&"replay_faster"]
	assert_eq(faster.map(func(i: GUIDEInputKey) -> Key: return i.key), [KEY_X, KEY_KP_ADD], "the second key stays")


func test_a_bare_key_keeps_allowing_extra_modifiers() -> void:
	KeyBindings.set_key("War room", &"end_turn", GuideKeys.key(KEY_ENTER))
	var k: GUIDEInputKey = DefaultKeys.war_room().keys[&"end_turn"][0]
	assert_eq(k.key, KEY_ENTER)
	assert_true(k.allow_additional_modifiers, "Shift+Enter still ends the turn, as Shift+Space did")
	KeyBindings.set_key("War room", &"end_turn", GuideKeys.key(KEY_ENTER, true))
	k = DefaultKeys.war_room().keys[&"end_turn"][0]
	assert_false(k.allow_additional_modifiers, "a chord needs exactly its modifiers")


func test_open_contexts_rebind_at_once() -> void:
	var k := DefaultKeys.war_room()
	var p := PlanningInput.new()
	add_child_autofree(p)
	KeyBindings.set_key("War room", &"follow", GuideKeys.key(KEY_J))
	KeyBindings.set_key("Planning", &"hold", GuideKeys.key(KEY_K))
	assert_eq(k.text_of(&"follow"), "J", "help text follows")
	var bound: Array = []
	for m: GUIDEActionMapping in k.context.mappings:
		if m.action.name == &"follow":
			bound.append((m.input_mappings[0].input as GUIDEInputKey).key)
	assert_eq(bound, [KEY_J], "the mapping GUIDE reads is rebound")
	for m: GUIDEActionMapping in p.context.mappings:
		if m.action.name == &"hold":
			assert_eq((m.input_mappings[0].input as GUIDEInputKey).key, KEY_K)
			assert_true(m.input_mappings[1].input is GUIDEInputJoyButton, "the pad button stays")
	KeyBindings.reset_all()
	assert_eq(k.text_of(&"follow"), "F")


## A text says which action it means; the player reads their own key.
func test_a_text_names_the_key_the_player_has() -> void:
	var k := DefaultKeys.war_room()
	assert_eq(KeyBindings.fill("End turn ({key.end_turn}), {key.cancel}: {n} left"), "End turn (Space), Esc: {n} left", "other fields stay")
	KeyBindings.set_key("War room", &"end_turn", GuideKeys.key(KEY_ENTER))
	assert_eq(KeyBindings.fill("End turn ({key.end_turn})"), "End turn (Enter)")
	assert_eq(KeyBindings.key_of(&"replay_toggle"), "", "that screen is not open")
	assert_eq(KeyBindings.fill("Pause ({key.replay_toggle})"), "Pause (no key)")
	assert_eq(k.text_of(&"next_squad"), "]", "a key's sign, not its engine name")


## A text that spelled a key out would be wrong for whoever changed it: it
## names the action instead ({key.next_player}). The word table is checked by
## test_ui_strings; this reads the scripts.
func test_no_script_spells_out_a_key() -> void:
	var spelled := RegEx.create_from_string("\"[^\"]*\\((?:[A-Z]|Esc|Space|Tab|Enter|F[0-9]+)(?:\\)|:)[^\"]*\"")
	var dirs: Array[String] = ["res://src/presentation"]
	var read := 0
	while not dirs.is_empty():
		var dir: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(dir):
			if sub not in ["mocks", "capture"]:
				dirs.append(dir.path_join(sub))
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() != "gd":
				continue
			read += 1
			for line in FileAccess.get_file_as_string(dir.path_join(file)).split("\n"):
				if not line.strip_edges().begins_with("#"):
					assert_null(spelled.search(line), "%s: %s" % [file, line.strip_edges()])
	assert_gt(read, 100, "the scripts were found")


func test_escape_and_lone_modifiers_are_not_keys() -> void:
	assert_ne(KeyBindings.set_key("War room", &"follow", GuideKeys.key(KEY_ESCAPE)), "")
	assert_false(KeyBindings.is_rebound("War room", &"follow"))
	assert_null(KeyBindings.from_event(_press(KEY_SHIFT, true)))
	var k := KeyBindings.from_event(_press(KEY_T, true))
	assert_eq(GuideKeys.key_text(k), "Shift+T")


func _list() -> KeyRebindList:
	var l := KeyRebindList.new()
	add_child_autofree(l)
	return l


func test_the_list_captures_the_next_key() -> void:
	var l := _list()
	var e := l.entry("War room", &"follow")
	assert_false(e.is_empty())
	assert_eq((e.button as Button).text, "F")
	assert_true((e.reset as Button).disabled)
	(e.button as Button).pressed.emit()
	assert_eq((e.button as Button).text, tr("options.keys.press"))
	l._input(_press(KEY_SHIFT, true))
	assert_false(l.capturing.is_empty(), "a lone modifier waits for the key")
	l._input(_press(KEY_U))
	assert_true(l.capturing.is_empty())
	assert_eq((e.button as Button).text, "U")
	assert_false((e.reset as Button).disabled)
	(e.reset as Button).pressed.emit()
	assert_eq((e.button as Button).text, "F")


func test_escape_cancels_a_capture() -> void:
	var l := _list()
	var e := l.entry("War room", &"follow")
	l.begin_capture(e)
	l._input(_press(KEY_ESCAPE))
	assert_true(l.capturing.is_empty())
	assert_false(KeyBindings.is_rebound("War room", &"follow"))


func test_a_key_another_action_has_is_offered_as_a_swap() -> void:
	var l := _list()
	var follow := l.entry("War room", &"follow")
	# H is planning's Hold, on together with the war room's keys.
	l.choose(follow, GuideKeys.key(KEY_H))
	assert_false(l.offer.is_empty(), "a swap is offered")
	assert_false(KeyBindings.is_rebound("War room", &"follow"), "nothing changes before the answer")
	l.accept_offer()
	assert_eq(GuideKeys.key_text(KeyRebindList.key_of(follow)), "H")
	assert_eq(GuideKeys.key_text(KeyRebindList.key_of(l.entry("Planning", &"hold"))), "F", "Hold takes Follow's old key")


func test_a_fixed_key_is_refused() -> void:
	var l := _list()
	var follow := l.entry("War room", &"follow")
	assert_true(l.entry("Planning", &"recall_group_1").is_empty(), "control groups are not listed")
	l.choose(follow, GuideKeys.key(KEY_1))
	assert_true(l.offer.is_empty(), "no swap with a fixed key")
	assert_false(KeyBindings.is_rebound("War room", &"follow"))
	l.choose(follow, GuideKeys.key(KEY_H))
	l.cancel()
	assert_false(KeyBindings.is_rebound("Planning", &"hold"), "cancel drops the swap")


func test_keys_on_other_screens_do_not_clash() -> void:
	var l := _list()
	# The arena's keys are never on together with the war room's.
	l.choose(l.entry("War room", &"follow"), GuideKeys.key(KEY_M))
	assert_true(l.offer.is_empty())
	assert_eq(GuideKeys.key_text(KeyRebindList.key_of(l.entry("War room", &"follow"))), "M", "M is the arena's Move, a different screen")


func test_the_options_controls_tab_lists_the_keys() -> void:
	var s := Control.new()
	s.size = Vector2(1280, 720)
	add_child_autofree(s)
	var o := OptionsScreen.open_over(s)
	o.show_tab(1)
	assert_not_null(o.keys)
	assert_true(o.keys.is_visible_in_tree())
	assert_not_null(o.find_child("Key_war_room_end_turn", true, false))
	o.keys.choose(o.keys.entry("War room", &"follow"), GuideKeys.key(KEY_G))
	var found := false
	for c in o.keys.get_parent().get_children():
		if c.is_in_group(&"controls_help") and c is Label and (c as Label).text.contains("G: follow the selected commander"):
			found = true
	assert_true(found, "the help under the keys names the new key")


## The gamepad buttons a context's action is mapped to (sw-ll4.31).
func _mapped_pads(k: GuideKeys, action: StringName) -> Array:
	var out: Array = []
	for m: GUIDEActionMapping in k.context.mappings:
		if m.action.name == action:
			for im: GUIDEInputMapping in m.input_mappings:
				if im.input is GUIDEInputJoyButton:
					out.append((im.input as GUIDEInputJoyButton).button)
	return out


func _pad(b: JoyButton) -> InputEventJoypadButton:
	var j := InputEventJoypadButton.new()
	j.button_index = b
	j.pressed = true
	return j


func test_a_saved_gamepad_button_replaces_the_pad_button() -> void:
	assert_eq(_mapped_pads(DefaultKeys.war_room(), &"follow"), [JOY_BUTTON_Y])
	assert_eq(KeyBindings.set_pad("War room", &"follow", JOY_BUTTON_X), "")
	var k := DefaultKeys.war_room()
	assert_eq(_mapped_pads(k, &"follow"), [JOY_BUTTON_X], "the mapping GUIDE reads is rebound")
	assert_eq((k.pads[&"follow"][0] as GUIDEInputJoyButton).button, JOY_BUTTON_X, "the help reads it too")
	assert_eq(k.text_of(&"follow"), "F", "the keyboard key stays")
	assert_true(KeyBindings.is_rebound("War room", &"follow"))
	KeyBindings._loaded_from = ""
	assert_eq(_mapped_pads(DefaultKeys.war_room(), &"follow"), [JOY_BUTTON_X], "kept in the file")


func test_open_contexts_rebind_their_gamepad_button_at_once() -> void:
	var k := DefaultKeys.war_room()
	KeyBindings.set_pad("War room", &"follow", JOY_BUTTON_X)
	assert_eq(_mapped_pads(k, &"follow"), [JOY_BUTTON_X])
	assert_eq(k.pad_text_of(&"follow"), GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_X)), "the help names the new button")
	KeyBindings.reset("War room", &"follow")
	assert_eq(_mapped_pads(k, &"follow"), [JOY_BUTTON_Y], "reset puts the default back")


func test_keyboard_and_gamepad_saves_keep_each_other() -> void:
	KeyBindings.set_pad("War room", &"follow", JOY_BUTTON_X)
	KeyBindings.set_key("War room", &"follow", GuideKeys.key(KEY_G))
	assert_eq(_mapped_pads(DefaultKeys.war_room(), &"follow"), [JOY_BUTTON_X], "a key change keeps the button")
	assert_eq(DefaultKeys.war_room().text_of(&"follow"), "G")
	assert_eq(KeyBindings.set_pad("War room", &"follow", JOY_BUTTON_X), "")


func test_the_east_button_can_never_be_bound() -> void:
	assert_true(KeyBindings.pad_reserved(JOY_BUTTON_B))
	assert_ne(KeyBindings.set_pad("War room", &"follow", JOY_BUTTON_B), "", "refused")
	assert_false(KeyBindings.is_rebound("War room", &"follow"))


func test_a_gamepad_button_another_action_has_is_offered_as_a_swap() -> void:
	var l := _list()
	var follow := l.entry("War room", &"follow")
	# Next commander without orders has the paddle 4 button on the pad.
	l.choose(follow, GuideKeys.pad(JOY_BUTTON_PADDLE4))
	assert_false(l.offer.is_empty(), "a pad swap is offered")
	assert_eq(l.offer.slot, "pad")
	assert_false(KeyBindings.is_rebound("War room", &"follow"), "nothing changes before the answer")
	l.accept_offer()
	assert_eq(KeyRebindList.pad_of(follow).button, JOY_BUTTON_PADDLE4)
	assert_eq(KeyRebindList.pad_of(l.entry("War room", &"next_idle")).button, JOY_BUTTON_Y, "the other takes the old button")
	assert_eq(KeyRebindList.key_of(follow).key, KEY_F, "the keyboard key is untouched")


func test_the_list_captures_the_next_gamepad_button() -> void:
	var l := _list()
	var e := l.entry("War room", &"follow")
	var p := e.pad_button as Button
	assert_eq(p.text, GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_Y)))
	p.pressed.emit()
	assert_eq(p.text, tr("options.keys.press_pad"))
	assert_eq(l.capturing_slot, "pad")
	l._input(_press(KEY_U))
	assert_false(l.capturing.is_empty(), "a key press does not answer a gamepad capture")
	# X is planning's Ability menu on the pad, so it is offered as a swap first.
	l._input(_pad(JOY_BUTTON_X))
	assert_true(l.capturing.is_empty())
	assert_eq(l.offer.slot, "pad")
	assert_eq(p.text, GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_Y)), "nothing changes before the answer")
	l.accept_offer()
	assert_eq(p.text, GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_X)))
	assert_eq(KeyRebindList.pad_of(l.entry("Planning", &"abilities")).button, JOY_BUTTON_Y, "Ability menu takes Follow's old button")
	assert_eq((e.button as Button).text, "F", "the key column is unchanged")


func test_stick_only_actions_show_their_stick_and_no_pad_button() -> void:
	var l := _list()
	var pan := l.entry("War room", &"pan_left")
	assert_null(pan.pad_button, "a stick cannot be rebound")
	assert_eq(pan.pad_static, "Left stick left")
	var move := l.entry("Creature Arena", &"arena_move")
	assert_false(move.is_empty(), "the arena's Move is listed")
	assert_null(move.pad_button, "an action with no gamepad button has no pad button")
	assert_eq(move.pad_static, "", "and no stick text either")
	l.begin_capture(l.entry("War room", &"follow"), "pad")
	l._input(_pad(JOY_BUTTON_B))
	assert_true(l.capturing.is_empty(), "the East button cancels a gamepad capture")
	assert_false(KeyBindings.is_rebound("War room", &"follow"))
