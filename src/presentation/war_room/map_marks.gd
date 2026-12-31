class_name MapMarks
extends RefCounted
## The colours the war room draws its map marks with (data/ui/map_marks.json):
## shot heads and floating numbers, ally and enemy dots, the rings round
## squads, health bars, the height shading and the overworld's outlines.
## Presentation only. A mark that is not in the table uses the value here.

const PATH := "res://data/ui/map_marks.json"

## The shipped values: a hex colour, or [hex, alpha]. The table overrides them.
const DEFAULTS := {
	"dying.tint": "ffb399",
	"lob.shadow": ["000000", 0.35],
	"lob.glob": "fff2bf",
	"shot.head": "fff7cc",
	"floater.miss": ["c7ccd6", 0.8],
	"floater.hit": "ffdb59",
	"floater.outline": ["000000", 0.8],
	"ally": "73e68c",
	"enemy": "f26659",
	"strike.hit": "fff2cc",
	"strike.miss": ["b3b8c2", 0.6],
	"burst.foe": "fa8c4d",
	"range.ring": ["e8eae4", 0.6],
	"range.fill": ["e8eae4", 0.05],
	"sight.ring": ["ffffff", 0.22],
	"marked.ring": ["ffffff", 0.7],
	"bar.good": "7bd389",
	"hit.ring": "fff28c",
	"hit.glow": ["ffffd9", 0.45],
	"bar.back": ["000000", 0.75],
	"health.high": "74d18a",
	"health.mid": "e6c450",
	"blocked.sign": "d8392f",
	"blocked.bar": "ffffff",
	"tray.back": ["000000", 0.65],
	"label.outline": ["000000", 0.8],
	"pennant.flag": "ffd25a",
	"field.edge": ["000000", 0.6],
	"weather.default": "b8c4d6",
	"height.contour": ["141414", 0.75],
	"height.face": ["000000", 0.42],
	"height.shadow": "000000",
	"height.lift": "ffffff",
	"height.base_dark": "000000",
	"plate.edge": ["e6ebf2", 0.22],
	"hex.hover": ["ffffff", 0.75],
	"verge": ["14120d", 0.5],
	"site.hover": ["ffffff", 0.7],
}

static var _colors: Dictionary = {}


## Reads the table again when next asked (live UI editing, UiLive). What was
## drawn with it stays until it is drawn again.
static func forget() -> void:
	_colors = {}


## Mark `key`'s colour. Its table alpha is multiplied by `scale` (1.0 keeps it),
## so a fade or a pulse is passed here and the table keeps the base alpha.
static func color(key: String, scale: float = 1.0) -> Color:
	if _colors.is_empty():
		_colors = _load()
	var c: Color = _colors.get(key, Color.MAGENTA)
	c.a *= scale
	return c


static func _load() -> Dictionary:
	var table: Dictionary = {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if d is Dictionary:
		table = d
	else:
		push_error("MapMarks: can't read %s" % PATH)
	var out := {}
	for k: String in DEFAULTS:
		var c: Variant = _parse(table.get(k, DEFAULTS[k]))
		if c == null:
			push_error("MapMarks: %s is not a colour; the shipped one is used" % k)
			c = _parse(DEFAULTS[k])
		out[k] = c
	return out


## A table value as a colour, null when it is not one.
static func _parse(v: Variant) -> Variant:
	var hex := ""
	var a := 1.0
	if v is String:
		hex = v
	elif v is Array and (v as Array).size() >= 1:
		hex = str((v as Array)[0])
		a = float((v as Array)[1]) if (v as Array).size() >= 2 else 1.0
	if not Color.html_is_valid(hex):
		return null
	var c := Color.html(hex)
	c.a = a
	return c
