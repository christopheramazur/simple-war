class_name ContextView
extends Control
## Draws one presentation context into its rect: the overworld as the player
## knows it (OverworldSession.observe) or a battle (observe_battle).
## Stateless projection (GDD 04 §4.8): it keeps only the last observation it
## was given, and reports clicks and zooms as signals for its owner. The
## overworld's parts are HexCamera, HexBoard, HexFog and OverworldLayer.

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
## The wheel turned over view point `at`.
signal zoomed(factor: float, at: Vector2)
## The overworld shows another part of the map (a pan, a drag, a glide).
signal map_moved(by_hand: bool)
## Asks the owner to move the battle camera (wheel zoom about the cursor,
## middle-button drag, pan_by): magnification and centre (metres).
signal battle_camera(zoom: float, centre: Vector2)
## Deployment (overlay "deploy"): own squads `ids` dragged with `anchor`
## under the cursor, by `delta` metres (a group keeps its offsets).
signal deploy_dragged(ids: Array, anchor: int, delta: Vector2)
## Deployment: the facing handle of `ids` dragged to point at `toward` (metres).
signal deploy_faced(ids: Array, toward: Vector2)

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
## Room kept under a fitted battlefield for the map key.
const KEY_PX: float = 22.0
## Side colours come from TeamPalette at draw time (sw-ijp.5): the chosen
## preset is a setting, so a palette switch redraws without new state here.
## A known hex without a ground feature.
const GROUND: Color = Color("3a4236")

## The overworld: where it looks (HexCamera), what stands where (HexBoard; its
## `feature_info` and `layout_at` come from the content) and how clearly each
## hex shows (HexFog). Its owner sets how long the camera and the fog take
## (UiMotion).
var hex_camera := HexCamera.new()
var hex_board := HexBoard.new()
var hex_fog := HexFog.new()
## The same for a battlefield.
var field_fog := FieldFog.new()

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
## Every battle known: plot -> engagement ID.
var _battles: Dictionary = {}
## What the selected commander or caravan can enter this turn (plot -> cost),
## where it stands included; empty when none is selected.
var _reach: Dictionary = {}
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
## The words over this view, and what the last draw said (LabelQueue).
var labels: LabelQueue
var floating_labels: Array:
	get:
		return labels.said
## Who else has something to say over this view (the arena's JudgementLayer):
## called in every battle draw to put its texts in the queue with `note`.
var texts_from: Array[Callable] = []
## The played-back turn's effects (sw-aba), built once per playback entry.
var _fx: BattleFx
var _fx_src: Dictionary = {}
## Callouts at the creatures as a battle plays (sw-iqz6.12, PlaybackTell):
## the move's name, the damage where it lands, a status, a miss, a faint. Off
## unless a screen turns them on (the Creature Arena); they stand in for the
## damage floaters. `tell_names`: squad, move, ability and status ids to names.
var callouts_on: bool = false
var tell_names: Dictionary = {}
## Or, when valid, the names of a record: (rec: Dictionary) -> Dictionary.
var tell_names_of: Callable = Callable()
## How much the callouts say (PlaybackTell.DENSITIES); "" reads the setting.
var callout_density: String = ""
var _tell: Dictionary = {}
var _tell_src: Dictionary = {}
## Tint of a tracer whose victim was already doomed when it fired (overkill).
const OVERKILL_TINT := Color(1.0, 0.3, 0.25)

## Unit template ID -> white silhouette of its art, for hit flashes.
var _silhouettes: Dictionary = {}
## True when the last draw showed animated art (ArtSprite): _process redraws
## at ANIM_HZ so idle loops run while nothing else changes (sw-l1su.51).
var _animating: bool = false
var _anim_wait: float = 0.0
const ANIM_HZ: float = 12.0
## The view's animation clock: seconds that advance with clock_rate, not with
## the wall clock, so a playback that runs slow slows its animations too
## (sw-iqz6.10). The arena sets clock_rate to its playback speed while a turn
## plays; 1.0 otherwise.
var clock_rate: float = 1.0
var _clock: float = 0.0
## What the last battle draw showed: [{"id", "c" (metres), "pts", ...}].
var _shown: Array = []
var _press_at: Vector2 = Vector2.ZERO
## Battle camera (ViewContexts owns it; set_camera): magnification over the
## fitted field and the field point at the view's centre (metres).
var _cam_zoom: float = 1.0
## How far out the battle camera goes: 1 shows the whole field, less leaves
## room round it (the workshop's overlays reach past the edges).
var zoom_min: float = 1.0
## Squad names and their health always over the squad, never beside or under it
## to make room (the workshop); one that finds no room there is a disc.
var plates_above: bool = false
var _cam_centre: Vector2 = ViewContexts.NO_CENTRE
## How far what a battle's camera shows still is from them.
var field_lag := CameraLag.new()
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
## Where something carried from outside the view would land: {"at" (metres),
## "text"}; {} none. Drawn like a landing.
var drop_mark: Dictionary = {}:
	set(v):
		drop_mark = v
		queue_redraw()
