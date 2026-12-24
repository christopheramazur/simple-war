class_name ContextView
extends Control
## Draws one presentation context into its rect: the overworld as the player
## knows it (OverworldSession.observe) or a battle (observe_battle).
## Stateless projection (GDD 04 §4.8): it keeps only the last observation it
## was given, and reports clicks and zooms as signals for its owner.

## An overworld click: the plot, and the site picked there (pick_at; -1
## when a mover token or open ground is under the cursor).
signal hex_clicked(plot: int, button: int, shift: bool, feature: int)
## The plot under the cursor changed (-1 = none); overworld only.
signal hex_hovered(plot: int)
## The site under the cursor changed (pick_at, -1 = none); overworld only.
signal feature_hovered(feature: int)
## The squad under the cursor changed (-1 = none); battles only.
signal squad_hovered(squad: int)
## A click in a battle at a battlefield point (metres).
signal battle_pressed(at: Vector2, button: int, shift: bool, ctrl: bool, alt: bool, double: bool)
## A box dragged in a battle (metres).
signal battle_box(rect: Rect2, add: bool)
signal zoomed(factor: float)
## Asks the owner to move the battle camera (wheel zoom about the cursor,
## middle-button drag, pan_by): magnification and centre (metres).
signal battle_camera(zoom: float, centre: Vector2)
## Deployment (overlay "deploy"): own squads `ids` dragged with `anchor`
## under the cursor, by `delta` metres (a group keeps its offsets).
signal deploy_dragged(ids: Array, anchor: int, delta: Vector2)
## Deployment: the facing handle of `ids` dragged to point at `toward` (metres).
signal deploy_faced(ids: Array, toward: Vector2)

## Hex circumradius in px at zoom 1 (GDD 04 §4.8 hex view, U1Q20).
const HEX_SIZE: float = 64.0
## Pixels per battlefield metre when the ground is drawn from textures (ArtSet).
const ONE: float = 65536.0
const BG: Color = Color("0d1217")
const LINE: Color = Color("2f3b46")
const TEXT: Color = Color("e8eae4")
const SELECT: Color = Color("edb84c")
const BATTLE: Color = Color("ee7a5f")
const GHOST: Color = Color(0.85, 0.9, 1.0, 0.55)
## A full turn of a squad's facing (binary angle).
const TURN: float = 65536.0
## Side colours come from TeamPalette at draw time (sw-ijp.5): the chosen
## preset is a setting, so a palette switch redraws without new state here.
## A known hex without a ground feature.
const GROUND: Color = Color("3a4236")
const NO_LAYOUT: Dictionary = {}
const NO_INFO: Dictionary = {"layer": "site", "draw_order": 0, "priority": 0,
	"connects": [], "color": Color("808080"), "name": "", "turns": []}

## Hex feature template ID -> its drawing values (hex_feature_info): the
## hex view composes a hex from these (ground by draw_order, path strips,
## sites by layout_priority; GDD 03 §3.5 drawing fields).
var feature_info: Dictionary = {}
## Map layout points (OverworldRules.layout_at): plot -> {feature template
## index: Vector2i}, from the place passes' `at`. A known site on a plot
## with one is laid out there (HexLayout's `at`), as the map editor draws it.
var layout_at: Dictionary = {}

## Battle terrain colours: feature ID -> Color, from the content's own
## `color` (GDD 03 §3.5; `feature_colors`). A feature not listed gets a
## colour made from its ID, so mod terrain always draws.
var terrain_colors: Dictionary = {}
## Feature id -> display name (TerrainText.names_of), for the legend and its
## tooltips (sw-l1su.92); a feature not listed shows its id.
var terrain_labels: Dictionary = {}
## Squad ID -> the colour its fields take when they touch everyone (the
## arena's element colours, sw-l1su.94); a squad not listed uses the field's
## element.
var squad_colors: Dictionary = {}
## Weather ID -> its colour (the template's `color`, sw-l1su.39); a weather
## not listed is drawn pale blue-grey.
var weather_colors: Dictionary = {}
## The legend's items as drawn: [{rect (view space), feature index}].
var _legend_items: Array = []
## Package art (sw-kys.3): hex tiles and icons, commander and squad icons,
## battle ground textures. Null, or a template without art, draws colours.
var art: ArtSet
## Commander template IDs by index (OverworldRules.commander_ids), to find
## an observed commander's icon.
var commander_ids: PackedStringArray = PackedStringArray()

## "overworld", "battle" or "" (nothing yet).
var mode: String = ""
var compact: bool = false
## Shown in a corner of a battle view (top right; top left when compact).
var title: String = ""
var _obs: Dictionary = {}
var _names: PackedStringArray = PackedStringArray()
var _width: int = 0
var _height: int = 0
var _camera: int = -1
var _zoom: float = 1.0
## The overworld's pan from its camera hex, in pixels at zoom 1 (sw-l1su.93):
## middle-drag and the arrow keys look around; a new camera hex (following a
## commander, focusing a battle) starts from it again.
var _ow_pan: Vector2 = Vector2.ZERO
var _selected: int = -1
## The selected own detachment (sw-kys.8), -1 = none.
var _selected_det: int = -1
## Own steered convoys' routes: detachment ID -> plots.
var _convoy_routes: Dictionary = {}
var _selected_plot: int = -1
## The selected site (ViewContexts.selected_feature) and the hovered one:
## under the cursor, or its row hovered in the panel (set_hover_feature).
var _selected_feature: int = -1
var _hover_feature: int = -1
var _battles: Dictionary = {}
## Own commanders' planned routes: commander ID -> plots.
var _routes: Dictionary = {}
var _overlay: Dictionary = {}
## Overworld extras (show_overworld's `extra`).
var _extra: Dictionary = {}
var _hover_plot: int = -1
var _hover_squad: int = -1
## The status marks drawn by the last battle redraw (StatusMarks: "kind",
## "rect" in view space, ...) and the one hovered, with its tooltip.
var _marks: Array = []
var _hover_mark: Dictionary = {}
var _mark_tip: GlossaryTooltip
## The pair-relation tooltip (sw-bafi.7): set by the owner (RelationTip) for
## the squad under the cursor, shown over battle squads that carry no status
## mark. The node is made on first use; _relation_shown is what it shows.
var _relation_tip: Dictionary = {}
var _relation_node: GlossaryTooltip
var _relation_shown: Dictionary = {}
## A battle turn being played back (OverworldSession.playback's entry) and
## how far through it (0..1); empty when the view shows the present.
var _play: Dictionary = {}
var _play_t: float = 0.0
## The playback frame shown exactly (show_playback_frame); -1 = from _play_t.
var _play_frame: int = -1
## What the last battle draw put on screen, in view pixels (sw-tho3.9, for
## the capture runner and layout lint): [{"kind": "label" | "footprint" |
## "body" (all a squad draws: art, bars, counter; squad_rect),
## "squad", "player", "rect": Rect2, "fg": Color (labels: the text colour,
## alpha included)}] in draw order.
var drawn: Array[Dictionary] = []
## Floating text of the last battle draw after LabelLayout (GDD 08 §8.3,
## sw-nlv4.12): [{"text", "priority", "state" (LabelLayout.SHOWN | GLYPH |
## HIDDEN), "rect" (view pixels; Rect2() when hidden), "squad" (-1 for area
## and zone labels)}] in queue order.
var floating_labels: Array = []
## The labels the current battle draw has queued (_queue_label), laid out
## and drawn together once the squads are drawn (_draw_labels).
var _label_queue: Array = []
## The played-back turn's effects (sw-aba), built once per playback entry.
var _fx: BattleFx
var _fx_src: Dictionary = {}
## Tint of a tracer whose victim was already doomed when it fired (overkill).
const OVERKILL_TINT := Color(1.0, 0.3, 0.25)

## Unit template ID -> white silhouette of its art, for hit flashes.
var _silhouettes: Dictionary = {}
## True when the last draw showed animated art (ArtSprite): _process redraws
## at ANIM_HZ so idle loops run while nothing else changes (sw-l1su.51).
var _animating: bool = false
var _anim_wait: float = 0.0
const ANIM_HZ: float = 12.0
## What the last battle draw showed: [{"id", "c" (metres), "pts", ...}].
var _shown: Array = []
var _press_at: Vector2 = Vector2.ZERO
## Battle camera (ViewContexts owns it; set_camera): magnification over the
## fitted field and the field point at the view's centre (metres).
var _cam_zoom: float = 1.0
var _cam_centre: Vector2 = ViewContexts.NO_CENTRE
var _dragging_cam: bool = false
var _box: Rect2 = Rect2()
var _pressing: bool = false
## A deployment drag from the left press: "" (none, a box or a click),
## "squad" (place) or "face" (the facing handle); the squads it moves, the
## grabbed one, and the cursor while it drags (view px).
var _drag_kind: String = ""
var _drag_ids: Array = []
var _drag_anchor: int = -1
var _drag_at: Vector2 = Vector2.ZERO
## Facing handle knobs of the last draw: squad ID -> view point.
var _handles: Dictionary = {}
## The battle terrain texture, built once per BattleRules.
var _terrain_rules: BattleRules
var _terrain_tex: ImageTexture
var _terrain_names: PackedStringArray = PackedStringArray()
## The shaded ground behind everything drawn here (GroundLayer), and the hex
## map's field textures with what they were built from.
var _ground: GroundLayer
var _hex_ground: ImageTexture
var _hex_state: ImageTexture
var _hex_src: Array = []
## Where panels lie over this view (its own px): the fitted battlefield is
## put in the largest space they leave (set_keep_clear).
var _keep_clear: Array[Rect2] = []
var _free_key: Array = []
var _free: Rect2 = Rect2()
## Raised ground in a battle (BattleHeight): the rules it was built from and
## its layers (texture, contours, cliff faces, shadows, level cells).
var _height_rules_built: BattleRules
var _height_cache: Dictionary = {}
## Level labels on the raised cells ("L2"), for a reader who wants the numbers
## on the field (the pennant on each lifted unit shows its level regardless).
var show_heights: bool = false
## Hex view layout cache (GDD 04 §4.8): plot -> {"key", "ground" (template
## index or -1), "paths" ([template index, sides]), "sites" (indices into
## the plot's observed features, input order), "lay" (HexLayout.compute),
## "names" (the sites' names, for the hover plate)}. Rebuilt per plot in
## show_overworld when its inputs (its known features, its neighbours'
## roads, so fog) change; draws only read it.
var _layouts: Dictionary = {}
var _layout_src: Dictionary = {}
## feature_info by template index (_names), and what it was built from.
var _info: Array = []
var _info_names: PackedStringArray = PackedStringArray()
var _info_src: Dictionary = {}
## The layout_at the layouts were built from.
var _at_src: Dictionary = {}
## Movers standing in their hex's lane: commander ID / detachment ID ->
## lane slot, and plot -> how many more than the lane holds ("+n"). Built
## in show_overworld.
var _lane_cmd: Dictionary = {}
var _lane_det: Dictionary = {}
var _lane_more: Dictionary = {}
## Movers standing on each plot: few are drawn large, many small.
var _lane_n: Dictionary = {}
var _lane_src: Array = []
## Side k's unit vector on screen (HexLayout.side_dir), computed once.
var _sides: PackedVector2Array = PackedVector2Array()
## Detail bands by on-screen radius (data/ui/hex_layout.json "labels").
var _glyph_below: float = 24.0
var _rings_from: float = 48.0
var _names_from: float = 96.0


