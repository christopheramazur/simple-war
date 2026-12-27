class_name AmbienceMix
extends RefCounted
## The layers of one place's ambience (sound.json "places"): each sounds for a
## while, then rests for a while, at random, so the overworld's wind falls away
## now and then and birds or thunder take its place. SoundDeck fades each layer
## to what `asked()` says (its cue's fade time).
##
## The timing comes from the RNG it is given (the deck's own), never from the
## simulation's. The rules are the data's:
##   - at most `max_at_once` layers sound together;
##   - nothing is quiet for longer than `quiet` seconds: then a resting layer
##     starts (so the silence is at most `quiet` seconds, plus one frame).
##
## Levels here are the layers' targets; the fades are the deck's.

var place: String
## Each layer: {"cue", "level" (Vector2 low, high), "sounding", "resting"
## (Vector2 seconds), "timer", "on", "target"}.
var layers: Array[Dictionary] = []
## The longest stretch so far in which no layer sounded (seconds).
var longest_quiet: float = 0.0

var _rng: RandomNumberGenerator
var _max_at_once: int
var _quiet_max: float
var _quiet: float = 0.0


## `spec` is the place's entry in sound.json: {"max_at_once", "quiet", "layers":
## [{"cue", "level", "sounding", "resting"}]}.
func _init(name: String, spec: Dictionary, rng: RandomNumberGenerator) -> void:
	place = name
	_rng = rng
	_max_at_once = maxi(int(spec.get("max_at_once", 1)), 1)
	_quiet_max = maxf(float(spec.get("quiet", 3.0)), 0.0)
	for l: Dictionary in spec.get("layers", []):
		var resting := _span(l.get("resting", [0, 0]))
		layers.append({
			"cue": String(l.get("cue", "")),
			"level": _span(l.get("level", [1, 1])),
			"sounding": _span(l.get("sounding", [10, 10])),
			"resting": resting,
			# Starts resting, for a random part of its rest, so places differ.
			"timer": _rng.randf_range(0.0, resting.y),
			"on": false,
			"target": 0.0,
		})


## Moves the layers on by `delta` seconds.
func step(delta: float) -> void:
	for l: Dictionary in layers:
		l["timer"] = float(l["timer"]) - delta
		if float(l["timer"]) > 0.0:
			continue
		if bool(l["on"]):
			_rest(l)
		elif _sounding() < _max_at_once:
			_sound(l)
		else:
			l["timer"] = 0.0  # waits for a free place among the sounding ones
	if _sounding() == 0:
		_quiet += delta
		longest_quiet = maxf(longest_quiet, _quiet)
		if _quiet >= _quiet_max:
			_start_one()
	else:
		_quiet = 0.0


## The targets of the layers that sound now, by cue: cue -> level (0..1).
func asked() -> Dictionary:
	var out := {}
	for l: Dictionary in layers:
		if bool(l["on"]):
			out[l["cue"]] = float(l["target"])
	return out


## How many layers sound now.
func sounding() -> int:
	return _sounding()


func _sounding() -> int:
	var n := 0
	for l: Dictionary in layers:
		if bool(l["on"]):
			n += 1
	return n


func _sound(l: Dictionary) -> void:
	var lev: Vector2 = l["level"]
	l["on"] = true
	l["target"] = _rng.randf_range(lev.x, lev.y)
	l["timer"] = _pick(l["sounding"])


func _rest(l: Dictionary) -> void:
	l["on"] = false
	l["target"] = 0.0
	l["timer"] = _pick(l["resting"])


## A resting layer starts: the one that has rested longest.
func _start_one() -> void:
	var best: Dictionary = {}
	for l: Dictionary in layers:
		if not bool(l["on"]) and (best.is_empty() or float(l["timer"]) < float(best["timer"])):
			best = l
	if not best.is_empty():
		_sound(best)
	_quiet = 0.0


func _pick(span: Vector2) -> float:
	return _rng.randf_range(span.x, span.y)


static func _span(v: Variant) -> Vector2:
	var a: Array = v if v is Array else [v, v]
	return Vector2(float(a[0]), float(a[1]))
