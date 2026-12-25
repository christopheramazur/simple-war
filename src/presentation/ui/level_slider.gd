class_name LevelSlider
extends HBoxContainer
## A slider with its value in words beside it, for settings that are a level
## (a volume): 0 to 1 unless `slider` says otherwise. Its look is the theme's
## (UiTheme), like every other control's.

signal changed(value: float)

var slider: HSlider
## Words one value ("80%").
var say: Callable = func(v: float) -> String: return "%d%%" % roundi(v * 100.0): set = set_say
var value: float:
	get:
		return slider.value
	set(v):
		slider.set_value_no_signal(v)
		_show()

var _said: Label


func _init() -> void:
	slider = HSlider.new()
	slider.name = "Slider"
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(120, 28)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(v: float) -> void:
		_show()
		changed.emit(v))
	add_child(slider)
	_said = Label.new()
	_said.name = "Value"
	_said.custom_minimum_size = Vector2(52, 0)
	_said.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_said)
	mouse_filter = Control.MOUSE_FILTER_PASS
	slider.mouse_filter = Control.MOUSE_FILTER_PASS
	_show()


func set_say(words: Callable) -> void:
	say = words
	_show()


func _show() -> void:
	_said.text = String(say.call(slider.value))
