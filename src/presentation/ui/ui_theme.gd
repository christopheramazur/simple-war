class_name UiTheme
extends RefCounted
## The game's look as data (sw-ll4.26; the Theme part of sw-ll4.9). A
## profile is a small JSON file: colours, text size, border width, corner
## radius and padding. This turns the chosen profile into one Godot Theme
## and puts it on the window, so every menu, panel, dropdown and field is
## styled from one place.
##
## Shipped profiles live in `res://data/ui/themes/`; a player's own go in
## `user://ui_themes/` (same format; a file with a shipped profile's id
## replaces it). The chosen profile's id is the `ui_theme` setting.
##
## What a player needs to tell apart is drawn apart: fields that take
## input (text boxes, number boxes, dropdowns, lists) share the `field`
## colour and its border; things that act when pressed (buttons, tabs)
## share the `button` colours; panels and plain text have neither.
##
## Screens never pick colours or sizes themselves (sw-ijp.1). They name a
## style from `res://data/ui/styles.json` through `theme_type_variation`:
## `<Size><Tone>Label` (SmallDimLabel, HeroGoodLabel), `<Tone>Bar`, and the
## panels, gaps, special labels and buttons listed there. Each is built from
## the profile, so every theme reaches every screen. (PrimaryButton alone is
## made here: its faces are shades of the accent.)

const SHIPPED_DIR := "res://data/ui/themes"
const USER_DIR := "user://ui_themes"
const STYLES_PATH := "res://data/ui/styles.json"
const DEFAULT_ID := "default"
## Used for anything a profile leaves out.
const FALLBACK: Dictionary = {
	"id": "default", "name": "Default (dark)", "font_size": 16, "border_width": 1, "corner_radius": 3, "padding": 8,
	"colors": {
		"background": "0d1217", "panel": "171e25", "text": "e8eae4", "dim": "8a93a3", "accent": "edb84c",
		"button": "27323d", "button_border": "465565", "button_hover": "33424f", "button_pressed": "41525f",
		"field": "0b1014", "field_border": "566879", "selection": "30506b",
		"soft": "bfc7cc", "line": "2f3b46", "good": "7bd389", "bad": "ee7a5f",
		"overlay": "121920", "shade": "05080b",
		"stamina": "5bb6d9", "instinct": "b38be0", "morale": "74d18a", "prowess": "e6b450", "legend": "e07ab0",
	},
}

## Where the named styles are read from (a test points it elsewhere).
static var styles_path: String = STYLES_PATH
static var _profiles: Dictionary = {}
static var _loaded: bool = false
static var _styles: Dictionary = {}
static var _fonts: Dictionary = {}


## Every profile by id: the shipped ones, then the player's own.
static func profiles() -> Dictionary:
	if not _loaded:
		_loaded = true
		_profiles = {DEFAULT_ID: FALLBACK.duplicate(true)}
		for dir: String in [SHIPPED_DIR, USER_DIR]:
			var d := DirAccess.open(dir)
			if d == null:
				continue
			var files := Array(d.get_files())
			files.sort()
			for f: String in files:
				if not f.ends_with(".json"):
					continue
				var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + f))
				if data is Dictionary and not str((data as Dictionary).get("id", "")).is_empty():
					_profiles[str(data["id"])] = complete(data)
	return _profiles


## Reads the profile and style files again when next asked (one was changed).
static func forget() -> void:
	_loaded = false
	_styles = {}


## The named styles (data/ui/styles.json).
static func styles() -> Dictionary:
	if _styles.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(styles_path))
		if data is Dictionary:
			_styles = data
		else:
			push_error("UiTheme: can't read %s" % styles_path)
	return _styles


