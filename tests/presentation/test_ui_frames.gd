extends GutTest
## Floating panels (sw-vwye.1, GDD 08 §8.3a): frames pinned to a corner,
## locked in play, moved, resized and grouped only while arranging, and the
## arrangement saved and reset.

const USER_DIR := "user://test_ui_frames"


func before_each() -> void:
	UiLayout.user_dir = USER_DIR
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	DirAccess.remove_absolute(USER_DIR + "/frames_test.json")


func after_all() -> void:
	DirAccess.remove_absolute(USER_DIR + "/frames_test.json")
	DirAccess.remove_absolute(USER_DIR)
	UiLayout.user_dir = "user://ui_layouts"


func _panel(lines: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	for i: int in lines:
		var l := Label.new()
		l.text = "line %d" % i
		box.add_child(l)
	return box


func _host(list: Array, panels: Dictionary) -> UiFrames:
	var root := Control.new()
	root.size = Vector2(1280, 720)
	add_child_autofree(root)
	var f := UiFrames.new()
	root.add_child(f)
	f.load_frames(list, panels)
	return f


func _two() -> Array:
	return [
		{"id": "a", "title": "Alpha", "panels": ["p1"], "corner": "top_left", "at": [8, 52], "size": [240, 400]},
		{"id": "b", "title": "Beta", "panels": ["p2"], "corner": "bottom_right", "at": [8, 8], "size": [260, 300]},
	]


func test_frames_sit_at_their_corner_and_fit_their_content() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(3)})
	await wait_process_frames(2)
	var a := f.frame("a")
	var b := f.frame("b")
	assert_eq(a.position, Vector2(8, 52), "top-left corner plus offset")
	assert_almost_eq(b.position.x + b.size.x, 1280.0 - 8.0, 0.5, "the right edge stays 8 px in")
	assert_almost_eq(b.position.y + b.size.y, 720.0 - 8.0, 0.5, "the bottom edge stays 8 px up")
	assert_lt(a.size.y, 400.0, "a short panel makes a short frame (it fits its content)")
	assert_eq(a.size.x, 240.0)


func test_a_frame_follows_its_corner_when_the_window_resizes() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(3)})
	await wait_process_frames(2)
	(f.get_parent() as Control).size = Vector2(1000, 600)
	await wait_process_frames(1)
	var b := f.frame("b")
	assert_almost_eq(b.position.x + b.size.x, 1000.0 - 8.0, 0.5)
	assert_almost_eq(b.position.y + b.size.y, 600.0 - 8.0, 0.5)


func test_an_empty_frame_hides_until_arranging() -> void:
	var empty := VBoxContainer.new()
	var f := _host(_two(), {"p1": empty, "p2": _panel(1)})
	await wait_process_frames(2)
	assert_false(f.frame("a").visible, "nothing to show: no empty box over the view")
	f.set_arranging(true)
	assert_true(f.frame("a").visible, "arranging shows it, so it can be placed")
	f.set_arranging(false)
	empty.add_child(Label.new())
	(empty.get_child(0) as Label).text = "now"
	await wait_process_frames(2)
	assert_true(f.frame("a").visible, "content brings it back")


func test_in_play_the_title_only_folds() -> void:
	var f := _host(_two(), {"p1": _panel(4), "p2": _panel(1)})
	await wait_process_frames(2)
	var a := f.frame("a")
	var tall := a.size.y
	var before := a.position
	a._on_head_input(_click(true))
	await wait_process_frames(1)
	assert_true(a.is_folded())
	assert_lt(a.size.y, tall, "folded to its title row")
	assert_eq(a.position, before, "a click never moves a pinned frame")
	assert_false(f.find_child("Cover", true, false).visible, "no arrange cover in play")


