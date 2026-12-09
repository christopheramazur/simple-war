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


func set_show_judgement(on: bool) -> void:
	show_judgement = on
	queue_redraw()


func _draw() -> void:
	if view == null:
		return
	var scale := view.to_view(Vector2(1, 0)).x - view.to_view(Vector2.ZERO).x
	if scale <= 0.0:
		return
	_draw_arcs(scale)
	_draw_forecast(scale)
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