## The marker beside the pointer while something is placed (PlaceMark): {"at"
## (view pixels), "text", "inside"}; {} none.
var place_mark: Dictionary = {}:
	set(v):
		place_mark = v
		queue_redraw()
## Facing handle knobs of the last draw: squad ID -> view point.
var _handles: Dictionary = {}
## The battle terrain texture, built once per BattleRules.
var _terrain_rules: BattleRules
var _terrain_tex: ImageTexture
var _terrain_names: PackedStringArray = PackedStringArray()
## Lets what it shows be heard.
var sounds := ViewSounds.new(self)
## The shaded ground behind everything drawn here (GroundLayer).
var _ground: GroundLayer
## Where panels lie over this view (its own px): the fitted battlefield is
## put in the largest space they leave (set_keep_clear).
var _keep_clear: Array[Rect2] = []
## Where something lies over the view now (set_keep_clear).
var _under: Array[Rect2] = []
var _free_key: Array = []
var _free: Rect2 = Rect2()
## Raised ground in a battle (BattleHeight): the rules it was built from and
## its layers (texture, contours, cliff faces, shadows, level cells).
var _height_rules_built: BattleRules
var _height_cache: Dictionary = {}
## Level labels on the raised cells ("L2"), for a reader who wants the numbers
## on the field (the pennant on each lifted unit shows its level regardless).
var show_heights: bool = false
## What it draws with (sw-4upn.15): each layer draws one part of the view onto
## its canvas; _draw and _draw_battle call them in draw order.
var overworld_layer: OverworldLayer
var battle_layer: BattleLayer
var overlay_layer: OverlayLayer



