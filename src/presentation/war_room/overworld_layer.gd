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
## The frame of a text on a plate.
## Dashes of the ring round a site that will be taken.
const TAKE_DASHES: int = 6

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
## The sites and tokens this draw put down: texts keep off them.
var _bodies: Array[Rect2] = []

## Hexes a side of a chunk: while the camera glides, the hexes' roads and
## sites are recorded once per chunk and moved and scaled, not drawn again
## each frame (sw-iqz6.3). A settled camera draws every hex as it is.
const CHUNK: int = 8
## Where the hexes' ground marks are drawn now: the view, or a chunk being
## recorded.
var _ci: CanvasItem
## While a chunk records: world px to its px (else 0).
var _rec_scale: float = 0.0
## Chunk (Vector2i, in chunks) -> HexChunk; those shown by the last draw.
var _chunks: Dictionary = {}
var _shown: Array = []
## Nothing the map shows changed since the last draw (forget).
var _fresh: bool = false


## A chunk's roads and sites, recorded at hex radius `s_rec` with the map's
## origin at its own; `bodies` are what they put down, in its px.
class HexChunk extends Node2D:
	var layer: OverworldLayer
	var cell: Vector2i
	var s_rec: float = 1.0
	var bodies: Array[Rect2] = []

	func _draw() -> void:
		layer._record(self)


func _init(v: ContextView) -> void:
	view = v
	_ci = v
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
	PerfRecorder.begin(&"ow_ground")
	view._ground.show_hexes(view.hex_board.ground_field(), view.hex_fog.field(), view.size, _o, _s, not view._reach.is_empty(), ContextView.BG)
	PerfRecorder.end(&"ow_ground")
	PerfRecorder.begin(&"ow_hexes")
	var in_view := view.hex_camera.in_view()
	_bodies = []
	view.labels.start()
	var gliding := _fresh and not view.hex_camera.is_settled()
	_fresh = true
	if gliding:
		_show_chunks(view.hex_camera.view_cells())
		_draw_marks()
	else:
		_hide_chunks()
		for p in in_view:
			_draw_hex(p)
	PerfRecorder.end(&"ow_hexes")
	PerfRecorder.begin(&"ow_forces")
	_draw_routes()
	_draw_route_preview()
	_draw_forces()
	PerfRecorder.end(&"ow_forces")
	# Every word goes through the view's queue and is drawn last, so nothing
	# covers it and it covers no site or token it could stand beside.
	PerfRecorder.begin(&"ow_words")
	for p in in_view:
		_say_place(p)
	for p: int in view._battles:
		_say_battle(p)
	view.labels.draw(_bodies, not view.hex_board.walking.is_empty())
	PerfRecorder.end(&"ow_words")


## Plot p's centre in the view.
func _at(p: int) -> Vector2:
	if _rec_scale > 0.0:
		return _o + view.hex_camera.world(p) * _rec_scale
	return _o + view.hex_camera.centre(p)


## What the map shows changed: the chunks are recorded again when next needed.
func forget() -> void:
	_fresh = false
	for ch: HexChunk in _chunks.values():
		ch.queue_free()
	_chunks = {}
	_shown = []


# --- chunks (sw-iqz6.3) -----------------------------------------------------------

## Shows the chunks over `cells` (HexCamera.view_cells) where the camera is
## now, recording the ones not yet made, and takes in the bodies they put down.
func _show_chunks(cells: Rect2i) -> void:
	var was := _shown
	_shown = []
	if cells.size.x <= 0 or cells.size.y <= 0:
		_hide(was)
		return
	@warning_ignore("integer_division")
	var from := Vector2i(cells.position.x / CHUNK, cells.position.y / CHUNK)
	@warning_ignore("integer_division")
	var to := Vector2i((cells.end.x - 1) / CHUNK, (cells.end.y - 1) / CHUNK)
	for cy in range(from.y, to.y + 1):
		for cx in range(from.x, to.x + 1):
			var key := Vector2i(cx, cy)
			var ch: HexChunk = _chunks.get(key)
			if ch == null:
				ch = HexChunk.new()
				ch.layer = self
				ch.cell = key * CHUNK
				ch.s_rec = _s
				ch.show_behind_parent = true  # over the ground, under the rest
				_chunks[key] = ch
				view.add_child(ch, false, Node.INTERNAL_MODE_BACK)
			var ratio := _s / ch.s_rec
			ch.position = _o
			ch.scale = Vector2(ratio, ratio)
			# Straight to the server: a node made visible draws itself again.
			RenderingServer.canvas_item_set_visible(ch.get_canvas_item(), true)
			_shown.append(ch)
			for b: Rect2 in ch.bodies:
				_bodies.append(Rect2(_o + b.position * ratio, b.size * ratio))
	_hide(was.filter(func(c: HexChunk) -> bool: return not _shown.has(c)))


