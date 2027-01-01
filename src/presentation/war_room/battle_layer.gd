class_name BattleLayer
extends RefCounted
## The battlefield drawn by a ContextView (sw-4upn.15): terrain and raised
## ground, squads and their units.
##
## Presentation only, like JudgementLayer: it reads the state its ContextView
## owns and draws onto that view's canvas, at the point in the draw order
## ContextView._draw picks (layers interleave, so they share one canvas item).

## The view it draws for (its state, camera and canvas).
var view: ContextView


func _init(v: ContextView) -> void:
	view = v


func dashed_circle(c: Vector2, r: float, col: Color) -> void:
	var n := 16
	for i in n:
		if i % 2 == 0:
			view.draw_arc(c, r, i * TAU / n, (i + 1) * TAU / n, 4, col, 1.5)


## A small eye glyph: seen through someone else's eyes.
func eye(c: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0 * PI
		pts.append(c + Vector2(cos(t) * 7.0, -sin(t) * 4.0))
	for i in range(11, 0, -1):
		var t := float(i) / 12.0 * PI
		pts.append(c + Vector2(cos(t) * 7.0, sin(t) * 4.0))
	pts.append(pts[0])
	view.draw_polyline(pts, col, 1.5)
	view.draw_circle(c, 2.0, col)


## One squad: its units as dots inside a tinted footprint, an arrow for
## its facing, its name and strength, and (own squads) a health bar.
## Selected, hovered or inspected squads also show their weapon range, and
## own selected ones their sight. Returns the footprint's radius in pixels.


func draw_squad(d: Dictionary, area: Rect2, k: float, font: Font, is_selected: bool, marked: bool) -> float:
	var col: Color = TeamPalette.color(d["player"], ContextView.TEXT)
	var c: Vector2 = area.position + (d["c"] as Vector2) * k
	var spread := 0.0
	for p: Vector2 in d["pts"]:
		spread = maxf(spread, p.distance_to(d["c"]))
	var r := spread * k + (3.0 if view.compact else 6.0)
	if not view.compact and ContextView.lod_for(k) == ContextView.LOD_FAR:
		r = maxf(r, ContextView.COUNTER_PX * 0.56)
	if not view.compact and (is_selected or marked):
		var reach := float(d.get("range", 0)) / ContextView.ONE * k
		if reach > 0.0:
			# Drawn on the view, which clips to its rect (ContextView sets clip_contents), so a
			# reach or sight ring wider than the view stops at its edge.
			# Reach ring of a selected or marked squad. Neutral, not the squad's team
			# colour: own deployment areas (overlay_layer) are drawn in that colour, so a
			# team-coloured ring would read as part of the deployment area.
			view.draw_arc(c, reach, 0, TAU, 64, MapMarks.color("range.ring"), 1.0)
			view.draw_circle(c, reach, MapMarks.color("range.fill"))
			if marked or (view._overlay.get("selected", []) as Array).size() == 1:
				view.note(c, Words.say("battle.mark.range", {"n": int(float(d["range"]) / ContextView.ONE)}), Color(col.lightened(0.4), 0.9), 12,
					{"of": Rect2(c, Vector2.ZERO).grow(reach), "first": LabelLayout.ABOVE, "gap": 2.0,
						"mark": {"kind": StatusMarks.RANGE, "own": d.get("own", false)}})
		var sight := float(d.get("sight", 0)) / ContextView.ONE * k
		if is_selected and sight > 0.0 and (view._overlay.get("selected", []) as Array).size() == 1:
			# Sight ring of the one selected squad: neutral, fainter than the reach ring.
			view.draw_arc(c, sight, 0, TAU, 96, MapMarks.color("sight.ring"), 1.0)
			view.note(c, Words.say("battle.mark.sight", {"n": int(float(d["sight"]) / ContextView.ONE)}), Color(ContextView.TEXT, 0.8), 12,
				{"of": Rect2(c, Vector2.ZERO).grow(sight), "first": LabelLayout.BELOW, "gap": 2.0, "priority": LabelLayout.ASIDE})
	# The footprint follows the formation: a soft disc under every unit.
	var ur := maxf(1.2 if view.compact else 2.6, 0.45 * k)
	var halo := ur + (2.0 if view.compact else 5.0)
	var ang := float(d.get("facing", 0)) / ContextView.TURN * TAU
	var dir := Vector2(cos(ang), sin(ang))
	var front := 0.0
	var top := c.y
	var sprite: Texture2D = view.art.texture(String(d["template"])) if view.art != null and d.has("template") else null
	var squad_anim: ArtSprite = view.art.sprite(String(d["template"])) if view.art != null and d.has("template") else null
	var tmpls: Array = d.get("tmpls", [])
	# Detail by zoom (sw-iqil): far, a squad is one counter over a dot per
	# unit; mid, each unit is its still icon; near, its animated sprite.
	var lod := ContextView.LOD_NEAR if view.compact else ContextView.lod_for(k)
	var arted := not view.compact and lod != ContextView.LOD_FAR and view.art != null and (sprite != null or squad_anim != null
		or (not tmpls.is_empty() and (view.art.has_art(String(tmpls[0])) or view.art.has_sprite(String(tmpls[0])))))
	# The other parts of its units' bodies, under them: a disc each, at the size
	# it is; only a haze where it blocks nobody.
	for p: Vector4 in d.get("parts", []):
		var at := area.position + Vector2(p.x, p.y) * k
		var wide := maxf(p.z * k * 0.5, 1.5)
		if p.w > 0.0:
			view.draw_circle(at, wide, col.darkened(0.35))
			view.draw_circle(at, wide * 0.72, col)
		else:
			view.draw_circle(at, wide, Color(col, 0.25))
	for p: Vector2 in d["pts"]:
		var at := area.position + p * k
		if not arted:  # unit art brings its own team-coloured shadow
			view.draw_circle(at, halo, Color(col, 0.22))
		front = maxf(front, (at - c).dot(dir))
		top = minf(top, at.y)
	# Each unit as its own art (sw-aba), on a team-coloured shadow, with
	# its health bar and activity tray; a dot without art or when compact.
	# Each unit is drawn at its own body size (sw-iqz6.9): a squad of one is no
	# larger than the same creature in a squad, and nothing lifts it.
	var bodies: Array = d.get("body", [])
	var uids: Array = d.get("uids", [])
	var uhp: Array = d.get("uhp", [])
	var acts: Array = d.get("acts", [])
	var playing := not view._play.is_empty() and view._fx != null
	var tilt: Dictionary = view._fx.recoil(view._frame_f()) if playing else {}
	var flash: Dictionary = view._fx.flashes(view._frame_f()) if playing else {}
	var per_unit := false
	var art_h := 0.0  # how far unit art reaches above its feet: the tallest unit's height
	var status := []
	var own: bool = d.get("own", false)
	var holds: Array = d.get("holds", [])
	var reloads: Array = d.get("reload", [])
	var cooldowns: Array = d.get("cooldown", [])
	var fired: Array = d.get("fired", [])
	# The target's name, live only: a playback frame does not know the
	# squad's current target.
	var target := "" if playing else String(d.get("target_name", ""))
	# Units back to front by y, so a nearer unit is drawn over one behind it.
	var order := range((d["pts"] as Array).size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var pa: Vector2 = d["pts"][a]
		var pb: Vector2 = d["pts"][b]
		return pa.y < pb.y if pa.y != pb.y else a < b)
	for j: int in order:
		var at := area.position + (d["pts"][j] as Vector2) * k
		var tid := String(tmpls[j]) if j < tmpls.size() else ""
		var u_sz := ContextView._unit_px(k, float(bodies[j]) if j < bodies.size() else 0.0)
		var tex: Texture2D = view.art.texture(tid) if view.art != null and not tid.is_empty() else null
		if tex == null:
			tex = sprite
		var anim: ArtSprite = view.art.sprite(tid) if view.art != null and not tid.is_empty() else null
		if anim == null:
			anim = squad_anim
		if not view.compact and anim != null and (lod == ContextView.LOD_NEAR or (lod == ContextView.LOD_MID and tex == null)):
			per_unit = true
			var a_uid: int = uids[j] if j < uids.size() else -1
			var a_act := int(acts[j]) if j < acts.size() else 0
			var a_fired := j < fired.size() and bool(fired[j])
			var a_sz := u_sz
			art_h = maxf(art_h, a_sz)
			_draw_animated(anim, ContextView.anim_for(a_act, a_fired), ang, at, a_sz, col, float(tilt.get(a_uid, 0.0)), float(flash.get(a_uid, 0.0)))
			var a_lvl := view._unit_level(d["pts"][j])
			if a_lvl > 0:
				_draw_pennant(at, a_sz, a_lvl, font)
			var a_hold := int(holds[j]) if own and j < holds.size() else -1
			status.append({"at": at + Vector2(0, -a_sz - 3.0), "hp": float(uhp[j]) if j < uhp.size() else -1.0,
				"size": a_sz, "squad": d["id"], "own": own, "hold": a_hold,
				"reload": int(reloads[j]) if own and j < reloads.size() else 0,
				"cooldown": int(cooldowns[j]) if own and j < cooldowns.size() else 0, "target": target,
				"kinds": StatusMarks.unit_kinds(own, a_act, a_hold, a_fired)})
			continue
		if view.compact or lod == ContextView.LOD_FAR or tex == null:
			view.draw_circle(at, ur, col)
			var dot_lvl := view._unit_level(d["pts"][j])
			if dot_lvl > 0:
				_draw_pennant(at, u_sz, dot_lvl, font)
			continue
		per_unit = true
		var uid: int = uids[j] if j < uids.size() else -1
		_draw_unit(tex, tid, at, u_sz, col, float(tilt.get(uid, 0.0)), float(flash.get(uid, 0.0)))
		var lvl := view._unit_level(d["pts"][j])
		if lvl > 0:
			_draw_pennant(at, u_sz, lvl, font)
		var act := int(acts[j]) if j < acts.size() else 0
		var hold := int(holds[j]) if own and j < holds.size() else -1
		var reload := int(reloads[j]) if own and j < reloads.size() else 0
		var cool := int(cooldowns[j]) if own and j < cooldowns.size() else 0
		status.append({"at": at + Vector2(0, -u_sz - 3.0), "hp": float(uhp[j]) if j < uhp.size() else -1.0,
			"size": u_sz, "squad": d["id"], "own": own, "hold": hold, "reload": reload, "cooldown": cool, "target": target,
			"kinds": StatusMarks.unit_kinds(own, act, hold, j < fired.size() and bool(fired[j]))})
	# Bars over every sprite, so a neighbour never hides one.
	var alone := int(d.get("size", 0)) == 1
	for st: Dictionary in status:
		st["alone"] = alone
		_draw_unit_status(st)
	if per_unit:
		top -= art_h + 5.0
	var counter: Texture2D = null
	if lod == ContextView.LOD_FAR and not view.compact:
		counter = sprite if sprite != null else (view.art.texture(String(tmpls[0])) if view.art != null and not tmpls.is_empty() else null)
		top = minf(top, c.y - ContextView.COUNTER_PX * 0.5 - 2.0)
		_draw_counter(c, counter, col, d)
	# Facing: an arrow ahead of the front rank.
	var side := dir.orthogonal() * (3.0 if view.compact else 5.0)
	if lod == ContextView.LOD_FAR and not view.compact:
		front = maxf(front, ContextView.COUNTER_PX * 0.5)
	var base := c + dir * (front + halo + 2.0)
	view.draw_colored_polygon(PackedVector2Array([base + dir * (5.0 if view.compact else 9.0), base + side, base - side]), col.lightened(0.35))
	if is_selected:
		view.draw_arc(c, r + 4.0, 0, TAU, 40, ContextView.SELECT, 2.5, true)
	elif marked:
		view.draw_arc(c, r + 3.0, 0, TAU, 28, MapMarks.color("marked.ring"), 1.0)
	var foot := Rect2(c, Vector2.ZERO)
	for p: Vector2 in d["pts"]:
		foot = foot.expand(area.position + p * k)
	view.drawn.append({"kind": "footprint", "squad": d["id"], "player": d["player"], "rect": foot.grow(halo)})
	# All the squad draws, for what is hovered (squad_rect): each unit's art
	# at its size (lifted on raised ground) and the bars over it, the counter.
	var body := foot.grow(halo)
	for j in (d["pts"] as Array).size():
		var at := area.position + (d["pts"][j] as Vector2) * k
		var u := ContextView._unit_px(k, float(bodies[j]) if j < bodies.size() else 0.0) if per_unit else ur * 2.0
		var up := (art_h + 12.0) if per_unit else ur
		body = body.merge(Rect2(at.x - u * 0.5, at.y - up, u, up + u * 0.25))
	if counter != null or (lod == ContextView.LOD_FAR and not view.compact):
		body = body.merge(Rect2(c - Vector2.ONE * ContextView.COUNTER_PX * 0.5, Vector2.ONE * ContextView.COUNTER_PX))
	view.drawn.append({"kind": "body", "squad": d["id"], "player": d["player"], "rect": body})
	if view.compact or not d.has("name"):
		return r
	top -= halo + (5.0 if is_selected or marked else 0.0)
	var hp_max := float(d.get("hp_max", 0))
	var bar := {}
	if hp_max > 0.0 and not (alone and per_unit):
		var part := clampf(1.0 - float(d.get("hp_lost", 0)) / hp_max, 0.0, 1.0)
		bar = {"part": part, "color": MapMarks.color("bar.good") if part > 0.5 else ContextView.BATTLE, "at": Vector2(c.x, top - LabelQueue.BAR.y)}
	# Its own side's squads have names of their own; the others say whose they are.
	# One that fights alone needs no count, and its unit's bar is the squad's.
	var text := String(d["name"]) if alone else "%s %d/%d" % [d["name"], int(d.get("alive", 0)), int(d.get("size", 0))]
	if not own:
		text += " · " + MapNames.tag_of(int(d["player"]), int(view._obs.get("player", Perspective.NO_PLAYER)), MapNames.sides_in(view._obs))
	# Dimmed labels keep WCAG AA (4.5:1) over the field: 0.75 gave 3.7-4.0:1 on the fire_cues mock (sw-tho3.12).
	var fg := ContextView.TEXT if is_selected or marked else Color(ContextView.TEXT, 0.92)
	# The name plate is queued, not drawn: LabelLayout places it above the
	# squad, else below it, else beside it, else collapses it to a side-number
	# glyph, else hides it (GDD 08 §8.3, sw-nlv4.12).
	var tsz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var tw_drawn := tsz.x
	var bar_h := LabelQueue.BAR.y if not bar.is_empty() else 0.0
	# No unit art: one badge left of the text, inside the label's rect.
	var badge: Texture2D = sprite if not per_unit and counter == null else null
	var pad := 18.0 if badge != null else 0.0
	var lsz := Vector2(tw_drawn + pad, tsz.y + bar_h)
	var lx := c.x - tw_drawn / 2.0 - pad
	var above := Rect2(Vector2(lx, top - lsz.y), lsz)
	var below := Rect2(Vector2(lx, foot.end.y + halo + 4.0), lsz)
	var prio := LabelLayout.SELECTED if is_selected else (LabelLayout.HOVERED if marked else (LabelLayout.OWN if own else LabelLayout.ENEMY))
	var right := Rect2(Vector2(body.end.x + 4.0, c.y - lsz.y * 0.5), lsz)
	var left := Rect2(Vector2(body.position.x - 4.0 - lsz.x, c.y - lsz.y * 0.5), lsz)
	var plate := {"text": text, "rects": [above] if view.plates_above else [above, below, right, left], "priority": prio, "fs": 12, "fg": fg, "pad": pad, "badge": badge,
		"clear": true, "own": body, "key": "plate:%d" % d["id"], "glyph": Rect2(Vector2(c.x - 7.0, top - bar_h - 15.0), Vector2(14, 14)),
		"squad": d["id"], "player": d["player"]}
	if not bar.is_empty():
		plate["bar"] = bar
	view.labels.add(plate)
	return r


## A squad seen from far: a team-coloured counter at its centre with its
## icon (or its initial), over the dots of its units.
func _draw_counter(c: Vector2, icon: Texture2D, col: Color, d: Dictionary) -> void:
	var half := ContextView.COUNTER_PX * 0.5
	var box := Rect2(c - Vector2(half, half), Vector2(ContextView.COUNTER_PX, ContextView.COUNTER_PX))
	view._draw_plate(c, half, col, int(d.get("player", 1)))
	if icon != null:
		view.draw_texture_rect(icon, Rect2((c - Vector2(12, 12)).round(), Vector2(24, 24)), false)
	elif d.has("name"):
		var font := view.get_theme_default_font()
		view._say(font, box.position + Vector2(0, half + 4), String(d["name"]).left(1), HORIZONTAL_ALIGNMENT_CENTER, ContextView.COUNTER_PX, 12, col.lightened(0.4))


## One unit's art standing at `at` (its feet), `sz` pixels tall (its height in
## metres at this zoom, the same as its animated sprite's), tilted by `tilt`
## radians about its feet (recoil), on a team-coloured shadow; `flash` (0..1)
## rings it in yellow-white and brightens it (a hit). Never lifted: its feet
## are on its cell at every ground level (sw-iqz6.9).
func _draw_unit(tex: Texture2D, tmpl: String, at: Vector2, sz: float, col: Color, tilt: float, flash: float) -> void:
	view.draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
	view.draw_circle(Vector2.ZERO, sz * 0.42, Color(col, 0.85))
	view.draw_set_transform(at, tilt, Vector2.ONE)
	var rect := ContextView.still_rect(Vector2.ZERO, sz, tex.get_size())
	var sil := _silhouette(tmpl, tex) if flash > 0.0 else null
	if sil != null:
		var ring := MapMarks.color("hit.ring", flash)
		for o: Vector2 in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
			view.draw_texture_rect(sil, Rect2(rect.position + o, rect.size), false, ring)
	view.draw_texture_rect(tex, rect, false)
	if sil != null:
		view.draw_texture_rect(sil, rect, false, MapMarks.color("hit.glow", flash))
	view.draw_set_transform(Vector2.ZERO)


## One unit's animated art (ArtSprite) with its feet at `at`: `anim` facing
## `angle` (screen radians), on a team-coloured shadow; `sz` pixels tall, the
## same height as the still icon (sw-iqz6.9). `flash` rings it in yellow-white
## (a hit), `tilt` leans it (recoil). Never lifted.
func _draw_animated(spr: ArtSprite, anim: String, angle: float, at: Vector2, sz: float, col: Color, tilt: float, flash: float) -> void:
	view._animating = true
	var scale := ContextView.sprite_scale(sz, spr.h)
	view.draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
	view.draw_circle(Vector2.ZERO, sz * 0.42, Color(col, 0.85))
	view.draw_set_transform(at, tilt, Vector2.ONE)
	var t := view.anim_seconds()
	var tex := spr.texture(anim)
	var src := spr.region(anim, angle, t)
	var rect := spr.rect_at(Vector2.ZERO, scale)
	if flash > 0.0:
		var ring := MapMarks.color("hit.ring", flash)
		for o: Vector2 in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
			view.draw_texture_rect_region(tex, Rect2(rect.position + o, rect.size), src, ring)
	view.draw_texture_rect_region(tex, rect, src)
	view.draw_set_transform(Vector2.ZERO)


## A unit's art as a white silhouette (cached per template), or null.
func _silhouette(tmpl: String, tex: Texture2D) -> Texture2D:
	var key := tmpl if not tmpl.is_empty() else str(tex.get_rid())
	if view._silhouettes.has(key):
		return view._silhouettes[key]
	var img := tex.get_image()
	var sil: Texture2D = null
	if img != null:
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				img.set_pixel(x, y, Color(1, 1, 1, 1.0 if img.get_pixel(x, y).a > 0.15 else 0.0))
		sil = ImageTexture.create_from_image(img)
	view._silhouettes[key] = sil
	return sil


## A unit's status row centred over its position: its health bar (`hp` 0..1,
## < 0 for unknown) with its tray of marks to the right. `info` is the unit's
## entry from draw_squad: "at", "hp", "kinds" (StatusMarks.unit_kinds) and
## what each mark's tooltip reads ("squad", "own", "hold", "reload",
## "cooldown", "target").
func _draw_unit_status(info: Dictionary) -> void:
	var at: Vector2 = info["at"]
	var hp: float = info["hp"]
	var w := 34.0 if info["alone"] else clampf(info.get("size", 12.0) * 0.7, 8.0, 18.0)
	var h := 3.0 if info["alone"] else 2.0
	var x := at.x - w * 0.5
	var base := {"squad": info["squad"], "own": info["own"], "hold": info["hold"], "target": info["target"],
		"reload": info["reload"], "cooldown": info["cooldown"], "seconds": 0.0}
	if hp >= 0.0:
		var bar := Rect2(Vector2(x, at.y - h * 0.5), Vector2(w, h))
		view.draw_rect(bar.grow(0.75), MapMarks.color("bar.back"))
		var hc := MapMarks.color("health.high") if hp > 0.6 else (MapMarks.color("health.mid") if hp > 0.3 else ContextView.BATTLE)
		view.draw_rect(Rect2(bar.position, Vector2(w * hp, bar.size.y)), hc)
		view._marks.append(base.merged({"kind": StatusMarks.HEALTH, "rect": bar.grow(2.5), "value": hp}))
	var g := 5.0
	var cx := x + w + 2.0 + g * 0.5
	for kind: String in info["kinds"]:
		var c := Vector2(cx, at.y)
		view.draw_rect(Rect2(c - Vector2(g * 0.5 + 1, g * 0.5 + 1), Vector2(g + 2, g + 2)), MapMarks.color("tray.back"))
		_tray_glyph(kind, c, g * 0.5, ContextView.TRAY_COLORS[kind])
		var ticks := int(info["cooldown"]) if kind == StatusMarks.COOLDOWN else int(info["reload"])
		view._marks.append(base.merged({"kind": kind, "rect": Rect2(c - Vector2(g * 0.5 + 1, g * 0.5 + 1), Vector2(g + 2, g + 2)).grow(1.0), "seconds": ticks * _tick_s()}, true))
		cx += g + 3.0


## Tiny tray marks, one shape per kind: a chevron (moving), a crosshair
## (fired), a turning arrow (reloading), a filled square (holding fire) and
## an hourglass (cooling down).
func _tray_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
	match kind:
		StatusMarks.MOVING:
			view.draw_polyline(PackedVector2Array([c + Vector2(-r * 0.6, -r), c + Vector2(r * 0.6, 0), c + Vector2(-r * 0.6, r)]), col, 1.2)
		StatusMarks.ENGAGED:
			view.draw_arc(c, r * 0.75, 0, TAU, 10, col, 1.0)
			view.draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), col, 1.0)
			view.draw_line(c + Vector2(0, -r), c + Vector2(0, r), col, 1.0)
		StatusMarks.RELOADING:
			view.draw_arc(c, r * 0.8, -PI * 0.5, PI, 8, col, 1.2)
			view.draw_line(c + Vector2(0, -r * 0.8), c + Vector2(r * 0.5, -r * 1.2), col, 1.2)
			view.draw_line(c + Vector2(0, -r * 0.8), c + Vector2(r * 0.5, -r * 0.3), col, 1.2)
		StatusMarks.HOLDING:
			view.draw_rect(Rect2(c - Vector2(r * 0.8, r * 0.8), Vector2(r * 1.6, r * 1.6)), col)
		StatusMarks.COOLDOWN:
			var h := r * 0.7
			view.draw_line(c + Vector2(-h, -r), c + Vector2(h, -r), col, 1.2)
			view.draw_line(c + Vector2(-h, r), c + Vector2(h, r), col, 1.2)
			view.draw_line(c + Vector2(-h, -r), c + Vector2(h, r), col, 1.0)
			view.draw_line(c + Vector2(h, -r), c + Vector2(-h, r), col, 1.0)


