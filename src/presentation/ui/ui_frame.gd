class_name UiFrame
extends PanelContainer
## One floating panel over the view (GDD 08 §8.3a): a title row (one title,
## or a tab per page when panels are grouped) with a fold button, then a
## scrolling body. In play it is pinned: the title row only folds it, so a
## misclick never moves it. While its host arranges (UiFrames), a cover over
## it takes the pointer: drag to move, drag the corner to resize, drag a tab
## out to ungroup. It holds no game state; the panels it shows are the
## screen's own.

## The player pressed and released on the cover: what they did (a dictionary:
## kind "move" | "resize" | "tab", rect (Rect2, host coords), page (tab
## index), pointer (global position)). The host settles it.
signal arranged(what: Dictionary)
## Folded, unfolded or turned to another page: the host saves.
signal changed
## A pinned card's close button (only frames made by pinning have one).
signal close_requested
## Its content grew or shrank, or came or went: the host places it again.
signal refit

const MIN_SIZE := Vector2(160, 64)
## The resize handle at the bottom-right corner, in px.
const CORNER := 18.0

## The frame's spec (see UiFrames). Owned by the host; read it with value(),
## and write what the player sets with keep().
var spec: Dictionary = {}
## Whether the window is small: what the spec says under "small" goes first
## then, and what the player sets is kept there.
var small: bool = false: set = set_small
## Whether the host is arranging (shows the cover at the full size).
var arranging: bool = false: set = set_arranging
## The most height the host has room for here (the window, or down to a
## frame below it); the frame scrolls inside it.
var cap: float = INF

var _head: HBoxContainer
var _tabs: Array[Button] = []
var _title: Label
## A word beside the title ("2 new"), and each page's.
var _note: Label
var _notes: Dictionary = {}
var _fold: Button
var _key_hint: Label
## How much the host narrows frames so they still fit side by side (1: not).
var squeeze: float = 1.0
## The arrange key's name, shown faintly beside the fold button (sw-af41).
var arrange_key: String = "": set = set_arrange_key
var _scroll: ScrollContainer
var _lists: Array[VBoxContainer] = []
var _cover: _Cover
var _refit_queued: bool = false


