class_name DebugOverlay
extends Control
## The behaviour workshop's debug overlay (sw-tho3.6, U1 B6, GDD 05 §5.7):
## draws one WorkshopDebug frame over a ContextView, using the view's camera
## (battle_area / to_view), so it pans and zooms with the battlefield.
##
## It reads frame Dictionaries only and holds no sim object: show_frame
## takes a deep copy of plain data. Layers switch on and off with set_layer:
##   ranges   each squad's longest weapon range (team colour)
##   fire     lines of fire: green solid = shot, amber dashed = blocked,
##            grey thin = out of range (or min range, no target)
##   victims  each unit's chosen victim
##   routes   route legs (anchor, then each waypoint; a square = it stops)
##   spacing  unit pairs closer than the squad's spacing limit
##   holds    hold-fire reason glyphs by each unit (HOLD_GLYPH)
##   labels   large labels: per squad its name, activity and hold reasons
##            spelt out and counted; spacing gaps in metres
## Movement (sw-ln92.2), for the viewer's own squads:
##   coherency  the radius round each anchor, and how far the farthest unit
##              is (amber once outside it, with the metres)
##   motion     each unit's velocity (a second of it) and facing
##   slots      each unit's place (slot or firing position) and a mark on a
##              unit that has just changed slot
##   footprints body (filled) and the distance it keeps (ring)
##   clearance  show_ground's squad: red where it cannot walk, amber where
##              its formation has to fold; "folded" on squads that are
##   masks      each unit's hold reason, by name
## Each layer is a canvas of its own, with an opacity and a scale (of its
## lines, marks and text; distances stay true) set by set_style. Layers for
## systems that are not built yet are listed in WAITING with their bead.
##
## Put it over the view (as its child, anchored full rect, or anywhere with
## the same screen rect); it never takes input. Without a view it fits the
## field to its own rect (F6, tests).

signal layers_changed

const LAYERS: PackedStringArray = ["ranges", "fire", "victims", "routes", "spacing", "holds", "labels",
	"coherency", "motion", "slots", "footprints", "clearance", "masks"]
## Layers that wait for the system they show -> its bead.
const WAITING: Dictionary = {"steering": "sw-ln92.3", "aims": "sw-ln92.6", "aim_error": "sw-ln92.6",
	"lanes": "sw-ln92.7", "coordination": "sw-ln92.9"}
const SHOT: Color = Color("4cd964")
const BLOCKED: Color = Color("ffb020")
const NO_SHOT: Color = Color(0.62, 0.64, 0.68, 0.55)
const VICTIM: Color = Color(1.0, 0.35, 0.75, 0.8)
const ROUTE: Color = Color("4fd2ff")
const SPACING: Color = Color("ff4d4d")
const SLOT: Color = Color("9be7c4")
const NO_WALK: Color = Color(1.0, 0.2, 0.2, 0.3)
const FOLD: Color = Color(1.0, 0.69, 0.13, 0.25)
const TEXT: Color = Color("f2f4f8")
const SHADOW: Color = Color(0, 0, 0, 0.75)
const TEAM: Dictionary = {1: Color("5aa0ff"), 2: Color("ff7a5a"), 3: Color("b98cff"), 4: Color("e6d75a")}
## Short hold glyphs (BattleActivity.Hold names); large labels spell them out.
const HOLD_GLYPH: Dictionary = {
	"UNARMED": "U", "FALLING_BACK": "F", "RELOADING": "R", "COOLDOWN": "C",
	"NO_MOVING_FIRE": "M", "MIN_RANGE": "m", "OUT_OF_RANGE": "O", "NO_LOS": "L",
	"NOT_SPOTTED": "S", "NO_TARGET": "T", "TARGET_LOST": "X",
}
const FONT_SMALL: int = 11
const FONT_MID: int = 14
const FONT_LARGE: int = 18

## The view whose camera this overlay follows (may be null).
var view: ContextView
## Layer name -> shown.
var layers: Dictionary = {
	"ranges": true, "fire": true, "victims": true, "routes": true,
	"spacing": true, "holds": true, "labels": false,
	"coherency": false, "motion": false, "slots": false, "footprints": false, "clearance": false, "masks": false,
}
## Layer name -> how strongly (0 to 1) and how large (1 = as designed).
var opacity: Dictionary = {}
var scales: Dictionary = {}
## How many times the overlay has drawn (tests, profiling).
var draws: int = 0

