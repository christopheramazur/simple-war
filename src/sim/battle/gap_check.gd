class_name GapCheck
extends RefCounted
## Whether a squad fits through a gap (GDD 02 §2.16 Narrow gaps, sw-ln92.3).
##
## In a gap a squad walks as a column of `files` side by side. The column may
## not get longer than the squad's coherency radius, measured from its front,
## less the room it needs to stretch (lag_full_m). So a squad needs enough
## files for the units it has left, and those files need a width. `need` is
## that width in cells, and the squad's routes are planned on the ground at
## least that wide (RouteLane): whether it fits, the way round, and how near
## it can get are one search. Casualties lower the need, and the route is then
## planned again.


## Whole cells a width of ground takes, less what a body squeezes on each side.
static func cells(r: BattleRules, across: int) -> int:
	return maxi((across - 2 * r.motion.squeeze + Fixed.ONE - 1) >> Fixed.FRAC_BITS, 1)


## How far a body stands off the middle of its cells before it needs the next
## one, fixed metres (RouteLane.fits): the ground they have to spare, halved.
static func slack(r: BattleRules, foot: int) -> int:
	return maxi(Fixed.from_int(cells(r, foot)) - foot + 2 * r.motion.squeeze, 0) / 2


## The fewest files that keep `count` units' column inside `radius`.
static func files(r: BattleRules, foot: int, count: int, radius: int) -> int:
	var ranks := maxi(radius - r.motion.lag_full, 0) / maxi(foot + r.motion.rank_gap, 1) + 1
	return maxi((count + ranks - 1) / ranks, 1)


static func width(r: BattleRules, foot: int, n: int) -> int:
	return n * foot + (n - 1) * r.motion.file_gap


## Cells of open ground squad `row` needs side by side.
static func need(state: BattleState, row: int) -> int:
	return report(state, row)["need_m"]


## The numbers behind `need`, for overlays and the blocked alert: files side
## by side, metres of width needed, and how long the column gets (fixed).
static func report(state: BattleState, row: int) -> Dictionary:
	var r := state.rules
	var foot := r.sq_foot[state.squads.tmpl[row]]
	var n := state.squads.alive[row]
	var f := files(r, foot, n, MovementSystem.coherency_m(state, row))
	return {"files": f, "need_m": cells(r, width(r, foot, f)),
		"column": ((n + f - 1) / f - 1) * (foot + r.motion.rank_gap)}