## Every feature's colour in a package: its `color`, else one made from
## its ID (muted, so squads stand out).
static func feature_colors(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "feature" and not t.is_abstract(id):
			out[id] = GroundLook.package_color(id, t.values_of(id))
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


func _terrain_color(f: String) -> Color:
	return terrain_colors[f] if terrain_colors.has(f) else GroundLook.package_color(f, {})


func _init() -> void:
	labels = LabelQueue.new(self)
	overworld_layer = OverworldLayer.new(self)
	battle_layer = BattleLayer.new(self)
	overlay_layer = OverlayLayer.new(self)
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	_ground = GroundLayer.new()
	add_child(_ground)


## Shows the overworld: `obs` from OverworldSession.observe (or a frame of
## OverworldFilm, which is one), `names` the feature template IDs
## (OverworldRules.feature_ids), the contexts for the camera and selection.
## `extra` (all optional): "reach" (plot -> movement cost: what the selected
## commander can enter this turn), "budget" and "spent" (its movement points),
## "preview" (a route drafted to the hovered hex), "preview_to" (that hex),
## "takes" (feature ID -> sure: what the turn as planned will take),
## "summaries" (engagement ID -> OverworldSession.battle_summary) and, while a
## turn plays out, "walkers": the forces between two hexes
## (OverworldFilm.walkers), drawn there instead of in their hex.
func show_overworld(obs: Dictionary, names: PackedStringArray, ctx: ViewContexts, extra: Dictionary = {}) -> void:
	mode = "overworld"
	_obs = obs
	_extra = extra
	_selected = ctx.selected
	_selected_det = ctx.selected_detachment
	_selected_plot = ctx.selected_plot
	_selected_feature = ctx.selected_feature
	_routes = obs.get("routes", {})
	_convoy_routes = obs.get("convoy_routes", {})
	_battles = {}
	for bt: Dictionary in obs.get("battles", []):
		_battles[int(bt["plot"])] = int(bt["engagement"])
	_reach = extra.get("reach", {})
	if not _reach.is_empty():
		_reach = _reach.duplicate()
		for m: Dictionary in obs.get("commanders", []) if _selected >= 0 else obs.get("detachments", []):
			if int(m["id"]) == (_selected if _selected >= 0 else _selected_det):
				_reach.get_or_add(int(m["plot"]), 0)
	hex_board.sync(obs, names, extra.get("walkers", []))
	hex_fog.sync(obs, _reach)
	hex_camera.width = hex_board.width
	hex_camera.height = hex_board.height
	hex_camera.size = size
	hex_camera.aim(ctx.camera_plot, ctx.zoom)
	field_lag.settle()
	overworld_layer.forget()
	queue_redraw()


## The overworld's camera follows the contexts' zoom; nothing else changed.
func aim_overworld(ctx: ViewContexts) -> void:
	if mode == "overworld":
		hex_camera.aim(ctx.camera_plot, ctx.zoom)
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
	_meet_field(obs)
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
	_meet_field(obs)
	_obs = obs.duplicate()
	_obs["width"] = rec["width"]
	_obs["height"] = rec["height"]
	_play = rec
	_play_t = clampf(t, 0.0, 1.0)
	_play_frame = -1
	_overlay = {"terrain": BattleRecord.ground_at(rec, floori(_frame_f())), "inspected": inspected, "selected": selected}
	if _fx == null or not is_same(_fx_src, rec):
		PerfRecorder.begin(&"fx_build")
		_fx = BattleFx.from_playback(rec)
		PerfRecorder.end(&"fx_build")
		_fx_src = rec
	sounds.battle(rec, _fx, _frame_f())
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


## Another battle than the last one shows: its camera starts at rest.
func _meet_field(obs: Dictionary) -> void:
	if obs.get("engagement", -1) != _obs.get("engagement", -1):
		field_lag.settle()


func _draw() -> void:
	var sec := &"draw_pip" if compact else (&"draw_overworld" if mode == "overworld" else &"draw_battle")
	PerfRecorder.begin(sec)
	_animating = false
	# The ground lies behind this item, so only what it leaves open is filled.
	_ground.visible = false
	if mode == "overworld" and hex_board.width > 0:
		overworld_layer.draw_overworld()
	elif mode == "battle" and battle_area().size != Vector2.ZERO:
		_draw_battle()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), BG)
	PerfRecorder.end(sec)


# --- overworld ---------------------------------------------------------------

## Highlights a site from outside (its panel row hovered; -1 clears).
func set_hover_feature(fid: int) -> void:
	if fid != _hover_feature:
		_hover_feature = fid
		queue_redraw()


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
func _draw_plate(c: Vector2, r: float, col: Color, player: int, alpha: float = 1.0) -> void:
	var shadow := Color(0, 0, 0, 0.45 * alpha)
	var edge := Color(BG, 0.9 * alpha)
	var rim := Color(col.lightened(0.12), alpha)
	var face := Color(BG.lightened(0.06), alpha)
	if TeamPalette.square(player):
		var box := Rect2(c - Vector2(r, r) * 0.92, Vector2(r, r) * 1.84)
		draw_rect(Rect2(box.position + Vector2(0, r * 0.16), box.size), shadow)
		draw_rect(box.grow(1.5), edge)
		draw_rect(box, rim)
		draw_rect(box.grow(-r * 0.17), face)
		return
	draw_circle(c + Vector2(0, r * 0.16), r * 1.04, shadow)
	draw_circle(c, r + 1.5, edge)
	draw_circle(c, r, rim, true, -1.0, true)
	draw_circle(c, r * 0.82, face, true, -1.0, true)


static func _shaded(col: Color, shade: float) -> Color:
	return Color(col.r * shade, col.g * shade, col.b * shade, col.a)


