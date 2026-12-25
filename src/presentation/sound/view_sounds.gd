class_name ViewSounds
extends RefCounted
## The ears of a ContextView (GDD 08 §8.9): it lets what the view shows be
## heard, once, from where on the screen it is seen, louder when the view is
## close. Only a main view is heard; the small ones (PiPs) are silent.

## A playback that goes further than this share of the record at once was
## moved by hand: what lies between is not heard.
const JUMP: float = 0.2

var view: ContextView
var map := MapSounds.new()
## The battle record playing, its score (BattleSounds), what comes next in it
## and the frame it was last heard at.
var _rec: Dictionary = {}
var _score: Array = []
var _next: int = 0
var _at: float = 0.0


func _init(v: ContextView) -> void:
	view = v


## The place the view shows, for as long as it is shown (call every frame).
func ambience() -> void:
	if not view.compact:
		SoundDeck.place(view.mode)


## Plays what happened in battle record `rec` since it was last heard, up to
## `frame`. Going back, or far ahead, is silent.
func battle(rec: Dictionary, fx: BattleFx, frame: float) -> void:
	if view.compact or view.art == null:
		return
	if not is_same(_rec, rec):
		_rec = rec
		_score = BattleSounds.score(fx, view.art.sounds)
		_next = 0
		_at = -1.0
	var far := maxf(float((rec.get("frames", []) as Array).size()) * JUMP, 2.0)
	var heard := frame >= _at and frame - _at <= far
	if frame < _at:
		_next = 0
	_at = frame
	var db := closeness_db()
	while _next < _score.size() and float(_score[_next][0]) <= frame:
		var s: Array = _score[_next]
		_next += 1
		if heard:
			SoundDeck.play(s[1], _on_screen(s[2]), db)


## Plays what overworld events are heard as (MapSounds.of), at their hexes.
func overworld(events: Array, obs: Dictionary) -> void:
	for s: Array in map.of(events, obs):
		_at_hex(s)


## Plays the one thing a turn is heard as that is not played out: `before` and
## `after` are what the player knew around it.
func at_once(before: Dictionary, after: Dictionary) -> void:
	map.learn(before)
	var s := map.first_of(after.get("events", []), after)
	if not s.is_empty():
		_at_hex(s)


func _at_hex(s: Array) -> void:
	var r := view.plot_rect(int(s[1]))
	SoundDeck.play(s[0], r.get_center() if r.has_area() else null)


## The player's own forces on the march, for as long as they walk.
func walking(walkers: Array, viewer: int) -> void:
	SoundDeck.hold(String(SoundTable.part("map").get("walking", "")), MapSounds.walking(walkers, viewer))


## How much quieter a battle is for being seen from far off (decibels).
func closeness_db() -> float:
	var far := SoundTable.part("far")
	var px := view.battle_area().size.x / maxf(float(_rec.get("width", 1)), 1.0)
	return clampf(linear_to_db(maxf(px, 0.01) / float(far.get("near_px", 12.0))), float(far.get("db", -8.0)), 0.0)


func _on_screen(metres: Variant) -> Variant:
	return view.get_global_transform() * view.to_view(metres) if metres is Vector2 else null
