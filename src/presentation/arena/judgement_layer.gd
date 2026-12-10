class_name JudgementLayer
extends Control
## Creature Arena intents on the battlefield (sw-l1su.61, .66; arena 06 §6): drawn
## over a ContextView, in its battlefield metres. Each creature on the field
## gets an intent tag (what it will do with the order it was given, and
## whether it obeys, balks, goes wilful or goes above and beyond). With
## `show_judgement` on, each creature attacking a foe also shows how its
## SIMPL stats fuzz that intent: the band its archetype should fight from
## around the target (optimal, the filled ring), the band it will actually
## stand at from its misread distance (judged, the outlined rings), and
## where it believes the target is (the cross on the line to it).
##
## Presentation only: CreatureArena hands it the readings (ArenaJudgement)
## as `items`; it never touches the match.

const OBEY_COLORS := {
	"obeys": Color("9ecbff"),
	"beyond": Color("f2c14e"),
	"balks": Color("e5534b"),
	"wilful": Color("f08c3a"),
	"cornered": Color("c678dd"),
}
const OPTIMAL_COLOR := Color(0.45, 0.82, 0.54, 0.22)
const JUDGED_COLOR := Color("f2c14e")
const TAG_SIZE := 11
## Below this many pixels a metre the tags drop the target's name.
const COMPACT_PX_PER_M := 3.0

## The view it draws over (to_view maps metres to its pixels).
var view: ContextView
## One per creature on the field: {"pos": Vector2 m, "text": String,
## "short": the tag without the target's name (a small map), "obey": String, "mine": bool, "target_pos": Vector2 m (absent: no target),
## "optimal": [min, max] m or [], "judged": [min, max] m or [],
## "dist": m, "seen": m (what it reads the distance as)}.
var items: Array = []
## Draw the optimal and judged bands, and the opponent's tags too.
var show_judgement: bool = false
## The coming turn's forecast (sw-l1su.66; ArenaMatch.forecast, exact for
## now), as CreatureArena lays it out: {"paths": [{"pts" (metres), "mine",
## "fainted", "dhp"}], "attacks": [{"from", "to", "mine", "text"}],
## "lobs": [{"at", "radius", "mine"}], "abilities": [{"kind" (point /
## target / self), "at", "to", "radius", "text", "mine", "ally"}]}.
var forecast: Dictionary = {}
## Deploy arcs while placing (sw-l1su.68): {"centre", "radius", "field",
## "mine", "active", "text"} in metres; and chosen landing points
## {"at", "text"}.
var arcs: Array = []
var landings: Array = []
## What lasts (sw-l1su.88), as CreatureArena lays it out: effects [{"at"
## (m, the holder), "name", "kind" (field / buff / debuff), "radius" (m),
## "affects", "color", "left_s" (-1 lasting), "share" (0..1 of its time
## left), "mine"}] and ground [{"rects" (Rect2 m), "name", "color",
## "left_s"}].
var ongoing: Array = []
var ground: Array = []
## Battlefield commands (sw-l1su.87): {"picked": Vector2 m, "targets":
## [Vector2 m] (an aim's valid targets), "aim": kind}; {} none.
var command: Dictionary = {}
## The ground under each creature (sw-l1su.92): [{pos (m), text}], shown
## beside it while planning.
var grounds: Array = []
const BUFF_COLOR := Color("6ee59a")
const DEBUFF_COLOR := Color("e86ad8")
const PICK_COLOR := Color("f2c14e")


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true


## Shows these readings (see `items`); [] clears the layer.
func show_items(list: Array) -> void:
	items = list
	queue_redraw()


## Shows the coming turn's forecast ({} clears it).
func show_forecast(fc: Dictionary) -> void:
	forecast = fc
	queue_redraw()


func show_arcs(list: Array, marks: Array) -> void:
	arcs = list
	landings = marks
	queue_redraw()