## A label in a named style.
static func label(text: String, style: String = "", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## A button in a named style ("" for the plain one), its text on the side the
## style says.
static func button(text: String, style: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = style
	if str(_button_spec(style).get("align", "")) == "left":
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b


## Keeps a button as wide as the longest of the texts it shows in turn, so
## nothing beside it moves when its text changes.
static func hold_width(b: Button, texts: Array) -> void:
	var font := b.get_theme_font(&"font")
	var px := b.get_theme_font_size(&"font_size")
	var w := 0.0
	for t: String in texts:
		w = maxf(w, font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
	b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, ceilf(w + b.get_theme_stylebox(&"normal").get_minimum_size().x))


## The name beside a row's control: it wraps rather than being cut, and hears
## the pointer, so a help line can follow it.
static func row_label(text: String, width: float = 0.0) -> Label:
	var l := label(text, "", true)
	l.custom_minimum_size.x = width
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l


## A flat panel in a named style, filling its parent.
static func backdrop(style: String) -> Panel:
	var p := Panel.new()
	p.theme_type_variation = style
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	return p


## Profile ids in menu order: the default first, then by name.
static func ids() -> PackedStringArray:
	var all := profiles()
	var rest: Array = all.keys().filter(func(k: String) -> bool: return k != DEFAULT_ID)
	rest.sort_custom(func(a: String, b: String) -> bool: return str(all[a]["name"]) < str(all[b]["name"]))
	var out := PackedStringArray([DEFAULT_ID])
	out.append_array(PackedStringArray(rest))
	return out


static func profile(id: String) -> Dictionary:
	var all := profiles()
	return all[id] if all.has(id) else all[DEFAULT_ID]


## A profile with everything it leaves out filled in from the fallback.
static func complete(p: Dictionary) -> Dictionary:
	var out := FALLBACK.duplicate(true)
	for k: String in p:
		if k == "colors" and p[k] is Dictionary:
			for c: String in p[k]:
				if Color.html_is_valid(str(p[k][c])):
					out["colors"][c] = str(p[k][c])
		elif k != "colors":
			out[k] = p[k]
	return out


static func color(p: Dictionary, name: String) -> Color:
	return Color.html(str(p["colors"].get(name, FALLBACK["colors"][name])))


## Puts the chosen profile's theme on a window (every Control in it
## inherits it).
static func apply(window: Window, id: String = "") -> void:
	if window == null:
		return
	if id.is_empty():
		id = str(GameSettings.value("ui_theme"))
	window.theme = build(profile(id))
	if window.is_inside_tree():
		UiTooltip.install(window.get_tree())


## Themes a window nothing has themed yet (a scene run on its own, F6).
static func ensure(window: Window) -> void:
	if window != null and window.theme == null:
		apply(window)


## A Godot Theme made from a profile.
static func build(p: Dictionary) -> Theme:
	var t := Theme.new()
	var size := int(p["font_size"])
	var bw := int(p["border_width"])
	var rad := int(p["corner_radius"])
	var pad := int(p["padding"])
	var text := color(p, "text")
	var dim := color(p, "dim")
	var accent := color(p, "accent")
	t.default_font_size = size
	t.default_font = font("body")
	# Buttons: things that act when pressed.
	var b_normal := _box(color(p, "button"), color(p, "button_border"), bw, rad, pad)
	var b_hover := _box(color(p, "button_hover"), accent, bw, rad, pad)
	# Pressed and toggled on: a darker face with a light rim and a thick
	# bottom edge, so it never reads as the focus ring (an accent outline of
	# even weight; GDD 08 §8.6, sw-nlv4.8 O5).
	var b_pressed := _box(color(p, "button_pressed"), color(p, "soft"), bw, rad, pad)
	b_pressed.border_width_bottom = maxi(bw, 1) + 2
	var b_off := _box(Color(color(p, "button"), 0.5), Color(color(p, "button_border"), 0.4), bw, rad, pad)
	var focus := _box(Color(0, 0, 0, 0), accent, maxi(bw, 1) + 1, rad, pad)
	_raise(b_normal)
	_raise(b_hover)
	for type: String in ["Button", "MenuButton"]:
		t.set_stylebox("normal", type, b_normal)
		t.set_stylebox("hover", type, b_hover)
		t.set_stylebox("pressed", type, b_pressed)
		t.set_stylebox("hover_pressed", type, b_pressed)
		t.set_stylebox("disabled", type, b_off)
		t.set_stylebox("focus", type, focus)
		_font_colors(t, type, text, dim)
		t.set_font("font", type, font("strong"))
	# The one primary action on a screen (End turn, Play again, Start):
	# filled with the accent, so it reads as the main choice even when focus
	# sits elsewhere, and outlined, so not by colour alone (GDD 08 §8.2).
	t.set_type_variation("PrimaryButton", "Button")
	var ink := color(p, "background")
	var faces := {"normal": accent, "hover": accent.lightened(0.18), "pressed": accent.darkened(0.18), "hover_pressed": accent.darkened(0.12)}
	for st: String in faces:
		var face := _box(faces[st], accent.lightened(0.35), maxi(bw, 1), rad, pad + 4)
		_raise(face, st.ends_with("pressed"))
		t.set_stylebox(st, "PrimaryButton", face)
	for c: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "PrimaryButton", ink)
	t.set_font("font", "PrimaryButton", font("head"))
	# An accent ring would vanish on the accent face: a pale one.
	t.set_stylebox("focus", "PrimaryButton", _box(Color(0, 0, 0, 0), text, maxi(bw, 1) + 1, rad, pad))
	t.set_stylebox("disabled", "PrimaryButton", b_off)
	# Fields: things that take input. Dropdowns are fields, not buttons.
	var f_normal := _box(color(p, "field"), color(p, "field_border"), maxi(bw, 1), rad, pad)
	var f_hover := _box(color(p, "field"), accent, maxi(bw, 1), rad, pad)
	var f_off := _box(Color(color(p, "field"), 0.5), Color(color(p, "field_border"), 0.4), maxi(bw, 1), rad, pad)
	t.set_stylebox("normal", "OptionButton", f_normal)
	t.set_stylebox("hover", "OptionButton", f_hover)
	t.set_stylebox("pressed", "OptionButton", f_hover)
	t.set_stylebox("disabled", "OptionButton", f_off)
	t.set_stylebox("focus", "OptionButton", focus)
	_font_colors(t, "OptionButton", text, dim)
	for type: String in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, f_normal)
		t.set_stylebox("focus", type, f_hover)
		t.set_stylebox("read_only", type, f_off)
		t.set_color("font_color", type, text)
		t.set_color("font_placeholder_color", type, Color(dim, 0.7))
		t.set_color("caret_color", type, accent)
		t.set_color("selection_color", type, color(p, "selection"))
	for type: String in ["ItemList", "Tree"]:
		t.set_stylebox("panel", type, _box(color(p, "field"), color(p, "field_border"), maxi(bw, 1), rad, 4))
		t.set_stylebox("focus", type, focus)
		t.set_stylebox("selected", type, _box(color(p, "selection"), Color(0, 0, 0, 0), 0, 2, 2))
		t.set_stylebox("selected_focus", type, _box(color(p, "selection"), Color(0, 0, 0, 0), 0, 2, 2))
		t.set_color("font_color", type, text)
		t.set_color("font_selected_color", type, Color.WHITE)
	# Check boxes show "on" by their check mark or switch, not by a box: they
	# would otherwise take the button's pressed face (sw-nlv4.8 O5, A1).
	var c_flat := _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, rad, pad)
	var c_hover := _box(Color(color(p, "button_hover"), 0.5), Color(0, 0, 0, 0), 0, rad, pad)
	for type: String in ["CheckBox", "CheckButton"]:
		_font_colors(t, type, text, dim)
		t.set_color("font_pressed_color", type, text)
		t.set_stylebox("focus", type, focus)
		for state: String in ["normal", "pressed", "disabled"]:
			t.set_stylebox(state, type, c_flat)
		for state: String in ["hover", "hover_pressed"]:
			t.set_stylebox(state, type, c_hover)
	# Godot's own boxes are dark grey, lost on a dark panel: an outlined box
	# when off, a filled box with a tick when on.
	var box_size := clampi(size + 2, 16, 28)
	var soft := color(p, "soft")
	t.set_icon("unchecked", "CheckBox", _check_icon(false, soft, accent, color(p, "background"), box_size, 1.0))
	t.set_icon("checked", "CheckBox", _check_icon(true, soft, accent, color(p, "background"), box_size, 1.0))
	t.set_icon("unchecked_disabled", "CheckBox", _check_icon(false, soft, accent, color(p, "background"), box_size, 0.4))
	t.set_icon("checked_disabled", "CheckBox", _check_icon(true, soft, accent, color(p, "background"), box_size, 0.4))
	# Popups, tooltips, tabs, text.
	t.set_stylebox("panel", "PopupMenu", _box(color(p, "panel"), color(p, "field_border"), maxi(bw, 1), rad, 6))
	t.set_stylebox("hover", "PopupMenu", _box(color(p, "selection"), Color(0, 0, 0, 0), 0, 2, 2))
	t.set_color("font_color", "PopupMenu", text)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "TooltipPanel", _box(color(p, "background"), accent, 1, rad, 8))
	t.set_color("font_color", "TooltipLabel", text)
	t.set_font_size("font_size", "TooltipLabel", maxi(size - 2, 10))
	t.set_stylebox("tab_selected", "TabContainer", _box(color(p, "panel"), accent, bw, rad, pad))
	t.set_stylebox("tab_unselected", "TabContainer", _box(color(p, "background"), color(p, "button_border"), bw, rad, pad))
	t.set_stylebox("tab_hovered", "TabContainer", b_hover)
	t.set_stylebox("panel", "TabContainer", _box(color(p, "panel"), Color(0, 0, 0, 0), 0, 0, 6))
	t.set_color("font_selected_color", "TabContainer", text)
	t.set_color("font_unselected_color", "TabContainer", dim)
	t.set_color("font_hovered_color", "TabContainer", text)
	# A bare tab bar (the options tabs): the same tabs, plus a focus ring.
	# Selected: a thick accent top edge only, unlike the even focus ring.
	var tab_on := _box(color(p, "panel"), accent, 0, rad, pad)
	tab_on.border_width_top = maxi(bw, 1) + 2
	t.set_stylebox("tab_selected", "TabBar", tab_on)
	t.set_stylebox("tab_unselected", "TabBar", _box(color(p, "background"), color(p, "button_border"), bw, rad, pad))
	t.set_stylebox("tab_hovered", "TabBar", b_hover)
	t.set_stylebox("tab_focus", "TabBar", focus)
	t.set_color("font_selected_color", "TabBar", text)
	t.set_color("font_unselected_color", "TabBar", dim)
	t.set_color("font_hovered_color", "TabBar", text)
	t.set_color("font_color", "Label", text)
	t.set_color("default_color", "RichTextLabel", text)
	var line := StyleBoxLine.new()
	line.color = Color(color(p, "field_border"), 0.7)
	t.set_stylebox("separator", "HSeparator", line)
	t.set_stylebox("background", "ProgressBar", _box(color(p, "field"), color(p, "line"), 1, 2, 0))
	t.set_stylebox("fill", "ProgressBar", _box(accent, Color(0, 0, 0, 0), 0, 2, 0))
	# Thin scroll bars: a track you barely see and a grabber you can.
	for type: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", type, _box(Color(color(p, "field"), 0.5), Color(0, 0, 0, 0), 0, 4, 4))
		t.set_stylebox("grabber", type, _box(color(p, "button_border"), Color(0, 0, 0, 0), 0, 4, 4))
		t.set_stylebox("grabber_highlight", type, _box(color(p, "field_border"), Color(0, 0, 0, 0), 0, 4, 4))
		t.set_stylebox("grabber_pressed", type, _box(accent, Color(0, 0, 0, 0), 0, 4, 4))
	# Sliders: a groove filled up to a grabber you can see, brighter in hand.
	for type: String in ["HSlider", "VSlider"]:
		var groove := _box(color(p, "field"), color(p, "field_border"), 1, 4, 0)
		var filled := _box(accent.darkened(0.25), Color(0, 0, 0, 0), 0, 4, 0)
		for sb: StyleBoxFlat in [groove, filled]:
			for side: Side in ([SIDE_TOP, SIDE_BOTTOM] if type == "HSlider" else [SIDE_LEFT, SIDE_RIGHT]):
				sb.set_content_margin(side, 4)
		t.set_stylebox("slider", type, groove)
		t.set_stylebox("grabber_area", type, filled)
		t.set_stylebox("grabber_area_highlight", type, _box(accent, Color(0, 0, 0, 0), 0, 4, 0))
		t.set_stylebox("focus", type, focus)
		t.set_icon("grabber", type, _knob_icon(soft, color(p, "background"), box_size))
		t.set_icon("grabber_highlight", type, _knob_icon(accent, color(p, "background"), box_size))
		t.set_icon("grabber_disabled", type, _knob_icon(Color(soft, 0.4), color(p, "background"), box_size))
	t.set_font("font", "TabBar", font("strong"))
	t.set_font("font", "TabContainer", font("strong"))
	t.set_type_variation("MenuSide", "MarginContainer")
	for m: Array in [["left", 72], ["top", 16], ["right", 24], ["bottom", 16]]:
		t.set_constant("margin_" + String(m[0]), "MenuSide", int(m[1]))
	_add_styles(t, p)
	return t


