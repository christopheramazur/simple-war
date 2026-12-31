class_name KnownGround
extends RefCounted
## What a side knows about the ground, and the only place the momentum model
## reads terrain for planning (GDD 02 §2.16 Narrow gaps, Fog of war;
## sw-ln92.3). Today every side knows the truth. When battles get a fog of war
## this answers with the side's own picture, and routes, gap checks,
## formations and blocked alerts follow without changing. Shots and the steps
## units take keep to the truth.


## The lane `cells` wide for a route class, as `player` knows the ground, in
## the frame that player plans in.
static func lane(r: BattleRules, player: int, route_class: int, cells: int) -> RouteLane:
	return r.routes.lane(r, route_class, cells, r.turned(player))


## The lane one body of the squad walks: its largest member's footprint.
static func body_lane(state: BattleState, row: int) -> RouteLane:
	var r := state.rules
	var st := state.squads.tmpl[row]
	return lane(r, state.squads.player[row], r.sq_route_class[st], GapCheck.cells(r, r.sq_foot[st]))


## The lane the whole squad needs (GapCheck).
static func squad_lane(state: BattleState, row: int) -> RouteLane:
	var r := state.rules
	return lane(r, state.squads.player[row], r.sq_route_class[state.squads.tmpl[row]], GapCheck.need(state, row))
