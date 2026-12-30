class_name WorkshopTunePanel
extends VBoxContainer
## The workshop's tuning panel (sw-ln92.2): a row for every number and method
## choice of WorkshopTuning.groups, which reads them from the data schema.
## It shows and asks; the workshop's draft decides (value_set, value_reset).

signal value_set(field: Dictionary, value: Variant)
signal value_reset(field: Dictionary)
signal undo_pressed
signal save_pressed(variant: String)
signal promote_pressed

## Rows drawn at most (a filter that matches everything says little).
const MAX_ROWS: int = 300

var _groups: Array[Dictionary] = []
## Group IDs folded out.
var _open: Dictionary = {}
var _filter: LineEdit
var _changed: CheckBox
var _rows: VBoxContainer
var _undo: Button
var _save: Button
var _promote: Button
var _name: LineEdit
var _status: Label


func _init() -> void:
	name = "Tune"
	_filter = LineEdit.new()
	_filter.name = "Filter"
	_filter.placeholder_text = BehaviourWorkshop._tr("workshop.tune.filter")
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_t: String) -> void: _fill())
	add_child(_filter)
	_changed = CheckBox.new()
	_changed.text = BehaviourWorkshop._tr("workshop.tune.changed")
	_changed.toggled.connect(func(_on: bool) -> void: _fill())
	add_child(_changed)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)
	_status = UiTheme.label("", "SmallLabel", true)
	_status.name = "Status"
	add_child(_status)
	_name = LineEdit.new()
	_name.name = "VariantName"
	add_child(ToolUi.field(BehaviourWorkshop._tr("workshop.tune.name"), _name))
	var buttons := HFlowContainer.new()
	add_child(buttons)
	_undo = _button("Undo", "workshop.tune.undo", func() -> void: undo_pressed.emit())
	_save = _button("Save", "workshop.tune.save", func() -> void: save_pressed.emit(_name.text.strip_edges()))
	_save.tooltip_text = BehaviourWorkshop._tr("workshop.tune.save.tip")
	_promote = _button("Promote", "workshop.tune.promote", func() -> void: promote_pressed.emit())
	_promote.tooltip_text = BehaviourWorkshop._tr("workshop.tune.promote.tip")
	for b: Button in [_undo, _save, _promote]:
		buttons.add_child(b)


func _button(id: String, key: String, pressed: Callable) -> Button:
	var b := Button.new()
	b.name = id
	b.text = BehaviourWorkshop._tr(key)
	b.pressed.connect(pressed)
	return b


## Shows `groups`; `dirty`: there are edits to undo or save; `tuned`: there is
## a tune to promote.
func show_groups(groups: Array[Dictionary], variant: String, dirty: bool, tuned: bool) -> void:
	_groups = groups
	_undo.disabled = not dirty
	_save.disabled = not dirty
	_promote.disabled = not tuned
	if not _name.has_focus():
		_name.text = "" if variant in [WorkshopScenario.BASE, WorkshopDraft.EDITED] else variant
	_fill()


func say(text: String, bad: bool = false) -> void:
	_status.text = text
	_status.theme_type_variation = "SmallBadLabel" if bad else "SmallLabel"


func status() -> String:
	return _status.text


## The rows' control for a field (tests, the scene): null when it is not shown.
func control_of(id: String, path: String) -> Control:
	return _rows.find_child(_control_name(id, path), true, false) as Control


static func _control_name(id: String, path: String) -> String:
	return ("%s/%s" % [id, path]).replace("/", "|")


func filter(text: String) -> void:
	_filter.text = text
	_fill()


