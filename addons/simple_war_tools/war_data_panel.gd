@tool
class_name WarDataPanel
extends VBoxContainer
## The data editor (GDD 04 §4.9, R8Q7): a content package's templates by
## kind; for the selected one, its flattened values with the template that
## set each, and its definition to edit, validated against the whole
## package before it is written (PackageEditor). The Triggers tab draws a
## map's or scenario's triggers with custom_graph_editor (TriggerGraph), the
## Dialogues tab a dialogue's nodes (DialogueGraph; edited in the graph and
## saved as DialogueEdit changes). Beside the trigger graph, the trigger
## form edits one trigger from the closed vocabulary (TriggerEdit: event,
## checks, actions, fire limit and delay); its Apply writes the trigger.
## selecting a trigger node opens its form and its template. The Maps tab paints battle
## maps (MapPainter), the World maps tab overworld maps (OverworldPainter),
## the Team sheets tab edits saved team sheets (TeamSheetForm; sw-4upn.12).
## Problems lists everything
## the package would fail to load with. Runs in the editor's main screen
## (plugin.gd) and standalone (F6).

const GRAPH_SCENE := "res://addons/custom_graph_editor/graph_editor.tscn"
const NODE_UI_SCENE := "res://addons/simple_war_tools/war_graph_node_ui.tscn"

@export var package_dir: String = "res://data/packages/core"

var model: PackageEditor
var selected_id: String = ""

var _package: ToolUi.IdPicker
var _status: Label
var _template_empty: Label
var _template_body: VBoxContainer
var _trig_empty: Label
var _dlg_empty: Label
var _tree: Tree
var _tabs: TabContainer
var _info: Label
var _chart_box: VBoxContainer
var _chart: GridContainer
var _values: Tree
var _source: TextEdit
var _new_file: ToolUi.IdPicker
var _result: Label
var _owners: ToolUi.IdPicker
var _graph_holder: Control
var _graph: Control
var _graph_data: Dictionary = {}
var _graph_owner: String = ""
var _tresult: Label
var _dialogues: ToolUi.IdPicker
var _dgraph_holder: Control
var _dgraph: Control
var _dgraph_data: Dictionary = {}
var _dgraph_id: String = ""
var _dresult: Label
var _dinspect: GridContainer
var _dinspect_node: String = ""
var _dname: LineEdit
var _dspeaker: LineEdit
var _dtext: LineEdit
var _problems: ItemList
var _maps: MapPainter
var _world: OverworldPainter
var _trig_page: Control
var _trig_pick: ToolUi.IdPicker
var _trig_new: Button
var _tf_head: Label
var _tf_body: VBoxContainer
var _tf_id: String = ""
var _tf_context: String = ""
var _tf_def: Dictionary = {}
var _tf_original: Dictionary = {}
var _tf_on: OptionButton
var _tf_max: SpinBox
var _tf_after: SpinBox
var _tf_if: VBoxContainer
var _tf_do: VBoxContainer
var _tf_add_if: OptionButton
var _tf_add_do: OptionButton
var _tf_where: VBoxContainer
var _tf_where_key: LineEdit
var _tf_where_value: LineEdit
var _tf_result: Label
var _sheets: ToolUi.IdPicker
var _sheet_form: TeamSheetForm
var _sheet_empty: Label
var _sheet_result: Label
var _sheet_id := ""


func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build()
	open(package_dir)


## Loads (or reloads) a package.
func open(dir: String) -> void:
	package_dir = dir
	_fill_packages()
	model = PackageEditor.open(dir)
	_fill_tree()
	_fill_owners()
	_fill_dialogues()
	_fill_problems()
	_sheet_form.bind(BattleCatalog.new(model.loader))
	_fill_sheets()
	_maps.set_model(model)
	_world.set_model(model)
	if not selected_id.is_empty() and model.file_of(selected_id) != "":
		select(selected_id)


## The Maps tab.
func painter() -> MapPainter:
	return _maps


## The World maps tab (overworld maps).
func world_painter() -> OverworldPainter:
	return _world


## Opens the Maps tab (the map painter).
func show_maps() -> void:
	_tabs.current_tab = _maps.get_index()


## Shows one template.
func select(id: String) -> void:
	selected_id = id
	_template_empty.visible = false
	_template_body.visible = true
	_info.text = "%s  ·  %s" % [ToolUi.name_of(model, id), ToolUi.humanize(model.templates.kind_of(id))]
	_info.tooltip_text = "Id: %s\nFile: %s" % [id, model.file_of(id)]
	_values.clear()
	var root := _values.create_item()
	for row: Dictionary in model.flattened(id):
		var it := _values.create_item(root)
		it.set_text(0, row["field"])
		it.set_text(1, JSON.stringify(row["value"]))
		it.set_text(2, row["from"])
	_source.text = model.definition_text(id)
	_fill_chart(id)
	_result.text = ""
	_tabs.current_tab = 0
	_open_in_maps(id)


## The element chart's grid (sw-4upn.14): attackers down, defenders across, a
## dropdown per cell. Shown only for an element_chart template. The grid reads
## and writes the definition text (like the Template tab), so a grid edit is
## checked and written by Apply, not one cell at a time.
func _fill_chart(id: String) -> void:
	for c in _chart.get_children():
		_chart.remove_child(c)
		c.queue_free()
	var is_chart := model.templates.kind_of(id) == "element_chart" and not model.templates.is_abstract(id)
	_chart_box.visible = is_chart
	if not is_chart:
		return
	var values := _chart_values()
	var elements := DataSchema.element_tags(model.templates)
	if elements.is_empty():
		return
	_chart.columns = elements.size() + 1
	var corner := Label.new()
	corner.text = "Attack \\ Defence"
	_chart.add_child(corner)
	for d in elements:
		_chart.add_child(_chart_label(ToolUi.name_of(model, d), d))
	for a in elements:
		_chart.add_child(_chart_label(ToolUi.name_of(model, a), a))
		for d in elements:
			var o := OptionButton.new()
			for v: int in DataSchema.CHART_VALUES:
				o.add_item(str(v))
			o.select(DataSchema.CHART_VALUES.find(ElementChartEdit.cell(values, a, d)))
			o.tooltip_text = "%s against %s: %d" % [ToolUi.name_of(model, a), ToolUi.name_of(model, d), ElementChartEdit.cell(values, a, d)]
			o.item_selected.connect(_set_chart_cell.bind(a, d))
			_chart.add_child(o)


func _chart_label(text: String, id: String) -> Label:
	var l := Label.new()
	l.text = text
	l.tooltip_text = "Id: %s" % id
	return l


