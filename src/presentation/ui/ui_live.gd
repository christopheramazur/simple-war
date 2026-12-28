class_name UiLive
extends Node
## Live UI editing (sw-iqz6.5; how-to: docs/design/ui-ux/live-ui-editing.md).
##
## For development only: it runs when the game is started from the editor or
## console binary with the user argument `--ui-live`, never in an export. It
## then watches the tables under data/ui and, when one changes on disk,
## drops the cached tables and has the screens on show draw again from them
## (the nodes in group GROUP, through `ui_live_reload(paths)`), so the match,
## the selection and the open windows stay. A file that does not parse, or a
## panel spec that is not valid, is not used: its last good version stays and
## the error shows on screen until the file is fixed.
##
## It also answers requests from outside (Claude, a script): a file
## user://ui_live/request makes it write shot.png and shot.json (the visible
## frames and panels, with their data files and rectangles) next to it. And
## the remark key (F8) lets the owner click a control and type a remark, kept
## in user://ui_live/remarks/ with the panel, its data file and a screenshot.

## The user argument that turns it on (`... -- --ui-live`).
const FLAG := "--ui-live"
## Screens that can draw again from the tables join this group and have
## `ui_live_reload(paths: PackedStringArray) -> PackedStringArray` (what they
## could not use).
const GROUP := &"ui_live"
const DIR := "user://ui_live"
const POLL_SECONDS := 0.5
const REMARK_KEY := KEY_F8

## The folders watched (a test points it at a copy).
var roots: PackedStringArray = PackedStringArray(["res://data/ui"])
## Where requests are read and answers written (a test points it elsewhere).
var dir: String = DIR
## On without the argument (tests).
var forced := false
## What the last reload could not use ([] when everything was).
var errors: PackedStringArray = []

var _stamps: Dictionary = {}
var _wait := 0.0
var _overlay: CanvasLayer
var _error_label: Label
var _hint: Label
var _prompt: LineEdit
var _picking := false
var _picked: Control


## Whether live mode is wanted: the argument was given, and this is not an
## exported game (export templates lack the "editor" feature).
static func wanted(args: PackedStringArray, editor: bool) -> bool:
	return editor and FLAG in args


func _ready() -> void:
	if not forced and not wanted(OS.get_cmdline_user_args(), OS.has_feature("editor")):
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(dir + "/remarks")
	_stamps = _scan()
	_build_overlay()
	print("UiLive: watching %s; requests and remarks in %s" % [", ".join(roots), ProjectSettings.globalize_path(dir)])


func _process(delta: float) -> void:
	_wait += delta
	if _wait >= POLL_SECONDS:
		_wait = 0.0
		poll()


## Answers a screenshot request and reloads what changed on disk since the
## last poll. Returns the paths that changed.
func poll() -> PackedStringArray:
	var request := dir + "/request"
	if FileAccess.file_exists(request):
		shoot()
		DirAccess.remove_absolute(request)
	var now := _scan()
	var changed := PackedStringArray()
	for p: String in now:
		if _stamps.get(p, "") != now[p]:
			changed.append(p)
	for p: String in _stamps:
		if not now.has(p):
			changed.append(p)
	_stamps = now
	if not changed.is_empty():
		reload(changed)
	return changed


## Every .json file under the roots -> a digest of it.
func _scan() -> Dictionary:
	var out := {}
	for r: String in roots:
		_scan_dir(r, out)
	return out


func _scan_dir(path: String, out: Dictionary) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f: String in d.get_files():
		if f.get_extension() == "json":
			var p := path.path_join(f)
			out[p] = FileAccess.get_md5(p)  # mtimes have whole seconds; data/ui is small
	for sub: String in d.get_directories():
		_scan_dir(path.path_join(sub), out)


## Uses the changed files at `paths` that parse (and, for panel specs, are
## valid); the others keep their last good version and are reported. Returns
## what could not be used.
func reload(paths: PackedStringArray) -> PackedStringArray:
	var bad := PackedStringArray()
	var good := PackedStringArray()
	for p: String in paths:
		var why := _wrong_with(p)
		if why.is_empty():
			good.append(p)
		else:
			bad.append(why)
	if not good.is_empty():
		_forget(good)
		for n: Node in get_tree().get_nodes_in_group(GROUP):
			if n.has_method("ui_live_reload"):
				bad.append_array(n.call("ui_live_reload", good))
	errors = bad
	_show_errors()
	_write_json(dir + "/status.json", {"time": Time.get_datetime_string_from_system(), "used": Array(good), "errors": Array(bad)})
	return bad


## What keeps the file at `p` from being used, "" if nothing. A removed file
## is used (its table falls back to what is shipped or built in).
func _wrong_with(p: String) -> String:
	if not FileAccess.file_exists(p) or p.get_extension() != "json":
		return ""
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(p)) != OK:
		return "%s:%d: %s" % [_short(p), j.get_error_line(), j.get_error_message()]
	if p.get_base_dir().get_file() == "panels":
		var wrong := UiPanel.validate(j.data)
		if not wrong.is_empty():
			return "%s: %s" % [_short(p), "; ".join(wrong)]
	return ""


