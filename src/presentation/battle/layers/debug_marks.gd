class_name DebugMarks
extends RefCounted
## What each debug layer draws and how (data/ui/debug_layers.json), and the one
## painter of it: the DebugOverlay's marks and the legend beside each layer's
## checkbox (LayerLegend) both come from `paint`, so shape and colour agree.

const PATH := "res://data/ui/debug_layers.json"
const SHAPES: PackedStringArray = ["line", "dashed", "arrow", "radius", "ring", "disc", "box", "body", "area", "arc", "text"]
const SHADOW: Color = Color(0, 0, 0, 0.75)

static var _table: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return _table


## A layer's marks: name -> its entry in the table.
static func of(layer: String) -> Dictionary:
	return (table()["layers"] as Dictionary).get(layer, {})


static func team(player: int) -> Color:
	return Color(str((table()["teams"] as Dictionary).get(str(player), "ffffff")))


## Mark `m`'s colour, for side `player` when it is drawn in the side's own.
static func color(m: Dictionary, player: int = 0) -> Color:
	var c := team(player) if m["color"] == "team" else Color(str(m["color"]))
	c.a = float(m.get("alpha", 1.0))
	return c


## Draws mark `m` at `a` on `ci`. `b` is what its shape needs: the other end
## (line, dashed, arrow), a radius in pixels (radius, ring, disc), half its
## side (box), its corners or its radius (body), a size (area), [radius, from, to (radians)] (arc) or the words (text). `s` scales widths and text.
static func paint(ci: CanvasItem, m: Dictionary, a: Vector2, b: Variant, player: int = 0, s: float = 1.0) -> void:
	var col := color(m, player)
	var w := float(m.get("width", 1.0)) * s
	match str(m["shape"]):
		"line":
			ci.draw_line(a, b, col, w, true)
		"dashed":
			ci.draw_dashed_line(a, b, col, w, float(m.get("dash", 4.0)), true, true)
		"arrow":
			if m.has("dash"):
				ci.draw_dashed_line(a, b, col, w, float(m["dash"]), true, true)
			else:
				ci.draw_line(a, b, col, w, true)
			_head(ci, a, b, col, float(m.get("head", 8.0)) * s)
		"radius", "ring":
			var r := float(b)
			if m.has("fill"):
				ci.draw_circle(a, r, Color(col, float(m["fill"])))
			ci.draw_arc(a, r, 0.0, TAU, clampi(int(r / 4.0), 20, 96), col, w, true)
		"disc":
			ci.draw_circle(a, float(b), col)
		"box":
			var half := Vector2.ONE * float(b)
			ci.draw_rect(Rect2(a - half, half * 2.0), col, false, w)
		"body":
			var ring := PackedVector2Array()
			if b is PackedVector2Array:
				ring = b
			else:
				for i in 24:
					ring.append(a + Vector2.from_angle(i * TAU / 24.0) * float(b))
			if m.has("fill"):
				ci.draw_colored_polygon(ring, Color(col, float(m["fill"])))
			ring.append(ring[0])
			ci.draw_polyline(ring, col, w, true)
		"area":
			ci.draw_rect(Rect2(a, b), col)
		"arc":
			var pts := PackedVector2Array([a])
			for i in 25:
				pts.append(a + Vector2.from_angle(lerpf(b[1], b[2], i / 24.0)) * float(b[0]))
			if m.has("fill"):
				ci.draw_colored_polygon(pts, Color(col, float(m["fill"])))
			pts.append(a)
			ci.draw_polyline(pts, col, w, true)
		"text":
			var font := ThemeDB.fallback_font
			if ci is Control:
				font = (ci as Control).get_theme_default_font()
			var fs := font_size(m, s)
			ci.draw_string_outline(font, a, str(b), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, SHADOW)
			ci.draw_string(font, a, str(b), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.3) if m["color"] == "team" else col)


static func font_size(m: Dictionary, s: float = 1.0) -> int:
	return maxi(int(float(m.get("size", 11)) * s), 1)


static func _head(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, length: float) -> void:
	var d := b - a
	if d.length() < 1.0:
		return
	d = d.normalized()
	var side := Vector2(-d.y, d.x) * length * 0.45
	ci.draw_colored_polygon(PackedVector2Array([b, b - d * length + side, b - d * length - side]), col)
