class_name ReplayViewer
extends Node2D
## Minimal battle replay viewer (M3). GDD 04 §4.1, R3Q21, R5Q19.
##
## Plays recorded frames (ReplayRecorder) on a 2D isometric battlefield with
## desaturated terrain so units stand out. Presentation only: it never touches
## simulation state. Runs standalone (F6): with no replay given it records and
## plays a demo Duel.
##
## Replay source, in order: the `replay_path` export, a `--replay=<path>`
## (with `--variant=<variant.json>` for harness runs under a variant)
## user argument (after `--`), else the demo.
## Controls: Space pause, +/- speed, Left/Right previous/next turn, Home
## restart, mouse wheel zoom, right-drag or arrow keys pan.

const UNIT_W: float = 16.0
const UNIT_H: float = 8.0
## Side colours come from TeamPalette at draw time (sw-ijp.5); unlisted ids
## (an unheld zone's owner 0) get the preset's neutral.
## Desaturated terrain (R3Q21).
const FEATURE_COLORS: Dictionary = {
	"open": Color(0.50, 0.52, 0.47), "road": Color(0.60, 0.58, 0.54),
	"forest": Color(0.34, 0.40, 0.35), "ruins": Color(0.44, 0.42, 0.41),
}
const SHOT_LIFETIME: float = 0.35
const SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0]

## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return KeyBindings.fill(String(TranslationServer.translate(key)))


@export_file("*.sav") var replay_path: String = ""
@export var demo_seed: int = 7

var playing: bool = true
var speed_index: int = 2
## Playback position in ticks (presentation time, float is fine here).
var position_ticks: float = 0.0

var recorder: ReplayRecorder
var _iso: Transform2D
var _terrain_tex: ImageTexture
var _camera: Camera2D
var _hud: Label
var _shots: Array = []
var _last_frame: int = 0
var _panning: bool = false
var _error: String = ""


func _ready() -> void:
	_iso = Transform2D(Vector2(UNIT_W * 0.5, UNIT_H * 0.5), Vector2(-UNIT_W * 0.5, UNIT_H * 0.5), Vector2.ZERO)
	_build_hud()
	_load_replay()
	if recorder == null:
		_hud.text = _tr("replay.error").format({"error": _error})
		return
	_build_terrain()
	_build_camera()
	_bind_keys()


func _load_replay() -> void:
	var loader := PackageLoader.load_roots(PackedStringArray(["res://data/packages"]))
	if not loader.is_valid():
		_error = "content failed to load: " + "; ".join(loader.errors)
		return
	var path := replay_path
	var variant_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--replay="):
			path = arg.substr(9)
		elif arg.begins_with("--variant="):
			variant_path = arg.substr(10)
	if not path.is_empty():
		# Harness runs under a variant replay with the same patched content.
		var variant := SimVariant.load_file(variant_path)
		if not variant.apply(loader):
			_error = "variant: " + "; ".join(variant.errors)
			return
		var bytes := FileAccess.get_file_as_bytes(path)
		recorder = ReplayRecorder.from_save(bytes, variant.templates, variant.data_hash)
		if recorder == null:
			_error = "could not rebuild replay %s with the installed content" % path
		return
	recorder = ReplayRecorder.from_duel(loader.templates, loader.data_hash, "duel_crossroads", demo_seed,
		{1: ZoneController.new(1), 2: ZoneController.new(2, {"fall_back_pct": 60})})


func _build_terrain() -> void:
	var r := recorder.rules
	var img := Image.create(r.width, r.height, false, Image.FORMAT_RGB8)
	for y in r.height:
		for x in r.width:
			var f: String = r.feature_ids[r.terrain[y * r.width + x]]
			img.set_pixel(x, y, FEATURE_COLORS.get(f, Color(0.5, 0.5, 0.5)))
	_terrain_tex = ImageTexture.create_from_image(img)


