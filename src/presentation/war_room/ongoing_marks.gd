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
## Shape and text carry the kind as well as colour (▲/▼, dashed rings). The
## texts go through the view's label layout (`say`: ContextView.note).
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
## Also "readying" [BattleOngoing.readying entry plus "at", "player"] (wind-up
## tells, both sides, sw-l1su.116) and "melee" [{"squad", "foe", "at", "to"
## (m; "to" null when the foe is not drawn)}] (sw-l1su.114). `samples` holds
## BattleOngoing.FRAME_KEYS -> one sample each (missing: none).
static func layout(rules: BattleRules, samples: Dictionary, squads: Array,
		colors: Dictionary, names: Dictionary, feature_colors: Callable) -> Dictionary:
	var out := {"effects": [], "ground": [], "readying": [], "melee": [], "arriving": [], "weather": {}}
	if rules == null:
		return out
	var effects: PackedInt64Array = samples.get("ongoing", PackedInt64Array())
	var ground: PackedInt64Array = samples.get("ground", PackedInt64Array())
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
			"name": String(names.get(fid, fid.capitalize())), "color": feature_colors.call(fid),
			"stands": _stands(rules, fid)})
	for r: Dictionary in BattleOngoing.readying(rules, samples.get("readying", PackedInt64Array())):
		if at.has(r["squad"]):
			var it := r.duplicate()
			it["at"] = at[r["squad"]]
			it["player"] = player[r["squad"]]
			(out["readying"] as Array).append(it)
	out["weather"] = BattleOngoing.weather(rules, samples.get("weather", PackedInt64Array()))
	# Switch-ins in flight are not on the field, so they need no drawn squad.
	out["arriving"] = BattleOngoing.arriving(rules, samples.get("arriving", PackedInt64Array()))
	for m: Dictionary in BattleOngoing.melee(samples.get("melee", PackedInt64Array())):
		if at.has(m["squad"]):
			(out["melee"] as Array).append({"squad": m["squad"], "foe": m["foe"], "at": at[m["squad"]], "to": at.get(m["foe"])})
	return out


## Wind-up tells (sw-l1su.116, 11 2c): a ring round the squad that grows as
## the wind-up runs, its arc the share done, the ability's name and time
## left; a point aim gets a dashed line and a ring where it will land. Both
## sides: a wind-up is a public tell.
static func draw_readying(ci: CanvasItem, say: Callable, origin: Vector2, k: float, list: Array, pulse: float) -> void:
	for r: Dictionary in list:
		var at := origin + (r["at"] as Vector2) * k
		var share := float(r["share"])
		var col := Color("ffd25a")
		var rad := 10.0 + 14.0 * share
		ci.draw_arc(at, rad, 0.0, TAU, 32, Color(col, 0.35 + 0.3 * pulse), 1.5)
		ci.draw_arc(at, rad + 3.0, -PI / 2.0, -PI / 2.0 + TAU * maxf(share, 0.04), 32, col, 2.5)
		if r["point"] is Vector2:
			var p := origin + (r["point"] as Vector2) * k
			ci.draw_dashed_line(at, p, Color(col, 0.6), 1.5, 3.0)
			dashed_ring(ci, p, 8.0, Color(col, 0.8), 1.5)
		if k >= COMPACT_PX_PER_M:
			say.call(at, Words.say("battle.mark.readying", {"name": r["name"], "s": "%.1f" % float(r["left_s"])}), col, TAG_SIZE,
				{"about": int(r["squad"]), "key": "readying:%d" % int(r["squad"])})


## Switch-ins in flight (sw-l1su.108): a pin and a dashed ring where each
## will land, with its name and the time until it enters. `names` squad ID
## -> name.
static func draw_arriving(ci: CanvasItem, say: Callable, origin: Vector2, k: float, list: Array, names: Dictionary, pulse: float) -> void:
	for a: Dictionary in list:
		var at := origin + (a["at"] as Vector2) * k
		var col := TeamPalette.color(int(a["player"]), Color.WHITE)
		dashed_ring(ci, at, 10.0 + 3.0 * pulse, Color(col, 0.9), 2.0)
		ci.draw_line(at, at + Vector2(0, -14), col, 2.0)
		ci.draw_circle(at + Vector2(0, -14), 3.5, col)
		var who: String = names.get(int(a["squad"]), Words.say("battle.mark.switch_in"))
		say.call(at + Vector2(0, -12), Words.say("battle.mark.arriving", {"name": who, "s": "%.1f" % float(a["left_s"])}), col.lightened(0.3), TAG_SIZE,
			{"gap": 8.0, "key": "arriving:%d" % int(a["squad"])})