## The battle's terrain as a field texture for the ground shader, one texel
## per cell (GroundLook.pack; null without rules or terrain).
func terrain_texture(rules: Variant) -> ImageTexture:
	if not rules is BattleRules:
		return null
	var r := rules as BattleRules
	if r == view._terrain_rules:
		return view._terrain_tex
	view._terrain_rules = r
	view._terrain_tex = null
	view._terrain_names = PackedStringArray()
	if r.width <= 0 or r.height <= 0 or r.terrain.size() < r.width * r.height:
		return null
	var cells := PackedInt32Array()
	cells.resize(r.width * r.height)
	var colors: Array[Color] = []
	for i in r.feature_ids.size():
		var blocks := i < r.f_impassable.size() and r.f_impassable[i] != 0
		colors.append(GroundLook.pack(r.feature_ids[i], view._terrain_color(r.feature_ids[i]), blocks))
	var seen := {}
	for i in cells.size():
		cells[i] = r.terrain[i]
		seen[cells[i]] = true
	view._terrain_tex = ImageTexture.create_from_image(ArtSet.ground_image(null, r.width, r.height, cells, r.feature_ids, colors))
	for i in r.feature_ids.size():
		if seen.has(i):
			view._terrain_names.append(r.feature_ids[i])
	return view._terrain_tex


