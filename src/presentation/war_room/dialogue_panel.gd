class_name DialoguePanel
extends PanelContainer
## Plays one dialogue (sw-62i): the speaker, the line and a button per
## available choice. It holds no state: it draws the view the session gives
## (OverworldSession.dialogue_view) and emits `picked` (a choice index, or -1
## to go on from a line without choices); the owner sends that to the session
## and calls `show_view` again. Runs standalone (F6) on a sample dialogue.

signal picked(choice: int)
signal closed

## Width of the spoken line at base resolution (GDD 08: about 80 characters).
const LINE_WIDTH := 460.0

## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return KeyBindings.fill(String(TranslationServer.translate(key)))


var _box: VBoxContainer
var _choices: int = 0
var _continue: Button


func _ready() -> void:
	theme_type_variation = &"DialoguePanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_box = VBoxContainer.new()
	_box.theme_type_variation = &"ModalGap"
	add_child(_box)
	if get_parent() == get_tree().root:
		_demo()


## Draws a dialogue view; an ended one closes the panel.
func show_view(view: Dictionary) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	if view.is_empty() or view.get("ended", false):
		visible = false
		closed.emit()
		return
	visible = true
	var who := String(view.get("speaker", ""))
	if not who.is_empty():
		_box.add_child(UiTheme.label(who.capitalize(), "SmallAccentLabel"))
	var line := UiTheme.label(_say(String(view["key"]), String(view["text"])), "", true)
	line.custom_minimum_size.x = LINE_WIDTH
	_box.add_child(line)
	var choices: Array = view.get("choices", [])
	_choices = choices.size()
	_continue = null
	if choices.is_empty():
		_continue = Button.new()
		_continue.text = _tr("dialogue.continue")
		_continue.custom_minimum_size.y = 36
		_continue.pressed.connect(func() -> void: picked.emit(-1))
		_box.add_child(_continue)
	for c: Dictionary in choices:
		var b := Button.new()
		b.text = _say(String(c["key"]), String(c["text"]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(LINE_WIDTH, 36)
		var i: int = c["index"]
		b.pressed.connect(func() -> void: picked.emit(i))
		_box.add_child(b)


## Whether the line on screen waits for a choice (Space does not skip it).
func has_choices() -> bool:
	return visible and _choices > 0


## Goes on from a line without choices, as its Continue button does; false
## when the line waits for a choice or nothing is shown.
func advance() -> bool:
	if not visible or _continue == null:
		return false
	_continue.pressed.emit()
	return true


static func _say(key: String, fallback: String) -> String:
	if key.is_empty():
		return fallback
	var t := TranslationServer.translate(key)
	return fallback if t == key else t


func _demo() -> void:
	var lines := {"a": {"text": "Hello", "choices": [{"index": 0, "text": "Hi"}]}}
	show_view({"speaker": "jeff", "key": "", "text": String(lines["a"]["text"]), "choices": lines["a"]["choices"]})
	picked.connect(func(_i: int) -> void: show_view({"ended": true}))