## A hex's rect on the screen (canvas coordinates), for a card beside it;
## empty off the overworld (GDD 08 §8.3a hover cards).
func plot_rect(p: int) -> Rect2:
	if mode != "overworld" or hex_board.width == 0 or p < 0:
		return Rect2()
	var s := Vector2.ONE * hex_camera.hex_size()
	return Rect2(get_global_transform() * hex_camera.spot(p) - s, s * 2.0)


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
	return hex_camera.plot_at(pos) if mode == "overworld" else -1


## The ID of the known site under a point of this view, or -1 (GDD 04 §4.8
## selection; HexBoard.site_at).
func feature_at(pos: Vector2) -> int:
	var p := plot_at(pos)
	return hex_board.site_at(p, pos - hex_camera.spot(p), hex_camera.hex_size()) if p >= 0 else -1


## Whether a force's token is under a point of this view: tokens are drawn
## over sites.
func mover_at(pos: Vector2) -> bool:
	var p := plot_at(pos)
	return p >= 0 and hex_board.mover_at(p, pos - hex_camera.spot(p), hex_camera.hex_size())


## What a click picks (sw-63wt.7, U1Q23): a mover token under the point
## wins (-1: the owner selects by its hex as before), else the site under
## it (feature_at), else -1 (open ground: the hex).
func pick_at(pos: Vector2) -> int:
	return -1 if mover_at(pos) else feature_at(pos)


# --- battle ------------------------------------------------------------------

func _draw_battle() -> void:
	drawn = []
	_marks = []
	labels.start()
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
	_carry_dragged()
	# What lasts (sw-l1su.94): runtime terrain and fields under the squads,
	# buffs and debuffs over them.
	var lasting := ongoing_items(_shown)
	var pulse := 0.5 + 0.5 * sin(_clock * TAU * 0.6)
	battle_layer.draw_lasting_ground(area, k, lasting)
	if not playing:
		overlay_layer.draw_zones(font, area, k)
		overlay_layer.draw_deploy_areas(font, area, k)
	battle_layer.draw_fields(area, k, lasting, pulse)
	var pos := {}
	for d: Dictionary in _shown:
		pos[d["id"]] = area.position + (d["c"] as Vector2) * k
	if not playing:
		overlay_layer.draw_forecast(area, k, pos)
	overlay_layer.draw_drafts(area, k, pos)
	var selected: Array = _overlay.get("selected", [])
	var radii := battle_layer.draw_squads(font, area, k, pos, selected, playing)
	battle_layer.draw_lasting_over(font, area, k, lasting, pulse)
	if playing and _fx != null:
		overlay_layer.draw_fx(area, k)
	overlay_layer.draw_fire_cues(pos, selected)
	overlay_layer.draw_triggers(pos, selected)
	overlay_layer.draw_telegraphs(pos)
	if not playing:
		overlay_layer.draw_deploy(area, k, pos, radii, selected)
		overlay_layer.draw_landings(area, k)
	PlaceMark.draw(self, font, place_mark)
	overlay_layer.draw_contacts(area, k, pos)
	for texts: Callable in texts_from:
		texts.call()
	if playing and callouts_on:
		_say_callouts(pos)
	labels.draw(drawn.filter(func(d: Dictionary) -> bool: return d["kind"] == "body").map(func(d: Dictionary) -> Rect2: return d["rect"]), playing)
	if playing and _fx != null and not callouts_on:
		overlay_layer.draw_floaters(area, k, font)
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
			# Live, "fired" comes from the observation per unit (sw-ckf4, the
			# sim's fire record for the last tick); playback has the volleys.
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
			by[u["squad"]] = {"pts": [], "uids": [], "tmpls": [], "body": [], "uhp": [], "acts": [], "holds": [], "reload": [], "cooldown": [], "fired": [], "parts": []}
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
		(b["fired"] as Array).append(bool(u.get("fired", false)))
		(b["parts"] as Array).append_array(Array(u.get("parts", PackedVector4Array())))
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
		# Their other parts, part of the way too.
		var parts := []
		var body: Dictionary = sa.get("parts", {})
		var next: Dictionary = (b[id] as Dictionary).get("parts", {}) if b.has(id) else {}
		for uid: int in body:
			var here: PackedVector4Array = body[uid]
			var there: PackedVector4Array = next.get(uid, here)
			for j in here.size():
				parts.append(here[j].lerp(there[j], f - i) if j < there.size() else here[j])
		var fired := []
		for uid: Variant in sa["ids"]:
			fired.append(shooters.has(uid))
		by[id] = {"id": id, "player": sa["player"], "facing": sa["facing"], "pts": pts, "alive": pts.size(),
			"uids": sa["ids"], "tmpls": sa.get("tmpls", []), "body": sa.get("body", []), "uhp": sa.get("hp", []), "acts": sa.get("acts", []),
			"activity": sa.get("activity", -1), "own": sa.has("holds"), "fired": fired, "parts": parts}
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


