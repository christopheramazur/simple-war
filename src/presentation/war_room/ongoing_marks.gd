class_name OngoingMarks
extends RefCounted
## What lasts on a battlefield, drawn by ContextView for every battle
## (sw-l1su.94; first drawn by the arena's own layer in sw-l1su.88):
## fields (a bundle whose lasting effects reach squads within a radius of
## their holder, such as a weather ring) as a pulsing disc and dashed ring at
## their reach, named with the seconds left; buffs (green, ▲) and debuffs
## (magenta, ▼) as rings round the squad, each an arc as long as the share
## of its time left, named underneath; runtime terrain (walls, boulders,
## rime, brambles) as filled and outlined cells with the time left.
## Shape and text carry the kind as well as colour (▲/▼, dashed rings).
##
## Read-only: it lays out BattleOngoing samples (from the observation or the
## playback frame) against the squads the view draws, so fog applies.

const BUFF_COLOR := Color("6ee59a")
const DEBUFF_COLOR := Color("e86ad8")
const TAG_SIZE := 10
## Below this many pixels a metre the names are dropped.
const COMPACT_PX_PER_M := 3.0


## The samples laid out: {"effects": [BattleOngoing.effects entry plus "at"
## (m, its holder's centre), "color", "player"], "ground": [{"rects" (Rect2
## m), "feature", "name", "color", "left_s", "hp"}]}. `squads` are the drawn
## squads ({"id", "player", "c" m}); an effect on a squad not drawn is left
## out. `colors` is squad ID -> a field colour for its holder (the arena's
## element colour); else a field's element, else by whom it touches.
static func layout(rules: BattleRules, effects: PackedInt64Array, ground: PackedInt64Array, squads: Array,
		colors: Dictionary, names: Dictionary, feature_colors: Callable) -> Dictionary:
	var out := {"effects": [], "ground": []}
	if rules == null:
		return out
	var at := {}
	var player := {}
	for d: Dictionary in squads:
		at[int(d["id"])] = d["c"]
		player[int(d["id"])] = int(d.get("player", 0))
	for e: Dictionary in BattleOngoing.effects(rules, effects):
		var sid: int = e["squad"]
		if not at.has(sid):
			continue
		var it := e.duplicate()
		it["at"] = at[sid]
		it["player"] = player[sid]
		it["color"] = field_color(String(e["affects"]), String(e["element"]), colors.get(sid))
		(out["effects"] as Array).append(it)
	for g: Dictionary in BattleOngoing.ground(rules, ground):
		var fid := String(g["feature"])
		var rects := []
		for cell: int in g["cells"]:
			rects.append(Rect2(Vector2(cell % rules.width, cell / rules.width), Vector2.ONE))
		(out["ground"] as Array).append({"rects": rects, "feature": fid, "left_s": g["left_s"], "hp": g["hp"],
			"name": String(names.get(fid, fid.capitalize())), "color": feature_colors.call(fid)})
	return out


## A field's colour: who it touches first (foes orange, allies green); one
## touching everyone takes the holder's colour (`holder`, Color or null),
## else its element's.
static func field_color(affects: String, element: String, holder: Variant) -> Color:
	match affects:
		"enemies":
			return Color("ff8a5c")
		"allies":
			return BUFF_COLOR
	if holder is Color:
		return holder
	return CreaturePortrait.element_color(element) if not element.is_empty() else Color("b8c4d6")


## Runtime terrain: each cell filled and outlined in its feature's colour,
## the group named with its time left.
static func draw_ground(ci: CanvasItem, font: Font, origin: Vector2, k: float, ground: Array, compact: bool) -> void:
	for g: Dictionary in ground:
		var col: Color = g["color"]
		var first := Vector2.INF
		for r: Rect2 in g["rects"]:
			var box := Rect2(origin + r.position * k, r.size * k)
			ci.draw_rect(box, Color(col, 0.42))
			ci.draw_rect(box, Color(col.lightened(0.35), 0.9), false, 1.0)
			if box.position.y < first.y or (is_equal_approx(box.position.y, first.y) and box.position.x < first.x):
				first = box.position
		if first != Vector2.INF and not compact and k >= COMPACT_PX_PER_M:
			_label(ci, font, first + Vector2(0, -3), timed(String(g["name"]), float(g["left_s"])), col.lightened(0.45), TAG_SIZE)


