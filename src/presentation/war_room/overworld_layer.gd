class_name OverworldLayer
extends RefCounted
## The overworld drawn by a ContextView (sw-4upn.15): hexes, ground, sites,
## plates, routes and the walkers on them.
##
## Presentation only, like JudgementLayer: it reads the state its ContextView
## owns and draws onto that view's canvas, at the point in the draw order
## ContextView._draw picks (layers interleave, so they share one canvas item).

## The view it draws for (its state, camera and canvas).
var view: ContextView


func _init(v: ContextView) -> void:
	view = v


func draw_overworld() -> void:
	if view._width == 0:
		return
	var o := view._origin()
	var s := view._hex_size()
	var k := s / 1000.0  # px per thousandth of the radius (HexLayout units)
	var plots: Dictionary = view._obs.get("plots", {})
	var production: Dictionary = view._obs.get("production", {})
	var play: Dictionary = view._extra.get("play", {})
	var t: float = view._extra.get("t", 1.0)
	var reach: Dictionary = {} if not play.is_empty() else view._extra.get("reach", {})
	var font := view.get_theme_default_font()
	var fs := int(clampf(s * 0.42, 9.0, 16.0))
	var road: Dictionary = HexLayout.table().get("road", ContextView.NO_LAYOUT)
	var half_w := maxf(float(road.get("half_width", 110)) * k, 1.0)
	var in_view := view._plots_in_view()
	for p in in_view:
		var c := o + view._centre(p)
		var known := plots.has(p)
		var shade := 1.0
		if known and not plots[p]["visible"]:
			shade *= 0.55
		# With a commander selected, what it can't reach this turn is dimmed.
		if not reach.is_empty() and not reach.has(p):
			shade *= 0.65
		var pts := view._hex_points(c, s * 0.97)
		var lay: Dictionary = view._layouts.get(p, ContextView.NO_LAYOUT)
		_draw_ground(lay, c, s, pts, shade)
		if not lay.is_empty():
			for path: Array in lay["paths"]:
				var col := ContextView._shaded(view._info_of(path[0])["color"], shade)
				for side: int in path[1]:
					view.draw_line(c, c + view._sides[side] * (HexLayout.APOTHEM * k), col, half_w * 2.0)
				view.draw_circle(c, half_w * (1.0 if not (path[1] as PackedInt32Array).is_empty() else 1.6), col)
			_draw_sites(plots[p], lay, c, s, k, shade, production, font, fs)
		if reach.has(p):
			view.draw_colored_polygon(pts, ContextView.REACH)
			if s >= 20.0:
				view.draw_string(font, c + Vector2(-s * 0.5, s * 0.62), str(reach[p]), HORIZONTAL_ALIGNMENT_CENTER, s, maxi(fs - 3, 8), Color(1, 1, 1, 0.6))
		pts.append(pts[0])
		view.draw_polyline(pts, ContextView.LINE, 1.0)
		if view._battles.has(p):
			view.draw_arc(c, s * 0.62, 0, TAU, 24, ContextView.BATTLE, 3.0)
		if p == view._selected_plot:
			view.draw_polyline(pts, ContextView.SELECT, 2.5)
		if p == view._hover_plot:
			view.draw_polyline(pts, Color(1, 1, 1, 0.5), 1.5)
	# Labels after every hex, so the next row's ground never covers them:
	# at most one plate per hex (GDD 04 §4.8 detail bands).
	for p in in_view:
		if not view._layouts.has(p):
			continue
		var c := o + view._centre(p)
		_draw_site_plate(p, plots[p], view._layouts[p], c, s, font, fs)
	# Glance summaries after every hex: a label under a battle hex would be
	# painted over by the next row's fill (sw-1jy.5).
	for p: int in view._battles:
		var c := o + view._centre(p)
		if c.x < -s * 2 or c.y < -s * 2 or c.x > view.size.x + s * 2 or c.y > view.size.y + s * 2:
			continue
		_draw_battle_summary(c, s, font, fs, view._battles[p])
	if play.is_empty():
		for cmd: Dictionary in view._obs.get("commanders", []):
			var route: PackedInt64Array = view._routes.get(cmd["id"], PackedInt64Array())
			var prev := o + view._centre(cmd["plot"])
			for i in route.size():
				var nxt := o + view._centre(route[i])
				view.draw_dashed_line(prev, nxt, ContextView.SELECT, 2.0, 6.0)
				if i < route.size() - 1:
					view.draw_circle(nxt, 2.5, ContextView.SELECT)
				prev = nxt
			if not route.is_empty():
				view.draw_arc(prev, s * 0.2, 0, TAU, 12, ContextView.SELECT, 2.0)
		_draw_route_preview(o, s, font, fs)
	# Movers stand in their hex's lane (HexLayout.lane): along the lower
	# edge, or on the road. Up to the lane's size, then "+n".
	var rt := view._token_radius(k)
	var badges := s >= view._rings_from
	# Garrisons (squares) and caravans (diamonds, with their destination):
	# squads without a commander (sw-ip8.7).
	var det_play: Dictionary = play.get("detachments", {})
	for det: Dictionary in view._obs.get("detachments", []):
		var walking: bool = det_play.has(det["id"])
		var c: Vector2
		if walking:
			c = o + along(det_play[det["id"]], t)
		else:
			var slot: int = view._lane_det.get(det["id"], -1)
			if slot < 0:
				continue
			c = o + view._lane_point(det["plot"], slot, k)
		var col: Color = TeamPalette.color(det["player"], ContextView.TEXT)
		var h := rt * 0.8
		if det.get("convoy", false) or walking:
			view.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h * 1.3), c + Vector2(h * 1.3, 0), c + Vector2(0, h * 1.3), c + Vector2(-h * 1.3, 0)]), col)
			var dest := int(det.get("dest_plot", -1))
			var to_cmd := int(det.get("dest_commander", -1))
			if dest < 0 and to_cmd >= 0:
				for cmd: Dictionary in view._obs.get("commanders", []):
					if cmd["id"] == to_cmd:
						dest = cmd["plot"]
			var steered: PackedInt64Array = view._convoy_routes.get(det["id"], PackedInt64Array())
			if not steered.is_empty() and play.is_empty():
				var prev := c
				for q in steered:
					var nxt := o + view._centre(q)
					view.draw_dashed_line(prev, nxt, Color(col, 0.75) if det["id"] != view._selected_det else ContextView.SELECT, 1.5, 4.0)
					prev = nxt
			elif dest >= 0 and play.is_empty():
				view.draw_dashed_line(c, o + view._centre(dest), Color(col, 0.6), 1.5, 4.0)
		else:
			view.draw_rect(Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0), col)
		view.draw_rect(Rect2(c - Vector2(h, h), Vector2(h, h) * 2.0), ContextView.BG, false, 1.0)
		if det["id"] == view._selected_det:
			view.draw_arc(c, h * 1.9, 0, TAU, 20, ContextView.SELECT, 2.5)
		var n := (det.get("squads", []) as Array).size()
		if n > 0 and badges:
			view.draw_string(font, c + Vector2(h + 2, h), "P%d %d" % [int(det["player"]), n], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 3, 8), ContextView.TEXT)
	# Walkers that are gone when the turn ends (a convoy that reached its
	# commander) are still seen walking there.
	for g: Dictionary in play.get("gone", []):
		var at := o + along(g["walk"], t)
		var col: Color = TeamPalette.color(g["player"], ContextView.TEXT)
		if g.get("convoy", true):
			var h := rt * 0.8
			view.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h * 1.3), at + Vector2(h * 1.3, 0), at + Vector2(0, h * 1.3), at + Vector2(-h * 1.3, 0)]), col)
		else:
			view.draw_circle(at, rt, Color(col, 0.6))
	var cmd_play: Dictionary = play.get("commanders", {})
	for cmd: Dictionary in view._obs.get("commanders", []):
		var c: Vector2
		if cmd_play.has(cmd["id"]):
			c = o + along(cmd_play[cmd["id"]], t)
		else:
			var slot: int = view._lane_cmd.get(cmd["id"], -1)
			if slot < 0:
				continue
			c = o + view._lane_point(cmd["plot"], slot, k)
		var r := rt
		var pc: Color = TeamPalette.color(cmd["player"], ContextView.TEXT)
		view.draw_circle(c, r, pc)
		var face := _commander_icon(cmd)
		if face != null:
			view.draw_circle(c, r * 0.86, ContextView.BG)
			view.draw_texture_rect(face, Rect2(c - Vector2(r, r) * 0.95, Vector2(r, r) * 1.9), false)
		if cmd["id"] == view._selected:
			view.draw_arc(c, r + 3.0, 0, TAU, 20, ContextView.SELECT, 2.5)
		if not badges:
			continue
		var bf := maxi(int(r * 0.9), 8)
		var br := maxf(bf * 0.55, 4.0)
		var pb := c + Vector2(r * 0.9, -r * 0.8)  # side number: identity without colour (sw-ijp.5)
		view.draw_circle(pb, br, pc)
		view.draw_string(font, pb + Vector2(-bf * 0.5, bf * 0.35), str(cmd["player"]), HORIZONTAL_ALIGNMENT_CENTER, bf, bf, ContextView.BG)
		if cmd.has("army"):  # own and allied: squads besides the commander's own
			var n := (cmd["army"] as Array).filter(func(q: Dictionary) -> bool: return not q.get("own", false)).size()
			var b := c + Vector2(r * 0.85, r * 0.75)
			view.draw_circle(b, br, pc)
			view.draw_string(font, b + Vector2(-bf * 0.5, bf * 0.35), str(n), HORIZONTAL_ALIGNMENT_CENTER, bf, bf, ContextView.BG)
	# More movers than the lane holds: "+n" after the last token.
	for p: int in view._lane_more:
		var lay: Dictionary = view._layouts.get(p, ContextView.NO_LAYOUT)
		var lane: Array = lay["lay"]["lane"] if not lay.is_empty() else HexLayout.lane(PackedInt32Array())
		var at := o + view._lane_point(p, lane.size() - 1, k) + Vector2(rt + 2.0, rt * 0.5)
		view.draw_string(font, at, "+%d" % view._lane_more[p], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 2, 8), ContextView.TEXT)


