class_name GlossaryLabel
extends RichTextLabel
## Text whose defined terms are readable (GDD 07, 01 pillar 3): every term
## the Glossary knows is underlined, and hovering one shows its tooltip with
## the live value for `context` (see Glossary.tooltip). Presentation only.
##
## Keyboard and gamepad (sw-wqc): a label with terms takes focus. ui_right
## and ui_left step through its terms; the focused term gets a ring and its
## tooltip, anchored under the term (not the mouse). ui_cancel dismisses the
## tip; stepping past the first or last term hands focus on to the next
## control. Mouse hover is unchanged.

const TIP_OFFSET := Vector2(14, 18)
const TERM_GAP := 4.0  ## px between a focused term and its tooltip
const _RING := Color(1, 1, 1, 0.95)

var glossary: Glossary
## What the hovered values are read from (Glossary.tooltip's ctx).
var context: Dictionary = {}

var _tip: GlossaryTooltip
var _plain: String = ""
## [{"meta": "term:<id>", "from", "to": char range in the parsed text,
## "text": the term as written}], in reading order.
var _terms: Array = []
## Keyboard-focused index into _terms, -1 for none.
var _focus_term: int = -1
## The focused term's tip was dismissed with ui_cancel.
var _dismissed: bool = false
var _default_focus: int = Control.FOCUS_ACCESSIBILITY


func _init() -> void:
	bbcode_enabled = true
	fit_content = true
	scroll_active = false
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta_underlined = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	_default_focus = focus_mode
	meta_hover_started.connect(_on_hover)
	meta_hover_ended.connect(_on_unhover)
	gui_input.connect(_on_gui_input)
	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(_on_focus_exited)


## Sets plain text; defined terms become links and focusable stops.
func set_linked(plain: String) -> void:
	_plain = plain
	text = glossary.bbcode(plain) if glossary != null else plain.replace("[", "[lb]")
	_terms = _term_ranges(plain)
	focus_mode = Control.FOCUS_ALL if not _terms.is_empty() else _default_focus
	_drop_focus_term()


func get_linked() -> String:
	return _plain


## The tooltip for a link's meta ("term:<id>"), or {}.
func tip_for(meta: Variant) -> Dictionary:
	var m := str(meta)
	if glossary == null or not m.begins_with("term:"):
		return {}
	return glossary.tooltip(m.substr(5), context)


func _on_hover(meta: Variant) -> void:
	var tip := tip_for(meta)
	if tip.is_empty():
		return
	_ensure_tip()
	_tip.show_tip(tip)
	_place_tip(get_global_mouse_position())
	_tip.show()


func _on_unhover(_meta: Variant) -> void:
	# A keyboard-focused term keeps its tip when the mouse leaves a link.
	if _tip != null and _focus_term < 0:
		_tip.hide()


func _ensure_tip() -> void:
	if _tip == null:
		_tip = GlossaryTooltip.new()
		_tip.top_level = true
		add_child(_tip)


## Where each defined term sits in the parsed text (BBCode tags do not count,
## and an escaped "[" is one character, so plain offsets match).
func _term_ranges(plain: String) -> Array:
	var out := []
	if glossary == null:
		return out
	var at := 0
	for span: Dictionary in glossary.link(plain):
		var word := String(span["text"])
		if String(span["term"]) != "":
			out.append({"meta": "term:" + String(span["term"]), "from": at, "to": at + word.length(), "text": word})
		at += word.length()
	return out


# --- keyboard and gamepad (sw-wqc) ----------------------------------------------

func _on_gui_input(event: InputEvent) -> void:
	if _terms.is_empty() or not has_focus():
		return
	if event.is_action_pressed(&"ui_cancel") and _tip != null and _tip.visible:
		_tip.hide()
		_dismissed = true
		accept_event()
	elif event.is_action_pressed(&"ui_right") or event.is_action_pressed(&"ui_left"):
		var dir := 1 if event.is_action_pressed(&"ui_right") else -1
		if _focus_term >= 0 and _dismissed:
			# The first arrow after a dismissal brings the same term back.
			_dismissed = false
			_show_term(_focus_term)
			accept_event()
		elif _step_focus(dir):
			accept_event()