func _build_camera() -> void:
	_camera = Camera2D.new()
	add_child(_camera)
	var r := recorder.rules
	_camera.position = _iso * Vector2(r.width * 0.5, r.height * 0.5)
	var view := get_viewport_rect().size
	var bounds := Rect2(_iso * Vector2.ZERO, Vector2.ZERO)
	for corner: Vector2 in [Vector2(r.width, 0), Vector2(0, r.height), Vector2(r.width, r.height)]:
		bounds = bounds.expand(_iso * corner)
	var fit := minf(view.x / maxf(bounds.size.x, 1.0), view.y / maxf(bounds.size.y, 1.0)) * 0.95
	_camera.position = bounds.get_center()
	_camera.zoom = Vector2(fit, fit)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	UiTheme.ensure(get_window())
	_hud = UiTheme.label("", "ReplayHudLabel")
	_hud.position = Vector2(12, 8)
	layer.add_child(_hud)


## The viewer's GUIDE actions (DefaultKeys.replay), enabled while it is in
## the tree so the war room and this scene never both own Space.
var keys: GuideKeys


func _bind_keys() -> void:
	keys = DefaultKeys.replay()
	keys.on(&"replay_toggle", func() -> void: playing = not playing)
	keys.on(&"replay_faster", func() -> void: speed_index = mini(speed_index + 1, SPEEDS.size() - 1))
	keys.on(&"replay_slower", func() -> void: speed_index = maxi(speed_index - 1, 0))
	keys.on(&"replay_next_turn", func() -> void: seek_turn(current_turn() + 1))
	keys.on(&"replay_prev_turn", func() -> void: seek_turn(current_turn() - 1))
	keys.on(&"replay_restart", func() -> void: seek_frame(0))
	keys.enable(self)


func _exit_tree() -> void:
	if keys != null:
		keys.disable(self)


func _unhandled_input(event: InputEvent) -> void:
	if recorder == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# Exponential (non-linear) zoom.
			var factor := 1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12
			_camera.zoom = (_camera.zoom * factor).clamp(Vector2(0.2, 0.2), Vector2(8, 8))
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_panning = mb.pressed
	elif event is InputEventMouseMotion and _panning:
		_camera.position -= (event as InputEventMouseMotion).relative / _camera.zoom


func _process(delta: float) -> void:
	if recorder == null:
		return
	var pan := Vector2(Input.get_axis(&"ui_left", &"ui_right"), Input.get_axis(&"ui_up", &"ui_down"))
	if pan != Vector2.ZERO and not (keys.actions[&"replay_next_turn"] as GUIDEAction).value_bool and not (keys.actions[&"replay_prev_turn"] as GUIDEAction).value_bool:
		_camera.position += pan * 600.0 * delta / _camera.zoom.x
	if playing:
		advance(delta)
	_age_shots(delta)
	_update_hud()
	queue_redraw()


## Moves playback forward by `delta` seconds of real time.
func advance(delta: float) -> void:
	var last := float(recorder.frames.size() - 1)
	position_ticks = minf(position_ticks + delta * recorder.rules.tps * SPEEDS[speed_index], last)
	var frame := int(position_ticks)
	for f in range(_last_frame + 1, frame + 1):
		_spawn_shots(f)
	_last_frame = frame


func seek_frame(frame: int) -> void:
	position_ticks = clampf(frame, 0, recorder.frames.size() - 1)
	_last_frame = int(position_ticks)
	_shots.clear()


func current_turn() -> int:
	return recorder.frame_turn[int(position_ticks)]


func seek_turn(turn: int) -> void:
	for f in recorder.frames.size():
		if recorder.frame_turn[f] >= turn:
			seek_frame(f)
			return
	seek_frame(recorder.frames.size() - 1)


func _spawn_shots(frame: int) -> void:
	var centres := _squad_centres(recorder.frames[frame])
	for e: Dictionary in recorder.events[frame]:
		if e["type"] != &"squad_fired":
			continue
		var d: Dictionary = e["data"]
		if centres.has(d["squad"]) and centres.has(d["target"]):
			_shots.append([centres[d["squad"]][0], centres[d["target"]][0], centres[d["squad"]][1], SHOT_LIFETIME])


func _age_shots(delta: float) -> void:
	for s: Array in _shots:
		s[3] -= delta
	_shots = _shots.filter(func(s: Array) -> bool: return s[3] > 0.0)


