class_name FieldFog
extends RefCounted
## How clearly each part of a battlefield shows (GDD 02 §2.16 Fog of war):
## unknown, as last seen, or in sight; a number per fog cell for the ground
## shader, as bright as HexFog's.
## Presentation only. What changes, when and over how long is the sim's to say
## (FogSide.reveals, from the ruleset's fog.reveal_s); this draws it at the
## battle's own time, so a paused, sought or sped-up battle shows the same fog
## at the same moment. What may be known at all is the observation's
## (BattleProjection "fog").

## HexFog's clarity for each FogSide state, as the shader reads it (0..1).
const CLARITY: Array[float] = [HexFog.UNKNOWN / HexFog.SEEN, HexFog.REMEMBERED / HexFog.SEEN, 1.0]

var _of: Dictionary = {}
var _whose: String = ""
## The battle's time shown, in ticks; while no turn is played it runs on from
## the observation's, until what the sim began is done.
var _tick: float = 0.0
var _standing: bool = false
var _now := PackedFloat32Array()
var _image: Image
var _texture: ImageTexture


## Takes over `fog` (FogSide.shown; {}: no fog) of the view and battle `whose`,
## at tick `tick` of the battle while a turn is played back; below 0: as
## observed.
func sync(fog: Dictionary, whose: String, tick: float = -1.0) -> void:
	var same: bool = whose == _whose and (is_same(fog, _of) or fog == _of)
	var stood := _standing
	_standing = tick < 0.0
	if fog.is_empty():
		_of = fog
		_whose = whose
		return
	if _standing:
		tick = _tick if same and stood else float(fog.get("tick", 0))
	if same and tick == _tick:
		return
	_tick = tick
	if not same:
		_take(fog)
		_whose = whose
	_reveal()


## Lets time run on while no turn is played. Whether anything still changes.
func step(delta: float) -> bool:
	if not _standing or _of.is_empty() or not _unfinished():
		return false
	_tick += delta * float(_of.get("tps", 1))
	_reveal()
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


## Every cell as the fog leaves it.
func _take(fog: Dictionary) -> void:
	if _image == null or _of.is_empty() or _of["w"] != fog["w"] or _of["h"] != fog["h"]:
		_now = PackedFloat32Array()
		_now.resize(int(fog["w"]) * int(fog["h"]))
		_now.fill(-1.0)
		_image = Image.create_empty(int(fog["w"]), int(fog["h"]), false, Image.FORMAT_RF)
		_texture = null
	_of = fog
	var states := FogSide.mask(fog)
	for i in states.size():
		_put(i, CLARITY[states[i]])


## The cells that change, as far as they have come.
func _reveal() -> void:
	var list := _list()
	var at := roundi(_tick * 1000.0)
	if _settled():
		at = (1 << 62)
	for o in range(0, list.size(), FogSide.REVEAL_STRIDE):
		var level := FogSide.level(list, o, at) / 1000.0
		var low := mini(int(level), CLARITY.size() - 2)
		_put(list[o], lerpf(CLARITY[low], CLARITY[low + 1], level - low))
	if _texture != null:
		_texture.update(_image)


## Whether every change shows as what it comes to: for a player who wants no
## motion, and in a still of a battle that stands. A still of a turn being played
## shows its moment.
func _settled() -> bool:
	return bool(GameSettings.value("reduced_motion")) or (_standing and UiMotion.flow() == 0.0)


func _unfinished() -> bool:
	if _settled():
		return false
	var list := _list()
	for o in range(0, list.size(), FogSide.REVEAL_STRIDE):
		if list[o + 4] > _tick:
			return true
	return false


func _list() -> PackedInt64Array:
	return _of.get("reveals", PackedInt64Array())


func _put(i: int, clarity: float) -> void:
	if _now[i] == clarity:
		return
	_now[i] = clarity
	var w := int(_of["w"])
	@warning_ignore("integer_division")
	_image.set_pixel(i % w, i / w, Color(clarity, 0.0, 0.0))
