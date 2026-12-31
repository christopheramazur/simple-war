class_name MotionRules
extends RefCounted
## The numbers of the momentum model, compiled from the ruleset's `movement`
## block (GDD 02 §2.16 A squad in motion, sw-ln92.3). Read-only once built.
## Lengths are fixed metres; speeds and rates are per tick.
##
## Every number is the ruleset's: none has a value here, so a ruleset that turns
## the model on without one is refused by name.

## The footprint of a unit whose template gives none: a shape, and a size by
## size class.
var foot_shape: int = Footprint.SQUARE
var foot: Dictionary = {}
## Open ground kept between two neighbours of an open formation.
var clear_ground: int
## Ground kept between files, and between ranks, of a squad in a column.
var file_gap: int
var rank_gap: int
## How far a unit's side may press into a wall: it turns its shoulders.
var squeeze: int
## Share of the distance to its slot a unit makes up per tick, fixed.
var pull: int
## The front slows once a unit trails its place by `lag_slack`, and stands when
## it is `lag_stop` short of the coherency radius, or `lag_full` past a place
## farther out (always `lag_keep` short of the radius: units still move while it
## brakes). A column in a gap keeps `lag_full` of the radius free, or it could
## only crawl.
var lag_slack: int
var lag_full: int
var lag_stop: int
var lag_keep: int
## Speed of a step at right angles to the way a unit faces, percent.
var side_pct: int
## Local steering: a unit this near its goal does not go round anything.
var steer: int
## The share of its pace the front keeps while half the squad can't see its
## places.
var unseen: int
## Coherency radius of a formation that names none: past its farthest place.
var coherency_room: int
## The longest way round a squad takes over the way through, 0 = any.
var detour_max: int
## A unit this near its place shuffles there without turning to face its step.
var shuffle: int
## The least pull on a unit off its place while the squad stands, per tick.
var creep: int
## Two units trade places when their ways get this much shorter together.
var trade: int
## How far ahead a unit looks for one of another squad on a collision course,
## and the ground it leaves between them.
var look: int
var pass_gap: int
## Right of way in a gap: how far ahead a squad looks for one, and how far
## before it the one that waits stands.
var gap_look: int
var gap_wait: int
## Most bodies on ground where three or more friendly squads cross, 0 = any.
var cross_units: int


static func compile(r: BattleRules, v: Dictionary) -> MotionRules:
	var m := MotionRules.new()
	m.foot_shape = maxi(Footprint.SHAPES.find(str(_need(r, v, "footprint_shape"))), 0)
	var sizes: Dictionary = v.get("footprint_m", {})
	for k: String in DataSchema.SIZE_CLASSES:
		m.foot[k] = DataSchema.to_fixed(_need(r, sizes, k, "footprint_m."))
	m.clear_ground = _length(r, v, "clear_ground_m")
	m.file_gap = _length(r, v, "file_gap_m")
	m.rank_gap = _length(r, v, "rank_gap_m")
	m.squeeze = _length(r, v, "squeeze_m")
	m.pull = Fixed.round_div(_length(r, v, "pull_per_s"), r.tps)
	m.creep = _length(r, v, "creep_mps") / r.tps
	m.side_pct = int(_need(r, v, "sidestep_pct"))
	m.lag_slack = _length(r, v, "lag_slack_m")
	m.lag_full = maxi(_length(r, v, "lag_full_m"), m.lag_slack)
	m.lag_stop = _length(r, v, "lag_stop_m")
	m.lag_keep = _length(r, v, "lag_keep_m")
	m.unseen = Fixed.round_div(Fixed.from_int(int(_need(r, v, "unseen_pct"))), 100)
	m.coherency_room = _length(r, v, "coherency_room_m")
	m.steer = _length(r, v, "steer_m")
	m.shuffle = _length(r, v, "shuffle_m")
	m.trade = _length(r, v, "trade_m")
	m.detour_max = _length(r, v, "detour_max_m")
	m.look = _length(r, v, "look_m")
	m.pass_gap = _length(r, v, "pass_gap_m")
	m.gap_look = _length(r, v, "gap_look_m")
	m.gap_wait = _length(r, v, "gap_wait_m")
	m.cross_units = int(_need(r, v, "cross_units"))
	return m


static func _length(r: BattleRules, v: Dictionary, key: String) -> int:
	return DataSchema.to_fixed(_need(r, v, key))


## The value of `key`, or 0 and an error that names what is missing.
static func _need(r: BattleRules, v: Dictionary, key: String, of: String = "") -> Variant:
	if v.has(key):
		return v[key]
	r.errors.append("ruleset: movement.model momentum needs movement.%s%s" % [of, key])
	return 0
