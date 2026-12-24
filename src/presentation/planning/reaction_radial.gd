class_name ReactionRadial
extends Control
## The battle screen's radial (shared by the war room and Creature Arena since
## sw-4upn.21, which folded ArenaRadial in). Two ways to open it:
##
## - open(): the reaction popup on a reactable squad (GDD 02 §2.2, R3Q4): its
##   reaction options as buttons in a ring around the squad, each a glyph
##   plus its name (never colour alone), and "skip" in the middle. Emits
##   `chosen` and closes; the owner submits the reaction.
## - open_ring(): a command ring (an order vocabulary's options, e.g. the
##   arena's orders and abilities for the selected creature): wedges around
##   a point, each labelled beside its wedge (left of the ring on the left
##   half, right on the right half) so long names stay readable. A disabled
##   wedge shows its reason and cannot be picked. It draws only and takes no
##   input itself (MOUSE_FILTER_IGNORE): its owner feeds it the pointer
##   (hover_at) and asks what is under it (pick_at), so the same menu works
##   opened by a click (pick with a second click) or by a held right button
##   (pick on release). Emits `picked` with the wedge's index.

signal chosen(reaction: String)
signal dismissed
## A ring wedge was picked (open_ring).
signal picked(index: int)
## The ring closed (picked or not).
signal closed

const RADIUS: float = 64.0
## Glyphs for the core reactions; others show their first letter.
const GLYPHS: Dictionary = {"halt": "■", "fall_back": "↶", "retarget": "⌖"}