## A known hex's ground: the ground feature with the highest draw_order
## (its tile art, else its colour); an unknown hex is fog.
func _draw_ground(lay: Dictionary, c: Vector2, s: float, pts: PackedVector2Array, shade: float) -> void:
	if lay.is_empty():
		view.draw_colored_polygon(pts, ContextView.FOG)
		return
	var g: int = lay["ground"]
	if g < 0:
		view.draw_colored_polygon(pts, ContextView._shaded(ContextView.GROUND, shade))
		return
	var id := view._names[g]
	if view.art != null and view.art.has_art(id, "tile"):
		var tile := view.art.texture(id, "tile")
		if view.art.shaped(id, "tile"):  # a pre-cut hex: drawn over the hex's box
			view.draw_colored_polygon(pts, ContextView.FOG)
			view.draw_texture_rect(tile, Rect2(c - Vector2(sqrt(3.0) * s, 2.0 * s) * 0.5, Vector2(sqrt(3.0) * s, 2.0 * s)), false, Color(shade, shade, shade))
		else:
			var uvs := PackedVector2Array()
			for q in pts:
				uvs.append((q - c) / (s * 2.0) + Vector2(0.5, 0.5))
			view.draw_colored_polygon(pts, Color(shade, shade, shade), uvs, tile)
		return
	view.draw_colored_polygon(pts, ContextView._shaded(view._info_of(g)["color"], shade))