var _frame: Dictionary = {}
var _ground: Dictionary = {}
var _ground_image: ImageTexture
var _canvas: Dictionary = {}
## The canvas and scale of the layer being drawn.
var _on: Control
var _s: float = 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for layer in LAYERS:
		var c := Control.new()
		c.name = layer.capitalize()
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.visible = layers[layer]
		c.draw.connect(_draw_layer.bind(layer))
		add_child(c)
		_canvas[layer] = c
		opacity[layer] = 1.0
		scales[layer] = 1.0


## Follows `v`'s camera: redraws whenever the view does.
func attach(v: ContextView) -> void:
	if view != null and view.draw.is_connected(refresh):
		view.draw.disconnect(refresh)
	view = v
	if v != null:
		v.draw.connect(refresh)
	refresh()


## Draws everything again.
func refresh() -> void:
	queue_redraw()
	for c: Control in _canvas.values():
		c.queue_redraw()


## Shows a WorkshopDebug frame ({} clears).
func show_frame(frame: Dictionary) -> void:
	_frame = frame.duplicate(true)
	refresh()


## The ground the clearance layer shows (WorkshopRun.ground_of; {} = none).
func show_ground(ground: Dictionary) -> void:
	if ground == _ground:
		return
	_ground = ground
	_ground_image = null
	if not ground.is_empty():
		var img := Image.create_empty(ground["w"], ground["h"], false, Image.FORMAT_RGBA8)
		var clear: Variant = ground["clearance"]
		for i: int in ground["w"] * ground["h"]:
			if clear[i] < ground["needs"]:
				@warning_ignore("integer_division")
				img.set_pixel(i % int(ground["w"]), i / int(ground["w"]), NO_WALK if clear[i] == 0 else FOLD)
		_ground_image = ImageTexture.create_from_image(img)
	refresh()


func frame() -> Dictionary:
	return _frame


func set_layer(layer: String, on: bool) -> void:
	if not layer in LAYERS or bool(layers[layer]) == on:
		return
	layers[layer] = on
	(_canvas[layer] as Control).visible = on
	layers_changed.emit()
	refresh()


## How strongly (0 to 1) and how large `layer` draws.
func set_style(layer: String, strength: float, size_factor: float) -> void:
	if not layer in LAYERS:
		return
	opacity[layer] = clampf(strength, 0.0, 1.0)
	scales[layer] = clampf(size_factor, 0.25, 4.0)
	(_canvas[layer] as Control).modulate.a = opacity[layer]
	layers_changed.emit()
	refresh()


func is_layer_on(layer: String) -> bool:
	return bool(layers.get(layer, false))


# --- camera ------------------------------------------------------------------

## Pixels per metre.
func _k() -> float:
	var w := float(_frame.get("width", 0))
	if w <= 0.0:
		return 1.0
	if view != null:
		return view.battle_area().size.x / w
	return minf(size.x / w, size.y / maxf(float(_frame.get("height", 1)), 1.0))


## Battlefield metres to this overlay's local pixels.
func to_px(m: Vector2) -> Vector2:
	if view != null:
		return get_global_transform().affine_inverse() * (view.get_global_transform() * view.to_view(m))
	var k := _k()
	var field := Vector2(float(_frame.get("width", 0)), float(_frame.get("height", 0))) * k
	return (size - field) / 2.0 + m * k


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	draws += 1


func _draw_layer(layer: String) -> void:
	if _frame.is_empty() or float(_frame.get("width", 0)) <= 0.0:
		return
	_on = _canvas[layer]
	_s = scales[layer]
	var k := _k()
	var font := get_theme_default_font()
	var big := is_layer_on("labels")
	match layer:
		"ranges":
			_draw_ranges(k)
		"routes":
			_draw_routes()
		"fire":
			_draw_fire(_by_id("squads"))
		"victims":
			_draw_victims(_by_id("units"), k)
		"spacing":
			_draw_spacing(_by_id("units"), k, font, big)
		"holds":
			_draw_holds(k, font, big)
		"labels":
			_draw_labels(font)
		"coherency":
			_draw_coherency(k, font)
		"motion":
			_draw_motion(k)
		"slots":
			_draw_slots(k)
		"footprints":
			_draw_footprints(k)
		"clearance":
			_draw_clearance(font)
		"masks":
			_draw_masks(k, font)


func _by_id(what: String) -> Dictionary:
	var out := {}
	for d: Dictionary in _frame[what]:
		out[d["id"]] = d
	return out


func _team(player: int) -> Color:
	return TEAM.get(player, Color.WHITE)


func _p(d: Dictionary) -> Vector2:
	return to_px(Vector2(d["x"], d["y"]))


