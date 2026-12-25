class_name GroundLook
extends RefCounted
## How each terrain is painted (data/ui/terrain_look.json): its base colour,
## how rough it is, and whether it is drawn as tree crowns or with an exact
## edge. Also how hexes out of sight look ("_fog"). Presentation only.

const PATH := "res://data/ui/terrain_look.json"

## The look of hexes out of sight where the table says nothing.
const FOG := {"memory_light": 0.74, "memory_tint": 0.6, "memory_haze": 0.0, "memory_glyph": 0.68,
	"survey_light": 0.62, "survey_tint": 0.3, "survey_haze": 0.45, "survey_glyph": 0.5, "fade_seconds": 0.45}

static var _table: Dictionary = {}
static var _fog: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			_table = d
		else:
			push_error("GroundLook: can't read %s" % PATH)
			_table = {"_doc": ""}
	return _table


## How hexes out of sight look (HexFog, hex_ground.gdshader).
static func fog() -> Dictionary:
	if _fog.is_empty():
		_fog = FOG.merged(table().get("_fog", {}), true)
	return _fog


## The base colour of feature `id`; `fallback` (its package colour) when the
## table does not list it.
static func color(id: String, fallback: Color) -> Color:
	var d: Variant = table().get(id)
	return Color.html(str((d as Dictionary)["color"])) if d is Dictionary and (d as Dictionary).has("color") else fallback


## A feature's colour in its package: its `color`, else one made from its ID
## (muted, so squads stand out).
static func package_color(id: String, values: Dictionary) -> Color:
	var c := str(values.get("color", ""))
	if Color.html_is_valid(c):
		return Color.html(c)
	return Color.from_hsv(float(absi(id.hash()) % 360) / 360.0, 0.35, 0.45)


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