## The detail level at `k` pixels per metre: LOD_FAR, LOD_MID or LOD_NEAR.
static func lod_for(k: float) -> int:
	var px := k * UNIT_M
	if px < LOD_MID_PX:
		return LOD_FAR
	return LOD_MID if px < LOD_NEAR_PX else LOD_NEAR


## A unit's drawn height in pixels at `k` pixels per metre: its body size in
## metres (BattleRules.ut_body, from the ruleset's body_m by size class; UNIT_M
## when unknown) times k (sw-txnj.21). It is the only size a unit has: the still
## icon and the animated sprite both stand this tall (sw-iqz6.9), and the detail
## level (lod_for) changes how it is drawn, never how big. Only the zoom clamps
## it, the same for every unit (UNIT_PX_MIN for legibility far out, UNIT_PX_MAX
## at the closest zoom); neighbours, a squad of one, and a death never change it.
static func _unit_px(k: float, body_m: float = 0.0) -> float:
	return clampf(k * (body_m if body_m > 0.0 else UNIT_M), UNIT_PX_MIN, UNIT_PX_MAX)


## A still icon of `tex_size` drawn `sz` pixels tall, its feet (bottom edge) on
## `feet`, its width kept from the art. Feet on the true cell at every ground
## level: height is never lifted (sw-iqz6.9).
static func still_rect(feet: Vector2, sz: float, tex_size: Vector2) -> Rect2:
	var w := sz * tex_size.x / tex_size.y if tex_size.y > 0.0 else sz
	return Rect2(Vector2(feet.x - w * 0.5, feet.y - sz), Vector2(w, sz))


## The scale that draws an animated frame `frame_h` pixels tall at `sz` pixels
## tall. Its anchor (the feet) stands on the cell, as for every detail level.
static func sprite_scale(sz: float, frame_h: int) -> float:
	return sz / maxf(float(frame_h), 1.0)


## The animation for a unit's activity bits (BattleSession.ACT_*): attack
## while it fires, move while it moves, else idle.
static func anim_for(acts: int, fired: bool) -> String:
	if fired or acts & BattleSession.ACT_ATTACKING != 0:
		return ArtSprite.ATTACK
	if acts & BattleSession.ACT_MOVING != 0:
		return ArtSprite.MOVE
	return ArtSprite.IDLE


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_clock += delta * clock_rate
	sounds.ambience()
	if mode == "overworld":
		_move_map(delta)
	elif field_fog.step(delta):
		field_lag.step(delta, _field_goal().z)
		queue_redraw()
	elif field_lag.step(delta, _field_goal().z):
		queue_redraw()
	if not _animating:
		return
	_anim_wait -= delta
	if _anim_wait <= 0.0:
		_anim_wait = 1.0 / ANIM_HZ
		queue_redraw()


## Seconds on the animation clock (see clock_rate); what the sprites and the
## fields are drawn by.
func anim_seconds() -> float:
	return _clock


## Lets the camera glide and the fog fade on. Another hex may come under a
## cursor that holds still.
func _move_map(delta: float) -> void:
	var moved := hex_camera.step(delta)
	if hex_fog.step(delta):
		overworld_layer.forget()
		queue_redraw()
	elif moved:
		queue_redraw()
	if moved:
		map_moved.emit(false)
		# The hex under a still cursor is looked at again once the camera has
		# settled, not on every frame of a glide: with a mover selected a new
		# hex redraws its route, and so the whole map (sw-iqz6.3).
		if _hover_plot >= 0 and hex_camera.is_settled():
			_hover_map(get_local_mouse_position())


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


