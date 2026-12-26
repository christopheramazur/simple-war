extends GutTest
## A mouse click on a button does not leave Space on that button (sw-iqz6.7):
## Space ends the turn in the Creature Arena and the war room, as it does with
## nothing focused. Focus from the keyboard (Tab, arrows, a gamepad) still
## presses the focused button (sw-hk0).

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const SCENE := "res://src/presentation/arena/creature_arena.tscn"

var _window_size: Vector2i = Vector2i.ZERO


## Headless GUT runs in a 64x64 window, so clicks on a button placed at (120, 120)
## never reach it. A window of the normal size lets the clicks land (sw-iqz6.7).
func before_each() -> void:
	_window_size = get_window().size
	get_window().size = Vector2i(1280, 720)


func after_each() -> void:
	get_window().size = _window_size


func _battle(format: String, ids: Array) -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format(format)
	for id: String in ids:
		a.recruit(id)
	assert_true(a.start_battle(), "the battle starts")
	await wait_process_frames(2)
	return a


func _demo() -> WarRoom:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	w.turn_seconds = 0.0
	add_child_autofree(w)
	return w


## A button on top of everything: the last child of the root window, so the
## clicks reach it (GUT's own panels would take them under the test node).
func _button(text: String, at: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.position = at
	b.size = Vector2(160, 36)
	get_tree().root.add_child(b)
	autofree(b)
	return b


func _picker(at: Vector2) -> OptionButton:
	var p := OptionButton.new()
	p.add_item("First", 0)
	p.add_item("Second", 1)
	p.select(1)
	p.position = at
	p.size = Vector2(160, 36)
	get_tree().root.add_child(p)
	autofree(p)
	return p


## A left click at `at`: the pointer moves there, then press and release. The
## viewport takes the events directly, so the GUI handles each one in turn.
func _click(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	get_viewport().push_input(motion)
	await get_tree().process_frame
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		get_viewport().push_input(e)
		await get_tree().process_frame
	await get_tree().process_frame  # the deferred release after the click


func _tap(keycode: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = keycode
	e.physical_keycode = keycode
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().process_frame  # GUIDE reads the key state once a frame
	await get_tree().process_frame
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame


func test_war_room_click_then_space_ends_the_turn_once() -> void:
	var w := _demo()
	var turns := [0]
	w.end_turn_requested.connect(func() -> void: turns[0] += 1)
	var pressed := [0]
	var b := _button("Order", Vector2(120, 120))
	b.pressed.connect(func() -> void: pressed[0] += 1)
	await wait_process_frames(2)
	await _click(b.get_global_rect().get_center())
	assert_eq(pressed[0], 1, "the click presses the button")
	assert_null(get_viewport().gui_get_focus_owner(), "a click leaves no button focused")
	await _tap(KEY_SPACE)
	assert_eq(turns[0], 1, "Space ends the turn once")
	assert_eq(pressed[0], 1, "Space does not press the clicked button again")


func test_war_room_keyboard_focus_still_takes_space() -> void:
	var w := _demo()
	var turns := [0]
	w.end_turn_requested.connect(func() -> void: turns[0] += 1)
	var pressed := [0]
	var b := _button("Order", Vector2(120, 120))
	b.pressed.connect(func() -> void: pressed[0] += 1)
	await wait_process_frames(2)
	b.grab_focus()  # what Tab does: keyboard focus, not a click
	await _tap(KEY_SPACE)
	assert_eq(pressed[0], 1, "Space presses the keyboard-focused button")
	assert_eq(turns[0], 0, "and does not end the turn")


func test_arena_click_order_then_space_plays_the_turn_once() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var pressed := [0]
	var b := _button("Hold (H)", Vector2(120, 120))
	b.pressed.connect(func() -> void: pressed[0] += 1)
	await wait_process_frames(2)
	await _click(b.get_global_rect().get_center())
	assert_eq(pressed[0], 1, "the click presses the order button")
	assert_null(get_viewport().gui_get_focus_owner(), "a click leaves no button focused")
	await _tap(KEY_SPACE)
	assert_true(a.playing, "Space plays the turn")
	assert_eq(pressed[0], 1, "and does not press the order button again")


func test_arena_click_picker_item_then_space_plays_the_turn_once() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var picker := _picker(Vector2(120, 120))
	await wait_process_frames(2)
	await _click(picker.get_global_rect().get_center())  # opens the list
	await wait_process_frames(2)
	var list := picker.get_popup()
	assert_true(list.visible, "the list opens")
	await _click(Vector2(list.position) + Vector2(20, 12))  # the first item
	await wait_process_frames(2)
	assert_eq(picker.selected, 0, "the click picks the first item")
	assert_false(list.visible, "and the list closes")
	assert_null(get_viewport().gui_get_focus_owner(), "the picker is not left focused")
	await _tap(KEY_SPACE)
	assert_true(a.playing, "Space plays the turn")
	assert_false(list.visible, "and does not reopen the list")
	assert_eq(picker.selected, 0, "the picker keeps its pick")


func test_arena_keyboard_focus_still_takes_space() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var pressed := [0]
	var b := _button("Hold (H)", Vector2(120, 120))
	b.pressed.connect(func() -> void: pressed[0] += 1)
	await wait_process_frames(2)
	b.grab_focus()  # what Tab does: keyboard focus, not a click
	await _tap(KEY_SPACE)
	assert_eq(pressed[0], 1, "Space presses the keyboard-focused button")
	assert_false(a.playing, "and does not play the turn")
