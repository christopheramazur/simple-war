class_name OverworldSightLog
extends RefCounted
## Who looked from where, when, during the last resolved turn (GDD 02 §2.9).
## An entry is a force or site that looks from a hex from a moment on
## (SimEvent.at), until the next entry of the same one.
##   - Telling events: what happened on a hex is told to whoever saw the hex
##     at that moment, not to whoever saw it at some other moment of the turn
##     (OverworldVision.filter_events).
##   - Playback: the fog lifts and closes as the turn goes (OverworldFilm).
## Written while a turn resolves: OverworldTurn opens and closes it,
## OverworldVision.look adds the steps, Detachments.remove ends a band. It
## follows from the turn, so it is not hashed; a save keeps it beside the
## turn's events.

## Entry fields. PLOT is GONE from the moment a source stops looking.
const AT: int = 0
const PLAYER: int = 1
const KIND: int = 2
const ID: int = 3
const PLOT: int = 4
const SIGHT: int = 5
const SURVEY: int = 6

const GONE: int = -1

## Kinds of source, as stored.
const COMMANDER: int = 0
const BAND: int = 1
const FEATURE: int = 2

## The turn the entries are about (-1 = none yet).
var turn: int = -1
var entries: Array[PackedInt64Array] = []

var _latest: Dictionary = {}  # key -> its last entry


## Opens the log of the turn that resolves now, with everything that looks.
func begin(s: OverworldState) -> void:
	turn = s.turn
	entries = []
	_latest = {}
	renew(s)


## Logs every source that looks from elsewhere, or further, than its last
## entry says, and ends those that are gone: sites change hands and forces
## are hired without a step.
func renew(s: OverworldState) -> void:
	var left := _latest.duplicate()
	for src: Array in OverworldVision.sources(s):
		add(s, src)
		left.erase(_key(_index(src[OverworldVision.SOURCE_KIND]), src[OverworldVision.SOURCE_ID]))
	for k: int in left:
		_end(s, left[k])


## A source (OverworldVision.sources) looks from where it is now.
func add(s: OverworldState, src: Array) -> void:
	var kind: StringName = src[OverworldVision.SOURCE_KIND]
	var id: int = src[OverworldVision.SOURCE_ID]
	var e := PackedInt64Array([s.events.at, src[OverworldVision.SOURCE_PLAYER], _index(kind), id, src[OverworldVision.SOURCE_PLOT],
		OverworldStats.sight_of(s, kind, id), OverworldStats.survey_of(s, kind, id)])
	var last: PackedInt64Array = _latest.get(key_of(e), PackedInt64Array())
	if last.is_empty() or last.slice(PLAYER) != e.slice(PLAYER):
		_put(e)


## A force is off the map from now on.
func gone(s: OverworldState, kind: StringName, id: int) -> void:
	var last: PackedInt64Array = _latest.get(_key(_index(kind), id), PackedInt64Array())
	if not last.is_empty():
		_end(s, last)


## The sources of players `who` (player -> true; empty = everyone) that count at moment `at`:
## as they stood before it and as it left them, so two forces that step at
## the same moment see each other whichever is listed first.
func during(at: int, who: Dictionary = {}) -> Array[PackedInt64Array]:
	var before := {}
	var out: Array[PackedInt64Array] = []
	for e in entries:
		if e[AT] > at:
			break
		if e[AT] < at:
			before[key_of(e)] = e
		elif e[PLOT] != GONE and (who.is_empty() or who.has(e[PLAYER])):
			out.append(e)
	for k: int in before:
		var e: PackedInt64Array = before[k]
		if e[PLOT] != GONE and (who.is_empty() or who.has(e[PLAYER])):
			out.append(e)
	return out


## The entries about players `who`, for a client to play the turn back with.
## A site another side takes stops looking for them.
func of_players(who: Dictionary) -> Array[PackedInt64Array]:
	var out: Array[PackedInt64Array] = []
	var mine := {}
	for e in entries:
		var k := key_of(e)
		if who.has(e[PLAYER]):
			mine[k] = true
			out.append(e)
		elif mine.erase(k):
			out.append(_ended(e, e[AT]))
	return out


func to_data() -> Dictionary:
	return {"turn": turn, "entries": entries.duplicate()}


static func from_data(d: Dictionary) -> OverworldSightLog:
	var out := OverworldSightLog.new()
	out.turn = int(d.get("turn", -1))
	for e: PackedInt64Array in d.get("entries", []):
		out._put(e)
	return out


## The same number for every entry of one source.
static func key_of(e: PackedInt64Array) -> int:
	return _key(e[KIND], e[ID])


static func _key(kind: int, id: int) -> int:
	return id * 3 + kind


static func _index(kind: StringName) -> int:
	match kind:
		OverworldStats.COMMANDER: return COMMANDER
		OverworldStats.BAND: return BAND
	return FEATURE


func _put(e: PackedInt64Array) -> void:
	entries.append(e)
	_latest[key_of(e)] = e


func _end(s: OverworldState, last: PackedInt64Array) -> void:
	if last[PLOT] != GONE:
		_put(_ended(last, s.events.at))


static func _ended(e: PackedInt64Array, at: int) -> PackedInt64Array:
	return PackedInt64Array([at, e[PLAYER], e[KIND], e[ID], GONE, 0, 0])