func _fill() -> void:
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	var words := _filter.text.to_lower().split(" ", false)
	var searching := not words.is_empty() or _changed.button_pressed
	var left := MAX_ROWS
	for g in _groups:
		var fields: Array = (g["fields"] as Array).filter(func(f: Dictionary) -> bool:
			var text := ("%s %s %s" % [g["name"], f["id"], f["label"]]).to_lower()
			return (f["tuned"] or not _changed.button_pressed) and Array(words).all(func(w: String) -> bool: return text.contains(w)))
		if fields.is_empty():
			continue
		var id: String = g["id"]
		var head := Button.new()
		head.toggle_mode = true
		head.button_pressed = searching or _open.has(id)
		head.disabled = searching
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		head.text = BehaviourWorkshop._tr("workshop.tune.group").format({"name": g["name"], "kind": g["kind"], "count": (g["fields"] as Array).size(),
			"changed": (g["fields"] as Array).filter(func(f: Dictionary) -> bool: return f["tuned"]).size()})
		head.tooltip_text = "Id: " + id
		head.toggled.connect(func(on: bool) -> void:
			if on:
				_open[id] = true
			else:
				_open.erase(id)
			_fill.call_deferred())
		_rows.add_child(head)
		if head.button_pressed:
			for f: Dictionary in fields.slice(0, left):
				_rows.add_child(_row(f))
			left = maxi(left - fields.size(), 0)


func _row(f: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = f["label"]
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.tooltip_text = _tip(f)
	if f["tuned"]:
		l.theme_type_variation = "CardHeadLabel"
	row.add_child(l)
	var c: Control = _choice(f) if f["type"] in ["bool", "choice"] else _number(f)
	c.name = _control_name(f["id"], f["path"])
	c.custom_minimum_size = Vector2(120, 0)
	c.tooltip_text = l.tooltip_text
	row.add_child(c)
	var reset := Button.new()
	reset.text = "↺"
	reset.tooltip_text = BehaviourWorkshop._tr("workshop.tune.reset")
	reset.disabled = not f["tuned"]
	reset.pressed.connect(func() -> void: value_reset.emit(f))
	row.add_child(reset)
	return row


static func _tip(f: Dictionary) -> String:
	var parts := PackedStringArray([BehaviourWorkshop._tr("workshop.tune.from").format({"path": f["path"],
		"from": f["from"] if not String(f["from"]).is_empty() else BehaviourWorkshop._tr("workshop.tune.unset")})])
	if f["unit"] != "":
		parts.append(BehaviourWorkshop._tr("workshop.tune.unit").format({"unit": f["unit"]}))
	for k: String in ["min", "max"]:
		if f[k] != null:
			parts.append(BehaviourWorkshop._tr("workshop.tune." + k).format({"n": f[k]}))
	return "\n".join(parts)


func _number(f: Dictionary) -> LineEdit:
	var e := LineEdit.new()
	var shown := "" if f["value"] == null else str(f["value"])
	e.text = shown
	e.placeholder_text = BehaviourWorkshop._tr("workshop.tune.default")
	# Enter and leaving the field both commit, once.
	var sent := [shown]
	var commit := func() -> void:
		if e.text == sent[0]:
			return
		sent[0] = e.text
		_ask(f, e.text)
	e.text_submitted.connect(func(_t: String) -> void: commit.call())
	e.focus_exited.connect(commit)
	return e


func _choice(f: Dictionary) -> OptionButton:
	var o := ToolUi.picker()
	ToolUi.add_item(o, BehaviourWorkshop._tr("workshop.tune.default"), "", "")
	for c: String in f["choices"]:
		var bead: String = f["unbuilt"].get(c, "")
		ToolUi.add_item(o, c, c, "" if bead.is_empty() else BehaviourWorkshop._tr("workshop.tune.unbuilt").format({"bead": bead}))
		o.set_item_disabled(o.item_count - 1, not bead.is_empty())
	ToolUi.select_id(o, "" if f["value"] == null else str(f["value"]))
	o.item_selected.connect(func(i: int) -> void: _ask(f, ToolUi.id_at(o, i)))
	return o


func _ask(f: Dictionary, text: String) -> void:
	var r := WorkshopTuning.parse(f, text)
	if r["error"] != "":
		say(BehaviourWorkshop._tr("workshop.tune.refused").format({"error": "%s %s" % [f["path"], r["error"]]}), true)
	else:
		value_set.emit(f, r["value"])
