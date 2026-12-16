@tool
class_name ToolUi
extends RefCounted
## Shared look of the tool screens (the War Data screen, its painters, and
## the behaviour workshop; GDD 08 §8.1, §8.2, §8.5; sw-nlv4.14): an outer
## margin, a label beside every dropdown, names at rest with the id in a
## tooltip, and empty states that say what is missing and what to do.

## Space between a tool screen's controls and the window edge, at base scale.
const MARGIN := 10
## Width of the label column of a labelled field.
const LABEL_WIDTH := 96
## Height of a dropdown, filled or empty (GDD 08 §8.2: targets of 24 px and up).
const PICKER_HEIGHT := 31
const DIM := Color("9aa3af")


## A dropdown that keeps ids as item metadata and shows names. Its own
## tooltip names what it picks (`tip`) and the selected item's id.
class IdPicker extends OptionButton:
	var tip: String = ""

	func _get_tooltip(_at: Vector2) -> String:
		var id := ToolUi.selected_id(self)
		var shown := get_item_text(selected) if selected >= 0 else ""
		if id.is_empty() or id == shown:
			return tip
		return ("%s\nId: %s" % [tip, id]) if not tip.is_empty() else "Id: %s" % id


## A new IdPicker with `tip` as its description and `empty` shown while
## nothing is selected.
static func picker(tip: String = "", empty: String = "") -> IdPicker:
	var o := IdPicker.new()
	o.tip = tip
	o.tooltip_text = tip
	o.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# An empty dropdown measures only its arrow: keep it as tall as a filled one.
	o.custom_minimum_size = Vector2(0, PICKER_HEIGHT)
	o.set_meta(&"empty_text", empty)
	return o


## A template's name (its `name` value), else its id in words.
static func name_of(model: PackageEditor, id: String) -> String:
	if model != null and model.templates != null and model.templates.has(id):
		var n := str(model.templates.values_of(id).get("name", ""))
		if not n.is_empty():
			return n
	return humanize(id)


## "battle_map" -> "Battle map"; "defs/terrain.json" -> "Terrain".
static func humanize(s: String) -> String:
	var t := s.get_file().get_basename() if s.contains("/") or s.ends_with(".json") else s
	t = t.replace("_", " ").replace("-", " ").strip_edges()
	return t.left(1).to_upper() + t.substr(1) if not t.is_empty() else s


## Adds `text` with `id` as its metadata and `tip` (else the id) as its tooltip.
static func add_item(o: OptionButton, text: String, id: String, tip: String = "") -> void:
	o.add_item(text)
	var i := o.item_count - 1
	o.set_item_metadata(i, id)
	o.set_item_tooltip(i, tip if not tip.is_empty() else id)


## Adds a template by name, its id as metadata and in the tooltip.
static func add_template(o: OptionButton, model: PackageEditor, id: String) -> void:
	add_item(o, name_of(model, id), id, "Id: %s" % id)


## Adds a data file of a package by name ("Terrain"), its path in the tooltip.
static func add_file(o: OptionButton, path: String) -> void:
	add_item(o, humanize(path), path, path)


## The id of item `i`: its metadata, else its text.
static func id_at(o: OptionButton, i: int) -> String:
	if i < 0 or i >= o.item_count:
		return ""
	var m: Variant = o.get_item_metadata(i)
	return String(m) if m != null else o.get_item_text(i)


static func selected_id(o: OptionButton) -> String:
	return id_at(o, o.selected)


static func index_of(o: OptionButton, id: String) -> int:
	for i in o.item_count:
		if id_at(o, i) == id:
			return i
	return -1


## Selects the item whose id is `id` (or none), showing the picker's empty
## text when nothing is selected. Returns the index.
static func select_id(o: OptionButton, id: String) -> int:
	var i := index_of(o, id)
	o.select(i)
	if i < 0:
		show_empty(o)
	return i


## Shows the picker's empty text ("Choose a map") while nothing is selected.
static func show_empty(o: OptionButton) -> void:
	if o.selected < 0:
		o.text = str(o.get_meta(&"empty_text", ""))


## A row: a fixed-width label, then `control` filling the rest.
static func field(text: String, control: Control, label_width: int = LABEL_WIDTH) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(label_width, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


## A small dim line explaining what to do.
static func hint(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", DIM)
	return l


## An empty state: what is missing and what to do (GDD 08 §8.5), centred in
## the space it is given.
static func empty_state(text: String) -> Label:
	var l := hint(text)
	l.name = "EmptyState"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## `child` inside an outer margin of `m` on every side.
static func margin(child: Control, m: int = MARGIN) -> MarginContainer:
	var box := MarginContainer.new()
	box.name = "Margin"
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		box.add_theme_constant_override(side, m)
	box.add_child(child)
	return box
