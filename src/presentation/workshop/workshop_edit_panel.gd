class_name WorkshopEditPanel
extends VBoxContainer
## The workshop's Edit tab (sw-ln92.2): switches the battlefield to editing
## and holds the order being drawn. The workshop makes the edits.

signal edit_toggled(on: bool)
signal paint_pressed
signal save_new_pressed(id: String)
signal turn_changed

const ORDERS: Array[String] = ["move", "attack_move", "attack", "hold"]

var _toggle: CheckButton
var _order: OptionButton
var _turn: SpinBox
var _paint: Button
var _new_id: LineEdit
var _status: Label


func _init() -> void:
	name = "Edit"
	_toggle = CheckButton.new()
	_toggle.name = "EditToggle"
	_toggle.text = BehaviourWorkshop._tr("workshop.edit.toggle")
	_toggle.toggled.connect(func(on: bool) -> void: edit_toggled.emit(on))
	add_child(_toggle)
	add_child(ToolUi.hint(BehaviourWorkshop._tr("workshop.edit.hint")))
	_order = ToolUi.picker()
	for o in ORDERS:
		ToolUi.add_item(_order, ToolUi.humanize(o), o)
	add_child(ToolUi.field(BehaviourWorkshop._tr("workshop.edit.order"), _order))
	_turn = SpinBox.new()
	_turn.min_value = 1
	_turn.value_changed.connect(func(_v: float) -> void: turn_changed.emit())
	add_child(ToolUi.field(BehaviourWorkshop._tr("workshop.edit.turn"), _turn))
	_paint = Button.new()
	_paint.name = "Paint"
	_paint.text = BehaviourWorkshop._tr("workshop.edit.paint")
	_paint.pressed.connect(func() -> void: paint_pressed.emit())
	add_child(_paint)
	_new_id = LineEdit.new()
	add_child(ToolUi.field(BehaviourWorkshop._tr("workshop.edit.new_id"), _new_id))
	var save := Button.new()
	save.text = BehaviourWorkshop._tr("workshop.edit.save_new")
	save.pressed.connect(func() -> void: save_new_pressed.emit(_new_id.text.strip_edges()))
	add_child(save)
	_status = UiTheme.label("", "SmallLabel", true)
	add_child(_status)


func show_scenario(turns: int, on_open_ground: bool) -> void:
	_turn.max_value = maxi(turns, 1)
	_paint.disabled = on_open_ground
	_paint.tooltip_text = BehaviourWorkshop._tr("workshop.edit.paint.open" if on_open_ground else "workshop.edit.paint.tip")


func set_editing(on: bool) -> void:
	_toggle.set_pressed_no_signal(on)


func order_type() -> String:
	return ToolUi.selected_id(_order)


func set_order(type: String, turn: int) -> void:
	ToolUi.select_id(_order, type)
	_turn.value = turn


func turn() -> int:
	return int(_turn.value)


func say(text: String, bad: bool = false) -> void:
	_status.text = text
	_status.theme_type_variation = "SmallBadLabel" if bad else "SmallLabel"
