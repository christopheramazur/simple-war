class_name HexCamera
extends RefCounted
## The overworld view's camera (GDD 04 §4.8): where it should look, where it
## looks now, and the maths between hexes and the view's pixels.
##   - It should look at a hex (ViewContexts.camera_plot) plus the pan the
##     player moved it by, at a zoom. A new camera hex drops the pan.
##   - What it shows glides there (step, CameraLag) and is exactly there once
##     settled.
## "World" lengths are px at zoom 1; view px = world px * the shown zoom.
## Presentation only: it knows the map's size and nothing else about it.

## Hex circumradius in px at zoom 1 (GDD 04 §4.8 hex view, U1Q20).
const HEX_SIZE: float = 64.0
const COL: float = 1.7320508 * HEX_SIZE
const ROW: float = 1.5 * HEX_SIZE
## The map in plots and the view in px.
var width: int = 0
var height: int = 0
var size: Vector2 = Vector2.ZERO
## Where it should look: a hex (-1 = none yet), the pan from it and the zoom.
var plot: int = -1
var pan: Vector2 = Vector2.ZERO
var zoom: float = 1.0
## What it shows glides there.
var lag := CameraLag.new()


## Points it at a hex. The first hex it is given shows at once.
func aim(p: int, z: float) -> void:
	var was := _shown()
	var unit := _unit()
	var first := plot < 0
	if p != plot:
		pan = Vector2.ZERO
	plot = p
	zoom = maxf(z, 0.01)
	_glide_from(was, unit)
	if first:
		lag.settle()


## Looks `delta` view px further that way.
func pan_by(delta: Vector2) -> void:
	look_at(goal() + delta * _unit())


## Drags the map by `delta` view px. At once, so the ground stays under the
## cursor, whatever glide is under way.
func drag_by(delta: Vector2) -> void:
	pan = clamped(goal() + delta * _unit()) - _home()


## Looks at a world point, kept over the map.
func look_at(world_point: Vector2) -> void:
	var was := _shown()
	pan = clamped(world_point) - _home()
	_glide_from(was, _unit())


## Zooms to `z`; what lies under view point `at` stays there.
func zoom_about(at: Vector2, z: float) -> void:
	var was := _shown()
	var unit := _unit()
	pan = clamped(to_world(at) - (at - size / 2.0) / maxf(z, 0.01)) - _home()
	zoom = maxf(z, 0.01)
	_glide_from(was, unit)


## Looks only as much further as brings `box` (in the world) inside `inside`
## (view px), at the zoom it is going to; a box too large for it is centred
## there.
func keep_in(box: Rect2, inside: Rect2) -> void:
	var from := (box.position - goal()) * zoom + size / 2.0
	var to := from + box.size * zoom
	var shift := Vector2.ZERO
	for i in 2:
		if to[i] - from[i] > inside.size[i]:
			shift[i] = (from[i] + to[i]) / 2.0 - inside.get_center()[i]
		elif from[i] < inside.position[i]:
			shift[i] = from[i] - inside.position[i]
		elif to[i] > inside.end[i]:
			shift[i] = to[i] - inside.end[i]
	if shift != Vector2.ZERO:
		look_at(goal() + shift / zoom)


## Moves what it shows towards where it should look. Whether it moved.
func step(delta: float) -> bool:
	return lag.step(delta, 1.0 / zoom)


func settle() -> void:
	lag.settle()


func is_settled() -> bool:
	return lag.is_settled()


## The world point it should have in the view's middle.
func goal() -> Vector2:
	return _home() + pan


## The world point in the view's middle now, and world px to a view px.
func _shown() -> Vector2:
	return goal() + lag.at


func _unit() -> float:
	return 1.0 / zoom + lag.unit


func _glide_from(was: Vector2, unit: float) -> void:
	lag.take(was - goal(), unit - 1.0 / zoom)


func _home() -> Vector2:
	return world(plot) if plot >= 0 else Vector2.ZERO


## A world point kept over the map.
func clamped(p: Vector2) -> Vector2:
	if width <= 0:
		return Vector2.ZERO
	return p.clamp(Vector2.ZERO, Vector2(COL * (width + 0.5), ROW * maxi(height, 1)))


# --- hexes and pixels -------------------------------------------------------------

func hex_size() -> float:
	return HEX_SIZE / _unit()


## A hex's centre in the world.
func world(p: int) -> Vector2:
	@warning_ignore("integer_division")
	var row := p / width if width > 0 else 0
	var col := p % width if width > 0 else 0
	return Vector2(COL * (col + 0.5 * (row & 1)), ROW * row)


## A hex's centre in view px from the origin.
func centre(p: int) -> Vector2:
	return world(p) / _unit()


## A hex's centre in the view.
func spot(p: int) -> Vector2:
	return to_view(world(p))


## Where the world's zero lies in the view.
func origin() -> Vector2:
	return size / 2.0 - _shown() / _unit()


func to_world(at: Vector2) -> Vector2:
	return _shown() + (at - size / 2.0) * _unit()


func to_view(world_point: Vector2) -> Vector2:
	return (world_point - _shown()) / _unit() + size / 2.0


## The hex under a view point, or -1.
func plot_at(at: Vector2) -> int:
	if width <= 0:
		return -1
	var u := to_world(at)
	var best := -1
	var best_d := HEX_SIZE * HEX_SIZE
	# The nearest centre is within a row and a column of the point's own.
	var row0 := roundi(u.y / ROW)
	for row in range(maxi(row0 - 1, 0), mini(row0 + 2, height)):
		var col0 := roundi(u.x / COL - 0.5 * (row & 1))
		for col in range(maxi(col0 - 1, 0), mini(col0 + 2, width)):
			var p := row * width + col
			var d := world(p).distance_squared_to(u)
			if d < best_d:
				best_d = d
				best = p
	return best


## The hexes that may touch the view, ascending: drawing costs what is on
## screen, not the size of the map (sw-f7ud).
func in_view() -> PackedInt64Array:
	var out := PackedInt64Array()
	var cells := view_cells()
	for row in range(cells.position.y, cells.end.y):
		for col in range(cells.position.x, cells.end.x):
			out.append(row * width + col)
	return out


## The columns and rows in_view covers (end exclusive; empty off the map).
func view_cells() -> Rect2i:
	var grid := Vector2(COL, ROW)
	var margin := Vector2(HEX_SIZE, HEX_SIZE) * 2.0
	var first := ((to_world(Vector2.ZERO) - margin) / grid).floor()
	var last := ((to_world(size) + margin) / grid).ceil()
	var c0 := maxi(int(first.x) - 1, 0)
	var r0 := maxi(int(first.y), 0)
	var c1 := mini(int(last.x) + 1, width)
	var r1 := mini(int(last.y) + 1, height)
	return Rect2i(c0, r0, maxi(c1 - c0, 0), maxi(r1 - r0, 0))


## The part of the plot grid in view, in plot units (one plot is 1 wide and 1
## tall; odd rows are not offset here): the minimap's frame.
func grid_rect() -> Rect2:
	if width <= 0:
		return Rect2()
	var unit := Vector2(COL, ROW)
	return Rect2(to_world(Vector2.ZERO) / unit, size * _unit() / unit)
