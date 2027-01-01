class_name UiListBar
extends HFlowContainer
## The one way a long list is searched, filtered and sorted (GDD 08 §8.10):
## a search box, a switch per filter and a sort choice, as data/ui/lists.json
## says for the list. The list hands over its rows as Dictionaries and draws
## what `arrange` gives back; the bar never holds them.
##
## An entry of lists.json: {search: [row keys the words are looked for in],
## hint (a text key), sorts: [sort], filters: [filter]}. A sort is {id, key
## (the row key it goes by, "" for the order the list came in), down (largest
## first)}; the first one is the default. A filter is {id, key}: only rows
## where the key is true. What a sort or filter is called is ui.list.<id> in
## locales/en.csv, the same words in every list.

signal changed

const PATH := "res://data/ui/lists.json"

static var _table: Dictionary = {}

var list: String = ""
var search: LineEdit
var sorts: OptionButton
## Filter id -> its switch.
var filters: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(PATH))["lists"]
	return _table


static func make(list_name: String) -> UiListBar:
	var b := UiListBar.new()
	b.list = list_name
	b.name = "ListBar"
	b._build(table()[list_name])
	return b


func _build(d: Dictionary) -> void:
	search = LineEdit.new()
	search.name = "Search"
	search.placeholder_text = Words.say(d.get("hint", "ui.list.search"))
	search.clear_button_enabled = true
	search.custom_minimum_size = Vector2(180, 0)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t: String) -> void: changed.emit())
	add_child(search)
	sorts = OptionButton.new()
	sorts.name = "Sort"
	sorts.tooltip_text = Words.say("ui.list.sort")
	for s: Dictionary in d["sorts"]:
		sorts.add_item(Words.say("ui.list." + str(s["id"])))
	sorts.item_selected.connect(func(_i: int) -> void: changed.emit())
	add_child(sorts)
	for f: Dictionary in d.get("filters", []):
		var c := CheckBox.new()
		c.name = "Filter_" + str(f["id"])
		c.text = Words.say("ui.list." + str(f["id"]))
		c.toggled.connect(func(_on: bool) -> void: changed.emit())
		filters[f["id"]] = c
		add_child(c)


## Whether the rows shown are fewer than the list has for what was asked.
func is_narrowed() -> bool:
	return not search.text.strip_edges().is_empty() or filters.values().any(func(c: CheckBox) -> bool: return c.button_pressed)


func sort_id() -> String:
	return table()[list]["sorts"][maxi(sorts.selected, 0)]["id"]


func sort_by(id: String) -> void:
	var all: Array = table()[list]["sorts"]
	for i in all.size():
		if all[i]["id"] == id:
			sorts.select(i)
			changed.emit()


## The rows to show, in their order.
func arrange(rows: Array) -> Array:
	var on: Array = (table()[list].get("filters", []) as Array).filter(func(f: Dictionary) -> bool: return (filters[f["id"]] as CheckBox).button_pressed)
	return ordered(list, narrowed(list, rows, search.text, on), sort_id())


## The rows with every word of `text` somewhere in what the list is searched
## by, and every filter's key true.
static func narrowed(list_name: String, rows: Array, text: String, on: Array = []) -> Array:
	var words := Array(text.to_lower().split(" ", false))
	var keys: Array = table()[list_name]["search"]
	return rows.filter(func(row: Dictionary) -> bool:
		if not on.all(func(f: Dictionary) -> bool: return bool(row.get(f["key"], false))):
			return false
		var all := " ".join(keys.map(func(k: String) -> String: return str(row.get(k, "")))).to_lower()
		return words.all(func(w: String) -> bool: return all.contains(w)))


## `rows` by sort `id`. Names go by what a person expects: no difference
## between capitals and small letters, and 2 before 10. Equal rows keep the
## order they came in.
static func ordered(list_name: String, rows: Array, id: String) -> Array:
	for s: Dictionary in table()[list_name]["sorts"]:
		if s["id"] != id or str(s["key"]).is_empty():
			continue
		var at := range(rows.size())
		var turn := -1 if s.get("down", false) else 1
		at.sort_custom(func(i: int, j: int) -> bool:
			var c := _compare(rows[i].get(s["key"]), rows[j].get(s["key"])) * turn
			return i < j if c == 0 else c < 0)
		return at.map(func(i: int) -> Dictionary: return rows[i])
	return rows


static func _compare(a: Variant, b: Variant) -> int:
	if (a is int or a is float) and (b is int or b is float):
		return signi(int(a > b) - int(a < b))
	return str(a).naturalnocasecmp_to(str(b))