## Builds a frame from `spec`, taking each listed panel from `panels` (id ->
## Control; null or missing ids are skipped).
static func make(frame_spec: Dictionary, panels: Dictionary) -> UiFrame:
	var f := UiFrame.new()
	f.spec = frame_spec
	f.name = "Frame%s" % str(frame_spec.get("id", "")).capitalize().replace(" ", "")
	f.theme_type_variation = &"FramePanel"
	f.mouse_filter = Control.MOUSE_FILTER_STOP  # a click on a frame never reaches the view
	var col := VBoxContainer.new()
	col.theme_type_variation = &"TightGap"
	f.add_child(col)
	f._head = HBoxContainer.new()
	f._head.name = "Head"
	f._head.theme_type_variation = &"TightGap"
	f._head.mouse_filter = Control.MOUSE_FILTER_STOP
	f._head.gui_input.connect(f._on_head_input)
	col.add_child(f._head)
	var pages: Array = frame_spec.get("pages", [])
	if pages.size() == 1:
		f._title = UiTheme.label(f.title_of(0), "FrameTitleLabel")
		f._title.name = "Title"
		f._title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		f._title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		f._title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		f._title.custom_minimum_size.y = 24
		f._head.add_child(f._title)
		f._note = UiTheme.label("", "SmallAccentLabel")
		f._note.name = "Note"
		f._note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		f._head.add_child(f._note)
	else:
		var group := ButtonGroup.new()
		for i: int in pages.size():
			var t := Button.new()
			t.name = "Tab%d" % i
			t.text = f.title_of(i)
			t.tooltip_text = t.text
			t.toggle_mode = true
			t.button_group = group
			t.flat = true
			t.focus_mode = Control.FOCUS_NONE  # Space stays the screen's
			t.theme_type_variation = &"CompactButton"
			t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			t.custom_minimum_size = Vector2(24, 24)
			t.pressed.connect(f.set_page.bind(i))
			f._head.add_child(t)
			f._tabs.append(t)
	f._key_hint = UiKeyHint.make("")
	f._key_hint.visible = false
	f._head.add_child(f._key_hint)
	f._fold = Button.new()
	f._fold.name = "Fold"
	f._fold.flat = true
	f._fold.focus_mode = Control.FOCUS_NONE
	f._fold.theme_type_variation = &"CompactButton"
	f._fold.custom_minimum_size = Vector2(24, 24)
	f._fold.pressed.connect(func() -> void: f.set_folded(not f.is_folded()))
	f._head.add_child(f._fold)
	if bool(frame_spec.get("transient", false)):
		var x := Button.new()
		x.name = "Close"
		x.text = "✕"
		x.flat = true
		x.focus_mode = Control.FOCUS_NONE
		x.theme_type_variation = &"CompactButton"
		x.custom_minimum_size = Vector2(24, 24)
		x.tooltip_text = Words.say("frames.close_card")
		x.pressed.connect(func() -> void: f.close_requested.emit())
		f._head.add_child(x)
	f._scroll = ScrollContainer.new()
	f._scroll.name = "Body"
	f._scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	col.add_child(f._scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	f._scroll.add_child(stack)
	for page: Dictionary in pages:
		var list := VBoxContainer.new()
		list.theme_type_variation = &"ListGap"
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.add_child(list)
		f._lists.append(list)
		for pid: Variant in page.get("panels", []):
			var c: Control = panels.get(str(pid))
			if c == null:
				continue
			if c.get_parent() != null:
				c.get_parent().remove_child(c)
			list.add_child(c)
			for sig: Signal in changes_of(c):
				sig.connect(f.queue_refit)
	# A frame never widens for a long button: it ends in an ellipsis with its
	# whole text in the tooltip (GDD 08 §8.2), as in a column.
	UiLayout._fit_rows(f)
	f._cover = _Cover.new()
	f._cover.frame = f
	f._cover.hide()
	f.add_child(f._cover)
	f._show_page()
	return f


## The signals of a panel that may change how much room it needs. A frame with
## nothing to show is hidden, and a control that is not seen does not say that
## its least size changed: only that it got a child.
static func changes_of(panel: Control) -> Array[Signal]:
	return [panel.visibility_changed, panel.minimum_size_changed, panel.child_order_changed]


## What the spec says for `key`, in a window of this size.
func value(key: String, fallback: Variant = null) -> Variant:
	return said(spec, key, small, fallback)


static func said(of: Dictionary, key: String, in_small: bool, fallback: Variant = null) -> Variant:
	var own: Dictionary = of.get("small", {})
	return own[key] if in_small and own.has(key) else of.get(key, fallback)


## Keeps what the player set, for windows of this size.
func keep(key: String, v: Variant) -> void:
	if not small:
		spec[key] = v
		return
	if not spec.has("small"):
		spec["small"] = {}
	spec["small"][key] = v


func set_small(on: bool) -> void:
	if on == small:
		return
	small = on
	if _scroll != null:
		_show_page()


## The title of page `i`: a key of locales/en.csv, or the words themselves.
func title_of(i: int) -> String:
	return Words.say(str((pages()[i] as Dictionary).get("title", ""))) if i >= 0 and i < pages().size() else ""


## A word beside a page's title, seen folded or not ("" for none).
func set_note(page: int, text: String) -> void:
	if str(_notes.get(page, "")) == text:
		return
	_notes[page] = text
	_show_page()


func id() -> String:
	return str(spec.get("id", ""))


func pages() -> Array:
	return spec.get("pages", [])


func is_folded() -> bool:
	return bool(value("folded", false))


func set_folded(on: bool) -> void:
	keep("folded", on)
	_show_page()
	changed.emit()


## Turns to page `i` (a tab of a grouped frame).
func set_page(i: int) -> void:
	keep("page", clampi(i, 0, pages().size() - 1))
	_show_page()
	changed.emit()


## The page shown: the chosen one, unless it has nothing to show now and
## another page has.
func shown_page() -> int:
	var want := clampi(int(value("page", 0)), 0, maxi(_lists.size() - 1, 0))
	if arranging or _has_content(want):
		return want
	for i: int in _lists.size():
		if _has_content(i):
			return i
	return want


## Whether any of its pages has something to show now.
func has_content() -> bool:
	for i: int in _lists.size():
		if _has_content(i):
			return true
	return false


## Whether it holds any panel at all on this screen (a frame of panels the
## screen lacks, such as replay controls outside a replay, never shows).
func has_panels() -> bool:
	for l: VBoxContainer in _lists:
		if l.get_child_count() > 0:
			return true
	return false


## The panel ids on page `i`.
func page_panels(i: int) -> Array:
	return (pages()[i] as Dictionary).get("panels", []) if i >= 0 and i < pages().size() else []


## The frame's height now: its content up to its size's height (the whole
## size while arranging, so the player sees the box they set).
func fit_height() -> float:
	var want := spec_size()
	var sb := get_theme_stylebox("panel")
	var pad := sb.get_minimum_size().y if sb != null else 0.0
	var head := _head.get_combined_minimum_size().y
	var gap := float(_scroll.get_parent_control().get_theme_constant("separation")) if not is_folded() else 0.0
	var least := pad + head
	if arranging:
		return clampf(want.y, least + 8.0, maxf(cap, least + 8.0))
	if is_folded():
		return least
	var page := shown_page()
	var content := _lists[page].get_combined_minimum_size().y if page < _lists.size() else 0.0
	return clampf(minf(want.y, least + gap + content), least, maxf(cap, least))


## The size its spec asks for, narrowed by the host on a narrow screen.
func spec_size() -> Vector2:
	var s: Array = value("size", [MIN_SIZE.x, 300])
	return Vector2(maxf(float(s[0]) * squeeze, MIN_SIZE.x), maxf(float(s[1]), MIN_SIZE.y))


## Sizes the frame for `fit_height` at the spec's width (the host places it).
func fit() -> void:
	var w := spec_size().x
	var h := fit_height()
	var sb := get_theme_stylebox("panel")
	var pad := sb.get_minimum_size().y if sb != null else 0.0
	var gap := float(_scroll.get_parent_control().get_theme_constant("separation"))
	_scroll.custom_minimum_size = Vector2(0, maxf(h - pad - _head.get_combined_minimum_size().y - gap, 0.0))
	custom_minimum_size = Vector2(w, 0)
	size = Vector2(w, h)


## The arrange key reminder beside the fold button ("" hides it). It hides
## while arranging: the arrange bar names the key then.
func set_arrange_key(text: String) -> void:
	arrange_key = text
	if _key_hint != null:
		_key_hint.text = text
		_key_hint.visible = not text.is_empty() and not arranging
		_show_page()


func set_arranging(on: bool) -> void:
	arranging = on
	if _key_hint != null:
		_key_hint.visible = not arrange_key.is_empty() and not on
	if _cover != null:
		_cover.visible = on
		_cover.queue_redraw()
		_show_page()


## Where the pointer is over its title row, as a tab index (-1 off the tabs;
## 0 for a frame with one page).
func tab_at(global_point: Vector2) -> int:
	if not _head.get_global_rect().has_point(global_point):
		return -1
	if _tabs.is_empty():
		return 0
	for i: int in _tabs.size():
		if _tabs[i].get_global_rect().has_point(global_point):
			return i
	return -1


func head_rect() -> Rect2:
	return _head.get_global_rect()


func queue_refit() -> void:
	if _refit_queued:
		return
	_refit_queued = true
	_do_refit.call_deferred()


func _do_refit() -> void:
	_refit_queued = false
	_show_page()
	refit.emit()


func _has_content(i: int) -> bool:
	if i < 0 or i >= _lists.size():
		return false
	for c: Node in _lists[i].get_children():
		var ctl := c as Control
		if ctl != null and ctl.visible and ctl.get_combined_minimum_size().y > 0.0:
			return true
	return false


func _show_page() -> void:
	var page := shown_page()
	for i: int in _lists.size():
		_lists[i].visible = i == page
	for i: int in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == page)
		_tabs[i].visible = arranging or _has_content(i)
		_tabs[i].text = "%s  %s" % [title_of(i), _notes[i]] if not str(_notes.get(i, "")).is_empty() else title_of(i)
	_scroll.visible = not is_folded()
	_fold.text = "▸" if is_folded() else "▾"
	if _note != null:
		_note.text = str(_notes.get(page, ""))
		_note.visible = not _note.text.is_empty()
	_fold.tooltip_text = Words.say("frames.show" if is_folded() else "frames.fold", {"title": title_of(page).to_lower()})
	if not arrange_key.is_empty():
		_fold.tooltip_text += "\n" + Words.say("frames.arrange_tip", {"key": arrange_key})


