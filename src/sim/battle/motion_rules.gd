class_name MotionRules
extends RefCounted
## The numbers of the momentum model, compiled from the ruleset's `movement`
## block (GDD 02 §2.16 A squad in motion, sw-ln92.3). Read-only once built.
## Lengths are fixed metres; speeds and rates are per tick.

const SIZES: Dictionary = {"small": "1.5", "medium": 2, "large": 3, "huge": 4}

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
## it is 2 m short of the coherency radius, or `lag_full` past a place farther
## out (always 1 m short of the radius: units still move while it brakes). A
## column in a gap keeps that much of the radius free, or it could only crawl.
var lag_slack: int
var lag_full: int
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


static func compile(r: BattleRules, v: Dictionary) -> MotionRules:
	var m := MotionRules.new()
	m.foot_shape = maxi(Footprint.SHAPES.find(str(v.get("footprint_shape", "square"))), 0)
	var sizes: Dictionary = v.get("footprint_m", {})
	for k: String in SIZES:
		m.foot[k] = DataSchema.to_fixed(sizes.get(k, SIZES[k]))
	m.clear_ground = DataSchema.to_fixed(v.get("clear_ground_m", 2))
	m.file_gap = DataSchema.to_fixed(v.get("file_gap_m", "0.4"))
	m.rank_gap = DataSchema.to_fixed(v.get("rank_gap_m", "0.4"))
	m.squeeze = DataSchema.to_fixed(v.get("squeeze_m", "0.2"))
	m.pull = Fixed.round_div(DataSchema.to_fixed(v.get("pull_per_s", 2)), r.tps)
	m.lag_slack = DataSchema.to_fixed(v.get("lag_slack_m", "0.5"))
	m.lag_full = maxi(DataSchema.to_fixed(v.get("lag_full_m", 2)), m.lag_slack)
	m.side_pct = int(v.get("sidestep_pct", 50))
	m.steer = DataSchema.to_fixed(v.get("steer_m", 3))
	m.unseen = Fixed.round_div(Fixed.from_int(int(v.get("unseen_pct", 20))), 100)
	m.coherency_room = DataSchema.to_fixed(v.get("coherency_room_m", 6))
	m.detour_max = DataSchema.to_fixed(v.get("detour_max_m", 0))
	return m

