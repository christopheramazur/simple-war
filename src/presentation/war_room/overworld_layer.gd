class_name OverworldLayer
extends RefCounted
## The overworld drawn by a ContextView (sw-4upn.15): ground, roads, sites,
## name plates, routes and the forces on them.
##
## Presentation only, like JudgementLayer: it reads the state its ContextView
## owns (HexCamera, HexBoard, HexFog and the observation) and draws onto that
## view's canvas, at the point in the draw order ContextView._draw picks
## (layers interleave, so they share one canvas item).

## Brightness of a hex the selected mover can't reach this turn.
const OUT_OF_REACH: float = 0.65

## The view it draws for (its state, camera and canvas).
var view: ContextView

## The present draw's measures: the first hex's centre, a hex's radius and a
## thousandth of it (HexLayout units) in px, the font and its size.
var _o: Vector2 = Vector2.ZERO
var _s: float = 1.0
var _k: float = 0.001
var _font: Font
var _fs: int = 12
## What the viewer calls things (the observation's `names`).
var _commander_names: Dictionary = {}
var _place_names: Dictionary = {}
## Side k's unit vector on screen (HexLayout.side_dir), computed once.
var _sides: PackedVector2Array = PackedVector2Array()


func _init(v: ContextView) -> void:
	view = v
	for side in HexLayout.SIDES:
		_sides.append(HexLayout.side_dir(side))


func draw_overworld() -> void:
	_o = view.hex_camera.origin()
	_s = view.hex_camera.hex_size()
	_k = _s / 1000.0
	_font = view.get_theme_default_font()
	_fs = int(clampf(_s * 0.42, 9.0, 16.0))
	var names: Dictionary = view._obs.get("names", {})
	_commander_names = names.get("commanders", {})
	_place_names = names.get("places", {})
	view._ground.show_hexes(view.hex_board.ground_field(), view.hex_fog.field(), view.size, _o, _s, not view._reach.is_empty(), ContextView.BG)
	var in_view := view.hex_camera.in_view()
	for p in in_view:
		_draw_hex(p)
	# Labels after every hex, so the next row's ground never covers them:
	# at most one plate per hex (GDD 04 §4.8 detail bands).
	for p in in_view:
		_draw_site_plate(p)
	# Glance summaries after every hex: a label under a battle hex would be
	# painted over by the next row's fill (sw-1jy.5).
	for p: int in view._battles:
		_draw_battle_summary(p)
	_draw_routes()
	_draw_route_preview()
	_draw_forces()


## Plot p's centre in the view.
func _at(p: int) -> Vector2:
	return _o + view.hex_camera.centre(p)


# --- hexes ------------------------------------------------------------------------

func _draw_hex(p: int) -> void:
	var c := _at(p)
	var lay := view.hex_board.layout(p)
	if not lay.is_empty():
		var shade := view.hex_fog.shade(p)
		if not view._reach.is_empty() and not view._reach.has(p):
			shade *= OUT_OF_REACH
		_draw_paths(lay, c, shade)
		_draw_sites(view.hex_board.known(p), lay, c, shade)
	if view._battles.has(p):
		view.draw_arc(c, _s * 0.62, 0, TAU, 24, ContextView.BATTLE, 3.0)
	if p == view._selected_plot:
		view.draw_polyline(_outline(c), ContextView.SELECT, 3.0, true)
	if p == view._hover_plot:
		view.draw_polyline(_outline(c), Color(1, 1, 1, 0.75), 2.0, true)


