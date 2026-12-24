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
## Presentation only: BattleScreen owns it over its view (sw-3kdx) and hands
## it the seat's overlay items (ArenaSeat.overlay_items: ArenaOverlays
## "intents" and "grounds"); it never touches the match. The forecast ghosts, deploy arcs
## and what lasts are drawn by the battle view itself, as in every battle
## (ContextView: ForecastMarks, OngoingMarks; sw-l1su.94, .96).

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
## Battlefield commands (sw-l1su.87): {"picked": Vector2 m, "targets":
## [Vector2 m] (an aim's valid targets), "aim": kind}; {} none.
var command: Dictionary = {}
## The ground under each creature (sw-l1su.92): [{pos (m), text}], shown
## beside it while planning.
var grounds: Array = []
const PICK_COLOR := Color("f2c14e")


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true


## Shows these readings (see `items`); [] clears the layer.
func show_items(list: Array) -> void:
	items = list
	queue_redraw()


func show_grounds(list: Array) -> void:
	grounds = list
	queue_redraw()


func show_command(cmd: Dictionary) -> void:
	command = cmd
	set_process(not cmd.is_empty())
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
	_draw_command(scale, pulse)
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


## The selected creature's ring and, while an order waits for its target,
## a ring on each valid one.
func _draw_command(scale: float, pulse: float) -> void:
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
	if command.has("range"):
		_draw_targeting(scale)


## Targeting before committing (sw-l1su.37): the ability's reach round the
## creature (dashed), and at the pointer, pulled back into reach, its area
## (a disc, or a wall's line across the bearing) with each creature it
## would catch marked and counted.
func _draw_targeting(scale: float) -> void:
	var me: Vector2 = command["picked"]
	var reach := float(command["range"])
	var at := view.to_view(me)
	if reach > 0.0:
		_dashed_ring(at, reach * scale, Color(PICK_COLOR, 0.55), 1.5)
	var aim := aim_point()
	var p := view.to_view(aim)
	var font := get_theme_default_font()
	var radius := float(command.get("radius", 0.0))
	var line := float(command.get("line_m", 0.0))
	if line > 0.0:
		var dir := (aim - me).normalized() if aim != me else Vector2.RIGHT
		var half := dir.orthogonal() * line * 0.5
		draw_line(view.to_view(aim - half), view.to_view(aim + half), Color(PICK_COLOR, 0.9), maxf(scale, 3.0))
		_label(font, p + Vector2(8, -8), "wall %d m" % roundi(line), PICK_COLOR, 11)
		return
	if radius <= 0.0:
		return
	draw_circle(p, radius * scale, Color(PICK_COLOR, 0.12))
	draw_arc(p, radius * scale, 0.0, TAU, 48, Color(PICK_COLOR, 0.9), 2.0)
	var caught := caught_at(aim)
	for u: Dictionary in caught:
		var q := view.to_view(u["at"])
		draw_circle(q, 4.0, PICK_COLOR)
		draw_arc(q, 10.0, 0.0, TAU, 20, PICK_COLOR, 2.0)
	_label(font, p + Vector2(radius * scale + 4.0, 4.0), "%d caught" % caught.size(), PICK_COLOR, 11)


## Where the aim lands now: the pointer on the field, pulled back into the
## ability's reach (as the match pulls an aim back).
func aim_point() -> Vector2:
	var me: Vector2 = command.get("picked", Vector2.ZERO)
	var m := view.to_battle(view.get_local_mouse_position())
	var reach := float(command.get("range", -1.0))
	if reach > 0.0 and m.distance_to(me) > reach:
		m = me + (m - me).normalized() * reach
	return m


## The creatures an area aimed at `aim` would catch: those inside its radius
## whom it touches ("foes", "allies" or "all").
func caught_at(aim: Vector2) -> Array:
	var out := []
	var radius := float(command.get("radius", 0.0))
	var affects := String(command.get("affects", "all"))
	for u: Dictionary in command.get("units", []):
		if (u["at"] as Vector2).distance_to(aim) > radius:
			continue
		if (affects == "foes" and u["mine"]) or (affects == "allies" and not u["mine"]):
			continue
		out.append(u)
	return out


func _dashed_ring(at: Vector2, r: float, col: Color, w: float) -> void:
	OngoingMarks.dashed_ring(self, at, r, col, w)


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