## Drops the tables read from `good` (only those: a broken one keeps its own)
## and puts the theme on the window again.
func _forget(good: PackedStringArray) -> void:
	var theme := false
	for p: String in good:
		var folder := p.get_base_dir().get_file()
		match p.get_file():
			"styles.json":
				theme = true
			"motion.json":
				UiMotion.forget()
			"sound.json":
				SoundTable.forget()
			"terrain_look.json":
				GroundLook.forget()
			"hex_layout.json":
				HexLayout.forget()
			"map_marks.json":
				MapMarks.forget()
			_:
				if folder == "panels":
					UiPanel.forget_one(p.get_file().get_basename())
				elif folder == "themes":
					theme = true
	if theme:
		UiTheme.forget()
		UiTheme.apply(get_window())


static func _short(p: String) -> String:
	var at := p.find("data/ui/")
	return p.substr(at) if at >= 0 else p.get_file()


# --- on screen ---------------------------------------------------------------

func _build_overlay() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "UiLiveOverlay"
	_overlay.layer = 120
	add_child(_overlay)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	box.offset_left = 8
	box.offset_right = -8
	box.offset_top = 48
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(box)
	_error_label = Label.new()
	_error_label.name = "Errors"
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	_error_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_error_label.add_theme_constant_override("outline_size", 4)
	_error_label.hide()
	box.add_child(_error_label)
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 4)
	_hint.hide()
	box.add_child(_hint)
	_prompt = LineEdit.new()
	_prompt.name = "Remark"
	_prompt.placeholder_text = "Remark (Enter keeps it, Esc drops it)"
	_prompt.custom_minimum_size = Vector2(480, 0)
	_prompt.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_prompt.hide()
	_prompt.text_submitted.connect(_on_remark)
	box.add_child(_prompt)


func _show_errors() -> void:
	if _error_label == null:
		return
	_error_label.text = "" if errors.is_empty() else "UI live: not used, the last good version stays:\n" + "\n".join(errors)
	_error_label.visible = not errors.is_empty()


# --- screenshots -------------------------------------------------------------

## Writes `png` and a .json beside it: the time, the window size, the scene,
## and the visible frames and panels with their data files and rectangles.
## Without a screen (headless) the picture is a schematic of the rectangles.
func shoot(png: String = "") -> Dictionary:
	if png.is_empty():
		png = dir + "/shot.png"
	var vp := get_viewport()
	var size := Vector2i(vp.get_visible_rect().size)
	var listed := on_screen()
	var img: Image = null
	if DisplayServer.get_name() != "headless" and vp.get_texture() != null:
		img = vp.get_texture().get_image()
	var schematic := img == null or img.is_empty()
	if schematic:
		img = _schematic(size, listed)
	img.save_png(png)
	var scene := get_tree().current_scene
	var info := {"time": Time.get_datetime_string_from_system(), "image": ProjectSettings.globalize_path(png),
		"schematic": schematic, "size": [size.x, size.y],
		"scene": scene.scene_file_path if scene != null else "", "errors": Array(errors), "panels": listed}
	_write_json(png.get_basename() + ".json", info)
	return info


## The visible frames and data panels: kind, id, data file, rect [x, y, w, h].
func on_screen() -> Array:
	var out := []
	_collect(get_tree().root, out)
	return out


