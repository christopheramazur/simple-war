class_name ElementBadge
extends Control
## A creature's element as a small drawn symbol on its colour (sw-l1su.92):
## a flame, a wave, a leaf, a bolt, a rock, a swirl, a snowflake, a crescent;
## for the move library's elements (sw-l1su.99) a nut, a drop, an eye, a
## burst and a sun.
## Drawn, not a font glyph, so it reads the same on every platform and the
## shape, not only the colour, tells the elements apart. An element's
## template may name its shape with "icon"; an unknown one shows its
## initial. The tooltip gives the element's name and what it is strong
## against (its template's description).

const SHAPES: Array[String] = ["ember", "tide", "bloom", "volt", "stone", "gale", "frost", "shade",
	"alloy", "blight", "dream", "brawn", "dawn"]

var element: String = "":
	set(v):
		element = v
		queue_redraw()
## The element's template values (name, description, icon), when known.
var values: Dictionary = {}


static func make(e: String, templates: TemplateTable, px: float = 16.0) -> ElementBadge:
	var b := ElementBadge.new()
	b.name = "Element"
	b.custom_minimum_size = Vector2(px, px)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.values = templates.values_of(e) if templates != null and templates.has(e) else {}
	b.element = e
	var nm := String(b.values.get("name", e.capitalize()))
	b.tooltip_text = nm if not b.values.has("description") else "%s: %s" % [nm, b.values["description"]]
	return b


func _draw() -> void:
	if element.is_empty():
		return
	var r := minf(size.x, size.y) * 0.5
	var c := size * 0.5
	draw_icon(self, element, String(values.get("icon", element)), c, r)


