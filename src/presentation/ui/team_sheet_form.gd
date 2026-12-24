class_name TeamSheetForm
extends VBoxContainer
## A saved team sheet's form (sw-4upn.12): its name, blurb, format and AI
## handler, its roster places, and the loadout each placed creature brings
## (a shared LoadoutPicker over the place being edited). The War Data editor
## shows it over the package it edits; the setup screens read what it writes.
##
## Presentation only: it holds the edited values and reads them back with
## sheet() — the same shape BattleCatalog.team_sheets() returns — and emits
## `changed` on every edit. Loadouts are checked with the catalog's
## loadout_error() before they are taken; a refused pick shows the reason in
## the picker's note and snaps back to what was taken.

## An edit was made (the caller re-reads sheet()).
signal changed

## The places a sheet can name (a format brings at most six creatures).
const PLACES := 6

## The catalog read from (set before set_sheet: bind(catalog)).
var catalog: BattleCatalog

var _id := ""
var _team: Array[String] = []
var _loadouts: Array[PackedStringArray] = []
var _editing := -1

var _name_edit: LineEdit
var _text_edit: TextEdit
var _format_pick: OptionButton
var _handler_pick: OptionButton
var _place_picks: Array[OptionButton] = []
var _loadout: LoadoutPicker
var _row_head: Label


func _init() -> void:
	for i in PLACES:
		_team.append("")
		_loadouts.append(PackedStringArray())
	_name_edit = LineEdit.new()
	_name_edit.name = "SheetName"
	add_child(_name_edit)
	_text_edit = TextEdit.new()
	_text_edit.name = "SheetText"
	_text_edit.custom_minimum_size = Vector2(0, 60)
	add_child(_text_edit)
	_format_pick = _picker("SheetFormat", "Format")
	_handler_pick = _picker("SheetHandler", "AI handler")
	for i in PLACES:
		var row := HBoxContainer.new()
		row.name = "Place_%d" % i
		row.theme_type_variation = &"TightGap"
		var pick := OptionButton.new()
		pick.name = "Pick_%d" % i
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(pick)
		var loadout := Button.new()
		loadout.name = "Loadout_%d" % i
		loadout.text = "Loadout"
		loadout.tooltip_text = "The abilities this place's creature brings"
		loadout.pressed.connect(_select_place.bind(i))
		row.add_child(loadout)
		_place_picks.append(pick)
		pick.item_selected.connect(_on_place_selected.bind(i))
		add_child(row)
	_row_head = UiTheme.label("", "SmallAccentLabel", true)
	_row_head.name = "RowHead"
	add_child(_row_head)
	_loadout = LoadoutPicker.new()
	_loadout.name = "RowLoadout"
	_loadout.theme_type_variation = &"TightGap"
	_loadout.toggled.connect(_on_picked)
	add_child(_loadout)
	_loadout.visible = false
	for pick in _place_picks:
		_add_item(pick, "—", "")
		pick.select(0)
	_name_edit.text_changed.connect(func(_t: String) -> void: changed.emit())
	_text_edit.text_changed.connect(func(_t: String) -> void: changed.emit())
	_format_pick.item_selected.connect(func(_i: int) -> void: changed.emit())
	_handler_pick.item_selected.connect(func(_i: int) -> void: changed.emit())
	_hide_row()


## Fills the pickers from `c` (formats, handler profiles and roster); call
## before set_sheet.
func bind(c: BattleCatalog) -> void:
	catalog = c
	var t: TemplateTable = c.loader.templates
	var name_of := func(id: String) -> String: return String(t.values_of(id).get("name", id)) if t.has(id) else id
	_format_pick.clear()
	_add_item(_format_pick, "Any format", "")
	for f: Dictionary in c.formats():
		_add_item(_format_pick, String(name_of.call(String(f["id"]))), String(f["id"]))
	_handler_pick.clear()
	_add_item(_handler_pick, "No handler", "")
	for h: String in c.handler_profiles():
		_add_item(_handler_pick, String(name_of.call(h)), h)
	for pick in _place_picks:
		pick.clear()
		_add_item(pick, "—", "")
		for id: String in c.roster():
			_add_item(pick, String(name_of.call(id)), id)
		pick.select(0)
	_loadout.catalog = c