func test_arranging_moves_and_snaps_to_the_nearest_corner() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(1)})
	await wait_process_frames(2)
	f.set_arranging(true)
	var a := f.frame("a")
	# Dropped near the bottom-right: it pins there, snapped to 8 px.
	f._on_arranged({"kind": "move", "rect": Rect2(Vector2(1003, 403), Vector2(240, 300)), "pointer": Vector2(-1, -1)}, a)
	assert_eq(str(a.spec["corner"]), "bottom_right")
	assert_eq(a.spec["at"], [1280.0 - (1000.0 + 240.0), 720.0 - (400.0 + 304.0)])
	assert_eq(a.spec["size"], [240, 400], "moving it does not resize it")


func test_arranging_resizes_within_limits() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(1)})
	await wait_process_frames(2)
	f.set_arranging(true)
	var a := f.frame("a")
	f._on_arranged({"kind": "resize", "rect": Rect2(Vector2(8, 52), Vector2(40, 20)), "pointer": Vector2(-1, -1)}, a)
	assert_eq(a.spec_size(), UiFrame.MIN_SIZE, "never smaller than the least useful size")
	assert_lt(a.size.y, 80.0, "arranging shows the whole (small) box")


func test_snap_edges_lands_a_move_on_a_window_edge() -> void:
	var s := UiFrames.snap_edges(Rect2(5, 100, 240, 400), Vector2(1280, 720), [Rect2(300, 300, 200, 100)])
	assert_eq(s["rect"].position, Vector2(0, 100), "left edge 5 px from the window's left edge lands on it")
	assert_eq(s["rect"].size, Vector2(240, 400), "a move never resizes")
	assert_eq(s["axes"], Vector2(1, 0), "x snapped (kept exact), y did not")


func test_snap_edges_abuts_a_move_to_another_panel() -> void:
	var s := UiFrames.snap_edges(Rect2(700, 100, 240, 400), Vector2(1280, 720), [Rect2(945, 300, 200, 100)])
	assert_eq(s["rect"].position.x, 705.0, "its right edge (940) moves 5 px to the other panel's left edge (945)")
	assert_eq(s["rect"].position.y, 100.0)


func test_snap_edges_a_move_uses_whichever_of_its_edges_is_in_reach() -> void:
	# The right edge (946) is 4 px short of the other panel's left edge (950); the left edge (706) is far from everything.
	var s := UiFrames.snap_edges(Rect2(706, 100, 240, 400), Vector2(1280, 720), [Rect2(950, 300, 200, 100)])
	assert_eq(s["rect"].position.x, 710.0, "the whole frame shifts 4 px so its right edge meets 950")


func test_snap_edges_grows_a_resize_to_meet_an_edge_and_leaves_the_rest() -> void:
	var s := UiFrames.snap_edges(Rect2(8, 52, 240, 400), Vector2(1280, 720), [Rect2(252, 300, 100, 100)], true)
	assert_eq(s["rect"].position, Vector2(8, 52), "a resize keeps the top-left corner")
	assert_eq(s["rect"].size.x, 244.0, "the right edge (248) grows 4 px to the other panel's left edge (252)")
	assert_eq(s["axes"], Vector2(1, 0), "only the snapped axis is exact")


func test_snap_edges_leaves_a_frame_alone_when_nothing_is_near() -> void:
	var rect := Rect2(400, 300, 100, 100)
	var s := UiFrames.snap_edges(rect, Vector2(1280, 720), [])
	assert_eq(s["rect"], rect)
	assert_eq(s["axes"], Vector2.ZERO, "no edge snapped: the grid applies")