## The colour of a callout of kind `kind` (PlaybackTell.build).
const CALLOUT_COLOURS: Dictionary = {
	"move": Color("f2d16b"), "damage": Color("ff8a6b"), "heal": Color("8fe39a"), "status": Color("b9a6ff"),
	"miss": Color("d0d4dc"), "dodge": Color("d0d4dc"), "block": Color("9cc9ff"), "faint": Color("ff5c5c"),
}
const CALLOUT_PX: int = 13
## How far a callout rises over its life (view pixels), unless motion is reduced.
const CALLOUT_RISE: float = 10.0


## What playback tells of the record being played (PlaybackTell.build),
## built once per record.
func tell() -> Dictionary:
	if not is_same(_tell_src, _play):
		_tell_src = _play
		var names: Dictionary = tell_names_of.call(_play) if tell_names_of.is_valid() else tell_names
		_tell = PlaybackTell.build(_play, names) if not _play.is_empty() else {"callouts": [], "log": []}
	return _tell


## Queues the callouts showing at this playback moment beside their
## creatures (`pos`: squad id -> view point). The important ones outrank the
## rest when the labels are placed (a faint or a move over a hit); with
## reduced motion they stand still and do not fade.
func _say_callouts(pos: Dictionary) -> void:
	if compact:
		return
	var density := callout_density if callout_density != "" else str(GameSettings.value("arena_callouts"))
	var still := bool(GameSettings.value("reduced_motion"))
	var f := _frame_f()
	var life := PlaybackTell.LIFE * BattleFx.pace_of(_play)
	for c: Dictionary in PlaybackTell.shown(tell()["callouts"], f, density, life):
		var sid := int(c["squad"])
		if not pos.has(sid):
			continue  # not drawn now (fogged or gone)
		var age := clampf((f - float(c["frame"])) / life, 0.0, 1.0)
		var col: Color = CALLOUT_COLOURS.get(c["kind"], Color.WHITE)
		var gap := 6.0
		if not still:
			col.a = 1.0 - 0.6 * age * age
			gap += CALLOUT_RISE * age  # drifts off its creature as it ages
		var rank := int(c["rank"])
		note(pos[sid], String(c["text"]), col, CALLOUT_PX + (1 if rank >= PlaybackTell.RANK_MOVE else 0), {
			"about": sid, "gap": gap, "first": LabelLayout.ABOVE if rank >= PlaybackTell.RANK_MOVE else LabelLayout.BELOW,
			"priority": LabelLayout.NOTE + (1 if rank >= PlaybackTell.RANK_BIG else 0),
			"key": "callout:%d:%d:%s" % [sid, int(c["frame"]), c["kind"]]})


## Ability ID -> display name of `rules` (cached per rules), for the marks.
var _ab_names_of: BattleRules
var _ab_names: Dictionary = {}


## Queues a short text beside a point of this view: what a mark means or how
## much it does (LabelQueue.note). Whoever draws marks speaks through this.
func note(at: Vector2, text: String, col: Color, px: int = 12, more: Dictionary = {}) -> void:
	labels.note(at, text, col, px, more)


## All squad `id` drew in this battle draw (view pixels), else `or_else`.
func body_of(id: int, or_else: Rect2) -> Rect2:
	for d: Dictionary in drawn:
		if d["kind"] == "body" and int(d["squad"]) == id:
			return d["rect"]
	return or_else


## The parts of this view that lie under a panel now (view pixels).
func covered() -> Array[Rect2]:
	return _under


## The battle's rules when they have raised ground to show (BattleHeight),
## else null. Flat battles (every core battle) keep their look.
func _height_rules() -> BattleRules:
	var t: Variant = _overlay.get("terrain")
	return t as BattleRules if BattleHeight.active(t) else null


## The ground level under a unit at metres `p` (0 when compact or flat). Units
## are never drawn higher for it: the level shows as a pennant (sw-iqz6.9).
func _unit_level(p: Vector2) -> int:
	var r := _height_rules()
	if compact or r == null:
		return 0
	return BattleHeight.level_at_m(r, p)


## The legend item under view point `p`, as a tooltip mark ({} if none):
## what the feature does, from the rules (TerrainText; sw-l1su.92).
func legend_at(p: Vector2) -> Dictionary:
	for it: Dictionary in _legend_items:
		if (it["rect"] as Rect2).has_point(p):
			return {"rect": it["rect"], "tip": TerrainText.describe(_terrain_rules, int(it["feature"]), String(it["label"]))}
	return {}


