class_name OverlayLayer
extends RefCounted
## What a ContextView draws over a battle (sw-4upn.15): the forecast, orders,
## telegraphs, deploy areas, zones, labels, the legend and the playback
## (shots, fx, fire cues).
##
## Presentation only, like JudgementLayer: it reads the state its ContextView
## owns and draws onto that view's canvas, at the point in the draw order
## ContextView._draw picks (layers interleave, so they share one canvas item).

## The view it draws for (its state, camera and canvas).
var view: ContextView


func _init(v: ContextView) -> void:
	view = v


## Enemy attack telegraphs (sw-7o7): a solid arrow from the attacker to the
## target squad and a boxed label with the predicted damage (Telegraph.label,
## the same formatting as the playback floats). The marker is arrow + box +
## text, so colour is never the only cue (sw-ijp.5); no pulse is paused.
func draw_telegraphs(font: Font, pos: Dictionary) -> void:
	if view.compact:
		return
	var slot := {}
	for t: Dictionary in view._overlay.get("telegraphs", []):
		var a: int = t["attacker"]
		var b: int = t["target"]
		if not pos.has(a) or not pos.has(b):
			continue
		var dir: Vector2 = (pos[b] - pos[a])
		dir = dir.normalized() if dir.length() > 1.0 else Vector2.RIGHT
		var tip: Vector2 = pos[b] - dir * 14.0
		view.draw_line(pos[a] + dir * 14.0, tip, Telegraph.COLOR, 2.0)
		view.draw_colored_polygon(PackedVector2Array([tip + dir * 7.0, tip + dir.orthogonal() * 4.5, tip - dir.orthogonal() * 4.5]), Telegraph.COLOR)
		var n: int = slot.get(b, 0)
		slot[b] = n + 1
		var text := Telegraph.label(t)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var at: Vector2 = pos[b] + Vector2(14, 8 + 16 * n)
		view.draw_rect(Rect2(at + Vector2(-3, -12), Vector2(w + 6, 16)), Color(0.08, 0.05, 0.05, 0.85))
		view.draw_rect(Rect2(at + Vector2(-3, -12), Vector2(w + 6, 16)), Telegraph.COLOR, false, 1.0)
		view._say(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## With one own squad selected (sw-kys.7), what it can do about each visible
## enemy: a red crosshair ring where it has a shot, a grey dashed ring where
## the enemy is in range but no unit has a line of fire, and an eye mark on
## enemies it sees only through allies' spotting ("spotted").
func draw_fire_cues(font: Font, pos: Dictionary, selected: Array) -> void:
	if view.compact or selected.size() != 1 or not view._play.is_empty():
		return
	var me: Dictionary = {}
	for d: Dictionary in view._shown:
		if d["id"] == selected[0] and d.has("fire"):
			me = d
	if me.is_empty():
		return
	var fire: Dictionary = me["fire"]
	var sees: Array = me.get("sees", [])
	for d: Dictionary in view._shown:
		var id: int = d["id"]
		if d["player"] == me["player"] or not pos.has(id):
			continue
		var c: Vector2 = pos[id]
		var r := 16.0
		var ring := Rect2(c - Vector2(r, r), Vector2(2.0 * r, 2.0 * r))
		match String(fire.get(id, "")):
			"shot":
				view.draw_arc(c, r, 0, TAU, 28, ContextView.BATTLE, 2.0)
				for a in 4:
					var v := Vector2.from_angle(a * TAU / 4.0)
					view.draw_line(c + v * (r - 4.0), c + v * (r + 5.0), ContextView.BATTLE, 2.0)
				view._say(font, c + Vector2(r + 4, r + 10), "in range", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.BATTLE)
				view._marks.append({"kind": StatusMarks.IN_RANGE, "rect": ring, "own": false})
			"blocked":
				view.battle_layer.dashed_circle(c, r, Color(ContextView.TEXT, 0.6))
				view._say(font, c + Vector2(r + 4, r + 10), "no line of fire", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ContextView.TEXT, 0.7))
				view._marks.append({"kind": StatusMarks.NO_LOS, "rect": ring, "own": false})
		if not sees.has(id):
			var tw := font.get_string_size("spotted", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var eye := c + Vector2(-r - 12, 0)
			view.battle_layer.eye(eye, Color(ContextView.SELECT, 0.9))
			view._say(font, c + Vector2(-r - 22 - tw, 4), "spotted", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ContextView.SELECT, 0.85))
			view._marks.append({"kind": StatusMarks.SPOTTED, "rect": Rect2(eye - Vector2(9, 7), Vector2(18, 14)), "own": false})