func _draw_ranges(k: float) -> void:
	for s: Dictionary in _frame["squads"]:
		var r := float(s["range"]) * k
		if r <= 0.0:
			continue
		var col := _team(s["player"])
		var c := _p(s)
		_on.draw_circle(c, r, Color(col, 0.06))
		_on.draw_arc(c, r, 0.0, TAU, maxi(24, int(r / 4.0)), Color(col, 0.55), 1.5 * _s, true)


func _draw_routes() -> void:
	for rt: Dictionary in _frame["routes"]:
		var pts := PackedVector2Array()
		for m: Vector2 in rt["points"]:
			pts.append(to_px(m))
		if pts.size() < 2:
			continue
		_on.draw_polyline(pts, Color(ROUTE, 0.85), 2.0 * _s, true)
		for i in range(1, pts.size()):
			_on.draw_circle(pts[i], 3.0 * _s, ROUTE)
		if rt["final"]:
			var e := pts[pts.size() - 1]
			_on.draw_rect(Rect2(e - Vector2(5, 5), Vector2(10, 10)), ROUTE, false, 2.0 * _s)


func _draw_fire(squads: Dictionary) -> void:
	for f: Dictionary in _frame["fire"]:
		if not squads.has(f["from"]) or not squads.has(f["to"]):
			continue
		var a := _p(squads[f["from"]])
		var b := _p(squads[f["to"]])
		match f["los"]:
			"shot":
				_on.draw_line(a, b, SHOT, 3.0 * _s, true)
				_arrow(a, b, SHOT, 10.0 * _s)
			"blocked":
				_on.draw_dashed_line(a, b, BLOCKED, 2.5 * _s, 8.0)
				_arrow(a, b, BLOCKED, 9.0 * _s)
			_:
				_on.draw_dashed_line(a, b, NO_SHOT, 1.2 * _s, 4.0)


func _arrow(a: Vector2, b: Vector2, col: Color, length: float) -> void:
	var d := (b - a)
	if d.length() < 1.0:
		return
	d = d.normalized()
	var tip := b - d * 6.0
	var side := Vector2(-d.y, d.x) * length * 0.45
	_on.draw_colored_polygon(PackedVector2Array([tip, tip - d * length + side, tip - d * length - side]), col)


func _draw_victims(units: Dictionary, k: float) -> void:
	for u: Dictionary in _frame["units"]:
		var v: int = u["victim"]
		if v < 0 or not units.has(v) or u["hp"] <= 0:
			continue
		var a := _p(u)
		var b := _p(units[v])
		_on.draw_line(a, b, VICTIM, _s, true)
		_on.draw_arc(b, maxf(k * 0.6, 3.0), 0.0, TAU, 12, VICTIM, _s, true)


func _draw_spacing(units: Dictionary, k: float, font: Font, big: bool) -> void:
	var rad := maxf(k * 0.7, 4.0)
	for v: Dictionary in _frame["spacing"]:
		if not units.has(v["a"]) or not units.has(v["b"]):
			continue
		var a := _p(units[v["a"]])
		var b := _p(units[v["b"]])
		_on.draw_line(a, b, SPACING, 2.0 * _s, true)
		_on.draw_arc(a, rad, 0.0, TAU, 16, SPACING, 2.0 * _s, true)
		_on.draw_arc(b, rad, 0.0, TAU, 16, SPACING, 2.0 * _s, true)
		if big:
			_text(font, (a + b) / 2.0 + Vector2(0, -rad - 2), "%.1f<%.1f m" % [v["gap"], v["min"]], FONT_SMALL, SPACING)


func _draw_holds(k: float, font: Font, big: bool) -> void:
	var off := Vector2(maxf(k * 0.6, 4.0), -maxf(k * 0.6, 4.0))
	for u: Dictionary in _frame["units"]:
		var h: String = u["hold"]
		if h.is_empty() or u["hp"] <= 0:
			continue
		_text(font, _p(u) + off, HOLD_GLYPH.get(h, "?"), FONT_MID if big else FONT_SMALL, BLOCKED)


