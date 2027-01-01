class_name Altitude
extends SimSystem
## Altitude (sw-l1su.85; arena 11 5a, 5b): a squad's height band, sparse
## squad column `alt` (0 ground, 1 low air, 2 high air), set by the altitude
## effect op ({"level", "ticks"}). A battle has it only when its ruleset has
## an `altitude` block (BattleRules.alt_on); core battles do not.
##
## - Take off and land: level 1 or 2 with ticks 0 stays until changed, and
##   only a squad whose lead unit's movement profile has can_fly may
##   do it (else `altitude_refused`); level 0 lands. Staying aloft costs
##   stamina_per_s Stamina each second (charged per tick); a squad that
##   cannot pay lands.
## - Cruise: a squad all of whose movement profiles have a cruise_m flies in
##   the low band all the time, without a take-off and for free (any ruleset).
## - Hop: level 1 with ticks > 0 is a short jump any squad may make; it
##   lands on its own `ticks` later (`alt_until`).
## - Who hits it: direct shots and delivered abilities pass a squad aloft
##   unless lobbed, or the shooter is aloft too or has the reach_air keyword
##   (ProjectileSystem); point bursts hit only squads on the ground
##   (Abilities.burst_at); contact strikes miss between bands (ArenaStrike)
##   and melee contact needs the same band (MeleeContact). A condition's
##   `aloft` (true/false) lets a hazard spare fliers (Effects).
## Each change logs `altitude` {squad, level, reason}. Runs first in the
## move phase.


func system_name() -> StringName:
	return &"altitude"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var r := state.rules
	if not r.alt_on:
		return
	var sq: BattleSquads = state.squads
	for row in sq.count():
		if sq.alt[row] == 0:
			continue
		var sid := sq.id_at(row)
		if not sq.is_active(row) or sq.alive[row] <= 0:
			set_level(state, sid, 0, -1, "gone")
		elif sq.alt_until[row] >= 0:
			if state.tick >= sq.alt_until[row]:
				set_level(state, sid, 0, -1, "hop_over")
		elif r.alt_stamina > 0:
			var cost := Fixed.round_div(r.alt_stamina, r.tps)
			if Pools.value(state, row, BattleSquads.STAMINA) < cost:
				set_level(state, sid, 0, -1, "tired")
			else:
				Pools.flow(state, row, BattleSquads.STAMINA, -cost, &"aloft")


## Squad `sid`'s band now (0 when the battle has none).
static func level(state: BattleState, row: int) -> int:
	if not state.rules.alt_on or row < 0:
		return 0
	return maxi(state.squads.alt[row], state.rules.sq_cruise[state.squads.tmpl[row]])


## Whether squad row `row` may stay aloft (its lead's movement can fly).
static func can_fly(state: BattleState, row: int) -> bool:
	var urow := ProjectileSystem.lead_unit(state, row)
	return urow >= 0 and state.rules.mv_can_fly[state.rules.ut_movement[state.units.tmpl[urow]]] == 1


## The altitude op (Effects): squad `sid` goes to `lvl` for `ticks` (0:
## until changed). Refused (logged) for a stay aloft without wings.
static func apply(state: BattleState, sid: int, lvl: int, ticks: int) -> void:
	var r := state.rules
	var row := state.squads.row_of(sid)
	if not r.alt_on or row < 0 or not state.squads.is_active(row):
		return
	if lvl > 0 and ticks <= 0 and not can_fly(state, row):
		state.events.push(&"altitude_refused", {"squad": sid, "level": lvl}, state.tick)
		return
	set_level(state, sid, lvl, state.tick + ticks if lvl > 0 and ticks > 0 else -1, "hop" if ticks > 0 and lvl > 0 else ("land" if lvl == 0 else "take_off"))


static func set_level(state: BattleState, sid: int, lvl: int, until: int, reason: String) -> void:
	var sq: BattleSquads = state.squads
	sq.set_value(sid, &"alt", lvl)
	sq.set_value(sid, &"alt_until", until)
	state.events.push(&"altitude", {"squad": sid, "level": lvl, "reason": reason}, state.tick)


## Whether a shot of squad row `by` (lobbed or not) can hit squad row `row`.
static func shot_reaches(state: BattleState, by: int, row: int, lobbed: bool) -> bool:
	if not state.rules.alt_on or level(state, row) == 0 or lobbed:
		return true
	return reaches_air(state, by)


## Whether squad row `by`'s direct shots can hit a squad that is aloft.
static func reaches_air(state: BattleState, by: int) -> bool:
	return by >= 0 and (level(state, by) > 0 or state.rules.sq_keywords[state.squads.tmpl[by]].has("reach_air"))
