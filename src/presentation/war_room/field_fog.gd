class_name FieldFog
extends RefCounted
## How clearly each part of a battlefield shows (GDD 02 §2.16 Fog of war):
## unknown, as last seen, or in sight. The battle's HexFog: the same states and
## the same way of fading ("field_fog_fade"), a number per fog cell for the ground shader.
## Presentation only: what may be known at all is the observation's
## (BattleProjection "fog").

## HexFog's clarity for each FogSide state, as the shader reads it (0..1).
const CLARITY: Array[float] = [HexFog.UNKNOWN / HexFog.SEEN, HexFog.REMEMBERED / HexFog.SEEN, 1.0]

## Seconds a change takes; below 0 = the interface's "field_fog_fade".
var seconds: float = -1.0

var _of: Dictionary = {}
var _whose: String = ""
var _goal := PackedByteArray()
var _now := PackedFloat32Array()
var _moving := PackedInt32Array()
var _image: Image
var _texture: ImageTexture


## Takes over `fog` (FogSide.shown; {}: no fog) of the view and battle `whose`.
## Another view or battle shows at once.
func sync(fog: Dictionary, whose: String) -> void:
	if whose == _whose and (is_same(fog, _of) or fog == _of):
		return
	var anew: bool = whose != _whose or _of.is_empty() or fog.is_empty() or _of["w"] != fog["w"] or _of["h"] != fog["h"]
	_of = fog
	_whose = whose
	_moving = PackedInt32Array()
	if fog.is_empty():
		return
	_goal = FogSide.mask(fog)
	if anew:
		_now = PackedFloat32Array()
		_now.resize(_goal.size())
		_texture = null
		_image = Image.create_empty(int(fog["w"]), int(fog["h"]), false, Image.FORMAT_RF)
	for i in _goal.size():
		var to := CLARITY[_goal[i]]
		if anew:
			_now[i] = to
			_put(i)
		elif not is_equal_approx(_now[i], to):
			_moving.append(i)


## Moves every changing cell on. Whether any still changes.
func step(delta: float) -> bool:
	if _moving.is_empty():
		return false
	var time := seconds if seconds >= 0.0 else UiMotion.seconds("field_fog_fade")
	var k := 1.0 if time <= 0.0 else 1.0 - exp(-4.0 * delta / time)
	var left := PackedInt32Array()
	for i in _moving:
		var goal := CLARITY[_goal[i]]
		var v := lerpf(_now[i], goal, k)
		if absf(v - goal) < 0.01:
			v = goal
		else:
			left.append(i)
		_now[i] = v
		_put(i)
	_moving = left
	if _texture != null:
		_texture.update(_image)
	return true


## The texture for the ground shader, a texel per fog cell, or null: no fog.
func field() -> ImageTexture:
	if _of.is_empty():
		return null
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	return _texture


## Where the texture lies on the field, in metres.
func area() -> Rect2:
	var c := float(_of.get("cell", 1))
	return Rect2(_of.get("x", 0), _of.get("y", 0), int(_of.get("w", 0)) * c, int(_of.get("h", 0)) * c)


func _put(i: int) -> void:
	var w := int(_of["w"])
	@warning_ignore("integer_division")
	_image.set_pixel(i % w, i / w, Color(_now[i], 0.0, 0.0))