## The definition text parsed as PackageEditor.preview parses it, so whole
## numbers stay ints (the schema wants TYPE_INT). null when it is not JSON.
func _parse_definition() -> Variant:
	var j := JSON.new()
	return j.data if j.parse(_source.text) == OK else null


## The chart's `values` in the definition text, or {} when the text is not one.
func _chart_values() -> Dictionary:
	var def: Variant = _parse_definition()
	if typeof(def) != TYPE_DICTIONARY:
		return {}
	var values: Variant = (def as Dictionary).get("values", {})
	return values as Dictionary if typeof(values) == TYPE_DICTIONARY else {}


## A grid cell was picked: writes the value into the definition text (not the
## package). Refused values, or text that is not a chart, leave it as it was.
func _set_chart_cell(index: int, attack: String, defender: String) -> void:
	var def: Variant = _parse_definition()
	if typeof(def) != TYPE_DICTIONARY or typeof((def as Dictionary).get("values")) != TYPE_DICTIONARY:
		_result.text = "Not changed: the definition text is not an element chart. Fix it, then pick the cell again."
		_fill_chart(selected_id)
		return
	var values: Dictionary = (def as Dictionary)["values"]
	var err := ElementChartEdit.set_cell(values, attack, defender, DataSchema.CHART_VALUES[index])
	if not err.is_empty():
		_result.text = "Not changed: " + err
		_fill_chart(selected_id)
		return
	_source.text = JSON.stringify(def, "\t")
	_result.text = "Changed in the definition. Validate checks the package; Apply writes it."


## A battle map selected on the left is opened in the Maps tab too, and a
## scenario with the map it is played on, unless that would drop unsaved
## paint. The tab is not switched.
func _open_in_maps(id: String) -> void:
	var kind := model.templates.kind_of(id) if model.templates != null else ""
	if kind == "overworld_map" and not model.templates.is_abstract(id):
		if _world.canvas == null or not _world.canvas.dirty:
			_world.open_map(id)
		return
	var was := _maps._result.text
	if kind == "battle_map":
		_maps.open_map(id)
	elif kind == "scenario" and not model.templates.is_abstract(id):
		var map := str(model.templates.values_of(id).get("map", ""))
		if not map.is_empty() and _maps.open_map(map):
			_maps.open_scenario(id)
	else:
		return
	if _maps.canvas != null and _maps.canvas.dirty:
		_maps._result.text = was  # a refusal belongs on the Maps tab only when it is used


## Validates the edited definition without writing. Returns the errors.
func validate_edit() -> PackedStringArray:
	var errs := model.preview(selected_id, _source.text)
	_show(errs, "Valid: the package loads with this change.")
	return errs


## Writes the edited definition if the package stays valid.
func apply_edit() -> PackedStringArray:
	var errs := model.replace(selected_id, _source.text)
	_show(errs, "Saved to %s." % model.file_of(selected_id))
	if errs.is_empty():
		open(package_dir)
		_result.text = "Saved to %s." % model.file_of(selected_id)
	return errs


## Adds the edited text as a new template in the chosen data file.
func add_new() -> PackedStringArray:
	var file := ToolUi.selected_id(_new_file)
	var errs := model.add(_source.text, file)
	_show(errs, "Added to %s." % file)
	if errs.is_empty():
		var def: Dictionary = JSON.parse_string(_source.text)
		selected_id = str(def["id"])
		open(package_dir)
	return errs


## Fills the Team sheets tab's picker from the open package and reopens the
## sheet being edited, if it is still there (sw-4upn.12).
func _fill_sheets() -> void:
	_sheets.clear()
	var ids := model.ids_of("team_sheet")
	for id in ids:
		ToolUi.add_template(_sheets, model, id)
	_sheets.disabled = ids.is_empty()
	_sheets.tip = "The package's team sheets" if not ids.is_empty() else "This package has no team sheets"
	if ids.has(_sheet_id):
		open_team_sheet(_sheet_id)
		return
	_sheet_id = ""
	_sheet_form.set_sheet({})
	_sheet_form.visible = false
	_sheet_empty.visible = ids.is_empty()
	_sheet_result.text = ""


## Loads one team sheet into the form: the definition as written in its file
## (the whole team, roster or not) in the form's flat shape.
func open_team_sheet(id: String) -> void:
	_sheet_id = id
	_sheet_result.text = ""
	ToolUi.select_id(_sheets, id)
	var def: Variant = JSON.parse_string(model.definition_text(id))
	if not def is Dictionary or not (def as Dictionary).get("values") is Dictionary:
		_sheet_form.visible = false
		_sheet_empty.visible = false
		_sheet_result.text = "%s: not readable here; edit it in the Template tab." % id
		return
	_sheet_empty.visible = false
	_sheet_form.set_sheet(_flat_sheet(def as Dictionary))
	_sheet_form.visible = true


## Writes the edited sheet back in the definition's shape ("loadouts" a list
## of {"abilities": [...]} aligned with "team", left out when nothing is
## brought) if the package stays valid. Returns the errors.
func apply_team_sheet() -> PackedStringArray:
	if _sheet_id.is_empty():
		return PackedStringArray()
	var s := _sheet_form.sheet()
	var vals := {"name": s["name"], "text": s["text"], "team": Array(s["team"])}
	if not String(s["format"]).is_empty():
		vals["format"] = s["format"]
	if not String(s["handler"]).is_empty():
		vals["handler"] = s["handler"]
	var brings := false
	for lo: PackedStringArray in s["loadouts"]:
		if not lo.is_empty():
			brings = true
	if brings:
		var los: Array = []
		for lo: PackedStringArray in s["loadouts"]:
			los.append({"abilities": Array(lo)})
		vals["loadouts"] = los
	var errs := model.replace(_sheet_id, JSON.stringify({"id": _sheet_id, "kind": "team_sheet", "values": vals}, "\t"))
	if errs.is_empty():
		open(package_dir)
		_sheet_result.text = "Saved to %s." % model.file_of(_sheet_id)
	else:
		_sheet_result.text = ""
	return errs


## A team_sheet definition as written in its file, in the form's flat shape:
## the loadouts aligned with the whole team ([] = that creature's default).
static func _flat_sheet(def: Dictionary) -> Dictionary:
	var v: Dictionary = def.get("values", {})
	var team: Array = v.get("team", [])
	var raw: Array = v.get("loadouts", [])
	var los: Array[PackedStringArray] = []
	for i in team.size():
		var lo: Array = (raw[i] as Dictionary).get("abilities", []) if i < raw.size() and raw[i] is Dictionary else []
		los.append(PackedStringArray(lo.map(str)))
	return {"id": String(def.get("id", "")), "name": String(v.get("name", "")), "text": String(v.get("text", "")),
		"team": PackedStringArray(team.map(str)), "format": String(v.get("format", "")),
		"handler": String(v.get("handler", "")), "loadouts": los}