func _hide_chunks() -> void:
	_hide(_shown)
	_shown = []


static func _hide(chunks: Array) -> void:
	for ch: HexChunk in chunks:
		if is_instance_valid(ch):
			RenderingServer.canvas_item_set_visible(ch.get_canvas_item(), false)


## A chunk draws its hexes' roads and sites (HexChunk._draw).
func _record(ch: HexChunk) -> void:
	PerfRecorder.begin(&"ow_chunks")
	var keep := [_o, _s, _k, _fs, _bodies]
	_ci = ch
	_o = Vector2.ZERO
	_s = ch.s_rec
	_k = _s / 1000.0
	_fs = int(clampf(_s * 0.42, 9.0, 16.0))
	_rec_scale = _s / HexCamera.HEX_SIZE
	if _font == null:
		_font = view.get_theme_default_font()
	_bodies = []
	var w := view.hex_board.width
	for row in range(ch.cell.y, mini(ch.cell.y + CHUNK, view.hex_board.height)):
		for col in range(ch.cell.x, mini(ch.cell.x + CHUNK, w)):
			_draw_ground_marks(row * w + col)
	ch.bodies = _bodies
	_o = keep[0]
	_s = keep[1]
	_k = keep[2]
	_fs = keep[3]
	_bodies = keep[4]
	_ci = view
	_rec_scale = 0.0
	PerfRecorder.end(&"ow_chunks")


## What a glide draws over the chunks: battles, the selected and hovered hex.
func _draw_marks() -> void:
	for p: int in view._battles:
		view.draw_arc(_at(p), _s * 0.62, 0, TAU, 24, ContextView.BATTLE, 3.0)
	if view._selected_plot >= 0:
		view.draw_polyline(_outline(_at(view._selected_plot)), ContextView.SELECT, 3.0, true)
	if view._hover_plot >= 0:
		view.draw_polyline(_outline(_at(view._hover_plot)), MapMarks.color("hex.hover"), 2.0, true)


# --- hexes ------------------------------------------------------------------------

func _draw_hex(p: int) -> void:
	var c := _at(p)
	_draw_ground_marks(p)
	if view._battles.has(p):
		view.draw_arc(c, _s * 0.62, 0, TAU, 24, ContextView.BATTLE, 3.0)
	if p == view._selected_plot:
		view.draw_polyline(_outline(c), ContextView.SELECT, 3.0, true)
	if p == view._hover_plot:
		view.draw_polyline(_outline(c), MapMarks.color("hex.hover"), 2.0, true)


