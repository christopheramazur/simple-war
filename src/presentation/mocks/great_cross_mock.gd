extends RefCounted
## Mock: the war room on the 256 x 256 map (sw-f7ud), as it starts and
## zoomed right out over a homeland's east pass with everything explored. Render with
## `hx godot mock res://src/presentation/mocks/great_cross_mock.gd`.

const FRAME := Vector2(1280, 720)


static func build() -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(FRAME.x, FRAME.y * 2 + 16)
	for i in 2:
		var holder := Control.new()
		holder.position = Vector2(0, i * (FRAME.y + 16))
		holder.size = FRAME
		holder.clip_contents = true
		root.add_child(holder)
		var w := MainMenu.skirmish_room("profile_utility", "skirmish_great_cross", 3)
		w.record_match = false
		w.use_settings = false
		if i == 1:
			w.ready.connect(_explore.bind(w), CONNECT_DEFERRED)
		holder.add_child(w)
	return root


static func _explore(w: WarRoom) -> void:
	var s := w.driver.session.state
	var seen := {}
	for p in s.rules.plot_count():
		seen[p] = OverworldVision._entry(s, p)
	s.memory[1] = seen
	w.contexts.zoom_by(0.25)
	w._main.pan_camera(Vector2(6600, 900))
	w._queue_refresh()