## Draws the triggers of a map or scenario. The graph is a view (GDD 04
## §4.9): an edit drawn in it is not saved, and the graph is drawn again from
## the definition with a note saying so.
func show_triggers(owner: String) -> void:
	_graph_owner = owner
	_tresult.text = ""
	ToolUi.select_id(_owners, owner)
	_draw_triggers()
	_fill_trigger_pick()
	_clear_trigger_form()


func _draw_triggers() -> void:
	_graph_data = TriggerGraph.build(model.templates, _graph_owner)
	_trig_empty.visible = false
	_graph_holder.visible = true
	_graph = _load_graph(_graph_holder, _graph, _graph_data)
	var g: CGEGraph = _graph.get("graph")
	g.node_created.connect(_on_trigger_graph_edited.unbind(1))
	g.node_deleted.connect(_on_trigger_graph_edited.unbind(1))
	g.link_created.connect(_on_trigger_graph_edited.unbind(3))
	g.link_deleted.connect(_on_trigger_graph_edited.unbind(1))


## The editor changed the trigger graph. Applied after the editor's command is done.
func _on_trigger_graph_edited() -> void:
	_refuse_trigger_edit.call_deferred()


func _refuse_trigger_edit() -> void:
	_draw_triggers()
	_tresult.text = "Not saved: the trigger graph only shows the triggers. Edit them in the definition text (Template tab)."


## Loads one trigger of the shown map or scenario into the trigger form
## (sw-ll4.24). A trigger from another template (inherited) is not edited
## here; the form says so and the Template tab shows it.
func open_trigger(id: String) -> void:
	_tf_result.text = ""
	_tf_id = id
	_tf_def = {}
	_tf_original = {}
	ToolUi.select_id(_trig_pick, id)
	var owner_kind := model.templates.kind_of(_graph_owner) if model != null and model.templates.has(_graph_owner) else ""
	_tf_context = TriggerEdit.context_of(owner_kind)
	if _tf_context.is_empty():
		_clear_trigger_form()
		_tf_head.text = "Choose a map or scenario with triggers above."
		return
	var def: Variant = _editable_trigger(id)
	if def == null:
		_clear_trigger_form()
		_tf_head.text = "%s: not editable here" % id
		_tf_result.text = "Not saved: this trigger comes from another template; edit it in the Template tab."
		return
	_tf_def = def
	_tf_original = (def as Dictionary).duplicate(true)
	_tf_body.visible = true
	_tf_head.text = "%s · %s trigger on %s" % [id, _tf_context, _graph_owner]
	_fill_form_options()
	_render_trigger_rows()


## The shown trigger's definition, parsed, when it is one of this model's
## templates with values; otherwise null.
func _editable_trigger(id: String) -> Variant:
	if model == null or id.is_empty() or model.file_of(id).is_empty() or model.templates.kind_of(id) != "trigger":
		return null
	var def: Variant = JSON.parse_string(model.definition_text(id))
	if not def is Dictionary or not (def as Dictionary).get("values") is Dictionary:
		return null
	return def


func _clear_trigger_form() -> void:
	_tf_id = ""
	_tf_def = {}
	_tf_original = {}
	_tf_body.visible = false
	_tf_head.text = "Choose a trigger below or click one in the graph to edit it here." if not _graph_owner.is_empty() \
		else "Choose a map or scenario above; then pick one of its triggers to edit it here."


## The trigger form's values: the trigger's `values`, edited in place.
func _tf_values() -> Dictionary:
	return _tf_def.get("values", {}) as Dictionary


## The trigger picker lists the shown owner's triggers by id, each with its
## text as a tooltip; without an owner it is greyed out and says why.
func _fill_trigger_pick() -> void:
	_trig_pick.clear()
	var has_owner := not _graph_owner.is_empty() and model != null and model.templates.has(_graph_owner)
	_trig_pick.disabled = not has_owner
	_trig_pick.tip = "The trigger the form edits" if has_owner else "Choose a map or scenario above first"
	_trig_new.disabled = not has_owner
	if has_owner:
		for id in model.templates.values_of(_graph_owner).get("triggers", []):
			var tid := String(id)
			var text := str(model.templates.values_of(tid).get("text", "")) if model.templates.has(tid) else ""
			ToolUi.add_item(_trig_pick, tid, tid, text if not text.is_empty() else tid)
	ToolUi.select_id(_trig_pick, "")


## Adds a new trigger to the shown map or scenario (sw-r6fe): one validated
## write (PackageEditor.add_trigger), then the form opens on it. The trigger
## starts with the context's first event and no actions; the package has to
## accept it, or nothing is written.
func _new_trigger() -> void:
	_tf_result.text = ""
	var context := ""
	if model != null and model.templates.has(_graph_owner):
		context = TriggerEdit.context_of(model.templates.kind_of(_graph_owner))
	if context.is_empty():
		_tf_result.text = "Not saved: choose a map or scenario above first."
		return
	var id := model.unused_id("%s_trigger" % _graph_owner)
	var def := {"id": id, "kind": "trigger", "values": {"on": TriggerEdit.event_kinds(context)[0], "do": []}}
	var errs := model.add_trigger(_graph_owner, JSON.stringify(def, "\t"))
	if not errs.is_empty():
		_tf_result.text = "Not saved:\n" + "\n".join(errs)
		return
	_fill_problems()
	_draw_triggers()
	_fill_trigger_pick()
	open_trigger(id)
	_tf_result.text = "Added to %s; saved to %s." % [_graph_owner, model.file_of(id)]


## Fills the form's pickers for the loaded trigger and sets its event, fire
## limit and delay. Signals are silent: nothing is edited by loading.
func _fill_form_options() -> void:
	var values := _tf_values()
	var on := String(values.get("on", ""))
	var kinds := TriggerEdit.event_kinds(_tf_context)
	_tf_on.clear()
	if not on.is_empty() and not on in kinds:
		_tf_on.add_item(on)  # an event the form does not list stays as written
	for k: String in kinds:
		_tf_on.add_item(k)
	for i in _tf_on.item_count:
		if _tf_on.get_item_text(i) == on:
			_tf_on.select(i)
	_tf_max.set_value_no_signal(int(values.get("max_fires", 1)))
	_tf_after.set_value_no_signal(int(values.get("after_turns", 0)))
	_tf_add_if.clear()
	for k: String in TriggerEdit.check_kinds(_tf_context):
		_tf_add_if.add_item(k)
	_tf_add_do.clear()
	for k: String in TriggerEdit.action_kinds(_tf_context):
		_tf_add_do.add_item(k)


