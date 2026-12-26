class_name UiWindow
extends Control
## The base of every popup, overlay and floating card (sw-ijp.2). A window
## says what it is (its layer, whether it takes the keyboard, which view
## contexts it belongs to); the screen's UiRoot decides where it goes,
## stacks it, closes it on Esc and gives focus back. Windows hold no game
## state: they show what they are given and emit what the player chose.

signal closed

enum Layer { HUD, BLOCKER, MODAL }

## A name the root can find it by ("options", "help"); "" for none.
var id: StringName = &""
var layer: Layer = Layer.MODAL
## While it is the top window: takes focus, and keys don't reach the
## screen beneath it.
var captures_keys: bool = true
var esc_closes: bool = true
## The view contexts it shows in (UiRoot.context); empty for all.
var contexts: PackedStringArray = []
## Whether its owner wants it shown; the context decides the rest.
var wanted: bool = true: set = set_wanted
## What gets focus when it opens; null for its first focusable control.
var focus_target: Control
var root: UiRoot


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_wanted(on: bool) -> void:
	wanted = on
	gate()


## Shows it when wanted and in one of its contexts.
func gate() -> void:
	visible = wanted and (contexts.is_empty() or root == null or contexts.has(String(root.context)))


func close() -> void:
	if is_queued_for_deletion():
		return
	if root != null:
		root.forget(self)
	closed.emit()
	queue_free()


## Space kept between a dialog and the window's edges.
const DIALOG_MARGIN: float = 16.0

var _panel: PanelContainer
var _body_scroll: ScrollContainer
var _body: VBoxContainer
var _actions: HBoxContainer
var _wanted_width: float = 0.0
var _shade: Panel
## The tallest the scrolling body may grow, in logical pixels (0: as tall as
## the window allows). A tabbed dialog sets it so every tab is the same
## height and a long tab scrolls instead of moving the tab bar (sw-nlv4.8).
var body_max_height: float = 0.0


## The usual modal body: the screen shaded, a centred panel `width` wide,
## and the column to fill. Only the body scrolls (vertically, inside a region
## capped to the window), so the buttons in `actions()` stay pinned at the
## bottom and always visible, at any window size or UI scale (GDD 08 §8.2,
## sw-nlv4.6; was the whole window scrolling, which pushed Close below the
## fold at 720p). The panel narrows to the window when the window is
## narrower than `width`. Horizontal scroll stays off so 200% never needs
## two axes (sw-opt, XAG 101). The scroll takes no focus and passes Esc to
## the root.
##
## `shade` false leaves the screen unshaded and clickable around the panel
## (the Controls help, which stays open while playing).
func dialog(width: float, shade: bool = true) -> VBoxContainer:
	_wanted_width = width
	if shade:
		_shade = UiTheme.backdrop("ScreenShadePanel")
		add_child(_shade)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	_panel = PanelContainer.new()
	_panel.theme_type_variation = &"ModalPanel"
	centre.add_child(_panel)
	var frame := VBoxContainer.new()
	frame.theme_type_variation = &"ModalGap"
	_panel.add_child(frame)
	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "Scroll"
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.focus_mode = Control.FOCUS_NONE
	frame.add_child(_body_scroll)
	_body = VBoxContainer.new()
	_body.name = "Body"
	_body.theme_type_variation = &"ModalGap"
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.add_child(_body)
	_actions = HBoxContainer.new()
	_actions.name = "Actions"
	_actions.theme_type_variation = &"MenuGap"
	_actions.visible = false
	frame.add_child(_actions)
	_body.minimum_size_changed.connect(_fit_dialog)
	_actions.minimum_size_changed.connect(_fit_dialog)
	resized.connect(_fit_dialog)
	_fit_dialog.call_deferred()
	return _body


## The dialog's pinned button row, under the scrolling body (call after
## `dialog`). Buttons added here share the width.
func actions() -> HBoxContainer:
	_actions.visible = true
	return _actions


## Pins `c` above the scrolling body (a title or a tab bar that must not
## scroll away; sw-nlv4.8). Call after `dialog`.
func pin_above(c: Control) -> Control:
	_body_scroll.get_parent().add_child(c)
	_body_scroll.get_parent().move_child(c, _body_scroll.get_index())
	c.minimum_size_changed.connect(_fit_dialog)
	return c


## Pins `c` between the scrolling body and the action buttons (a help line
## or a prompt that must stay in view; sw-nlv4.8). Call after `dialog`.
func pin_below(c: Control) -> Control:
	_body_scroll.get_parent().add_child(c)
	_body_scroll.get_parent().move_child(c, _actions.get_index())
	c.minimum_size_changed.connect(_fit_dialog)
	return c


## Changes the dialog's wanted width (it still narrows to the window).
func set_dialog_width(width: float) -> void:
	_wanted_width = width
	_fit_dialog()


## A right click on the dialog (not on a control that takes it, such as a
## squad chip) or on its shade closes it, as Esc does: one level back
## (sw-iqz6.2). Call after `dialog`.
func close_on_right_click() -> void:
	for c: Control in [_panel, _shade]:
		if c != null:
			c.gui_input.connect(_right_click_closes)


func _right_click_closes(e: InputEvent) -> void:
	var m := e as InputEventMouseButton
	if m != null and m.pressed and m.button_index == MOUSE_BUTTON_RIGHT and (root == null or root.top() == self):
		accept_event()
		close()


## Adds a button to the pinned row: expanding, 36 px tall.
func add_action(text: String, on_press: Callable, node_name: String = "") -> Button:
	var b := Button.new()
	b.text = text
	if not node_name.is_empty():
		b.name = node_name
	b.custom_minimum_size = Vector2(0, 36)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(on_press)
	actions().add_child(b)
	return b


## Sizes the body's scroll to its content, capped so the whole panel (body,
## buttons, padding) fits inside the window's margins; narrows the panel to
## the window when needed.
func _fit_dialog() -> void:
	if _body_scroll == null or not is_inside_tree():
		return
	var avail := size - Vector2(DIALOG_MARGIN, DIALOG_MARGIN) * 2.0
	_panel.custom_minimum_size.x = minf(_wanted_width, maxf(avail.x, 0.0))
	var chrome := _panel.get_combined_minimum_size().y - _body_scroll.custom_minimum_size.y
	var want := _body.get_combined_minimum_size().y
	var cap := maxf(avail.y - chrome, 48.0)
	if body_max_height > 0.0:
		cap = minf(cap, body_max_height)
	_body_scroll.custom_minimum_size.y = clampf(want, 0.0, cap)
