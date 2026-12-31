class_name GroundLook
extends RefCounted
## How each terrain is painted (data/ui/terrain_look.json): its base colour,
## how rough it is, what stands or lies on it (its pattern) and whether its
## edge is drawn exactly. Also how hexes out of sight look ("_fog") and the
## country around a battlefield ("_surround"). Presentation only.

const PATH := "res://data/ui/terrain_look.json"

## What the ground shaders can draw on a terrain, in their order
## (ground.gdshaderinc).
const PATTERNS: PackedStringArray = ["plain", "woods", "ruins", "water", "stones", "tufts", "hills", "dunes"]
## Steps of roughness a texel holds.
const ROUGH_STEPS: float = 7.0

## The look of the country around a battlefield where the table says nothing.
const SURROUND := {"light": 0.6, "tint": 0.55, "woods": 0.45, "fade": 60.0}
## The look of hexes out of sight where the table says nothing.
const FOG := {"memory_light": 0.74, "memory_tint": 0.6, "memory_haze": 0.0, "memory_glyph": 0.68,
	"survey_light": 0.62, "survey_tint": 0.3, "survey_haze": 0.45, "survey_glyph": 0.5,
	"field_light": 0.5, "field_tint": 0.45, "field_unknown": "040506"}

static var _table: Dictionary = {}
static var _fog: Dictionary = {}


## Reads the table again when next asked (live UI editing, UiLive). What was
## drawn with it stays until it is drawn again.
static func forget() -> void:
	_table = {}
	_fog = {}


static func table() -> Dictionary:
	if _table.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			_table = d
		else:
			push_error("GroundLook: can't read %s" % PATH)
			_table = {"_doc": ""}
	return _table


## How hexes out of sight look (HexFog, hex_ground.gdshader), and the parts of
## a battlefield ("field_": FieldFog, terrain.gdshader).
static func fog() -> Dictionary:
	if _fog.is_empty():
		_fog = FOG.merged(table().get("_fog", {}), true)
	return _fog


## The country around a battlefield (terrain.gdshader).
static func surround() -> Dictionary:
	return SURROUND.merged(table().get("_surround", {}), true)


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
	var bits := 128 + roundi(clampf(float(look.get("rough", 0.4)), 0.0, 1.0) * ROUGH_STEPS)
	bits += maxi(PATTERNS.find(String(look.get("pattern", "plain"))), 0) * 8
	bits += 64 if bool(look.get("hard", false)) else 0
	var c := color(id, fallback)
	c.a8 = bits
	return c
