class_name OverworldMinimap
extends Control
## The whole overworld in a small panel (sw-80ee): the ground and roads in
## their own colours, dimmer where they are only remembered or made out from
## afar (as HexFog shades them), each side's sites in its colour, the forces
## and battles known, where hostile forces were last seen, and the rectangle
## the overworld view shows. A press or a drag emits `plot_clicked` with the
## plot under the cursor; the owner centres the camera there. Presentation
## only: it draws the observation it is given and never changes state.
##
## The ground is one pixel per plot in an image, and only plots whose entry
## changed are painted again, so a playback on a large map stays cheap; the
## marks are a handful of rectangles.

## The player pressed or dragged on this plot.
signal plot_clicked(plot: int)

## Whether a press asks for the plot under it (off: a picture to look at).
var clickable: bool = true

const BG: Color = Color("0d1217")
## The view's rectangle and own commanders, and battles (ContextView's colours).
const FRAME: Color = Color("edb84c")
const BATTLE: Color = Color("ee7a5f")
const MARK: float = 4.0

## The ground's image and texture (null until a map is shown), its size in
## plots, and what it was painted from.
var _img: Image
var _tex: ImageTexture
var _w: int = 0
var _h: int = 0
var _whose: Array = []
var _plots: Dictionary = {}
var _surveyed: Dictionary = {}
## The overworld view as a rectangle in plot units (HexCamera.grid_rect).
var _view: Rect2 = Rect2()
## What stands on it: [plot, colour, whether it is only where a force was last
## seen], in drawing order.
var _marks: Array = []


func _init() -> void:
	name = "Minimap"
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	custom_minimum_size = Vector2(120, 80)


## Shows the overworld `obs` (OverworldSession.observe, or a frame of a turn
## playing out) as `board` has it laid out, with the view's rectangle `view` in
## plot units.
func show_overworld(obs: Dictionary, board: HexBoard, view: Rect2) -> void:
	_view = view
	_paint(obs, board)
	var me := int(obs.get("player", 0))
	_marks = []
	for con: Dictionary in obs.get("contacts", []):
		_marks.append([int(con["plot"]), TeamPalette.color(int(con["player"]), FRAME), true])
	for c: Dictionary in obs.get("commanders", []):
		if me <= 0 or int(c["player"]) != me:
			_marks.append([int(c["plot"]), TeamPalette.color(int(c["player"]), FRAME).lightened(0.25), false])
	for bt: Dictionary in obs.get("battles", []):
		_marks.append([int(bt["plot"]), BATTLE, false])
	for c: Dictionary in obs.get("commanders", []):
		if me > 0 and int(c["player"]) == me:
			_marks.append([int(c["plot"]), FRAME, false])
	queue_redraw()


## Shows a map before a match on it (MapPreview; `infos`: HexBoard.infos_of):
## its ground, the sites each side owns, and where commanders start, those of
## player `me` as own ones.
func show_preview(map: MapPreview, infos: Dictionary, me: int) -> void:
	clear()
	_w = map.width
	_h = map.height
	var colours: Array[Color] = []
	for id in map.feature_ids:
		colours.append(_ground_shade(GroundLook.color(id, (infos.get(id, HexBoard.NO_INFO) as Dictionary)["color"])))
	var bare := _ground_shade(GroundLook.color(HexBoard.BARE, HexBoard.NO_INFO["color"]))
	_img = Image.create_empty(_w, _h, false, Image.FORMAT_RGBA8)
	for p in map.ground.size():
		_img.set_pixel(p % _w, p / _w, colours[map.ground[p]] if map.ground[p] >= 0 else bare)
	for p: int in map.owned:
		var under := _img.get_pixel(p % _w, p / _w)
		_img.set_pixel(p % _w, p / _w, _side_shade(under, int(map.owned[p]), true))
	_tex = ImageTexture.create_from_image(_img)
	for own: bool in [false, true]:  # own ones on top
		for st: Array in map.starts:
			if (int(st[1]) == me) == own:
				_marks.append([int(st[0]), FRAME if own else TeamPalette.color(int(st[1]), FRAME).lightened(0.25), false])


## Shows no map.
func clear() -> void:
	_img = null
	_tex = null
	_w = 0
	_h = 0
	_whose = []
	_plots = {}
	_surveyed = {}
	_view = Rect2()
	_marks = []
	queue_redraw()


## Only the view's rectangle moved (a pan or a zoom): the terrain stays.
func set_view(view: Rect2) -> void:
	_view = view
	queue_redraw()


## The plot under local point `at`, or -1 outside the map.
func plot_at(at: Vector2) -> int:
	var fit := _fit_rect()
	if _w <= 0 or fit.size.x <= 0.0 or not fit.has_point(at):
		return -1
	var cell := ((at - fit.position) / (fit.size / Vector2(_w, _h))).floor()
	var col := clampi(int(cell.x), 0, _w - 1)
	var row := clampi(int(cell.y), 0, _h - 1)
	return row * _w + col