## A hex's sites by detail band (GDD 04 §4.8): below _glyph_below one glyph
## (its first site and a count); from it every site in its slot; from
## _rings_from with owner rings and progress pips. Below _rings_from the
## hex carries one owner mark.
func _draw_sites(entry: Dictionary, lay: Dictionary, c: Vector2, s: float, k: float, shade: float,
		production: Dictionary, font: Font, fs: int) -> void:
	var sites: PackedInt32Array = lay["sites"]
	var feats: Array = entry["features"]
	if not sites.is_empty():
		var hl: Dictionary = lay["lay"]
		var order: PackedInt32Array = hl["order"]
		if s < view._glyph_below:
			var r := maxf(s * 0.38, 3.0)
			_draw_site(feats[sites[order[0]]], c, r, shade)
			for i: int in sites:
				_site_mark(int(feats[i]["id"]), c, r)
			if sites.size() > 1 and s >= 12.0:
				view.draw_string(font, c + Vector2(r * 0.6, r * 1.6), str(sites.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ContextView.TEXT)
		else:
			var r := maxf(float(hl["radius"]) * k, 3.0)
			var points: Array = hl["points"]
			for i in order:
				var f: Dictionary = feats[sites[i]]
				var at := c + Vector2(points[i]) * k
				_draw_site(f, at, r, shade)
				_site_mark(int(f["id"]), at, r)
				if s >= view._rings_from:
					var owner := int(f.get("owner", 0))
					if owner > 0:
						_owner_ring(at, r + 1.5, owner)
					if production.has(f["id"]):
						_progress_pip(f, production[f["id"]], at + Vector2(r * 0.8, -r * 0.8), maxf(r * 0.32, 3.0))
			if int(hl["overflow"]) > 0:
				var last := c + Vector2(points[order[order.size() - 1]]) * k
				view.draw_string(font, last + Vector2(r, r), "+%d" % int(hl["overflow"]), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 3, 8), ContextView.TEXT)
	if s < view._rings_from:
		var owner := _plot_owner(entry)
		if owner > 0:
			_owner_mark(c + Vector2(s * 0.48, -s * 0.42), maxf(s * 0.12, 2.5), owner)


