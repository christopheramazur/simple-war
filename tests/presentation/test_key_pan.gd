extends GutTest
## KeyPan (GDD 08 §8.5): held arrow keys move a view evenly for as long as they
## are held, at the player's speed. The keys are pressed for real, through GUIDE.

const SETTINGS := "user://test_key_pan.cfg"

var _pan: KeyPan
var _moved: Vector2
var _free: bool


func before_each() -> void:
	GameSettings.path = SETTINGS
	GameSettings.set_value("pan_speed", 1.0)  # the last test's stays loaded otherwise
	_moved = Vector2.ZERO
	_free = true
	_pan = KeyPan.new(DefaultKeys.arena(), func() -> bool: return _free)
	_pan.panned.connect(func(by: Vector2) -> void: _moved += by)
	add_child_autofree(_pan)
	_pan.set_process(false)  # the tests say how much time passes
	_pan.keys.enable(self)


func after_each() -> void:
	_pan.keys.disable(self)
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"


func _key(keycode: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = keycode
	e.physical_keycode = keycode
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame  # GUIDE reads the key state once a frame
	await get_tree().process_frame


func test_a_held_key_pans_by_time_and_stops_when_let_go() -> void:
	await _key(KEY_LEFT, true)
	_pan._process(0.1)
	_pan._process(0.3)
	assert_almost_eq(_moved, Vector2(-KeyPan.SPEED * 0.4, 0), Vector2(0.01, 0.01))
	await _key(KEY_LEFT, false)
	_moved = Vector2.ZERO
	_pan._process(0.5)
	assert_eq(_moved, Vector2.ZERO)


func test_two_keys_pan_across_no_faster_than_one() -> void:
	await _key(KEY_RIGHT, true)
	await _key(KEY_DOWN, true)
	_pan._process(1.0)
	assert_almost_eq(_moved.length(), KeyPan.SPEED, 0.01)
	assert_almost_eq(_moved.x, _moved.y, 0.01)
	await _key(KEY_LEFT, true)
	assert_almost_eq(_pan.held(), Vector2.DOWN, Vector2(0.01, 0.01), "opposite keys cancel")
	for k: Key in [KEY_RIGHT, KEY_DOWN, KEY_LEFT]:
		await _key(k, false)


func test_the_speed_is_the_players() -> void:
	GameSettings.set_value("pan_speed", 2.0)
	await _key(KEY_UP, true)
	_pan._process(0.1)
	assert_almost_eq(_moved, Vector2(0, -KeyPan.SPEED * 0.2), Vector2(0.01, 0.01))
	await _key(KEY_UP, false)


func test_nothing_pans_while_the_keys_are_somebody_elses() -> void:
	_free = false
	await _key(KEY_UP, true)
	_pan._process(0.1)
	assert_eq(_moved, Vector2.ZERO)
	await _key(KEY_UP, false)