## The game's type, by role: "body" text, "strong" (buttons, card names),
## "head" (titles) and "display" (the wordmark, wide). A narrow sans with real
## weights where the system has one, else Godot's own font made bolder, so
## the hierarchy survives on every machine.
static func font(role: String) -> Font:
	if _fonts.has(role):
		return _fonts[role]
	var weight: int = {"body": 400, "strong": 600, "head": 700, "display": 700}.get(role, 400)
	var out: Font
	if OS.get_system_font_path("Bahnschrift").is_empty():
		var v := FontVariation.new()
		v.base_font = ThemeDB.fallback_font
		v.variation_embolden = {"body": 0.0, "strong": 0.35, "head": 0.6, "display": 0.8}.get(role, 0.0)
		out = v
	else:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift"])
		f.font_weight = weight
		f.fallbacks = [ThemeDB.fallback_font]
		out = f
	if role == "display":
		var wide := FontVariation.new()
		wide.base_font = out
		wide.spacing_glyph = 6
		out = wide
	_fonts[role] = out
	return out


## A soft shadow under a button, so it reads as a thing to press; `down`
## takes it away.
static func _raise(sb: StyleBoxFlat, down: bool = false) -> void:
	sb.shadow_color = Color(0, 0, 0, 0.0 if down else 0.35)
	sb.shadow_size = 0 if down else 2
	sb.shadow_offset = Vector2(0, 1)


