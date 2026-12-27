extends GutTest
## Live UI editing (sw-iqz6.5): a panel spec, a style and a layout changed on
## disk change the running war room without a restart and keep the selection;
## a broken file keeps the last good look and is reported; a screenshot
## request is answered with an image and the panel rectangles; a remark keeps
## the panel, its file and a picture. The tables are copied to user:// so the
## shipped ones are never touched.

const COPY := "user://test_ui_live/ui"
const OUT := "user://test_ui_live/out"

var _saved := {}
var _live: UiLive
var _room: WarRoom


func before_each() -> void:
	_wipe("user://test_ui_live")
	_copy("res://data/ui/panels", COPY + "/panels")
	_copy("res://data/ui/layouts", COPY + "/layouts")
	DirAccess.make_dir_recursive_absolute(COPY)
	DirAccess.copy_absolute("res://data/ui/styles.json", COPY + "/styles.json")
	DirAccess.make_dir_recursive_absolute("user://test_ui_live/none")
	_saved = {"panel_shipped": UiPanel.shipped_dir, "panel_user": UiPanel.user_dir,
		"layout_shipped": UiLayout.shipped_dir, "layout_user": UiLayout.user_dir,
		"styles": UiTheme.styles_path, "theme": get_window().theme}
	UiPanel.shipped_dir = COPY + "/panels"
	UiPanel.user_dir = "user://test_ui_live/none"
	UiLayout.shipped_dir = COPY + "/layouts"
	UiLayout.user_dir = "user://test_ui_live/none"
	UiTheme.styles_path = COPY + "/styles.json"
	_forget()
	UiTheme.apply(get_window(), UiTheme.DEFAULT_ID)
	_room = load("res://src/presentation/angelfall/angelfall.tscn").instantiate()
	_room.use_settings = false
	add_child_autofree(_room)
	_room.contexts.select_commander(_room.driver.session.state.commanders.ids()[0])
	_room._refresh()
	_live = UiLive.new()
	_live.forced = true
	_live.roots = PackedStringArray([COPY])
	_live.dir = OUT
	add_child_autofree(_live)


func after_each() -> void:
	UiPanel.shipped_dir = _saved["panel_shipped"]
	UiPanel.user_dir = _saved["panel_user"]
	UiLayout.shipped_dir = _saved["layout_shipped"]
	UiLayout.user_dir = _saved["layout_user"]
	UiTheme.styles_path = _saved["styles"]
	_forget()
	get_window().theme = _saved["theme"]


func _forget() -> void:
	UiTheme.forget()
	UiPanel.forget()


func _selected() -> int:
	return _room.contexts.selected


func _heading_styles() -> PackedStringArray:
	var out := PackedStringArray()
	for n: Node in _room._selection.find_children("*", "Control", true, false):
		out.append(String((n as Control).theme_type_variation))
	return out


func _edit(path: String, old: String, new: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	assert_string_contains(text, old, "the copy has what the test changes")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text.replace(old, new))
	f.close()


func _margin() -> float:
	return get_window().theme.get_stylebox("panel", "FramePanel").content_margin_left


func test_off_by_default_and_in_exports() -> void:
	assert_false(UiLive.wanted(PackedStringArray(), true), "no argument")
	assert_false(UiLive.wanted(PackedStringArray(["--ui-live"]), false), "an export lacks the editor feature")
	assert_true(UiLive.wanted(PackedStringArray(["--ui-live"]), true))
	var idle := UiLive.new()
	add_child_autofree(idle)
	await get_tree().process_frame
	assert_false(is_instance_valid(idle) and idle.is_inside_tree(), "without the argument it removes itself")


func test_the_autoload_is_registered() -> void:
	assert_eq(str(ProjectSettings.get_setting("autoload/UiLiveMode", "")), "*res://src/presentation/ui/ui_live.gd",
		"--ui-live needs the autoload; without the flag it frees itself")


func test_a_panel_spec_changed_on_disk_redraws_the_panel_and_keeps_the_selection() -> void:
	var who := _selected()
	assert_true("CardHeadLabel" in _heading_styles(), str(_heading_styles()))
	_edit(COPY + "/panels/selection_commander.json", "\"CardHeadLabel\"", "\"HudLabel\"")
	var changed := _live.poll()
	assert_eq(changed.size(), 1, str(changed))
	assert_true(_live.errors.is_empty(), str(_live.errors))
	assert_true("HudLabel" in _heading_styles(), str(_heading_styles()))
	assert_false("CardHeadLabel" in _heading_styles())
	assert_eq(_selected(), who, "the selection stays")


