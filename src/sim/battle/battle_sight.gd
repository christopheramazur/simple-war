class_name BattleSight
extends RefCounted
## The battle's fog rule (GDD 04 §4.4, sw-45su.4): which players of a
## perspective see a squad, as `seen_by` bits. The one place that decides it;
## the live observation, playback, inspection, relations and probes ask here.
##   - A squad's owner always sees it, also off the field (destroyed,
##     withdrawn, on the bench).
##   - Anyone else sees it while it is on the field and their side has it in
##     sight (`seen_by`), and never while the battle is deploying, unless it
##     is an ally's (BattleDeploy.hides).


## The players of `view` who see squad row `row` (0 = hidden). `looking` is
## view.mask(state.players), worked out once by the caller; `allies` are the
## allies of a one-player view.
static func of(state: BattleState, view: Perspective, looking: int, row: int, allies: PackedInt64Array = PackedInt64Array()) -> int:
	var sq := state.squads
	var owner := sq.player[row]
	var s := Perspective.sight(looking, owner, sq.seen_by[row])
	if s == Perspective.EVERYONE or s == 0:
		return s
	var mine := s & BattleSquads.bit(owner)
	if not sq.is_active(row):
		return mine
	if view.is_player() and BattleDeploy.hides(state, view.player, row, allies):
		return mine
	if view.is_all_players() and BattleDeploy.hiding(state):
		return mine
	return s


## Whether `view` sees squad row `row`.
static func sees(state: BattleState, view: Perspective, row: int, allies: PackedInt64Array = PackedInt64Array()) -> bool:
	return of(state, view, view.mask(state.players), row, allies) != 0