## The named styles, built from the profile. Text sizes are written for the
## default size and grow with the profile's.
static func _add_styles(t: Theme, p: Dictionary) -> void:
	var s := styles()
	var scale := float(p["font_size"]) / float(FALLBACK["font_size"])
	var sizes: Dictionary = s.get("text_sizes", {})
	var tones: Dictionary = s.get("tones", {})
	for size_name: String in sizes:
		for tone: String in tones:
			if not (size_name + tone).is_empty():
				_add_label(t, size_name + tone + "Label", {"size": sizes[size_name], "color": tones[tone],
					"font": "head" if int(sizes[size_name]) >= 18 else ("strong" if tone == "Accent" else "body")}, p, scale)
	for tone: String in tones:
		if not tone.is_empty():
			_add_panel(t, tone + "Bar", {"bg": tones[tone]}, p)
	var labels: Dictionary = s.get("labels", {})
	for style: String in labels:
		_add_label(t, style, labels[style], p, scale)
	var panels: Dictionary = s.get("panels", {})
	for style: String in panels:
		_add_panel(t, style, panels[style], p)
	var buttons: Dictionary = s.get("buttons", {})
	for style: String in buttons:
		_add_button(t, style, _button_spec(style), p, scale)
	var gaps: Dictionary = s.get("gaps", {})
	for style: String in gaps:
		var g: Variant = gaps[style]
		var h := int(g["h"]) if g is Dictionary else int(g)
		var v := int(g["v"]) if g is Dictionary else int(g)
		t.set_type_variation(style, "Container")
		t.set_constant("separation", style, h)
		t.set_constant("h_separation", style, h)
		t.set_constant("v_separation", style, v)