func test_arranging_snaps_a_panel_edge_to_another_panel_and_keeps_the_grid_elsewhere() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(1)})
	await wait_process_frames(2)
	f.set_arranging(true)
	var a := f.frame("a")
	var b := f.frame("b")
	# a's right edge is 5 px short of b's left edge: a snaps flush against b.
	var near := Rect2(Vector2(b.position.x - a.size.x - 5.0, 100.0), a.size)
	f._on_arranged({"kind": "move", "rect": near, "pointer": Vector2(-1, -1)}, a)
	assert_almost_eq(a.position.x + a.size.x, b.position.x, 0.5, "flush with the other panel's left edge")
	# Nothing near: the old 8 px grid still settles it (203 -> 200).
	var far := Rect2(Vector2(203.0, 100.0), a.size)
	f._on_arranged({"kind": "move", "rect": far, "pointer": Vector2(-1, -1)}, a)
	assert_eq(a.spec["at"][0], 200.0, "off every edge, the 8 px grid still applies")


func test_arranging_a_resize_snaps_its_bottom_right_edge() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(1)})
	await wait_process_frames(2)
	f.set_arranging(true)
	var a := f.frame("a")
	var b := f.frame("b")
	# Grown until its right edge is 5 px short of b's left edge: it meets it.
	var grown := Rect2(a.position, Vector2(b.position.x - 5.0 - a.position.x, 300.0))
	f._on_arranged({"kind": "resize", "rect": grown, "pointer": Vector2(-1, -1)}, a)
	assert_eq(a.spec["size"][0], b.position.x - a.position.x, "the right edge lands on the other panel's edge")
	assert_eq(str(a.spec["corner"]), "top_left", "a resize keeps its corner")


func test_dropping_a_frame_on_a_title_groups_them_as_tabs_and_dragging_a_tab_out_parts_them() -> void:
	var p1 := _panel(2)
	var p2 := _panel(1)
	var f := _host(_two(), {"p1": p1, "p2": p2})
	await wait_process_frames(2)
	f.set_arranging(true)
	await wait_process_frames(1)
	var b := f.frame("b")
	var onto := b.head_rect().get_center()
	f._on_arranged({"kind": "move", "rect": Rect2(), "pointer": onto}, f.frame("a"))
	await wait_process_frames(1)
	assert_eq(f.frames.size(), 1, "one frame now")
	var g := f.frame("b")
	assert_eq(g.pages().size(), 2)
	assert_true(g.is_ancestor_of(p1) and g.is_ancestor_of(p2), "both panels live in it")
	assert_not_null(g.find_child("Tab1", true, false), "a tab per page")
	f._on_arranged({"kind": "tab", "page": 1, "pointer": Vector2(300, 300)}, g)
	await wait_process_frames(1)
	assert_eq(f.frames.size(), 2, "the tab stands alone again")
	assert_true(f.frame_of("p1") != f.frame_of("p2"))
	assert_true(is_instance_valid(p1) and p1.is_inside_tree(), "panels outlive the frames that held them")


func test_tabs_show_one_page_at_a_time() -> void:
	var p1 := _panel(1)
	var p2 := _panel(1)
	var list := [{"id": "g", "pages": [{"title": "One", "panels": ["p1"]}, {"title": "Two", "panels": ["p2"]}], "size": [240, 300]}]
	var f := _host(list, {"p1": p1, "p2": p2})
	await wait_process_frames(2)
	var g := f.frame("g")
	assert_true(p1.is_visible_in_tree())
	assert_false(p2.is_visible_in_tree())
	g.set_page(1)
	assert_false(p1.is_visible_in_tree())
	assert_true(p2.is_visible_in_tree())


func test_views_pick_which_frames_show() -> void:
	var list := _two()
	list[1]["views"] = ["battle"]
	var f := _host(list, {"p1": _panel(1), "p2": _panel(1)})
	f.set_view("overworld")
	assert_true(f.frame("a").visible)
	assert_false(f.frame("b").visible, "a battle frame waits for a battle")
	f.set_view("battle")
	assert_true(f.frame("b").visible)