## Points the battle camera: zoom 1 fits the field; `centre` in metres. What
## it shows glides there (field_lag), or is there at once.
func set_camera(z: float, centre: Vector2, glides: bool = true) -> void:
	var was := _field_goal()
	_cam_zoom = maxf(z, zoom_min)
	_cam_centre = centre
	var now := _field_goal()
	if glides:
		field_lag.take(Vector2(was.x - now.x, was.y - now.y) + field_lag.at, was.z - now.z + field_lag.unit)
	queue_redraw()


## The battlefield's rect in this view (Rect2() if no battle): fitted to
## the view, then magnified about the camera centre, which is kept where
## the field still fills the view.
func battle_area() -> Rect2:
	var goal := _field_goal()
	if goal.z <= 0.0:
		return Rect2()
	var k := 1.0 / (goal.z + field_lag.unit)
	var field := Vector2(float(_obs["width"]), float(_obs["height"]))
	return Rect2(view_centre() - (Vector2(goal.x, goal.y) + field_lag.at) * k, field * k)


## Where the battle camera should look: the centre in metres (x, y) and metres
## to a view px (z); all 0 when no battle shows.
func _field_goal() -> Vector3:
	var w := float(_obs.get("width", 0))
	var h := float(_obs.get("height", 0))
	if mode != "battle" or w <= 0 or h <= 0:
		return Vector3.ZERO
	var k := _fit_k(w, h) * (1.0 if compact else _cam_zoom)
	var c := _clamp_centre(_cam_centre, k)
	return Vector3(c.x, c.y, 1.0 / k)


func _fit_k(w: float, h: float) -> float:
	var pad := 6.0 if compact else 12.0
	var room := free_rect().size
	return maxf(minf((room.x - pad * 2) / w, (room.y - pad * 2) / h), 0.001)


## Tells the view which parts of it belong to panels (its own px): what it shows
## goes beside them. `under`: where panels lie over it now, which changes as they
## fill and empty; its texts keep out from under those.
func set_keep_clear(rects: Array[Rect2], under: Array[Rect2] = rects) -> void:
	if rects != _keep_clear or under != _under:
		_keep_clear = rects
		_under = under
		queue_redraw()


## The part of the view the whole battlefield (or, over the overworld, a map
## shaped like the view) fits largest in without going under a panel; all of
## it when compact, or when the panels leave too little.
func free_rect() -> Rect2:
	var whole := Rect2(Vector2.ZERO, size)
	var w := float(_obs.get("width", 0)) if mode == "battle" else size.x
	var h := float(_obs.get("height", 0)) if mode == "battle" else size.y
	if compact or w <= 0.0 or h <= 0.0:
		return whole
	var key := [size, w, h, _keep_clear, _terrain_names.is_empty()]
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
	if mode == "battle" and not _terrain_names.is_empty():
		best.size.y -= KEY_PX  # the map key goes under the field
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
	var z := clampf(_cam_zoom * factor, zoom_min, ViewContexts.BATTLE_ZOOM_MAX)
	var m := to_battle(at)
	var k := _fit_k(w, h) * z
	# Zoomed all the way out, the whole field shows centred again.
	var c := _clamp_centre(m - (at - view_centre()) / k, k) if z > zoom_min else ViewContexts.NO_CENTRE
	set_camera(z, c)
	battle_camera.emit(z, c)


## Moves the camera by `delta` view pixels: the view looks that way, so the
## ground slides the other way. It glides there, or is there at once (a drag).
## The overworld's camera is the view's own; a battle's is asked for
## (battle_camera).
func pan_camera(delta: Vector2, glides: bool = true) -> void:
	if compact:
		return
	if mode == "overworld":
		if glides:
			hex_camera.pan_by(delta)
		else:
			hex_camera.drag_by(delta)
		queue_redraw()
		map_moved.emit(true)
		return
	var goal := _field_goal()
	if goal.z <= 0.0:
		return
	var c := _clamp_centre(Vector2(goal.x, goal.y) + delta * (goal.z + field_lag.unit), 1.0 / goal.z)
	set_camera(_cam_zoom, c, glides)
	battle_camera.emit(_cam_zoom, c)