## Shows what lasts (see `ongoing`, `ground`); fields pulse, so the layer
## redraws every frame while any is shown.
func show_ongoing(effects: Array, cells: Array) -> void:
	ongoing = effects
	ground = cells
	set_process(not effects.is_empty() or not command.is_empty())
	queue_redraw()


func show_grounds(list: Array) -> void:
	grounds = list
	queue_redraw()


func show_command(cmd: Dictionary) -> void:
	command = cmd
	set_process(not ongoing.is_empty() or not cmd.is_empty())
	queue_redraw()


func _process(_delta: float) -> void:
	queue_redraw()


func set_show_judgement(on: bool) -> void:
	show_judgement = on
	queue_redraw()


func _draw() -> void:
	if view == null:
		return
	var scale := view.to_view(Vector2(1, 0)).x - view.to_view(Vector2.ZERO).x
	if scale <= 0.0:
		return
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 1000.0 * TAU * 0.6)
	_draw_ground(scale)
	_draw_ongoing(scale, pulse)
	_draw_command(scale, pulse)
	_draw_arcs(scale)
	_draw_forecast(scale)
	_draw_grounds(scale)
	if items.is_empty():
		return
	if show_judgement:
		for it: Dictionary in items:
			if it.has("target_pos"):
				_draw_bands(it, scale)
	var font := get_theme_default_font()
	for it: Dictionary in items:
		if not it["mine"] and not show_judgement:
			continue
		_draw_tag(it, font, scale < COMPACT_PX_PER_M)