## Melee holds (sw-l1su.114, arena 05 §6.5): a short red link between two
## squads in contact (both drawn) and a chain mark with "locked" on the held.
static func draw_melee(ci: CanvasItem, say: Callable, origin: Vector2, k: float, list: Array) -> void:
	var col := Color("e5534b")
	for m: Dictionary in list:
		var at := origin + (m["at"] as Vector2) * k
		if m["to"] is Vector2:
			var to := origin + (m["to"] as Vector2) * k
			ci.draw_line(at, to, Color(col, 0.85), 3.0)
		# The chain: two linked rings above the squad.
		var c := at + Vector2(0, -24)
		ci.draw_arc(c + Vector2(-3, 0), 3.5, 0.0, TAU, 12, col, 1.5)
		ci.draw_arc(c + Vector2(3, 0), 3.5, 0.0, TAU, 12, col, 1.5)
		if k >= COMPACT_PX_PER_M:
			say.call(c, Words.say("battle.mark.locked"), col.lightened(0.3), TAG_SIZE, {"gap": 8.0, "key": "locked:%d" % int(m["squad"])})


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


## Whether feature `fid` stands in the way of shots or feet (a wall, a boulder).
static func _stands(rules: BattleRules, fid: String) -> bool:
	var i := rules.feature_ids.find(fid)
	return i >= 0 and (rules.f_blocks_los[i] == 1 or rules.f_impassable[i] == 1)


## Runtime terrain: each cell filled in its feature's colour, the group named
## with its time left. What stands in the way is solid and outlined; what lies
## on the ground (rubble, rime) is a thin tint, so a wall that has come down
## no longer looks like one.
static func draw_ground(ci: CanvasItem, say: Callable, origin: Vector2, k: float, ground: Array) -> void:
	for g: Dictionary in ground:
		var col: Color = g["color"]
		var first := Vector2.INF
		for r: Rect2 in g["rects"]:
			var box := Rect2(origin + r.position * k, r.size * k)
			ci.draw_rect(box, Color(col, 0.75 if g.get("stands", false) else 0.3))
			if g.get("stands", false):
				ci.draw_rect(box, Color(col.lightened(0.35), 0.9), false, 1.0)
			if box.position.y < first.y or (is_equal_approx(box.position.y, first.y) and box.position.x < first.x):
				first = box.position
		if first != Vector2.INF and k >= COMPACT_PX_PER_M:
			say.call(first, timed(String(g["name"]), float(g["left_s"])), col.lightened(0.45), TAG_SIZE,
				{"first": LabelLayout.ABOVE, "gap": 3.0, "priority": LabelLayout.AREA})


## Fields under the squads: a pulsing disc and a dashed ring at the reach,
## a sweep ring, and the name with its time left.
static func draw_fields(ci: CanvasItem, say: Callable, origin: Vector2, k: float, effects: Array, pulse: float, sweep: float, compact: bool) -> void:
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
				say.call(at, timed(String(e["name"]), float(e["left_s"])), col.lightened(0.4), TAG_SIZE + 1,
					{"of": Rect2(at, Vector2.ZERO).grow(rad), "first": LabelLayout.ABOVE, "gap": 2.0, "key": "field:%d:%s" % [int(e["squad"]), e["id"]]})
		else:
			ci.draw_arc(at, 20.0, 0.0, TAU, 32, Color(col, 0.6 + 0.3 * pulse), 2.5)


## Buffs and debuffs over the squads: a ring each round the holder, an arc
## as long as the share of its time left, the names underneath.
static func draw_rings(ci: CanvasItem, say: Callable, font: Font, origin: Vector2, k: float, effects: Array, pulse: float) -> void:
	var rings := {}
	var names := {}
	var where := {}
	var icons := {}
	for e: Dictionary in effects:
		var kind := String(e["kind"])
		if kind == "field":
			continue
		var at := origin + (e["at"] as Vector2) * k
		var key := int(e["squad"])
		if float(e.get("ward", 0.0)) > 0.0:
			# The ward it holds (sw-l1su.113): a solid ring at its reach.
			var wr := maxf(float(e["ward"]) * k, 18.0)
			ci.draw_arc(at, wr, 0.0, TAU, 40, Color(Color("8fd6ff"), 0.55 + 0.3 * pulse), 2.5)
			if k >= COMPACT_PX_PER_M:
				say.call(at, Words.say("battle.mark.reflects" if e.get("reflect", false) else "battle.mark.ward"), Color("8fd6ff"), TAG_SIZE,
					{"of": Rect2(at, Vector2.ZERO).grow(wr), "first": LabelLayout.ABOVE, "gap": 2.0, "key": "ward:%d" % key})
		where[key] = at
		if e.get("status", false):
			# A status (sw-l1su.21, .39) is an icon, not a ring.
			var si := int(icons.get(key, 0))
			icons[key] = si + 1
			draw_status_icon(ci, font, at + Vector2(-22.0 + 15.0 * si, -36.0), String(e["id"]), String(e["name"]), float(e["share"]))
			continue
		var n := int(rings.get(key, 0))
		rings[key] = n + 1
		var buff := kind == "buff"
		var col := BUFF_COLOR if buff else DEBUFF_COLOR
		var r := 13.0 + 4.0 * n
		var share := float(e["share"])
		ci.draw_arc(at, r, -PI / 2.0, -PI / 2.0 + TAU * maxf(share, 0.04), 32, Color(col, 0.55 + 0.35 * pulse), 2.0)
		if share < 1.0:
			ci.draw_arc(at, r, -PI / 2.0 + TAU * share, PI * 1.5, 24, Color(col, 0.18), 1.0)
		var rows: Array = names.get(key, [])
		rows.append([("▲" if buff else "▼") + timed(String(e["name"]), float(e["left_s"])), col])
		names[key] = rows
	if k < COMPACT_PX_PER_M:
		return
	for key: int in names:
		say.call(where[key], String(names[key][0][0]), names[key][0][1], TAG_SIZE,
			{"rows": names[key], "about": key, "first": LabelLayout.BELOW, "key": "effects:%d" % key})


