extends SceneTree
## Bench (sw-63wt.5, sw-iqz6.3): CPU time per frame of a whole war room on the
## overworld, at fixed zooms and while the wheel zooms through them. Run with
## `hx godot run res://src/tools/bench_overworld_draw.gd -- [options]`:
##   --map ID        a skirmish map (default: the war room demo, test_vale)
##   --zooms LIST    settled zooms to time, comma separated (0.25,0.5,1,3)
##   --frames N      frames timed at each settled zoom (120)
##   --notch-ms N    wall time between two wheel notches in the sweep (50)
##   --explored      every hex known to player 1, as late in a game (the worst)
##   --no-sweep      settled zooms only
##   --refresh       after the zooms, a refresh each frame at zoom 1 (a selection or
##                   hover: WarRoom._queue_refresh), plus client.observe() timed alone
##   --out FILE      also write the BENCH lines there (hx godot run shows a tail)
## The sweep starts settled at zoom 1, turns the wheel out to ZOOM_MIN, in to
## ZOOM_MAX and back to 1, one notch every --notch-ms, and times every frame
## until the camera has settled.
##
## What it measures: the wall time between two frames with the frame rate
## unlimited. Headless, the renderer is a dummy, so that is the CPU work of a
## frame (scripts, layout, the canvas commands recorded) and not the GPU's.
## Each frame is split into the PerfRecorder sections: ui_refresh (the war
## room's refresh after a notch; show_map and minimap inside it),
## draw_overworld (ContextView._draw; ow_ground, ow_hexes, ow_forces and
## ow_words inside it) and other (the rest of the frame). Lines start "BENCH".

const VIEW := Vector2(1280, 720)
## Sections reported, in order; "other" is the frame less the top-level ones.
const PARTS: Array[StringName] = [&"ui_refresh", &"show_map", &"minimap", &"draw_overworld",
	&"ow_ground", &"ow_hexes", &"ow_forces", &"ow_words", &"ow_chunks"]
const TOP: Array[StringName] = [&"ui_refresh", &"draw_overworld", &"ow_chunks"]

var _room: WarRoom
var _map: String = ""
var _zooms: PackedFloat64Array = PackedFloat64Array([0.25, 0.5, 1.0, 3.0])
var _want: int = 120
var _notch_us: int = 50000
var _explored: bool = false
var _sweep: bool = true
var _refresh_run: bool = false
## Whether the present run queues a refresh each frame.
var _refresh_each: bool = false
var _observe_us: PackedInt64Array = PackedInt64Array()
var _out: String = ""
var _lines: PackedStringArray = PackedStringArray()

## What is being done: "load", "settle", "time", "sweep", "done".
var _phase: String = "load"
var _wait: int = 0
var _zi: int = 0
var _last_us: int = 0
## Frames of the present run: frame µs and section µs per frame.
var _frame_us: PackedInt64Array = PackedInt64Array()
var _parts: Dictionary = {}
## The sweep's notches (wheel factors) and when the next is due.
var _notches: Array[float] = []
var _next_notch_us: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := args[i]
		var v := args[i + 1] if i + 1 < args.size() else ""
		match a:
			"--map":
				_map = v
				i += 1
			"--zooms":
				_zooms = PackedFloat64Array()
				for z in v.split(","):
					_zooms.append(float(z))
				i += 1
			"--frames":
				_want = int(v)
				i += 1
			"--notch-ms":
				_notch_us = int(float(v) * 1000.0)
				i += 1
			"--explored":
				_explored = true
			"--no-sweep":
				_sweep = false
			"--refresh":
				_refresh_run = true
			"--out":
				_out = v
				i += 1
		i += 1
	Engine.max_fps = 0
	PerfRecorder.start_capture()
	UiMotion.still = false  # the camera glides, as on a screen
	var holder := Control.new()
	holder.size = VIEW
	holder.clip_contents = true
	root.add_child(holder)
	_room = MainMenu.skirmish_room("profile_utility", _map, 3) if not _map.is_empty() else load(MainMenu.WAR_ROOM_SCENE).instantiate()
	_room.record_match = false
	_room.use_settings = false
	_room.autosave = false
	holder.add_child(_room)
	_room.size = VIEW