## One block per squad: name and player, activity, then its units' hold
## reasons counted (spelt out).
func _draw_labels(font: Font) -> void:
	var holds := {}
	for u: Dictionary in _frame["units"]:
		var h: String = u["hold"]
		if h.is_empty() or u["hp"] <= 0:
			continue
		var per: Dictionary = holds.get(u["squad"], {})
		per[h] = int(per.get(h, 0)) + 1
		holds[u["squad"]] = per
	for s: Dictionary in _frame["squads"]:
		var lines: Array = [
			["%s · P%d" % [s["label"], s["player"]], FONT_LARGE, _team(s["player"]).lightened(0.3)],
			[_words(s["activity"]), FONT_LARGE, TEXT],
		]
		var per: Dictionary = holds.get(s["id"], {})
		if not per.is_empty():
			var parts := PackedStringArray()
			for h: String in per:
				parts.append("%s %d" % [_words(h), per[h]])
			lines.append([", ".join(parts), FONT_MID, BLOCKED])
		# Odd players' blocks sit left of the squad, even players' right, so
		# two squads in contact keep their labels apart.
		var left := int(s["player"]) % 2 == 1
		var y := _p(s).y - 30.0
		for line: Array in lines:
			var w := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, int(line[1] * _s)).x
			var x := _p(s).x - 18.0 - w if left else _p(s).x + 18.0
			_text(font, Vector2(x, y), line[0], line[1], line[2])
			y += float(line[1]) * _s + 2.0


func _draw_coherency(k: float, font: Font) -> void:
	for s: Dictionary in _frame["squads"]:
		if not s.has("anchor"):
			continue
		var c := to_px(s["anchor"])
		var out: bool = s["stretch"] > s["coherency"]
		var col := BLOCKED if out else _team(s["player"])
		_on.draw_arc(c, float(s["coherency"]) * k, 0.0, TAU, 48, col, 1.5 * _s, true)
		_on.draw_arc(c, float(s["stretch"]) * k, 0.0, TAU, 48, Color(col, 0.35), _s, true)
		_on.draw_circle(c, 3.0 * _s, col)
		_text(font, c + Vector2(6, -6), "%.1f / %.1f m" % [s["stretch"], s["coherency"]], FONT_SMALL, col)


func _draw_motion(k: float) -> void:
	for u: Dictionary in _frame["units"]:
		if not u.has("velocity"):
			continue
		var c := _p(u)
		_on.draw_line(c, c + Vector2.from_angle(u["facing"]) * maxf(k, 6.0) * _s, TEXT, 1.5 * _s, true)
		var v: Vector2 = u["velocity"]
		if v.length() > 0.05:
			_on.draw_line(c, c + v * k, ROUTE, 2.0 * _s, true)
			_arrow(c, c + v * k, ROUTE, 6.0 * _s)


func _draw_slots(k: float) -> void:
	for u: Dictionary in _frame["units"]:
		if not u.has("goal"):
			continue
		var g := to_px(u["goal"])
		var r := maxf(k * 0.3, 2.5) * _s
		_on.draw_line(_p(u), g, Color(SLOT, 0.5), _s, true)
		_on.draw_rect(Rect2(g - Vector2(r, r), Vector2(r, r) * 2.0), SLOT, false, _s)
		if u["slot"] != u["slot_was"]:
			_on.draw_arc(_p(u), maxf(k, 6.0) * _s, 0.0, TAU, 16, SPACING, 2.0 * _s, true)


func _draw_footprints(k: float) -> void:
	for u: Dictionary in _frame["units"]:
		if not u.has("body"):
			continue
		var col := _team(u["player"])
		_on.draw_circle(_p(u), float(u["body"]) * k, Color(col, 0.35))
		_on.draw_arc(_p(u), float(u["apart"]) * k, 0.0, TAU, 20, Color(col, 0.8), _s, true)


func _draw_clearance(font: Font) -> void:
	if _ground_image != null:
		var a := to_px(Vector2.ZERO)
		_on.draw_texture_rect(_ground_image, Rect2(a, to_px(Vector2(_ground["w"], _ground["h"])) - a), false)
	for s: Dictionary in _frame["squads"]:
		if s.has("fits") and not s["fits"]:
			_text(font, to_px(s["anchor"]) + Vector2(6, 14), "folded", FONT_SMALL, BLOCKED)


func _draw_masks(k: float, font: Font) -> void:
	var off := Vector2(maxf(k * 0.6, 4.0), maxf(k * 0.6, 4.0))
	for u: Dictionary in _frame["units"]:
		if u["hp"] > 0 and not String(u["hold"]).is_empty():
			_text(font, _p(u) + off, _words(u["hold"]), FONT_SMALL, TEXT)


static func _words(name: String) -> String:
	return name.to_lower().replace("_", " ")


func _text(font: Font, at: Vector2, text: String, fs: int, col: Color) -> void:
	fs = maxi(int(fs * _s), 1)
	_on.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, SHADOW)
	_on.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