## Status icons (sw-l1su.39): a status bundle's ID -> [colour, three-letter
## tag, shape]. The tag and the shape carry it, not the colour alone. A
## status not listed shows its name's first three letters on a square.
const STATUS_ICONS: Dictionary = {
	"status_burn": [Color("e0663a"), "BRN", "flame"], "status_poison": [Color("b04a8c"), "PSN", "drop"],
	"status_toxic": [Color("7a2f6b"), "TOX", "drop"], "status_paralysis": [Color("e8c547"), "PAR", "bolt"],
	"status_sleep": [Color("8f9bd6"), "SLP", "moon"], "status_freeze": [Color("a8d8f0"), "FRZ", "diamond"],
	"status_confusion": [Color("d58fd6"), "CNF", "swirl"], "status_stagger": [Color("a0a0a0"), "STG", "square"],
}


## One status icon at `at` (its top left): a shape in the status colour with
## its three-letter tag under it, dimmed as its time runs out (`share`).
static func draw_status_icon(ci: CanvasItem, font: Font, at: Vector2, id: String, name: String, share: float) -> void:
	var spec: Array = STATUS_ICONS.get(id, [Color("c0c0c0"), name.left(3).to_upper(), "square"])
	var col: Color = spec[0]
	var c := at + Vector2(6, 6)
	var bg := Color(0.05, 0.06, 0.08, 0.85)
	ci.draw_circle(c, 7.0, bg)
	match String(spec[2]):
		"flame":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(4, 2), c + Vector2(0, 5), c + Vector2(-4, 2)]), col)
		"drop":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(4, 1), c + Vector2(0, 5), c + Vector2(-4, 1)]), col)
			ci.draw_circle(c + Vector2(0, 2), 3.5, col)
		"bolt":
			ci.draw_polyline(PackedVector2Array([c + Vector2(2, -6), c + Vector2(-2, 0), c + Vector2(2, 0), c + Vector2(-2, 6)]), col, 2.0)
		"moon":
			ci.draw_arc(c, 4.5, PI * 0.3, PI * 1.7, 12, col, 2.5)
		"diamond":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -5), c + Vector2(5, 0), c + Vector2(0, 5), c + Vector2(-5, 0)]), col)
		"swirl":
			ci.draw_arc(c, 4.5, 0.0, PI * 1.5, 12, col, 2.0)
			ci.draw_arc(c, 2.0, PI, TAU * 1.2, 8, col, 1.5)
		_:
			ci.draw_rect(Rect2(c - Vector2(4, 4), Vector2(8, 8)), col)
	ci.draw_arc(c, 7.0, -PI / 2.0, -PI / 2.0 + TAU * clampf(share, 0.04, 1.0), 16, Color(col, 0.9), 1.5)
	var tag := String(spec[1])
	ci.draw_string_outline(font, c + Vector2(-8, 16), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 3, Color(0, 0, 0, 0.85))
	ci.draw_string(font, c + Vector2(-8, 16), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, col.lightened(0.3))


## The weather overlay (sw-l1su.23, .39): a light wash of the weather's
## colour over the field with slanting streaks (so the pattern, not only the
## colour, shows it) and its name and turns left at the top of the field.
static func draw_weather(ci: CanvasItem, say: Callable, area: Rect2, w: Dictionary, col: Color) -> void:
	if w.is_empty():
		return
	ci.draw_rect(area, Color(col, 0.07))
	var step := 46.0
	var x := area.position.x - area.size.y
	while x < area.end.x:
		var a := Vector2(x, area.position.y)
		var b := Vector2(x + area.size.y * 0.35, area.end.y)
		ci.draw_line(a, b, Color(col, 0.10), 1.0)
		x += step
	var turns := int(w.get("turns_left", -1))
	say.call(Vector2(area.get_center().x, area.position.y), String(w["name"]) if turns < 0 else Words.count("battle.mark.weather", turns, {"name": w["name"]}),
		col.lightened(0.3), 13, {"box": Color(col, 0.9), "first": LabelLayout.BELOW, "gap": 8.0, "priority": LabelLayout.ENEMY})


static func dashed_ring(ci: CanvasItem, at: Vector2, r: float, col: Color, w: float) -> void:
	var n := clampi(int(r / 4.0), 12, 64)
	for i in n:
		if i % 2 == 0:
			ci.draw_arc(at, r, TAU * i / n, TAU * (i + 1) / n, 4, col, w)


## "Name · 6 s" (or "Name" when it lasts the battle).
static func timed(name: String, left_s: float) -> String:
	return name if left_s < 0.0 else Words.say("battle.mark.timed", {"name": name, "s": ceili(left_s)})