## Works on a Label and on a RichTextLabel.
static func _add_label(t: Theme, style: String, d: Dictionary, p: Dictionary, scale: float) -> void:
	t.set_type_variation(style, "Label")
	var size := int(d.get("size", 0))
	if size > 0:
		t.set_font_size("font_size", style, roundi(size * scale))
		t.set_font_size("normal_font_size", style, roundi(size * scale))
	if not str(d.get("color", "")).is_empty():
		t.set_color("font_color", style, _resolve(p, d["color"]))
		t.set_color("default_color", style, _resolve(p, d["color"]))
	if d.has("outline"):
		t.set_color("font_outline_color", style, _resolve(p, d["outline"]))
		t.set_constant("outline_size", style, int(d.get("outline_size", 0)))
	if d.has("font"):
		t.set_font("font", style, font(str(d["font"])))
		t.set_font("normal_font", style, font(str(d["font"])))
	if d.has("line_spacing"):
		t.set_constant("line_spacing", style, int(d["line_spacing"]))
	# A strip behind the text, for a line that lies over the map.
	if d.has("bg"):
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(_resolve(p, d["bg"]), float(d.get("alpha", 1.0)))
		var m: Array = d.get("margin", [0, 0, 0, 0])
		sb.content_margin_left = m[0]
		sb.content_margin_top = m[1]
		sb.content_margin_right = m[2]
		sb.content_margin_bottom = m[3]
		t.set_stylebox("normal", style, sb)


