class_name HexFog
extends RefCounted
## How clearly each hex of the overworld shows (GDD 08 §8.3): unknown, made
## out from afar, remembered, or in sight. It is one number that eases from
## one state to the next, so fog lifts and closes instead of jumping.
##   - The ground (the state texture of hex_ground.gdshader) and what is drawn
##     on it (`shade`) read the same number, so they fade together.
##   - What each state looks like is data: "_fog" in
##     data/ui/terrain_look.json (GroundLook.fog).
## Presentation only: what may be known at all is the observation's.

const UNKNOWN: float = 0.0
const SURVEYED: float = 1.0
const REMEMBERED: float = 2.0
const SEEN: float = 3.0

## Seconds a change takes (about: it eases out); below 0 = the interface's
## "fog_fade" (UiMotion).
var seconds: float = -1.0

var _width: int = 0
var _height: int = 0
var _whose: String = ""
var _plots: Dictionary = {}
var _surveyed: Dictionary = {}
var _reach: Dictionary = {}
var _goal: Dictionary = {}  # plot -> state; unknown ones are left out
var _now: Dictionary = {}  # plot -> what shows, for the ones on their way
var _image: Image
var _texture: ImageTexture
var _dirty: bool = false


## Takes over what `obs` knows and what is in reach (plot -> anything; empty =
## no reach shown). Another map or another view's knowledge shows at once.
func sync(obs: Dictionary, reach: Dictionary = {}) -> void:
	var w := int(obs.get("width", 0))
	var h := int(obs.get("height", 0))
	var whose := str(obs.get("perspective", ""))
	var plots: Dictionary = obs.get("plots", {})
	var surveyed: Dictionary = obs.get("surveyed", {})
	var anew := w != _width or h != _height or whose != _whose or _image == null
	if anew:
		_width = w
		_height = h
		_whose = whose
		_goal = {}
		_now = {}
		_reach = {}
		_image = Image.create_empty(maxi(w, 1), maxi(h, 1), false, Image.FORMAT_RGBA8)
		_image.fill(Color(0, 0, 0, 1))
		_texture = null
		_dirty = true
	if anew or not is_same(plots, _plots) or not is_same(surveyed, _surveyed):
		_plots = plots
		_surveyed = surveyed
		var goal := {}
		for p: int in surveyed:
			goal[p] = SURVEYED
		for p: int in plots:
			goal[p] = SEEN if plots[p]["visible"] else REMEMBERED
		var old := _goal
		for p: int in old:
			if not goal.has(p):
				_turn(p, UNKNOWN, anew)
		for p: int in goal:
			if old.get(p, UNKNOWN) != goal[p]:
				_turn(p, goal[p], anew)
		_goal = goal
	if reach != _reach:
		var before := _reach
		_reach = reach.duplicate()
		for p: int in before:
			_put(p)
		for p: int in reach:
			_put(p)


## Moves every changing hex on. Whether any still changes.
func step(delta: float) -> bool:
	if _now.is_empty():
		return false
	var time := _time()
	var k := 1.0 if time <= 0.0 else 1.0 - exp(-4.0 * delta / time)
	for p: int in _now.keys():
		var goal: float = _goal.get(p, UNKNOWN)
		var v := lerpf(_now[p], goal, k)
		if absf(v - goal) < 0.02:
			_now.erase(p)
		else:
			_now[p] = v
		_put(p)
	return true


func settle() -> void:
	var moving := _now.keys()
	_now = {}
	for p: int in moving:
		_put(p)


## How clearly plot p shows now (UNKNOWN .. SEEN).
func clarity(p: int) -> float:
	return _now.get(p, _goal.get(p, UNKNOWN))


## The brightness of what is drawn on plot p, 0..1.
func shade(p: int) -> float:
	return shade_of(clarity(p))


static func shade_of(c: float) -> float:
	var look := GroundLook.fog()
	var steps := [0.0, float(look["survey_glyph"]), float(look["memory_glyph"]), 1.0]
	var i := clampi(int(c), 0, 2)
	return lerpf(steps[i], steps[i + 1], clampf(c - i, 0.0, 1.0))


## A texel per hex for the ground shader: r how clearly it shows (0..1 for
## UNKNOWN .. SEEN), b in reach.
func field() -> ImageTexture:
	if _texture == null:
		_texture = ImageTexture.create_from_image(_image)
	elif _dirty:
		_texture.update(_image)
	_dirty = false
	return _texture


func _turn(p: int, to: float, at_once: bool) -> void:
	if at_once or _time() <= 0.0:
		_now.erase(p)
		_put_as(p, to)
	else:
		_now[p] = clarity(p)


func _time() -> float:
	return seconds if seconds >= 0.0 else UiMotion.seconds("fog_fade")


func _put(p: int) -> void:
	_put_as(p, clarity(p))


func _put_as(p: int, c: float) -> void:
	if p < 0 or p >= _width * _height:
		return
	@warning_ignore("integer_division")
	_image.set_pixel(p % _width, p / _width, Color(c / SEEN, 0.0, 1.0 if _reach.has(p) else 0.0, 1.0))
	_dirty = true
