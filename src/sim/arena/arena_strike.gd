class_name ArenaStrike
extends RefCounted
## The strike op (arena 02 §2.8, §3.5; sw-l1su.16). One landed hit of an
## arena move on one victim creature, queued through Health.queue.
##
## Per target: the attacker's accuracy accumulator adds the move's accuracy
## (threshold 1.0, no rolls, R-A1); a landed hit counts toward the every-16th
## crit (R-D3); the damage is ArenaFormula.damage on the attacker's attack and
## the victim's defence (crit ignores positive defence stages). Stats are the
## creature's base values for now: stage columns come with sw-l1su.18, and
## statuses and pools join the formula in their own beads.
##
## The effect carries its move's power, element (a damage type tag) and
## accuracy inline. Reading them from the owning move is left to the move
## runs bead; the compiled effect is the same either way.

const BASE_STAT: int = 100


## Strikes one victim unit `uid` of squad `ts` from squad `by`. `e` is the
## compiled strike effect (EffectRules: power, dtype, element, accuracy_pm).
## Returns the damage queued, in whole points (0 if the hit missed, or no
## creature stat is on file for either side).
static func strike(state: BattleState, by: int, ts: int, uid: int, e: Dictionary, depth: int = 0) -> int:
	var rules := state.rules
	var asrow := state.squads.row_of(by)
	var vsrow := state.squads.row_of(ts)
	if asrow < 0 or vsrow < 0:
		return 0
	var att: Dictionary = rules.creature_of.get(state.squads.tmpl[asrow], {})
	var dfn: Dictionary = rules.creature_of.get(state.squads.tmpl[vsrow], {})
	if att.is_empty() or dfn.is_empty():
		return 0
	var u := state.units
	var arow := _alive_unit_row(state, by)
	var vrow := u.row_of(uid)
	if arow < 0 or vrow < 0 or u.hp[vrow] <= 0:
		return 0
	# Accuracy and the crit count live on the attacker's one unit.
	var acc: PackedInt64Array = u.take_column(&"acc_hit")
	var landed: PackedInt64Array = u.take_column(&"hits")
	var step := ArenaFormula.accumulate(acc[arow], int(e["accuracy_pm"]))
	acc[arow] = step[0]
	var hit: bool = step[1]
	if hit:
		landed[arow] += 1
	u.put_column(&"acc_hit", acc)
	u.put_column(&"hits", landed)
	if not hit:
		return 0
	var element := str(e["element"])
	var type_pm := ArenaFormula.type_multiplier(rules.arena_chart, element, str(dfn["element"]))
	var same_pm := ArenaFormula.same_element_multiplier(element, str(att["element"]))
	var crit := ArenaFormula.is_crit(landed[arow])
	# Effective defence. With no stage columns yet it is the base value, so a
	# crit's base-defence rule (crit_defence) changes nothing here; it applies
	# once sw-l1su.18 makes the effective value differ from the base.
	var defence := int(dfn.get("defence", BASE_STAT))
	var dmg := ArenaFormula.damage(int(e["power"]), int(att.get("attack", BASE_STAT)), defence,
			type_pm, same_pm, ArenaFormula.CRIT if crit else ArenaFormula.NEUTRAL)
	if type_pm <= 0:
		dmg = 0  # immune: no damage, and nothing else to do
	if dmg > 0:
		Health.queue(state, -1, by, uid, ts, dmg * Fixed.ONE, int(e["dtype"]), depth)
	return dmg


## The row of the attacker's first living unit, or -1.
static func _alive_unit_row(state: BattleState, squad: int) -> int:
	var u := state.units
	for row in u.count():
		if u.squad[row] == squad and u.hp[row] > 0:
			return row
	return -1
