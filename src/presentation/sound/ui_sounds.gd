class_name UiSounds
extends RefCounted
## Gives every control its sound when it is used, without the screens knowing
## (GDD 08 §8.9): SoundDeck lets this watch the tree, as UiTooltip watches it
## for tooltips. What a control sounds like is the table's "controls", by its
## theme style (theme_type_variation), else its class; a new button style gets
## its own sound there. A control may name its own cue:
##   button.set_meta(UiSounds.CUE, "order")   ("" = silent)
##
## Only what a person did is heard: a value set by code is not.

const CUE := &"sound"
const _KNOWN := &"_has_sound"


func watch(tree: SceneTree) -> void:
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)


## The cue of a control: its own, its style's, else that of `kind`.
static func cue_of(c: Node, kind: String) -> String:
	if c.has_meta(CUE):
		return String(c.get_meta(CUE))
	var table := SoundTable.part("controls")
	if c is Control and table.has(String((c as Control).theme_type_variation)):
		return String(table[String((c as Control).theme_type_variation)])
	return String(table.get(kind, ""))


func _on_node_added(n: Node) -> void:
	if not (n is Control or n is PopupMenu) or n.has_meta(_KNOWN):
		return
	if n is OptionButton:
		(n as OptionButton).pressed.connect(_play.bind(n, "Button"))
		(n as OptionButton).item_selected.connect(func(_i: int) -> void: _play(n, "chosen"))
	elif n is BaseButton:
		(n as BaseButton).pressed.connect(_pressed.bind(n))
	elif n is TabBar:
		(n as TabBar).tab_changed.connect(func(_i: int) -> void: _play_used(n, "TabBar"))
	elif n is Slider:
		(n as Slider).value_changed.connect(func(_v: float) -> void: _play_used(n, "Slider"))
	elif n is ItemList:
		(n as ItemList).item_selected.connect(func(_i: int) -> void: _play(n, "chosen"))
	elif n is PopupMenu:
		(n as PopupMenu).id_pressed.connect(func(_i: int) -> void: _play(n, "chosen"))
	elif n is UiRoot:
		(n as UiRoot).opened.connect(_window.bind("window_opened"))
		(n as UiRoot).window_closed.connect(_window.bind("window_closed"))
	else:
		return
	n.set_meta(_KNOWN, true)


static func _play(n: Node, kind: String) -> void:
	SoundDeck.play(cue_of(n, kind))


## For what also reports a value that code set: heard while the person has it
## in hand (it has the focus, or the button is held down over it).
static func _play_used(c: Control, kind: String) -> void:
	if not c.is_visible_in_tree():
		return
	if c.has_focus() or (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and c.get_global_rect().grow(24.0).has_point(c.get_global_mouse_position())):
		_play(c, kind)


static func _pressed(b: BaseButton) -> void:
	if b.toggle_mode and not b.has_meta(CUE):
		SoundDeck.play(String(SoundTable.part("controls").get("toggled_on" if b.button_pressed else "toggled_off", "")))
	else:
		_play(b, "Button")


## Dialogs and menus open and close with a sound; what floats over the screen
## by itself (cards) does not.
static func _window(w: UiWindow, kind: String) -> void:
	if w.layer == UiWindow.Layer.MODAL:
		_play(w, kind)
