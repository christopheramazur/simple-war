class_name ArenaStrike
extends RefCounted
## The strike op (arena 02 §2.8, §3.5; sw-l1su.16). One landed hit of an
## arena move on one victim creature, queued through Health.queue.
##
## Per target: the attacker's accuracy accumulator adds the move's effective
## accuracy (threshold 1.0, no rolls, R-A1); a landed hit counts toward the
## every-16th crit (R-D3); the damage is ArenaFormula.damage. No spread and no
## draw (owner, 2026-12-01): a hit's strength comes from the creatures'
## stats and from how each is doing now, every factor in the `strike` event:
## - power: the move's power times the attacker's squad.power_pct.<element>
##   (weather, fields; arena 04 §2.5 step 2, sw-l1su.23);
## - attack: the creature's attack times the pressure on its body weapon's
##   damage (weapon.modes.*.damage: buffs, burn, pool-band effects), then its
##   attack stage (sw-l1su.18);
## - defence: the victim's defence after its defence stage; a crit takes the
##   lower of that and the base (R-D3);
## - matchup: DamagePipeline.matchup (the chart product over the victim's
##   types through defense.element_pct; sw-l1su.17), so the pipeline does
##   not apply it again (Health.F_TYPED);
## - accuracy: the move's accuracy times the pressure on the weapon's
##   accuracy (paralysis, Prowess), then the accuracy stage over the victim's
##   evasion stage (R-A2: capped at 1000, floored at 50).

const BASE_STAT: int = 100
const ACC_FLOOR: int = 50


## Strikes one victim unit `uid` of squad `ts` from squad `by`. `e` is the
## compiled strike effect (EffectRules: power, dtype, element, accuracy_pm).
## Returns the damage queued, in whole points (0 if the hit missed, or no
## creature stat is on file for either side). `landing`: a hit on a creature
## that is landing takes the landing bonus, as the body weapon's hits do
## (BattleSwitch.landed_damage; a creature's fired moves, ArenaMoveFire).
static func strike(state: BattleState, by: int, ts: int, uid: int, e: Dictionary, depth: int = 0, landing: bool = false) -> int:
	var f := factors(state, by, ts, uid, e)
	if f.is_empty():
		return 0
	# A contact blow cannot reach another height band (sw-l1su.85).
	if e.get("contact", false) and Altitude.level(state, state.squads.row_of(by)) != Altitude.level(state, state.squads.row_of(ts)):
		state.events.push(&"strike", {"squad": by, "target": ts, "unit": uid, "element": e["element"], "hit": false, "aloft": true, "damage": 0}, state.tick)
		return 0
	var u := state.units
	var arow: int = f["arow"]
	# Accuracy and the crit count live on the attacker's one unit.
	var acc: PackedInt64Array = u.take_column(&"acc_hit")
	var landed: PackedInt64Array = u.take_column(&"hits")
	var step := ArenaFormula.accumulate(acc[arow], int(f["accuracy"]))
	acc[arow] = step[0]
	var hit: bool = step[1]
	if hit:
		landed[arow] += 1
	u.put_column(&"acc_hit", acc)
	u.put_column(&"hits", landed)
	var dmg := 0
	var crit := false
	if hit:
		crit = ArenaFormula.is_crit(landed[arow])
		var defence: int = ArenaFormula.crit_defence(f["defence"], f["base_defence"]) if crit else f["defence"]
		dmg = ArenaFormula.damage(f["power"], f["attack"], defence, f["type_pm"], f["same_pm"],
				ArenaFormula.CRIT if crit else ArenaFormula.NEUTRAL)
		if landing:
			dmg = BattleSwitch.landed_damage(state, state.squads.row_of(ts), dmg)
	state.events.push(&"strike", {"squad": by, "target": ts, "unit": uid, "element": e["element"],
		"power": f["power"], "attack": f["attack"], "defence": f["defence"], "type_pm": f["type_pm"],
		"same_pm": f["same_pm"], "accuracy": f["accuracy"], "hit": hit, "crit": crit, "damage": dmg}, state.tick)
	if dmg > 0:
		var flags := Health.F_TYPED | (Health.F_CONTACT if e.get("contact", false) else 0)
		Health.queue(state, -1, by, uid, ts, dmg * Fixed.ONE, int(e["dtype"]), depth, flags)
	return dmg


