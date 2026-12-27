class_name PlaceMark
extends RefCounted
## The marker beside the pointer while something is being placed on the Creature
## Arena battlefield: a switch-in, a fill, a lead, or a card dragged there. It
## says what a click or a drop would do (ContextView.place_mark: "at" in view
## pixels, "text" the creature's name, "inside" whether that point is in your
## deploy arc). Inside the arc it is a lightning-bolt arrow with its tip at the
## pointer; outside it is a barred ring, so the two differ in shape, not only
## colour. Its look is data/ui/place_marker.json.

const PATH := "res://data/ui/place_marker.json"

static var _look: Dictionary = {}
static var _loaded: bool = false


## The table (read once): size, text_px, inside, outside, edge.
static func look() -> Dictionary:
	if not _loaded:
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_look = d if d is Dictionary else {}
		_loaded = true
	return _look


## Draws `mark` (see the header) on `ci`, a view drawn in its own pixels; `font`
## sets the name. Nothing for an empty mark.
static func draw(ci: CanvasItem, font: Font, mark: Dictionary) -> void:
	if mark.is_empty():
		return
	var lk := look()
	var s := float(lk.get("size", 16)) / 16.0
	var tip: Vector2 = mark["at"]
	var inside: bool = bool(mark.get("inside", false))
	var col := Color(String(lk.get("inside", "6fb6ff"))) if inside else Color(String(lk.get("outside", "ff6b6b")))
	var edge := Color(String(lk.get("edge", "0b0f14")))
	var text := String(mark.get("text", ""))
	if inside:
		# A bolt pointing at the pointer: its tip on it, its body beside it.
		var pts := PackedVector2Array()
		for p: Vector2 in [Vector2(0, 0), Vector2(9, 5), Vector2(5, 6), Vector2(11, 15), Vector2(2, 7)]:
			pts.append(tip + p * s)
		ci.draw_colored_polygon(pts, col)
		pts.append(pts[0])
		ci.draw_polyline(pts, edge, 1.5)
	else:
		# A ring with a bar across it, beside the pointer: "not here".
		var c := tip + Vector2(9, 9) * s
		var d := Vector2(4.2, 4.2) * s
		ci.draw_arc(c, 6.0 * s, 0.0, TAU, 24, edge, 4.5)
		ci.draw_arc(c, 6.0 * s, 0.0, TAU, 24, col, 2.5)
		ci.draw_line(c - d, c + d, edge, 4.5)
		ci.draw_line(c - d, c + d, col, 2.5)
		text += " · outside your arc"
	if text.is_empty():
		return
	var fs := int(lk.get("text_px", 12))
	var at := tip + Vector2(18, 10) * s
	ci.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, edge)
	ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.3))