## The height layers of `r`, built once per BattleRules (elevation is static, R7.1).
func _height_layers(r: BattleRules) -> Dictionary:
	if r != view._height_rules_built:
		view._height_rules_built = r
		view._height_cache = {
			"shade": ImageTexture.create_from_image(BattleHeight.shade_image(r)),
			"shadow": ImageTexture.create_from_image(BattleHeight.shadow_image(r)),
			"contours": BattleHeight.contour_segments(r),
			"faces": BattleHeight.cliff_faces(r),
			"cells": BattleHeight.raised_cells(r),
		}
	return view._height_cache


## The ground under the units: cast shadows, the top-face wash, cliff faces
## and contour lines, then the level labels when show_heights is set.
func draw_height_ground(font: Font, area: Rect2, k: float, r: BattleRules) -> void:
	var layers := _height_layers(r)
	view.draw_texture_rect(layers["shadow"], area, false)
	view.draw_texture_rect(layers["shade"], area, false)
	for f: Dictionary in layers["faces"]:
		var a := area.position + Vector2(f["x"], f["y"]) * k
		var b := a + Vector2(k, 0.0)
		var depth := BattleHeight.FACE_PX * float(f["drop"])
		view.draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(0.0, depth), a + Vector2(0.0, depth)]), MapMarks.color("height.face"))
	var seg: PackedVector2Array = layers["contours"]
	for i in range(0, seg.size(), 2):
		view.draw_line(area.position + seg[i] * k, area.position + seg[i + 1] * k, MapMarks.color("height.contour"), 1.0)
	if view.show_heights:
		for c: Dictionary in layers["cells"]:
			var at := area.position + (Vector2(c["x"], c["y"]) + Vector2(0.15, 0.6)) * k
			var label := "L%d" % int(c["level"])
			view.draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, MapMarks.color("label.outline"))
			view._say(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.TEXT)