## Ghosts of the coming turn: each creature's path (dashed) and where it
## ends (a ring; a cross if it faints; its HP change), attack arrows with
## their hits, where lobs land, and abilities: a ring for a point burst, a
## link for a targeted one, a double ring on itself.
func _draw_forecast(scale: float) -> void:
	if forecast.is_empty():
		return
	var font := get_theme_default_font()
	for l: Dictionary in forecast.get("lobs", []):
		var at := view.to_view(l["at"])
		draw_arc(at, maxf(float(l["radius"]) * scale, 3.0), 0.0, TAU, 24, Color(_side(l["mine"]), 0.45), 1.0)
	for p: Dictionary in forecast.get("paths", []):
		var pts: PackedVector2Array = p["pts"]
		if pts.size() < 2:
			continue
		var col := Color(_side(p["mine"]), 0.85 if p["mine"] else 0.55)
		for j in range(1, pts.size()):
			draw_dashed_line(view.to_view(pts[j - 1]), view.to_view(pts[j]), col, 1.5, 4.0)
		var end := view.to_view(pts[pts.size() - 1])
		draw_arc(end, 6.0, 0.0, TAU, 20, col, 1.5)
		if p["fainted"]:
			draw_line(end + Vector2(-5, -5), end + Vector2(5, 5), Color("e5534b"), 2.0)
			draw_line(end + Vector2(-5, 5), end + Vector2(5, -5), Color("e5534b"), 2.0)
		if int(p["dhp"]) != 0:
			var t := "%+d" % int(p["dhp"])
			draw_string_outline(font, end + Vector2(8, -6), t, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, 3, Color(0, 0, 0, 0.8))
			draw_string(font, end + Vector2(8, -6), t, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE,
				Color("e5534b") if int(p["dhp"]) < 0 else Color("74d18a"))
	for a: Dictionary in forecast.get("attacks", []):
		var from := view.to_view(a["from"])
		var to := view.to_view(a["to"])
		var col := Color(_side(a["mine"]), 0.8 if a["mine"] else 0.5)
		draw_line(from, to, col, 1.5)
		var dir := (to - from).normalized()
		if dir != Vector2.ZERO:
			draw_line(to, to - dir * 8.0 + dir.orthogonal() * 4.0, col, 1.5)
			draw_line(to, to - dir * 8.0 - dir.orthogonal() * 4.0, col, 1.5)
		var mid := (from + to) * 0.5
		draw_string_outline(font, mid + Vector2(4, -4), String(a["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, 3, Color(0, 0, 0, 0.8))
		draw_string(font, mid + Vector2(4, -4), String(a["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, col.lightened(0.3))
	for u: Dictionary in forecast.get("abilities", []):
		var col := Color("74d18a") if u["ally"] else Color("fa8c4c")
		col.a = 0.9 if u["mine"] else 0.55
		var at := view.to_view(u["at"])
		match String(u["kind"]):
			"point":
				var rad := maxf(float(u["radius"]) * scale, 6.0)
				draw_circle(at, rad, Color(col, 0.12))
				draw_arc(at, rad, 0.0, TAU, 40, col, 2.0)
			"target":
				var to := view.to_view(u["to"])
				draw_dashed_line(at, to, col, 2.0, 3.0)
				draw_arc(to, 9.0, 0.0, TAU, 24, col, 2.0)
				at = (at + to) * 0.5
			_:
				draw_arc(at, 9.0, 0.0, TAU, 24, col, 2.0)
				draw_arc(at, 12.0, 0.0, TAU, 24, Color(col, col.a * 0.6), 1.0)
		draw_string_outline(font, at + Vector2(6, 14), String(u["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, 3, Color(0, 0, 0, 0.8))
		draw_string(font, at + Vector2(6, 14), String(u["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, col)


## Each deploy arc: a half-disc from the middle of the side's edge, cut to
## the field; yours brighter, and brighter still while you place. Chosen
## landing points get a small pin.
func _draw_arcs(scale: float) -> void:
	var font := get_theme_default_font()
	for a: Dictionary in arcs:
		var c: Vector2 = a["centre"]
		var field: Vector2 = a["field"]
		var rad := float(a["radius"])
		var dir := 1.0 if c.x < field.x * 0.5 else -1.0
		var pts := PackedVector2Array()
		for i in 33:
			var t := -PI * 0.5 + PI * float(i) / 32.0
			var m := c + Vector2(dir * rad * cos(t), rad * sin(t))
			pts.append(view.to_view(Vector2(clampf(m.x, 0.0, field.x), clampf(m.y, 0.0, field.y))))
		var col := _side(a["mine"])
		var fill := Color(col, (0.16 if a["active"] else 0.08) if a["mine"] else 0.04)
		var at := view.to_view(c)
		for i in range(1, pts.size()):
			# A fan from the edge midpoint: the cut half-disc is convex.
			if absf((pts[i - 1] - at).cross(pts[i] - at)) > 0.5:
				draw_colored_polygon(PackedVector2Array([at, pts[i - 1], pts[i]]), fill)
		draw_polyline(pts, Color(col, (0.9 if a["active"] else 0.6) if a["mine"] else 0.3), 2.0 if a["active"] else 1.0)
		var text := String(a.get("text", ""))
		if not text.is_empty():
			var p := view.to_view(c + Vector2(dir * minf(rad * 0.5, field.x * 0.5), 0.0)) + Vector2(-60, -8)
			draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, 3, Color(0, 0, 0, 0.8))
			draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, col.lightened(0.3))
	for l: Dictionary in landings:
		var at := view.to_view(l["at"])
		var col := _side(true)
		draw_line(at, at + Vector2(0, -14), col, 2.0)
		draw_circle(at + Vector2(0, -14), 4.0, col)
		draw_arc(at, maxf(scale, 4.0), 0.0, TAU, 20, col, 1.5)
		draw_string_outline(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, 3, Color(0, 0, 0, 0.8))
		draw_string(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1, col.lightened(0.3))


## Runtime terrain (walls, boulders, rime, brambles): each cell filled and
## outlined in its feature's colour, the group named with its time left.
func _draw_ground(scale: float) -> void:
	var font := get_theme_default_font()
	for g: Dictionary in ground:
		var col: Color = g["color"]
		var first := Vector2.INF
		for r: Rect2 in g["rects"]:
			var a := view.to_view(r.position)
			var b := view.to_view(r.end)
			var box := Rect2(a, b - a)
			draw_rect(box, Color(col, 0.42))
			draw_rect(box, Color(col.lightened(0.35), 0.9), false, 1.0)
			if a.y < first.y or (is_equal_approx(a.y, first.y) and a.x < first.x):
				first = a
		if first != Vector2.INF and scale >= COMPACT_PX_PER_M:
			_label(font, first + Vector2(0, -3), _timed(String(g["name"]), float(g["left_s"])), col.lightened(0.45), TAG_SIZE - 1)


## Fields as a pulsing disc and dashed ring at their reach around the
## holder (labelled with the time left); buffs and debuffs as rings round
## the creature, each an arc as long as the share of its time left (a
## buff's ring green with ▲, a debuff's magenta with ▼), named underneath.
func _draw_ongoing(scale: float, pulse: float) -> void:
	var font := get_theme_default_font()
	var rings := {}
	var names := {}
	for e: Dictionary in ongoing:
		var at := view.to_view(e["at"])
		var kind := String(e["kind"])
		var key := "%d,%d" % [roundi(at.x), roundi(at.y)]
		if kind == "field":
			var col: Color = e["color"]
			var rad := float(e["radius"]) * scale
			if rad > 2.0:
				draw_circle(at, rad, Color(col, 0.05 + 0.05 * pulse))
				_dashed_ring(at, rad, Color(col, 0.75), 2.0)
				draw_arc(at, rad * (0.15 + 0.85 * fmod(float(Time.get_ticks_msec()) / 2000.0, 1.0)), 0.0, TAU, 40, Color(col, 0.25), 1.5)
				_label(font, at + Vector2(-30, -rad - 4.0), _timed(String(e["name"]), float(e["left_s"])), col.lightened(0.4), TAG_SIZE)
			else:
				draw_arc(at, 20.0, 0.0, TAU, 32, Color(col, 0.6 + 0.3 * pulse), 2.5)
			continue
		var n := int(rings.get(key, 0))
		rings[key] = n + 1
		var buff := kind == "buff"
		var col := BUFF_COLOR if buff else DEBUFF_COLOR
		var r := 13.0 + 4.0 * n
		var share := float(e["share"])
		draw_arc(at, r, -PI / 2.0, -PI / 2.0 + TAU * maxf(share, 0.04), 32, Color(col, 0.55 + 0.35 * pulse), 2.0)
		if share < 1.0:
			draw_arc(at, r, -PI / 2.0 + TAU * share, PI * 1.5, 24, Color(col, 0.18), 1.0)
		var line: PackedStringArray = names.get(key, PackedStringArray())
		line.append("%s%s" % ["▲" if buff else "▼", _timed(String(e["name"]), float(e["left_s"]))])
		names[key] = line
	if scale < COMPACT_PX_PER_M:
		return
	for key: String in names:
		var xy := key.split(",")
		var at := Vector2(float(xy[0]), float(xy[1]))
		var lines: PackedStringArray = names[key]
		for i in lines.size():
			var t := lines[i]
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE - 1).x
			_label(font, at + Vector2(-w * 0.5, 34.0 + 12.0 * i), t, BUFF_COLOR if t.begins_with("▲") else DEBUFF_COLOR, TAG_SIZE - 1)


## The selected creature's ring and, while an order waits for its target,
## a ring on each valid one.
func _draw_command(_scale: float, pulse: float) -> void:
	if command.is_empty():
		return
	var at := view.to_view(command["picked"])
	draw_arc(at, 17.0 + 2.0 * pulse, 0.0, TAU, 36, Color(PICK_COLOR, 0.95), 2.5)
	draw_arc(at, 22.0 + 2.0 * pulse, 0.0, TAU, 36, Color(PICK_COLOR, 0.4), 1.5)
	for t: Vector2 in command.get("targets", []):
		var p := view.to_view(t)
		_dashed_ring(p, 18.0 + 3.0 * pulse, Color(PICK_COLOR, 0.9), 2.0)
		draw_line(p + Vector2(-5, 0), p + Vector2(5, 0), PICK_COLOR, 1.5)
		draw_line(p + Vector2(0, -5), p + Vector2(0, 5), PICK_COLOR, 1.5)


func _dashed_ring(at: Vector2, r: float, col: Color, w: float) -> void:
	var n := clampi(int(r / 4.0), 12, 64)
	for i in n:
		if i % 2 == 0:
			draw_arc(at, r, TAU * i / n, TAU * (i + 1) / n, 4, col, w)


## The ground tag to the right of each creature: "Mud · L2".
func _draw_grounds(scale: float) -> void:
	if grounds.is_empty() or scale < COMPACT_PX_PER_M:
		return
	var font := get_theme_default_font()
	for g: Dictionary in grounds:
		var at := view.to_view(g["pos"]) + Vector2(maxf(12.0, scale * 0.9), 4.0)
		_label(font, at, String(g["text"]), Color(0.86, 0.88, 0.8, 0.95), 10)


func _label(font: Font, at: Vector2, text: String, col: Color, fs: int) -> void:
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.85))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## "Name · 6 s" (or "Name" when it lasts the battle).
static func _timed(name: String, left_s: float) -> String:
	return name if left_s < 0.0 else "%s · %d s" % [name, ceili(left_s)]


## Own side blue, the opponent's orange (ghosts and arrows).
static func _side(mine: bool) -> Color:
	return Color("6fb6ff") if mine else Color("ff9a5c")


func _draw_bands(it: Dictionary, scale: float) -> void:
	var me := view.to_view(it["pos"])
	var tp := view.to_view(it["target_pos"])
	var col: Color = OBEY_COLORS.get(it["obey"], Color.WHITE)
	var alpha := 1.0 if it["mine"] else 0.55
	draw_dashed_line(me, tp, Color(col, 0.6 * alpha), 1.5, 6.0)
	var opt: Array = it.get("optimal", [])
	if opt.size() == 2:
		var mid := (float(opt[0]) + float(opt[1])) * 0.5 * scale
		var w := maxf((float(opt[1]) - float(opt[0])) * scale, 2.0)
		draw_arc(tp, mid, 0.0, TAU, 72, Color(OPTIMAL_COLOR, OPTIMAL_COLOR.a * alpha), w)
	var jd: Array = it.get("judged", [])
	if jd.size() == 2:
		for r: float in [float(jd[0]), float(jd[1])]:
			draw_arc(tp, r * scale, 0.0, TAU, 72, Color(JUDGED_COLOR, 0.8 * alpha), 1.5)
	# Where it believes the target is: along the line, at the distance it reads.
	var dist := float(it.get("dist", 0.0))
	var seen := float(it.get("seen", dist))
	if dist > 0.0 and absf(seen - dist) >= 0.5:
		var p := me + (tp - me) * (seen / dist)
		var k := 5.0
		draw_line(p + Vector2(-k, -k), p + Vector2(k, k), Color(JUDGED_COLOR, alpha), 2.0)
		draw_line(p + Vector2(-k, k), p + Vector2(k, -k), Color(JUDGED_COLOR, alpha), 2.0)


func _draw_tag(it: Dictionary, font: Font, compact: bool) -> void:
	var text := String(it.get("short" if compact else "text", ""))
	if text.is_empty():
		return
	var col: Color = OBEY_COLORS.get(it["obey"], Color.WHITE)
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE)
	# Below the creature: its name and HP bar sit above it.
	var at := view.to_view(it["pos"]) + Vector2(-size.x * 0.5, 22.0 + size.y)
	# Keep the tag inside the layer.
	at.x = clampf(at.x, 2.0, maxf(size.x, self.size.x - size.x - 2.0))
	at.y = clampf(at.y, size.y + 2.0, maxf(size.y, self.size.y - 2.0))
	var box := Rect2(at + Vector2(-3, -size.y + 1), size + Vector2(6, 4))
	draw_rect(box, Color(0.05, 0.06, 0.08, 0.78))
	draw_rect(box, Color(col, 0.9 if it["mine"] else 0.5), false, 1.0)
	draw_string(font, at + Vector2(0, -1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE, col)