## What the table says of button style `style`, with what it leaves to the one it
## is "like" filled in.
static func _button_spec(style: String) -> Dictionary:
	var all: Dictionary = styles().get("buttons", {})
	var d: Dictionary = all.get(style, {})
	return (all[d["like"]] as Dictionary).merged(d, true) if d.has("like") else d


## A button style: "like" (another one, for what this one does not say),
## "size" (text), "font", "color" (at rest), "margin_x" and
## "margin_y" (else the profile's padding, plus "pad"), "align" (read by
## `button`) and "faces": normal, hover, pressed (also toggled on), disabled
## and focus, each written like a panel. A face left out is the plain
## button's, but hover_pressed follows pressed, and disabled follows normal.
static func _add_button(t: Theme, style: String, d: Dictionary, p: Dictionary, scale: float) -> void:
	t.set_type_variation(style, "Button")
	if d.has("size"):
		t.set_font_size("font_size", style, roundi(int(d["size"]) * scale))
	if d.has("font"):
		t.set_font("font", style, font(str(d["font"])))
	if d.has("color"):
		t.set_color("font_color", style, _resolve(p, d["color"]))
		t.set_color("font_focus_color", style, _resolve(p, d["color"]))
	var faces: Dictionary = d.get("faces", {})
	var pad := int(p["padding"]) + int(d.get("pad", 0))
	@warning_ignore("integer_division")
	var margin := Vector2i(int(d.get("margin_x", pad)), int(d.get("margin_y", pad / 2)))
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var from: String = {"hover_pressed": "pressed", "disabled": "normal"}.get(state, state)
		var face: Dictionary = faces.get(state, faces.get(from, {}))
		var sb: StyleBoxFlat
		if face.is_empty():
			sb = (t.get_stylebox(state, "Button") as StyleBoxFlat).duplicate()
		else:
			sb = _flat(face, p, int(p["corner_radius"]))
		sb.content_margin_left = margin.x
		sb.content_margin_right = margin.x
		sb.content_margin_top = margin.y
		sb.content_margin_bottom = margin.y
		t.set_stylebox(state, style, sb)


static func _add_panel(t: Theme, style: String, d: Dictionary, p: Dictionary) -> void:
	t.set_type_variation(style, "PanelContainer")
	t.set_stylebox("panel", style, _flat(d, p))