## The played-back turn's effects (sw-aba): units just killed toppling and
## fading, projectiles in flight, and floating damage and "miss" text.
func draw_fx(area: Rect2, k: float, font: Font) -> void:
	var f := view._frame_f()
	var sz := ContextView._unit_px(k)
	if not view.compact:
		for d: Dictionary in view._fx.dying(f):
			var tid := String(d["tmpl"])
			var tex: Texture2D = view.art.texture(tid) if view.art != null and not tid.is_empty() else null
			var at := area.position + (d["pos"] as Vector2) * k
			var fade: float = d["fade"]
			if tex != null:
				view.draw_set_transform(at, (1.0 - fade) * 1.2, Vector2.ONE)
				view.draw_texture_rect(tex, Rect2(Vector2(-sz * 0.5, -sz * 0.85), Vector2(sz, sz)), false, Color(1, 0.7, 0.6, fade))
				view.draw_set_transform(Vector2.ZERO)
			else:
				view.draw_circle(at, 3.0, Color(ContextView.BATTLE, fade))
	_draw_areas(area, k, f)
	_draw_comings(area, k, f, font)
	var centres := {}
	for d: Dictionary in view._shown:
		centres[int(d["id"])] = d["c"]
	EventMarks.draw(view, font, area.position, k, view._fx.marks_at(f), func(sid: int) -> Variant: return centres.get(sid),
		_ability_names(view._play.get("rules")), view.compact)
	for p: Dictionary in view._fx.projectiles(f):
		var col: Color = TeamPalette.color(p["player"], ContextView.TEXT)
		# A shot into a unit already doomed by queued fire: tinted red, so the
		# overkill shows as it happens (sw-pd2l.11).
		if p["covered"]:
			col = col.lerp(ContextView.OVERKILL_TINT, 0.85)
		var head := area.position + (p["at"] as Vector2) * k
		var tail := area.position + (p["tail"] as Vector2) * k
		if not area.has_point(head):  # a miss leaving the field
			continue
		var a: float = p["alpha"]
		if p.get("kind", "") == "lob":
			# A lob: its shadow on the ground, the glob up its arc.
			var up := Vector2(0, -float(p["height"]) * k)
			view.draw_circle(head, 2.0 if view.compact else 3.0, Color(0, 0, 0, 0.35))
			view.draw_line(tail + up, head + up, Color(col.lightened(0.4), 0.6), 2.0 if view.compact else 3.0)
			view.draw_circle(head + up, 2.0 if view.compact else 4.5, Color(col.lightened(0.2), 0.9))
			view.draw_circle(head + up, 1.0 if view.compact else 2.2, Color(1.0, 0.95, 0.75, 1.0))
			continue
		view.draw_line(tail, head, Color(col.lightened(0.5), 0.55 * a), 1.0 if view.compact else 2.0)
		view.draw_circle(head, 1.5 if view.compact else 3.5, Color(col.lightened(0.3), 0.35 * a))
		view.draw_circle(head, 1.0 if view.compact else 2.0, Color(1.0, 0.97, 0.8, a))
	if view.compact:
		return
	for t: Dictionary in view._fx.floaters(f):
		var rise: float = t["rise"]
		var at := area.position + (t["at"] as Vector2) * k
		var miss: bool = t["miss"]
		var fs := 10 if miss else 13
		var stack := float(t["stack"])
		var text: String = t["text"]
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := Vector2(at.x - w * 0.5 + stack * 5.0, at.y - sz - 12.0 - rise * 14.0 - stack * 9.0)
		var a := 1.0 if rise < 0.6 else 1.0 - (rise - 0.6) / 0.4
		var col := Color(0.78, 0.8, 0.84, 0.8 * a) if miss else Color(1.0, 0.86, 0.35, a)
		view.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.8 * a))
		view._say(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## The areas effects touch (sw-l1su.67): where each lob will land (a ring
## that fills as it falls), area bursts and point abilities ringing out to
## their radius, strikes slashing across the unit hit, and targeted or self
## abilities as a link and a ring (green on its own side, red on a foe).
func _draw_areas(area: Rect2, k: float, f: float) -> void:
	for l: Dictionary in view._fx.landings(f):
		var at := area.position + (l["at"] as Vector2) * k
		var rad := float(l["radius"]) * k
		var col: Color = TeamPalette.color(l["player"], ContextView.TEXT)
		var p: float = l["progress"]
		view.draw_circle(at, rad, Color(col, 0.10))
		view.draw_circle(at, rad * p, Color(col, 0.18 + 0.22 * p))
		view.draw_arc(at, rad, 0.0, TAU, 32, Color(col.lightened(0.35), 0.65 + 0.35 * p), 2.0)
		view.draw_line(at + Vector2(-3, 0), at + Vector2(3, 0), Color(col.lightened(0.3), 0.8), 1.0)
		view.draw_line(at + Vector2(0, -3), at + Vector2(0, 3), Color(col.lightened(0.3), 0.8), 1.0)
	for b: Dictionary in view._fx.bursts(f):
		var at := area.position + (b["at"] as Vector2) * k
		var age: float = b["age"]
		var col := _effect_color(String(b["affects"]), int(b["player"]))
		var rad := float(b["radius"]) * k
		view.draw_circle(at, rad * (0.4 + 0.6 * age), Color(col, 0.35 * (1.0 - age)))
		view.draw_arc(at, rad, 0.0, TAU, 40, Color(col.lightened(0.3), 0.9 * (1.0 - age)), 2.0)
	for s: Dictionary in view._fx.strikes(f):
		var to := area.position + (s["to"] as Vector2) * k
		var from := area.position + (s["from"] as Vector2) * k
		var dir := (to - from).normalized() if to != from else Vector2.RIGHT
		var side := dir.orthogonal() * 6.0
		var a := 1.0 - float(s["age"])
		var col := Color(1.0, 0.95, 0.8, a) if s["hit"] else Color(0.7, 0.72, 0.76, 0.6 * a)
		for j in [-1, 0, 1]:
			var o: Vector2 = side * 0.5 * float(j) + dir * 2.0 * float(j)
			view.draw_line(to - side + o, to + side + o, col, 2.0)
	for u: Dictionary in view._fx.ability_marks(f):
		var from := area.position + (u["from"] as Vector2) * k
		var a := 1.0 - float(u["age"])
		var col := Color(0.45, 0.9, 0.55) if u["ally"] else Color(0.95, 0.4, 0.35)
		if u["to"] == null:
			view.draw_arc(from, 10.0 + 8.0 * float(u["age"]), 0.0, TAU, 32, Color(col, a), 2.0)
		else:
			var to := area.position + (u["to"] as Vector2) * k
			view.draw_line(from, to, Color(col, 0.6 * a), 2.0)
			view.draw_arc(to, 9.0, 0.0, TAU, 32, Color(col, a), 2.0)


## Landings and recalls (sw-l1su.38, BattleFx.comings): a landing rings out
## from where the squad comes down, a recall rings in to where it left,
## each with its word, so the shape and the text tell them apart.
func _draw_comings(area: Rect2, k: float, f: float, font: Font) -> void:
	for c: Dictionary in view._fx.comings(f):
		var at := area.position + (c["pos"] as Vector2) * k
		var age: float = c["age"]
		var col: Color = TeamPalette.color(c["player"], ContextView.TEXT)
		var lands := String(c["kind"]) == "lands"
		var r := (6.0 + 22.0 * age) if lands else (28.0 - 22.0 * age)
		view.draw_arc(at, r, 0.0, TAU, 32, Color(col.lightened(0.4), 1.0 - age), 2.5)
		view.draw_arc(at, r * 0.6, 0.0, TAU, 24, Color(col.lightened(0.2), 0.6 * (1.0 - age)), 1.5)
		if not view.compact:
			var text := "lands" if lands else "recalled"
			view.draw_string_outline(font, at + Vector2(-16, -r - 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8 * (1.0 - age)))
			view._say(font, at + Vector2(-16, -r - 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(col.lightened(0.5), 1.0 - age))


func _ability_names(rules: Variant) -> Dictionary:
	if not rules is BattleRules:
		return {}
	if rules != view._ab_names_of:
		view._ab_names_of = rules
		view._ab_names = {}
		for i in (rules as BattleRules).ab_ids.size():
			view._ab_names[(rules as BattleRules).ab_ids[i]] = (rules as BattleRules).ab_names[i]
	return view._ab_names


## Burst colour by whom it touches: foes red-orange, allies green, both the
## user's team colour.
func _effect_color(affects: String, player: int) -> Color:
	match affects:
		"enemies":
			return Color(0.98, 0.55, 0.3)
		"allies":
			return Color(0.45, 0.9, 0.55)
	return TeamPalette.color(player, ContextView.TEXT)


## Zones: who holds each and how far its control has built.
## Deployment areas while the battle deploys (overlay "deploy"): the
## player's own lit and outlined, every other side's hatched and labelled,
## so the difference is shape and text as well as colour (sw-ijp.5).
func draw_deploy_areas(font: Font, area: Rect2, k: float) -> void:
	var dep: Dictionary = view._overlay.get("deploy", {})
	if dep.is_empty():
		return
	var me := int(dep.get("player", 0))
	for a: Dictionary in dep.get("areas", []):
		if a.has("arc"):
			_draw_deploy_arc(font, area, k, a, int(a["player"]) == me)
			continue
		var rr: Rect2 = a["rect"]
		var r := Rect2(area.position + rr.position * k, rr.size * k)
		var p := int(a["player"])
		var col: Color = TeamPalette.color(p, ContextView.TEXT)
		if p == me:
			view.draw_rect(r, Color(col, 0.14))
			view.draw_rect(r, Color(col, 0.9), false, 2.0)
			if not view.compact:
				var mine := "Your arrival area" if a.get("arrival", false) else "Your deployment area"
				_queue_area_label(font, r, [[mine, 12]], col.lightened(0.4))
			continue
		_hatch(r, Color(col, 0.35), 10.0)
		view.draw_rect(r, Color(col, 0.6), false, 1.0)
		if not view.compact:
			_queue_area_label(font, r, [["Player %d deploys here" % p, 12], ["hidden until Reveal", 11]], col.lightened(0.4))


## A deploy arc (the arena's, sw-l1su.68, .96): a half-disc from the middle
## of the side's edge, cut to the field ("arc": {"centre", "radius" m}); its
## own side's brighter, brighter still while "active" (placing), with its
## "text". Chosen landing points (deploy "landings": [{"at" m, "text"}]) get
## a pin.
func _draw_deploy_arc(font: Font, area: Rect2, k: float, a: Dictionary, mine: bool) -> void:
	var arc: Dictionary = a["arc"]
	var c: Vector2 = arc["centre"]
	var field := Vector2(float(view._obs.get("width", 0)), float(view._obs.get("height", 0)))
	var rad := float(arc["radius"])
	var dir := 1.0 if c.x < field.x * 0.5 else -1.0
	var active: bool = a.get("active", false)
	var pts := PackedVector2Array()
	for i in 33:
		var t := -PI * 0.5 + PI * float(i) / 32.0
		var m := c + Vector2(dir * rad * cos(t), rad * sin(t))
		pts.append(area.position + Vector2(clampf(m.x, 0.0, field.x), clampf(m.y, 0.0, field.y)) * k)
	var col := ForecastMarks.side(mine)
	var fill := Color(col, (0.16 if active else 0.08) if mine else 0.04)
	var at := area.position + c * k
	for i in range(1, pts.size()):
		# A fan from the edge midpoint: the cut half-disc is convex.
		if absf((pts[i - 1] - at).cross(pts[i] - at)) > 0.5:
			view.draw_colored_polygon(PackedVector2Array([at, pts[i - 1], pts[i]]), fill)
	if not mine:
		# Hatched as well as fainter, so the difference is not colour alone.
		view.draw_polyline(pts, Color(col, 0.3), 1.0)
	else:
		view.draw_polyline(pts, Color(col, 0.9 if active else 0.6), 2.0 if active else 1.0)
	var text := String(a.get("text", ""))
	if not text.is_empty() and not view.compact:
		var p := area.position + (c + Vector2(dir * minf(rad * 0.5, field.x * 0.5), 0.0)) * k + Vector2(-60, -8)
		view.draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
		view._say(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col.lightened(0.3))


func draw_landings(font: Font, area: Rect2, k: float) -> void:
	var dep: Dictionary = view._overlay.get("deploy", {})
	for l: Dictionary in dep.get("landings", []):
		var at := area.position + (l["at"] as Vector2) * k
		var col := ForecastMarks.side(true)
		view.draw_line(at, at + Vector2(0, -14), col, 2.0)
		view.draw_circle(at + Vector2(0, -14), 4.0, col)
		view.draw_arc(at, maxf(k, 4.0), 0.0, TAU, 20, col, 1.5)
		if not view.compact:
			view.draw_string_outline(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
			view._say(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col.lightened(0.3))


## Lays out the queued labels (LabelLayout: none overlaps another) and draws
## them: shown ones as text, collapsed squad plates as a side-number disc,
## and nothing for those that yield. Squad labels are recorded in `drawn`.
func draw_labels(font: Font) -> void:
	var feet: Array = []
	for d: Dictionary in view.drawn:
		if d["kind"] == "footprint":
			feet.append(d["rect"])
	var res := LabelLayout.resolve(view._label_queue, feet)
	for i in view._label_queue.size():
		var it: Dictionary = view._label_queue[i]
		var state: String = res[i]["state"]
		var r: Rect2 = res[i]["rect"]
		var squad := int(it.get("squad", -1))
		var fg: Color = it["fg"]
		view.floating_labels.append({"text": it["text"], "priority": it["priority"], "state": state, "rect": r, "squad": squad})
		if state == LabelLayout.HIDDEN:
			continue
		if squad >= 0:
			view.drawn.append({"kind": "label", "squad": squad, "player": it["player"], "fg": fg, "rect": r})
		if state == LabelLayout.GLYPH:
			var gc := r.get_center()
			var p := int(it["player"])
			view.draw_circle(gc, r.size.x * 0.5, TeamPalette.color(p, ContextView.TEXT))
			view.draw_arc(gc, r.size.x * 0.5, 0, TAU, 16, Color(ContextView.BG, 0.8), 1.0)
			view._say(font, gc + Vector2(-r.size.x * 0.5, 4), str(p), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, ContextView.BG)
			continue
		if it.has("lines"):
			for ln: Array in it["lines"]:
				view._say(font, r.position + Vector2(0, float(ln[2])), String(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(ln[1]), fg)
			continue
		var pad := float(it.get("pad", 0.0))
		var fs := int(it["fs"])
		view._say(font, r.position + Vector2(pad, font.get_ascent(fs)), String(it["text"]), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - pad, fs, fg)
		var badge: Texture2D = it.get("badge")
		if badge != null:
			view.draw_texture_rect(badge, Rect2(r.position + Vector2(0, (r.size.y - 16.0) * 0.5), Vector2(16, 16)), false)


## Queues an area's label (lines of [text, font size]) at the area's top
## left inside, else its bottom left inside, else just above or below it. An area
## label is last in priority and also keeps off squad footprints.
func _queue_area_label(font: Font, r: Rect2, lines: Array, col: Color) -> void:
	var w := 0.0
	var h := 0.0
	var drawn_lines: Array = []
	for ln: Array in lines:
		var fs: int = ln[1]
		w = maxf(w, font.get_string_size(String(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		drawn_lines.append([ln[0], fs, h + font.get_ascent(fs)])
		h += font.get_height(fs)
	var sz := Vector2(w, h)
	view._queue_label({"text": String(lines[0][0]), "lines": drawn_lines, "fg": col, "priority": LabelLayout.AREA, "avoid": true,
		"rects": [Rect2(r.position + Vector2(6, 4), sz), Rect2(Vector2(r.position.x + 6, r.end.y - 4 - h), sz),
			Rect2(r.position - Vector2(-6, h + 2), sz), Rect2(Vector2(r.position.x + 6, r.end.y + 2), sz)]})


## Diagonal hatching inside a view rect.
func _hatch(r: Rect2, col: Color, step: float) -> void:
	var w := r.size.x
	var h := r.size.y
	var t := -h
	while t < w:
		var s0 := maxf(0.0, -t)
		var s1 := minf(h, w - t)
		if s1 > s0:
			view.draw_line(r.position + Vector2(t + s0, s0), r.position + Vector2(t + s1, s1), col, 1.0)
		t += step


## Deployment marks over the squads: a facing handle on each selected own
## squad, and while dragging, the ghosts where the squads would land (snapped
## to a cell they can enter; a cross marks a refused drop point) or the
## facing they would turn to.
func draw_deploy(font: Font, area: Rect2, k: float, pos: Dictionary, radii: Dictionary, selected: Array) -> void:
	view._handles = {}
	var dep: Dictionary = view._overlay.get("deploy", {})
	if dep.is_empty() or view.compact:
		return
	var own: Array = dep.get("own", [])
	for d: Dictionary in view._shown:
		var id: int = d["id"]
		if not selected.has(id) or not own.has(id) or not pos.has(id):
			continue
		var ang := float(d.get("facing", 0)) / ContextView.TURN * TAU
		var dir := Vector2(cos(ang), sin(ang))
		var knob: Vector2 = pos[id] + dir * (float(radii.get(id, 8.0)) + 14.0)
		view._handles[id] = knob
		view.draw_line(pos[id], knob, ContextView.SELECT, 1.5)
		view.draw_circle(knob, 5.0, ContextView.SELECT)
		view.draw_arc(knob, 5.0, 0, TAU, 12, ContextView.BG, 1.0)
	if view._box.size != Vector2.ZERO or view._drag_kind.is_empty() or view._drag_at == Vector2.ZERO:
		return
	var snap: Callable = dep.get("snap", Callable())
	var cursor := view.to_battle(view._drag_at)
	if view._drag_kind == "face":
		for id: int in view._drag_ids:
			if not pos.has(id):
				continue
			var a := (cursor - view.to_battle(pos[id])).angle()
			var step := TAU / 8.0
			var snapped := roundf(a / step) * step
			var tip: Vector2 = pos[id] + Vector2(cos(snapped), sin(snapped)) * (float(radii.get(id, 8.0)) + 22.0)
			view.draw_line(pos[id], tip, ContextView.GHOST, 2.0)
			view.draw_circle(tip, 4.0, ContextView.GHOST)
		return
	var delta := cursor - view.to_battle(view._press_at)
	for d: Dictionary in view._shown:
		var id: int = d["id"]
		if not view._drag_ids.has(id):
			continue
		var want: Vector2 = (d["c"] as Vector2) + delta
		var land: Vector2 = snap.call(id, want) if snap.is_valid() else want
		var g := area.position + land * k
		var rad := float(radii.get(id, 8.0))
		view.draw_arc(g, rad, 0, TAU, 24, ContextView.GHOST, 2.0)
		view.draw_circle(g, 2.5, ContextView.GHOST)
		if land.distance_to(want) > 0.5:
			var at := area.position + want * k
			view.draw_dashed_line(at, g, ContextView.GHOST, 1.0, 3.0)
			view.draw_line(at + Vector2(-5, -5), at + Vector2(5, 5), ContextView.BATTLE, 2.0)
			view.draw_line(at + Vector2(-5, 5), at + Vector2(5, -5), ContextView.BATTLE, 2.0)
			if id == view._drag_anchor:
				view._say(font, at + Vector2(8, -6), "can't deploy here", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.BATTLE)


func draw_zones(font: Font, area: Rect2, k: float) -> void:
	for z: Dictionary in view._obs.get("zones", []):
		var c := area.position + Vector2(z["x"], z["y"]) / ContextView.ONE * k
		var rad := float(z["radius"]) / ContextView.ONE * k
		var owner := int(z["owner"])
		var col: Color = TeamPalette.color(owner, ContextView.TEXT) if owner != 0 else TeamPalette.color(TeamPalette.NEUTRAL_ID)
		var held := owner != 0 and int(z["amount"]) >= int(z["threshold"])
		view.draw_circle(c, rad, Color(col, 0.2 if held else 0.07))
		view.draw_arc(c, rad, 0, TAU, 48, Color(col, 0.8), 1.5 if held else 1.0)
		if not view.compact:
			var who := "unheld" if owner == 0 else ("player %d" % owner) + ("" if held else " taking")
			var text := "zone %s · %s" % [z["id"], who]
			var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var x := c.x - sz.x * 0.5
			# Below the circle, else above it; an area label in priority.
			view._queue_label({"text": text, "fs": 12, "fg": Color(col.lightened(0.3), 0.9), "priority": LabelLayout.AREA, "avoid": true,
				"rects": [Rect2(Vector2(x, c.y + rad + 13 - font.get_ascent(12)), sz), Rect2(Vector2(x, c.y - rad - 4 - sz.y), sz)]})


## Shots fired in the last few ticks of the playback: a line from the
## firing squad to its target, fading.
func draw_shots(pos: Dictionary) -> void:
	var frames: Array = view._play["frames"]
	var f := view._frame_f()
	for sh: Array in view._play.get("shots", []):
		var age := f - float(sh[0])
		if age < 0.0 or age > 3.0 or not pos.has(sh[1]) or not pos.has(sh[2]):
			continue
		var col: Color = TeamPalette.color(frames[sh[0]][sh[1]]["player"], ContextView.TEXT)
		view.draw_line(pos[sh[1]], pos[sh[2]], Color(col.lightened(0.45), 0.8 * (1.0 - age / 3.0)), 1.0)


func draw_legend(font: Font, area: Rect2) -> void:
	# Centred on the visible field, so corner panels do not hide it
	# (sw-l1su.89); in as many rows as its width needs.
	var seen := area.intersection(Rect2(Vector2.ZERO, view.size))
	var rows: Array = [[]]
	var widths := PackedFloat32Array([0.0])
	for f in view._terrain_names:
		var label := String(view.terrain_labels.get(f, f))
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		if widths[-1] > 0.0 and widths[-1] + w + 22.0 > seen.size.x - 12.0:
			rows.append([])
			widths.append(0.0)
		rows[-1].append([f, label, w])
		widths[-1] += w + 22.0
	view._legend_items = []
	for i in rows.size():
		var x := maxf(seen.position.x + 6.0, seen.get_center().x - widths[i] * 0.5)
		var y := minf(area.end.y, view.size.y) - 8.0 - 16.0 * (rows.size() - 1 - i)
		for it: Array in rows[i]:
			var f: String = it[0]
			var w: float = it[2]
			view.draw_rect(Rect2(x, y - 9, 10, 10), GroundLook.color(f, view._terrain_color(f)).lightened(0.12))
			view._say(font, Vector2(x + 13, y), it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.TEXT)
			if view._terrain_rules != null:
				view._legend_items.append({"rect": Rect2(x - 2, y - 12, w + 17, 16), "feature": view._terrain_rules.feature_ids.find(f), "label": it[1]})
			x += 22.0 + w


## The map key: the terrain legend (when the terrain is textured) and the
## raised-ground note.
func draw_key(font: Font, area: Rect2, textured: bool) -> void:
	if view.compact:
		return
	if textured:
		draw_legend(font, area)
	var hr := view._height_rules()
	if hr != null and view.show_heights:
		view._say(font, area.position + Vector2(8, 30),
			"Raised ground: L1 to L%d, %d cm a level. A unit is lifted by its cell's level." % [hr.el_max, hr.el_level_cm],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.TEXT)


## The coming turn's forecast (sw-l1su.96, ForecastMarks): the war room's
## intent ghosts and the arena's forecast, one drawing path.
func draw_forecast(font: Font, area: Rect2, k: float, pos: Dictionary) -> void:
	ForecastMarks.draw(view, font, area.position, k, view.forecast_marks(), pos, view.compact)


## The drafted orders: attack lines, move targets (queued ones in the
## select colour) and the facing each squad takes once there.
func draw_drafts(font: Font, area: Rect2, k: float, pos: Dictionary) -> void:
	var drafts: Dictionary = view._overlay.get("drafts", {})
	var pending: bool = view._overlay.get("pending", false)
	var select := ContextView.SELECT
	for id: int in drafts:
		var o: Dictionary = drafts[id]
		if o.get("type") == "attack" and pos.has(id) and pos.has(o.get("target")):
			view.draw_line(pos[id], pos[o["target"]], ContextView.BATTLE, 1.5)
		elif o.has("x") and pos.has(id) and not view.compact:
			# Where the squad was ordered to (the ghost shows how far it gets
			# this turn); queued orders are drawn in the select colour.
			var to := area.position + Vector2(o["x"] / ContextView.ONE, o["y"] / ContextView.ONE) * k
			var col := select if pending else Color(select, 0.45)
			view.draw_dashed_line(pos[id], to, col, 1.0, 2.0)
			view.draw_line(to + Vector2(-4, -4), to + Vector2(4, 4), col, 1.5)
			view.draw_line(to + Vector2(-4, 4), to + Vector2(4, -4), col, 1.5)
			if pending:
				view._say(font, to + Vector2(6, -4), "queued", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, select)
		if o.has("facing") and pos.has(id) and not view.compact:
			# The way the squad faces once it stands there.
			var at: Vector2 = area.position + Vector2(o["x"] / ContextView.ONE, o["y"] / ContextView.ONE) * k if o.has("x") else pos[id]
			var dir := Vector2.from_angle(float(o["facing"]) / Fixed.ANGLE_FULL * TAU)
			var tip := at + dir * 16.0
			view.draw_line(at, tip, select, 2.0)
			view.draw_line(tip, tip - dir.rotated(0.5) * 6.0, select, 2.0)
			view.draw_line(tip, tip - dir.rotated(-0.5) * 6.0, select, 2.0)


## What a selected reactable squad would react to: a line to each
## triggering enemy and a ring around it.
func draw_triggers(font: Font, pos: Dictionary, selected: Array) -> void:
	var triggers: Dictionary = view._overlay.get("triggers", {})
	for id: Variant in selected:
		if view.compact or not pos.has(id):
			continue
		for t: int in triggers.get(id, []):
			if pos.has(t):
				view.draw_dashed_line(pos[id], pos[t], ContextView.SELECT, 1.5, 6.0)
				view.draw_arc(pos[t], 12.0, 0, TAU, 24, ContextView.SELECT, 2.0)
				view._say(font, pos[t] + Vector2(13, -10), "trigger", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.SELECT)


## The forecast contacts, labelled at the end of each ghost path.
func draw_contacts(font: Font, area: Rect2, k: float, pos: Dictionary) -> void:
	var ghosts: Dictionary = view._overlay.get("ghosts", {})
	for ct: Dictionary in view._overlay.get("contacts", []):
		var id: int = ct["squad"]
		if ghosts.has(id) and pos.has(id) and not view.compact:
			var pts: PackedInt64Array = ghosts[id]
			var g := area.position + Vector2(pts[pts.size() - 2] / ContextView.ONE, pts[pts.size() - 1] / ContextView.ONE) * k
			view._say(font, g + Vector2(6, 4), Telegraph.contact_label(ct, str(GameSettings.value("forecast_detail")) == "numbers"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ContextView.BATTLE)


## The box being dragged to select squads.
func draw_box() -> void:
	if view._box.size != Vector2.ZERO:
		view.draw_rect(view._box.abs(), Color(ContextView.SELECT, 0.15))
		view.draw_rect(view._box.abs(), ContextView.SELECT, false, 1.0)


## The caveat sits on the forecast itself, not in a tooltip (sw-abk).
func draw_caveat(font: Font, area: Rect2) -> void:
	if not view._overlay.get("contacts", []).is_empty() and not view.compact:
		view._say(font, area.position + Vector2(8, 16), Telegraph.CAVEAT, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.TEXT)


## The view's title: top left when compact, else top right.
func draw_title(font: Font) -> void:
	var title := view.title
	if title.is_empty():
		return
	var fs := 12 if view.compact else 15
	var pad := 6.0 if view.compact else 16.0
	var w_text := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := pad if view.compact else view.size.x - pad - w_text
	view._say(font, Vector2(x, pad + fs), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ContextView.TEXT)