func _process(_delta: float) -> bool:
	Engine.max_fps = 0  # the project caps it at 144
	OS.low_processor_usage_mode_sleep_usec = 0  # headless sleeps up to 6.9 ms a frame otherwise
	var now := Time.get_ticks_usec()
	var sections := PerfRecorder.take_sections()
	var frame := now - _last_us
	_last_us = now
	match _phase:
		"load":
			if _room.contexts != null and _room._main != null and _room._main.hex_board.width > 0:
				if _explored:
					_explore()
				_say("map=%s size=%dx%d view=%s explored=%s" % [_map if not _map.is_empty() else "demo",
					_room._main.hex_board.width, _room._main.hex_board.height, VIEW, _explored])
				_go_to_zoom(_zooms[0] if not _zooms.is_empty() else 1.0)
		"settle":
			_wait -= 1
			if _wait <= 0:
				_phase = "time"
				_start_run()
		"time":
			_record(frame, sections)
			_room._main.queue_redraw()
			if _refresh_each:
				_room._queue_refresh()
				var t0 := Time.get_ticks_usec()
				_room.client.observe()
				_observe_us.append(Time.get_ticks_usec() - t0)
			if _frame_us.size() >= _want:
				if _refresh_each:
					_report("refresh (ui_refresh per frame)")
					_say("  %-15s %s" % ["observe()", _stats(_observe_us)])
					_refresh_each = false
					_phase = "sweep_go" if _sweep else "done"
				else:
					_report("zoom=%.2f" % _zooms[_zi])
					_zi += 1
					if _zi < _zooms.size():
						_go_to_zoom(_zooms[_zi])
					elif _refresh_run:
						_refresh_each = true
						_observe_us = PackedInt64Array()
						_go_to_zoom(1.0)
					elif _sweep:
						_start_sweep()
					else:
						_phase = "done"
		"sweep_go":
			_start_sweep()
		"sweep":
			_record(frame, sections)
			if not _notches.is_empty() and now >= _next_notch_us:
				_room.camera.on_zoomed(_notches.pop_front(), VIEW / 2.0)
				_next_notch_us = now + _notch_us
			elif _notches.is_empty() and _room._main.hex_camera.is_settled():
				_report("sweep notch_ms=%d" % (_notch_us / 1000))
				_phase = "done"
		"done":
			if not _out.is_empty():
				var f := FileAccess.open(_out, FileAccess.WRITE)
				f.store_string("
".join(_lines) + "
")
			_room.get_parent().queue_free()
			_phase = "quit"
		"quit":
			PerfRecorder.stop_capture()
			return true
	return false


## Every hex known to player 1, as the great_cross mock does.
func _explore() -> void:
	var s := _room.driver.session.state
	var seen := {}
	for p in s.rules.plot_count():
		seen[p] = OverworldVision._entry(s, p)
	s.memory[1] = seen
	_room._queue_refresh()


func _go_to_zoom(z: float) -> void:
	_room.camera.on_zoomed(z / _room.contexts.zoom, VIEW / 2.0)
	_room._main.hex_camera.settle()
	_phase = "settle"
	_wait = 5


func _start_run() -> void:
	_frame_us = PackedInt64Array()
	_parts = {}
	for p in PARTS:
		_parts[p] = PackedInt64Array()


func _start_sweep() -> void:
	_go_to_zoom(1.0)
	_notches = []
	var z := 1.0
	while z > ViewContexts.ZOOM_MIN + 0.001:
		_notches.append(0.8)
		z = maxf(z * 0.8, ViewContexts.ZOOM_MIN)
	while z < ViewContexts.ZOOM_MAX - 0.001:
		_notches.append(1.25)
		z = minf(z * 1.25, ViewContexts.ZOOM_MAX)
	while z > 1.001:
		_notches.append(0.8)
		z *= 0.8
	_phase = "sweep_settle"
	await process_frame
	await process_frame
	await process_frame
	_start_run()
	_next_notch_us = Time.get_ticks_usec()
	_phase = "sweep"


func _record(frame: int, sections: Dictionary) -> void:
	_frame_us.append(frame)
	for p in PARTS:
		var s: Array = sections.get(p, [0, 0, 0])
		var v: PackedInt64Array = _parts[p]
		v.append(int(s[1]))
		_parts[p] = v  # packed arrays are values


func _report(what: String) -> void:
	var other := PackedInt64Array()
	for i in _frame_us.size():
		var rest := _frame_us[i]
		for t in TOP:
			rest -= (_parts[t] as PackedInt64Array)[i]
		other.append(maxi(rest, 0))
	_say("%s frames=%d  frame %s" % [what, _frame_us.size(), _stats(_frame_us)])
	for p in PARTS:
		_say("  %-15s %s" % [p, _stats(_parts[p])])
	_say("  %-15s %s" % ["other", _stats(other)])


func _say(line: String) -> void:
	print("BENCH " + line)
	_lines.append(line)


## "mean/p95/max ms" of µs values.
static func _stats(v: PackedInt64Array) -> String:
	if v.is_empty():
		return "-"
	var s := v.duplicate()
	s.sort()
	var total := 0
	for x in v:
		total += x
	return "mean %.2f p95 %.2f max %.2f ms" % [total / 1000.0 / v.size(), s[mini(int(v.size() * 0.95), v.size() - 1)] / 1000.0, s[s.size() - 1] / 1000.0]
