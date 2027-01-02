class_name FogRules
extends RefCounted
## The ruleset's `fog` block, compiled (GDD 02 §2.16 Fog of war, MF1Q11;
## sw-ln92.12). BattleRules.fog is null in a battle without fog: every player
## then knows the whole field. A battle format's `fog` overrides the ruleset's
## `enabled`. Read-only once built.

## Metres to a fog cell: what one look uncovers at once. A divisor of the route
## planner's sector.
var cell: int
## What a route pays for ground nobody has seen, percent of open ground.
var unknown_pct: int
## How often a squad may plan again because of something its side has learnt,
## ticks. A leg that turns out to be cut is planned again at once.
var replan_ticks: int
## How long the ground takes to come into view, or to go out of it, ticks: what
## FogSide.reveals tells every view. What a side knows changes at once. A squad
## on its way uncovers ground a fog cell at a time, so what it sees takes as long
## as its last fog cell did: done as it looks again. Up to `reveal_most` that is;
## after longer, or for a change nobody walked to, `reveal_ticks`.
var reveal_ticks: int
var reveal_most: int
## The feature unknown ground is taken for.
var ground: int


static func compile(r: BattleRules, rs: Dictionary, format: Dictionary) -> FogRules:
	var v: Dictionary = rs.get("fog", {})
	if not bool(format.get("fog", v.get("enabled", false))):
		return null
	if r.motion == null:
		r.errors.append("fog of war needs movement.model momentum")
		return null
	var f := FogRules.new()
	f.cell = int(_need(r, v, "cell_m"))
	if f.cell <= 0 or RouteGates.SECTOR % f.cell != 0:
		r.errors.append("ruleset fog.cell_m must divide %d" % RouteGates.SECTOR)
		f.cell = 4
	f.unknown_pct = int(_need(r, v, "unknown_cost_pct"))
	f.replan_ticks = maxi(Timing.ticks(_need(r, v, "replan_every_s"), r.tps, "ruleset fog.replan_every_s", r.errors), 1)
	f.reveal_ticks = Timing.ticks(_need(r, v, "reveal_s"), r.tps, "ruleset fog.reveal_s", r.errors)
	f.reveal_most = Timing.ticks(_need(r, v, "reveal_most_s"), r.tps, "ruleset fog.reveal_most_s", r.errors)
	f.ground = r.feature_ids.find(str(_need(r, v, "unknown_ground")))
	if f.ground < 0:
		r.errors.append("ruleset fog.unknown_ground is not a feature")
		f.ground = 0
	return f


static func _need(r: BattleRules, v: Dictionary, key: String) -> Variant:
	if v.has(key):
		return v[key]
	r.errors.append("ruleset: fog of war needs fog.%s" % key)
	return 0
