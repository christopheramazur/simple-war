extends GutTest
## The options screen's tabs, help line, display revert prompt, UI-scale
## clamp and themes folder button (sw-nlv4.8, GDD 08 §8.2, §8.5, §8.6).

const SETTINGS := "user://test_settings_options_tabs.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	UiTheme.apply(get_window())


func _open() -> OptionsScreen:
	var s := Control.new()
	s.size = Vector2(1280, 720)
	add_child_autofree(s)
	return OptionsScreen.open_over(s)


func test_settings_are_grouped_in_tabs_with_the_common_one_first() -> void:
	var o := _open()
	var bar := o.find_child("Tabs", true, false) as TabBar
	assert_not_null(bar)
	var titles: Array = []
	for i in bar.tab_count:
		titles.append(bar.get_tab_title(i))
	assert_eq(titles, ["Gameplay", "Controls", "Display", "Sound", "Interface", "Accessibility"],
		"Language is left out while English is the only language")
	assert_true(o.find_child("Turn", true, false).is_visible_in_tree(), "Gameplay shows first")
	assert_false(o.find_child("Mode", true, false).is_visible_in_tree())
	o.show_tab(2)
	assert_true(o.find_child("Mode", true, false).is_visible_in_tree())
	assert_false(o.find_child("Turn", true, false).is_visible_in_tree())
	var close := o.find_child("Close", true, false) as Button
	var scroll := o.find_child("Scroll", true, false) as ScrollContainer
	assert_false(scroll.is_ancestor_of(bar), "the tab bar is pinned, not scrolled")
	assert_false(scroll.is_ancestor_of(close), "so is Close")


func test_the_help_line_describes_the_focused_or_pointed_setting() -> void:
	var o := _open()
	assert_eq(o.help_text(), tr("options.help.default"))
	o.show_tab(2)
	var vsync := o.find_child("VSync", true, false) as CheckBox
	vsync.focus_entered.emit()
	assert_eq(o.help_text(), tr("options.help.vsync"))
	var fps := o.find_child("MaxFps", true, false) as OptionButton
	fps.mouse_entered.emit()
	assert_eq(o.help_text(), tr("options.help.frame_limit"))
	assert_false(o.help_text().is_empty())
	var help := o.find_child("Help", true, false) as Label
	assert_false((o.find_child("Scroll", true, false) as ScrollContainer).is_ancestor_of(help), "the help line stays in view")


func test_a_display_change_asks_to_keep_it_and_reverts_by_default() -> void:
	GameSettings.set_value("display_revert_seconds", 3.0)
	var o := _open()
	var scale := o.find_child("Scale", true, false) as OptionButton
	var prompt := o.find_child("KeepPrompt", true, false) as Control
	assert_false(prompt.visible)
	scale.item_selected.emit(GameSettings.UI_SCALES.find(1.25))
	assert_eq(float(GameSettings.value("ui_scale")), 1.25, "it applies at once")
	assert_true(o.asking())
	assert_true(prompt.visible)
	assert_eq(o.seconds_left(), 3)
	assert_true((o.find_child("Revert", true, false) as Button).has_focus(), "Revert is the default")
	o.tick()
	o.tick()
	assert_eq(float(GameSettings.value("ui_scale")), 1.25)
	o.tick()
	assert_false(o.asking(), "the countdown ran out")
	assert_eq(float(GameSettings.value("ui_scale")), 1.0, "and put the scale back")
	assert_false(prompt.visible)
	assert_eq(scale.get_item_text(scale.selected), "100%")
	get_window().content_scale_factor = 1.0


func test_keep_keeps_and_closing_unanswered_reverts() -> void:
	var o := _open()
	var mode := o.find_child("Mode", true, false) as OptionButton
	mode.item_selected.emit(1)
	assert_true(o.asking())
	o.keep()
	assert_false(o.asking())
	assert_eq(GameSettings.value("window_mode"), "borderless")
	mode.item_selected.emit(0)
	var size := o.find_child("Size", true, false) as OptionButton
	size.item_selected.emit(0)
	assert_eq(GameSettings.value("window_mode"), "windowed")
	o.close()
	assert_eq(GameSettings.value("window_mode"), "borderless", "both changes since the last answer revert together")


