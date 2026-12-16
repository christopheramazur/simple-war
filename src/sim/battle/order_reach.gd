class_name OrderReach
extends RefCounted
## Whether an ordered ability use can go where it is aimed (sw-l1su.100), for
## any battle's planning UI: now (in range), after closing in this turn
## (approach-then-cast: the order walks it in and the use waits as a pending
## cast, BattleState.pending_casts), or not this turn.
##
## It reads only what the ordering player may know now: the user's and the
## target's current positions, the ability's range, the user's own speed,
## pools and cooldowns, and whether its side sees the target. Never the
## opponent's orders or any forecast of the turn, so a preview built on it
## leaks nothing.

## Statuses. READY and APPROACH can be ordered; the rest cannot.
const READY := "ready"
const APPROACH := "approach"
const FAR := "far"
const NOT_READY := "not_ready"
const UNSEEN := "unseen"
const NO_TARGET := "no_target"
## An approach stops this far inside the reach (m), so the use goes off.
const APPROACH_MARGIN_M := 1.5


## Squad row `row`'s use of ability index `ab` on squad row `target_row`
## (-1: none) or at fixed point `point` (used when `target_row` is -1 and the
## ability targets a point; null otherwise). {"status", "ok" (bool),
## "dist_m", "range_m", "gap_m" (how far it must close), "move_m" (how far
## it can go this turn, running), "why" (the can_use reason when not
## ready)}. A self ability is READY whenever it can be used.
static func check(state: BattleState, row: int, ab: int, target_row: int = -1, point: Variant = null) -> Dictionary:
	var r := state.rules
	var sq := state.squads
	var out := {"status": NO_TARGET, "ok": false, "dist_m": 0.0, "range_m": -1.0, "gap_m": 0.0, "move_m": move_m(state, row), "why": ""}
	if row < 0 or ab < 0:
		return out
	var aid := Abilities.find(state, sq.id_at(row), ab)
	if aid < 0:
		out["why"] = "it has no such ability"
		return out
	var why := Abilities.can_use(state, aid)
	if not why.is_empty():
		out["status"] = NOT_READY
		out["why"] = why
		return out
	var targeting := String(BattleRules.TARGETING[r.ab_targeting[ab]])
	if targeting == "self":
		out["status"] = READY
		out["ok"] = true
		return out
	var tx := 0
	var ty := 0
	if target_row >= 0:
		if not sq.is_active(target_row):
			return out
		if sq.player[target_row] != sq.player[row] and sq.seen_by[target_row] & BattleSquads.bit(sq.player[row]) == 0:
			out["status"] = UNSEEN
			return out
		tx = sq.cx[target_row]
		ty = sq.cy[target_row]
	elif point is Vector2i:
		tx = (point as Vector2i).x
		ty = (point as Vector2i).y
	else:
		return out
	var reach := Stats.squad(state, row, Abilities.RANGE_STAT, r.ab_range[ab]) if r.ab_range[ab] >= 0 else -1
	var d := float(Fixed.distance(sq.cx[row], sq.cy[row], tx, ty)) / Fixed.ONE
	out["dist_m"] = snappedf(d, 0.1)
	if reach < 0:
		out["status"] = READY
		out["ok"] = true
		return out
	out["range_m"] = float(reach) / Fixed.ONE
	var gap := d - float(reach) / Fixed.ONE
	out["gap_m"] = snappedf(maxf(gap, 0.0), 0.1)
	if gap <= 0.0:
		out["status"] = READY
	elif gap <= float(out["move_m"]):
		out["status"] = APPROACH
	else:
		out["status"] = FAR
	out["ok"] = out["status"] != FAR
	return out


## check() plus where the use lands and where an approach stops (sw-4upn.3):
## "at" (the target's centre or the point, metres as a Vector2; null for a
## use with neither) and "stand" (metres: for APPROACH, the point on the
## line to "at" APPROACH_MARGIN_M inside the reach; otherwise where the user
## stands). The planning UI and the "use" intent (BattleIntents) read the
## same numbers.
static func aimed(state: BattleState, row: int, ab: int, target_row: int = -1, point: Variant = null) -> Dictionary:
	var out := check(state, row, ab, target_row, point)
	var me := pos_m(state, row) if row >= 0 else Vector2.ZERO
	var at: Variant = null
	if target_row >= 0:
		at = pos_m(state, target_row)
	elif point is Vector2i:
		at = Vector2(float((point as Vector2i).x), float((point as Vector2i).y)) / Fixed.ONE
	out["at"] = at
	out["stand"] = me
	if out["status"] == APPROACH and at is Vector2:
		var to: Vector2 = at
		var keep := maxf(float(out["range_m"]) - APPROACH_MARGIN_M, 0.5)
		out["stand"] = to + (me - to).normalized() * keep if me.distance_to(to) > keep else me
	return out


## Squad row `row`'s centre in metres.
static func pos_m(state: BattleState, row: int) -> Vector2:
	var sq := state.squads
	return Vector2(float(sq.cx[row]), float(sq.cy[row])) / Fixed.ONE


## How far squad row `row` can go in one turn, running at its base speed
## (m): its first member's movement profile times the turn's length.
static func move_m(state: BattleState, row: int) -> float:
	var r := state.rules
	if row < 0:
		return 0.0
	var members: PackedInt64Array = r.sq_members[state.squads.tmpl[row]]
	if members.is_empty():
		return 0.0
	var prof := r.ut_movement[members[0]]
	var turn_s := float(r.ticks_per_turn) / float(maxi(r.tps, 1))
	return float(r.mv_run_s[prof]) / Fixed.ONE * turn_s