## The high-ground pennant on a unit standing above level 0: a pole at its
## feet with a flag and the level as text (the text, not the flag, carries it).
func _draw_pennant(at: Vector2, sz: float, lvl: int, font: Font) -> void:
	var pole := at + Vector2(sz * 0.42, 0.0)
	var top := pole + Vector2(0.0, -sz * 0.62)
	view.draw_line(pole, top, ContextView.TEXT, 1.0)
	view.draw_colored_polygon(PackedVector2Array([top, top + Vector2(sz * 0.3, sz * 0.12), top + Vector2(0.0, sz * 0.24)]), MapMarks.color("pennant.flag"))
	var label := "L%d" % lvl
	view.draw_string_outline(font, top + Vector2(4.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, MapMarks.color("label.outline"))
	view._say(font, top + Vector2(4.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ContextView.TEXT)


## The battlefield's ground: the terrain and the country around it, shaded
## by the view's GroundLayer (without terrain, a flat colour on the view's
## backdrop), and raised ground. True when the terrain was drawn.
func draw_field(font: Font, area: Rect2, k: float) -> bool:
	var tex := terrain_texture(view._overlay.get("terrain"))
	if tex != null:
		# Drawn behind the view's canvas, so nothing here may cover it.
		view.field_fog.sync(_fog_now(), "%s %s" % [view._obs.get("engagement", -1), view._obs.get("perspective", "")], _fog_tick())
		view._ground.show_battle(tex, view.size, area.position, k, ContextView.BG, view.field_fog)
	else:
		view.draw_rect(Rect2(Vector2.ZERO, view.size), ContextView.BG)
		view.draw_rect(area, GroundLook.color("open", ContextView.GROUND))
		view.draw_rect(area.grow(1.0), MapMarks.color("field.edge"), false, 2.0)
	var hr := view._height_rules()
	if hr != null:
		draw_height_ground(font, area, k, hr)
	return tex != null


## The battle's tick at the moment of the turn being played; below 0 when none is.
func _fog_tick() -> float:
	var ticks: PackedInt64Array = view._play.get("ticks", PackedInt64Array())
	if ticks.is_empty():
		return -1.0
	var f := clampf(view._frame_f(), 0.0, ticks.size() - 1)
	return lerpf(ticks[floori(f)], ticks[ceili(f)], f - floorf(f))


## What the view's player knows of the ground now: the playback frame's fog
## while a turn plays, else the observation's.
func _fog_now() -> Dictionary:
	var frames: Array = view._play.get("fog", [])
	if not frames.is_empty():
		return frames[clampi(roundi(view._frame_f()), 0, frames.size() - 1)]
	return view._obs.get("fog", {}) if view._play.is_empty() else {}


## What lasts on the ground (ContextView.ongoing_items): runtime terrain
## and the weather, under everything else.
func draw_lasting_ground(area: Rect2, k: float, lasting: Dictionary) -> void:
	OngoingMarks.draw_ground(view, view.note, area.position, k, lasting["ground"])
	var wx: Dictionary = lasting["weather"]
	if not wx.is_empty():
		OngoingMarks.draw_weather(view, view.note, area.intersection(Rect2(Vector2.ZERO, view.size)), wx,
			view.weather_colors.get(String(wx["id"]), MapMarks.color("weather.default")))


## The lasting fields under the squads (they animate).
func draw_fields(area: Rect2, k: float, lasting: Dictionary, pulse: float) -> void:
	if not (lasting["effects"] as Array).is_empty():
		view._animating = true
		OngoingMarks.draw_fields(view, view.note, area.position, k, lasting["effects"], pulse,
			fmod(view.anim_seconds() / 2.0, 1.0), view.compact)


## Every shown squad (`pos`: squad ID -> its centre in view pixels), with
## the reaction mark of a reactable one and the sign on a blocked one (now, or
## by the forecast of the orders drafted). Returns squad ID -> drawn radius.
func draw_squads(font: Font, area: Rect2, k: float, pos: Dictionary, selected: Array, playing: bool) -> Dictionary:
	var reactable: Dictionary = view._overlay.get("reactable", {})
	var inspected: int = view._overlay.get("inspected", -1)
	var will_block: PackedInt64Array = view._overlay.get("blocked", PackedInt64Array())
	var radii := {}
	for d: Dictionary in view._shown:
		var id: int = d["id"]
		var c: Vector2 = pos[id]
		var hovered := id == view._hover_squad and not playing
		var r := draw_squad(d, area, k, font, selected.has(id), hovered or id == inspected)
		radii[id] = r
		if int(d.get("activity", -1)) == BattleActivity.Squad.BLOCKED or (not playing and will_block.has(id)):
			_blocked_sign(c + Vector2(0, -r - 14.0))
		if reactable.has(id) and not view.compact:
			var q: String = reactable[id]
			var mark := "!" if q.is_empty() else ReactionRadial.glyph(q)
			view.draw_arc(c, r + 7.0, 0, TAU, 20, ContextView.SELECT, 1.5)
			view._say(font, c + Vector2(r + 6, -r - 4), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ContextView.SELECT)
			view._marks.append({"kind": StatusMarks.REACTION, "rect": Rect2(c + Vector2(r + 5, -r - 18), Vector2(16, 20)), "own": true})
	return radii


## The blocked sign: a red disc with a white bar, no way through.
func _blocked_sign(at: Vector2) -> void:
	var s := 5.0 if view.compact else 8.0
	view.draw_circle(at, s + 1.5, MapMarks.color("bar.back"))
	view.draw_circle(at, s, MapMarks.color("blocked.sign"))
	view.draw_rect(Rect2(at - Vector2(s * 0.65, s * 0.2), Vector2(s * 1.3, s * 0.4)), MapMarks.color("blocked.bar"))
	view._marks.append({"kind": StatusMarks.BLOCKED, "rect": Rect2(at - Vector2(s, s), Vector2(s, s) * 2.0).grow(2.0), "own": true})


## What lasts over the squads: effect rings, melee, readying and arriving.
func draw_lasting_over(font: Font, area: Rect2, k: float, lasting: Dictionary, pulse: float) -> void:
	OngoingMarks.draw_rings(view, view.note, font, area.position, k, lasting["effects"], pulse)
	OngoingMarks.draw_melee(view, view.note, area.position, k, lasting["melee"])
	if not (lasting["readying"] as Array).is_empty():
		view._animating = true
		OngoingMarks.draw_readying(view, view.note, area.position, k, lasting["readying"], pulse)
	if not (lasting["arriving"] as Array).is_empty():
		view._animating = true
		var names := {}
		for sq: Dictionary in view._obs.get("squads", []):
			names[int(sq["id"])] = String(sq.get("name", ""))
		OngoingMarks.draw_arriving(view, view.note, area.position, k, lasting["arriving"], names, pulse)


## Seconds a tick of the battle shown lasts.
func _tick_s() -> float:
	var r: Variant = view._overlay.get("terrain", view._play.get("rules"))
	return 1.0 / (r as BattleRules).tps if r is BattleRules else 1.0 / Timing.BEATS_PER_S