func test_the_arrange_key_taps_on_and_off_or_holds() -> void:
	var f := _host(_two(), {"p1": _panel(1), "p2": _panel(1)})
	f.hold_key_down()
	f.hold_key_up()
	assert_true(f.arranging, "a tap stays in arrange mode")
	f.hold_key_down()
	assert_false(f.arranging, "a second tap ends it")
	f.hold_key_up()
	f.hold_key_down()
	f._hold_from -= 1000  # held a second
	f.hold_key_up()
	assert_false(f.arranging, "a hold ends with the key")


func test_validate_names_what_is_wrong() -> void:
	var placed := {}
	var errs := UiFrames.validate([{"id": "a", "panels": ["nope"], "corner": "middle", "at": [1], "colour": 3}], ["p1"], placed)
	var all := " | ".join(errs)
	assert_string_contains(all, "no panel 'nope'")
	assert_string_contains(all, "corner is one of")
	assert_string_contains(all, "at is [x, y]")
	assert_string_contains(all, "unknown key 'colour'")
	assert_true(UiFrames.validate(_two(), ["p1", "p2"], {}).is_empty())


func test_a_layout_saves_the_arrangement_and_resets_it() -> void:
	var data := {"id": "frames_test", "row": [{"id": "stage", "kind": "stage", "layers": []}], "frames": _two()}
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child_autofree(host)
	var lay := UiLayout.build(data, {"p1": _panel(1), "p2": _panel(1)}, host, true)
	await wait_process_frames(2)
	lay.frames.frame("a").set_folded(true)
	var path := USER_DIR + "/frames_test.json"
	assert_true(FileAccess.file_exists(path), "a fold is saved")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(bool((saved["frames"] as Array)[0]["folded"]))
	assert_false(saved.has("source"))


