class_name MapPreviewBox
extends HBoxContainer
## A map before a match on it (GDD 08 §8.5): its picture, as the minimap will
## draw it, beside its size, its sides and how many sites it has, with a button
## that rolls other terrain where the seed makes it. What it says comes from a
## MapPreview, which does not tell where the neutral sites are.
##
## A large map takes a second to generate, so it is made on a worker thread
## (one at a time, the latest asked for next); a small one at once. The last
## maps made are kept. Every map gets the same room, so choosing one
## moves nothing on the screen. Presentation only.

## The player wants other terrain: another seed.
signal roll_requested

const PICTURE := Vector2(216, 120)
## Maps of more plots than this are made on a worker thread.
const AT_ONCE: int = 4096
## How many maps are kept: enough to look through the maps and back.
const KEPT: int = 12
## The player the preview is for: the menu's skirmishes are played as player 1.
const ME: int = 1

var picture: OverworldMinimap
var roll: Button
var _templates: TemplateTable
var _infos: Dictionary = {}
var _size_line: Label
var _sides_line: Label
var _sites_line: Label
## "map seed" -> MapPreview (null: the map does not compile).
var _made: Dictionary = {}
var _wanted: String = ""
var _map: String = ""
var _seed: int = 1
## The map being made on a worker thread: {"key", "task", "map"}, else {}.
var _job: Dictionary = {}


func _init() -> void:
	name = "MapPreview"
	theme_type_variation = &"FormGap"
	picture = OverworldMinimap.new()
	picture.name = "Picture"
	picture.custom_minimum_size = PICTURE
	picture.mouse_filter = Control.MOUSE_FILTER_PASS
	picture.clickable = false
	add_child(picture)
	var facts := VBoxContainer.new()
	facts.name = "Facts"
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	facts.theme_type_variation = &"TightGap"
	add_child(facts)
	_size_line = _line(facts, "Size")
	_sides_line = _line(facts, "Sides")
	_sites_line = _line(facts, "Sites")
	_sites_line.mouse_filter = Control.MOUSE_FILTER_PASS
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	facts.add_child(gap)
	roll = Button.new()
	roll.name = "Roll"
	roll.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	roll.pressed.connect(func() -> void: roll_requested.emit())
	facts.add_child(roll)
	set_process(false)


func _line(box: Control, node_name: String) -> Label:
	var l := UiTheme.label("", "DimLabel")
	l.name = node_name
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(l)
	return l


## The package the maps come from. Call before show_map.
func setup(templates: TemplateTable) -> void:
	_templates = templates
	_infos = HexBoard.infos_of(templates) if templates != null else {}
	roll.text = Words.say("menu.map.roll")


## Shows map `id` as `seed_value` makes it.
func show_map(id: String, seed_value: int) -> void:
	_map = id
	_seed = seed_value
	var seeded := MapPreview.depends_on_seed(_templates, id)
	roll.disabled = not seeded
	roll.tooltip_text = Words.say("menu.map.roll.tip" if seeded else "menu.map.roll.fixed")
	_wanted = "%s %d" % [id, seed_value if seeded else 0]
	if not _made.has(_wanted) and _plots(id) <= AT_ONCE:
		_keep(_wanted, MapPreview.of(_templates, id, seed_value))
	_refresh()


## Whether the map asked for is still being made.
func busy() -> bool:
	return not _wanted.is_empty() and not _made.has(_wanted)


func _refresh() -> void:
	if _made.has(_wanted):
		_tell(_made[_wanted])
		return
	picture.clear()
	_size_line.text = _size_text(int(_value("width")), int(_value("height")))
	_sides_line.text = Words.say("menu.map.making")
	_sites_line.text = ""
	_sites_line.tooltip_text = ""
	if _job.is_empty():
		_make()


func _tell(map: MapPreview) -> void:
	if map == null:
		picture.clear()
		_size_line.text = Words.say("menu.map.unreadable") if not _map.is_empty() else ""
		_sides_line.text = ""
		_sites_line.text = ""
		_sites_line.tooltip_text = ""
		return
	picture.show_preview(map, _infos, ME)
	_size_line.text = _size_text(map.width, map.height)
	_sides_line.text = Words.count("menu.map.sides", map.players.size())
	_sites_line.text = Words.count("menu.map.sites", map.site_count())
	_sites_line.tooltip_text = sites_in_words(map)


static func _size_text(w: int, h: int) -> String:
	return Words.say("menu.map.size", {"w": w, "h": h})


## Every kind of site on the map and how many, most first: "Village 4".
func sites_in_words(map: MapPreview) -> String:
	var rows: Array = []
	for f: int in map.sites:
		var id := map.feature_ids[f]
		rows.append([-int(map.sites[f]), String((_infos.get(id, {}) as Dictionary).get("name", id))])
	rows.sort()
	var lines := PackedStringArray()
	for r: Array in rows:
		lines.append(Words.say("menu.map.sites.row", {"name": r[1], "n": -int(r[0])}))
	return "\n".join(lines)


func _value(key: String) -> Variant:
	return _templates.values_of(_map).get(key, 0) if _templates != null and _templates.has(_map) else 0


func _plots(id: String) -> int:
	if _templates == null or not _templates.has(id):
		return 0
	var v := _templates.values_of(id)
	return int(v.get("width", 0)) * int(v.get("height", 0))


# --- large maps -------------------------------------------------------------------

func _make() -> void:
	var job := {"key": _wanted, "map": null}
	var t := _templates
	var id := _map
	var seed_value := _seed
	job["task"] = WorkerThreadPool.add_task(func() -> void: job["map"] = MapPreview.of(t, id, seed_value), false, "map preview")
	_job = job
	set_process(true)


func _process(_delta: float) -> void:
	if _job.is_empty() or not WorkerThreadPool.is_task_completed(_job["task"]):
		return
	_collect()
	set_process(false)
	_refresh()  # the map asked for by now: this one, or the next to make


func _collect() -> void:
	if _job.is_empty():
		return
	WorkerThreadPool.wait_for_task_completion(_job["task"])
	_keep(_job["key"], _job["map"])
	_job = {}


## Keeps a map made, and forgets the oldest.
func _keep(key: String, map: MapPreview) -> void:
	_made[key] = map
	if _made.size() > KEPT:
		_made.erase(_made.keys()[0])


func _exit_tree() -> void:
	_collect()  # a task nobody waits for would outlive what it writes to