## One site: its icon art, else its tile art, else a disc of its colour.
func _draw_site(f: Dictionary, at: Vector2, r: float, shade: float) -> void:
	var tmpl := int(f["tmpl"])
	var id := view._names[tmpl] if tmpl >= 0 and tmpl < view._names.size() else ""
	var tint := Color(shade, shade, shade)
	if view.art != null and not id.is_empty():
		var field := "icon" if view.art.has_art(id, "icon") else ("tile" if view.art.has_art(id, "tile") else "")
		if not field.is_empty():
			view.draw_circle(at, r, ContextView.BG)
			view.draw_texture_rect(view.art.texture(id, field), Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, tint)
			return
	view.draw_circle(at, r, ContextView._shaded(view._info_of(tmpl)["color"], shade))
	view.draw_arc(at, r, 0, TAU, 16, ContextView.BG, 1.0)


## The selected site gets the selection ring; the hovered one a pale ring.
func _site_mark(fid: int, at: Vector2, r: float) -> void:
	if fid == view._selected_feature:
		view.draw_arc(at, r + 4.0, 0, TAU, 24, ContextView.SELECT, 2.5)
	elif fid == view._hover_feature:
		view.draw_arc(at, r + 3.5, 0, TAU, 24, Color(1, 1, 1, 0.7), 1.5)


## A site's owner: a ring of the side's colour; side 2 a square, so sides
## differ without colour (sw-ijp.5).
func _owner_ring(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, ContextView.TEXT)
	if owner == 2:
		view.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc, false, 2.0)
	else:
		view.draw_arc(at, r, 0, TAU, 20, oc, 2.0)


## A hex's owner mark (coarse bands): a dot, a square for side 2.
func _owner_mark(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, ContextView.TEXT)
	if owner == 2:
		view.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc)
		view.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), ContextView.BG, false, 1.0)
	else:
		view.draw_circle(at, r, oc)
		view.draw_arc(at, r, 0, TAU, 12, ContextView.BG, 1.0)


## How far an own producing site is towards its next output: a pie.
func _progress_pip(f: Dictionary, prod: Dictionary, at: Vector2, r: float) -> void:
	var turns: Array = view._info_of(int(f["tmpl"]))["turns"]
	var opt := int(prod.get("output", 0))
	var whole: int = turns[opt] if opt >= 0 and opt < turns.size() else 1
	var frac := clampf(float(prod.get("progress", 0)) / float(maxi(whole, 1)), 0.0, 1.0)
	view.draw_circle(at, r, ContextView.BG)
	if frac > 0.0:
		view.draw_arc(at, r * 0.5, -PI / 2.0, -PI / 2.0 + TAU * frac, 12, ContextView.SELECT, r)
	view.draw_arc(at, r, 0, TAU, 12, ContextView.SELECT, 1.0)