func _click(pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	return e


## Key reminders (sw-af41): the arrange key faintly beside every frame's
## fold button, hidden while arranging (the bar names it then).
func test_frames_remind_of_the_arrange_key() -> void:
	var f := _host(_two(), {"p1": _panel(2), "p2": _panel(3)})
	await wait_process_frames(2)
	var a := f.frame("a")
	var hint := a.find_child("KeyHint", true, false) as Label
	assert_not_null(hint)
	assert_eq(hint.text, "F10")
	assert_true(hint.visible)
	assert_eq(hint.get_index() + 1, (a.find_child("Fold", true, false) as Control).get_index(), "just before the fold button")
	f.arrange_key = "F9"
	assert_eq(hint.text, "F9", "follows the binding")
	assert_string_contains((a.find_child("Fold", true, false) as Button).tooltip_text, "F9")
	assert_eq((f.find_child("DoneArranging", true, false) as Button).text, "Done (F9)")
	f.set_arranging(true)
	assert_false(hint.visible, "hidden while arranging")
	f.set_arranging(false)
	assert_true(hint.visible)


## A control nobody sees does not say that its least size changed, so a hidden
## frame has to hear of its content another way.
func test_content_that_arrives_unseen_shows_its_frame() -> void:
	var empty := VBoxContainer.new()
	var f := _host(_two(), {"p1": empty, "p2": _panel(1)})
	await wait_process_frames(2)
	assert_false(f.frame("a").visible)
	var l := Label.new()
	l.text = "news"
	empty.add_child(l)
	await wait_process_frames(2)
	assert_true(f.frame("a").visible, "without the view changing")
	empty.remove_child(l)
	l.free()
	await wait_process_frames(2)
	assert_false(f.frame("a").visible)


func test_a_frame_comes_after_another_without_a_gap() -> void:
	var list := [
		{"id": "b", "title": "Below", "panels": ["p2"], "corner": "top_left", "at": [8, 52], "size": [240, 600], "after": "a"},
		{"id": "a", "title": "Above", "panels": ["p1"], "corner": "top_left", "at": [8, 52], "size": [240, 200]},
		{"id": "c", "title": "Foot", "panels": ["p3"], "corner": "bottom_left", "at": [8, 8], "size": [240, 100]},
	]
	var f := _host(list, {"p1": _panel(2), "p2": _panel(60), "p3": _panel(1)})
	await wait_process_frames(2)
	var a := f.frame("a")
	var b := f.frame("b")
	assert_almost_eq(b.position.y, a.position.y + a.size.y + 8.0, 0.5, "next to it, however short it is")
	assert_almost_eq(b.position.y + b.size.y, f.frame("c").position.y - 8.0, 0.5, "down to the one below")
	a.set_folded(true)
	await wait_process_frames(1)
	assert_almost_eq(b.position.y, a.position.y + a.size.y + 8.0, 0.5, "it closes up")
	assert_eq(f.covered().size(), 3)
	assert_almost_eq(UiFrames.boxes(f.to_data(), Vector2(1280, 720))["b"].position.y, 52.0 + UiFrame.MIN_SIZE.y * 0.6 + 8.0, 0.5)
	f.set_arranging(true)
	f._on_arranged({"kind": "move", "rect": Rect2(Vector2(600, 200), Vector2(240, 300)), "pointer": Vector2(-1, -1)}, b)
	assert_eq(b.position, Vector2(600, 200), "moved by hand, it stays there")


## Two frames share a side, and the upper one asks for more than there is.
func test_arranging_shows_a_cut_short_frame_as_it_is_and_moving_it_keeps_its_size() -> void:
	var list := [
		{"id": "a", "title": "Above", "panels": ["p1"], "corner": "top_left", "at": [8, 52], "size": [240, 640]},
		{"id": "c", "title": "Foot", "panels": ["p2"], "corner": "bottom_left", "at": [8, 8], "size": [240, 200]},
	]
	var f := _host(list, {"p1": _panel(60), "p2": _panel(1)})
	f.set_arranging(true)
	await wait_process_frames(1)
	var a := f.frame("a")
	assert_almost_eq(a.position.y + a.size.y, f.frame("c").position.y - 8.0, 0.5, "its corner can be reached")
	f._on_arranged({"kind": "move", "rect": Rect2(Vector2(600, 24), a.size), "pointer": Vector2(-1, -1)}, a)
	assert_almost_eq(a.size.y, 640.0, 0.5, "with room again, it is as large as it was meant to be")
	assert_eq(f.shown().size(), 2)


func test_a_note_beside_the_title_outlives_regrouping() -> void:
	var f := _host(_two(), {"p1": _panel(1), "p2": _panel(1)})
	await wait_process_frames(2)
	f.set_note("p1", "2 new")
	var note := f.frame("a").find_child("Note", true, false) as Label
	assert_eq(note.text, "2 new")
	assert_true(note.visible)
	f._group(f.frame("a"), f.frame("b"))
	await wait_process_frames(1)
	var tab := f.frame("b").find_child("Tab1", true, false) as Button
	assert_eq(tab.text, "Alpha  2 new")
	f.set_note("p1", "")
	assert_eq(tab.text, "Alpha")


## A short window (a large interface on a small screen) may be told to start
## with a panel folded; what the player does there stays there.
func test_a_small_window_has_its_own_say() -> void:
	var list := _two()
	list[0]["small"] = {"folded": true}
	var f := _host(list, {"p1": _panel(1), "p2": _panel(1)})
	await wait_process_frames(2)
	var a := f.frame("a")
	assert_false(a.is_folded())
	(f.get_parent() as Control).size = Vector2(853, 480)
	await wait_process_frames(1)
	assert_true(a.is_folded(), "small: folded")
	a.set_folded(false)
	assert_false(a.is_folded(), "the player opens it")
	assert_false(a.spec.has("folded"), "in windows like this one")
	(f.get_parent() as Control).size = Vector2(1280, 720)
	await wait_process_frames(1)
	assert_false(a.is_folded())
	assert_string_contains(" ".join(UiFrames.validate([{"id": "a", "panels": ["p1"], "small": {"title": "x"}}], ["p1"], {})), "small has no key 'title'")