func _on_event_picked(i: int) -> void:
	_edit_result(TriggerEdit.set_event(_tf_values(), _tf_on.get_item_text(i), _tf_context))


func _on_limits_changed() -> void:
	_edit_result(TriggerEdit.set_limits(_tf_values(), int(_tf_max.value), int(_tf_after.value)))


func _add_row(list_key: String) -> void:
	var picker := _tf_add_if if list_key == "if" else _tf_add_do
	if picker.selected < 0:
		return
	_edit_result(TriggerEdit.add_row(_tf_values(), list_key, picker.get_item_text(picker.selected), _tf_context))
	_render_trigger_rows()


func _move_row(list_key: String, index: int, delta: int) -> void:
	_edit_result(TriggerEdit.move_row(_tf_values(), list_key, index, delta))
	_render_trigger_rows()


func _remove_row(list_key: String, index: int) -> void:
	_edit_result(TriggerEdit.remove_row(_tf_values(), list_key, index))
	_render_trigger_rows()


## A field's text changed: the row keeps it (no redraw, so typing is not lost).
func _set_row_field(text: String, list_key: String, index: int, field: String) -> void:
	_edit_result(TriggerEdit.set_field(_tf_values(), list_key, index, field, text))


## A check inside an `any` changed its field (no redraw, as for top-level rows).
func _set_sub_field(text: String, index: int, sub: int, field: String) -> void:
	_edit_result(TriggerEdit.set_sub_field(_tf_values(), index, sub, field, text))


func _add_sub_row(index: int, kind: String) -> void:
	if kind.is_empty():
		return
	_edit_result(TriggerEdit.add_sub_row(_tf_values(), index, kind, _tf_context))
	_render_trigger_rows()


func _move_sub_row(index: int, sub: int, delta: int) -> void:
	_edit_result(TriggerEdit.move_sub_row(_tf_values(), index, sub, delta))
	_render_trigger_rows()


func _remove_sub_row(index: int, sub: int) -> void:
	_edit_result(TriggerEdit.remove_sub_row(_tf_values(), index, sub))
	_render_trigger_rows()


## A filter's value changed (no redraw). An empty value removes the filter.
func _set_where_value(text: String, key: String) -> void:
	_edit_result(TriggerEdit.set_where(_tf_values(), key, text))


func _remove_where(key: String) -> void:
	_edit_result(TriggerEdit.set_where(_tf_values(), key, ""))
	_render_where()


## Adds the filter typed in the key and value boxes. A key already there is set to the new value.
func _add_where() -> void:
	var value := _tf_where_value.text.strip_edges()
	if value.is_empty():
		_edit_result("a filter needs a value")
		return
	var err := TriggerEdit.set_where(_tf_values(), _tf_where_key.text.strip_edges(), value)
	_edit_result(err)
	if err.is_empty():
		_tf_where_key.text = ""
		_tf_where_value.text = ""
		_render_where()


func _edit_result(err: String) -> void:
	_tf_result.text = "" if err.is_empty() else "Not changed: " + err


func _render_trigger_rows() -> void:
	var values := _tf_values()
	_fill_rows(_tf_if, "if", values.get("if", []))
	_fill_rows(_tf_do, "do", values.get("do", []))
	_render_where()


## The where filters, one row each: the field as a label, its value editable, and remove.
func _render_where() -> void:
	for c in _tf_where.get_children():
		_tf_where.remove_child(c)
		c.queue_free()
	var where: Dictionary = _tf_values().get("where", {})
	for k in where:
		var key := String(k)
		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = key
		row.add_child(name_label)
		var value := LineEdit.new()
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.text = TriggerEdit.text_of(where[k])
		value.text_changed.connect(_set_where_value.bind(key))
		row.add_child(value)
		var remove := Button.new()
		remove.text = "Remove"
		remove.pressed.connect(_remove_where.bind(key))
		row.add_child(remove)
		_tf_where.add_child(row)


func _fill_rows(box: VBoxContainer, list_key: String, rows: Array) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	for i in rows.size():
		box.add_child(_row_widget(list_key, i, rows[i]))


## One check or action: its kind, its fields as text, and up, down and
## remove. A kind the form does not edit (an `any`) is left to the Template tab.
func _row_widget(list_key: String, index: int, row: Variant) -> Control:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	box.add_child(head)
	var kind := TriggerEdit.kind_of(list_key, row) if row is Dictionary else ""
	var title := Label.new()
	title.text = "%d. %s" % [index + 1, kind]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	for b: Array in [["Up", -1], ["Down", 1]]:
		var move := Button.new()
		move.text = b[0]
		move.pressed.connect(_move_row.bind(list_key, index, b[1]))
		head.add_child(move)
	var remove := Button.new()
	remove.text = "Remove"
	remove.pressed.connect(_remove_row.bind(list_key, index))
	head.add_child(remove)
	var known: Dictionary = TriggerEdit.CHECK_FIELDS if list_key == "if" else TriggerEdit.ACTION_FIELDS
	if not row is Dictionary or not kind in known:
		var note := Label.new()
		note.text = "Edit this one in the Template tab."
		box.add_child(note)
		return box
	box.add_child(_field_grid(TriggerEdit.fields_of(list_key, kind), row, func(t: String, f: String) -> void: _set_row_field(t, list_key, index, f)))
	if list_key == "if" and kind == "any":
		box.add_child(_any_checks(index, row))
	return box


## The checks inside an `any` (one level deep): each edited like a top-level check, and an add row of the inner kinds.
func _any_checks(index: int, row: Dictionary) -> Control:
	var box := VBoxContainer.new()
	var caption := Label.new()
	caption.text = "Any of these holds:"
	box.add_child(caption)
	var subs: Array = row.get("of", [])
	for s in subs.size():
		box.add_child(_sub_row_widget(index, s, subs[s]))
	var add := HBoxContainer.new()
	box.add_child(add)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k: String in TriggerEdit.inner_check_kinds(_tf_context):
		picker.add_item(k)
	add.add_child(picker)
	var add_button := Button.new()
	add_button.text = "Add check"
	add_button.pressed.connect(func() -> void: _add_sub_row(index, picker.get_item_text(picker.selected) if picker.selected >= 0 else ""))
	add.add_child(add_button)
	return box


