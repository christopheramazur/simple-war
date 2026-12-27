class_name PlaybackLog
extends VBoxContainer
## The log of a whole match as its playback reaches each moment (sw-iqz6.12):
## one line per thing seen (PlaybackTell's log lines, told up to the frame
## shown), with a heading where a turn starts, earlier turns kept, and no cut.
## Hovering over a line marks the creatures it names; clicking pins the mark
## until the line is clicked again. It shows only; it holds no game state.

const FONT_PX: int = 12

## The squads (ids) the pointer or a pin marks now; [] for none.
signal squads_marked(squads: Array)

## The lines shown: [{frame, text, squads, heading?}], oldest first.
var lines: Array = []
## The line whose squads are pinned, -1 none.
var pinned: int = -1
var _hovered: int = -1


func _init() -> void:
	add_theme_constant_override(&"separation", 0)


## Shows `entries` ([{text, squads, heading?}], oldest first). Lines already
## shown stay as they are; new ones are added at the end and scrolled to.
func show_lines(entries: Array) -> void:
	var same := entries.size() >= lines.size()
	for i in mini(entries.size(), lines.size()):
		if String(entries[i]["text"]) != String(lines[i]["text"]):
			same = false
			break
	if not same:
		for c in get_children():
			remove_child(c)
			c.queue_free()
		lines = []
		if pinned >= 0 or _hovered >= 0:
			pinned = -1
			_hovered = -1
			squads_marked.emit([])
	if entries.size() == lines.size():
		return
	for i in range(lines.size(), entries.size()):
		add_child(_line(i, entries[i]))
	lines = entries.duplicate()
	_follow.call_deferred()


## The squads marked now: the hovered line's, else the pinned one's.
func marked() -> Array:
	var i := _hovered if _hovered >= 0 else pinned
	return (lines[i].get("squads", []) as Array).duplicate() if i >= 0 and i < lines.size() else []


## The pointer over line `i` (-1: off every line).
func hover(i: int) -> void:
	if i == _hovered:
		return
	_hovered = i
	squads_marked.emit(marked())


## Pins line `i`'s squads, or unpins them if it is pinned already.
func pick(i: int) -> void:
	pinned = -1 if pinned == i else i
	squads_marked.emit(marked())


func _line(i: int, e: Dictionary) -> Control:
	if bool(e.get("heading", false)):
		var h := UiTheme.label(String(e["text"]), "SmallLabel")
		h.name = "Heading%d" % i
		return h
	var b := Button.new()
	b.name = "Line%d" % i
	b.flat = true
	b.text = String(e["text"])
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override(&"font_size", FONT_PX)
	b.add_theme_color_override(&"font_color", Color(0.82, 0.84, 0.88))
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_entered.connect(hover.bind(i))
	b.mouse_exited.connect(func() -> void:
		if _hovered == i:
			hover(-1))
	b.pressed.connect(pick.bind(i))
	return b


## Scrolls the nearest scroll around it to the newest line.
func _follow() -> void:
	if get_child_count() == 0:
		return
	var n: Node = get_parent()
	while n != null and not n is ScrollContainer:
		n = n.get_parent()
	if n != null:
		(n as ScrollContainer).ensure_control_visible(get_child(get_child_count() - 1) as Control)