func test_a_style_changed_on_disk_restyles_the_window() -> void:
	assert_eq(_margin(), 10.0)
	_edit(COPY + "/styles.json", "\"margin\": [10, 4, 8, 10], \"radius\": 4, \"shadow\": 8", "\"margin\": [22, 4, 8, 10], \"radius\": 4, \"shadow\": 8")
	_live.poll()
	assert_true(_live.errors.is_empty(), str(_live.errors))
	assert_eq(_margin(), 22.0)


func test_a_broken_style_keeps_the_last_good_look_and_says_why() -> void:
	var f := FileAccess.open(COPY + "/styles.json", FileAccess.WRITE)
	f.store_string("{ broken")
	f.close()
	var wrong := _live.poll()
	assert_eq(_live.errors.size(), 1, str(_live.errors))
	assert_string_contains(_live.errors[0], "styles.json")
	assert_eq(_margin(), 10.0, "the last good look stays")
	assert_true(_live._error_label.visible, "the error shows on screen")
	var status: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT + "/status.json"))
	assert_eq((status["errors"] as Array).size(), 1)
	assert_eq(wrong.size(), 1)


func test_a_layout_changed_on_disk_moves_the_frame_and_keeps_the_selection() -> void:
	var who := _selected()
	var before: UiFrame = _room.layout.frames.frame("commanders")
	assert_eq(int(before.spec["size"][0]), 288)
	_edit(COPY + "/layouts/war_room.json", "\"size\": [288, 160]", "\"size\": [400, 160]")
	_live.poll()
	assert_true(_live.errors.is_empty(), str(_live.errors))
	var after: UiFrame = _room.layout.frames.frame("commanders")
	assert_eq(int(after.spec["size"][0]), 400)
	assert_true(_room._selection.is_inside_tree(), "the same panel, placed again")
	assert_eq(_selected(), who, "the selection stays")
	await get_tree().process_frame
	assert_eq(_room.get_children().filter(func(c: Node) -> bool: return c.name.begins_with("Layout")).size(), 1, "one layout row")


func test_a_layout_that_is_not_valid_keeps_the_frames() -> void:
	var frames := _room.layout.frames
	_edit(COPY + "/layouts/war_room.json", "\"size\": [288, 160]", "\"size\": \"wide\"")
	_live.poll()
	assert_string_contains(str(_live.errors), "frame commanders", "reported, with why")
	assert_same(_room.layout.frames, frames, "the layout on screen stays")


func test_a_screenshot_request_writes_an_image_and_the_panel_rectangles() -> void:
	var f := FileAccess.open(OUT + "/request", FileAccess.WRITE)
	f.store_string("")
	f.close()
	await get_tree().process_frame
	await get_tree().process_frame
	_live.poll()
	assert_false(FileAccess.file_exists(OUT + "/request"), "answered")
	assert_true(FileAccess.file_exists(OUT + "/shot.png"))
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT + "/shot.json"))
	assert_true(info is Dictionary)
	var listed: Array = info["panels"]
	var ids := listed.map(func(e: Dictionary) -> String: return e["id"])
	assert_true("selection_commander" in ids, str(ids))
	assert_true("commanders" in ids, "the frames too: " + str(ids))
	for e: Dictionary in listed:
		assert_eq((e["rect"] as Array).size(), 4)
	var panel: Dictionary = listed[ids.find("selection_commander")]
	assert_string_contains(str(panel["file"]), "selection_commander.json")


func test_a_remark_keeps_the_panel_its_file_and_a_picture() -> void:
	var label: Control = _room._selection.find_children("*", "Control", true, false)[0]
	var entry := _live.remark(label, "the heading is too loud")
	assert_eq(entry["where"]["panel"], "selection_commander")
	assert_string_contains(str(entry["where"]["file"]), "selection_commander.json")
	assert_true(FileAccess.file_exists(ProjectSettings.localize_path(entry["json"])) or FileAccess.file_exists(entry["json"]))
	assert_true(FileAccess.file_exists(str(entry["json"]).get_basename() + ".png"))
	var md := FileAccess.get_file_as_string(OUT + "/remarks.md")
	assert_string_contains(md, "the heading is too loud")
	assert_string_contains(md, "selection_commander")


func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f: String in d.get_files():
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub: String in d.get_directories():
		_copy(from.path_join(sub), to.path_join(sub))


func _wipe(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f: String in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub: String in d.get_directories():
		_wipe(path.path_join(sub))
	DirAccess.remove_absolute(path)