func _on_head_input(e: InputEvent) -> void:
	# Pinned (GDD 08 §8.3a): a click on the title only folds.
	var mb := e as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not arranging:
		set_folded(not is_folded())
		accept_event()


## The cover over a frame while arranging: an outline, the corner handle and
## a hint; it turns the pointer into a move, a resize or a tab drag.
class _Cover:
	extends Control

	var frame: UiFrame
	var _mode: String = ""
	var _grab: Vector2 = Vector2.ZERO
	var _start: Rect2 = Rect2()
	var _page: int = -1
	var _pointer: Vector2 = Vector2.ZERO

	func _init() -> void:
		name = "Cover"
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_MOVE
		tooltip_text = Words.say("frames.cover")

	func _gui_input(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_start = Rect2(frame.position, frame.size)
				_grab = mb.global_position
				_pointer = mb.global_position
				var corner := Rect2(size - Vector2(UiFrame.CORNER, UiFrame.CORNER), Vector2(UiFrame.CORNER, UiFrame.CORNER))
				var tab := frame.tab_at(mb.global_position)
				if corner.has_point(mb.position):
					_mode = "resize"
				elif tab >= 0 and frame.pages().size() > 1:
					_mode = "tab"
					_page = tab
				else:
					_mode = "move"
			elif not _mode.is_empty():
				var what := {"kind": _mode, "rect": Rect2(frame.position, frame.size), "page": _page, "pointer": mb.global_position}
				_mode = ""
				_page = -1
				queue_redraw()
				frame.arranged.emit(what)
			accept_event()
			return
		var mm := e as InputEventMouseMotion
		if mm != null and not _mode.is_empty():
			var d := mm.global_position - _grab
			_pointer = mm.global_position
			match _mode:
				"move":
					frame.position = _start.position + d
				"resize":
					frame.size = (_start.size + d).max(UiFrame.MIN_SIZE)
					frame.keep("size", [frame.size.x / frame.squeeze, frame.size.y])
					frame.fit()
			queue_redraw()
			accept_event()
		if mm != null:
			var corner := Rect2(size - Vector2(UiFrame.CORNER, UiFrame.CORNER), Vector2(UiFrame.CORNER, UiFrame.CORNER))
			mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE if corner.has_point(mm.position) else Control.CURSOR_MOVE

	func _draw() -> void:
		var accent := get_theme_color("font_color", &"AccentLabel")
		draw_rect(Rect2(Vector2.ZERO, size), Color(accent, 0.10))
		draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), accent, false, 2.0)
		for i: int in 3:
			var o := 4.0 + i * 5.0
			draw_line(size - Vector2(o, 3), size - Vector2(3, o), accent, 1.5)
		if _mode == "tab" and _page >= 0:
			var font := get_theme_default_font()
			var t := frame.title_of(_page)
			var at := _pointer - global_position + Vector2(12, 4)
			draw_string_outline(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color.BLACK)
			draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, accent)
