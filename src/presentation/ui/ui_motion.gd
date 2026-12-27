class_name UiMotion
extends RefCounted
## How long things on screen take to move or fade (GDD 08 §8.5): one table,
## data/ui/motion.json, in seconds. Whatever animates the interface asks here
## when it starts to move, so the player's Reduced motion setting holds for all
## of it: every change then shows at once. (What a turn's playback shows is not
## interface motion; its length is the "A turn plays out over" setting.)

const PATH := "res://data/ui/motion.json"

## Nothing moves, whatever the setting: there is no screen to move on, or
## stills are being taken of it (UiTour).
static var still: bool = DisplayServer.get_name() == "headless"

static var _table: Dictionary = {}


## Reads the table again when next asked (live UI editing, UiLive).
static func forget() -> void:
	_table = {}


## Seconds motion `id` takes; 0 = at once.
static func seconds(id: String) -> float:
	if still or bool(GameSettings.value("reduced_motion")):
		return 0.0
	if _table.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_table = d if d is Dictionary else {"_doc": ""}
	if not _table.has(id):
		push_warning("UiMotion: no motion '%s' in %s" % [id, PATH])
	return float(_table.get(id, 0.0))


## How fast what is always moving goes (water): 1, or 0 when nothing should.
static func flow() -> float:
	return 0.0 if still or bool(GameSettings.value("reduced_motion")) else 1.0