## A box as styles.json writes it: "bg", "alpha", "border", "border_width",
## "radius", "edge", "shadow" and "margin" (one number, or left, top, right,
## bottom).
static func _flat(d: Dictionary, p: Dictionary, radius: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(_resolve(p, d["bg"]), float(d.get("alpha", 1.0)))
	var width := int(d.get("border_width", 0))
	if width > 0:
		sb.border_color = _resolve(p, d["border"])
		sb.set_border_width_all(maxi(width, int(p["border_width"])))
	sb.set_corner_radius_all(int(d.get("radius", radius)))
	# "edge": one thick side in its own colour ({"side", "width", "color"}).
	# It takes the border's colour, so it is for panels without a border.
	if d.has("edge"):
		var e: Dictionary = d["edge"]
		sb.border_color = _resolve(p, e["color"])
		sb.set_border_width({"left": SIDE_LEFT, "top": SIDE_TOP, "right": SIDE_RIGHT, "bottom": SIDE_BOTTOM}[str(e["side"])], int(e["width"]))
	if d.has("shadow"):
		sb.shadow_size = int(d["shadow"])
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_offset = Vector2(0, 2)
	var m: Variant = d.get("margin")
	if m is Array:
		sb.content_margin_left = m[0]
		sb.content_margin_top = m[1]
		sb.content_margin_right = m[2]
		sb.content_margin_bottom = m[3]
	elif m != null:
		sb.set_content_margin_all(m)
	return sb


## A profile colour by name, or a literal hex colour.
static func _resolve(p: Dictionary, name: Variant) -> Color:
	var key := str(name)
	if p["colors"].has(key):
		return Color.html(str(p["colors"][key]))
	if not Color.html_is_valid(key):
		push_error("UiTheme: unknown colour '%s'" % key)
		return Color.MAGENTA
	return Color.html(key)


static func _font_colors(t: Theme, type: String, text: Color, dim: Color) -> void:
	t.set_color("font_color", type, text)
	t.set_color("font_hover_color", type, Color.WHITE)
	t.set_color("font_pressed_color", type, Color.WHITE)
	t.set_color("font_focus_color", type, text)
	t.set_color("font_disabled_color", type, Color(dim, 0.6))


## A check box icon `px` square: off, an outline in `line`; on, filled with
## `fill` and ticked in `tick`. `alpha` dims it (disabled).
static func _check_icon(on: bool, line: Color, fill: Color, tick: Color, px: int, alpha: float) -> ImageTexture:
	var img := Image.create_empty(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var edge := Color(fill if on else line, alpha)
	var w := maxi(2, roundi(px / 9.0))
	for y in px:
		for x in px:
			var inner := x >= w and y >= w and x < px - w and y < px - w
			if not inner:
				img.set_pixel(x, y, edge)
			elif on:
				img.set_pixel(x, y, Color(fill, alpha))
	if on:
		# The tick: down from the left third, then up to the top right.
		var a := Vector2(px * 0.24, px * 0.52)
		var b := Vector2(px * 0.42, px * 0.72)
		var c := Vector2(px * 0.78, px * 0.30)
		for seg: Array in [[a, b], [b, c]]:
			var steps := int(px * 2)
			for i in steps + 1:
				var pt: Vector2 = (seg[0] as Vector2).lerp(seg[1], float(i) / steps)
				for dy in range(-1, w):
					for dx in range(-1, w):
						var q := Vector2i(int(pt.x) + dx, int(pt.y) + dy)
						if q.x >= 0 and q.y >= 0 and q.x < px and q.y < px:
							img.set_pixelv(q, Color(tick, alpha))
	return ImageTexture.create_from_image(img)


## A slider's grabber: a round knob with a dark rim.
static func _knob_icon(face: Color, rim: Color, px: int) -> ImageTexture:
	var img := Image.create_empty(px, px, false, Image.FORMAT_RGBA8)
	var c := Vector2.ONE * (px - 1) / 2.0
	var r := px / 2.0
	for y in px:
		for x in px:
			var d := Vector2(x, y).distance_to(c)
			var col := rim.lerp(face, clampf(r - 1.5 - d, 0.0, 1.0))
			img.set_pixel(x, y, Color(col, clampf(r - d, 0.0, 1.0) * face.a))
	return ImageTexture.create_from_image(img)


static func _box(bg: Color, border: Color, width: int, radius: int, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	@warning_ignore("integer_division")
	sb.content_margin_top = pad / 2
	@warning_ignore("integer_division")
	sb.content_margin_bottom = pad / 2
	return sb