func _collect(n: Node, out: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is UiFrame:
		var f := n as UiFrame
		out.append({"kind": "frame", "id": f.id(), "file": _layout_file(f), "rect": _rect(f)})
	elif n is UiPanel:
		var p := n as UiPanel
		if not p.spec_id().is_empty():
			out.append({"kind": "panel", "id": p.spec_id(), "file": _short(UiPanel.file_of(p.spec_id())), "rect": _rect(p)})
	for c: Node in n.get_children():
		if c != _overlay:
			_collect(c, out)


static func _rect(c: Control) -> Array:
	var r := c.get_global_rect()
	return [roundi(r.position.x), roundi(r.position.y), roundi(r.size.x), roundi(r.size.y)]


## The layout file that placed frame `f`: the source of the layout of the
## nearest screen that has one.
static func _layout_file(f: Node) -> String:
	var n := f.get_parent()
	while n != null:
		var lay: Variant = n.get("layout")
		if lay is UiLayout:
			return _short(str((lay as UiLayout).data.get("source", "")))
		n = n.get_parent()
	return ""


static func _schematic(size: Vector2i, listed: Array) -> Image:
	var img := Image.create(maxi(size.x, 1), maxi(size.y, 1), false, Image.FORMAT_RGBA8)
	img.fill(Color(0.08, 0.09, 0.1))
	for e: Dictionary in listed:
		var r: Array = e["rect"]
		var col := Color(0.4, 0.8, 1.0) if e["kind"] == "frame" else Color(1.0, 0.8, 0.3)
		var x0 := clampi(int(r[0]), 0, size.x - 1)
		var y0 := clampi(int(r[1]), 0, size.y - 1)
		var x1 := clampi(int(r[0]) + int(r[2]) - 1, 0, size.x - 1)
		var y1 := clampi(int(r[1]) + int(r[3]) - 1, 0, size.y - 1)
		for x: int in range(x0, x1 + 1):
			img.set_pixel(x, y0, col)
			img.set_pixel(x, y1, col)
		for y: int in range(y0, y1 + 1):
			img.set_pixel(x0, y, col)
			img.set_pixel(x1, y, col)
	return img


# --- remarks -----------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _overlay == null:
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.keycode == REMARK_KEY and not _prompt.visible:
			_picking = not _picking
			_say("UI live: click the control to remark on (F8 or Esc: never mind)" if _picking else "")
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_ESCAPE and (_picking or _prompt.visible):
			_end_remark()
			get_viewport().set_input_as_handled()
		return
	var click := event as InputEventMouseButton
	if _picking and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_picking = false
		_picked = control_at(click.position)
		get_viewport().set_input_as_handled()
		_say("UI live: remark on %s" % (describe(_picked).get("control", "nothing") if _picked != null else "the screen"))
		_prompt.text = ""
		_prompt.show()
		_prompt.grab_focus()


## The topmost visible control under `at` that takes the mouse (the overlay
## left out).
func control_at(at: Vector2) -> Control:
	var best: Control = null
	for c: Node in get_tree().root.get_children():
		if c != self:
			var hit := _hit(c, at)
			if hit != null:
				best = hit
	return best


func _hit(n: Node, at: Vector2) -> Control:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return null
	var found: Control = null
	if n is Control and (n as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE and (n as Control).get_global_rect().has_point(at):
		found = n
	for c: Node in n.get_children():
		var deeper := _hit(c, at)
		if deeper != null:
			found = deeper
	return found


func _on_remark(text: String) -> void:
	if not text.strip_edges().is_empty():
		var saved := remark(_picked, text.strip_edges())
		_say("UI live: remark kept in %s" % saved.get("json", ""))
	else:
		_say("")
	_prompt.hide()
	_picked = null


func _end_remark() -> void:
	_picking = false
	_picked = null
	_prompt.hide()
	_say("")


func _say(text: String) -> void:
	if _hint != null:
		_hint.text = text
		_hint.visible = not text.is_empty()


## Where control `c` comes from: its node path, its panel and frame, and the
## data files they are drawn from (the panel spec, the layout, the style).
func describe(c: Control) -> Dictionary:
	if c == null:
		return {}
	var out := {"control": str(c.get_path()), "class": c.get_class(), "rect": _rect(c)}
	var n: Node = c
	while n != null:
		if n is UiPanel and not out.has("panel") and not (n as UiPanel).spec_id().is_empty():
			out["panel"] = (n as UiPanel).spec_id()
			out["file"] = _short(UiPanel.file_of(out["panel"]))
		elif n is UiFrame and not out.has("frame"):
			out["frame"] = (n as UiFrame).id()
			out["layout"] = _layout_file(n)
		if n is Control and not out.has("style") and not String((n as Control).theme_type_variation).is_empty():
			out["style"] = String((n as Control).theme_type_variation)
			out["style_file"] = "data/ui/styles.json"
		n = n.get_parent()
	if not out.has("file"):
		out["file"] = out.get("layout", out.get("style_file", ""))
	return out


## Keeps remark `text` on control `c` (null: the screen as a whole) in
## remarks/<stamp>.json and .png, and as a line in remarks.md.
func remark(c: Control, text: String) -> Dictionary:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-") + "_%03d" % (Time.get_ticks_msec() % 1000)
	var base := dir + "/remarks/" + stamp
	DirAccess.make_dir_recursive_absolute(dir + "/remarks")
	var where := describe(c)
	var shot := shoot(base + ".png")
	var entry := {"time": shot["time"], "remark": text, "where": where, "image": shot["image"], "scene": shot["scene"]}
	_write_json(base + ".json", entry)
	var md_path := dir + "/remarks.md"
	var md := FileAccess.open(md_path, FileAccess.READ_WRITE if FileAccess.file_exists(md_path) else FileAccess.WRITE)
	if md != null:
		md.seek_end()
		md.store_line("- %s | %s | %s | %s | %s" % [stamp, where.get("panel", where.get("frame", "-")), where.get("file", "-"), text, stamp + ".png"])
	entry["json"] = ProjectSettings.globalize_path(base + ".json")
	return entry


static func _write_json(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
