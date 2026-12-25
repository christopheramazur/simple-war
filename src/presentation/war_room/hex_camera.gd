class_name HexCamera
extends RefCounted
## The overworld view's camera (GDD 04 §4.8): where it should look, where it
## looks now, and the maths between hexes and the view's pixels.
##   - It should look at a hex (ViewContexts.camera_plot) plus the pan the
##     player moved it by, at a zoom. A new camera hex drops the pan.
##   - What it shows glides there (step) and is exactly there once settled.
##     With `glide` 0 it is there at once.
## "World" lengths are px at zoom 1; view px = world px * the shown zoom.
## Presentation only: it knows the map's size and nothing else about it.

## Hex circumradius in px at zoom 1 (GDD 04 §4.8 hex view, U1Q20).
const HEX_SIZE: float = 64.0
const COL: float = 1.7320508 * HEX_SIZE
const ROW: float = 1.5 * HEX_SIZE
## Closer than this to its goal (view px) it has arrived.
const NEAR_PX: float = 0.3

## Seconds a glide takes (about: it eases out). 0 = no glide.
var glide: float = 0.0
## The map in plots and the view in px.
var width: int = 0
var height: int = 0
var size: Vector2 = Vector2.ZERO
## Where it should look: a hex (-1 = none yet), the pan from it and the zoom.
var plot: int = -1
var pan: Vector2 = Vector2.ZERO
var zoom: float = 1.0

## Where it looks now: the world point in the view's middle, and one over the
## zoom. Both ease alike, so a point zoomed about stays where it is.
var _at: Vector2 = Vector2.ZERO
var _inv: float = 1.0
var _placed: bool = false


## Points it at a hex. The first hex it is given shows at once.
func aim(p: int, z: float) -> void:
	if p != plot:
		pan = Vector2.ZERO
	plot = p
	zoom = maxf(z, 0.01)
	if not _placed or glide <= 0.0:
		settle()
	_placed = _placed or p >= 0


## Looks `delta` view px further that way.
func pan_by(delta: Vector2) -> void:
	look_at(goal() + delta * _inv)


## Drags the map by `delta` view px. At once, so the ground stays under the
## cursor, whatever glide is under way.
func drag_by(delta: Vector2) -> void:
	var before := goal()
	pan = clamped(before + delta * _inv) - _home()
	_at += goal() - before


## Looks at a world point, kept over the map.
func look_at(world_point: Vector2) -> void:
	pan = clamped(world_point) - _home()
	if glide <= 0.0:
		settle()


## Keeps what lies under view point `at` there while the zoom changes to `z`
## (the zoom itself comes with the next aim).
func hold(at: Vector2, z: float) -> void:
	pan = clamped(to_world(at) - (at - size / 2.0) / maxf(z, 0.01)) - _home()


## Moves what it shows towards where it should look. Whether it still moves.
func step(delta: float) -> bool:
	if is_settled():
		return false
	if glide <= 0.0:
		settle()
		return false
	var k := 1.0 - exp(-4.0 * delta / glide)
	_at = _at.lerp(goal(), k)
	_inv = lerpf(_inv, 1.0 / zoom, k)
	if _at.distance_to(goal()) / _inv < NEAR_PX and absf(_inv * zoom - 1.0) < 0.001:
		settle()
	return true


func settle() -> void:
	_at = goal()
	_inv = 1.0 / zoom


func is_settled() -> bool:
	return _at == goal() and _inv == 1.0 / zoom


## The world point it should have in the view's middle.
func goal() -> Vector2:
	return _home() + pan


func _home() -> Vector2:
	return world(plot) if plot >= 0 else Vector2.ZERO


## A world point kept over the map.
func clamped(p: Vector2) -> Vector2:
	if width <= 0:
		return Vector2.ZERO
	return p.clamp(Vector2.ZERO, Vector2(COL * (width + 0.5), ROW * maxi(height, 1)))


# --- hexes and pixels -------------------------------------------------------------

func hex_size() -> float:
	return HEX_SIZE / _inv


## A hex's centre in the world.
func world(p: int) -> Vector2:
	@warning_ignore("integer_division")
	var row := p / width if width > 0 else 0
	var col := p % width if width > 0 else 0
	return Vector2(COL * (col + 0.5 * (row & 1)), ROW * row)


## A hex's centre in view px from the origin.
func centre(p: int) -> Vector2:
	return world(p) / _inv


## A hex's centre in the view.
func spot(p: int) -> Vector2:
	return to_view(world(p))


## Where the world's zero lies in the view.
func origin() -> Vector2:
	return size / 2.0 - _at / _inv


func to_world(at: Vector2) -> Vector2:
	return _at + (at - size / 2.0) * _inv


func to_view(world_point: Vector2) -> Vector2:
	return (world_point - _at) / _inv + size / 2.0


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
	var grid := Vector2(COL, ROW)
	var margin := Vector2(HEX_SIZE, HEX_SIZE) * 2.0
	var first := ((to_world(Vector2.ZERO) - margin) / grid).floor()
	var last := ((to_world(size) + margin) / grid).ceil()
	for row in range(maxi(int(first.y), 0), mini(int(last.y) + 1, height)):
		for col in range(maxi(int(first.x) - 1, 0), mini(int(last.x) + 1, width)):
			out.append(row * width + col)
	return out


## The part of the plot grid in view, in plot units (one plot is 1 wide and 1
## tall; odd rows are not offset here): the minimap's frame.
func grid_rect() -> Rect2:
	if width <= 0:
		return Rect2()
	var unit := Vector2(COL, ROW)
	return Rect2(to_world(Vector2.ZERO) / unit, size * _inv / unit)
