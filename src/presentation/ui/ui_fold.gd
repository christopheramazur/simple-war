class_name UiFold
extends VBoxContainer
## A section that folds to its heading (GDD 08 §8.2: optional detail inside one
## view, remembered as the player left it). The heading says what is inside
## ("Army", "2 of 6") folded or not. Whoever builds it keeps the state: it only
## says when the player folds it.

signal folded(on: bool)

## What the section holds.
var body: VBoxContainer
var _beside: Label
var _head: Button
var _title: String = ""


static func make(title: String, note: String = "", is_folded: bool = false) -> UiFold:
	var f := UiFold.new()
	f.theme_type_variation = &"TightGap"
	f._title = title
	f._head = UiTheme.button("", "FoldButton")
	f._head.pressed.connect(func() -> void:
		f.fold(f.body.visible)
		f.folded.emit(not f.body.visible))
	var beside := UiTheme.label(note, "SmallDimLabel")
	beside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	beside.offset_right = -6.0
	beside.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	beside.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	beside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	f._head.add_child(beside)
	f._beside = beside
	f.add_child(f._head)
	f.body = VBoxContainer.new()
	f.body.theme_type_variation = &"CardGap"
	f.add_child(f.body)
	f.fold(is_folded)
	return f


func fold(on: bool) -> void:
	body.visible = not on
	_head.text = "%s %s" % ["▸" if on else "▾", _title]


## Takes `other`'s heading and whether it is folded; not what it holds.
func take(other: UiFold) -> void:
	if _title != other._title or is_folded() != other.is_folded():
		_title = other._title
		fold(other.is_folded())
	if _beside.text != other._beside.text:
		_beside.text = other._beside.text


func is_folded() -> bool:
	return not body.visible


## The heading's button (what the keyboard focuses).
func head() -> Button:
	return _head