var reactions: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Opens around `at` (this control's parent coordinates) with the
## opportunity's reaction names; `current` is the one already queued.
func open(at: Vector2, names: Array, current: String = "") -> void:
	reactions = names.duplicate()
	items = []
	_clear_buttons()
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = at
	size = Vector2.ZERO
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n := names.size()
	for i in n:
		var r: String = names[i]
		var b := Button.new()
		b.text = "%s %s" % [glyph(r), r.capitalize()]
		b.toggle_mode = true
		b.button_pressed = r == current
		b.tooltip_text = OrderTips.reaction_tip(r)
		var ang := -PI / 2.0 + TAU * i / maxf(n, 1)
		b.position = Vector2(cos(ang), sin(ang)) * RADIUS - Vector2(48, 14)
		b.custom_minimum_size = Vector2(96, 28)
		b.pressed.connect(_pick.bind(r))
		add_child(b)
	var skip := Button.new()
	skip.text = "✕"
	skip.tooltip_text = tr("planner.close")
	skip.position = Vector2(-14, -14)
	skip.custom_minimum_size = Vector2(28, 28)
	skip.pressed.connect(_close)
	add_child(skip)
	show()


static func glyph(reaction: String) -> String:
	return GLYPHS.get(reaction, reaction.left(1).to_upper())


func _pick(r: String) -> void:
	hide()
	chosen.emit(r)


func _close() -> void:
	hide()
	dismissed.emit()


func _clear_buttons() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()


## The ring (sw-l1su.87, ArenaRadial until sw-4upn.21) --------------------------

## Inner (dead zone) and outer radius of the ring, px.
const INNER: float = 26.0
const OUTER: float = 78.0
## Labels sit this far out from the centre.
const LABEL_AT: float = 92.0
const FONT_SIZE: int = 13
const BG := Color(0.07, 0.08, 0.1, 0.86)
const WEDGE := Color(0.2, 0.23, 0.28, 0.92)
const HOT := Color(0.98, 0.78, 0.3, 0.95)
const OFF := Color(0.45, 0.47, 0.5, 0.8)
const TEXT := Color(0.93, 0.94, 0.96)

## [{"text", "tip" (optional), "enabled", "act"}] in ring order from the top,
## clockwise.
var items: Array = []
## The centre, in this control's coordinates (it fills its parent).
var centre: Vector2 = Vector2.ZERO
## What the menu is about, drawn in the middle ("Coilback → Gloomcap").
var heading: String = ""
## "click" (pick with a left click) or "hold" (pick on right release).
var mode: String = "click"
var hot: int = -1
## Added to the pointer positions the owner passes (its own coordinates)
## to give this control's: the owner's position relative to this control.
var offset: Vector2 = Vector2.ZERO


func is_open() -> bool:
	return visible and not items.is_empty()


## Opens at `at` (the owner's coordinates; `origin` is the owner's position
## in this control) with `list`; the centre moves inward when the ring and
## its labels (measured) would leave the control.
func open_ring(at: Vector2, list: Array, title: String, how: String, origin: Vector2 = Vector2.ZERO) -> void:
	_clear_buttons()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	items = list.duplicate()
	heading = title
	mode = how
	hot = -1
	offset = origin
	var font := get_theme_default_font()
	var left := LABEL_AT + 20.0
	var right := LABEL_AT + 20.0
	for i in items.size():
		var dir := direction(i)
		var w := font.get_string_size(String(items[i].get("text", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x + 12.0
		if dir.x < -0.15:
			left = maxf(left, LABEL_AT + w)
		elif dir.x > 0.15:
			right = maxf(right, LABEL_AT + w)
		else:
			left = maxf(left, w * 0.5 + 8.0)
			right = maxf(right, w * 0.5 + 8.0)
	var area := size if size != Vector2.ZERO else get_parent_area_size()
	var top := LABEL_AT + 52.0
	var bottom := LABEL_AT + 52.0
	var p := at + offset
	centre = Vector2(clampf(p.x, left, maxf(area.x - right, left)), clampf(p.y, top, maxf(area.y - bottom, top)))
	visible = true
	queue_redraw()


func close() -> void:
	if not visible:
		return
	visible = false
	items = []
	hot = -1
	closed.emit()


## The wedge under `p` (this control's coordinates), or -1 in the middle,
## outside the labels or with nothing open.
func pick_at(p: Vector2) -> int:
	if not visible or items.is_empty():
		return -1
	var d := p + offset - centre
	if d.length() < INNER or d.length() > LABEL_AT + 70.0:
		return -1
	var n := items.size()
	var ang := fposmod(d.angle() + PI / 2.0 + PI / n, TAU)
	return clampi(int(ang / (TAU / n)), 0, n - 1)


## Highlights the wedge under `p`.
func hover_at(p: Vector2) -> void:
	var i := pick_at(p)
	if i != hot:
		hot = i
		queue_redraw()


## Picks the wedge under `p`: emits chosen and closes when it is enabled;
## anything else closes the menu. True when an item was chosen.
func release_at(p: Vector2) -> bool:
	var i := pick_at(p)
	if i >= 0 and bool(items[i].get("enabled", true)):
		close()
		picked.emit(i)
		return true
	close()
	return false


## The wedge's middle direction (unit vector), wedge 0 straight up.
func direction(i: int) -> Vector2:
	return Vector2.from_angle(-PI / 2.0 + TAU * i / maxf(items.size(), 1))


func _draw() -> void:
	if items.is_empty():
		return
	var font := get_theme_default_font()
	var n := items.size()
	var step := TAU / n
	draw_circle(centre, OUTER + 4.0, BG)
	for i in n:
		var a0 := -PI / 2.0 + step * i - step / 2.0
		var pts := PackedVector2Array()
		var seg := maxi(4, int(24.0 / n) + 2)
		for j in seg + 1:
			pts.append(centre + Vector2.from_angle(a0 + step * j / seg + 0.02) * (OUTER - 1.0))
		for j in range(seg, -1, -1):
			pts.append(centre + Vector2.from_angle(a0 + step * j / seg + 0.02) * (INNER + 2.0))
		var on: bool = items[i].get("enabled", true)
		var col := HOT if i == hot and on else (WEDGE if on else Color(WEDGE, 0.45))
		draw_colored_polygon(pts, col)
		var glyph := String(items[i].get("glyph", ""))
		if not glyph.is_empty():
			var gc := (Color.BLACK if i == hot and on else (TEXT if on else OFF))
			var gp := centre + direction(i) * ((INNER + OUTER) * 0.5)
			var gw := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string(font, gp + Vector2(-gw * 0.5, 5.0), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, gc)
	draw_circle(centre, INNER, BG)
	draw_arc(centre, OUTER + 4.0, 0.0, TAU, 48, Color(HOT, 0.6), 1.5)
	for i in n:
		var dir := direction(i)
		var text := String(items[i].get("text", ""))
		if text.is_empty():
			# An empty slot (ArenaPlan.ring's fixed slots): no label.
			continue
		var on: bool = items[i].get("enabled", true)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var at := centre + dir * LABEL_AT
		var x := at.x if dir.x > 0.15 else (at.x - w if dir.x < -0.15 else at.x - w * 0.5)
		var y := at.y + FONT_SIZE * 0.35 + (6.0 if dir.y > 0.9 else (-2.0 if dir.y < -0.9 else 0.0))
		var box := Rect2(Vector2(x - 4.0, y - FONT_SIZE - 1.0), Vector2(w + 8.0, FONT_SIZE + 7.0))
		draw_rect(box, Color(BG, 0.92) if i != hot else Color(0.25, 0.2, 0.08, 0.95))
		if i == hot and on:
			draw_rect(box, HOT, false, 1.0)
		draw_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, TEXT if on else OFF)
	if not heading.is_empty():
		var hw := font.get_string_size(heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var hp := centre + Vector2(-hw * 0.5, -(LABEL_AT + 44.0))
		draw_string_outline(font, hp, heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.85))
		draw_string(font, hp, heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, HOT)
	if hot >= 0 and String(items[hot].get("tip", "")) != "":
		var tip := String(items[hot]["tip"])
		var tw := minf(font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x, 360.0)
		var tp := centre + Vector2(-tw * 0.5, LABEL_AT + 36.0)
		draw_rect(Rect2(tp - Vector2(6, 14), Vector2(tw + 12, 20)), Color(BG, 0.95))
		draw_string(font, tp, tip, HORIZONTAL_ALIGNMENT_LEFT, 360.0, 12, TEXT)
	var hint := "click an option · right-click or Esc to close" if mode == "click" else "release over an option · release in the middle to cancel"
	var iw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_string_outline(font, centre + Vector2(-iw * 0.5, -(LABEL_AT + 28.0)), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(0, 0, 0, 0.85))
	draw_string(font, centre + Vector2(-iw * 0.5, -(LABEL_AT + 28.0)), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(TEXT, 0.8))