## The point (this control's px) at the centre of plot p; ZERO before a map
## is shown. `plot_at(centre_of(p)) == p` for every plot.
func centre_of(p: int) -> Vector2:
	var fit := _fit_rect()
	if _w <= 0 or fit.size.x <= 0.0:
		return Vector2.ZERO
	return fit.position + (Vector2(p % _w, p / _w) + Vector2(0.5, 0.5)) * (fit.size / Vector2(_w, _h))


func _gui_input(event: InputEvent) -> void:
	if not clickable:
		return
	var at := Vector2.ZERO
	var mb := event as InputEventMouseButton
	var mm := event as InputEventMouseMotion
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		at = mb.position
	elif mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		at = mm.position
	else:
		return
	accept_event()
	var p := plot_at(at)
	if p >= 0:
		plot_clicked.emit(p)


## The terrain's rectangle inside this control: the whole map, scaled to fit
## and centred (a plot stays square).
func _fit_rect() -> Rect2:
	if _w <= 0 or _h <= 0 or size.x <= 0.0 or size.y <= 0.0:
		return Rect2()
	var fit_size := Vector2(_w, _h) * minf(size.x / _w, size.y / _h)
	return Rect2((size - fit_size) / 2.0, fit_size)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	var fit := _fit_rect()
	if _tex == null or fit.size.x <= 0.0:
		return
	draw_texture_rect(_tex, fit, false)
	var cell := fit.size / Vector2(_w, _h)
	for m: Array in _marks:
		var box := _marker(m[0], fit, cell)
		if m[2]:
			draw_rect(box, BG)
			draw_rect(box, m[1], false, 1.0)
		else:
			draw_rect(box, m[1])
			draw_rect(box, BG, false, 1.0)
	var frame := Rect2(fit.position + _view.position * cell, _view.size * cell).intersection(fit)
	if frame.size.x > 0.0 and frame.size.y > 0.0:
		draw_rect(frame, FRAME, false, 1.0)


## A marker centred on plot p, MARK px square.
func _marker(p: int, fit: Rect2, cell: Vector2) -> Rect2:
	var centre := fit.position + (Vector2(p % _w, p / _w) + Vector2(0.5, 0.5)) * cell
	var half := Vector2.ONE * MARK / 2.0
	return Rect2(centre - half, half * 2.0)


## Brings the ground up to `obs`: the plots whose entry changed.
func _paint(obs: Dictionary, board: HexBoard) -> void:
	var w := int(obs.get("width", 0))
	var h := int(obs.get("height", 0))
	var whose := [w, h, obs.get("perspective"), GameSettings.value("team_palette")]
	if whose != _whose or _img == null:
		_whose = whose
		_w = w
		_h = h
		_plots = {}
		_surveyed = {}
		_tex = null
		_img = null
		if w <= 0 or h <= 0:
			return
		_img = Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
		_img.fill(BG)
	var plots: Dictionary = obs.get("plots", {})
	var surveyed: Dictionary = obs.get("surveyed", {})
	if _tex != null and is_same(plots, _plots) and is_same(surveyed, _surveyed):
		return
	for was: Dictionary in [_plots, _surveyed]:
		for p: int in was:
			if not plots.has(p) and not surveyed.has(p):
				_img.set_pixel(p % w, p / w, BG)
	for p: int in surveyed:
		if not plots.has(p) and (_plots.has(p) or not _same_look(surveyed[p], _surveyed.get(p))):
			_img.set_pixel(p % w, p / w, _colour(board, p, surveyed[p], HexFog.SURVEYED))
	for p: int in plots:
		if not _same_look(plots[p], _plots.get(p)):
			_img.set_pixel(p % w, p / w, _colour(board, p, plots[p], HexFog.SEEN if plots[p]["visible"] else HexFog.REMEMBERED))
	_plots = plots
	_surveyed = surveyed
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
	else:
		_tex.update(_img)


## Whether two observed entries of one plot paint the same pixel (_colour):
## seen or not, and the same features. Each observation is a fresh copy, so
## after a turn most plots differ only by identity (sw-iqz6.13).
static func _same_look(a: Variant, b: Variant) -> bool:
	if is_same(a, b):
		return true
	if not (a is Dictionary and b is Dictionary):
		return false
	return a.get("visible", false) == b.get("visible", false) and a.get("features", []) == b.get("features", [])


## A plot's pixel: its ground, a road over it, whose site stands there.
static func _colour(board: HexBoard, p: int, entry: Dictionary, clarity: float) -> Color:
	var col := _ground_shade(board.ground_color(p))
	var shade := HexFog.shade_of(clarity)
	col = Color(col.r * shade, col.g * shade, col.b * shade)
	for f: Dictionary in entry.get("features", []):
		if int(f.get("owner", 0)) > 0:
			return _side_shade(col, int(f["owner"]), clarity >= HexFog.SEEN)
	return col


## The ground's colour as the minimap has it, a little darker than on the map.
static func _ground_shade(col: Color) -> Color:
	return col.lerp(BG, 0.25)


## `col` as the site of `player` colours it; less where it is only remembered.
static func _side_shade(col: Color, player: int, seen: bool) -> Color:
	return col.lerp(TeamPalette.color(player, col), 0.75 if seen else 0.5)