func _outline(c: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 7:
		var a := deg_to_rad(60.0 * i - 30.0)
		pts.append(c + Vector2(cos(a), sin(a)) * (_s - 1.5))
	return pts


## A hex's roads: a dark verge under a pale track, so a road reads on any
## ground.
func _draw_paths(lay: Dictionary, c: Vector2, shade: float) -> void:
	var road: Dictionary = HexLayout.table().get("road", HexBoard.NO_LAYOUT)
	var half_w := maxf(float(road.get("half_width", 110)) * _k, 1.0)
	for path: Array in lay["paths"]:
		var sides: PackedInt32Array = path[1]
		var col := ContextView._shaded(view.hex_board.info_of(path[0])["color"], shade).lightened(0.12)
		var end_r := half_w * (0.72 if not sides.is_empty() else 1.4)
		for verge: bool in [true, false]:
			var w := half_w * (2.0 if verge else 1.35)
			var pc := Color(0.08, 0.07, 0.05, 0.5 * shade) if verge else col
			for side in sides:
				view.draw_line(c, c + _sides[side] * (HexLayout.APOTHEM * _k), pc, w)
			view.draw_circle(c, end_r * (1.35 if verge else 1.0), pc)


## A hex's sites by detail band (GDD 04 §4.8): below the glyph band one glyph
## (its first site and a count); from it every site in its slot; from the
## ring band with owner rings and progress pips. Below that band the hex
## carries one owner mark.
func _draw_sites(entry: Dictionary, lay: Dictionary, c: Vector2, shade: float) -> void:
	var board := view.hex_board
	var sites: PackedInt32Array = lay["sites"]
	var feats: Array = entry["features"]
	if not sites.is_empty():
		var hl: Dictionary = lay["lay"]
		var order: PackedInt32Array = hl["order"]
		if _s < board.glyph_below:
			var r := maxf(_s * 0.38, 3.0)
			_draw_site(feats[sites[order[0]]], c, r, shade)
			for i: int in sites:
				_site_mark(int(feats[i]["id"]), c, r)
			if sites.size() > 1 and _s >= 12.0:
				view._say(_font, c + Vector2(r * 0.6, r * 1.6), str(sites.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ContextView.TEXT)
		else:
			var production: Dictionary = view._obs.get("production", {})
			var r := HexBoard.site_radius(lay, _k)
			var points: Array = hl["points"]
			for i in order:
				var f: Dictionary = feats[sites[i]]
				var at := c + Vector2(points[i]) * _k
				_draw_site(f, at, r, shade)
				_site_mark(int(f["id"]), at, r)
				if _s >= board.rings_from:
					var owner := int(f.get("owner", 0))
					if owner > 0:
						_owner_ring(at, r + 1.5, owner)
					if production.has(f["id"]):
						_progress_pip(f, production[f["id"]], at + Vector2(r * 0.8, -r * 0.8), maxf(r * 0.32, 3.0))
			if int(hl["overflow"]) > 0:
				var last := c + Vector2(points[order[order.size() - 1]]) * _k
				view._say(_font, last + Vector2(r, r), "+%d" % int(hl["overflow"]), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(_fs - 3, 8), ContextView.TEXT)
	if _s < board.rings_from:
		var owner := _plot_owner(entry)
		if owner > 0:
			_owner_mark(c + Vector2(_s * 0.48, -_s * 0.42), maxf(_s * 0.12, 2.5), owner)


## One site: its symbol on a disc of its colour (MapGlyphs); a site the look
## table does not know keeps its package's icon or tile art.
func _draw_site(f: Dictionary, at: Vector2, r: float, shade: float) -> void:
	var tmpl := int(f["tmpl"])
	var id := view.hex_board.name_of(tmpl)
	var what := MapGlyphs.kind(id)
	MapGlyphs.draw(view, what, at, r, view.hex_board.info_of(tmpl)["color"], shade)
	if what.is_empty() and view.art != null and not id.is_empty():
		var field := "icon" if view.art.has_art(id, "icon") else ("tile" if view.art.has_art(id, "tile") else "")
		if not field.is_empty():
			view.draw_texture_rect(view.art.texture(id, field), Rect2(at - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), false, Color(shade, shade, shade))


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
	var turns: Array = view.hex_board.info_of(int(f["tmpl"]))["turns"]
	var opt := int(prod.get("output", 0))
	var whole: int = turns[opt] if opt >= 0 and opt < turns.size() else 1
	var frac := clampf(float(prod.get("progress", 0)) / float(maxi(whole, 1)), 0.0, 1.0)
	view.draw_circle(at, r, ContextView.BG)
	if frac > 0.0:
		view.draw_arc(at, r * 0.5, -PI / 2.0, -PI / 2.0 + TAU * frac, 12, ContextView.SELECT, r)
	view.draw_arc(at, r, 0, TAU, 12, ContextView.SELECT, 1.0)


func _plot_owner(entry: Dictionary) -> int:
	for f: Dictionary in entry["features"]:
		if int(f.get("owner", 0)) > 0:
			return int(f["owner"])
	return 0


## A hex's one label. The hovered or selected hex: the place's name and every
## site on it. From the name band every known place's name, as a map has them.
func _draw_site_plate(p: int) -> void:
	var lay := view.hex_board.layout(p)
	if lay.is_empty():
		return
	var place: String = _place_names.get(p, "")
	var at := _at(p) + Vector2(0.0, -_s * 0.86)
	if p == view._hover_plot or p == view._selected_plot:
		var sites: String = lay["names"]
		var text := place + (": " if not place.is_empty() and not sites.is_empty() else "") + sites
		if not text.is_empty():
			_plate(text, at, maxi(_fs - 2, 10), 0.8)
	elif _s >= view.hex_board.names_from and not place.is_empty():
		var px := maxi(_fs - 2, 10)
		var known := view.hex_fog.clarity(p)
		view._say(_font, at + Vector2(-_s, px), place, HORIZONTAL_ALIGNMENT_CENTER, _s * 2.0, px, Color(ContextView.TEXT, lerpf(0.6, 0.95, known)))


## A line of text on a dark plate, its top edge centred on `at`; kept inside
## the view's sides when `inside`.
func _plate(text: String, at: Vector2, px: int, dark: float, inside: bool = false) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x := at.x - w * 0.5 - 3.0
	if inside:
		x = clampf(x, 2.0, maxf(view.size.x - w - 8.0, 2.0))
	view.draw_rect(Rect2(x, at.y, w + 6.0, px + 4.0), Color(ContextView.BG, dark))
	view._say(_font, Vector2(x + 3.0, at.y + px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ContextView.TEXT)


## The battle's glance summary under its hex (sw-1jy.5): the worst SIMPL
## band of the player's own squads as word + icon, and the backward-looking
## trend — never colour alone. A pure projection of show_overworld's extra
## "summaries" (OverworldSession.battle_summary).
func _draw_battle_summary(p: int) -> void:
	var sum: Dictionary = (view._extra.get("summaries", {}) as Dictionary).get(view._battles[p], {})
	var c := _at(p)
	if not sum.is_empty() and Rect2(Vector2.ZERO, view.size).grow(_s * 2.0).has_point(c):
		_plate(EventText.battle_summary(sum), c + Vector2(0.0, _s * 0.95), maxi(_fs - 2, 9), 0.85, true)


# --- routes -----------------------------------------------------------------------

## The routes the player's commanders have been given.
func _draw_routes() -> void:
	for cmd: Dictionary in view._obs.get("commanders", []):
		var route: PackedInt64Array = view._routes.get(cmd["id"], PackedInt64Array())
		var prev := _at(int(cmd["plot"]))
		for i in route.size():
			var nxt := _at(route[i])
			view.draw_dashed_line(prev, nxt, ContextView.SELECT, 2.0, 6.0)
			if i < route.size() - 1:
				view.draw_circle(nxt, 2.5, ContextView.SELECT)
			prev = nxt
		if not route.is_empty():
			view.draw_arc(prev, _s * 0.2, 0, TAU, 12, ContextView.SELECT, 2.0)


## Where a caravan is going: its steered route, else a line to where or whom
## it is bound for.
func _draw_errand(det: Dictionary, c: Vector2, col: Color) -> void:
	var steered: PackedInt64Array = view._convoy_routes.get(det["id"], PackedInt64Array())
	if not steered.is_empty():
		var prev := c
		for q in steered:
			var nxt := _at(q)
			view.draw_dashed_line(prev, nxt, Color(col, 0.75) if det["id"] != view._selected_det else ContextView.SELECT, 1.5, 4.0)
			prev = nxt
		return
	var dest := int(det.get("dest_plot", -1))
	var to_cmd := int(det.get("dest_commander", -1))
	if dest < 0 and to_cmd >= 0:
		for cmd: Dictionary in view._obs.get("commanders", []):
			if int(cmd["id"]) == to_cmd:
				dest = int(cmd["plot"])
	if dest >= 0:
		view.draw_dashed_line(c, _at(dest), Color(col, 0.6), 1.5, 4.0)


## The route the selected commander would take to the hovered hex, and what
## it costs of this turn's movement points.
func _draw_route_preview() -> void:
	var preview: PackedInt64Array = view._extra.get("preview", PackedInt64Array())
	var to: int = view._extra.get("preview_to", -1)
	if to < 0 or to != view._hover_plot:
		return
	var at := _at(to)
	if preview.is_empty():
		view._say(_font, at + Vector2(_s * 0.5, -_s * 0.5), view.tr("map.route.none"), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, ContextView.BATTLE)
		return
	var from: int = view._extra.get("preview_from", -1)
	var prev := _at(from if from >= 0 else preview[0])
	for p in preview:
		var nxt := _at(p)
		view.draw_line(prev, nxt, ContextView.GHOST, 2.0)
		prev = nxt
	var cost: int = view._extra.get("preview_cost", 0)
	var budget: int = view._extra.get("budget", 0)
	var text := view.tr("map.route.cost").format({"cost": cost, "budget": budget})
	if preview[preview.size() - 1] != to:
		view.draw_arc(prev, _s * 0.25, 0, TAU, 12, ContextView.GHOST, 2.0)
		text = view.tr("map.route.beyond").format({"cost": cost, "budget": budget})
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x
	var corner := at + Vector2(_s * 0.5, -_s * 0.5 - _fs)
	corner.x = minf(corner.x, view.size.x - w - 10.0)
	view.draw_rect(Rect2(corner - Vector2(4, 2), Vector2(w + 8, _fs + 6)), Color(ContextView.BG, 0.85))
	view._say(_font, corner + Vector2(0, _fs), text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, ContextView.TEXT)


# --- forces -----------------------------------------------------------------------

## Every force known: where hostile ones were last seen, the ones standing in
## their hex's lane (HexBoard; up to its size, then "+n"), and over them the
## ones between two hexes.
func _draw_forces() -> void:
	var board := view.hex_board
	for con: Dictionary in view._obs.get("contacts", []):
		if board.slot(con["kind"], int(con["id"])) >= 0:
			_draw_contact(con, _stand(con["kind"], con), board.token_radius(int(con["plot"]), _k))
	for det: Dictionary in view._obs.get("detachments", []):
		if board.slot("band", int(det["id"])) >= 0:
			var c := _stand("band", det)
			if det.get("convoy", false):
				_draw_errand(det, c, TeamPalette.color(int(det["player"]), ContextView.TEXT))
			_draw_band(det, c, board.token_radius(int(det["plot"]), _k))
	for cmd: Dictionary in view._obs.get("commanders", []):
		if board.slot("commander", int(cmd["id"])) >= 0:
			_draw_commander(cmd, _stand("commander", cmd), board.token_radius(int(cmd["plot"]), _k))
	for w: Dictionary in view._extra.get("walkers", []):
		var at := _o + board.walker_point(w, view.hex_camera, _k)
		if w["kind"] == "commander":
			_draw_commander(w["record"], at, board.walker_radius(w, _k), float(w["alpha"]))
		else:
			_draw_band(w["record"], at, board.walker_radius(w, _k), float(w["alpha"]))
	for p: int in board.more:
		var rt := board.token_radius(p, _k)
		var last := board.lane(p).size() - 1
		view._say(_font, _at(p) + board.lane_point(p, last, _k) + Vector2(rt + 2.0, rt * 0.5), "+%d" % board.more[p],
			HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(_fs - 2, 8), ContextView.TEXT)


## Where a force stands: its slot in its hex's lane.
func _stand(kind: String, record: Dictionary) -> Vector2:
	var p := int(record["plot"])
	return _at(p) + view.hex_board.lane_point(p, view.hex_board.slot(kind, int(record["id"])), _k)


func _draw_commander(cmd: Dictionary, c: Vector2, r: float, alpha: float = 1.0) -> void:
	var player := int(cmd["player"])
	var pc: Color = TeamPalette.color(player, ContextView.TEXT)
	view._draw_plate(c, r, pc, player, alpha)
	var face := _commander_icon(cmd)
	if face != null:
		view.draw_texture_rect(face, Rect2(c - Vector2(r, r) * 0.78, Vector2(r, r) * 1.56), false, Color(1, 1, 1, alpha))
	else:
		_draw_chevrons(c, r * 0.42, alpha)
	if int(cmd["id"]) == view._selected:
		view.draw_arc(c, r + 5.0, 0, TAU, 32, ContextView.SELECT, 3.0, true)
	if _s < view.hex_board.rings_from:
		return
	_badge(c + Vector2(r * 1.05, -r * 0.85), r, str(player), pc, alpha)  # identity without colour (sw-ijp.5)
	if _s >= view.hex_board.names_from:
		var px := maxi(_fs - 3, 9)
		view._say(_font, c + Vector2(-_s, r + px + 3.0), _commander_names.get(int(cmd["id"]), ""), HORIZONTAL_ALIGNMENT_CENTER, _s * 2.0, px,
			Color(pc.lightened(0.45), alpha))
	if cmd.has("army"):  # own and allied: squads besides the commander's own
		var n := (cmd["army"] as Array).filter(func(q: Dictionary) -> bool: return not q.get("own", false)).size()
		_badge(c + Vector2(r * 1.05, r * 0.85), r, str(n), pc, alpha)


## A garrison (a plate with a shield) or a caravan (a diamond).
func _draw_band(det: Dictionary, c: Vector2, r: float, alpha: float = 1.0) -> void:
	var player := int(det["player"])
	var col: Color = TeamPalette.color(player, ContextView.TEXT)
	var h := r * 0.8
	if det.get("convoy", false):
		_draw_diamond(c, h * 1.3 + 2.0, Color(ContextView.BG, alpha))
		_draw_diamond(c, h * 1.3, Color(col, alpha))
	else:
		view._draw_plate(c, h, col, player, alpha)
		_draw_shield(c, h * 0.5, alpha)
	if int(det["id"]) == view._selected_det:
		view.draw_arc(c, h * 1.9, 0, TAU, 20, ContextView.SELECT, 2.5)
	if _s < view.hex_board.rings_from:
		return
	_badge(c + Vector2(r * 1.05, -r * 0.85), r, str(player), col, alpha)
	var n := (det.get("squads", []) as Array).size()
	if n > 0:
		_badge(c + Vector2(r * 1.05, r * 0.85), r, str(n), col, alpha)


## Where a hostile force was last seen (OverworldContacts): an open, broken
## ring in its side's colour that pales as the sighting gets old, and how many
## turns ago that was. It is not there for certain, so it never looks like a
## token.
func _draw_contact(con: Dictionary, c: Vector2, r: float) -> void:
	var player := int(con["player"])
	var ago := maxi(int(view._obs.get("turn", 0)) - int(con["turn"]), 0)
	var col := Color(TeamPalette.color(player, ContextView.TEXT), maxf(0.95 - 0.18 * ago, 0.45))
	view.draw_circle(c, r, Color(ContextView.BG, 0.5))
	for i in 6:
		var a := TAU * i / 6.0 - 0.3
		view.draw_arc(c, r * 0.92, a, a + TAU / 6.0 * 0.62, 6, col, maxf(r * 0.16, 1.5), true)
	var px := maxi(int(r * 1.25), 8)
	view._say(_font, c + Vector2(-px * 0.5, px * 0.36), "?", HORIZONTAL_ALIGNMENT_CENTER, px, px, col)
	if _s < view.hex_board.rings_from:
		return
	_badge(c + Vector2(r * 1.05, -r * 0.85), r, str(player), Color(col, 1.0), col.a)
	if ago > 0:
		view._say(_font, c + Vector2(r * 0.85, r * 1.1), "-%d" % ago, HORIZONTAL_ALIGNMENT_LEFT, -1, clampi(int(r * 0.7), 9, 14), col)


## A small number on a disc at a token's edge.
func _badge(at: Vector2, r: float, text: String, col: Color, alpha: float) -> void:
	var px := clampi(int(r * 0.8), 9, 16)
	view.draw_circle(at, px * 0.6, Color(col, alpha))
	view._say(_font, at + Vector2(-px * 0.5, px * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, px, px, Color(ContextView.BG, alpha))


func _draw_diamond(c: Vector2, h: float, col: Color) -> void:
	view.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h), c + Vector2(h, 0), c + Vector2(0, h), c + Vector2(-h, 0)]), col)


## A garrison's mark: a shield.
func _draw_shield(c: Vector2, u: float, alpha: float = 1.0) -> void:
	view.draw_colored_polygon(PackedVector2Array([c + Vector2(-u, -u), c + Vector2(u, -u), c + Vector2(u, u * 0.2), c + Vector2(0, u * 1.2), c + Vector2(-u, u * 0.2)]), Color(ContextView.TEXT, alpha))


## A commander without art: rank chevrons.
func _draw_chevrons(c: Vector2, u: float, alpha: float = 1.0) -> void:
	for i in 2:
		var y := (float(i) - 0.4) * u * 0.9
		view.draw_polyline(PackedVector2Array([c + Vector2(-u, y + u * 0.35), c + Vector2(0, y - u * 0.35), c + Vector2(u, y + u * 0.35)]),
			Color(ContextView.TEXT, alpha), maxf(u * 0.35, 1.5), true)


func _commander_icon(cmd: Dictionary) -> Texture2D:
	var t := int(cmd.get("tmpl", -1))
	if view.art == null or t < 0 or t >= view.commander_ids.size():
		return null
	return view.art.texture(view.commander_ids[t])