func test_the_untimed_prompt_waits_for_an_answer() -> void:
	GameSettings.set_value("display_revert_seconds", 0.0)
	var o := _open()
	(o.find_child("Mode", true, false) as OptionButton).item_selected.emit(2)
	assert_true(o.asking())
	for i in 100:
		o.tick()
	assert_true(o.asking(), "no countdown")
	assert_eq(GameSettings.value("window_mode"), "fullscreen")
	o.revert()
	assert_eq(GameSettings.value("window_mode"), "windowed")


func test_safe_settings_apply_without_asking() -> void:
	var o := _open()
	(o.find_child("Turn", true, false) as OptionButton).item_selected.emit(0)
	(o.find_child("TooltipDelay", true, false) as OptionButton).item_selected.emit(0)
	assert_false(o.asking())
	assert_eq(float(GameSettings.value("turn_seconds")), 0.0)
	assert_eq(float(GameSettings.value("tooltip_delay")), 0.0)


func test_the_arena_speed_applies_at_once_and_is_saved() -> void:
	var o := _open()
	var pick := o.find_child("ArenaSpeed", true, false) as OptionButton
	assert_not_null(pick, "the Gameplay tab has the arena playback speed")
	pick.item_selected.emit(3)
	assert_false(o.asking(), "a playback speed needs no confirmation")
	assert_eq(float(GameSettings.value("arena_speed")), 2.0)
	GameSettings._loaded_from = ""
	assert_eq(float(GameSettings.value("arena_speed")), 2.0, "read back from user settings")


func test_ui_scales_that_leave_too_little_room_are_greyed_with_the_reason() -> void:
	assert_true(GameSettings.scale_fits(1.5, Vector2i(1280, 720)), "150% at 720p is the largest supported (GDD 08 §8.2)")
	assert_false(GameSettings.scale_fits(2.0, Vector2i(1280, 720)))
	assert_false(GameSettings.scale_fits(2.0, Vector2i(1600, 900)))
	assert_true(GameSettings.scale_fits(2.0, Vector2i(1920, 1080)), "200% needs 1920x1080")
	var o := _open()
	var scale := o.find_child("Scale", true, false) as OptionButton
	var big := GameSettings.UI_SCALES.find(2.0)
	assert_true(scale.is_item_disabled(big))
	assert_string_contains(scale.get_item_tooltip(big), "853 × 480")
	assert_false(scale.is_item_disabled(GameSettings.UI_SCALES.find(1.5)))
	o.close()
	# At 200% in a 1920x1080 window, smaller window sizes are greyed out in turn.
	GameSettings.set_value("width", 1920)
	GameSettings.set_value("height", 1080)
	GameSettings.set_value("ui_scale", 2.0)
	var o2 := _open()
	var scale2 := o2.find_child("Scale", true, false) as OptionButton
	assert_false(scale2.is_item_disabled(big))
	var size := o2.find_child("Size", true, false) as OptionButton
	for i in size.item_count:
		var t := size.get_item_text(i)
		if t == "1280 × 720" or t == "1600 × 900":
			assert_true(size.is_item_disabled(i), t)
			assert_false(size.get_item_tooltip(i).is_empty(), "with the reason")
		elif t == "1920 × 1080":
			assert_false(size.is_item_disabled(i))


func test_the_themes_folder_is_a_button_not_a_path() -> void:
	var o := _open()
	var folder := o.find_child("ThemesFolder", true, false) as Button
	assert_not_null(folder)
	assert_eq(folder.text, "Open themes folder")
	assert_string_contains(folder.tooltip_text, "ui_themes", "the path is still there on hover")
	for l: Label in o.find_children("*", "Label", true, false):
		assert_false(l.text.contains("app_userdata"), "no raw user path at rest: %s" % l.text)


