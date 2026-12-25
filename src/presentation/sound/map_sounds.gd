class_name MapSounds
extends RefCounted
## What an overworld turn sounds like to the one who watches it (GDD 08 §8.9):
## which cue each event it was told is heard as, by whose it is, and when an
## enemy commander comes into sight. The table's "events" and "map" say which.
## It reads observations (a frame of the turn's film is one) and plays nothing.

## What the watcher knew when it last listened: battles its own commanders are
## in (engagement ID -> true) and enemy commanders in sight (ID -> true).
var _our_battles: Dictionary = {}
var _in_sight: Dictionary = {}


## Takes in what is known before a turn, so that only what is new is heard.
func learn(obs: Dictionary) -> void:
	_note_battles(obs)
	_in_sight = _enemies(obs)


## What is heard of `events`, those that happened up to the moment `obs`
## shows, and of what came into sight: [[cue ID, plot (-1: nowhere)]].
func of(events: Array, obs: Dictionary) -> Array:
	var out := []
	var viewer := int(obs.get("player", 0))
	_note_battles(obs)
	for e: Dictionary in events:
		var d: Dictionary = e["data"]
		var cue := cue_of(StringName(e["type"]), d, viewer, _ours(d))
		if not cue.is_empty():
			out.append([cue, int(d.get("plot", -1))])
	var now := _enemies(obs)
	for cid: int in now:
		if not _in_sight.has(cid):
			out.append([String(SoundTable.part("map").get("sighted", "")), int(now[cid])])
	_in_sight = now
	return out


## What a turn that is not played out is heard as: one thing, the first in the
## table's order of `events`. [cue ID, plot], or [] for nothing.
func first_of(events: Array, obs: Dictionary) -> Array:
	var viewer := int(obs.get("player", 0))
	_note_battles(obs)
	for type: String in SoundTable.part("events"):
		for e: Dictionary in events:
			if String(e["type"]) == type:
				var d: Dictionary = e["data"]
				var cue := cue_of(StringName(type), d, viewer, _ours(d))
				if not cue.is_empty():
					return [cue, int(d.get("plot", -1))]
	return []


## The cue of one event ("" = not heard). `ours`: it is about a battle the
## viewer's own commanders are in.
static func cue_of(type: StringName, d: Dictionary, viewer: int, ours: bool = false) -> String:
	var by: Dictionary = {}
	var row: Variant = SoundTable.part("events").get(String(type))
	if row is Dictionary:
		by = row
	if by.is_empty():
		return ""
	var whose := int(d.get("winner", d.get("player", 0)))
	if type == &"battle_resolved" and (not ours or whose <= 0):
		return ""  # somebody else's, or nobody won
	if viewer > 0 and by.has("from_us") and int(d.get("from", 0)) == viewer:
		return String(by["from_us"])
	if type == &"battle_started":
		return String(by.get("ours" if ours else "other", ""))
	return String(by.get("other" if viewer <= 0 or whose <= 0 else ("ours" if whose == viewer else "theirs"), ""))


## How loudly the watcher hears forces walk (0..1): its own only, more of them
## a little louder. `walkers`: OverworldFilm.walkers.
static func walking(walkers: Array, viewer: int) -> float:
	var n := 0
	for w: Dictionary in walkers:
		if int((w["record"] as Dictionary).get("player", 0)) == viewer:
			n += 1
	return 0.0 if n == 0 else minf(0.55 + 0.15 * n, 1.0)


func _ours(d: Dictionary) -> bool:
	return _our_battles.has(int(d.get("engagement", -1)))


func _note_battles(obs: Dictionary) -> void:
	var viewer := int(obs.get("player", 0))
	var at := {}
	for c: Dictionary in obs.get("commanders", []):
		if int(c["player"]) == viewer:
			at[int(c["plot"])] = true
	for b: Dictionary in obs.get("battles", []):
		if at.has(int(b["plot"])):
			_our_battles[int(b["engagement"])] = true


static func _enemies(obs: Dictionary) -> Dictionary:
	var viewer := int(obs.get("player", 0))
	var out := {}
	if viewer <= 0:
		return out
	for c: Dictionary in obs.get("commanders", []):
		if int(c["player"]) != viewer and int(c["player"]) > 0:
			out[int(c["id"])] = int(c["plot"])
	return out
