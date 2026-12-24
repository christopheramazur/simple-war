class_name GroundLook
extends RefCounted
## How each terrain is painted (data/ui/terrain_look.json): its base colour,
## how rough it is, and whether it is drawn as tree crowns or with an exact
## edge. Presentation only.

const PATH := "res://data/ui/terrain_look.json"

static var _table: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			_table = d
		else:
			push_error("GroundLook: can't read %s" % PATH)
			_table = {"_doc": ""}
	return _table


## The base colour of feature `id`; `fallback` (its package colour) when the
## table does not list it.
static func color(id: String, fallback: Color) -> Color:
	var d: Variant = table().get(id)
	return Color.html(str((d as Dictionary)["color"])) if d is Dictionary and (d as Dictionary).has("color") else fallback


## Feature `id` as a field texel (ground.gdshaderinc reads it back).
static func pack(id: String, fallback: Color, blocks: bool = false) -> Color:
	var d: Variant = table().get(id)
	var look: Dictionary = d if d is Dictionary else {"rough": 0.45, "hard": blocks}
	var bits := 128 + clampi(roundi(float(look.get("rough", 0.4)) * 31.0), 0, 31)
	bits += 32 if bool(look.get("canopy", false)) else 0
	bits += 64 if bool(look.get("hard", false)) else 0
	var c := color(id, fallback)
	c.a8 = bits
	return c