## A hex's roads and sites, onto _ci.
func _draw_ground_marks(p: int) -> void:
	var lay := view.hex_board.layout(p)
	if lay.is_empty():
		return
	var c := _at(p)
	var shade := view.hex_fog.shade(p)
	if not view._reach.is_empty() and not view._reach.has(p):
		shade *= OUT_OF_REACH
	_draw_paths(lay, c, shade)
	_draw_sites(view.hex_board.known(p), lay, c, shade)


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
			var pc := MapMarks.color("verge", shade) if verge else col
			for side in sides:
				_ci.draw_line(c, c + _sides[side] * (HexLayout.APOTHEM * _k), pc, w)
			_ci.draw_circle(c, end_r * (1.35 if verge else 1.0), pc)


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
			_took(c, r)
			for i: int in sites:
				_take_mark(int(feats[i]["id"]), c, r)
				_site_mark(int(feats[i]["id"]), c, r)
			if sites.size() > 1 and _s >= 12.0:
				_say(c + Vector2(r * 0.6, r * 1.6), str(sites.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, ContextView.TEXT)
		else:
			var production: Dictionary = view._obs.get("production", {})
			var r := HexBoard.site_radius(lay, _k)
			var points: Array = hl["points"]
			for i in order:
				var f: Dictionary = feats[sites[i]]
				var at := c + Vector2(points[i]) * _k
				_draw_site(f, at, r, shade)
				_took(at, r)
				_site_mark(int(f["id"]), at, r)
				if _s >= board.rings_from:
					var owner := int(f.get("owner", 0))
					if owner > 0:
						_owner_ring(at, r + 1.5, owner)
					_take_mark(int(f["id"]), at, r)
					if production.has(f["id"]):
						_progress_pip(f, production[f["id"]], at + Vector2(r, r) * 0.8, maxf(r * 0.32, 3.0))
			if int(hl["overflow"]) > 0:
				var last := c + Vector2(points[order[order.size() - 1]]) * _k
				_say(last + Vector2(r, r), "+%d" % int(hl["overflow"]), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(_fs - 3, 8), ContextView.TEXT)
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
	MapGlyphs.draw(_ci, what, at, r, view.hex_board.info_of(tmpl)["color"], shade)
	if what.is_empty() and view.art != null and not id.is_empty():
		var field := "icon" if view.art.has_art(id, "icon") else ("tile" if view.art.has_art(id, "tile") else "")
		if not field.is_empty():
			_ci.draw_texture_rect(view.art.texture(id, field), Rect2(at - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), false, Color(shade, shade, shade))


## The selected site gets the selection ring; the hovered one a pale ring.
func _site_mark(fid: int, at: Vector2, r: float) -> void:
	if fid == view._selected_feature:
		_ci.draw_arc(at, r + 4.0, 0, TAU, 24, ContextView.SELECT, 2.5)
	elif fid == view._hover_feature:
		_ci.draw_arc(at, r + 3.5, 0, TAU, 24, MapMarks.color("site.hover"), 1.5)


## A site the turn as planned will take (WarRoomDrafts.takes): a broken ring
## in the player's colour, pale where it is only a maybe.
func _take_mark(fid: int, at: Vector2, r: float) -> void:
	var takes: Dictionary = view._extra.get("takes", {})
	if not takes.has(fid):
		return
	var col := Color(TeamPalette.color(int(view._obs.get("player", 0)), ContextView.SELECT), 1.0 if takes[fid] else 0.45)
	for i in TAKE_DASHES:
		_ci.draw_arc(at, r + 4.0, TAU * i / TAKE_DASHES, TAU * (i + 0.6) / TAKE_DASHES, 5, col, 3.0)


## A site's owner: a ring of the side's colour, or a square, so sides differ
## without colour (sw-ijp.5).
func _owner_ring(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, ContextView.TEXT)
	if TeamPalette.square(owner):
		_ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc, false, 2.0)
	else:
		_ci.draw_arc(at, r, 0, TAU, 20, oc, 2.0)


## A hex's owner mark (coarse bands): a dot or a square.
func _owner_mark(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, ContextView.TEXT)
	if TeamPalette.square(owner):
		_ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc)
		_ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), ContextView.BG, false, 1.0)
	else:
		_ci.draw_circle(at, r, oc)
		_ci.draw_arc(at, r, 0, TAU, 12, ContextView.BG, 1.0)


## How far an own producing site is towards its next output: a pie.
func _progress_pip(f: Dictionary, prod: Dictionary, at: Vector2, r: float) -> void:
	var turns: Array = view.hex_board.info_of(int(f["tmpl"]))["turns"]
	var opt := int(prod.get("output", 0))
	var whole: int = turns[opt] if opt >= 0 and opt < turns.size() else 1
	var frac := clampf(float(prod.get("progress", 0)) / float(maxi(whole, 1)), 0.0, 1.0)
	_ci.draw_circle(at, r, ContextView.BG)
	if frac > 0.0:
		_ci.draw_arc(at, r * 0.5, -PI / 2.0, -PI / 2.0 + TAU * frac, 12, ContextView.SELECT, r)
	_ci.draw_arc(at, r, 0, TAU, 12, ContextView.SELECT, 1.0)


