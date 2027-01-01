class_name SquadLaneRules
extends RefCounted
## The numbers of lanes inside a squad (ruleset fire.squad_lanes, GDD 02 §2.16
## Firing lanes and coordination; sw-ln92.8), compiled from the ruleset's
## `fire.arrange`. Read-only once built. Lengths are fixed metres.

const KEYS: Array[String] = ["every_s", "settle_s", "retry_s", "lane_m", "moving_pct", "swap_m", "freeze_m", "spare_m", "ahead_m", "ranks", "rings_m"]

## Ticks between two looks at a squad's arrangement.
var every: int = 1
## Ticks a squad keeps an arrangement, and a unit a spot, before the next.
var settle: int = 0
## Ticks before a unit that found no better spot looks again.
var retry: int = 0
## What a clear lane is worth, in metres of walking, and how much of that it is
## worth on the way, percent.
var lane: int = 0
var moving_pct: int = 100
## What a change costs beyond the walking: a trade of places, or per two units
## another arrangement.
var swap: int = 0
## Nothing changes once the squad has less than this left to its destination.
var freeze: int = 0
## Ground left beside a squad-mate's body in a lane.
var spare: int = 0
## How far beyond its weapons' reach a foe already counts.
var ahead: int = 0
## How many ranks it may stand in, staggered so that all see past each other.
var ranks: PackedInt64Array = PackedInt64Array()
## How far from its place a unit looks for a spot with a clear lane.
var rings: PackedInt64Array = PackedInt64Array()


static func compile(r: BattleRules, fire: Dictionary) -> SquadLaneRules:
	var l := SquadLaneRules.new()
	if r.lanes == null or r.motion == null:
		r.errors.append("ruleset: fire.squad_lanes needs fire.lane_discipline and movement.model momentum")
	var v: Dictionary = fire.get("arrange", {})
	for k in KEYS:
		if not v.has(k):
			r.errors.append("ruleset: fire.squad_lanes needs fire.arrange.%s" % k)
	l.every = maxi(Timing.ticks(v.get("every_s", 0), r.tps, "ruleset fire.arrange.every_s", r.errors), 1)
	l.settle = Timing.ticks(v.get("settle_s", 0), r.tps, "ruleset fire.arrange.settle_s", r.errors)
	l.retry = Timing.ticks(v.get("retry_s", 0), r.tps, "ruleset fire.arrange.retry_s", r.errors)
	l.lane = DataSchema.to_fixed(v.get("lane_m", 0))
	l.moving_pct = int(v.get("moving_pct", 100))
	l.swap = DataSchema.to_fixed(v.get("swap_m", 0))
	l.freeze = DataSchema.to_fixed(v.get("freeze_m", 0))
	l.spare = DataSchema.to_fixed(v.get("spare_m", 0))
	l.ahead = DataSchema.to_fixed(v.get("ahead_m", 0))
	for n: Variant in v.get("ranks", []):
		l.ranks.append(int(n))
	for m: Variant in v.get("rings_m", []):
		l.rings.append(DataSchema.to_fixed(m))
	return l
