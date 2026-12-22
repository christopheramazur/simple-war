class_name UiKeyHint
extends RefCounted
## Faint key reminders (sw-af41, GDD 08 §8.3a): the key that does a thing,
## written small and dim where the thing is, so it is learnt in passing and
## never competes with the control. A reminder never takes the pointer; the
## control's own tooltip says the same in words.

## How visible a reminder is (multiplies its dim label colour).
const ALPHA: float = 0.55
## Its font size, in logical pixels.
const FONT_SIZE: int = 10


## A faint label for inline use (in a row beside the control it is about).
static func make(text: String) -> Label:
	var l := UiTheme.label(text, "SmallDimLabel")
	l.name = "KeyHint"
	l.add_theme_font_size_override("font_size", FONT_SIZE)
	l.modulate.a = ALPHA
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## A faint label in `control`'s bottom-right corner (a key on a button). An
## empty `text` removes it. Returns the label (null when removed).
static func corner(control: Control, text: String) -> Label:
	var l := control.get_node_or_null(^"KeyHint") as Label
	if text.is_empty():
		if l != null:
			l.queue_free()
		return null
	if l == null:
		l = make(text)
		l.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		l.grow_vertical = Control.GROW_DIRECTION_BEGIN
		l.offset_right = -3.0
		l.offset_bottom = 0.0
		control.add_child(l)
	l.text = text
	return l