func test_toggled_on_and_focus_look_different() -> void:
	var t := UiTheme.build(UiTheme.profile("default"))
	var focus := t.get_stylebox("focus", "Button") as StyleBoxFlat
	var pressed := t.get_stylebox("pressed", "Button") as StyleBoxFlat
	assert_ne(pressed.border_color, focus.border_color)
	assert_ne(pressed.border_width_bottom, pressed.border_width_top, "a pressed button has a heavier bottom edge")
	var check_on := t.get_stylebox("pressed", "CheckBox") as StyleBoxFlat
	assert_eq(check_on.border_width_top, 0, "a ticked box shows its tick, not an outline")
	assert_gt((t.get_stylebox("focus", "CheckBox") as StyleBoxFlat).border_width_top, 0)
	var tab_on := t.get_stylebox("tab_selected", "TabBar") as StyleBoxFlat
	assert_eq(tab_on.border_width_left, 0, "the selected tab is marked on top only, unlike the focus ring")


func test_the_untimed_assist_is_an_accessibility_row_that_saves_for_the_next_match() -> void:
	var o := _open()
	o.show_tab(OptionsScreen.TABS.find("accessibility"))
	var box := o.find_child("Untimed", true, false) as CheckBox
	assert_not_null(box, "the Accessibility tab has the untimed assist")
	assert_true(box.is_visible_in_tree())
	assert_false(GameSettings.clock_config().untimed, "timed by default")
	box.toggled.emit(true)
	assert_true(bool(GameSettings.value("untimed")), "saved")
	assert_true(GameSettings.clock_config().untimed, "the next match starts untimed")
	box.toggled.emit(false)
	assert_false(GameSettings.clock_config().untimed)


## Everything on the dialog that says something when it is pointed at.
func _pointed_at(o: OptionsScreen) -> Array[Control]:
	var out: Array[Control] = []
	for c: Control in o.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c.mouse_entered.get_connections().size() > 0 or c.focus_entered.get_connections().size() > 0):
			out.append(c)
	return out


func _panel_rect(o: OptionsScreen) -> Rect2:
	return o._panel.get_global_rect()


## The dialog keeps its size and place whatever is pointed at, whichever tab
## shows, while it asks to keep a display change and while it waits for a key
## (sw-mv0m.1).
func test_the_dialog_never_changes_size() -> void:
	for view: Vector2 in [Vector2(1280, 720), Vector2(853, 480)]:
		var s := Control.new()
		s.size = view
		add_child_autofree(s)
		var o := OptionsScreen.open_over(s)
		await wait_process_frames(3)
		var was := _panel_rect(o)
		var moved := {}
		for i in o._pages.size():
			o.show_tab(i)
			await wait_process_frames(2)
			if _panel_rect(o) != was:
				moved["tab %s" % o._pages[i].name] = _panel_rect(o)
			for c in _pointed_at(o):
				c.mouse_entered.emit()
				await wait_process_frames(1)
				if _panel_rect(o) != was:
					moved["%s: %s" % [c.name, o.help_text()]] = _panel_rect(o)
				c.mouse_exited.emit()
		o.show_tab(OptionsScreen.TABS.find("display"))
		(o.find_child("Scale", true, false) as OptionButton).item_selected.emit(1)
		await wait_process_frames(2)
		if _panel_rect(o) != was:
			moved["keep prompt"] = _panel_rect(o)
		o.revert()
		o.show_tab(OptionsScreen.TABS.find("controls"))
		var e: Dictionary = o.keys.groups[0][1][0]
		o.keys.begin_capture(e)
		await wait_process_frames(2)
		if _panel_rect(o) != was:
			moved["waiting for a key"] = _panel_rect(o)
		o.keys.cancel()
		assert_true(moved.is_empty(), "%s: %s, but %s" % [view, was, "\n".join(moved.keys().map(func(k: String) -> String: return "%s -> %s" % [k, moved[k]]))])
		o.close()