## Every feature's colour in a package: its `color`, else one made from
## its ID (muted, so squads stand out).
static func feature_colors(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "feature" and not t.is_abstract(id):
			out[id] = feature_color(id, t.values_of(id))
	return out


## Every weather's colour in a package (its `color`), for the weather overlay.
static func weather_colors_of(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "weather" and not t.is_abstract(id):
			var c := str(t.values_of(id).get("color", ""))
			if Color.html_is_valid(c):
				out[id] = Color.html(c)
	return out


static func feature_color(id: String, values: Dictionary) -> Color:
	var c := str(values.get("color", ""))
	if Color.html_is_valid(c):
		return Color.html(c)
	return Color.from_hsv(float(absi(id.hash()) % 360) / 360.0, 0.35, 0.45)


## Every hex feature's drawing values in a package (GDD 03 §3.5): template
## ID -> hex_info.
static func hex_feature_info(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "hex_feature" and not t.is_abstract(id):
			out[id] = hex_info(id, t.values_of(id))
	return out


## One hex feature's drawing values: "layer", "draw_order", "priority"
## (layout_priority), "connects", "color" (its `color`, else one made from
## its ID), "name", "turns" (each `produces` option's turns, for the
## progress pip).
static func hex_info(id: String, v: Dictionary) -> Dictionary:
	var turns: Array = []
	for opt: Variant in v.get("produces", []):
		turns.append(maxi(int((opt as Dictionary).get("turns", 1)), 1) if opt is Dictionary else 1)
	var connects: Array = []
	for c: Variant in v.get("connects", []):
		connects.append(str(c))
	return {"layer": str(v.get("layer", "site")), "draw_order": int(v.get("draw_order", 0)),
		"priority": int(v.get("layout_priority", 0)), "connects": connects,
		"color": feature_color(id, v), "name": str(v.get("name", id)), "turns": turns}


func _terrain_color(f: String) -> Color:
	return terrain_colors[f] if terrain_colors.has(f) else feature_color(f, {})


func _init() -> void:
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ground = GroundLayer.new()
	add_child(_ground)
	for k in HexLayout.SIDES:
		_sides.append(HexLayout.side_dir(k))
	var bands: Dictionary = HexLayout.table().get("labels", {})
	_glyph_below = float(bands.get("glyph_below", _glyph_below))
	_rings_from = float(bands.get("rings_from", _rings_from))
	_names_from = float(bands.get("names_from", _names_from))


## Shows the overworld: `obs` from OverworldSession.observe, `names` the
## feature template IDs (OverworldRules.feature_ids), the contexts for the
## camera and selection. `extra` (all optional): "reach" (plot -> movement
## cost: what the selected commander can enter this turn), "budget" and
## "spent" (its movement points), "preview" (a route drafted to the hovered
## hex) and "preview_to" (that hex), and while the last turn is played back
## "play" with "t" (0..1): {"span" (movement points the whole turn
## stands for), "commanders": id -> walk, "detachments": id -> walk,
## "gone": [{"player", "convoy", "walk"}] for walkers no longer there
## afterwards (a convoy that delivered)}. A walk is {"plots", "times"}: the
## hexes entered and the movement points spent on entering each, so
## everything moves at one speed and stops when its own move is done.
func show_overworld(obs: Dictionary, names: PackedStringArray, ctx: ViewContexts, extra: Dictionary = {}) -> void:
	mode = "overworld"
	_obs = obs
	_names = names
	_extra = extra
	_width = obs.get("width", 0)
	_height = obs.get("height", 0)
	if ctx.camera_plot != _camera:
		_ow_pan = Vector2.ZERO
	_camera = ctx.camera_plot
	_zoom = ctx.zoom
	_selected = ctx.selected
	_selected_det = ctx.selected_detachment
	_selected_plot = ctx.selected_plot
	_selected_feature = ctx.selected_feature
	_battles = {}
	for eid in ctx.battles():
		_battles[ctx.battle_plot(eid)] = eid
	_routes = obs.get("routes", {})
	_convoy_routes = obs.get("convoy_routes", {})
	_sync_layouts()
	_sync_lanes()
	queue_redraw()


## Shows a battle (OverworldSession.observe_battle). `overlay` (all
## optional): "selected" (squad IDs), "ghosts" and "contacts"
## (IntentForecast), "drafts" (squad ID -> order), "reactable" (squad ID
## -> queued reaction name or ""), "triggers" (reactable squad ID -> the
## enemy squad IDs it would react to; drawn while it is selected),
## "telegraphs" (BattleSession.telegraphs: each committed enemy attack on an
## own squad, drawn as an arrow and a "▶ n" damage label), "terrain" (the battle's BattleRules, for
## its terrain), "pending" (drafts are queued until Planning).
func show_battle(obs: Dictionary, overlay: Dictionary = {}) -> void:
	mode = "battle"
	_obs = obs
	_overlay = overlay
	_play = {}
	_clear_hover()
	queue_redraw()


## Shows a moment of a battle turn being played back: `rec` is the
## battle's entry in OverworldSession.playback, `t` how far through (0..1).
## Squads are drawn where they were then; orders are not drawn. `obs` is the
## observation of that moment (GameClient.playback_moment; {} draws the
## frame's own facts only), never the end of the turn's; `inspected` is the
## clicked squad, highlighted while its card shows (sw-ll4.27.4). `selected`
## (squad IDs) gets the selection rings and range/sight rings as in Planning
## (sw-bafi.2); orders are still not drawn.
func show_playback(rec: Dictionary, t: float, obs: Dictionary = {}, inspected: int = -1, selected: Array = []) -> void:
	mode = "battle"
	_obs = obs.duplicate()
	_obs["width"] = rec["width"]
	_obs["height"] = rec["height"]
	_overlay = {"terrain": rec["rules"], "inspected": inspected, "selected": selected}
	_play = rec
	_play_t = clampf(t, 0.0, 1.0)
	_play_frame = -1
	if _fx == null or not is_same(_fx_src, rec):
		PerfRecorder.begin(&"fx_build")
		_fx = BattleFx.from_playback(rec)
		PerfRecorder.end(&"fx_build")
		_fx_src = rec
	_clear_hover()
	queue_redraw()


## show_playback at exactly frame `frame` of the record (0 = the turn's
## start), with no float rounding: the capture runner's stills and strips,
## where BattleFx must show the same moment every time (sw-tho3.9).
func show_playback_frame(rec: Dictionary, frame: int, obs: Dictionary = {}, inspected: int = -1) -> void:
	var n := maxi((rec.get("frames", []) as Array).size() - 1, 0)
	var f := clampi(frame, 0, n)
	show_playback(rec, float(f) / float(n) if n > 0 else 0.0, obs, inspected)
	_play_frame = f


func _draw() -> void:
	var sec := &"draw_pip" if compact else (&"draw_overworld" if mode == "overworld" else &"draw_battle")
	PerfRecorder.begin(sec)
	_animating = false
	# The ground lies behind this item, so only what it leaves open is filled.
	_ground.visible = false
	if mode == "overworld" and _width > 0:
		_draw_overworld()
	elif mode == "battle" and battle_area().size != Vector2.ZERO:
		_draw_battle()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), BG)
	PerfRecorder.end(sec)


# --- overworld ---------------------------------------------------------------

func _hex_size() -> float:
	return HEX_SIZE * _zoom


func _centre(p: int) -> Vector2:
	var col := p % _width
	var row := p / _width
	var s := _hex_size()
	return Vector2(sqrt(3.0) * s * (col + 0.5 * (row & 1)), 1.5 * s * row)


func _origin() -> Vector2:
	var cam := _centre(_camera) if _camera >= 0 else Vector2.ZERO
	return size / 2.0 - cam - _ow_pan * _zoom


## The plots whose hexes may touch the view, ascending: drawing costs what
## is on screen, not the size of the map (sw-f7ud).
func _plots_in_view() -> PackedInt64Array:
	var out := PackedInt64Array()
	var o := _origin()
	var s := _hex_size()
	var step := Vector2(sqrt(3.0) * s, 1.5 * s)
	var first := ((Vector2(-s, -s) * 2.0 - o) / step).floor()
	var last := ((size + Vector2(s, s) * 2.0 - o) / step).ceil()
	for row in range(maxi(int(first.y), 0), mini(int(last.y) + 1, _height)):
		for col in range(maxi(int(first.x) - 1, 0), mini(int(last.x) + 1, _width)):
			out.append(row * _width + col)
	return out


## The overworld pan kept so the view's centre stays over the map.
func _clamp_ow_pan(p: Vector2) -> Vector2:
	if _width <= 0:
		return Vector2.ZERO
	var rows := maxi(_height, 1)
	var extent := Vector2(sqrt(3.0) * HEX_SIZE * (_width + 0.5), 1.5 * HEX_SIZE * rows)
	var cam := _centre(_camera) / _zoom if _camera >= 0 else Vector2.ZERO
	return p.clamp(-cam, extent - cam)


## How far the overworld is panned from its camera hex (pixels at zoom 1).
func overworld_pan() -> Vector2:
	return _ow_pan


## The overworld camera's centre in world pixels (at the current zoom): the
## point under the middle of the view.
func overworld_centre_px() -> Vector2:
	return _centre(_camera) + _ow_pan * _zoom if _camera >= 0 else Vector2.ZERO


## The part of the plot grid this view shows, in plot units (one plot is 1
## wide and 1 tall; odd rows are not offset here). The minimap's view frame.
func overworld_view_grid() -> Rect2:
	if _width <= 0:
		return Rect2()
	var s := _hex_size()
	var o := _origin()
	var tl := Vector2(-o.x / (sqrt(3.0) * s), -o.y / (1.5 * s))
	return Rect2(tl, Vector2(size.x / (sqrt(3.0) * s), size.y / (1.5 * s)))


func _draw_overworld() -> void:
	if _width == 0:
		return
	var o := _origin()
	var s := _hex_size()
	var k := s / 1000.0  # px per thousandth of the radius (HexLayout units)
	var plots: Dictionary = _obs.get("plots", {})
	var production: Dictionary = _obs.get("production", {})
	var play: Dictionary = _extra.get("play", {})
	var t: float = _extra.get("t", 1.0)
	var reach: Dictionary = {} if not play.is_empty() else _extra.get("reach", {})
	var font := get_theme_default_font()
	var fs := int(clampf(s * 0.42, 9.0, 16.0))
	var road: Dictionary = HexLayout.table().get("road", NO_LAYOUT)
	var half_w := maxf(float(road.get("half_width", 110)) * k, 1.0)
	var in_view := _plots_in_view()
	if not reach.is_empty():
		# Where the mover stands is part of what it can reach.
		for cmd: Dictionary in _obs.get("commanders", []):
			if cmd["id"] == _selected and not reach.has(cmd["plot"]):
				reach = reach.duplicate()
				reach[cmd["plot"]] = 0
	_sync_hex_ground(plots, reach)
	_ground.show_hexes(_hex_ground, _hex_state, size, o, s, not reach.is_empty(), BG)
	for p in in_view:
		var c := o + _centre(p)
		var known := plots.has(p)
		var shade := 1.0
		if known and not plots[p]["visible"]:
			shade *= 0.55
		# With a commander selected, what it can't reach this turn is dimmed.
		if not reach.is_empty() and not reach.has(p):
			shade *= 0.65
		var pts := _hex_points(c, s - 1.5)
		var lay: Dictionary = _layouts.get(p, NO_LAYOUT)
		if not lay.is_empty():
			for path: Array in lay["paths"]:
				var col := _shaded(_info_of(path[0])["color"], shade)
				# A dark verge under a pale track, so a road reads on any ground.
				var end_r := half_w * (0.72 if not (path[1] as PackedInt32Array).is_empty() else 1.4)
				for pass_i in 2:
					var w := half_w * (2.0 if pass_i == 0 else 1.35)
					var pc := Color(0.08, 0.07, 0.05, 0.5) if pass_i == 0 else col.lightened(0.12)
					for side: int in path[1]:
						draw_line(c, c + _sides[side] * (HexLayout.APOTHEM * k), pc, w)
					draw_circle(c, end_r * (1.35 if pass_i == 0 else 1.0), pc)
			_draw_sites(plots[p], lay, c, s, k, shade, production, font, fs)
		pts.append(pts[0])
		if _battles.has(p):
			draw_arc(c, s * 0.62, 0, TAU, 24, BATTLE, 3.0)
		if p == _selected_plot:
			draw_polyline(pts, SELECT, 3.0, true)
		if p == _hover_plot:
			draw_polyline(pts, Color(1, 1, 1, 0.75), 2.0, true)
	# Labels after every hex, so the next row's ground never covers them:
	# at most one plate per hex (GDD 04 §4.8 detail bands).
	for p in in_view:
		if not _layouts.has(p):
			continue
		var c := o + _centre(p)
		_draw_site_plate(p, plots[p], _layouts[p], c, s, font, fs)
	# Glance summaries after every hex: a label under a battle hex would be
	# painted over by the next row's fill (sw-1jy.5).
	for p: int in _battles:
		var c := o + _centre(p)
		if c.x < -s * 2 or c.y < -s * 2 or c.x > size.x + s * 2 or c.y > size.y + s * 2:
			continue
		_draw_battle_summary(c, s, font, fs, _battles[p])
	if play.is_empty():
		for cmd: Dictionary in _obs.get("commanders", []):
			var route: PackedInt64Array = _routes.get(cmd["id"], PackedInt64Array())
			var prev := o + _centre(cmd["plot"])
			for i in route.size():
				var nxt := o + _centre(route[i])
				draw_dashed_line(prev, nxt, SELECT, 2.0, 6.0)
				if i < route.size() - 1:
					draw_circle(nxt, 2.5, SELECT)
				prev = nxt
			if not route.is_empty():
				draw_arc(prev, s * 0.2, 0, TAU, 12, SELECT, 2.0)
		_draw_route_preview(o, s, font, fs)
	# Movers stand in their hex's lane (HexLayout.lane): along the lower
	# edge, or on the road. Up to the lane's size, then "+n".
	var rt := 200.0 * k
	var badges := s >= _rings_from
	# Garrisons (squares) and caravans (diamonds, with their destination):
	# squads without a commander (sw-ip8.7).
	var det_play: Dictionary = play.get("detachments", {})
	for det: Dictionary in _obs.get("detachments", []):
		var walking: bool = det_play.has(det["id"])
		var c: Vector2
		rt = 200.0 * k if walking else _token_radius(int(det["plot"]), k)
		if walking:
			c = o + _along(det_play[det["id"]], t)
		else:
			var slot: int = _lane_det.get(det["id"], -1)
			if slot < 0:
				continue
			c = o + _lane_point(det["plot"], slot, k)
		var col: Color = TeamPalette.color(det["player"], TEXT)
		var h := rt * 0.8
		if det.get("convoy", false) or walking:
			_draw_diamond(c, h * 1.3 + 2.0, BG)
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h * 1.3), c + Vector2(h * 1.3, 0), c + Vector2(0, h * 1.3), c + Vector2(-h * 1.3, 0)]), col)
			var dest := int(det.get("dest_plot", -1))
			var to_cmd := int(det.get("dest_commander", -1))
			if dest < 0 and to_cmd >= 0:
				for cmd: Dictionary in _obs.get("commanders", []):
					if cmd["id"] == to_cmd:
						dest = cmd["plot"]
			var steered: PackedInt64Array = _convoy_routes.get(det["id"], PackedInt64Array())
			if not steered.is_empty() and play.is_empty():
				var prev := c
				for q in steered:
					var nxt := o + _centre(q)
					draw_dashed_line(prev, nxt, Color(col, 0.75) if det["id"] != _selected_det else SELECT, 1.5, 4.0)
					prev = nxt
			elif dest >= 0 and play.is_empty():
				draw_dashed_line(c, o + _centre(dest), Color(col, 0.6), 1.5, 4.0)
		else:
			_draw_plate(c, h, col, int(det["player"]))
			_draw_shield(c, h * 0.5)
		if det["id"] == _selected_det:
			draw_arc(c, h * 1.9, 0, TAU, 20, SELECT, 2.5)
		var n := (det.get("squads", []) as Array).size()
		if n > 0 and badges:
			_say(font, c + Vector2(h + 2, h), "P%d %d" % [int(det["player"]), n], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 3, 8), TEXT)
	# Walkers that are gone when the turn ends (a convoy that reached its
	# commander) are still seen walking there.
	for g: Dictionary in play.get("gone", []):
		var at := o + _along(g["walk"], t)
		var col: Color = TeamPalette.color(g["player"], TEXT)
		if g.get("convoy", true):
			var h := rt * 0.8
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h * 1.3), at + Vector2(h * 1.3, 0), at + Vector2(0, h * 1.3), at + Vector2(-h * 1.3, 0)]), col)
		else:
			draw_circle(at, rt, Color(col, 0.6))
	var cmd_play: Dictionary = play.get("commanders", {})
	for cmd: Dictionary in _obs.get("commanders", []):
		var c: Vector2
		rt = 200.0 * k if cmd_play.has(cmd["id"]) else _token_radius(int(cmd["plot"]), k)
		if cmd_play.has(cmd["id"]):
			c = o + _along(cmd_play[cmd["id"]], t)
		else:
			var slot: int = _lane_cmd.get(cmd["id"], -1)
			if slot < 0:
				continue
			c = o + _lane_point(cmd["plot"], slot, k)
		var r := rt
		var pc: Color = TeamPalette.color(cmd["player"], TEXT)
		_draw_plate(c, r, pc, int(cmd["player"]))
		var face := _commander_icon(cmd)
		if face != null:
			draw_texture_rect(face, Rect2(c - Vector2(r, r) * 0.78, Vector2(r, r) * 1.56), false)
		else:
			_draw_chevrons(c, r * 0.42)
		if cmd["id"] == _selected:
			draw_arc(c, r + 5.0, 0, TAU, 32, SELECT, 3.0, true)
		if not badges:
			continue
		var bf := clampi(int(r * 0.8), 9, 16)
		var br := bf * 0.6
		var pb := c + Vector2(r * 1.05, -r * 0.85)  # side number: identity without colour (sw-ijp.5)
		draw_circle(pb, br, pc)
		_say(font, pb + Vector2(-bf * 0.5, bf * 0.35), str(cmd["player"]), HORIZONTAL_ALIGNMENT_CENTER, bf, bf, BG)
		if cmd.has("army"):  # own and allied: squads besides the commander's own
			var n := (cmd["army"] as Array).filter(func(q: Dictionary) -> bool: return not q.get("own", false)).size()
			var b := c + Vector2(r * 1.05, r * 0.85)
			draw_circle(b, br, pc)
			_say(font, b + Vector2(-bf * 0.5, bf * 0.35), str(n), HORIZONTAL_ALIGNMENT_CENTER, bf, bf, BG)
	# More movers than the lane holds: "+n" after the last token.
	for p: int in _lane_more:
		var lay: Dictionary = _layouts.get(p, NO_LAYOUT)
		var lane: Array = lay["lay"]["lane"] if not lay.is_empty() else HexLayout.lane(PackedInt32Array())
		rt = _token_radius(p, k)
		var at := o + _lane_point(p, lane.size() - 1, k) + Vector2(rt + 2.0, rt * 0.5)
		_say(font, at, "+%d" % _lane_more[p], HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 2, 8), TEXT)


func _draw_diamond(c: Vector2, h: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -h), c + Vector2(h, 0), c + Vector2(0, h), c + Vector2(-h, 0)]), col)


## A garrison's mark: a shield.
func _draw_shield(c: Vector2, u: float) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(-u, -u), c + Vector2(u, -u), c + Vector2(u, u * 0.2), c + Vector2(0, u * 1.2), c + Vector2(-u, u * 0.2)]), TEXT)


## A commander without art: rank chevrons.
func _draw_chevrons(c: Vector2, u: float) -> void:
	for i in 2:
		var y := (float(i) - 0.4) * u * 0.9
		draw_polyline(PackedVector2Array([c + Vector2(-u, y + u * 0.35), c + Vector2(0, y - u * 0.35), c + Vector2(u, y + u * 0.35)]), TEXT, maxf(u * 0.35, 1.5), true)


## Rebuilds the hex map's field textures (a texel per hex) when what is known
## or in reach changed.
func _sync_hex_ground(plots: Dictionary, reach: Dictionary) -> void:
	if _hex_ground != null and _hex_src.size() == 4 and is_same(_hex_src[0], plots) and _hex_src[1] == reach \
			and is_same(_hex_src[2], _info) and _hex_src[3] == Vector2i(_width, _height):
		return
	_hex_src = [plots, reach.duplicate(), _info, Vector2i(_width, _height)]
	var looks := {}
	var plain := GroundLook.pack("hex_plains", GROUND)
	var g_img := Image.create(_width, maxi(_height, 1), false, Image.FORMAT_RGBA8)
	var s_img := Image.create(_width, maxi(_height, 1), false, Image.FORMAT_RGBA8)
	g_img.fill(plain)
	for p: int in plots:
		@warning_ignore("integer_division")
		var at := Vector2i(p % _width, p / _width)
		if at.x < 0 or at.y < 0 or at.y >= _height:
			continue
		var g := int((_layouts.get(p, {"ground": -1}) as Dictionary)["ground"])
		if g >= 0:
			if not looks.has(g):
				looks[g] = GroundLook.pack(_names[g], _info_of(g)["color"])
			g_img.set_pixelv(at, looks[g])
		s_img.set_pixelv(at, Color(1.0, 1.0 if plots[p]["visible"] else 0.0, 1.0 if reach.has(p) else 0.0, 1.0))
	for p: int in reach:
		if not plots.has(p):
			@warning_ignore("integer_division")
			s_img.set_pixel(p % _width, p / _width, Color(0.0, 0.0, 1.0, 1.0))
	_hex_ground = ImageTexture.create_from_image(g_img)
	_hex_state = ImageTexture.create_from_image(s_img)