## Fills the form from a sheet in BattleCatalog.team_sheets()'s shape
## ("" or nothing at all clears it).
func set_sheet(sheet: Dictionary) -> void:
	_hide_row()
	_id = String(sheet.get("id", ""))
	_name_edit.text = String(sheet.get("name", _id))
	_text_edit.text = String(sheet.get("text", ""))
	_select_id(_format_pick, String(sheet.get("format", "")))
	_select_id(_handler_pick, String(sheet.get("handler", "")))
	var team: Array = sheet.get("team", [])
	var los: Array = sheet.get("loadouts", [])
	for i in PLACES:
		var id := String(team[i]) if i < team.size() else ""
		_select_id(_place_picks[i], id)
		_team[i] = id
		var lo: Array = los[i] if i < los.size() else []
		_loadouts[i] = PackedStringArray(lo.map(str))
	_hide_row()


## The edited sheet in BattleCatalog.team_sheets()'s shape: empty places are
## left out of "team" with their loadout entries, so the two stay aligned.
func sheet() -> Dictionary:
	var team := PackedStringArray()
	var los: Array[PackedStringArray] = []
	for i in PLACES:
		if _team[i].is_empty():
			continue
		team.append(_team[i])
		los.append(_loadouts[i])
	return {"id": _id, "name": _name_edit.text, "text": _text_edit.text, "team": team,
		"format": _item_id(_format_pick), "handler": _item_id(_handler_pick), "loadouts": los}


## Selects place `i` and shows its creature's loadout in the picker.
func _select_place(i: int) -> void:
	if _team[i].is_empty():
		_hide_row()
		return
	_editing = i
	var creature := _team[i]
	_row_head.text = "Loadout: %s" % _name_of(creature)
	_row_head.visible = true
	_loadout.show_for(creature, _loadouts[i])
	_loadout.visible = true


func _on_place_selected(index: int, i: int) -> void:
	var id := _item_id(_place_picks[i])
	if _team[i] != id:
		# A changed or cleared place keeps no loadout: the old creature's
		# abilities are not necessarily learnable by the new one.
		_loadouts[i] = PackedStringArray()
	_team[i] = id
	if _editing == i:
		if id.is_empty():
			_hide_row()
		else:
			_select_place(i)
	changed.emit()


func _on_picked(_creature: String, aid: String, _on: bool) -> void:
	if _editing < 0:
		return
	var ids := _loadout.chosen_ids()
	var why := catalog.loadout_error(_team[_editing], ids)
	if not why.is_empty():
		# Snap back to what was taken, then say why (show_for clears the note).
		_loadout.show_for(_team[_editing], _loadouts[_editing])
		_loadout.set_note("Not taken: %s." % why)
		return
	_loadouts[_editing] = ids
	changed.emit()


func _hide_row() -> void:
	_editing = -1
	_row_head.visible = false
	_loadout.visible = false


func _name_of(id: String) -> String:
	var t: TemplateTable = catalog.loader.templates if catalog != null else null
	return String(t.values_of(id).get("name", id)) if t != null and t.has(id) else id


func _item_id(pick: OptionButton) -> String:
	return String(pick.get_item_metadata(pick.selected)) if pick.selected >= 0 else ""


## Adds `label` as item `id`'s row (the id in the item's metadata: an
## OptionButton's own item id is an int).
func _add_item(pick: OptionButton, label: String, id: String) -> void:
	pick.add_item(label)
	pick.set_item_metadata(pick.item_count - 1, id)


## Selects the item whose id is `id`; an unknown id (a sheet naming a format
## the package does not have) is added so its value is not lost.
func _select_id(pick: OptionButton, id: String) -> void:
	for i in pick.item_count:
		if String(pick.get_item_metadata(i)) == id:
			pick.select(i)
			return
	if id.is_empty():
		pick.select(0)
		return
	_add_item(pick, id, id)
	pick.select(pick.item_count - 1)


func _picker(node_name: String, text: String) -> OptionButton:
	add_child(UiTheme.label(text, "DimLabel"))
	var pick := OptionButton.new()
	pick.name = node_name
	add_child(pick)
	return pick