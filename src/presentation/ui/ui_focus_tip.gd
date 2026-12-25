class_name UiFocusTip
extends PanelContainer
## A control's tooltip shown on keyboard or gamepad focus (sw-1jy.6). Godot
## opens `tooltip_text` on hover only, so a focus stop whose help lives in its
## tooltip (a squad's pool meter row, with its pressure ledger) gets this: on
## keyboard focus the host's current `tooltip_text` pops beside the host
## (UiTooltip.beside: below, else above, ...; never over it), `ui_cancel`
## dismisses it, `ui_accept` brings it back, and losing focus hides it.
## Mouse hover keeps Godot's own tooltip. Presentation only, no game state.

const META := &"focus_tip"

var _text: Label


func _init() -> void:
	top_level = true  # containers skip it; it floats over the screen
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = &"TooltipCardPanel"
	_text = UiTheme.label("", "SoftLabel")
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_text)


## Gives `host` a focus-popped tooltip. The tip node is made on first show.
static func attach(host: Control) -> void:
	if host.focus_entered.is_connected(_on_focus.bind(host)):
		return
	host.focus_entered.connect(_on_focus.bind(host))
	host.focus_exited.connect(hide_for.bind(host))
	host.gui_input.connect(_on_input.bind(host))


## The host's tip, or null before it has been shown.
static func tip_of(host: Control) -> UiFocusTip:
	if not host.has_meta(META):
		return null
	var t: Variant = host.get_meta(META)
	return t as UiFocusTip if is_instance_valid(t) else null


## Shows `host`'s tooltip text beside it (nothing when it has none).
static func show_for(host: Control) -> void:
	if host.tooltip_text.is_empty() or not host.is_inside_tree():
		return
	var tip := tip_of(host)
	if tip == null:
		tip = UiFocusTip.new()
		host.add_child(tip, false, Node.INTERNAL_MODE_BACK)
		host.set_meta(META, tip)
	tip._text.text = KeyBindings.fill(host.tooltip_text)
	tip._text.custom_minimum_size.x = 0.0
	tip._text.autowrap_mode = TextServer.AUTOWRAP_OFF
	UiTooltip.wrap_label(tip._text)
	tip.reset_size()
	tip.show()
	tip.place_beside(host.get_global_rect(), host.get_viewport_rect())


static func hide_for(host: Control) -> void:
	var tip := tip_of(host)
	if tip != null:
		tip.hide()


## Beside `object` (global) inside `win`, left edge lined up with it.
func place_beside(object: Rect2, win: Rect2) -> void:
	var box := get_combined_minimum_size().max(size)
	var align := object.position + Vector2(12.0, 12.0)  # beside() lines up at pointer - 12
	global_position = UiTooltip.beside(object, box, win, align)["position"]


static func _on_focus(host: Control) -> void:
	# A click focuses the row too; the mouse already has Godot's hover tooltip.
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		return
	show_for(host)


static func _on_input(event: InputEvent, host: Control) -> void:
	if not host.has_focus():
		return
	var tip := tip_of(host)
	var shown := tip != null and tip.visible
	if event.is_action_pressed(&"ui_cancel") and shown:
		tip.hide()
		host.accept_event()
	elif event.is_action_pressed(&"ui_accept") and not shown:
		show_for(host)
		host.accept_event()