## A text onto _ci, as ContextView._say draws it.
func _say(at: Vector2, text: String, align: HorizontalAlignment, width: float, px: int, col: Color) -> void:
	if col.get_luminance() > 0.25:
		_ci.draw_string_outline(_font, at, text, align, width, px, 4, Color(ContextView.BG, 0.85 * col.a))
	_ci.draw_string(_font, at, text, align, width, px, col)


func _plot_owner(entry: Dictionary) -> int:
	for f: Dictionary in entry["features"]:
		if int(f.get("owner", 0)) > 0:
			return int(f["owner"])
	return 0


# --- words ------------------------------------------------------------------------

## Notes that something is drawn at `at`, `r` px round.
func _took(at: Vector2, r: float) -> void:
	_bodies.append(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0))


## A hex's name, at most one a hex: on the hovered or selected hex its place
## and every site on it, on a plate; from the name band every known place's
## name, as a map has them, where nothing lies in its way.
func _say_place(p: int) -> void:
	var pointed := p == view._hover_plot or p == view._selected_plot
	if not pointed and _s < view.hex_board.names_from:
		return
	var lay := view.hex_board.layout(p)
	if lay.is_empty():
		return
	var place: String = _place_names.get(p, "")
	var text := place
	var px := maxi(_fs - 2, 10)
	var c := _at(p)
	var more := {"key": ["place", p], "priority": LabelLayout.AREA, "avoid": true, "rects": [
		c + Vector2(0.0, -_s * 0.86), c + Vector2(0.0, _s * 0.9 - px * 1.4), c + Vector2(0.0, -_s * 1.05), c + Vector2(0.0, _s * 1.0)]}
	if pointed:
		var sites: String = lay["names"]
		text += (": " if not place.is_empty() and not sites.is_empty() else "") + sites
		more.merge({"priority": LabelLayout.HOVERED, "avoid": false, "box": MapMarks.color("plate.edge")}, true)
	view.note(c, text, Color(ContextView.TEXT, 0.95 if pointed else lerpf(0.6, 0.95, view.hex_fog.clarity(p))), px, more)


## The battle's glance summary by its hex (sw-1jy.5): the worst SIMPL
## band of the player's own squads as word + icon, and the backward-looking
## trend — never colour alone. A pure projection of show_overworld's extra
## "summaries" (OverworldSession.battle_summary).
func _say_battle(p: int) -> void:
	var sum: Dictionary = (view._extra.get("summaries", {}) as Dictionary).get(view._battles[p], {})
	var c := _at(p)
	if not sum.is_empty() and Rect2(Vector2.ZERO, view.size).grow(_s * 2.0).has_point(c):
		view.note(c, EventText.battle_summary(sum), ContextView.TEXT, maxi(_fs - 2, 9), {"key": ["battle", p], "priority": LabelLayout.OWN,
			"box": MapMarks.color("plate.edge"), "of": _hex_box(p), "first": LabelLayout.BELOW, "gap": 2.0})


## The square about a hex, for a text that goes beside it.
func _hex_box(p: int) -> Rect2:
	return Rect2(_at(p) - Vector2(_s, _s) * 0.9, Vector2(_s, _s) * 1.8)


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
	var said := {"key": "route", "priority": LabelLayout.SELECTED, "box": MapMarks.color("plate.edge"), "of": _hex_box(to).grow(-_s * 0.35), "first": LabelLayout.RIGHT}
	if preview.is_empty():
		view.note(_at(to), Words.say("map.route.none"), ContextView.BATTLE, _fs, said)
		return
	var from: int = view._extra.get("preview_from", -1)
	var prev := _at(from if from >= 0 else preview[0])
	for p in preview:
		var nxt := _at(p)
		view.draw_line(prev, nxt, ContextView.GHOST, 2.0)
		prev = nxt
	var cost: int = view._extra.get("preview_cost", 0)
	var budget: int = view._extra.get("budget", 0)
	var text := Words.say("map.route.cost", {"cost": cost, "budget": budget})
	if preview[preview.size() - 1] != to:
		view.draw_arc(prev, _s * 0.25, 0, TAU, 12, ContextView.GHOST, 2.0)
		text = Words.say("map.route.beyond", {"cost": cost, "budget": budget})
	var takes := int(view._extra.get("preview_takes", 0))
	if takes > 0:
		text = Words.count("map.route.takes", takes, {"route": text})
	view.note(_at(to), text, ContextView.TEXT, _fs, said)


