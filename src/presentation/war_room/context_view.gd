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
## and drawn together once the squads are drawn (draw_labels).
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
## What it draws with (sw-4upn.15): each layer draws one part of the view onto
## its canvas; _draw and _draw_battle call them in draw order.
var overworld_layer: OverworldLayer
var battle_layer: BattleLayer
var overlay_layer: OverlayLayer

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
	overworld_layer = OverworldLayer.new(self)
	battle_layer = BattleLayer.new(self)
	overlay_layer = OverlayLayer.new(self)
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
		overworld_layer.draw_overworld()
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


## Highlights a site from outside (its panel row hovered; -1 clears).
func set_hover_feature(fid: int) -> void:
	if fid != _hover_feature:
		_hover_feature = fid
		queue_redraw()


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
## (on a coloured badge) gets none. Shared by the layers.
func _say(font: Font, at: Vector2, text: String, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0,
		px: int = 12, col: Color = TEXT) -> void:
	if col.get_luminance() > 0.25:
		draw_string_outline(font, at, text, align, width, px, 4, Color(BG, 0.85 * col.a))
	draw_string(font, at, text, align, width, px, col)


## A token's plate: a shadow, the side's colour as a thick rim and a dark
## face. Side 2's is square, so sides differ without colour (sw-ijp.5).
## Shared by the overworld's movers and the battle's counters.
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


## A site's drawn (and clicked) radius in px: a hex's only site is drawn
## larger than the slot HexLayout gives it, as nothing is beside it.
func _site_radius(lay: Dictionary, k: float) -> float:
	var n := (lay["sites"] as PackedInt32Array).size()
	var grow := 1.4 if n == 1 else (1.2 if n == 2 else 1.0)
	return maxf(float(lay["lay"]["radius"]) * grow * k, 3.0)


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
	var font := get_theme_default_font()
	var playing := not _play.is_empty()
	# The draw order (sw-4upn.15): the ground, what lasts under the squads,
	# the forecast and orders, the squads, what lasts over them, then the
	# overlays on top. Each layer draws its part onto this canvas.
	var textured := battle_layer.draw_field(font, area, k)
	overlay_layer.draw_key(font, area, textured)
	_shown = _battle_squads()
	# What lasts (sw-l1su.94): runtime terrain and fields under the squads,
	# buffs and debuffs over them.
	var lasting := ongoing_items(_shown)
	var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 1000.0 * TAU * 0.6)
	battle_layer.draw_lasting_ground(font, area, k, lasting)
	if not playing:
		overlay_layer.draw_zones(font, area, k)
		overlay_layer.draw_deploy_areas(font, area, k)
	battle_layer.draw_fields(font, area, k, lasting, pulse)
	var pos := {}
	for d: Dictionary in _shown:
		pos[d["id"]] = area.position + (d["c"] as Vector2) * k
	if not playing:
		overlay_layer.draw_forecast(font, area, k, pos)
	overlay_layer.draw_drafts(font, area, k, pos)
	if playing and not _play.has("volleys"):
		overlay_layer.draw_shots(pos)
	var selected: Array = _overlay.get("selected", [])
	var radii := battle_layer.draw_squads(font, area, k, pos, selected, playing)
	battle_layer.draw_lasting_over(font, area, k, lasting, pulse)
	overlay_layer.draw_labels(font)
	if playing and _fx != null:
		overlay_layer.draw_fx(area, k, font)
	overlay_layer.draw_fire_cues(font, pos, selected)
	overlay_layer.draw_triggers(font, pos, selected)
	overlay_layer.draw_telegraphs(font, pos)
	if not playing:
		overlay_layer.draw_deploy(font, area, k, pos, radii, selected)
		overlay_layer.draw_landings(font, area, k)
	overlay_layer.draw_contacts(font, area, k, pos)
	overlay_layer.draw_box()
	overlay_layer.draw_caveat(font, area)
	overlay_layer.draw_title(font)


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


## A unit's art size in pixels at `k` pixels per metre: its body size in
## metres (BattleRules.ut_body, from the ruleset's body_m by size class; UNIT_M
## when unknown) times k (sw-txnj.21). Only the zoom clamps it, the same for
## every unit (UNIT_PX_MIN for legibility far out, UNIT_PX_MAX at the closest
## zoom); a unit's neighbours never change its size.
static func _unit_px(k: float, body_m: float = 0.0) -> float:
	return clampf(k * (body_m if body_m > 0.0 else UNIT_M), UNIT_PX_MIN, UNIT_PX_MAX)


## The animation for a unit's activity bits (BattleSession.ACT_*): attack
## while it fires, move while it moves, else idle.
static func anim_for(acts: int, fired: bool) -> String:
	if fired or acts & BattleSession.ACT_ATTACKING != 0:
		return ArtSprite.ATTACK
	if acts & BattleSession.ACT_MOVING != 0:
		return ArtSprite.MOVE
	return ArtSprite.IDLE


func _process(delta: float) -> void:
	if not _animating or not is_visible_in_tree():
		return
	_anim_wait -= delta
	if _anim_wait <= 0.0:
		_anim_wait = 1.0 / ANIM_HZ
		queue_redraw()


## Tray mark colours by kind (StatusMarks); the shapes carry the meaning
## too, so colour is never the only cue.
const TRAY_COLORS: Dictionary = {
	StatusMarks.MOVING: Color("9fd0ff"), StatusMarks.ENGAGED: Color("ff9a5c"),
	StatusMarks.RELOADING: Color("f2d25c"), StatusMarks.HOLDING: Color("dde2ea"),
	StatusMarks.COOLDOWN: Color("8fd6c6"),
}


## The playback moment as a frame index (float).
func _frame_f() -> float:
	if _play_frame >= 0:
		return float(_play_frame)
	return _play_t * float(maxi((_play.get("frames", []) as Array).size() - 1, 0))


## Ability ID -> display name of `rules` (cached per rules), for the marks.
var _ab_names_of: BattleRules
var _ab_names: Dictionary = {}


## Queues floating text for this battle draw: {"text", "rects" (candidate
## places), "priority" (LabelLayout), "fg", "fs" or "lines" ([text, font
## size, baseline from the rect top]), optional "glyph" (Rect2), "avoid",
## "squad", "player", "pad" (pixels before the text), "badge" (Texture2D)}.
func _queue_label(item: Dictionary) -> void:
	_label_queue.append(item)


## The battle's rules when they have raised ground to show (BattleHeight),
## else null. Flat battles (every core battle) keep their look.
func _height_rules() -> BattleRules:
	var t: Variant = _overlay.get("terrain")
	return t as BattleRules if BattleHeight.active(t) else null


## How far a unit at metres `p` is lifted above its cell (0 when compact or flat).
func _unit_lift(p: Vector2) -> float:
	var r := _height_rules()
	if compact or r == null:
		return 0.0
	return BattleHeight.lift_px(BattleHeight.level_at_m(r, p))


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