## Fields under the squads: a pulsing disc and a dashed ring at the reach,
## a sweep ring, and the name with its time left.
static func draw_fields(ci: CanvasItem, font: Font, origin: Vector2, k: float, effects: Array, pulse: float, sweep: float, compact: bool) -> void:
	for e: Dictionary in effects:
		if String(e["kind"]) != "field":
			continue
		var at := origin + (e["at"] as Vector2) * k
		var col: Color = e["color"]
		var rad := float(e["radius"]) * k
		if rad > 2.0:
			ci.draw_circle(at, rad, Color(col, 0.05 + 0.05 * pulse))
			dashed_ring(ci, at, rad, Color(col, 0.75), 1.0 if compact else 2.0)
			if not compact:
				ci.draw_arc(at, rad * (0.15 + 0.85 * sweep), 0.0, TAU, 40, Color(col, 0.25), 1.5)
				_label(ci, font, at + Vector2(-30, -rad - 4.0), timed(String(e["name"]), float(e["left_s"])), col.lightened(0.4), TAG_SIZE + 1)
		else:
			ci.draw_arc(at, 20.0, 0.0, TAU, 32, Color(col, 0.6 + 0.3 * pulse), 2.5)


## Buffs and debuffs over the squads: a ring each round the holder, an arc
## as long as the share of its time left, the names underneath.
static func draw_rings(ci: CanvasItem, font: Font, origin: Vector2, k: float, effects: Array, pulse: float, compact: bool) -> void:
	var rings := {}
	var names := {}
	var where := {}
	for e: Dictionary in effects:
		var kind := String(e["kind"])
		if kind == "field":
			continue
		var at := origin + (e["at"] as Vector2) * k
		var key := int(e["squad"])
		where[key] = at
		var n := int(rings.get(key, 0))
		rings[key] = n + 1
		var buff := kind == "buff"
		var col := BUFF_COLOR if buff else DEBUFF_COLOR
		var r := 13.0 + 4.0 * n
		var share := float(e["share"])
		ci.draw_arc(at, r, -PI / 2.0, -PI / 2.0 + TAU * maxf(share, 0.04), 32, Color(col, 0.55 + 0.35 * pulse), 2.0)
		if share < 1.0:
			ci.draw_arc(at, r, -PI / 2.0 + TAU * share, PI * 1.5, 24, Color(col, 0.18), 1.0)
		var line: PackedStringArray = names.get(key, PackedStringArray())
		line.append("%s%s" % ["▲" if buff else "▼", timed(String(e["name"]), float(e["left_s"]))])
		names[key] = line
	if compact or k < COMPACT_PX_PER_M:
		return
	for key: int in names:
		var at: Vector2 = where[key]
		var lines: PackedStringArray = names[key]
		for i in lines.size():
			var t := lines[i]
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x
			_label(ci, font, at + Vector2(-w * 0.5, 34.0 + 12.0 * i), t, BUFF_COLOR if t.begins_with("▲") else DEBUFF_COLOR, TAG_SIZE)


static func dashed_ring(ci: CanvasItem, at: Vector2, r: float, col: Color, w: float) -> void:
	var n := clampi(int(r / 4.0), 12, 64)
	for i in n:
		if i % 2 == 0:
			ci.draw_arc(at, r, TAU * i / n, TAU * (i + 1) / n, 4, col, w)


## "Name · 6 s" (or "Name" when it lasts the battle).
static func timed(name: String, left_s: float) -> String:
	return name if left_s < 0.0 else "%s · %d s" % [name, ceili(left_s)]


static func _label(ci: CanvasItem, font: Font, at: Vector2, text: String, col: Color, fs: int) -> void:
	ci.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.85))
	ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