## One check inside an `any`: its kind, its fields, and up, down and remove. An `any` in it is left to the Template tab.
func _sub_row_widget(index: int, sub: int, row: Variant) -> Control:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	box.add_child(head)
	var kind := TriggerEdit.kind_of("if", row) if row is Dictionary else ""
	var title := Label.new()
	title.text = "%d.%d %s" % [index + 1, sub + 1, kind]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	for b: Array in [["Up", -1], ["Down", 1]]:
		var move := Button.new()
		move.text = b[0]
		move.pressed.connect(_move_sub_row.bind(index, sub, b[1]))
		head.add_child(move)
	var remove := Button.new()
	remove.text = "Remove"
	remove.pressed.connect(_remove_sub_row.bind(index, sub))
	head.add_child(remove)
	if not row is Dictionary or kind == "any" or not kind in TriggerEdit.CHECK_FIELDS:
		var note := Label.new()
		note.text = "Edit this one in the Template tab."
		box.add_child(note)
		return box
	box.add_child(_field_grid(TriggerEdit.fields_of("if", kind), row, func(t: String, f: String) -> void: _set_sub_field(t, index, sub, f)))
	return box


## One field per row: its name and an editable text. `on_text` runs with (text, field) on each change.
func _field_grid(fields: Array, row: Dictionary, on_text: Callable) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	for f: String in fields:
		var l := Label.new()
		l.text = f
		grid.add_child(l)
		var field := LineEdit.new()
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.text = TriggerEdit.text_of(row.get(f))
		field.text_changed.connect(func(t: String) -> void: on_text.call(t, f))
		grid.add_child(field)
	return grid


func _build_trigger_form(parent: Control) -> void:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	_tf_head = Label.new()
	_tf_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_tf_head)
	_trig_pick = ToolUi.picker("", "Choose a trigger")
	_trig_pick.item_selected.connect(func(i: int) -> void: open_trigger(ToolUi.id_at(_trig_pick, i)))
	col.add_child(ToolUi.field("Trigger", _trig_pick))
	_trig_new = Button.new()
	_trig_new.text = "New trigger"
	_trig_new.tooltip_text = "Adds a trigger to the shown map or scenario and opens it in the form"
	_trig_new.pressed.connect(_new_trigger)
	col.add_child(_trig_new)
	_tf_body = VBoxContainer.new()
	_tf_body.visible = false
	col.add_child(_tf_body)
	_tf_body.add_child(_inspect_label("Event"))
	_tf_on = OptionButton.new()
	_tf_on.item_selected.connect(_on_event_picked)
	_tf_body.add_child(_tf_on)
	var limits := GridContainer.new()
	limits.columns = 2
	_tf_body.add_child(limits)
	limits.add_child(_inspect_label("Fires (0 = no limit)"))
	_tf_max = _limit_spin()
	limits.add_child(_tf_max)
	limits.add_child(_inspect_label("Delay (turns)"))
	_tf_after = _limit_spin()
	limits.add_child(_tf_after)
	_tf_max.value_changed.connect(_on_limits_changed.unbind(1))
	_tf_after.value_changed.connect(_on_limits_changed.unbind(1))
	_tf_body.add_child(_inspect_label("Filters (where)"))
	_tf_where = VBoxContainer.new()
	_tf_body.add_child(_tf_where)
	var add_where := HBoxContainer.new()
	_tf_body.add_child(add_where)
	_tf_where_key = LineEdit.new()
	_tf_where_key.placeholder_text = "field, e.g. player"
	_tf_where_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_where.add_child(_tf_where_key)
	_tf_where_value = LineEdit.new()
	_tf_where_value.placeholder_text = "value"
	_tf_where_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_where.add_child(_tf_where_value)
	var add_filter := Button.new()
	add_filter.text = "Add filter"
	add_filter.pressed.connect(_add_where)
	add_where.add_child(add_filter)
	_tf_body.add_child(_inspect_label("Checks (all must hold)"))
	_tf_if = VBoxContainer.new()
	_tf_body.add_child(_tf_if)
	var add_if := HBoxContainer.new()
	_tf_body.add_child(add_if)
	_tf_add_if = OptionButton.new()
	_tf_add_if.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_if.add_child(_tf_add_if)
	var add_check := Button.new()
	add_check.text = "Add check"
	add_check.pressed.connect(_add_row.bind("if"))
	add_if.add_child(add_check)
	_tf_body.add_child(_inspect_label("Actions (in order)"))
	_tf_do = VBoxContainer.new()
	_tf_body.add_child(_tf_do)
	var add_do := HBoxContainer.new()
	_tf_body.add_child(add_do)
	_tf_add_do = OptionButton.new()
	_tf_add_do.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_do.add_child(_tf_add_do)
	var add_action := Button.new()
	add_action.text = "Add action"
	add_action.pressed.connect(_add_row.bind("do"))
	add_do.add_child(add_action)
	var hint := Label.new()
	hint.text = "The text, and an any inside an any: Template tab. Values written as a number, true or a list are read as that; any other text is a name."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tf_body.add_child(hint)
	var apply := Button.new()
	apply.text = "Apply trigger"
	apply.pressed.connect(func() -> void: apply_trigger())
	_tf_body.add_child(apply)
	_tf_result = Label.new()
	_tf_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tf_body.add_child(_tf_result)


func _limit_spin() -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0
	s.max_value = 99
	s.step = 1
	s.rounded = true
	return s


## The form's Apply: writes the loaded trigger if the package stays valid,
## then draws it again from the definition. Returns the errors.
func apply_trigger() -> PackedStringArray:
	if _tf_id.is_empty() or _tf_def.is_empty():
		return PackedStringArray()
	var id := _tf_id
	var def: Dictionary = TriggerEdit.normalize(_tf_def)
	if JSON.stringify(def) == JSON.stringify(TriggerEdit.normalize(_tf_original)):
		_tf_result.text = "No change."
		return PackedStringArray()
	var errs := model.replace(id, JSON.stringify(def, "\t"))
	if not errs.is_empty():
		_tf_result.text = "Not saved:\n" + "\n".join(errs)
		return errs
	_fill_problems()
	_draw_triggers()
	if selected_id == id:
		select(id)
		_tabs.current_tab = _trig_page.get_index()
	open_trigger(id)
	_tf_result.text = "Saved to %s." % model.file_of(id)
	return errs


## Draws one dialogue (DialogueGraph) on the Dialogues tab. Its graph is
## editable: changes made in the editor are written to the dialogue
## (sync_dialogue) and the graph is drawn again from the definition.
func show_dialogue(id: String) -> void:
	_dgraph_id = id
	ToolUi.select_id(_dialogues, id)
	_dlg_empty.visible = false
	_dgraph_holder.visible = true
	_dgraph_data = DialogueGraph.build(model.templates, id)
	_dgraph = _load_graph(_dgraph_holder, _dgraph, _dgraph_data)
	var g: CGEGraph = _dgraph.get("graph")
	g.node_created.connect(_on_dialogue_graph_edited.unbind(1))
	g.node_deleted.connect(_on_dialogue_graph_edited.unbind(1))
	g.link_created.connect(_on_dialogue_graph_edited.unbind(3))
	g.link_deleted.connect(_on_dialogue_graph_edited.unbind(1))
	_dinspect.visible = false