## A view point to battlefield metres, and back.
func to_battle(p: Vector2) -> Vector2:
	var area := battle_area()
	return (p - area.position) * float(_obs.get("width", 1)) / maxf(area.size.x, 1.0)


func to_view(m: Vector2) -> Vector2:
	var area := battle_area()
	return area.position + m * area.size.x / float(_obs.get("width", 1))


## Unit ID -> the point (metres) the last battle draw showed it at.
func unit_points() -> Dictionary:
	var out := {}
	if mode == "battle":
		for d: Dictionary in _shown:
			var ids: Array = d.get("uids", [])
			for j in ids.size():
				out[ids[j]] = d["pts"][j]
	return out


## The squads being dragged now (IDs; [] for none).
func carried() -> Array:
	return _drag_ids if _drag_kind == "squad" and _drag_at != Vector2.ZERO else []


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
	elif what == NOTIFICATION_RESIZED:
		hex_camera.size = size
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


## The hex and the site under point `at` of the overworld.
func _hover_map(at: Vector2) -> void:
	var p := plot_at(at)
	if p != _hover_plot:
		_hover_plot = p
		hex_hovered.emit(p)
		queue_redraw()
	var f := pick_at(at)
	if f != _hover_feature:
		_hover_feature = f
		feature_hovered.emit(f)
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


## Shows squads `ids` carried with `anchor` under view point `at`: a drag that
## began outside the view (a card of the arena's lineup, sw-mv0m.3). Without
## ids nothing is carried.
func carry(ids: Array, anchor: int = -1, at: Vector2 = Vector2.ZERO) -> void:
	_end_deploy_drag()
	for d: Dictionary in _shown:
		if d["id"] == anchor:
			_press_at = to_view(d.get("from", d["c"]))
			_drag_kind = "squad"
			_drag_ids = ids.duplicate()
			_drag_anchor = anchor
			_drag_at = at
	queue_redraw()


## Squads being placed are drawn where they would land; "from" is where they
## stand and "want" where the pointer asks for.
func _carry_dragged() -> void:
	if _drag_kind != "squad" or _drag_at == Vector2.ZERO:
		return
	var dep: Dictionary = _overlay.get("deploy", {})
	var snap: Callable = dep.get("snap", Callable())
	# "land" says where each unit would stand (unit ID -> metres), for a squad
	# whose formation makes room (WorkshopPlacing).
	var lands: Callable = dep.get("land", Callable())
	var delta := to_battle(_drag_at) - to_battle(_press_at)
	for d: Dictionary in _shown:
		if not _drag_ids.has(d["id"]):
			continue
		var from: Vector2 = d["c"]
		if lands.is_valid():
			var spots: Dictionary = lands.call(d["id"], delta)
			var c := Vector2.ZERO
			for j in (d["pts"] as Array).size():
				d["pts"][j] = spots.get(d["uids"][j], d["pts"][j])
				c += d["pts"][j]
			d["from"] = from
			d["want"] = from + delta
			d["c"] = c / maxf((d["pts"] as Array).size(), 1.0)
			continue
		var land: Vector2 = snap.call(d["id"], from + delta) if snap.is_valid() else from + delta
		d["from"] = from
		d["want"] = from + delta
		d["c"] = land
		d["pts"] = (d["pts"] as Array).map(func(p: Vector2) -> Vector2: return p + land - from)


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
		pan_camera(-mm.relative, false)  # at once: the ground stays under the pointer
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
			_hover_map(mm.position)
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
			# What can be dragged says so.
			var movable: Array = (_overlay.get("deploy", {}) as Dictionary).get("own", []) if _play.is_empty() else []
			mouse_default_cursor_shape = CURSOR_MOVE if movable.has(sq) else CURSOR_ARROW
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
			zoomed.emit(1.25, mb.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			zoomed.emit(0.8, mb.position)
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			if mode == "overworld":
				hex_clicked.emit(plot_at(mb.position), mb.button_index, mb.shift_pressed, pick_at(mb.position))
			else:
				battle_pressed.emit(to_battle(mb.position), mb.button_index, mb.shift_pressed, mb.ctrl_pressed, mb.alt_pressed, false)
		_:
			return
	accept_event()