## squad id -> [centre Vector2 in battlefield units, player].
func _squad_centres(f: PackedInt64Array) -> Dictionary:
	var sums := {}
	var stride := ReplayRecorder.STRIDE
	for o in range(0, f.size(), stride):
		var sid := f[o + ReplayRecorder.F_SQUAD]
		var p := Vector2(f[o + ReplayRecorder.F_X], f[o + ReplayRecorder.F_Y]) / float(Fixed.ONE)
		if not sums.has(sid):
			sums[sid] = [Vector2.ZERO, 0, f[o + ReplayRecorder.F_PLAYER]]
		sums[sid][0] += p
		sums[sid][1] += 1
	var out := {}
	for sid: int in sums:
		out[sid] = [sums[sid][0] / float(sums[sid][1]), sums[sid][2]]
	return out


func _draw() -> void:
	if recorder == null:
		return
	var r := recorder.rules
	draw_set_transform_matrix(_iso)
	draw_texture_rect(_terrain_tex, Rect2(0, 0, r.width, r.height), false)
	var frame := int(position_ticks)
	for z in r.zone_ids.size():
		var c := Vector2(r.zn_x[z], r.zn_y[z]) / float(Fixed.ONE)
		var rad := r.zn_radius[z] / float(Fixed.ONE)
		var owner := recorder.zone_owner[frame][z]
		var held := owner != 0 and recorder.zone_amount[frame][z] >= r.zn_threshold[z]
		var col: Color = TeamPalette.color(owner)
		draw_circle(c, rad, Color(col, 0.25 if held else 0.08))
		draw_arc(c, rad, 0, TAU, 48, Color(col, 0.9), 0.4)
	for s: Array in _shots:
		var col: Color = TeamPalette.color(s[2])
		draw_line(s[0], s[1], Color(col.lightened(0.4), s[3] / SHOT_LIFETIME), 0.25)
	var a := recorder.frames[frame]
	var b := recorder.frames[mini(frame + 1, recorder.frames.size() - 1)]
	var t := position_ticks - frame
	var next_pos := {}
	for o in range(0, b.size(), ReplayRecorder.STRIDE):
		next_pos[b[o]] = Vector2(b[o + ReplayRecorder.F_X], b[o + ReplayRecorder.F_Y])
	for o in range(0, a.size(), ReplayRecorder.STRIDE):
		var p := Vector2(a[o + ReplayRecorder.F_X], a[o + ReplayRecorder.F_Y])
		if next_pos.has(a[o]):
			p = p.lerp(next_pos[a[o]], t)
		var col: Color = TeamPalette.color(a[o + ReplayRecorder.F_PLAYER])
		var at := p / float(Fixed.ONE)
		if TeamPalette.square(a[o + ReplayRecorder.F_PLAYER]):  # side identity without colour (sw-ijp.5)
			draw_rect(Rect2(at - Vector2(0.6, 0.6), Vector2(1.2, 1.2)), col)
		else:
			draw_circle(at, 0.7, col)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for z in r.zone_ids.size():  # who holds each zone, in words as well as colour
		var owner := recorder.zone_owner[frame][z]
		if owner == 0:
			continue
		var c := _iso * (Vector2(r.zn_x[z], r.zn_y[z]) / float(Fixed.ONE))
		var who := _tr("replay.zone.holder").format({"player": owner})
		draw_string_outline(ThemeDB.fallback_font, c + Vector2(-9, 4), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
		draw_string(ThemeDB.fallback_font, c + Vector2(-9, 4), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.95))


func _update_hud() -> void:
	var frame := int(position_ticks)
	var sc := recorder.scores[frame]
	var lines := PackedStringArray()
	lines.append(_tr("replay.hud.line").format({"turn": recorder.frame_turn[frame], "frame": frame,
		"last": recorder.frames.size() - 1, "speed": str(SPEEDS[speed_index]),
		"paused": "" if playing else _tr("replay.hud.paused")}))
	for i in recorder.players.size():
		lines.append(_tr("replay.hud.player").format({"player": recorder.players[i],
			"influence": sc[i * 2], "value": sc[i * 2 + 1]}))
	if frame == recorder.frames.size() - 1 and not recorder.result.is_empty():
		var w: int = recorder.result["winner"]
		var who := _tr("replay.hud.draw") if w == 0 else _tr("replay.hud.wins").format({"player": w})
		lines.append(_tr("replay.hud.result").format({"who": who, "reason": recorder.result["reason"]}))
	lines.append(_tr("replay.hud.controls"))
	_hud.text = "\n".join(lines)