## The editor changed its graph. Applied after the editor's command is done.
func _on_dialogue_graph_edited() -> void:
	sync_dialogue.call_deferred()


## Shows the inspector for a dialogue node selected in the graph: its name,
## speaker and text, ready to edit.
func _inspect_dialogue_node(name: String) -> void:
	var nodes: Dictionary = model.templates.values_of(_dgraph_id).get("nodes", {})
	if not nodes.get(name) is Dictionary:
		_dinspect.visible = false
		return
	var node: Dictionary = nodes[name]
	_dinspect_node = name
	_dname.text = name
	_dspeaker.text = String(node.get("speaker", ""))
	_dtext.text = String(node.get("text", ""))
	_dinspect.visible = true


## The inspector's Apply: renames the node `old` to `new_name` and sets its
## speaker and text. The change is validated and saved like a graph edit
## (DialogueEdit); a refused one is shown and undone on screen. Returns the errors.
func edit_dialogue_node(old: String, new_name: String, speaker: String, text: String) -> PackedStringArray:
	var def: Variant = _editable_dialogue()
	if def == null:
		_dresult.text = "Not saved: the nodes of '%s' come from another template; edit them in the Template tab." % _dgraph_id
		return PackedStringArray(["the nodes are not in this template"])
	var original := (def as Dictionary).duplicate(true)
	var values: Dictionary = def["values"]
	var name := new_name.strip_edges()
	var err := DialogueEdit.rename(values, old, name)
	if err.is_empty():
		err = DialogueEdit.set_line(values, name, speaker, text)
	if not err.is_empty():
		_dresult.text = "Not saved:\n" + err
		return PackedStringArray([err])
	return _save_dialogue(def, original)


## The shown dialogue's definition, parsed, when its nodes are in this
## template; otherwise null.
func _editable_dialogue() -> Variant:
	if _dgraph == null or _dgraph_id.is_empty() or model == null or model.file_of(_dgraph_id).is_empty():
		return null
	var def: Variant = JSON.parse_string(model.definition_text(_dgraph_id))
	if not def is Dictionary or not (def as Dictionary).get("values") is Dictionary or not ((def as Dictionary)["values"] as Dictionary).has("nodes"):
		return null
	return def


## Writes a changed definition and draws the dialogue again from it.
func _save_dialogue(def: Dictionary, original: Dictionary) -> PackedStringArray:
	if def == original:
		return PackedStringArray()
	var errs := model.replace(_dgraph_id, JSON.stringify(def, "\t"))
	_dresult.text = ("Saved to %s." % model.file_of(_dgraph_id)) if errs.is_empty() else "Not saved:\n" + "\n".join(errs)
	_fill_problems()
	if selected_id == _dgraph_id:
		select(selected_id)
	show_dialogue(_dgraph_id)
	return errs


## Writes the graph editor's changes to the shown dialogue: new nodes get a
## name, links the editor drew or lost become links or unlinks, and nodes
## the editor deleted are removed. The definition is validated and written
## like any edit; then the graph is drawn again from the definition, so a
## refused change is undone on screen too. Returns the errors.
func sync_dialogue() -> PackedStringArray:
	if _dgraph == null or _dgraph_id.is_empty() or model == null or model.file_of(_dgraph_id).is_empty():
		return PackedStringArray()
	var g: CGEGraph = _dgraph.get("graph")
	var def: Variant = _editable_dialogue()
	if def == null:
		_dresult.text = "Not saved: the nodes of '%s' come from another template; edit them in the Template tab." % _dgraph_id
		show_dialogue(_dgraph_id)
		return PackedStringArray(["the nodes are not in this template"])
	var original := (def as Dictionary).duplicate(true)
	var values: Dictionary = def["values"]
	var before := DialogueEdit.pairs(values)
	# Editor node ID -> dialogue node name. Variable nodes are not dialogue nodes.
	var names := {}
	var fresh := []
	for nid: int in g.get_all_node_ids():
		var n := g.get_node(nid) as WarGraphNode
		if n == null or n.kind == "var":
			continue
		if n.node_name.is_empty():
			fresh.append(nid)
		else:
			names[nid] = n.node_name
	for nid: int in fresh:
		names[nid] = DialogueEdit.new_name(values)
		DialogueEdit.add_node(values, names[nid])
	var now := []
	for nid: int in names:
		for l in g.get_links_from(nid):
			if names.has(l.end_node_id) and not now.has([names[nid], names[l.end_node_id]]):
				now.append([names[nid], names[l.end_node_id]])
	var alive := {}
	for nid: int in names:
		alive[names[nid]] = true
	# Lost links go first (a deleted node's links are among them), then new
	# links, then the nodes the editor deleted.
	for p: Array in before:
		if not now.has(p):
			DialogueEdit.unlink(values, p[0], p[1])
	for p: Array in now:
		if not before.has(p):
			DialogueEdit.link(values, p[0], p[1])
	for name: String in (values["nodes"] as Dictionary).keys():
		if not alive.has(name):
			DialogueEdit.remove_node(values, name)
	return _save_dialogue(def, original)


## Replaces the graph editor in `holder` with one showing `data`.
func _load_graph(holder: Control, old: Control, data: Dictionary) -> Control:
	if old != null:
		holder.remove_child(old)
		old.queue_free()
	var g := (load(GRAPH_SCENE) as PackedScene).instantiate() as Control
	g.set("graph_node_ui_scene", load(NODE_UI_SCENE))
	g.set("node_class", WarGraphNode)
	g.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(g)
	g.call("deserialize", {"nodes": data["nodes"], "links": data["links"]})
	g.connect("graph_element_selected", _on_graph_selected)
	return g


func graph_node_count() -> int:
	return (_graph_data.get("nodes", {}) as Dictionary).size()


func dialogue_node_count() -> int:
	return (_dgraph_data.get("nodes", {}) as Dictionary).size()


# --- building ------------------------------------------------------------------