# --- forces -----------------------------------------------------------------------

## Every force known, as HexBoard placed it: the ones standing in their hexes
## (up to what its row shows, then "+n"), where hostile ones were last seen,
## and over them the ones between two hexes.
func _draw_forces() -> void:
	var board := view.hex_board
	for m: Dictionary in board.standing:
		if m["kind"] == "band" and (m["record"] as Dictionary).get("convoy", false):
			_draw_errand(m["record"], _at(m["plot"]) + Vector2(m["at"]) * _k, TeamPalette.color(int(m["record"]["player"]), ContextView.TEXT))
	for m: Dictionary in board.standing:
		_draw_force(m["kind"], m["record"], _at(m["plot"]) + Vector2(m["at"]) * _k, HexBoard.token_px(m["radius"], _k), 1.0, m["last_seen"])
	for p: int in board.more:
		var last: Dictionary = board.more[p]
		var r := HexBoard.token_px(last["radius"], _k)
		view._say(_font, _at(p) + Vector2(last["at"]) * _k + Vector2(r + 4.0, r * 0.4), "+%d" % last["n"], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(_fs - 2, 8), ContextView.TEXT)
	for w: Dictionary in board.walking:
		_draw_force(w["kind"], w["record"], _o + HexBoard.walker_point(w, view.hex_camera, _k),
			HexBoard.token_px(lerpf(w["from_radius"], w["to_radius"], float(w["part"])), _k), float(w["alpha"]))


func _draw_force(kind: String, record: Dictionary, c: Vector2, r: float, alpha: float = 1.0, last_seen: bool = false) -> void:
	if last_seen:
		_draw_contact(record, c, r)
	elif kind == "commander":
		_draw_commander(record, c, r, alpha)
	else:
		_draw_band(record, c, r, alpha)
	_took(c, r)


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
	_badge(c, -1.0, r, str(player), pc, alpha)  # identity without colour (sw-ijp.5)
	if cmd.has("army"):  # own and allied: squads besides the commander's own
		var n := (cmd["army"] as Array).filter(func(q: Dictionary) -> bool: return not q.get("own", false)).size()
		_badge(c, 1.0, r, str(n), pc, alpha)
	if _s >= view.hex_board.names_from:
		view.note(c, _commander_names.get(int(cmd["id"]), ""), Color(pc.lightened(0.45), alpha), maxi(_fs - 3, 9), {"key": ["commander", int(cmd["id"])],
			"of": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), "first": LabelLayout.BELOW, "gap": 2.0,
			"priority": LabelLayout.OWN if player == int(view._obs.get("player", 0)) else LabelLayout.ENEMY})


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
	_badge(c, -1.0, r, str(player), col, alpha)
	var n := (det.get("squads", []) as Array).size()
	if n > 0:
		_badge(c, 1.0, r, str(n), col, alpha)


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
	_badge(c, -1.0, r, str(player), Color(col, 1.0), col.a)
	if ago > 0:
		view._say(_font, c + Vector2(r * 0.85, r * 1.1), "-%d" % ago, HORIZONTAL_ALIGNMENT_LEFT, -1, clampi(int(r * 0.7), 9, 14), col)


## A small number on a disc at the right edge of the token at `c`: its side's
## above (`side` -1), its squads' below (1). It stays on the token, so it does
## not cover the one beside it.
func _badge(c: Vector2, side: float, r: float, text: String, col: Color, alpha: float) -> void:
	var px := clampi(int(r * 0.7), 9, 15)
	var at := c + Vector2(0.78, 0.78 * side) * r
	view.draw_circle(at, px * 0.6 + 1.0, Color(ContextView.BG, 0.8 * alpha))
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