## Moves the keyboard focus `dir` terms along. False past either end, so the
## event goes on to Godot's focus navigation.
func _step_focus(dir: int) -> bool:
	var next := _focus_term + dir if _focus_term >= 0 else (0 if dir > 0 else _terms.size() - 1)
	if next < 0 or next >= _terms.size():
		return false
	_focus_term = next
	_dismissed = false
	_show_term(next)
	return true


func _show_term(i: int) -> void:
	_ensure_tip()
	_tip.show_tip(tip_for(_terms[i]["meta"]))
	_place_tip_near(term_rect(i))
	_tip.show()
	queue_redraw()


func _on_focus_entered() -> void:
	_focus_term = -1  # the first arrow press picks the term
	# A click focuses a label too. Clicks must not take the arrows, which pan
	# the map (GUIDE pan_left/pan_right), so only keyboard or pad focus stays.
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		release_focus.call_deferred()


func _on_focus_exited() -> void:
	_drop_focus_term()


func _drop_focus_term() -> void:
	_focus_term = -1
	_dismissed = false
	if _tip != null:
		_tip.hide()
	queue_redraw()


## The screen rect of term `i`'s first line, measured with the label's font
## and alignment (Godot does not expose per-link rects).
func term_rect(i: int) -> Rect2:
	var t: Dictionary = _terms[i]
	var line := get_character_line(int(t["from"]))
	if line < 0:
		return Rect2(get_global_rect().position, Vector2.ZERO)
	var first := get_line_range(line).x
	var before := get_parsed_text().substr(first, int(t["from"]) - first)
	var font := get_theme_font("normal_font")
	var fs := get_theme_font_size("normal_font_size")
	var box := get_theme_stylebox("normal")
	var inner_w := size.x - box.get_margin(SIDE_LEFT) - box.get_margin(SIDE_RIGHT)
	var line_w := get_line_width(line)
	var x := 0.0
	if horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x = (inner_w - line_w) * 0.5
	elif horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x = inner_w - line_w
	x += font.get_string_size(before, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := font.get_string_size(String(t["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var local := Vector2(box.get_margin(SIDE_LEFT) + x, box.get_margin(SIDE_TOP) + get_line_offset(line))
	return Rect2(get_global_rect().position + local, Vector2(w, get_line_height(line)))


func _draw() -> void:
	if _focus_term < 0 or not has_focus():
		return
	var r := term_rect(_focus_term)
	r.position -= get_global_rect().position
	draw_rect(r.grow(2.0), _RING, false, 1.5)


# --- placement -------------------------------------------------------------------

## Places the tooltip beside the cursor at `cursor` (global), flipped to the
## cursor's left or above when it would leave the window, then clamped inside
## the window rect (sw-dqj). Presentation only.
func _place_tip(cursor: Vector2) -> void:
	var box := _tip.get_combined_minimum_size().max(_tip.size)
	var win := get_viewport_rect()
	var pos := cursor + TIP_OFFSET
	if pos.x + box.x > win.end.x:
		pos.x = cursor.x - TIP_OFFSET.x - box.x
	if pos.y + box.y > win.end.y:
		pos.y = cursor.y - TIP_OFFSET.y - box.y
	_tip.global_position = _inside(pos, box, win)


## Places the tooltip under the term rect `r` (global), above it when it
## would leave the window, clamped inside the window like _place_tip (sw-wqc).
func _place_tip_near(r: Rect2) -> void:
	var box := _tip.get_combined_minimum_size().max(_tip.size)
	var win := get_viewport_rect()
	var pos := Vector2(r.position.x, r.end.y + TERM_GAP)
	if pos.y + box.y > win.end.y:
		pos.y = r.position.y - TERM_GAP - box.y
	_tip.global_position = _inside(pos, box, win)


static func _inside(pos: Vector2, box: Vector2, win: Rect2) -> Vector2:
	return Vector2(
		clampf(pos.x, win.position.x, maxf(win.position.x, win.end.x - box.x)),
		clampf(pos.y, win.position.y, maxf(win.position.y, win.end.y - box.y)))
