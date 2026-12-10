class_name ForecastMarks
extends RefCounted
## The coming turn's forecast on a battlefield, one drawing path for every
## battle (sw-l1su.96): the war room's intent ghosts (IntentForecast) and the
## Creature Arena's richer forecast (ArenaMatch.forecast, sw-l1su.66) both
## become this format and ContextView draws it.
##
## A forecast: {"paths": [{"squad" (ID), "pts" (PackedVector2Array m, from
## where it stands now), "mine", "predicted" (a guess at the opponent's
## plan, sw-l1su.82), "fainted", "dhp"}], "attacks": [{"squad" (shooter ID),
## "from", "to" (m), "mine", "predicted", "text"}], "lobs": [{"squad", "at"
## (m), "radius", "mine"}], "abilities": [{"squad", "kind" (point / target /
## self), "at", "to" (m), "radius", "text", "mine", "ally", "predicted"}]}.
## A mark whose squad is not drawn (fog) is left out.
##
## Own plans are solid-dashed in the own colour; a predicted plan is dotted,
## fainter and tagged "likely", so shape and text, not only colour, say it
## is a guess.

const MINE := Color("6fb6ff")
const THEIRS := Color("ff9a5c")
const TAG_SIZE := 10
const GUESS := "likely"


## War room ghosts (IntentForecast "ghosts": own squad ID -> fixed points)
## as forecast paths from where each squad stands now (`starts`: ID -> m).
static func from_ghosts(ghosts: Dictionary, starts: Dictionary) -> Array:
	var out := []
	for id: int in ghosts:
		if not starts.has(id):
			continue
		var raw: PackedInt64Array = ghosts[id]
		var pts := PackedVector2Array([starts[id]])
		for j in range(0, raw.size() - 1, 2):
			pts.append(Vector2(raw[j], raw[j + 1]) / float(Fixed.ONE))
		out.append({"squad": id, "pts": pts, "mine": true, "predicted": false, "fainted": false, "dhp": 0})
	return out


## Own side blue, the opponent's orange.
static func side(mine: bool) -> Color:
	return MINE if mine else THEIRS


## Draws `fc` (see the header) in view pixels: `origin` + metres x `k`.
## `shown` is the drawn squads' IDs (fog: marks of others are skipped).
static func draw(ci: CanvasItem, font: Font, origin: Vector2, k: float, fc: Dictionary, shown: Dictionary, compact: bool) -> void:
	if fc.is_empty():
		return
	var v := func(m: Vector2) -> Vector2: return origin + m * k
	for l: Dictionary in fc.get("lobs", []):
		if not _seen(l, shown):
			continue
		ci.draw_arc(v.call(l["at"]), maxf(float(l["radius"]) * k, 3.0), 0.0, TAU, 24, Color(side(l["mine"]), 0.45), 1.0)
	for p: Dictionary in fc.get("paths", []):
		var pts: PackedVector2Array = p["pts"]
		if pts.size() < 2 or not _seen(p, shown):
			continue
		var guess: bool = p.get("predicted", false)
		var col := Color(side(p["mine"]), 0.85 if p["mine"] else (0.45 if guess else 0.55))
		for j in range(1, pts.size()):
			ci.draw_dashed_line(v.call(pts[j - 1]), v.call(pts[j]), col, 1.5, 2.0 if guess else 4.0)
		var end: Vector2 = v.call(pts[pts.size() - 1])
		if guess:
			OngoingMarks.dashed_ring(ci, end, 6.0, col, 1.5)
		else:
			ci.draw_arc(end, 6.0, 0.0, TAU, 20, col, 1.5)
		if p.get("fainted", false):
			ci.draw_line(end + Vector2(-5, -5), end + Vector2(5, 5), Color("e5534b"), 2.0)
			ci.draw_line(end + Vector2(-5, 5), end + Vector2(5, -5), Color("e5534b"), 2.0)
		if compact:
			continue
		var tags := PackedStringArray()
		if int(p.get("dhp", 0)) != 0:
			tags.append("%+d" % int(p["dhp"]))
		if guess:
			tags.append(GUESS)
		if not tags.is_empty():
			var c := Color("e5534b") if int(p.get("dhp", 0)) < 0 else (Color("74d18a") if int(p.get("dhp", 0)) > 0 else col.lightened(0.3))
			_label(ci, font, end + Vector2(8, -6), " ".join(tags), c, TAG_SIZE + 1)
	for a: Dictionary in fc.get("attacks", []):
		if not _seen(a, shown):
			continue
		var from: Vector2 = v.call(a["from"])
		var to: Vector2 = v.call(a["to"])
		var guess: bool = a.get("predicted", false)
		var col := Color(side(a["mine"]), 0.8 if a["mine"] else 0.5)
		if guess:
			ci.draw_dashed_line(from, to, col, 1.5, 3.0)
		else:
			ci.draw_line(from, to, col, 1.5)
		var dir := (to - from).normalized()
		if dir != Vector2.ZERO:
			ci.draw_line(to, to - dir * 8.0 + dir.orthogonal() * 4.0, col, 1.5)
			ci.draw_line(to, to - dir * 8.0 - dir.orthogonal() * 4.0, col, 1.5)
		if not compact:
			_label(ci, font, (from + to) * 0.5 + Vector2(4, -4), String(a.get("text", "")), col.lightened(0.3), TAG_SIZE)
	for u: Dictionary in fc.get("abilities", []):
		if not _seen(u, shown):
			continue
		var col := Color("74d18a") if u["ally"] else Color("fa8c4c")
		col.a = 0.9 if u["mine"] else 0.55
		var at: Vector2 = v.call(u["at"])
		match String(u["kind"]):
			"point":
				var rad := maxf(float(u["radius"]) * k, 6.0)
				ci.draw_circle(at, rad, Color(col, 0.12))
				ci.draw_arc(at, rad, 0.0, TAU, 40, col, 2.0)
			"target":
				var to: Vector2 = v.call(u["to"])
				ci.draw_dashed_line(at, to, col, 2.0, 3.0)
				ci.draw_arc(to, 9.0, 0.0, TAU, 24, col, 2.0)
				at = (at + to) * 0.5
			_:
				ci.draw_arc(at, 9.0, 0.0, TAU, 24, col, 2.0)
				ci.draw_arc(at, 12.0, 0.0, TAU, 24, Color(col, col.a * 0.6), 1.0)
		if not compact:
			_label(ci, font, at + Vector2(6, 14), String(u.get("text", "")), col, TAG_SIZE)


static func _seen(mark: Dictionary, shown: Dictionary) -> bool:
	return not mark.has("squad") or shown.has(int(mark["squad"]))


static func _label(ci: CanvasItem, font: Font, at: Vector2, text: String, col: Color, fs: int) -> void:
	if text.is_empty():
		return
	ci.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.8))
	ci.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
