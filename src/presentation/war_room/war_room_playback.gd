class_name WarRoomPlayback
extends RefCounted
## A resolved turn playing out in the war room (GDD 04 §4.8): which moment of
## it is shown, how long it takes and what the view knows then.
##   - The overworld is an OverworldFilm: an ordinary observation of the
##     moment, and the forces between two hexes. Map, minimap, cards and purse
##     show it as they show any observation.
##   - Battles are GameClient.playback's records.
##   - Everybody walks at one pace, PACE_MP movement points in the playback
##     time the player chose. It ends with the last step seen (and the film's
##     short tail); battles take the whole time. A turn in which nothing was
##     seen to happen has nothing to play.
## The war room asks it what to show; it draws nothing and holds no rules.

## Movement points in the chosen playback time (turn_seconds): 20 a second at
## the default 5 seconds (sw-ll4.26.6). A fixed pace, not the largest allowance
## in the rules, so a move takes as long whatever units exist.
const PACE_MP: float = 100.0

## The turn playing out (0 = none) and how far through it is (0..1).
var turn: int = 0
var t: float = 0.0
var film: OverworldFilm
## Battles in it: engagement ID -> playback record.
var battles: Dictionary = {}

## What each view it can be watched through knew before it (Perspective.key ->
## observation).
var _starts: Dictionary = {}
## How far the events were told (news).
var _told: float = -1.0
## Movement points the whole of it stands for.
var _length: float = PACE_MP


## Begins playing `n`, the turn that just resolved. Whether there is anything
## to see in it.
func start(n: int, starts: Dictionary, client: GameClient) -> bool:
	turn = n
	t = 0.0
	_starts = starts
	_told = -1.0
	_length = 1.0
	watch(client)
	return not (film.is_still() and battles.is_empty())


## Shows it as the client's present view saw it. The moment stays.
func watch(client: GameClient) -> void:
	var at := points()
	film = OverworldFilm.new(_starts.get(client.view.key(), {}), client.observe(), client.rules)
	battles = client.playback()
	var length := maxf(film.span, PACE_MP if not battles.is_empty() else 1.0)
	if length > _length:
		_length = length
		t = at / _length


func stop() -> void:
	turn = 0
	t = 0.0
	film = null
	battles = {}
	_starts = {}


func is_active() -> bool:
	return turn > 0


## Goes on by `delta` seconds, `turn_seconds` being the chosen playback time.
## False once it is over.
func advance(delta: float, turn_seconds: float) -> bool:
	t += delta / maxf(seconds(turn_seconds), 0.05)
	return t < 1.0


## How long the whole of it takes.
func seconds(turn_seconds: float) -> float:
	return turn_seconds * _length / PACE_MP


## The moment shown, in movement points.
func points() -> float:
	return t * _length


## The overworld at that moment, and the forces between two hexes then.
func obs() -> Dictionary:
	return film.frame(points())


func walkers() -> Array:
	return film.walkers(points())


## The overworld events that happened since this was last asked, up to the
## moment shown.
func news() -> Array:
	var since := _told
	_told = points()
	return film.events_between(since, _told)


## Whether battle `eid` is in it, and the frame of its record shown now.
func plays(eid: int) -> bool:
	return battles.has(eid)


func frame_in(eid: int) -> int:
	return RelationTip.frame_at(battles.get(eid, {}), t)