## Every factor of a strike from squad `by` on unit `uid` of squad `ts`, as
## it stands now (pure: reads, writes nothing; the forecast and the trace show
## these): power, attack, defence, base_defence, type_pm, same_pm, accuracy
## (permille, R-A2), and arow (the attacker's unit row). {} when either side
## is not a creature or a unit is gone.
static func factors(state: BattleState, by: int, ts: int, uid: int, e: Dictionary) -> Dictionary:
	var rules := state.rules
	var asrow := state.squads.row_of(by)
	var vsrow := state.squads.row_of(ts)
	if asrow < 0 or vsrow < 0:
		return {}
	var att: Dictionary = rules.creature_of.get(state.squads.tmpl[asrow], {})
	var dfn: Dictionary = rules.creature_of.get(state.squads.tmpl[vsrow], {})
	if att.is_empty() or dfn.is_empty():
		return {}
	var u := state.units
	var arow := _alive_unit_row(state, by)
	var vrow := u.row_of(uid)
	if arow < 0 or vrow < 0 or u.hp[vrow] <= 0:
		return {}
	var element := str(e["element"])
	# An empty element is a neutral move: no chart, no power_pct (tests use it).
	var dtype := int(e["dtype"]) if element != "" else -1
	# Power: weather and fields on this element (squad.power_pct.<element>).
	var power := int(e["power"])
	if dtype >= 0:
		var stat := StringName("squad.power_pct." + rules.damage_types[dtype])
		if state.mod_stats.has(stat):
			power = Fixed.round_div(power * Stats.squad(state, asrow, stat, Fixed.from_int(100)), 100 * Fixed.ONE)
	# Attack: base, the pressure on the body weapon's damage, then the stage.
	var attack := int(att.get("attack", BASE_STAT))
	attack = _pressure(state, arow, &"weapon.modes.*.damage", attack, true)
	attack = ArenaStages.apply(state, asrow, ArenaStages.Stat.ATTACK, attack)
	var base_defence := int(dfn.get("defence", BASE_STAT))
	var defence := ArenaStages.apply(state, vsrow, ArenaStages.Stat.DEFENCE, base_defence)
	var type_pm := DamagePipeline.matchup(state, vrow, dtype) * 10 if dtype >= 0 else ArenaFormula.NEUTRAL
	var same_pm := ArenaFormula.NEUTRAL
	for t: String in att.get("types", PackedStringArray([str(att.get("element", ""))])):
		if ArenaFormula.same_element_multiplier(element, t) != ArenaFormula.NEUTRAL:
			same_pm = ArenaFormula.SAME_ELEMENT
	var accuracy := _pressure(state, arow, &"weapon.modes.*.accuracy", int(e["accuracy_pm"]), false)
	var a_stage := ArenaStages.stage(state, asrow, ArenaStages.Stat.ACCURACY)
	var e_stage := ArenaStages.stage(state, vsrow, ArenaStages.Stat.EVASION)
	if a_stage != 0 or e_stage != 0:
		accuracy = clampi(accuracy * ArenaStages.pct(a_stage) / ArenaStages.pct(e_stage), ACC_FLOOR, ArenaFormula.NEUTRAL)
	return {"power": power, "attack": maxi(attack, 1), "defence": maxi(defence, 1), "base_defence": base_defence,
		"type_pm": type_pm, "same_pm": same_pm, "accuracy": clampi(accuracy, 0, ArenaFormula.NEUTRAL), "arow": arow}


## `value` scaled by the modifiers on the unit's weapon stat `stat`: the stat
## read from a reference base, over that base. A creature's moves feel the
## same pressure as its body weapon (increased and more terms). For damage
## the reference is large (1000 points), so a flat weapon-damage term barely
## moves attack; for accuracy it is 1.0, so a flat +0.1 is +10 %.
static func _pressure(state: BattleState, urow: int, stat: StringName, value: int, big_ref: bool) -> int:
	if not state.mod_stats.has(stat) or not Stats.unit_has_mods(state, urow, stat):
		return value
	var ref := 1000 * Fixed.ONE if big_ref else Fixed.ONE
	return maxi(Fixed.round_div(value * Stats.unit(state, urow, stat, ref), ref), 0)


## The row of the attacker's first living unit, or -1.
static func _alive_unit_row(state: BattleState, squad: int) -> int:
	var u := state.units
	for row in u.count():
		if u.squad[row] == squad and u.hp[row] > 0:
			return row
	return -1
