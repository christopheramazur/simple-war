class_name MapGlyphs
extends RefCounted
## The overworld's site symbols, drawn as shapes so they stay crisp at every
## zoom: a dark-rimmed disc in the site's colour with a pale symbol on it.
## Which site has which symbol is in data/ui/terrain_look.json ("glyph").

const INK := Color("f4efe0")
const RIM := Color("0d1217")


## The symbol for site `id` ("" when the table names none).
static func kind(id: String) -> String:
	var d: Variant = GroundLook.table().get(id)
	return str((d as Dictionary).get("glyph", "")) if d is Dictionary else ""


## A disc with symbol `what` centred at `at`, `r` px in radius; `shade` dims
## it (a site remembered but out of sight).
static func draw(ci: CanvasItem, what: String, at: Vector2, r: float, base: Color, shade: float) -> void:
	var dark := base.darkened(0.42)
	var fill := Color(dark.r * shade, dark.g * shade, dark.b * shade)
	ci.draw_circle(at + Vector2(0.0, r * 0.14), r * 1.08, Color(0, 0, 0, 0.35))
	ci.draw_circle(at, r, RIM)
	ci.draw_circle(at, r * 0.88, fill)
	var ink := Color(INK.r * shade, INK.g * shade, INK.b * shade)
	if r < 5.0:
		return
	var u := r * 0.60  # the symbol's half size
	match what:
		"house":
			_house(ci, at + Vector2(0, u * 0.1), u, ink, fill)
		"town":
			_house(ci, at + Vector2(-u * 0.42, u * 0.25), u * 0.62, ink, fill)
			_house(ci, at + Vector2(u * 0.42, -u * 0.05), u * 0.72, ink, fill)
		"tower":
			_poly(ci, at, u, [-0.62, 1.0, -0.62, -0.45, 0.62, -0.45, 0.62, 1.0], ink)
			for x: float in [-0.8, -0.22, 0.36]:
				_poly(ci, at, u, [x, -0.4, x, -0.95, x + 0.44, -0.95, x + 0.44, -0.4], ink)
			_poly(ci, at, u, [-0.2, 1.0, -0.2, 0.3, 0.2, 0.3, 0.2, 1.0], fill)
		"barracks":
			_poly(ci, at, u, [-0.7, 1.0, -0.7, -1.0, -0.5, -1.0, -0.5, 1.0], ink)
			_poly(ci, at, u, [-0.5, -0.95, 0.95, -0.5, -0.5, 0.05], ink)
		"crate":
			_poly(ci, at, u, [-0.85, -0.7, 0.85, -0.7, 0.85, 0.8, -0.85, 0.8], ink)
			ci.draw_line(at + Vector2(-0.85, -0.2) * u, at + Vector2(0.85, -0.2) * u, fill, maxf(u * 0.16, 1.0))
			_poly(ci, at, u, [-0.17, -0.35, 0.17, -0.35, 0.17, 0.2, -0.17, 0.2], fill)
		"arms":
			for d: float in [-1.0, 1.0]:
				ci.draw_line(at + Vector2(-0.8 * d, 0.85) * u, at + Vector2(0.75 * d, -0.9) * u, ink, maxf(u * 0.26, 1.5))
				ci.draw_line(at + Vector2(-0.95 * d, 0.2) * u, at + Vector2(-0.15 * d, 0.8) * u, ink, maxf(u * 0.18, 1.0))
		"pick":
			ci.draw_line(at + Vector2(-0.65, 0.95) * u, at + Vector2(0.3, -0.35) * u, ink, maxf(u * 0.26, 1.5))
			ci.draw_arc(at + Vector2(-0.25, 0.45) * u, u * 1.25, -PI * 0.52, -PI * 0.02, 10, ink, maxf(u * 0.3, 1.5))
		"gem":
			_poly(ci, at, u, [-0.55, -0.75, 0.55, -0.75, 1.0, -0.15, 0.0, 1.0, -1.0, -0.15], ink)
			ci.draw_line(at + Vector2(-1.0, -0.15) * u, at + Vector2(1.0, -0.15) * u, fill, maxf(u * 0.12, 1.0))
		"tent":
			_poly(ci, at, u, [0.0, -0.85, 1.0, 0.85, -1.0, 0.85], ink)
			_poly(ci, at, u, [0.0, -0.1, 0.34, 0.85, -0.34, 0.85], fill)
		"star":
			var pts := PackedVector2Array()
			for i in 8:
				pts.append(at + Vector2.from_angle(TAU * i / 8.0 - PI * 0.5) * u * (1.1 if i % 2 == 0 else 0.38))
			ci.draw_colored_polygon(pts, ink)
		"rocket":
			_poly(ci, at, u, [0.0, -1.1, 0.38, -0.4, 0.38, 0.55, -0.38, 0.55, -0.38, -0.4], ink)
			_poly(ci, at, u, [0.38, 0.05, 0.85, 0.85, 0.38, 0.6], ink)
			_poly(ci, at, u, [-0.38, 0.05, -0.38, 0.6, -0.85, 0.85], ink)
		_:
			ci.draw_circle(at, u * 0.45, ink)


static func _house(ci: CanvasItem, at: Vector2, u: float, ink: Color, door: Color) -> void:
	_poly(ci, at, u, [0.0, -1.0, 1.05, -0.05, -1.05, -0.05], ink)
	_poly(ci, at, u, [-0.72, -0.1, 0.72, -0.1, 0.72, 0.85, -0.72, 0.85], ink)
	_poly(ci, at, u, [-0.2, 0.25, 0.2, 0.25, 0.2, 0.85, -0.2, 0.85], door)


static func _poly(ci: CanvasItem, at: Vector2, u: float, xy: Array, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		pts.append(at + Vector2(float(xy[i]), float(xy[i + 1])) * u)
	ci.draw_colored_polygon(pts, col)
