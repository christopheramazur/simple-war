class_name ClickFocus
extends Node
## A mouse click gives the button under it the keyboard focus (Godot's default),
## and Space then presses that button again instead of ending the turn (sw-iqz6.7,
## Creature Arena and the war room). This node takes that focus back once the
## click is over. Focus that came from Tab, the arrow keys or a gamepad is kept:
## Space still presses it there (sw-hk0). Focus in a text field is never a button,
## so it is kept too; so is a button whose window keeps the keys (options, dialogs).
##
## A plain button is released after the release, so its `pressed` still fires. An
## OptionButton's list is different: once it is open, Godot routes the mouse into
## the list's own window, so the item pick never reaches this node. The list's
## `popup_hide` releases the focus instead.
##
## A screen adds one of these as a child; it needs no other wiring.

const WHEEL: Array[int] = [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]

## A mouse button is down and its release has not come yet.
var _pressing: bool = false
## The list whose close is already waited for, so a list is watched once.
var _watched: PopupMenu = null


func _init() -> void:
	name = "ClickFocus"


func _input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index in WHEEL:
		return
	if mb.pressed:
		_pressing = true
		# Deferred, so the press itself is handled first (an OptionButton opens its list).
		_watch_open_list.call_deferred()
	elif _pressing:
		_pressing = false
		# Deferred, so the button's own `pressed` runs first.
		_release_click_focus.call_deferred()


func _focused_button() -> BaseButton:
	var viewport := get_viewport()
	return null if viewport == null else viewport.gui_get_focus_owner() as BaseButton


## An OptionButton whose list has just opened keeps the focus until the list closes.
func _watch_open_list() -> void:
	var picker := _focused_button() as OptionButton
	if picker == null or not picker.get_popup().visible:
		return
	var list := picker.get_popup()
	if _watched == list:
		return
	_watched = list
	list.popup_hide.connect(func() -> void:
		_watched = null
		_release_click_focus.call_deferred(), CONNECT_ONE_SHOT)


func _release_click_focus() -> void:
	var button := _focused_button()
	if button == null:
		return
	var picker := button as OptionButton
	if picker != null and picker.get_popup().visible:
		return  # the list still owns the keys; _watch_open_list releases it on close
	if not keeps_keys(button):
		button.release_focus()


## Whether `button` owns the keys itself: a control inside a window that captures
## keys (options, dialogs).
static func keeps_keys(button: BaseButton) -> bool:
	var n: Node = button
	while n != null:
		if n is UiWindow and (n as UiWindow).captures_keys:
			return true
		n = n.get_parent()
	return false
