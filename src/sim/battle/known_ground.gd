class_name KnownGround
extends RefCounted
## What a side knows about the ground, and the only place the momentum model
## reads terrain for planning (GDD 02 §2.16 Narrow gaps, Fog of war;
## sw-ln92.3, sw-ln92.12). In the fog it answers with the side's own picture
## (FogSide), else with the truth. Shots and the steps units take keep to the
## truth (`true_lane`).

## What a side has learnt since its squads last planned: nothing that matters;
## something, so a leg that is cut is planned again; or it is time to plan all.
enum { SAME, NEWS, PLAN }


static func side(state: BattleState, player: int) -> FogSide:
	return state.fog.side(player) if state.fog != null else null


## The planner that knows what `player` knows.
static func routes(state: BattleState, player: int) -> BattleRoute:
	var s := side(state, player)
	return s.routes if s != null else state.rules.routes


## The lane `cells` wide for a route class, as `player` knows the ground, in
## the frame that player plans in.
static func lane(state: BattleState, player: int, route_class: int, cells: int) -> RouteLane:
	var r := state.rules
	var s := side(state, player)
	if s != null:
		return s.routes.lane_of(r, s, route_class, cells)
	return r.routes.lane(r, route_class, cells, r.turned(player))


## The lane one body of the squad walks: its largest member's footprint.
static func body_lane(state: BattleState, row: int) -> RouteLane:
	var r := state.rules
	var st := state.squads.tmpl[row]
	return lane(state, state.squads.player[row], r.sq_route_class[st], GapCheck.cells(r, r.sq_foot[st]))


## The lane the whole squad needs (GapCheck).
static func squad_lane(state: BattleState, row: int) -> RouteLane:
	return lane(state, state.squads.player[row], state.rules.sq_route_class[state.squads.tmpl[row]], GapCheck.need(state, row))


## body_lane on the ground as it is.
static func true_lane(state: BattleState, row: int) -> RouteLane:
	if state.fog == null or state.fog.frozen:
		return body_lane(state, row)
	var r := state.rules
	var st := state.squads.tmpl[row]
	return r.routes.lane(r, r.sq_route_class[st], GapCheck.cells(r, r.sq_foot[st]), r.turned(state.squads.player[row]))


static func passable(state: BattleState, player: int, route_class: int, x: int, y: int, flip: bool) -> bool:
	var r := state.rules
	var s := side(state, player)
	if s == null:
		return r.routes.passable(r, route_class, x, y, flip)
	var c := BattleRoute._cell(r, x, y, flip)
	return r.rt_cost[route_class][s.picture[s.picture.size() - 1 - c if flip else c]] > 0


## Player -> NEWS or PLAN, for those who have learnt of a change in where one
## can walk since their squads planned.
static func changed(state: BattleState) -> Dictionary:
	var out := {}
	if state.fog == null:
		if state.terrain_epoch != state.legs_epoch:
			for p in state.players:
				out[p] = NEWS
		return out
	var all := state.tick % state.rules.fog.replan_ticks == 0
	for p in state.players:
		var s: FogSide = state.fog.side(p)
		if s.epoch != s.planned:
			out[p] = PLAN if all else NEWS
	return out


static func planned(state: BattleState, news: Dictionary) -> void:
	state.legs_epoch = state.terrain_epoch
	if state.fog != null:
		for p: int in news:
			if news[p] == PLAN:
				var s: FogSide = state.fog.side(p)
				s.planned = s.epoch


## The battle's rules with the ground as `player` knows it: what every view,
## check and forecast made for that player gets. Unknown cells hold
## FogRules.ground, on the flat.
static func rules(state: BattleState, player: int) -> BattleRules:
	var s := side(state, player)
	if s == null or state.fog.frozen:
		return state.rules
	if s.rules != null and s.rules == state.rules:
		return s.rules  # inside as_seen
	if s.rules == null or s.rules_version != s.version:
		s.rules = state.rules.terrain_copy()
		s.rules.terrain = s.picture.duplicate()
		if not state.rules.elev.is_empty():
			var elev := state.rules.elev.duplicate()
			for c in elev.size():
				if elev[c] != 0 and not s.knows(state.rules, c % state.rules.width, c / state.rules.width):
					elev[c] = 0
			s.rules.elev = elev
		s.rules_version = s.version
	return s.rules


## Runs `work` with the battle standing on the ground as the one player of
## `view` knows it, and returns what it returns. Everything worked out for a
## player goes through here: observations, inspection, relations, order checks.
## Views of more than one player keep to the truth: they are for tools and for
## battles that are over (BattleSession.may_view). `work` must not run ticks.
static func as_seen(state: BattleState, view: Perspective, work: Callable) -> Variant:
	if state.fog == null or state.fog.frozen or not view.is_player() or side(state, view.player) == null:
		return work.call()
	var truth := state.rules
	state.rules = rules(state, view.player)
	var out: Variant = work.call()
	state.rules = truth
	return out
