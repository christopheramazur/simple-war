class_name OverworldMinimap
extends Control
## The whole overworld in a small panel (sw-80ee): explored land (dimmer
## once only remembered), each side's plots in its colour, the player's own
## commanders and every battle, and the rectangle the overworld view shows.
## A press or a drag emits `plot_clicked` with the plot under the cursor; the
## owner centres the camera there. Presentation only: it draws the
## observation (OverworldSession.observe) and never changes state.
##
## The terrain is one pixel per plot in an image, so a large map costs one
## texture draw; the markers are a handful of rectangles.

## The player pressed or dragged on this plot.
signal plot_clicked(plot: int)

const BG: Color = Color("0d1217")
## Explored land in sight now, and remembered only (ContextView.GROUND).
const LAND_NOW: Color = Color("3a4236")
const LAND_SEEN: Color = Color("262c24")
## The view's rectangle and battles (ContextView's colours).
const FRAME: Color = Color("edb84c")
const BATTLE: Color = Color("ee7a5f")
const MARK: float = 4.0

## Terrain texture (null until a map is shown), its size in plots, and the
## facts it was painted for (show_overworld's key).
var _tex: ImageTexture
var _key: Array = []
var _w: int = 0
var _h: int = 0
## The overworld view as a rectangle in plot units (ContextView.overworld_view_grid).
var _view: Rect2 = Rect2()
## Plots of the player's own commanders and of every battle.
var _own: PackedInt64Array = PackedInt64Array()
var _battles: PackedInt64Array = PackedInt64Array()


func _init() -> void:
	name = "Minimap"
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	custom_minimum_size = Vector2(120, 80)


## Shows the overworld `obs` (OverworldSession.observe) with the view's
## rectangle `view` in plot units. The terrain image is rebuilt only when
## the observation's key facts change (turn, phase, perspective, map size,
## explored count): the view redraws on every hover and pan, and a full
## repaint of a large map each time would stall it.
func show_overworld(obs: Dictionary, view: Rect2) -> void:
	_view = view
	_w = int(obs.get("width", 0))
	_h = int(obs.get("height", 0))
	var plots: Dictionary = obs.get("plots", {})
	var key := [obs.get("turn"), obs.get("phase"), obs.get("perspective"), _w, _h, plots.size()]
	if key != _key or _tex == null:
		_key = key
		_tex = _paint(obs, _w, _h) if _w > 0 and _h > 0 else null
	var me := int(obs.get("player", 0))
	_own = PackedInt64Array()
	for c: Dictionary in obs.get("commanders", []):
		if me > 0 and int(c["player"]) == me:
			_own.append(int(c["plot"]))
	_battles = PackedInt64Array()
	for bt: Dictionary in obs.get("battles", []):
		_battles.append(int(bt["plot"]))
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
	for p: int in _battles:
		draw_rect(_marker(p, fit, cell), BATTLE)
	for p: int in _own:
		draw_rect(_marker(p, fit, cell), FRAME)
		draw_rect(_marker(p, fit, cell), BG, false, 1.0)
	var frame := Rect2(fit.position + _view.position * cell, _view.size * cell).intersection(fit)
	if frame.size.x > 0.0 and frame.size.y > 0.0:
		draw_rect(frame, FRAME, false, 1.0)


## A marker centred on plot p, MARK px square.
func _marker(p: int, fit: Rect2, cell: Vector2) -> Rect2:
	var centre := fit.position + (Vector2(p % _w, p / _w) + Vector2(0.5, 0.5)) * cell
	var half := Vector2.ONE * MARK / 2.0
	return Rect2(centre - half, half * 2.0)


## The terrain image: each explored plot in its colour, its side's colour
## over the land when a side owns a feature there. Unexplored plots stay BG.
static func _paint(obs: Dictionary, w: int, h: int) -> ImageTexture:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(BG)
	var plots: Dictionary = obs.get("plots", {})
	for p: int in plots:
		var entry: Dictionary = plots[p]
		var visible := bool(entry.get("visible", false))
		var col := LAND_NOW if visible else LAND_SEEN
		var owner := _owner_of(entry)
		if owner > 0:
			col = col.lerp(TeamPalette.color(owner, col), 0.7 if visible else 0.45)
		img.set_pixel(p % w, p / w, col)
	return ImageTexture.create_from_image(img)


## The first side owning a feature on an explored plot, 0 for none.
static func _owner_of(entry: Dictionary) -> int:
	for f: Dictionary in entry.get("features", []):
		if int(f.get("owner", 0)) > 0:
			return int(f["owner"])
	return 0