## A hex's one label plate: every site's name on the hovered or selected
## hex; from _names_from the owned sites' names.
func _draw_site_plate(p: int, entry: Dictionary, lay: Dictionary, c: Vector2, s: float, font: Font, fs: int) -> void:
	var text := ""
	if p == view._hover_plot or p == view._selected_plot:
		text = lay["names"]
	elif s >= view._names_from:
		var owned := PackedStringArray()
		var feats: Array = entry["features"]
		for i: int in lay["sites"]:
			if int(feats[i].get("owner", 0)) > 0:
				owned.append(view._info_of(int(feats[i]["tmpl"]))["name"])
		text = " · ".join(owned)
	if text.is_empty():
		return
	var px := maxi(fs - 3, 9)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := c + Vector2(-w * 0.5 - 3.0, -s * 0.86)
	view.draw_rect(Rect2(at, Vector2(w + 6.0, px + 4.0)), Color(ContextView.BG, 0.8))
	view.draw_string(font, at + Vector2(3.0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ContextView.TEXT)


## The battle's glance summary under its hex (sw-1jy.5): the worst SIMPL
## band of the player's own squads as word + icon, and the backward-looking
## trend — never colour alone. A pure projection of show_overworld's extra
## "summaries" (OverworldSession.battle_summary).
func _draw_battle_summary(c: Vector2, s: float, font: Font, fs: int, eid: int) -> void:
	var sum: Dictionary = (view._extra.get("summaries", {}) as Dictionary).get(eid, {})
	if sum.is_empty():
		return
	var text := EventText.battle_summary(sum)
	var px := maxi(fs - 2, 9)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := c + Vector2(-w * 0.5 - 3.0, s * 0.95)
	at.x = clampf(at.x, 2.0, maxf(view.size.x - w - 8.0, 2.0))
	view.draw_rect(Rect2(at, Vector2(w + 6.0, px + 4.0)), Color(ContextView.BG, 0.85))
	view.draw_string(font, at + Vector2(3.0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ContextView.TEXT)


## The route the selected commander would take to the hovered hex, and what
## it costs of this turn's movement points.
func _draw_route_preview(o: Vector2, s: float, font: Font, fs: int) -> void:
	var preview: PackedInt64Array = view._extra.get("preview", PackedInt64Array())
	var to: int = view._extra.get("preview_to", -1)
	if to < 0 or to != view._hover_plot:
		return
	var at := o + view._centre(to)
	if preview.is_empty():
		view.draw_string(font, at + Vector2(s * 0.5, -s * 0.5), "no way there", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ContextView.BATTLE)
		return
	var from: int = view._extra.get("preview_from", -1)
	var prev := o + view._centre(from) if from >= 0 else o + view._centre(preview[0])
	for p in preview:
		var nxt := o + view._centre(p)
		view.draw_line(prev, nxt, ContextView.GHOST, 2.0)
		prev = nxt
	var cost: int = view._extra.get("preview_cost", 0)
	var budget: int = view._extra.get("budget", 0)
	var text := "%d of %d movement" % [cost, budget]
	if preview[preview.size() - 1] != to:
		view.draw_arc(prev, s * 0.25, 0, TAU, 12, ContextView.GHOST, 2.0)
		text = "out of reach this turn: stops at the ring (%d of %d)" % [cost, budget]
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var corner := at + Vector2(s * 0.5, -s * 0.5 - fs)
	corner.x = minf(corner.x, view.size.x - w - 10.0)
	view.draw_rect(Rect2(corner - Vector2(4, 2), Vector2(w + 8, fs + 6)), Color(ContextView.BG, 0.85))
	view.draw_string(font, corner + Vector2(0, fs), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ContextView.TEXT)


## Where a walker is at `t` (0..1) of the turn, relative to the origin.
## The turn stands for `span` movement points, and the walk enters
## plots[i] at times[i] points: it moves at the common speed and then
## waits where it stopped.
func along(walk: Dictionary, t: float) -> Vector2:
	var plots: Array = walk["plots"]
	var times: Array = walk["times"]
	if plots.is_empty():
		return Vector2.ZERO
	var at := clampf(t, 0.0, 1.0) * float((view._extra.get("play", {}) as Dictionary).get("span", 1))
	for i in range(1, plots.size()):
		if at < float(times[i]):
			var from := float(times[i - 1])
			return view._centre(plots[i - 1]).lerp(view._centre(plots[i]), (at - from) / maxf(float(times[i]) - from, 0.001))
	return view._centre(plots[plots.size() - 1])


func _plot_owner(entry: Dictionary) -> int:
	for f: Dictionary in entry["features"]:
		if int(f.get("owner", 0)) > 0:
			return int(f["owner"])
	return 0


func _commander_icon(cmd: Dictionary) -> Texture2D:
	var t := int(cmd.get("tmpl", -1))
	if view.art == null or t < 0 or t >= view.commander_ids.size():
		return null
	return view.art.texture(view.commander_ids[t])