## A token's plate: a shadow, the side's colour as a thick rim and a dark
## face. Side 2's is square, so sides differ without colour (sw-ijp.5).
func _draw_plate(c: Vector2, r: float, col: Color, player: int) -> void:
	if player == 2:
		var box := Rect2(c - Vector2(r, r) * 0.92, Vector2(r, r) * 1.84)
		draw_rect(Rect2(box.position + Vector2(0, r * 0.16), box.size), Color(0, 0, 0, 0.45))
		draw_rect(box.grow(1.5), Color(BG, 0.9))
		draw_rect(box, col.lightened(0.12))
		draw_rect(box.grow(-r * 0.17), BG.lightened(0.06))
		return
	draw_circle(c + Vector2(0, r * 0.16), r * 1.04, Color(0, 0, 0, 0.45))
	draw_circle(c, r + 1.5, Color(BG, 0.9))
	draw_circle(c, r, col.lightened(0.12), true, -1.0, true)
	draw_circle(c, r * 0.82, BG.lightened(0.06), true, -1.0, true)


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
		if s < _glyph_below:
			var r := maxf(s * 0.38, 3.0)
			_draw_site(feats[sites[order[0]]], c, r, shade)
			for i: int in sites:
				_site_mark(int(feats[i]["id"]), c, r)
			if sites.size() > 1 and s >= 12.0:
				_say(font, c + Vector2(r * 0.6, r * 1.6), str(sites.size()), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, TEXT)
		else:
			var r := _site_radius(lay, k)
			var points: Array = hl["points"]
			for i in order:
				var f: Dictionary = feats[sites[i]]
				var at := c + Vector2(points[i]) * k
				_draw_site(f, at, r, shade)
				_site_mark(int(f["id"]), at, r)
				if s >= _rings_from:
					var owner := int(f.get("owner", 0))
					if owner > 0:
						_owner_ring(at, r + 1.5, owner)
					if production.has(f["id"]):
						_progress_pip(f, production[f["id"]], at + Vector2(r * 0.8, -r * 0.8), maxf(r * 0.32, 3.0))
			if int(hl["overflow"]) > 0:
				var last := c + Vector2(points[order[order.size() - 1]]) * k
				_say(font, last + Vector2(r, r), "+%d" % int(hl["overflow"]), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(fs - 3, 8), TEXT)
	if s < _rings_from:
		var owner := _plot_owner(entry)
		if owner > 0:
			_owner_mark(c + Vector2(s * 0.48, -s * 0.42), maxf(s * 0.12, 2.5), owner)


## One site: its symbol on a disc of its colour (MapGlyphs); a site the look
## table does not know keeps its package's icon or tile art.
func _draw_site(f: Dictionary, at: Vector2, r: float, shade: float) -> void:
	var tmpl := int(f["tmpl"])
	var id := _names[tmpl] if tmpl >= 0 and tmpl < _names.size() else ""
	var what := MapGlyphs.kind(id)
	MapGlyphs.draw(self, what, at, r, _info_of(tmpl)["color"], shade)
	if what.is_empty() and art != null and not id.is_empty():
		var field := "icon" if art.has_art(id, "icon") else ("tile" if art.has_art(id, "tile") else "")
		if not field.is_empty():
			draw_texture_rect(art.texture(id, field), Rect2(at - Vector2(r, r) * 0.7, Vector2(r, r) * 1.4), false, Color(shade, shade, shade))


## A site's drawn (and clicked) radius in px: a hex's only site is drawn
## larger than the slot HexLayout gives it, as nothing is beside it.
func _site_radius(lay: Dictionary, k: float) -> float:
	var n := (lay["sites"] as PackedInt32Array).size()
	var grow := 1.4 if n == 1 else (1.2 if n == 2 else 1.0)
	return maxf(float(lay["lay"]["radius"]) * grow * k, 3.0)


## The selected site gets the selection ring; the hovered one a pale ring.
func _site_mark(fid: int, at: Vector2, r: float) -> void:
	if fid == _selected_feature:
		draw_arc(at, r + 4.0, 0, TAU, 24, SELECT, 2.5)
	elif fid == _hover_feature:
		draw_arc(at, r + 3.5, 0, TAU, 24, Color(1, 1, 1, 0.7), 1.5)


## Highlights a site from outside (its panel row hovered; -1 clears).
func set_hover_feature(fid: int) -> void:
	if fid != _hover_feature:
		_hover_feature = fid
		queue_redraw()


## A site's owner: a ring of the side's colour; side 2 a square, so sides
## differ without colour (sw-ijp.5).
func _owner_ring(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, TEXT)
	if owner == 2:
		draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc, false, 2.0)
	else:
		draw_arc(at, r, 0, TAU, 20, oc, 2.0)


## A hex's owner mark (coarse bands): a dot, a square for side 2.
func _owner_mark(at: Vector2, r: float, owner: int) -> void:
	var oc: Color = TeamPalette.color(owner, TEXT)
	if owner == 2:
		draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), oc)
		draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), BG, false, 1.0)
	else:
		draw_circle(at, r, oc)
		draw_arc(at, r, 0, TAU, 12, BG, 1.0)


## How far an own producing site is towards its next output: a pie.
func _progress_pip(f: Dictionary, prod: Dictionary, at: Vector2, r: float) -> void:
	var turns: Array = _info_of(int(f["tmpl"]))["turns"]
	var opt := int(prod.get("output", 0))
	var whole: int = turns[opt] if opt >= 0 and opt < turns.size() else 1
	var frac := clampf(float(prod.get("progress", 0)) / float(maxi(whole, 1)), 0.0, 1.0)
	draw_circle(at, r, BG)
	if frac > 0.0:
		draw_arc(at, r * 0.5, -PI / 2.0, -PI / 2.0 + TAU * frac, 12, SELECT, r)
	draw_arc(at, r, 0, TAU, 12, SELECT, 1.0)