func _build() -> void:
	# An outer margin keeps every control off the window edge (GDD 08 §8.2).
	var body := VBoxContainer.new()
	var framed := ToolUi.margin(body)
	framed.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(framed)
	var bar := HBoxContainer.new()
	body.add_child(bar)
	_package = ToolUi.picker("The content package being edited: its folder is in this list's tooltips")
	_package.item_selected.connect(func(i: int) -> void: open(ToolUi.id_at(_package, i)))
	bar.add_child(ToolUi.field("Package", _package, 0))
	_package.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var reload := Button.new()
	reload.text = "Reload"
	reload.tooltip_text = "Read the package's files again"
	reload.pressed.connect(func() -> void: open(package_dir))
	bar.add_child(reload)
	_status = Label.new()
	bar.add_child(_status)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 260
	body.add_child(split)
	_tree = Tree.new()
	_tree.hide_root = true
	_tree.custom_minimum_size = Vector2(240, 0)
	_tree.item_selected.connect(_on_tree_selected)
	split.add_child(_tree)
	_tabs = TabContainer.new()
	split.add_child(_tabs)
	var page := VBoxContainer.new()
	page.name = "Template"
	_tabs.add_child(page)
	_template_empty = ToolUi.empty_state("No template chosen. Pick one in the list on the left to see its values and edit its definition.\nTo add a template, pick one like it, give it a new id in its definition and press Add as new template.")
	page.add_child(_template_empty)
	_template_body = VBoxContainer.new()
	_template_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_template_body.visible = false
	page.add_child(_template_body)
	_info = Label.new()
	_info.mouse_filter = Control.MOUSE_FILTER_STOP  # its tooltip holds the id and file
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_template_body.add_child(_info)
	_chart_box = VBoxContainer.new()
	_chart_box.visible = false
	_template_body.add_child(_chart_box)
	_chart_box.add_child(ToolUi.hint("Element chart: the attacking element down, the defending element across. 200 is a double, 50 a half, 0 immune; 100 is neutral and is not written. A cell changes the definition below; Apply writes it."))
	var chart_scroll := ScrollContainer.new()
	chart_scroll.custom_minimum_size = Vector2(0, 200)
	_chart_box.add_child(chart_scroll)
	_chart = GridContainer.new()
	chart_scroll.add_child(_chart)
	_values = Tree.new()
	_values.columns = 3
	_values.hide_root = true
	_values.column_titles_visible = true
	_values.set_column_title(0, "Field")
	_values.set_column_title(1, "Value (flattened)")
	_values.set_column_title(2, "Set by")
	_values.custom_minimum_size = Vector2(0, 100)
	_values.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_template_body.add_child(_values)
	_source = TextEdit.new()
	_source.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_source.size_flags_stretch_ratio = 1.5
	_source.custom_minimum_size = Vector2(0, 100)
	_template_body.add_child(_source)
	var actions := HFlowContainer.new()
	_template_body.add_child(actions)
	for b: Array in [["Validate", validate_edit, "Check the whole package with this definition, without writing it"],
			["Apply", apply_edit, "Write this definition if the package stays valid"],
			["Add as new template", add_new, "Add this definition as a new template to the chosen file (give it an id nothing else uses)"]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.tooltip_text = b[2]
		btn.pressed.connect(b[1])
		actions.add_child(btn)
	_new_file = ToolUi.picker("The data file a new template is added to")
	var file_row := ToolUi.field("Add to file", _new_file)
	file_row.custom_minimum_size = Vector2(260, 0)
	actions.add_child(file_row)
	_result = Label.new()
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_template_body.add_child(_result)
	var trig := VBoxContainer.new()
	trig.name = "Triggers"
	_tabs.add_child(trig)
	_trig_page = trig
	_owners = ToolUi.picker("The overworld maps and scenarios that have triggers", "Choose a map or scenario")
	_owners.item_selected.connect(func(i: int) -> void: show_triggers(ToolUi.id_at(_owners, i)))
	trig.add_child(ToolUi.field("Triggers of", _owners))
	var tsplit := HSplitContainer.new()
	tsplit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	trig.add_child(tsplit)
	var gcol := VBoxContainer.new()
	gcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tsplit.add_child(gcol)
	_trig_empty = ToolUi.empty_state("")
	gcol.add_child(_trig_empty)
	_graph_holder = Control.new()
	_graph_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph_holder.clip_contents = true
	_graph_holder.visible = false
	gcol.add_child(_graph_holder)
	_tresult = Label.new()
	_tresult.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gcol.add_child(_tresult)
	var fscroll := ScrollContainer.new()
	fscroll.custom_minimum_size = Vector2(340, 0)
	fscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tsplit.add_child(fscroll)
	_build_trigger_form(fscroll)
	var dlg := VBoxContainer.new()
	dlg.name = "Dialogues"
	_tabs.add_child(dlg)
	_dialogues = ToolUi.picker("The package's dialogues", "Choose a dialogue")
	_dialogues.item_selected.connect(func(i: int) -> void: show_dialogue(ToolUi.id_at(_dialogues, i)))
	dlg.add_child(ToolUi.field("Dialogue", _dialogues))
	var dhint := ToolUi.hint("Drag from a node to another: a node with choices gets a choice to it, any other node its next. Delete a link or a node to remove it. Add Node makes node_N. Select a node to edit its name, speaker and text below the graph (do and if: Template tab). Each change is saved.")
	dlg.add_child(dhint)
	_dlg_empty = ToolUi.empty_state("")
	dlg.add_child(_dlg_empty)
	_dgraph_holder = Control.new()
	_dgraph_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dgraph_holder.clip_contents = true
	_dgraph_holder.visible = false
	dlg.add_child(_dgraph_holder)
	_dinspect = GridContainer.new()
	_dinspect.columns = 2
	_dinspect.visible = false
	dlg.add_child(_dinspect)
	_dinspect.add_child(_inspect_label("Node name"))
	_dname = LineEdit.new()
	_dname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dinspect.add_child(_dname)
	_dinspect.add_child(_inspect_label("Speaker"))
	_dspeaker = LineEdit.new()
	_dspeaker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dinspect.add_child(_dspeaker)
	_dinspect.add_child(_inspect_label("Text"))
	_dtext = LineEdit.new()
	_dtext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dinspect.add_child(_dtext)
	var apply := Button.new()
	apply.text = "Apply node"
	apply.pressed.connect(func() -> void: edit_dialogue_node(_dinspect_node, _dname.text, _dspeaker.text, _dtext.text))
	_dinspect.add_child(Control.new())
	_dinspect.add_child(apply)
	_dresult = Label.new()
	_dresult.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dlg.add_child(_dresult)
	_maps = MapPainter.new()
	_maps.saved.connect(_on_map_saved)
	_tabs.add_child(_maps)
	_world = OverworldPainter.new()
	_world.saved.connect(_on_map_saved)
	_tabs.add_child(_world)
	var sheets := VBoxContainer.new()
	sheets.name = "Team sheets"
	_tabs.add_child(sheets)
	_sheets = ToolUi.picker("The package's team sheets", "Choose a team sheet")
	_sheets.item_selected.connect(func(i: int) -> void: open_team_sheet(ToolUi.id_at(_sheets, i)))
	sheets.add_child(ToolUi.field("Team sheet", _sheets))
	sheets.add_child(ToolUi.hint("A saved team's roster and the loadout each creature brings; the setup screens field these teams (Apply writes the sheet)."))
	_sheet_empty = ToolUi.empty_state("This package has no team sheets. Add one on the Template tab (a template of kind \"team_sheet\" with a name and a team).")
	sheets.add_child(_sheet_empty)
	var sscroll := ScrollContainer.new()
	sscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sheets.add_child(sscroll)
	_sheet_form = TeamSheetForm.new()
	_sheet_form.visible = false
	sscroll.add_child(_sheet_form)
	var sapply := Button.new()
	sapply.text = "Apply"
	sapply.tooltip_text = "Write this sheet if the package stays valid"
	sapply.pressed.connect(apply_team_sheet)
	sheets.add_child(sapply)
	_sheet_result = Label.new()
	_sheet_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheets.add_child(_sheet_result)
	_problems = ItemList.new()
	_problems.name = "Problems"
	_tabs.add_child(_problems)
	_fill_trigger_pick()
	_clear_trigger_form()


## The packages under res://data/packages, and the open one, by name; the
## folder is each item's tooltip (GDD 08 §8.1: no paths at rest).
func _fill_packages() -> void:
	_package.clear()
	var dirs := package_dirs()
	if not package_dir in dirs:
		dirs.append(package_dir)
	for d in dirs:
		ToolUi.add_item(_package, package_name(d), d, d)
	ToolUi.select_id(_package, package_dir)


## The package folders under res://data/packages (each with a manifest).
static func package_dirs(root: String = "res://data/packages") -> PackedStringArray:
	var out := PackedStringArray()
	for d in DirAccess.get_directories_at(root):
		if FileAccess.file_exists("%s/%s/manifest.json" % [root, d]):
			out.append("%s/%s" % [root, d])
	return out


## A package's name from its manifest, else its folder's name in words.
static func package_name(dir: String) -> String:
	var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	if m is Dictionary and not str((m as Dictionary).get("name", "")).is_empty():
		return str(m["name"])
	return ToolUi.humanize(dir.trim_suffix("/").get_file())


## The templates by kind ("Battle map (5)"), each by name with its id and
## file in the tooltip.
func _fill_tree() -> void:
	_tree.clear()
	var root := _tree.create_item()
	for kind in model.kinds():
		var k := _tree.create_item(root)
		k.set_text(0, "%s (%d)" % [ToolUi.humanize(kind), model.ids_of(kind).size()])
		k.set_tooltip_text(0, "Kind: %s" % kind)
		k.set_selectable(0, false)
		k.collapsed = true
		for id in model.ids_of(kind):
			var it := k.create_child()
			it.set_text(0, ToolUi.name_of(model, id))
			it.set_tooltip_text(0, "Id: %s\nFile: %s" % [id, model.file_of(id)])
			it.set_metadata(0, id)
	var keep := ToolUi.selected_id(_new_file)
	_new_file.clear()
	for f in model.files:
		ToolUi.add_file(_new_file, f)
	if _new_file.item_count > 0:
		_new_file.select(maxi(ToolUi.index_of(_new_file, keep), 0))


## The maps and scenarios with triggers, by name. With none, or none
## chosen, the graph's place says what to do (GDD 08 §8.5).
func _fill_owners() -> void:
	_owners.clear()
	for kind: String in ["overworld_map", "scenario"]:
		for id in model.ids_of(kind):
			if not (model.templates.values_of(id).get("triggers", []) as Array).is_empty():
				ToolUi.add_template(_owners, model, id)
	ToolUi.select_id(_owners, _graph_owner)
	_owners.disabled = _owners.item_count == 0
	_owners.tip = "The overworld maps and scenarios that have triggers" if _owners.item_count > 0 \
		else "No map or scenario in this package has triggers"
	_trig_empty.text = "No triggers drawn. Choose a map or scenario above to draw its triggers, then pick one of them on the right to edit it." \
		if _owners.item_count > 0 else \
		"No map or scenario in this package has triggers. Add a trigger template, then list its id in a map's or scenario's \"triggers\" (Template tab)."


func _fill_dialogues() -> void:
	_dialogues.clear()
	for id in model.ids_of("dialogue"):
		ToolUi.add_template(_dialogues, model, id)
	ToolUi.select_id(_dialogues, _dgraph_id)
	_dialogues.disabled = _dialogues.item_count == 0
	_dialogues.tip = "The package's dialogues" if _dialogues.item_count > 0 else "This package has no dialogues"
	_dlg_empty.text = "No dialogue drawn. Choose one above to draw its nodes and edit them." if _dialogues.item_count > 0 \
		else "This package has no dialogues. Add a dialogue template in the Template tab to draw it here."


func _inspect_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _fill_problems() -> void:
	_problems.clear()
	for e in model.errors:
		_problems.add_item(e)
		_problems.set_item_tooltip(_problems.item_count - 1, e)
	if model.errors.is_empty():
		_problems.add_item("No problems: the package loads with every template.", null, false)
	_status.text = "%d templates · %s" % [model.templates.ids().size() if model.templates != null else 0,
		"no problems" if model.errors.is_empty() else "%d problems" % model.errors.size()]


func _show(errs: PackedStringArray, ok_text: String) -> void:
	_result.text = ok_text if errs.is_empty() else "Not saved:\n" + "\n".join(errs)


## The painter wrote through `model`, which has reloaded itself.
func _on_map_saved(_id: String) -> void:
	_fill_tree()
	_fill_owners()
	_fill_dialogues()
	_fill_problems()


func _on_tree_selected() -> void:
	var it := _tree.get_selected()
	if it != null and it.get_metadata(0) != null:
		select(String(it.get_metadata(0)))


func _on_graph_selected(node: Variant) -> void:
	var el: Variant = node.get("graph_element") if node != null else null
	if el is WarGraphNode and (el as WarGraphNode).kind == "trigger" and model.file_of((el as WarGraphNode).node_name) != "":
		var tid := (el as WarGraphNode).node_name
		select(tid)
		_tabs.current_tab = _trig_page.get_index()  # the form is beside the graph: stay on it
		open_trigger(tid)
	elif el is WarGraphNode and (el as WarGraphNode).kind in ["line", "choice", "end"]:
		_inspect_dialogue_node((el as WarGraphNode).node_name)