## Draws element `e`'s badge (shape `icon`) at `c`, radius `r`, on any canvas.
static func draw_icon(ci: CanvasItem, e: String, icon: String, c: Vector2, r: float) -> void:
	var col := CreaturePortrait.element_color(e)
	ci.draw_circle(c, r, col)
	ci.draw_arc(c, r - 0.5, 0.0, TAU, 24, col.darkened(0.45), 1.0, true)
	var ink := Color(0.08, 0.08, 0.1) if col.get_luminance() > 0.5 else Color(0.97, 0.97, 0.97)
	var s := r * 0.62
	var w := maxf(1.2, r * 0.16)
	match icon:
		"ember":  # a flame: a teardrop pointing up
			ci.draw_colored_polygon(_teardrop(c, s), ink)
		"tide":  # two waves
			for dy: float in [-s * 0.35, s * 0.35]:
				ci.draw_polyline(_wave(c + Vector2(0, dy), s), ink, w, true)
		"bloom":  # a leaf with its vein
			ci.draw_colored_polygon(_leaf(c, s), ink)
			ci.draw_line(c + Vector2(-s * 0.6, s * 0.6), c + Vector2(s * 0.4, -s * 0.4), CreaturePortrait.element_color(e), maxf(1.0, w * 0.6), true)
		"volt":  # a bolt
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.15, -1.0) * s, c + Vector2(-0.55, 0.15) * s,
				c + Vector2(-0.05, 0.15) * s, c + Vector2(-0.2, 1.0) * s, c + Vector2(0.6, -0.2) * s, c + Vector2(0.08, -0.2) * s]), ink)
		"stone":  # a rock: an uneven hexagon
			var pts := PackedVector2Array()
			var bumps := [1.0, 0.8, 0.95, 0.85, 1.0, 0.75]
			for i in 6:
				var a := TAU * float(i) / 6.0 + 0.3
				pts.append(c + Vector2(cos(a), sin(a)) * s * float(bumps[i]))
			ci.draw_colored_polygon(pts, ink)
		"gale":  # a swirl
			ci.draw_arc(c, s * 0.85, PI * 1.1, PI * 2.6, 16, ink, w, true)
			ci.draw_arc(c + Vector2(s * 0.15, 0), s * 0.45, PI * 0.2, PI * 1.6, 12, ink, w, true)
		"frost":  # a snowflake: three crossed lines
			for i in 3:
				var a := PI * float(i) / 3.0 + PI * 0.5
				var d := Vector2(cos(a), sin(a)) * s
				ci.draw_line(c - d, c + d, ink, w, true)
		"shade":  # a crescent
			ci.draw_circle(c, s * 0.9, ink)
			ci.draw_circle(c + Vector2(s * 0.45, -s * 0.3), s * 0.75, col)
		"alloy":  # a nut: a hexagon with a hole
			var hex := PackedVector2Array()
			for i in 6:
				var a := TAU * float(i) / 6.0
				hex.append(c + Vector2(cos(a), sin(a)) * s)
			ci.draw_colored_polygon(hex, ink)
			ci.draw_circle(c, s * 0.38, col)
		"blight":  # a falling drop and two bubbles
			var drop := _teardrop(c + Vector2(-s * 0.2, s * 0.1), s * 0.8)
			ci.draw_colored_polygon(drop, ink)
			ci.draw_circle(c + Vector2(s * 0.6, -s * 0.55), s * 0.2, ink)
			ci.draw_circle(c + Vector2(s * 0.7, s * 0.25), s * 0.13, ink)
		"dream":  # an eye: an almond with its pupil
			var eye := PackedVector2Array()
			for i in 9:
				var t := float(i) / 8.0
				eye.append(c + Vector2(lerpf(-s, s, t), -sin(t * PI) * s * 0.55))
			for i in range(7, 0, -1):
				var t := float(i) / 8.0
				eye.append(c + Vector2(lerpf(-s, s, t), sin(t * PI) * s * 0.55))
			ci.draw_colored_polygon(eye, ink)
			ci.draw_circle(c, s * 0.3, col)
		"brawn":  # an impact: an eight-pointed burst
			var star := PackedVector2Array()
			for i in 16:
				var a := TAU * float(i) / 16.0 - PI * 0.5
				star.append(c + Vector2(cos(a), sin(a)) * s * (1.0 if i % 2 == 0 else 0.5))
			ci.draw_colored_polygon(star, ink)
		"dawn":  # a sun: a disc and eight rays
			ci.draw_circle(c, s * 0.45, ink)
			for i in 8:
				var a := TAU * float(i) / 8.0
				var d := Vector2(cos(a), sin(a))
				ci.draw_line(c + d * s * 0.65, c + d * s * 1.05, ink, w, true)
		_:
			var f := ThemeDB.fallback_font
			var t := (icon if not icon.is_empty() else e).substr(0, 1).to_upper()
			var fs := maxi(8, int(r * 1.3))
			var tw := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			ci.draw_string(f, c + Vector2(-tw.x * 0.5, f.get_ascent(fs) * 0.5 - 1.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)


static func _teardrop(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array([c + Vector2(0, -s * 1.05)])
	for i in 11:
		var a := PI * 0.15 - PI * 1.3 * float(i) / 10.0  # round bottom, from right to left
		pts.append(c + Vector2(cos(a) * s * 0.62, s * 0.3 - sin(a) * s * 0.62))
	return pts


static func _wave(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 9:
		var x := -1.0 + 2.0 * float(i) / 8.0
		pts.append(c + Vector2(x * s, sin(x * PI * 1.5) * s * 0.22))
	return pts


static func _leaf(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var a := c + Vector2(-s * 0.8, s * 0.8)
	var b := c + Vector2(s * 0.8, -s * 0.8)
	var n := Vector2(1, 1).normalized() * s * 0.45
	for i in 9:
		var t := float(i) / 8.0
		pts.append(a.lerp(b, t) + n * sin(t * PI))
	for i in range(7, 0, -1):
		var t := float(i) / 8.0
		pts.append(a.lerp(b, t) - n * sin(t * PI))
	return pts


## `label` with element `e`'s badge before it ("" none), in a row that lets
## the pointer through; `centre` centres both (the recruit window's title).
static func labelled(label: Label, e: String, t: TemplateTable, centre: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if centre:
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	if not e.is_empty():
		row.add_child(make(e, t, 14.0))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if not centre else Control.SIZE_SHRINK_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	return row