## A hex's one label plate: every site's name on the hovered or selected
## hex; from _names_from the owned sites' names.
func _draw_site_plate(p: int, entry: Dictionary, lay: Dictionary, c: Vector2, s: float, font: Font, fs: int) -> void:
	var text := ""
	if p == _hover_plot or p == _selected_plot:
		text = lay["names"]
	elif s >= _names_from:
		var owned := PackedStringArray()
		var feats: Array = entry["features"]
		for i: int in lay["sites"]:
			if int(feats[i].get("owner", 0)) > 0:
				owned.append(_info_of(int(feats[i]["tmpl"]))["name"])
		text = " · ".join(owned)
	if text.is_empty():
		return
	var px := maxi(fs - 3, 9)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := c + Vector2(-w * 0.5 - 3.0, -s * 0.86)
	draw_rect(Rect2(at, Vector2(w + 6.0, px + 4.0)), Color(BG, 0.8))
	_say(font, at + Vector2(3.0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, TEXT)


## A standing mover's token radius in px on plot `p`: large when it stands
## alone, small enough to stand side by side when several share the hex.
func _token_radius(p: int, k: float) -> float:
	var n := int(_lane_n.get(p, 1))
	return maxf((240.0 if n <= 1 else (170.0 if n == 2 else 130.0)) * k, 4.0)


## Lane slot `slot` of plot p, relative to the origin.
func _lane_point(p: int, slot: int, k: float) -> Vector2:
	var lay: Dictionary = _layouts.get(p, NO_LAYOUT)
	var lane: Array = lay["lay"]["lane"] if not lay.is_empty() else HexLayout.lane(PackedInt32Array())
	return _centre(p) + Vector2(lane[clampi(slot, 0, lane.size() - 1)]) * k


## draw_string with a dark outline, so text reads over any ground; dark text
## (on a coloured badge) gets none.
func _say(font: Font, at: Vector2, text: String, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0,
		px: int = 12, col: Color = TEXT) -> void:
	if col.get_luminance() > 0.25:
		draw_string_outline(font, at, text, align, width, px, 4, Color(BG, 0.85 * col.a))
	draw_string(font, at, text, align, width, px, col)


static func _shaded(col: Color, shade: float) -> Color:
	return Color(col.r * shade, col.g * shade, col.b * shade, col.a)


func _info_of(tmpl: int) -> Dictionary:
	return _info[tmpl] if tmpl >= 0 and tmpl < _info.size() else NO_INFO


## Brings the layout cache up to the observation: only plots whose inputs
## changed are laid out again (HexLayout.cache_key plus the drawn ground,
## paths and feature IDs).
func _sync_layouts() -> void:
	if _names != _info_names or not is_same(feature_info, _info_src) or not is_same(layout_at, _at_src):
		_info_names = _names
		_info_src = feature_info
		_at_src = layout_at
		_info = []
		for id in _names:
			_info.append(feature_info.get(id, NO_INFO))
		_layouts.clear()
		_layout_src = {}
	var plots: Dictionary = _obs.get("plots", {})
	if is_same(plots, _layout_src):
		return
	# Only hexes whose features changed, and their neighbours (roads join),
	# can need another layout.
	var before := _layout_src
	_layout_src = plots
	var stale := {}
	for p: int in before:
		if not plots.has(p):
			_layouts.erase(p)
			_stale_around(stale, p)
	for p: int in plots:
		if not before.has(p) or before[p]["features"] != plots[p]["features"]:
			_stale_around(stale, p)
	var here_of := {}
	for p: int in stale:
		if not plots.has(p):
			continue
		var feats: Array = plots[p]["features"]
		var nb: Array = []
		var axial := Hex.axial_of(p, _width)
		for d in Hex.DIRS:
			var q := Hex.plot_of(axial + d, _width, _height)
			if q >= 0 and not here_of.has(q):
				here_of[q] = _ids_on(plots[q]) if plots.has(q) else PackedStringArray()
			nb.append(here_of.get(q, PackedStringArray()))
		var ground := -1
		var paths: Array = []
		var sites := PackedInt32Array()
		var site_in: Array = []
		var key := PackedStringArray()
		var at_of: Dictionary = layout_at.get(p, {})
		for i in feats.size():
			var tmpl := int(feats[i]["tmpl"])
			var info := _info_of(tmpl)
			key.append(str(feats[i]["id"]))
			match String(info["layer"]):
				"ground":
					if ground < 0 or int(info["draw_order"]) > int(_info_of(ground)["draw_order"]):
						ground = tmpl
				"path":
					var sides := HexLayout.road_sides(PackedStringArray([_names[tmpl]]), nb, feature_info)
					paths.append([tmpl, sides])
					key.append(",".join(Array(sides).map(func(v: int) -> String: return str(v))))
				_:
					sites.append(i)
					var site := {"id": _names[tmpl] if tmpl >= 0 and tmpl < _names.size() else "", "priority": info["priority"]}
					if at_of.has(tmpl):
						site["at"] = at_of[tmpl]
					site_in.append(site)
		var roads := HexLayout.road_sides(_ids_on(plots[p]), nb, feature_info)
		var full := "%s#%d#%s" % [HexLayout.cache_key(site_in, roads), ground, "/".join(key)]
		if _layouts.has(p) and _layouts[p]["key"] == full:
			continue
		var names := PackedStringArray()
		var lay := HexLayout.compute(site_in, roads)
		for i: int in lay["order"]:
			names.append(_info_of(int(feats[sites[i]]["tmpl"]))["name"])
		_layouts[p] = {"key": full, "ground": ground, "paths": paths, "sites": sites, "lay": lay,
			"names": " · ".join(names)}


## Marks a plot and its neighbours for _sync_layouts.
func _stale_around(stale: Dictionary, p: int) -> void:
	stale[p] = true
	for q in Hex.neighbours(p, _width, _height):
		stale[q] = true


## The known feature template IDs on a plot entry.
func _ids_on(entry: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for f: Dictionary in entry["features"]:
		var tmpl := int(f["tmpl"])
		if tmpl >= 0 and tmpl < _names.size():
			out.append(_names[tmpl])
	return out


## Gives each mover standing still a slot in its hex's lane, commanders
## first (in observation order), then garrisons and caravans.
func _sync_lanes() -> void:
	var play: Dictionary = _extra.get("play", {})
	if _lane_src.size() == 2 and is_same(_lane_src[0], _obs) and is_same(_lane_src[1], play):
		return
	_lane_src = [_obs, play]
	_lane_cmd = {}
	_lane_det = {}
	_lane_more = {}
	_lane_n = {}
	var used := _lane_n
	var cmd_play: Dictionary = play.get("commanders", {})
	var det_play: Dictionary = play.get("detachments", {})
	var movers: Array = []
	for cmd: Dictionary in _obs.get("commanders", []):
		if not cmd_play.has(cmd["id"]):
			movers.append([_lane_cmd, cmd["id"], int(cmd["plot"])])
	for det: Dictionary in _obs.get("detachments", []):
		if not det_play.has(det["id"]):
			movers.append([_lane_det, det["id"], int(det["plot"])])
	for m: Array in movers:
		var p: int = m[2]
		var lay: Dictionary = _layouts.get(p, NO_LAYOUT)
		var cap: int = (lay["lay"]["lane"] as Array).size() if not lay.is_empty() else HexLayout.lane(PackedInt32Array()).size()
		var n: int = used.get(p, 0)
		used[p] = n + 1
		if n < cap:
			(m[0] as Dictionary)[m[1]] = _lane_order(n, cap)
		else:
			_lane_more[p] = n - cap + 1


## The lane slot of the n-th mover in a lane of `cap`: the middle first,
## then left and right (one mover stands centred).
static func _lane_order(n: int, cap: int) -> int:
	if cap == 3:
		return [1, 0, 2][n]
	return n


## The battle's glance summary under its hex (sw-1jy.5): the worst SIMPL
## band of the player's own squads as word + icon, and the backward-looking
## trend — never colour alone. A pure projection of show_overworld's extra
## "summaries" (OverworldSession.battle_summary).
func _draw_battle_summary(c: Vector2, s: float, font: Font, fs: int, eid: int) -> void:
	var sum: Dictionary = (_extra.get("summaries", {}) as Dictionary).get(eid, {})
	if sum.is_empty():
		return
	var text := EventText.battle_summary(sum)
	var px := maxi(fs - 2, 9)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := c + Vector2(-w * 0.5 - 3.0, s * 0.95)
	at.x = clampf(at.x, 2.0, maxf(size.x - w - 8.0, 2.0))
	draw_rect(Rect2(at, Vector2(w + 6.0, px + 4.0)), Color(BG, 0.85))
	_say(font, at + Vector2(3.0, px), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, TEXT)


## The route the selected commander would take to the hovered hex, and what
## it costs of this turn's movement points.
func _draw_route_preview(o: Vector2, s: float, font: Font, fs: int) -> void:
	var preview: PackedInt64Array = _extra.get("preview", PackedInt64Array())
	var to: int = _extra.get("preview_to", -1)
	if to < 0 or to != _hover_plot:
		return
	var at := o + _centre(to)
	if preview.is_empty():
		_say(font, at + Vector2(s * 0.5, -s * 0.5), "no way there", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, BATTLE)
		return
	var from: int = _extra.get("preview_from", -1)
	var prev := o + _centre(from) if from >= 0 else o + _centre(preview[0])
	for p in preview:
		var nxt := o + _centre(p)
		draw_line(prev, nxt, GHOST, 2.0)
		prev = nxt
	var cost: int = _extra.get("preview_cost", 0)
	var budget: int = _extra.get("budget", 0)
	var text := "%d of %d movement" % [cost, budget]
	if preview[preview.size() - 1] != to:
		draw_arc(prev, s * 0.25, 0, TAU, 12, GHOST, 2.0)
		text = "out of reach this turn: stops at the ring (%d of %d)" % [cost, budget]
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var corner := at + Vector2(s * 0.5, -s * 0.5 - fs)
	corner.x = minf(corner.x, size.x - w - 10.0)
	draw_rect(Rect2(corner - Vector2(4, 2), Vector2(w + 8, fs + 6)), Color(BG, 0.85))
	_say(font, corner + Vector2(0, fs), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)


## Where a walker is at `t` (0..1) of the turn, relative to the origin.
## The turn stands for `span` movement points, and the walk enters
## plots[i] at times[i] points: it moves at the common speed and then
## waits where it stopped.
func _along(walk: Dictionary, t: float) -> Vector2:
	var plots: Array = walk["plots"]
	var times: Array = walk["times"]
	if plots.is_empty():
		return Vector2.ZERO
	var at := clampf(t, 0.0, 1.0) * float((_extra.get("play", {}) as Dictionary).get("span", 1))
	for i in range(1, plots.size()):
		if at < float(times[i]):
			var from := float(times[i - 1])
			return _centre(plots[i - 1]).lerp(_centre(plots[i]), (at - from) / maxf(float(times[i]) - from, 0.001))
	return _centre(plots[plots.size() - 1])


func _plot_owner(entry: Dictionary) -> int:
	for f: Dictionary in entry["features"]:
		if int(f.get("owner", 0)) > 0:
			return int(f["owner"])
	return 0


func _commander_icon(cmd: Dictionary) -> Texture2D:
	var t := int(cmd.get("tmpl", -1))
	if art == null or t < 0 or t >= commander_ids.size():
		return null
	return art.texture(commander_ids[t])


func _hex_points(c: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a := deg_to_rad(60.0 * i - 30.0)
		pts.append(c + Vector2(cos(a), sin(a)) * s)
	return pts


## A hex's rect on the screen (canvas coordinates), for a card beside it;
## empty off the overworld (GDD 08 §8.3a hover cards).
func plot_rect(p: int) -> Rect2:
	if mode != "overworld" or _width == 0 or p < 0:
		return Rect2()
	var s := _hex_size()
	var c := get_global_transform() * (_origin() + _centre(p))
	return Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0)


## A drawn squad's rect on the screen (canvas coordinates), or empty: all
## it draws (unit art at its size, bars, counter, name plate), so a card or
## tooltip beside it never covers it (sw-o0oz).
func squad_rect(id: int) -> Rect2:
	var box := Rect2()
	for d: Dictionary in drawn:
		if d["kind"] == "body" and int(d["squad"]) == id:
			box = d["rect"]
	if box.size != Vector2.ZERO:
		for fl: Dictionary in floating_labels:
			if int(fl.get("squad", -1)) == id and (fl["rect"] as Rect2).size != Vector2.ZERO:
				box = box.merge(fl["rect"])
		return Rect2(get_global_transform() * box.position, box.size)
	var squads := _shown if mode == "battle" and not _shown.is_empty() else _battle_squads()
	for d: Dictionary in squads:
		if int(d["id"]) != id:
			continue
		var r := Rect2(to_view(d["c"]), Vector2.ZERO)
		for pt: Vector2 in d["pts"]:
			r = r.expand(to_view(pt))
		r = r.grow(6.0)
		return Rect2(get_global_transform() * r.position, r.size)
	return Rect2()


## The plot under a point of this view, or -1.
func plot_at(pos: Vector2) -> int:
	if mode != "overworld" or _width == 0:
		return -1
	var o := _origin()
	var best := -1
	var s := _hex_size()
	var best_d := s * s
	# The nearest centre is within a row and a column of the point's own.
	var row0 := roundi((pos.y - o.y) / (1.5 * s))
	for row in range(maxi(row0 - 1, 0), mini(row0 + 2, _height)):
		var col0 := roundi((pos.x - o.x) / (sqrt(3.0) * s) - 0.5 * (row & 1))
		for col in range(maxi(col0 - 1, 0), mini(col0 + 2, _width)):
			var p := row * _width + col
			var d := (o + _centre(p)).distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = p
	return best


## The observed feature ID of the site under a point of this view, or -1
## (GDD 04 §4.8 selection). Below the glyph band a hex shows one glyph:
## its first site. Ground and paths are not sites.
func feature_at(pos: Vector2) -> int:
	var p := plot_at(pos)
	var lay: Dictionary = _layouts.get(p, NO_LAYOUT)
	if lay.is_empty() or (lay["sites"] as PackedInt32Array).is_empty():
		return -1
	var feats: Array = (_obs["plots"][p] as Dictionary)["features"]
	var sites: PackedInt32Array = lay["sites"]
	var hl: Dictionary = lay["lay"]
	var order: PackedInt32Array = hl["order"]
	var c := _origin() + _centre(p)
	var s := _hex_size()
	if s < _glyph_below:
		return int(feats[sites[order[0]]]["id"]) if pos.distance_to(c) <= maxf(s * 0.38, 3.0) + 2.0 else -1
	var k := s / 1000.0
	var reach := _site_radius(lay, k) + 2.0
	var best := -1
	var best_d := reach * reach
	var points: Array = hl["points"]
	for i in order:  # slot order: an overlapping later site loses ties
		var d := (c + Vector2(points[i]) * k).distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = int(feats[sites[i]]["id"])
	return best


## Whether a mover token (commander, garrison or caravan standing in its
## lane) is under a point of this view: tokens are drawn over sites.
func mover_at(pos: Vector2) -> bool:
	if mode != "overworld" or _width == 0:
		return false
	var o := _origin()
	var k := _hex_size() / 1000.0
	for cmd: Dictionary in _obs.get("commanders", []):
		var slot: int = _lane_cmd.get(cmd["id"], -1)
		if slot >= 0 and (o + _lane_point(int(cmd["plot"]), slot, k)).distance_to(pos) <= _token_radius(int(cmd["plot"]), k) + 3.0:
			return true
	for det: Dictionary in _obs.get("detachments", []):
		var slot: int = _lane_det.get(det["id"], -1)
		if slot >= 0 and (o + _lane_point(int(det["plot"]), slot, k)).distance_to(pos) <= _token_radius(int(det["plot"]), k) + 3.0:
			return true
	return false


## What a click picks (sw-63wt.7, U1Q23): a mover token under the point
## wins (-1: the owner selects by its hex as before), else the site under
## it (feature_at), else -1 (open ground: the hex).
func pick_at(pos: Vector2) -> int:
	return -1 if mover_at(pos) else feature_at(pos)


# --- battle ------------------------------------------------------------------

func _draw_battle() -> void:
	drawn = []
	_marks = []
	_label_queue = []
	floating_labels = []
	var area := battle_area()
	if area.size == Vector2.ZERO:
		return
	var k := area.size.x / float(_obs["width"])
	_fill_around(area)
	var tex := _terrain_texture(_overlay.get("terrain"))
	if tex != null:
		_ground.show_battle(tex, area, k)
	else:
		draw_rect(area, GroundLook.color("open", GROUND))
	var font := get_theme_default_font()
	var hr := _height_rules()
	if hr != null:
		_draw_height_ground(font, area, k, hr)
	draw_rect(area.grow(1.0), Color(0, 0, 0, 0.6), false, 2.0)
	if tex != null and not compact:
		_draw_legend(font, area)
	if hr != null and show_heights and not compact:
		_say(font, area.position + Vector2(8, 30),
			"Raised ground: L1 to L%d, %d cm a level. A unit is lifted by its cell's level." % [hr.el_max, hr.el_level_cm],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)
	var playing := not _play.is_empty()
	_shown = _battle_squads()
	# What lasts (sw-l1su.94): runtime terrain and fields under the squads,
	# buffs and debuffs over them.
	var lasting := ongoing_items(_shown)
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 1000.0 * TAU * 0.6)
	OngoingMarks.draw_ground(self, font, area.position, k, lasting["ground"], compact)
	var wx: Dictionary = lasting["weather"]
	if not wx.is_empty():
		OngoingMarks.draw_weather(self, font, area.intersection(Rect2(Vector2.ZERO, size)), wx,
			weather_colors.get(String(wx["id"]), Color("b8c4d6")), compact)
	if not playing:
		_draw_zones(font, area, k)
		_draw_deploy_areas(font, area, k)
	if not (lasting["effects"] as Array).is_empty():
		_animating = true
		OngoingMarks.draw_fields(self, font, area.position, k, lasting["effects"], pulse,
			fmod(float(Time.get_ticks_msec()) / 2000.0, 1.0), compact)
	var pos := {}
	for d: Dictionary in _shown:
		pos[d["id"]] = area.position + (d["c"] as Vector2) * k
	# The coming turn's forecast (sw-l1su.96, ForecastMarks): the war room's
	# intent ghosts and the arena's forecast, one drawing path.
	var ghosts: Dictionary = _overlay.get("ghosts", {})
	if not playing:
		ForecastMarks.draw(self, font, area.position, k, forecast_marks(), pos, compact)
	var drafts: Dictionary = _overlay.get("drafts", {})
	var pending: bool = _overlay.get("pending", false)
	for id: int in drafts:
		var o: Dictionary = drafts[id]
		if o.get("type") == "attack" and pos.has(id) and pos.has(o.get("target")):
			draw_line(pos[id], pos[o["target"]], BATTLE, 1.5)
		elif o.has("x") and pos.has(id) and not compact:
			# Where the squad was ordered to (the ghost shows how far it gets
			# this turn); queued orders are drawn in the select colour.
			var to := area.position + Vector2(o["x"] / ONE, o["y"] / ONE) * k
			var col := SELECT if pending else Color(SELECT, 0.45)
			draw_dashed_line(pos[id], to, col, 1.0, 2.0)
			draw_line(to + Vector2(-4, -4), to + Vector2(4, 4), col, 1.5)
			draw_line(to + Vector2(-4, 4), to + Vector2(4, -4), col, 1.5)
			if pending:
				_say(font, to + Vector2(6, -4), "queued", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SELECT)
		if o.has("facing") and pos.has(id) and not compact:
			# The way the squad faces once it stands there.
			var at: Vector2 = area.position + Vector2(o["x"] / ONE, o["y"] / ONE) * k if o.has("x") else pos[id]
			var dir := Vector2.from_angle(float(o["facing"]) / Fixed.ANGLE_FULL * TAU)
			var tip := at + dir * 16.0
			draw_line(at, tip, SELECT, 2.0)
			draw_line(tip, tip - dir.rotated(0.5) * 6.0, SELECT, 2.0)
			draw_line(tip, tip - dir.rotated(-0.5) * 6.0, SELECT, 2.0)
	if playing and not _play.has("volleys"):
		_draw_shots(pos)
	var selected: Array = _overlay.get("selected", [])
	var reactable: Dictionary = _overlay.get("reactable", {})
	var inspected: int = _overlay.get("inspected", -1)
	var radii := {}
	for d: Dictionary in _shown:
		var id: int = d["id"]
		var c: Vector2 = pos[id]
		var hovered := id == _hover_squad and not playing
		var r := _draw_squad(d, area, k, font, selected.has(id), hovered or id == inspected)
		radii[id] = r
		if reactable.has(id) and not compact:
			var q: String = reactable[id]
			var mark := "!" if q.is_empty() else ReactionRadial.glyph(q)
			draw_arc(c, r + 7.0, 0, TAU, 20, SELECT, 1.5)
			_say(font, c + Vector2(r + 6, -r - 4), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, SELECT)
			_marks.append({"kind": StatusMarks.REACTION, "rect": Rect2(c + Vector2(r + 5, -r - 18), Vector2(16, 20)), "own": true})
	OngoingMarks.draw_rings(self, font, area.position, k, lasting["effects"], pulse, compact)
	OngoingMarks.draw_melee(self, font, area.position, k, lasting["melee"], compact)
	if not (lasting["readying"] as Array).is_empty():
		_animating = true
		OngoingMarks.draw_readying(self, font, area.position, k, lasting["readying"], pulse, compact)
	if not (lasting["arriving"] as Array).is_empty():
		_animating = true
		var names := {}
		for sq: Dictionary in _obs.get("squads", []):
			names[int(sq["id"])] = String(sq.get("name", ""))
		OngoingMarks.draw_arriving(self, font, area.position, k, lasting["arriving"], names, pulse, compact)
	_draw_labels(font)
	if playing and _fx != null:
		_draw_fx(area, k, font)
	_draw_fire_cues(font, pos, selected)
	# What a selected reactable squad would react to: a line to each
	# triggering enemy and a ring around it.
	var triggers: Dictionary = _overlay.get("triggers", {})
	for id: Variant in selected:
		if compact or not pos.has(id):
			continue
		for t: int in triggers.get(id, []):
			if pos.has(t):
				draw_dashed_line(pos[id], pos[t], SELECT, 1.5, 6.0)
				draw_arc(pos[t], 12.0, 0, TAU, 24, SELECT, 2.0)
				_say(font, pos[t] + Vector2(13, -10), "trigger", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SELECT)
	_draw_telegraphs(font, pos)
	if not playing:
		_draw_deploy(font, area, k, pos, radii, selected)
		_draw_landings(font, area, k)
	for ct: Dictionary in _overlay.get("contacts", []):
		var id: int = ct["squad"]
		if ghosts.has(id) and pos.has(id) and not compact:
			var pts: PackedInt64Array = ghosts[id]
			var g := area.position + Vector2(pts[pts.size() - 2] / ONE, pts[pts.size() - 1] / ONE) * k
			_say(font, g + Vector2(6, 4), Telegraph.contact_label(ct, str(GameSettings.value("forecast_detail")) == "numbers"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, BATTLE)
	if _box.size != Vector2.ZERO:
		draw_rect(_box.abs(), Color(SELECT, 0.15))
		draw_rect(_box.abs(), SELECT, false, 1.0)
	# The caveat sits on the forecast itself, not in a tooltip (sw-abk).
	if not _overlay.get("contacts", []).is_empty() and not compact:
		_say(font, area.position + Vector2(8, 16), Telegraph.CAVEAT, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)
	if not title.is_empty():
		var fs := 12 if compact else 15
		var pad := 6.0 if compact else 16.0
		var w_text := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x := pad if compact else size.x - pad - w_text
		_say(font, Vector2(x, pad + fs), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TEXT)


## The forecast drawn now (ForecastMarks format, sw-l1su.96): the overlay's
## "forecast" plus the war room's "ghosts" as paths from where each drawn
## squad stands.
func forecast_marks() -> Dictionary:
	var fc: Dictionary = (_overlay.get("forecast", {}) as Dictionary).duplicate()
	var ghosts: Dictionary = _overlay.get("ghosts", {})
	if not ghosts.is_empty():
		var starts := {}
		for d: Dictionary in (_shown if not _shown.is_empty() else _battle_squads()):
			starts[int(d["id"])] = d["c"]
		var paths := ForecastMarks.from_ghosts(ghosts, starts)
		paths.append_array(fc.get("paths", []))
		fc["paths"] = paths
	return fc


## What lasts on the battlefield now (sw-l1su.94; OngoingMarks.layout): the
## playback frame's samples while a turn plays, else the observation's
## ("ongoing", "ground"). `squads` are the drawn squads (_battle_squads);
## empty: worked out again.
func ongoing_items(squads: Array = []) -> Dictionary:
	var none := {"effects": [], "ground": [], "readying": [], "melee": [], "arriving": [], "weather": {}}
	if mode != "battle":
		return none
	var rules: Variant = _overlay.get("terrain")
	var samples := {}
	var busy := false
	if not _play.is_empty():
		rules = _play.get("rules", rules)
		var f := roundi(_frame_f())
		for key: String in BattleOngoing.FRAME_KEYS:
			var list: Array = _play.get(key, [])
			if not list.is_empty():
				samples[key] = list[clampi(f, 0, list.size() - 1)]
	else:
		for key: String in BattleOngoing.FRAME_KEYS:
			if _obs.has(key):
				samples[key] = _obs[key]
	for key: String in samples:
		busy = busy or (samples[key] as PackedInt64Array).size() > 1
	if not rules is BattleRules or not busy:
		return none
	return OngoingMarks.layout(rules, samples, squads if not squads.is_empty() else _battle_squads(), squad_colors,
		terrain_labels, _terrain_color)


## Enemy attack telegraphs (sw-7o7): a solid arrow from the attacker to the
## target squad and a boxed label with the predicted damage (Telegraph.label,
## the same formatting as the playback floats). The marker is arrow + box +
## text, so colour is never the only cue (sw-ijp.5); no pulse is paused.
func _draw_telegraphs(font: Font, pos: Dictionary) -> void:
	if compact:
		return
	var slot := {}
	for t: Dictionary in _overlay.get("telegraphs", []):
		var a: int = t["attacker"]
		var b: int = t["target"]
		if not pos.has(a) or not pos.has(b):
			continue
		var dir: Vector2 = (pos[b] - pos[a])
		dir = dir.normalized() if dir.length() > 1.0 else Vector2.RIGHT
		var tip: Vector2 = pos[b] - dir * 14.0
		draw_line(pos[a] + dir * 14.0, tip, Telegraph.COLOR, 2.0)
		draw_colored_polygon(PackedVector2Array([tip + dir * 7.0, tip + dir.orthogonal() * 4.5, tip - dir.orthogonal() * 4.5]), Telegraph.COLOR)
		var n: int = slot.get(b, 0)
		slot[b] = n + 1
		var text := Telegraph.label(t)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var at: Vector2 = pos[b] + Vector2(14, 8 + 16 * n)
		draw_rect(Rect2(at + Vector2(-3, -12), Vector2(w + 6, 16)), Color(0.08, 0.05, 0.05, 0.85))
		draw_rect(Rect2(at + Vector2(-3, -12), Vector2(w + 6, 16)), Telegraph.COLOR, false, 1.0)
		_say(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


## The squads to draw, each with its units' points ("pts", metres) and
## their centre ("c"). Live play and playback take the same path: the squads
## and what is known of them come from the observation (during playback, of
## the moment shown: BattleProjection), the units' places from the
## observation or, between two ticks, from the playback frames.
func _battle_squads() -> Array:
	var playing := not _play.is_empty()
	var by := _units_at_frame() if playing else _units_observed()
	var info := {}
	for sq: Dictionary in _obs.get("squads", []):
		info[sq["id"]] = sq
	var viewer := int(_obs.get("player", -1))
	var out := []
	for id: int in (by if playing else info):
		var d: Dictionary = (info.get(id, {}) as Dictionary).duplicate()
		# A squad off the field (an arena creature on the bench keeps its last
		# point in the state) is known to its side but stands nowhere.
		if not d.get("on_field", true) or d.get("destroyed", false) or d.get("withdrawn", false):
			continue
		if by.has(id):
			d.merge(by[id], true)
		else:
			d["pts"] = [Vector2(d["x"], d["y"]) / ONE]
		if not playing:
			d["own"] = bool(d.get("full", int(d["player"]) == viewer))
			# Live, only units shown in full can be seen firing: their hold
			# reason is known. Other fire is not observable per unit (cooldown
			# is fog); playback has the turn's volleys.
			var fired := []
			for j in (d["pts"] as Array).size():
				fired.append(d["own"] and j < (d.get("holds", []) as Array).size() \
					and StatusMarks.live_fired(int(d["acts"][j]), int(d["holds"][j])))
			d["fired"] = fired
		d["target_name"] = String((info.get(d.get("target", -1), {}) as Dictionary).get("name", ""))
		var c := Vector2.ZERO
		for p: Vector2 in d["pts"]:
			c += p
		d["c"] = c / maxf((d["pts"] as Array).size(), 1.0)
		out.append(d)
	out.sort_custom(ContextView._front_after)
	return out


## Squad ID -> its units as the observation has them, in _battle_squads' keys.
func _units_observed() -> Dictionary:
	var by := {}
	for u: Dictionary in _obs.get("units", []):
		if not by.has(u["squad"]):
			by[u["squad"]] = {"pts": [], "uids": [], "tmpls": [], "body": [], "uhp": [], "acts": [], "holds": [], "reload": [], "cooldown": []}
		var b: Dictionary = by[u["squad"]]
		(b["pts"] as Array).append(Vector2(u["x"], u["y"]) / ONE)
		(b["uids"] as Array).append(u["id"])
		(b["tmpls"] as Array).append(u.get("tmpl", ""))
		(b["body"] as Array).append(float(u.get("body", 0)) / ONE)
		(b["uhp"] as Array).append(clampf(float(u["hp"]) / maxf(float(u.get("hp_max", u["hp"])), 1.0), 0.0, 1.0))
		(b["acts"] as Array).append(int(u.get("acts", 0)))
		(b["holds"] as Array).append(int(u.get("hold", -1)))
		(b["reload"] as Array).append(int(u.get("reload", 0)))
		(b["cooldown"] as Array).append(int(u.get("cooldown", 0)))
	return by


## The same from the playback frame shown, the units part of the way to their
## places in the next frame, with the volleys that land there ("fired").
func _units_at_frame() -> Dictionary:
	var by := {}
	var frames: Array = _play["frames"]
	var f := _frame_f()
	var i := mini(int(f), frames.size() - 1)
	var a: Dictionary = frames[i]
	var b: Dictionary = frames[mini(i + 1, frames.size() - 1)]
	var shooters := _shooters_at(i)
	for id: int in a:
		var sa: Dictionary = a[id]
		var pts: Array = (sa["units"] as Array).duplicate()
		if b.has(id):
			var to := {}
			var sb: Dictionary = b[id]
			for j in (sb["ids"] as Array).size():
				to[sb["ids"][j]] = sb["units"][j]
			for j in pts.size():
				if to.has(sa["ids"][j]):
					pts[j] = (pts[j] as Vector2).lerp(to[sa["ids"][j]], f - i)
		var fired := []
		for uid: Variant in sa["ids"]:
			fired.append(shooters.has(uid))
		by[id] = {"id": id, "player": sa["player"], "facing": sa["facing"], "pts": pts, "alive": pts.size(),
			"uids": sa["ids"], "tmpls": sa.get("tmpls", []), "body": sa.get("body", []), "uhp": sa.get("hp", []), "acts": sa.get("acts", []),
			"activity": sa.get("activity", -1), "own": sa.has("holds"), "fired": fired}
		if sa.has("holds"):
			by[id].merge({"holds": sa["holds"], "reload": sa.get("reload", []), "cooldown": sa.get("cooldown", [])})
	return by


## Draw order (sw-txnj.21): squads further down the screen are nearer the
## viewer, so they draw later, over the ones behind.
static func _front_after(a: Dictionary, b: Dictionary) -> bool:
	var ay: float = (a["c"] as Vector2).y
	var by: float = (b["c"] as Vector2).y
	return ay < by if ay != by else int(a["id"]) < int(b["id"])


## The units that fired at playback frame `i`: their volleys land there (the
## frame after the tick they fired in, as the shot trace has it).
func _shooters_at(i: int) -> Dictionary:
	var out := {}
	for v: Array in _play.get("volleys", []):
		if int(v[0]) == i:
			out[v[1]] = true
	return out


## With one own squad selected (sw-kys.7), what it can do about each visible
## enemy: a red crosshair ring where it has a shot, a grey dashed ring where
## the enemy is in range but no unit has a line of fire, and an eye mark on
## enemies it sees only through allies' spotting ("spotted").
func _draw_fire_cues(font: Font, pos: Dictionary, selected: Array) -> void:
	if compact or selected.size() != 1 or not _play.is_empty():
		return
	var me: Dictionary = {}
	for d: Dictionary in _shown:
		if d["id"] == selected[0] and d.has("fire"):
			me = d
	if me.is_empty():
		return
	var fire: Dictionary = me["fire"]
	var sees: Array = me.get("sees", [])
	for d: Dictionary in _shown:
		var id: int = d["id"]
		if d["player"] == me["player"] or not pos.has(id):
			continue
		var c: Vector2 = pos[id]
		var r := 16.0
		var ring := Rect2(c - Vector2(r, r), Vector2(2.0 * r, 2.0 * r))
		match String(fire.get(id, "")):
			"shot":
				draw_arc(c, r, 0, TAU, 28, BATTLE, 2.0)
				for a in 4:
					var v := Vector2.from_angle(a * TAU / 4.0)
					draw_line(c + v * (r - 4.0), c + v * (r + 5.0), BATTLE, 2.0)
				_say(font, c + Vector2(r + 4, r + 10), "in range", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BATTLE)
				_marks.append({"kind": StatusMarks.IN_RANGE, "rect": ring, "own": false})
			"blocked":
				_dashed_circle(c, r, Color(TEXT, 0.6))
				_say(font, c + Vector2(r + 4, r + 10), "no line of fire", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(TEXT, 0.7))
				_marks.append({"kind": StatusMarks.NO_LOS, "rect": ring, "own": false})
		if not sees.has(id):
			var tw := font.get_string_size("spotted", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var eye := c + Vector2(-r - 12, 0)
			_eye(eye, Color(SELECT, 0.9))
			_say(font, c + Vector2(-r - 22 - tw, 4), "spotted", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(SELECT, 0.85))
			_marks.append({"kind": StatusMarks.SPOTTED, "rect": Rect2(eye - Vector2(9, 7), Vector2(18, 14)), "own": false})


func _dashed_circle(c: Vector2, r: float, col: Color) -> void:
	var n := 16
	for i in n:
		if i % 2 == 0:
			draw_arc(c, r, i * TAU / n, (i + 1) * TAU / n, 4, col, 1.5)


## A small eye glyph: seen through someone else's eyes.
func _eye(c: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0 * PI
		pts.append(c + Vector2(cos(t) * 7.0, -sin(t) * 4.0))
	for i in range(11, 0, -1):
		var t := float(i) / 12.0 * PI
		pts.append(c + Vector2(cos(t) * 7.0, sin(t) * 4.0))
	pts.append(pts[0])
	draw_polyline(pts, col, 1.5)
	draw_circle(c, 2.0, col)


## One squad: its units as dots inside a tinted footprint, an arrow for
## its facing, its name and strength, and (own squads) a health bar.
## Selected, hovered or inspected squads also show their weapon range, and
## own selected ones their sight. Returns the footprint's radius in pixels.
func _draw_squad(d: Dictionary, area: Rect2, k: float, font: Font, is_selected: bool, marked: bool) -> float:
	var col: Color = TeamPalette.color(d["player"], TEXT)
	var c: Vector2 = area.position + (d["c"] as Vector2) * k
	var spread := 0.0
	for p: Vector2 in d["pts"]:
		spread = maxf(spread, p.distance_to(d["c"]))
	var r := spread * k + (3.0 if compact else 6.0)
	if not compact and lod_for(k) == LOD_FAR:
		r = maxf(r, COUNTER_PX * 0.56)
	if not compact and (is_selected or marked):
		var reach := float(d.get("range", 0)) / ONE * k
		if reach > 0.0:
			draw_arc(c, reach, 0, TAU, 64, Color(col, 0.7), 1.0)
			draw_circle(c, reach, Color(col, 0.05))
			if marked or (_overlay.get("selected", []) as Array).size() == 1:
				_say(font, c + Vector2(-40, -reach - 3), "range %d m" % int(float(d["range"]) / ONE), HORIZONTAL_ALIGNMENT_CENTER, 80, 12, Color(col.lightened(0.4), 0.9))
				_marks.append({"kind": StatusMarks.RANGE, "rect": Rect2(c + Vector2(-40, -reach - 16), Vector2(80, 14)), "own": d.get("own", false)})
		var sight := float(d.get("sight", 0)) / ONE * k
		if is_selected and sight > 0.0 and (_overlay.get("selected", []) as Array).size() == 1:
			draw_arc(c, sight, 0, TAU, 96, Color(1, 1, 1, 0.22), 1.0)
			_say(font, c + Vector2(-40, sight + 12), "sight %d m" % int(float(d["sight"]) / ONE), HORIZONTAL_ALIGNMENT_CENTER, 80, 12, Color(1, 1, 1, 0.5))
	# The footprint follows the formation: a soft disc under every unit.
	var ur := maxf(1.2 if compact else 2.6, 0.45 * k)
	var halo := ur + (2.0 if compact else 5.0)
	var ang := float(d.get("facing", 0)) / TURN * TAU
	var dir := Vector2(cos(ang), sin(ang))
	var front := 0.0
	var top := c.y
	var sprite: Texture2D = art.texture(String(d["template"])) if art != null and d.has("template") else null
	var squad_anim: ArtSprite = art.sprite(String(d["template"])) if art != null and d.has("template") else null
	var tmpls: Array = d.get("tmpls", [])
	# Detail by zoom (sw-iqil): far, a squad is one counter over a dot per
	# unit; mid, each unit is its still icon; near, its animated sprite.
	var lod := LOD_NEAR if compact else lod_for(k)
	var arted := not compact and lod != LOD_FAR and art != null and (sprite != null or squad_anim != null
		or (not tmpls.is_empty() and (art.has_art(String(tmpls[0])) or art.has_sprite(String(tmpls[0])))))
	for p: Vector2 in d["pts"]:
		var at := area.position + p * k
		if not arted:  # unit art brings its own team-coloured shadow
			draw_circle(at, halo, Color(col, 0.22))
		front = maxf(front, (at - c).dot(dir))
		top = minf(top, at.y - _unit_lift(p))
	# Each unit as its own art (sw-aba), on a team-coloured shadow, with
	# its health bar and activity tray; a dot without art or when compact.
	var bodies: Array = d.get("body", [])
	var least := LONE_PX if (d["pts"] as Array).size() == 1 and not compact else 0.0
	var sz := maxf(_unit_px(k, float(bodies[0]) if not bodies.is_empty() else 0.0), least)
	var uids: Array = d.get("uids", [])
	var uhp: Array = d.get("uhp", [])
	var acts: Array = d.get("acts", [])
	var playing := not _play.is_empty() and _fx != null
	var tilt: Dictionary = _fx.recoil(_frame_f()) if playing else {}
	var flash: Dictionary = _fx.flashes(_frame_f()) if playing else {}
	var per_unit := false
	var art_h := sz * 0.85  # how far unit art reaches above its feet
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
		var u_sz := maxf(_unit_px(k, float(bodies[j]) if j < bodies.size() else 0.0), least)
		var tex: Texture2D = art.texture(tid) if art != null and not tid.is_empty() else null
		if tex == null:
			tex = sprite
		var anim: ArtSprite = art.sprite(tid) if art != null and not tid.is_empty() else null
		if anim == null:
			anim = squad_anim
		if not compact and anim != null and (lod == LOD_NEAR or (lod == LOD_MID and tex == null)):
			per_unit = true
			var a_uid: int = uids[j] if j < uids.size() else -1
			var a_lift := _unit_lift(d["pts"][j])
			var a_act := int(acts[j]) if j < acts.size() else 0
			var a_fired := j < fired.size() and bool(fired[j])
			var a_sz := u_sz
			art_h = maxf(art_h, a_sz * 1.3)
			_draw_animated(anim, ContextView.anim_for(a_act, a_fired), ang, at, a_sz, col, float(tilt.get(a_uid, 0.0)), float(flash.get(a_uid, 0.0)), a_lift)
			if a_lift > 0.0:
				_draw_pennant(at, sz, roundi(a_lift / BattleHeight.LIFT_PX), font)
			var a_hold := int(holds[j]) if own and j < holds.size() else -1
			status.append({"at": at + Vector2(0, -a_lift - a_sz * 1.3 - 3.0), "hp": float(uhp[j]) if j < uhp.size() else -1.0,
				"size": a_sz, "squad": d["id"], "own": own, "hold": a_hold,
				"reload": int(reloads[j]) if own and j < reloads.size() else 0,
				"cooldown": int(cooldowns[j]) if own and j < cooldowns.size() else 0, "target": target,
				"kinds": StatusMarks.unit_kinds(own, a_act, a_hold, a_fired)})
			continue
		if compact or lod == LOD_FAR or tex == null:
			var dot_lift := _unit_lift(d["pts"][j])
			draw_circle(at + Vector2(0.0, -dot_lift), ur, col)  # the ground halo stays at the cell
			if dot_lift > 0.0:
				_draw_pennant(at, sz, roundi(dot_lift / BattleHeight.LIFT_PX), font)
			continue
		per_unit = true
		var uid: int = uids[j] if j < uids.size() else -1
		var lift := _unit_lift(d["pts"][j])
		_draw_unit(tex, tid, at, u_sz, col, float(tilt.get(uid, 0.0)), float(flash.get(uid, 0.0)), lift)
		if lift > 0.0:
			_draw_pennant(at, sz, roundi(lift / BattleHeight.LIFT_PX), font)
		var act := int(acts[j]) if j < acts.size() else 0
		var hold := int(holds[j]) if own and j < holds.size() else -1
		var reload := int(reloads[j]) if own and j < reloads.size() else 0
		var cool := int(cooldowns[j]) if own and j < cooldowns.size() else 0
		status.append({"at": at + Vector2(0, -lift - sz * 0.85 - 3.0), "hp": float(uhp[j]) if j < uhp.size() else -1.0,
			"size": sz, "squad": d["id"], "own": own, "hold": hold, "reload": reload, "cooldown": cool, "target": target,
			"kinds": StatusMarks.unit_kinds(own, act, hold, j < fired.size() and bool(fired[j]))})
	# Bars over every sprite, so a neighbour never hides one.
	for st: Dictionary in status:
		_draw_unit_status(st)
	if per_unit:
		top -= art_h + 5.0
	var counter: Texture2D = null
	if lod == LOD_FAR and not compact:
		counter = sprite if sprite != null else (art.texture(String(tmpls[0])) if art != null and not tmpls.is_empty() else null)
		top = minf(top, c.y - COUNTER_PX * 0.5 - 2.0)
		_draw_counter(c, counter, col, d)
	# Facing: an arrow ahead of the front rank.
	var side := dir.orthogonal() * (3.0 if compact else 5.0)
	if lod == LOD_FAR and not compact:
		front = maxf(front, COUNTER_PX * 0.5)
	var base := c + dir * (front + halo + 2.0)
	draw_colored_polygon(PackedVector2Array([base + dir * (5.0 if compact else 9.0), base + side, base - side]), col.lightened(0.35))
	if is_selected:
		draw_arc(c, r + 4.0, 0, TAU, 40, SELECT, 2.5, true)
	elif marked:
		draw_arc(c, r + 3.0, 0, TAU, 28, Color(1, 1, 1, 0.7), 1.0)
	var foot := Rect2(c, Vector2.ZERO)
	for p: Vector2 in d["pts"]:
		foot = foot.expand(area.position + p * k)
	drawn.append({"kind": "footprint", "squad": d["id"], "player": d["player"], "rect": foot.grow(halo)})
	# All the squad draws, for what is hovered (squad_rect): each unit's art
	# at its size (lifted on raised ground) and the bars over it, the counter.
	var body := foot.grow(halo)
	for j in (d["pts"] as Array).size():
		var at := area.position + (d["pts"][j] as Vector2) * k
		var u := maxf(_unit_px(k, float(bodies[j]) if j < bodies.size() else 0.0), least) if per_unit else ur * 2.0
		var up := _unit_lift(d["pts"][j]) + (art_h + 12.0 if per_unit else ur)
		body = body.merge(Rect2(at.x - u * 0.5, at.y - up, u, up + u * 0.25))
	if counter != null or (lod == LOD_FAR and not compact):
		body = body.merge(Rect2(c - Vector2.ONE * COUNTER_PX * 0.5, Vector2.ONE * COUNTER_PX))
	drawn.append({"kind": "body", "squad": d["id"], "player": d["player"], "rect": body})
	if compact or not d.has("name"):
		return r
	top -= halo + (5.0 if is_selected or marked else 0.0)
	var text := "%s %d/%d · P%d" % [d["name"], int(d.get("alive", 0)), int(d.get("size", 0)), int(d["player"])]
	# Dimmed labels keep WCAG AA (4.5:1) over the field: 0.75 gave 3.7-4.0:1 on the fire_cues mock (sw-tho3.12).
	var fg := TEXT if is_selected or marked else Color(TEXT, 0.92)
	# The name plate is queued, not drawn: LabelLayout places it above the
	# squad, else below it, else collapses it to a side-number glyph, else
	# hides it (GDD 08 §8.3, sw-nlv4.12).
	var tsz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	var tw_drawn := minf(tsz.x, 140.0)
	var asc := font.get_ascent(12)
	# No unit art: one badge left of the text, inside the label's rect.
	var badge: Texture2D = sprite if not per_unit and counter == null else null
	var pad := 18.0 if badge != null else 0.0
	var lsz := Vector2(tw_drawn + pad, tsz.y)
	var lx := c.x - tw_drawn / 2.0 - pad
	var above := Rect2(Vector2(lx, top - 7 - asc), lsz)
	var below := Rect2(Vector2(lx, foot.end.y + halo + 4.0), lsz)
	var prio := LabelLayout.SELECTED if is_selected else (LabelLayout.HOVERED if marked else (LabelLayout.OWN if own else LabelLayout.ENEMY))
	_queue_label({"text": text, "rects": [above, below], "priority": prio, "fs": 12, "fg": fg, "pad": pad, "badge": badge,
		"glyph": Rect2(Vector2(c.x - 7.0, top - 7 - asc * 0.5 - 7.0), Vector2(14, 14)),
		"squad": d["id"], "player": d["player"]})
	var hp_max := float(d.get("hp_max", 0))
	if hp_max > 0.0:
		var frac := clampf(1.0 - float(d.get("hp_lost", 0)) / hp_max, 0.0, 1.0)
		draw_rect(Rect2(Vector2(c.x - 18, top - 6), Vector2(36, 5)), Color(0, 0, 0, 0.75))
		draw_rect(Rect2(Vector2(c.x - 17, top - 5), Vector2(34 * frac, 3)), Color("7bd389") if frac > 0.5 else BATTLE)
	return r


## Detail levels by zoom (sw-iqil), from how many pixels a 2.6 m unit gets.
const LOD_FAR := 0
const LOD_MID := 1
const LOD_NEAR := 2
const UNIT_M := 2.6
## The zoom clamp on a unit's drawn size (pixels): never smaller (legible),
## never larger (the closest zoom).
const UNIT_PX_MIN := 10.0
const UNIT_PX_MAX := 160.0
## Below this many pixels a unit is a dot and its squad one counter.
const LOD_MID_PX := 11.0
## From this many pixels units are drawn animated.
const LOD_NEAR_PX := 26.0
const COUNTER_PX := 34.0
## A squad of one unit (a creature) is drawn at least this large.
const LONE_PX := 32.0


## The detail level at `k` pixels per metre: LOD_FAR, LOD_MID or LOD_NEAR.
static func lod_for(k: float) -> int:
	var px := k * UNIT_M
	if px < LOD_MID_PX:
		return LOD_FAR
	return LOD_MID if px < LOD_NEAR_PX else LOD_NEAR


## A squad seen from far: a team-coloured counter at its centre with its
## icon (or its initial), over the dots of its units.
func _draw_counter(c: Vector2, icon: Texture2D, col: Color, d: Dictionary) -> void:
	var half := COUNTER_PX * 0.5
	var box := Rect2(c - Vector2(half, half), Vector2(COUNTER_PX, COUNTER_PX))
	_draw_plate(c, half, col, int(d.get("player", 1)))
	if icon != null:
		draw_texture_rect(icon, Rect2((c - Vector2(12, 12)).round(), Vector2(24, 24)), false)
	elif d.has("name"):
		var font := get_theme_default_font()
		_say(font, box.position + Vector2(0, half + 4), String(d["name"]).left(1), HORIZONTAL_ALIGNMENT_CENTER, COUNTER_PX, 12, col.lightened(0.4))


## A unit's art size in pixels at `k` pixels per metre: its body size in
## metres (BattleRules.ut_body, from the ruleset's body_m by size class; UNIT_M
## when unknown) times k (sw-txnj.21). Only the zoom clamps it, the same for
## every unit (UNIT_PX_MIN for legibility far out, UNIT_PX_MAX at the closest
## zoom); a unit's neighbours never change its size.
static func _unit_px(k: float, body_m: float = 0.0) -> float:
	return clampf(k * (body_m if body_m > 0.0 else UNIT_M), UNIT_PX_MIN, UNIT_PX_MAX)


## One unit's art standing at `at` (its feet), tilted by `tilt` radians
## about its feet (recoil), on a team-coloured shadow; `flash` (0..1) rings
## it in yellow-white and brightens it (a hit).
## `lift` (pixels) draws the sprite that far above its feet (raised ground,
## BattleHeight); the ground disc stays at the true cell.
func _draw_unit(tex: Texture2D, tmpl: String, at: Vector2, sz: float, col: Color, tilt: float, flash: float, lift: float = 0.0) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, sz * 0.42, Color(col, 0.85))
	draw_set_transform(at + Vector2(0.0, -lift), tilt, Vector2.ONE)
	var rect := Rect2(Vector2(-sz * 0.5, -sz * 0.85), Vector2(sz, sz))
	var sil := _silhouette(tmpl, tex) if flash > 0.0 else null
	if sil != null:
		var ring := Color(1.0, 0.95, 0.55, flash)
		for o: Vector2 in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
			draw_texture_rect(sil, Rect2(rect.position + o, rect.size), false, ring)
	draw_texture_rect(tex, rect, false)
	if sil != null:
		draw_texture_rect(sil, rect, false, Color(1.0, 1.0, 0.85, 0.45 * flash))
	draw_set_transform(Vector2.ZERO)


## The animation for a unit's activity bits (BattleSession.ACT_*): attack
## while it fires, move while it moves, else idle.
static func anim_for(acts: int, fired: bool) -> String:
	if fired or acts & BattleSession.ACT_ATTACKING != 0:
		return ArtSprite.ATTACK
	if acts & BattleSession.ACT_MOVING != 0:
		return ArtSprite.MOVE
	return ArtSprite.IDLE


## One unit's animated art (ArtSprite) with its feet at `at`: `anim` facing
## `angle` (screen radians), on a team-coloured shadow; about 1.3 `sz` tall.
## `flash` rings it in yellow-white (a hit), `tilt` leans it (recoil).
func _draw_animated(spr: ArtSprite, anim: String, angle: float, at: Vector2, sz: float, col: Color, tilt: float, flash: float, lift: float) -> void:
	_animating = true
	var scale := sz * 1.3 / maxf(float(spr.ay), 1.0)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, sz * 0.45, Color(col, 0.85))
	draw_set_transform(at + Vector2(0.0, -lift), tilt, Vector2.ONE)
	var t := Time.get_ticks_msec() / 1000.0
	var tex := spr.texture(anim)
	var src := spr.region(anim, angle, t)
	var rect := spr.rect_at(Vector2.ZERO, scale)
	if flash > 0.0:
		var ring := Color(1.0, 0.95, 0.55, flash)
		for o: Vector2 in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
			draw_texture_rect_region(tex, Rect2(rect.position + o, rect.size), src, ring)
	draw_texture_rect_region(tex, rect, src)
	draw_set_transform(Vector2.ZERO)


func _process(delta: float) -> void:
	if not _animating or not is_visible_in_tree():
		return
	_anim_wait -= delta
	if _anim_wait <= 0.0:
		_anim_wait = 1.0 / ANIM_HZ
		queue_redraw()


## A unit's art as a white silhouette (cached per template), or null.
func _silhouette(tmpl: String, tex: Texture2D) -> Texture2D:
	var key := tmpl if not tmpl.is_empty() else str(tex.get_rid())
	if _silhouettes.has(key):
		return _silhouettes[key]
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
	_silhouettes[key] = sil
	return sil


## Tray mark colours by kind (StatusMarks); the shapes carry the meaning
## too, so colour is never the only cue.
const TRAY_COLORS: Dictionary = {
	StatusMarks.MOVING: Color("9fd0ff"), StatusMarks.ENGAGED: Color("ff9a5c"),
	StatusMarks.RELOADING: Color("f2d25c"), StatusMarks.HOLDING: Color("dde2ea"),
	StatusMarks.COOLDOWN: Color("8fd6c6"),
}


## A unit's status row centred over its position: its health bar (`hp` 0..1,
## < 0 for unknown) with its tray of marks to the right. `info` is the unit's
## entry from _draw_squad: "at", "hp", "kinds" (StatusMarks.unit_kinds) and
## what each mark's tooltip reads ("squad", "own", "hold", "reload",
## "cooldown", "target").
func _draw_unit_status(info: Dictionary) -> void:
	var at: Vector2 = info["at"]
	var hp: float = info["hp"]
	var w := clampf(info.get("size", 12.0) * 0.7, 8.0, 18.0)
	var x := at.x - w * 0.5
	var base := {"squad": info["squad"], "own": info["own"], "hold": info["hold"], "target": info["target"],
		"reload": info["reload"], "cooldown": info["cooldown"], "ticks": 0}
	if hp >= 0.0:
		var bar := Rect2(Vector2(x, at.y - 1.0), Vector2(w, 2.0))
		draw_rect(bar.grow(0.75), Color(0, 0, 0, 0.75))
		var hc := Color("74d18a") if hp > 0.6 else (Color("e6c450") if hp > 0.3 else BATTLE)
		draw_rect(Rect2(bar.position, Vector2(w * hp, bar.size.y)), hc)
		_marks.append(base.merged({"kind": StatusMarks.HEALTH, "rect": bar.grow(2.5), "value": hp}))
	var g := 5.0
	var cx := x + w + 2.0 + g * 0.5
	for kind: String in info["kinds"]:
		var c := Vector2(cx, at.y)
		draw_rect(Rect2(c - Vector2(g * 0.5 + 1, g * 0.5 + 1), Vector2(g + 2, g + 2)), Color(0, 0, 0, 0.65))
		_tray_glyph(kind, c, g * 0.5, TRAY_COLORS[kind])
		var ticks := int(info["cooldown"]) if kind == StatusMarks.COOLDOWN else int(info["reload"])
		_marks.append(base.merged({"kind": kind, "rect": Rect2(c - Vector2(g * 0.5 + 1, g * 0.5 + 1), Vector2(g + 2, g + 2)).grow(1.0), "ticks": ticks}, true))
		cx += g + 3.0


## Tiny tray marks, one shape per kind: a chevron (moving), a crosshair
## (fired), a turning arrow (reloading), a filled square (holding fire) and
## an hourglass (cooling down).
func _tray_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
	match kind:
		StatusMarks.MOVING:
			draw_polyline(PackedVector2Array([c + Vector2(-r * 0.6, -r), c + Vector2(r * 0.6, 0), c + Vector2(-r * 0.6, r)]), col, 1.2)
		StatusMarks.ENGAGED:
			draw_arc(c, r * 0.75, 0, TAU, 10, col, 1.0)
			draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), col, 1.0)
			draw_line(c + Vector2(0, -r), c + Vector2(0, r), col, 1.0)
		StatusMarks.RELOADING:
			draw_arc(c, r * 0.8, -PI * 0.5, PI, 8, col, 1.2)
			draw_line(c + Vector2(0, -r * 0.8), c + Vector2(r * 0.5, -r * 1.2), col, 1.2)
			draw_line(c + Vector2(0, -r * 0.8), c + Vector2(r * 0.5, -r * 0.3), col, 1.2)
		StatusMarks.HOLDING:
			draw_rect(Rect2(c - Vector2(r * 0.8, r * 0.8), Vector2(r * 1.6, r * 1.6)), col)
		StatusMarks.COOLDOWN:
			var h := r * 0.7
			draw_line(c + Vector2(-h, -r), c + Vector2(h, -r), col, 1.2)
			draw_line(c + Vector2(-h, r), c + Vector2(h, r), col, 1.2)
			draw_line(c + Vector2(-h, -r), c + Vector2(h, r), col, 1.0)
			draw_line(c + Vector2(h, -r), c + Vector2(-h, r), col, 1.0)


## The playback moment as a frame index (float).
func _frame_f() -> float:
	if _play_frame >= 0:
		return float(_play_frame)
	return _play_t * float(maxi((_play.get("frames", []) as Array).size() - 1, 0))


## The played-back turn's effects (sw-aba): units just killed toppling and
## fading, projectiles in flight, and floating damage and "miss" text.
func _draw_fx(area: Rect2, k: float, font: Font) -> void:
	var f := _frame_f()
	var sz := _unit_px(k)
	if not compact:
		for d: Dictionary in _fx.dying(f):
			var tid := String(d["tmpl"])
			var tex: Texture2D = art.texture(tid) if art != null and not tid.is_empty() else null
			var at := area.position + (d["pos"] as Vector2) * k
			var fade: float = d["fade"]
			if tex != null:
				draw_set_transform(at, (1.0 - fade) * 1.2, Vector2.ONE)
				draw_texture_rect(tex, Rect2(Vector2(-sz * 0.5, -sz * 0.85), Vector2(sz, sz)), false, Color(1, 0.7, 0.6, fade))
				draw_set_transform(Vector2.ZERO)
			else:
				draw_circle(at, 3.0, Color(BATTLE, fade))
	_draw_areas(area, k, f)
	_draw_comings(area, k, f, font)
	var centres := {}
	for d: Dictionary in _shown:
		centres[int(d["id"])] = d["c"]
	EventMarks.draw(self, font, area.position, k, _fx.marks_at(f), func(sid: int) -> Variant: return centres.get(sid),
		_ability_names(_play.get("rules")), compact)
	for p: Dictionary in _fx.projectiles(f):
		var col: Color = TeamPalette.color(p["player"], TEXT)
		# A shot into a unit already doomed by queued fire: tinted red, so the
		# overkill shows as it happens (sw-pd2l.11).
		if p["covered"]:
			col = col.lerp(OVERKILL_TINT, 0.85)
		var head := area.position + (p["at"] as Vector2) * k
		var tail := area.position + (p["tail"] as Vector2) * k
		if not area.has_point(head):  # a miss leaving the field
			continue
		var a: float = p["alpha"]
		if p.get("kind", "") == "lob":
			# A lob: its shadow on the ground, the glob up its arc.
			var up := Vector2(0, -float(p["height"]) * k)
			draw_circle(head, 2.0 if compact else 3.0, Color(0, 0, 0, 0.35))
			draw_line(tail + up, head + up, Color(col.lightened(0.4), 0.6), 2.0 if compact else 3.0)
			draw_circle(head + up, 2.0 if compact else 4.5, Color(col.lightened(0.2), 0.9))
			draw_circle(head + up, 1.0 if compact else 2.2, Color(1.0, 0.95, 0.75, 1.0))
			continue
		draw_line(tail, head, Color(col.lightened(0.5), 0.55 * a), 1.0 if compact else 2.0)
		draw_circle(head, 1.5 if compact else 3.5, Color(col.lightened(0.3), 0.35 * a))
		draw_circle(head, 1.0 if compact else 2.0, Color(1.0, 0.97, 0.8, a))
	if compact:
		return
	for t: Dictionary in _fx.floaters(f):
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
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.8 * a))
		_say(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## The areas effects touch (sw-l1su.67): where each lob will land (a ring
## that fills as it falls), area bursts and point abilities ringing out to
## their radius, strikes slashing across the unit hit, and targeted or self
## abilities as a link and a ring (green on its own side, red on a foe).
func _draw_areas(area: Rect2, k: float, f: float) -> void:
	for l: Dictionary in _fx.landings(f):
		var at := area.position + (l["at"] as Vector2) * k
		var rad := float(l["radius"]) * k
		var col: Color = TeamPalette.color(l["player"], TEXT)
		var p: float = l["progress"]
		draw_circle(at, rad, Color(col, 0.10))
		draw_circle(at, rad * p, Color(col, 0.18 + 0.22 * p))
		draw_arc(at, rad, 0.0, TAU, 32, Color(col.lightened(0.35), 0.65 + 0.35 * p), 2.0)
		draw_line(at + Vector2(-3, 0), at + Vector2(3, 0), Color(col.lightened(0.3), 0.8), 1.0)
		draw_line(at + Vector2(0, -3), at + Vector2(0, 3), Color(col.lightened(0.3), 0.8), 1.0)
	for b: Dictionary in _fx.bursts(f):
		var at := area.position + (b["at"] as Vector2) * k
		var age: float = b["age"]
		var col := _effect_color(String(b["affects"]), int(b["player"]))
		var rad := float(b["radius"]) * k
		draw_circle(at, rad * (0.4 + 0.6 * age), Color(col, 0.35 * (1.0 - age)))
		draw_arc(at, rad, 0.0, TAU, 40, Color(col.lightened(0.3), 0.9 * (1.0 - age)), 2.0)
	for s: Dictionary in _fx.strikes(f):
		var to := area.position + (s["to"] as Vector2) * k
		var from := area.position + (s["from"] as Vector2) * k
		var dir := (to - from).normalized() if to != from else Vector2.RIGHT
		var side := dir.orthogonal() * 6.0
		var a := 1.0 - float(s["age"])
		var col := Color(1.0, 0.95, 0.8, a) if s["hit"] else Color(0.7, 0.72, 0.76, 0.6 * a)
		for j in [-1, 0, 1]:
			var o: Vector2 = side * 0.5 * float(j) + dir * 2.0 * float(j)
			draw_line(to - side + o, to + side + o, col, 2.0)
	for u: Dictionary in _fx.ability_marks(f):
		var from := area.position + (u["from"] as Vector2) * k
		var a := 1.0 - float(u["age"])
		var col := Color(0.45, 0.9, 0.55) if u["ally"] else Color(0.95, 0.4, 0.35)
		if u["to"] == null:
			draw_arc(from, 10.0 + 8.0 * float(u["age"]), 0.0, TAU, 32, Color(col, a), 2.0)
		else:
			var to := area.position + (u["to"] as Vector2) * k
			draw_line(from, to, Color(col, 0.6 * a), 2.0)
			draw_arc(to, 9.0, 0.0, TAU, 32, Color(col, a), 2.0)


## Landings and recalls (sw-l1su.38, BattleFx.comings): a landing rings out
## from where the squad comes down, a recall rings in to where it left,
## each with its word, so the shape and the text tell them apart.
func _draw_comings(area: Rect2, k: float, f: float, font: Font) -> void:
	for c: Dictionary in _fx.comings(f):
		var at := area.position + (c["pos"] as Vector2) * k
		var age: float = c["age"]
		var col: Color = TeamPalette.color(c["player"], TEXT)
		var lands := String(c["kind"]) == "lands"
		var r := (6.0 + 22.0 * age) if lands else (28.0 - 22.0 * age)
		draw_arc(at, r, 0.0, TAU, 32, Color(col.lightened(0.4), 1.0 - age), 2.5)
		draw_arc(at, r * 0.6, 0.0, TAU, 24, Color(col.lightened(0.2), 0.6 * (1.0 - age)), 1.5)
		if not compact:
			var text := "lands" if lands else "recalled"
			draw_string_outline(font, at + Vector2(-16, -r - 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8 * (1.0 - age)))
			_say(font, at + Vector2(-16, -r - 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(col.lightened(0.5), 1.0 - age))


## Ability ID -> display name of `rules` (cached per rules), for the marks.
var _ab_names_of: BattleRules
var _ab_names: Dictionary = {}
func _ability_names(rules: Variant) -> Dictionary:
	if not rules is BattleRules:
		return {}
	if rules != _ab_names_of:
		_ab_names_of = rules
		_ab_names = {}
		for i in (rules as BattleRules).ab_ids.size():
			_ab_names[(rules as BattleRules).ab_ids[i]] = (rules as BattleRules).ab_names[i]
	return _ab_names


## Burst colour by whom it touches: foes red-orange, allies green, both the
## user's team colour.
func _effect_color(affects: String, player: int) -> Color:
	match affects:
		"enemies":
			return Color(0.98, 0.55, 0.3)
		"allies":
			return Color(0.45, 0.9, 0.55)
	return TeamPalette.color(player, TEXT)


## Zones: who holds each and how far its control has built.
## Deployment areas while the battle deploys (overlay "deploy"): the
## player's own lit and outlined, every other side's hatched and labelled,
## so the difference is shape and text as well as colour (sw-ijp.5).
func _draw_deploy_areas(font: Font, area: Rect2, k: float) -> void:
	var dep: Dictionary = _overlay.get("deploy", {})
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
		var col: Color = TeamPalette.color(p, TEXT)
		if p == me:
			draw_rect(r, Color(col, 0.14))
			draw_rect(r, Color(col, 0.9), false, 2.0)
			if not compact:
				var mine := "Your arrival area" if a.get("arrival", false) else "Your deployment area"
				_queue_area_label(font, r, [[mine, 12]], col.lightened(0.4))
			continue
		_hatch(r, Color(col, 0.35), 10.0)
		draw_rect(r, Color(col, 0.6), false, 1.0)
		if not compact:
			_queue_area_label(font, r, [["Player %d deploys here" % p, 12], ["hidden until Reveal", 11]], col.lightened(0.4))


## A deploy arc (the arena's, sw-l1su.68, .96): a half-disc from the middle
## of the side's edge, cut to the field ("arc": {"centre", "radius" m}); its
## own side's brighter, brighter still while "active" (placing), with its
## "text". Chosen landing points (deploy "landings": [{"at" m, "text"}]) get
## a pin.
func _draw_deploy_arc(font: Font, area: Rect2, k: float, a: Dictionary, mine: bool) -> void:
	var arc: Dictionary = a["arc"]
	var c: Vector2 = arc["centre"]
	var field := Vector2(float(_obs.get("width", 0)), float(_obs.get("height", 0)))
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
			draw_colored_polygon(PackedVector2Array([at, pts[i - 1], pts[i]]), fill)
	if not mine:
		# Hatched as well as fainter, so the difference is not colour alone.
		draw_polyline(pts, Color(col, 0.3), 1.0)
	else:
		draw_polyline(pts, Color(col, 0.9 if active else 0.6), 2.0 if active else 1.0)
	var text := String(a.get("text", ""))
	if not text.is_empty() and not compact:
		var p := area.position + (c + Vector2(dir * minf(rad * 0.5, field.x * 0.5), 0.0)) * k + Vector2(-60, -8)
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
		_say(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col.lightened(0.3))


func _draw_landings(font: Font, area: Rect2, k: float) -> void:
	var dep: Dictionary = _overlay.get("deploy", {})
	for l: Dictionary in dep.get("landings", []):
		var at := area.position + (l["at"] as Vector2) * k
		var col := ForecastMarks.side(true)
		draw_line(at, at + Vector2(0, -14), col, 2.0)
		draw_circle(at + Vector2(0, -14), 4.0, col)
		draw_arc(at, maxf(k, 4.0), 0.0, TAU, 20, col, 1.5)
		if not compact:
			draw_string_outline(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
			_say(font, at + Vector2(6, -12), String(l["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col.lightened(0.3))


## Queues floating text for this battle draw: {"text", "rects" (candidate
## places), "priority" (LabelLayout), "fg", "fs" or "lines" ([text, font
## size, baseline from the rect top]), optional "glyph" (Rect2), "avoid",
## "squad", "player", "pad" (pixels before the text), "badge" (Texture2D)}.
func _queue_label(item: Dictionary) -> void:
	_label_queue.append(item)


## Lays out the queued labels (LabelLayout: none overlaps another) and draws
## them: shown ones as text, collapsed squad plates as a side-number disc,
## and nothing for those that yield. Squad labels are recorded in `drawn`.
func _draw_labels(font: Font) -> void:
	var feet: Array = []
	for d: Dictionary in drawn:
		if d["kind"] == "footprint":
			feet.append(d["rect"])
	var res := LabelLayout.resolve(_label_queue, feet)
	for i in _label_queue.size():
		var it: Dictionary = _label_queue[i]
		var state: String = res[i]["state"]
		var r: Rect2 = res[i]["rect"]
		var squad := int(it.get("squad", -1))
		var fg: Color = it["fg"]
		floating_labels.append({"text": it["text"], "priority": it["priority"], "state": state, "rect": r, "squad": squad})
		if state == LabelLayout.HIDDEN:
			continue
		if squad >= 0:
			drawn.append({"kind": "label", "squad": squad, "player": it["player"], "fg": fg, "rect": r})
		if state == LabelLayout.GLYPH:
			var gc := r.get_center()
			var p := int(it["player"])
			draw_circle(gc, r.size.x * 0.5, TeamPalette.color(p, TEXT))
			draw_arc(gc, r.size.x * 0.5, 0, TAU, 16, Color(BG, 0.8), 1.0)
			_say(font, gc + Vector2(-r.size.x * 0.5, 4), str(p), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, BG)
			continue
		if it.has("lines"):
			for ln: Array in it["lines"]:
				_say(font, r.position + Vector2(0, float(ln[2])), String(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(ln[1]), fg)
			continue
		var pad := float(it.get("pad", 0.0))
		var fs := int(it["fs"])
		_say(font, r.position + Vector2(pad, font.get_ascent(fs)), String(it["text"]), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - pad, fs, fg)
		var badge: Texture2D = it.get("badge")
		if badge != null:
			draw_texture_rect(badge, Rect2(r.position + Vector2(0, (r.size.y - 16.0) * 0.5), Vector2(16, 16)), false)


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
	_queue_label({"text": String(lines[0][0]), "lines": drawn_lines, "fg": col, "priority": LabelLayout.AREA, "avoid": true,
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
			draw_line(r.position + Vector2(t + s0, s0), r.position + Vector2(t + s1, s1), col, 1.0)
		t += step


## Deployment marks over the squads: a facing handle on each selected own
## squad, and while dragging, the ghosts where the squads would land (snapped
## to a cell they can enter; a cross marks a refused drop point) or the
## facing they would turn to.
func _draw_deploy(font: Font, area: Rect2, k: float, pos: Dictionary, radii: Dictionary, selected: Array) -> void:
	_handles = {}
	var dep: Dictionary = _overlay.get("deploy", {})
	if dep.is_empty() or compact:
		return
	var own: Array = dep.get("own", [])
	for d: Dictionary in _shown:
		var id: int = d["id"]
		if not selected.has(id) or not own.has(id) or not pos.has(id):
			continue
		var ang := float(d.get("facing", 0)) / TURN * TAU
		var dir := Vector2(cos(ang), sin(ang))
		var knob: Vector2 = pos[id] + dir * (float(radii.get(id, 8.0)) + 14.0)
		_handles[id] = knob
		draw_line(pos[id], knob, SELECT, 1.5)
		draw_circle(knob, 5.0, SELECT)
		draw_arc(knob, 5.0, 0, TAU, 12, BG, 1.0)
	if _box.size != Vector2.ZERO or _drag_kind.is_empty() or _drag_at == Vector2.ZERO:
		return
	var snap: Callable = dep.get("snap", Callable())
	var cursor := to_battle(_drag_at)
	if _drag_kind == "face":
		for id: int in _drag_ids:
			if not pos.has(id):
				continue
			var a := (cursor - to_battle(pos[id])).angle()
			var step := TAU / 8.0
			var snapped := roundf(a / step) * step
			var tip: Vector2 = pos[id] + Vector2(cos(snapped), sin(snapped)) * (float(radii.get(id, 8.0)) + 22.0)
			draw_line(pos[id], tip, GHOST, 2.0)
			draw_circle(tip, 4.0, GHOST)
		return
	var delta := cursor - to_battle(_press_at)
	for d: Dictionary in _shown:
		var id: int = d["id"]
		if not _drag_ids.has(id):
			continue
		var want: Vector2 = (d["c"] as Vector2) + delta
		var land: Vector2 = snap.call(id, want) if snap.is_valid() else want
		var g := area.position + land * k
		var rad := float(radii.get(id, 8.0))
		draw_arc(g, rad, 0, TAU, 24, GHOST, 2.0)
		draw_circle(g, 2.5, GHOST)
		if land.distance_to(want) > 0.5:
			var at := area.position + want * k
			draw_dashed_line(at, g, GHOST, 1.0, 3.0)
			draw_line(at + Vector2(-5, -5), at + Vector2(5, 5), BATTLE, 2.0)
			draw_line(at + Vector2(-5, 5), at + Vector2(5, -5), BATTLE, 2.0)
			if id == _drag_anchor:
				_say(font, at + Vector2(8, -6), "can't deploy here", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, BATTLE)


func _draw_zones(font: Font, area: Rect2, k: float) -> void:
	for z: Dictionary in _obs.get("zones", []):
		var c := area.position + Vector2(z["x"], z["y"]) / ONE * k
		var rad := float(z["radius"]) / ONE * k
		var owner := int(z["owner"])
		var col: Color = TeamPalette.color(owner, TEXT) if owner != 0 else TeamPalette.color(TeamPalette.NEUTRAL_ID)
		var held := owner != 0 and int(z["amount"]) >= int(z["threshold"])
		draw_circle(c, rad, Color(col, 0.2 if held else 0.07))
		draw_arc(c, rad, 0, TAU, 48, Color(col, 0.8), 1.5 if held else 1.0)
		if not compact:
			var who := "unheld" if owner == 0 else ("player %d" % owner) + ("" if held else " taking")
			var text := "zone %s · %s" % [z["id"], who]
			var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var x := c.x - sz.x * 0.5
			# Below the circle, else above it; an area label in priority.
			_queue_label({"text": text, "fs": 12, "fg": Color(col.lightened(0.3), 0.9), "priority": LabelLayout.AREA, "avoid": true,
				"rects": [Rect2(Vector2(x, c.y + rad + 13 - font.get_ascent(12)), sz), Rect2(Vector2(x, c.y - rad - 4 - sz.y), sz)]})


## Shots fired in the last few ticks of the playback: a line from the
## firing squad to its target, fading.
func _draw_shots(pos: Dictionary) -> void:
	var frames: Array = _play["frames"]
	var f := _frame_f()
	for sh: Array in _play.get("shots", []):
		var age := f - float(sh[0])
		if age < 0.0 or age > 3.0 or not pos.has(sh[1]) or not pos.has(sh[2]):
			continue
		var col: Color = TeamPalette.color(frames[sh[0]][sh[1]]["player"], TEXT)
		draw_line(pos[sh[1]], pos[sh[2]], Color(col.lightened(0.45), 0.8 * (1.0 - age / 3.0)), 1.0)


## Fills the view around `area` (the ground is drawn behind this item, so
## nothing here may cover it).
func _fill_around(area: Rect2) -> void:
	var a := area.intersection(Rect2(Vector2.ZERO, size))
	if a.size == Vector2.ZERO:
		draw_rect(Rect2(Vector2.ZERO, size), BG)
		return
	for r: Rect2 in [Rect2(0, 0, size.x, a.position.y), Rect2(0, a.end.y, size.x, size.y - a.end.y),
			Rect2(0, a.position.y, a.position.x, a.size.y), Rect2(a.end.x, a.position.y, size.x - a.end.x, a.size.y)]:
		if r.size.x > 0.0 and r.size.y > 0.0:
			draw_rect(r, BG)


## The battle's terrain as a field texture for the ground shader, one texel
## per cell (GroundLook.pack; null without rules or terrain).
func _terrain_texture(rules: Variant) -> ImageTexture:
	if not rules is BattleRules:
		return null
	var r := rules as BattleRules
	if r == _terrain_rules:
		return _terrain_tex
	_terrain_rules = r
	_terrain_tex = null
	_terrain_names = PackedStringArray()
	if r.width <= 0 or r.height <= 0 or r.terrain.size() < r.width * r.height:
		return null
	var cells := PackedInt32Array()
	cells.resize(r.width * r.height)
	var colors: Array[Color] = []
	for i in r.feature_ids.size():
		var blocks := i < r.f_impassable.size() and r.f_impassable[i] != 0
		colors.append(GroundLook.pack(r.feature_ids[i], _terrain_color(r.feature_ids[i]), blocks))
	var seen := {}
	for i in cells.size():
		cells[i] = r.terrain[i]
		seen[cells[i]] = true
	_terrain_tex = ImageTexture.create_from_image(ArtSet.ground_image(null, r.width, r.height, cells, r.feature_ids, colors))
	for i in r.feature_ids.size():
		if seen.has(i):
			_terrain_names.append(r.feature_ids[i])
	return _terrain_tex


## The battle's rules when they have raised ground to show (BattleHeight),
## else null. Flat battles (every core battle) keep their look.
func _height_rules() -> BattleRules:
	var t: Variant = _overlay.get("terrain")
	return t as BattleRules if BattleHeight.active(t) else null


## The height layers of `r`, built once per BattleRules (elevation is static, R7.1).
func _height_layers(r: BattleRules) -> Dictionary:
	if r != _height_rules_built:
		_height_rules_built = r
		_height_cache = {
			"shade": ImageTexture.create_from_image(BattleHeight.shade_image(r)),
			"shadow": ImageTexture.create_from_image(BattleHeight.shadow_image(r)),
			"contours": BattleHeight.contour_segments(r),
			"faces": BattleHeight.cliff_faces(r),
			"cells": BattleHeight.raised_cells(r),
		}
	return _height_cache


## The ground under the units: cast shadows, the top-face wash, cliff faces
## and contour lines, then the level labels when show_heights is set.
func _draw_height_ground(font: Font, area: Rect2, k: float, r: BattleRules) -> void:
	var layers := _height_layers(r)
	draw_texture_rect(layers["shadow"], area, false)
	draw_texture_rect(layers["shade"], area, false)
	for f: Dictionary in layers["faces"]:
		var a := area.position + Vector2(f["x"], f["y"]) * k
		var b := a + Vector2(k, 0.0)
		var depth := BattleHeight.FACE_PX * float(f["drop"])
		draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(0.0, depth), a + Vector2(0.0, depth)]), BattleHeight.FACE)
	var seg: PackedVector2Array = layers["contours"]
	for i in range(0, seg.size(), 2):
		draw_line(area.position + seg[i] * k, area.position + seg[i + 1] * k, BattleHeight.CONTOUR, 1.0)
	if show_heights:
		for c: Dictionary in layers["cells"]:
			var at := area.position + (Vector2(c["x"], c["y"]) + Vector2(0.15, 0.6)) * k
			var label := "L%d" % int(c["level"])
			draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
			_say(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)


## How far a unit at metres `p` is lifted above its cell (0 when compact or flat).
func _unit_lift(p: Vector2) -> float:
	var r := _height_rules()
	if compact or r == null:
		return 0.0
	return BattleHeight.lift_px(BattleHeight.level_at_m(r, p))


## The high-ground pennant on a unit standing above level 0: a pole at its
## feet with a flag and the level as text (the text, not the flag, carries it).
func _draw_pennant(at: Vector2, sz: float, lvl: int, font: Font) -> void:
	var pole := at + Vector2(sz * 0.42, 0.0)
	var top := pole + Vector2(0.0, -sz * 0.62)
	draw_line(pole, top, TEXT, 1.0)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(sz * 0.3, sz * 0.12), top + Vector2(0.0, sz * 0.24)]), Color("ffd25a"))
	var label := "L%d" % lvl
	draw_string_outline(font, top + Vector2(4.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0, 0, 0, 0.8))
	_say(font, top + Vector2(4.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)


func _draw_legend(font: Font, area: Rect2) -> void:
	# Centred on the visible field, so corner panels do not hide it
	# (sw-l1su.89); in as many rows as its width needs.
	var seen := area.intersection(Rect2(Vector2.ZERO, size))
	var rows: Array = [[]]
	var widths := PackedFloat32Array([0.0])
	for f in _terrain_names:
		var label := String(terrain_labels.get(f, f))
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		if widths[-1] > 0.0 and widths[-1] + w + 22.0 > seen.size.x - 12.0:
			rows.append([])
			widths.append(0.0)
		rows[-1].append([f, label, w])
		widths[-1] += w + 22.0
	_legend_items = []
	for i in rows.size():
		var x := maxf(seen.position.x + 6.0, seen.get_center().x - widths[i] * 0.5)
		var y := minf(area.end.y, size.y) - 8.0 - 16.0 * (rows.size() - 1 - i)
		for it: Array in rows[i]:
			var f: String = it[0]
			var w: float = it[2]
			draw_rect(Rect2(x, y - 9, 10, 10), GroundLook.color(f, _terrain_color(f)).lightened(0.12))
			_say(font, Vector2(x + 13, y), it[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, TEXT)
			if _terrain_rules != null:
				_legend_items.append({"rect": Rect2(x - 2, y - 12, w + 17, 16), "feature": _terrain_rules.feature_ids.find(f), "label": it[1]})
			x += 22.0 + w


## The legend item under view point `p`, as a tooltip mark ({} if none):
## what the feature does, from the rules (TerrainText; sw-l1su.92).
func legend_at(p: Vector2) -> Dictionary:
	for it: Dictionary in _legend_items:
		if (it["rect"] as Rect2).has_point(p):
			return {"rect": it["rect"], "tip": TerrainText.describe(_terrain_rules, int(it["feature"]), String(it["label"]))}
	return {}


## Sets the battle camera (ViewContexts.zoom and battle_centre); compact
## views always show the whole field.
func set_camera(z: float, centre: Vector2) -> void:
	_cam_zoom = maxf(z, 1.0)
	_cam_centre = centre
	queue_redraw()


## The battlefield's rect in this view (Rect2() if no battle): fitted to
## the view, then magnified about the camera centre, which is kept where
## the field still fills the view.
func battle_area() -> Rect2:
	var w := float(_obs.get("width", 0))
	var h := float(_obs.get("height", 0))
	if mode != "battle" or w <= 0 or h <= 0:
		return Rect2()
	var k := _fit_k(w, h) * (1.0 if compact else _cam_zoom)
	var c := _clamp_centre(_cam_centre, k)
	return Rect2(view_centre() - c * k, Vector2(w, h) * k)


func _fit_k(w: float, h: float) -> float:
	var pad := 6.0 if compact else 12.0
	var room := free_rect().size
	return maxf(minf((room.x - pad * 2) / w, (room.y - pad * 2) / h), 0.001)


## Tells the view where panels lie over it (its own px).
func set_keep_clear(rects: Array[Rect2]) -> void:
	if rects != _keep_clear:
		_keep_clear = rects
		queue_redraw()


## The part of the view the whole battlefield fits largest in without going
## under a panel; all of it when compact, or when the panels leave too little.
func free_rect() -> Rect2:
	var whole := Rect2(Vector2.ZERO, size)
	var w := float(_obs.get("width", 0))
	var h := float(_obs.get("height", 0))
	if compact or mode != "battle" or _keep_clear.is_empty() or w <= 0.0 or h <= 0.0:
		return whole
	var key := [size, w, h, _keep_clear]
	if key == _free_key:
		return _free
	_free_key = key
	var xs: Array[float] = [0.0, size.x]
	var ys: Array[float] = [0.0, size.y]
	for r in _keep_clear:
		xs.append_array([clampf(r.position.x, 0.0, size.x), clampf(r.end.x, 0.0, size.x)])
		ys.append_array([clampf(r.position.y, 0.0, size.y), clampf(r.end.y, 0.0, size.y)])
	# The best rect's sides lie on the view's or a panel's: few enough to try.
	var best := whole
	var best_k := minf(size.x / w, size.y / h) * 0.45
	var best_area := 0.0
	for x0 in xs:
		for x1 in xs:
			for y0 in ys:
				for y1 in ys:
					if x1 <= x0 or y1 <= y0:
						continue
					var kk := minf((x1 - x0) / w, (y1 - y0) / h)
					var cover := (x1 - x0) * (y1 - y0)
					if kk < best_k - 0.0001 or (kk < best_k + 0.0001 and cover <= best_area):
						continue
					var r := Rect2(x0, y0, x1 - x0, y1 - y0)
					if _keep_clear.any(func(q: Rect2) -> bool: return q.intersects(r)):
						continue
					best = r
					best_k = kk
					best_area = cover
	_free = best
	return best


## The view point the battle camera looks at: the middle of the free space.
func view_centre() -> Vector2:
	return free_rect().get_center()


## A camera centre (metres). A compact view keeps the field filling it (an
## axis the field fits on stays centred). The full view may be panned until
## any point of the field, its edges included, sits at the view's centre, so
## what lies under a floating panel or at the edge can always be brought
## into the open (sw-l1su.93).
func _clamp_centre(c: Vector2, k: float) -> Vector2:
	var field := Vector2(float(_obs.get("width", 0)), float(_obs.get("height", 0)))
	if c.x < 0.0 and c.y < 0.0:
		c = field / 2.0
	if not compact:
		return c.clamp(Vector2.ZERO, field)
	var pad := 6.0
	var half := (size / 2.0 - Vector2(pad, pad)) / k
	var out := c
	for i in 2:
		out[i] = field[i] / 2.0 if half[i] * 2.0 >= field[i] else clampf(c[i], half[i], field[i] - half[i])
	return out


## Asks to zoom the battle camera by `factor`, keeping the field point under
## view point `at` where it is.
func zoom_camera(factor: float, at: Vector2) -> void:
	var w := float(_obs.get("width", 0))
	var h := float(_obs.get("height", 0))
	if mode != "battle" or compact or w <= 0 or h <= 0:
		return
	var z := clampf(_cam_zoom * factor, 1.0, ViewContexts.BATTLE_ZOOM_MAX)
	var m := to_battle(at)
	var k := _fit_k(w, h) * z
	# Zoomed all the way out, the whole field shows centred again.
	var c := _clamp_centre(m - (at - view_centre()) / k, k) if z > 1.0 else ViewContexts.NO_CENTRE
	set_camera(z, c)
	battle_camera.emit(z, c)


## Asks to move the battle camera by `delta` view pixels: the view looks
## that way, so the field slides the other way (a drag passes -motion).
func pan_camera(delta: Vector2) -> void:
	if mode == "overworld" and not compact:
		_ow_pan = _clamp_ow_pan(_ow_pan + delta / maxf(_zoom, 0.01))
		queue_redraw()
		return
	var area := battle_area()
	if area.size == Vector2.ZERO or compact:
		return
	var k := area.size.x / float(_obs["width"])
	var c := _clamp_centre((view_centre() - area.position + delta) / k, k)
	set_camera(_cam_zoom, c)
	battle_camera.emit(_cam_zoom, c)


## A view point to battlefield metres, and back.
func to_battle(p: Vector2) -> Vector2:
	var area := battle_area()
	return (p - area.position) * float(_obs.get("width", 1)) / maxf(area.size.x, 1.0)


func to_view(m: Vector2) -> Vector2:
	var area := battle_area()
	return area.position + m * area.size.x / float(_obs.get("width", 1))


## The squads drawn in the last battle draw (playback: the moment shown), by ID.
func drawn_ids() -> Array[int]:
	var out: Array[int] = []
	for d: Dictionary in _shown:
		out.append(d["id"])
	return out


## The drawn squads whose centre lies inside a battlefield rect (metres).
func squads_in(rect: Rect2) -> Array[int]:
	var out: Array[int] = []
	for d: Dictionary in _shown:
		if rect.abs().has_point(d["c"]):
			out.append(d["id"])
	return out


## The squad at a battlefield point: the one with a unit (or its centre)
## nearest within `radius` metres, or -1.
func squad_at(m: Vector2, radius: float = 4.0) -> int:
	var best := -1
	var best_d := radius * radius
	var squads := _shown if mode == "battle" and not _shown.is_empty() else _battle_squads()
	for d: Dictionary in squads:
		var near := (d["c"] as Vector2).distance_squared_to(m)
		for p: Vector2 in d["pts"]:
			near = minf(near, p.distance_squared_to(m))
		if near <= best_d:
			best_d = near
			best = d["id"]
	return best


# --- input -------------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and is_inside_tree():
		_clear_hover()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		queue_redraw()  # a shown view resolves the current palette (sw-ijp.5)


## No hex is under the cursor any more: it left the view, or the view stopped
## showing the overworld (sw-3zs).
func _clear_hover() -> void:
	_show_mark_tip({})
	_refresh_relation_tip()
	if _hover_feature >= 0:
		_hover_feature = -1
		feature_hovered.emit(-1)
		queue_redraw()
	if _hover_plot < 0:
		return
	_hover_plot = -1
	hex_hovered.emit(-1)
	queue_redraw()


## The status marks drawn by the last battle redraw (tests and the mock read
## them): StatusMarks entries with "kind", "rect" (view space), "own", ...
func status_marks() -> Array:
	return _marks


## Shows the tooltip of the status mark under the cursor (sw-ll4.27.6), or
## hides it. The lookup is StatusMarks.mark_at; the wording is StatusMarks.
## mark_tip. Works in planning and in playback alike.
func _show_mark_tip(m: Dictionary) -> void:
	if m.is_empty():
		if not _hover_mark.is_empty() and _mark_tip != null:
			_mark_tip.hide()
		_hover_mark = {}
		return
	if m == _hover_mark and _mark_tip != null and _mark_tip.visible:
		return
	_hover_mark = m
	if _mark_tip == null:
		_mark_tip = GlossaryTooltip.new()
		_mark_tip.top_level = true
		add_child(_mark_tip)
	_mark_tip.show_tip(m["tip"] if m.has("tip") else StatusMarks.mark_tip(m))
	# Beside the mark, never over it (sw-o0oz).
	var mr: Rect2 = m.get("rect", Rect2())
	var box := _mark_tip.get_combined_minimum_size().max(_mark_tip.size)
	_mark_tip.global_position = GlossaryTooltip.at_cursor(get_global_mouse_position(), box, get_viewport_rect(),
		Rect2(get_global_transform() * mr.position, mr.size) if mr.size != Vector2.ZERO else Rect2())
	_mark_tip.show()


## The pair-relation tooltip for the squad under the cursor (sw-bafi.7). The
## owner sets `tip` (RelationTip.for_pair; {} = none). It shows only over a
## battle squad, with no status mark under the cursor, and follows the cursor
## beside the squad on screen (GlossaryTooltip.at_cursor, sw-dqj, sw-o0oz).
func set_relation_tip(tip: Dictionary) -> void:
	_relation_tip = tip
	_refresh_relation_tip()


func _refresh_relation_tip() -> void:
	var show := not _relation_tip.is_empty() and mode == "battle" and not compact 		and _hover_squad >= 0 and _hover_mark.is_empty() and is_inside_tree()
	if not show:
		if _relation_node != null:
			_relation_node.hide()
		_relation_shown = {}
		return
	if _relation_node == null:
		_relation_node = GlossaryTooltip.new()
		_relation_node.top_level = true
		add_child(_relation_node)
	if _relation_tip != _relation_shown:
		_relation_shown = _relation_tip
		_relation_node.show_tip(_relation_tip)
	var box := _relation_node.get_combined_minimum_size().max(_relation_node.size)
	# Beside the squad's drawn art, never over it (sw-o0oz).
	_relation_node.global_position = GlossaryTooltip.at_cursor(get_global_mouse_position(), box, get_viewport_rect(), squad_rect(_hover_squad))
	_relation_node.show()


## The pair-relation tooltip now on screen (tests and the mock read it).
func relation_tip_shown() -> bool:
	return _relation_node != null and _relation_node.visible


## A left press while deploying: on a selected squad's facing handle it
## starts turning the selection; on an own squad, placing it (the whole
## selection if it is selected). Shift / ctrl presses stay selection clicks
## and boxes.
func _begin_deploy_drag(at: Vector2, modified: bool) -> void:
	_end_deploy_drag()
	var dep: Dictionary = _overlay.get("deploy", {})
	if dep.is_empty() or compact or modified or not _play.is_empty():
		return
	var selected: Array = _overlay.get("selected", [])
	for id: int in _handles:
		if (_handles[id] as Vector2).distance_to(at) <= 8.0:
			_drag_kind = "face"
			_drag_ids = selected.duplicate()
			_drag_anchor = id
			return
	var hit := squad_at(to_battle(at))
	if hit >= 0 and (dep.get("own", []) as Array).has(hit):
		_drag_kind = "squad"
		_drag_anchor = hit
		_drag_ids = selected.duplicate() if selected.has(hit) else [hit]


func _end_deploy_drag() -> void:
	if not _drag_kind.is_empty() and _drag_at != Vector2.ZERO:
		queue_redraw()
	_drag_kind = ""
	_drag_ids = []
	_drag_anchor = -1
	_drag_at = Vector2.ZERO


func _gui_input(event: InputEvent) -> void:
	var mm := event as InputEventMouseMotion
	if mm != null and _dragging_cam:
		pan_camera(-mm.relative)
		accept_event()
		return
	if mm != null and _pressing and mode == "battle":
		if mm.position.distance_to(_press_at) > 6.0:
			if _drag_kind.is_empty():
				_box = Rect2(_press_at, mm.position - _press_at)
			else:
				_drag_at = mm.position
			queue_redraw()
		accept_event()
		return
	if mm != null:
		if mode == "overworld":
			var p := plot_at(mm.position)
			if p != _hover_plot:
				_hover_plot = p
				hex_hovered.emit(p)
				queue_redraw()
			var f := pick_at(mm.position)
			if f != _hover_feature:
				_hover_feature = f
				feature_hovered.emit(f)
				queue_redraw()
		elif mode == "battle" and not compact:
			# Playback too: the hover card follows the squad under the cursor
			# (sw-bafi.1); the owner rebuilds it only on a change.
			var sq := squad_at(to_battle(mm.position))
			if sq != _hover_squad:
				_hover_squad = sq
				squad_hovered.emit(sq)
				queue_redraw()
			var mark := StatusMarks.mark_at(_marks, mm.position)
			_show_mark_tip(mark if not mark.is_empty() else legend_at(mm.position))
			_refresh_relation_tip()
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if (mode == "battle" or mode == "overworld") and not compact and mb.button_index == MOUSE_BUTTON_MIDDLE:
		_dragging_cam = mb.pressed
		accept_event()
		return
	if mode == "battle" and not compact and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom_camera(1.25 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8, mb.position)
		accept_event()
		return
	if mode == "battle" and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_pressing = true
			_press_at = mb.position
			_box = Rect2()
			_begin_deploy_drag(mb.position, mb.shift_pressed or mb.ctrl_pressed)
			if mb.double_click:
				_pressing = false
				_end_deploy_drag()
				battle_pressed.emit(to_battle(mb.position), MOUSE_BUTTON_LEFT, mb.shift_pressed, mb.ctrl_pressed, mb.alt_pressed, true)
		elif _pressing:
			_pressing = false
			var kind := _drag_kind if _drag_at != Vector2.ZERO else ""
			var ids := _drag_ids
			var anchor := _drag_anchor
			_end_deploy_drag()
			if kind == "squad":
				deploy_dragged.emit(ids, anchor, to_battle(mb.position) - to_battle(_press_at))
			elif kind == "face":
				deploy_faced.emit(ids, to_battle(mb.position))
			elif _box.size != Vector2.ZERO:
				var a := to_battle(_box.position)
				var b := to_battle(_box.end)
				_box = Rect2()
				queue_redraw()
				battle_box.emit(Rect2(a, b - a).abs(), mb.shift_pressed)
			else:
				battle_pressed.emit(to_battle(mb.position), MOUSE_BUTTON_LEFT, mb.shift_pressed, mb.ctrl_pressed, mb.alt_pressed, false)
		accept_event()
		return
	if not mb.pressed:
		return
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			zoomed.emit(1.25)
		MOUSE_BUTTON_WHEEL_DOWN:
			zoomed.emit(0.8)
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			if mode == "overworld":
				hex_clicked.emit(plot_at(mb.position), mb.button_index, mb.shift_pressed, pick_at(mb.position))
			else:
				battle_pressed.emit(to_battle(mb.position), mb.button_index, mb.shift_pressed, mb.ctrl_pressed, mb.alt_pressed, false)
		_:
			return
	accept_event()
