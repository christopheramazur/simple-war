class_name SideRoutes
extends BattleRoute
## The route planner of one side in the fog (GDD 02 §2.16 Fog of war;
## sw-ln92.12): BattleRoute over that side's picture (FogSide) instead of the
## true terrain. Unknown ground is open at a price, so a way nobody knows of
## leads through it, and a place is out of reach only when the picture rules
## out every way.

## FogSide.version the kept plans were made for.
var _version: int = -1


## The lane as `side` knows the ground now.
func lane_of(r: BattleRules, side: FogSide, route_class: int, cells: int) -> RouteLane:
	if _version != side.version:
		_version = side.version
		_lane_plans.clear()
		_lane_goals.clear()
		_lane_near.clear()
		fits.clear()
	var key := Vector3i(route_class, cells, 1 if side.turned else 0)
	var ln: SideLane = _lanes.get(key)
	if ln == null:
		ln = SideLane.start(r.rt_cost[route_class], r.fog.ground, r.width, r.height, cells, side.turned)
		_lanes[key] = ln
	var learnt := side.learnt
	while ln.upto < learnt.size():
		ln.learn(learnt[ln.upto], side.picture[learnt[ln.upto]])
		ln.upto += 1
	ln.gates.price = side.price
	return ln


func fork_lanes() -> SideRoutes:
	var c := SideRoutes.new()
	for key: Vector3i in _lanes:
		c._lanes[key] = (_lanes[key] as SideLane).fork()
	return c
