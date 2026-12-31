class_name DamagePipeline
extends RefCounted
## One hit through a Defensive Profile, in the order fixed by R7Q1:
##   Evasion -> Block -> [Matchup] -> Resistance -> Flat -> Percentage -> Floor
##   -> Temporary HP -> Hit Points -> Absorption.
## The matchup step (arena 04 §2.5 step 6, sw-l1su.17) is for creatures only.
## Evasion, with the cover a unit stands in, takes its percent off every hit
## (owner, 2026-12-31): a shot that reaches a unit always does something. Block
## is chance-based, as a deterministic accumulator: a 25% chance blocks exactly
## every 4th hit (R2Q6). Every step is reported in the
## result so tooltips show the real calculation (R1Q3, R3Q10).

## Applies one hit of `damage` of `dtype` to unit row `row`. `cover_pct` is
## the terrain cover evasion at the target's position.
## Returns {evaded, blocked, resisted, flat, percent, floored, through, to_temp,
##          to_hp, absorbed, killed, terms: Array[[step, value]]}. `through` is
## the damage left after every defence, before temporary HP; `evaded` is what
## evasion and cover took off.


## `flags` are Health.F_* bits: F_UNAVOIDABLE skips evasion and block (status
## damage, arena 04 R2.6.3), F_UNAIMED skips evasion only, F_TYPED skips the matchup step (the strike op's
## formula has it already).
static func apply(state: BattleState, row: int, damage: int, dtype: int, cover_pct: int, flags: int = 0) -> Dictionary:
	var r := state.rules
	var u := state.units
	var prof := u.defense[row]
	var nt := r.damage_types.size()
	var out := {"evaded": 0, "blocked": 0, "resisted": 0, "flat": 0, "percent": 0,
		"floored": 0, "through": 0, "to_temp": 0, "to_hp": 0, "absorbed": 0, "killed": false, "terms": []}
	var terms: Array = out["terms"]
	terms.append(["incoming", damage])
	var avoidable := flags & Health.F_UNAVOIDABLE == 0

	var evasion := mini(Fixed.to_int_round(Stats.unit(state, row, &"defense.evasion_pct", Fixed.from_int(r.df_evasion[prof]))) + cover_pct, 95) if avoidable and flags & Health.F_UNAIMED == 0 else 0
	var d := damage
	if evasion > 0:
		var e := Fixed.round_div(d * evasion, 100)
		d -= e
		out["evaded"] = e
		terms.append(["evasion", -e])

	var block_chance := r.df_block_chance[prof] if avoidable else 0
	if block_chance > 0:
		var acc: PackedInt64Array = u.take_column(&"acc_block")
		acc[row] += block_chance
		var blocked := acc[row] >= 100
		if blocked:
			acc[row] -= 100
		u.put_column(&"acc_block", acc)
		if blocked:
			var b := Fixed.round_div(d * r.df_block_amount[prof], 100)
			d -= b
			out["blocked"] = b
			terms.append(["block", -b])

	d = _mitigate(state, row, d, dtype, out, terms, flags & Health.F_TYPED != 0)
	out["through"] = d

	var tmp: PackedInt64Array = u.take_column(&"temp_hp")
	var soak := mini(tmp[row], d)
	tmp[row] -= soak
	u.put_column(&"temp_hp", tmp)
	d -= soak
	if soak > 0:
		out["to_temp"] = soak
		terms.append(["temporary_hp", -soak])

	var hp: PackedInt64Array = u.take_column(&"hp")
	var to_hp := mini(hp[row], d)
	hp[row] -= to_hp
	out["to_hp"] = to_hp
	terms.append(["hit_points", to_hp])
	if hp[row] <= 0:
		out["killed"] = true
	elif to_hp > 0:
		var heal := r.df_absorb_flat[prof * nt + dtype] + Fixed.round_div(to_hp * r.df_absorb_pct[prof * nt + dtype], 100)
		heal = mini(heal, u.hp_max[row] - hp[row])
		if heal > 0:
			hp[row] += heal
			out["absorbed"] = heal
			terms.append(["absorption", heal])
	u.put_column(&"hp", hp)
	return out


## Expected effective damage of one hit, through every defence except the two a
## shooter does not know (evasion with cover, and block; GDD 02 §2.6): the `through` that apply would
## report with both at zero. Pure: reads state, writes nothing. Fire
## distribution sums these per victim (GDD 02 §2.6 Remaining HP), so a
## shooter stops on a unit only once its expected damage covers it.
## Temporary HP and absorption are not counted (they are not part of "through").
## A unit with no modifier on the two stats _mitigate reads gets the value for
## its defence profile, damage type and damage from BattleRules.preview_memo
## (a pure function of the rules), so fire distribution does not re-run the
## pipeline for every candidate on every shot (sw-pd2l.4).
static func preview(state: BattleState, row: int, damage: int, dtype: int) -> int:
	var r := state.rules
	if not _modded(state, row, r.resist_stats[dtype]) and not _modded(state, row, r.element_stats[dtype]):
		var key := (damage << 24) | (dtype << 16) | state.units.defense[row]
		# A creature's types change the matchup step (sw-l1su.17): the base
		# matchup (0..400, 401 codes) joins the key above the damage's bits.
		var mt: Variant = r.ut_matchup.get(state.units.tmpl[row])
		if mt != null:
			if _def_stage(state, row) != 0:
				return _mitigate(state, row, damage, dtype, {}, [])  # staged: no memo
			key |= (int((mt as PackedInt64Array)[dtype]) + 1) << 52
		var e: Variant = r.preview_memo.get(key)
		if e == null:
			e = _mitigate(state, row, damage, dtype, {}, [])
			r.preview_memo[key] = e
		return e
	return _mitigate(state, row, damage, dtype, {}, [])


## True when a modifier (the unit's squad's or its own) touches the unit's
## resistance to this type or its flat defence.
static func _modded(state: BattleState, row: int, resist: StringName) -> bool:
	if state.squad_mods.is_empty() and state.unit_mods.is_empty():
		return false
	var u := state.units
	var sm: Variant = state.squad_mods.get(u.squad[row])
	if sm != null and ((sm as Dictionary).has(resist) or (sm as Dictionary).has(&"defense.flat")):
		return true
	var um: Variant = state.unit_mods.get(u.id_at(row))
	return um != null and ((um as Dictionary).has(resist) or (um as Dictionary).has(&"defense.flat"))


static func _def_stage(state: BattleState, row: int) -> int:
	var srow := state.squads.row_of(state.units.squad[row])
	return state.squads.stg_def[srow] if srow >= 0 else 0


## The element matchup percent of a hit of `dtype` on unit row `row` (100
## neutral, 0 immune; sw-l1su.17): a creature's chart product over its types
## through the stat defense.element_pct.<type> (wet ground, statuses), never
## below 0. 100 for a unit that is not a creature.
static func matchup(state: BattleState, row: int, dtype: int) -> int:
	var r := state.rules
	var mt: Variant = r.ut_matchup.get(state.units.tmpl[row])
	if mt == null or dtype < 0:
		return 100
	var base := int((mt as PackedInt64Array)[dtype])
	return maxi(Fixed.to_int_round(Stats.unit(state, row, r.element_stats[dtype], Fixed.from_int(base))), 0)


## Resistance, flat, percentage and floor (R7Q1 steps 3-6), in that order.
## Returns the damage left, never below 0. Writes each step into `out` and
## appends its [step, value] term to `terms` (preview discards both).
static func _mitigate(state: BattleState, row: int, damage: int, dtype: int, out: Dictionary, terms: Array, typed: bool = false) -> int:
	var r := state.rules
	var prof := state.units.defense[row]
	var nt := r.damage_types.size()
	var d := damage

	# The element matchup (sw-l1su.17, arena 04 §2.5 step 6), creatures only,
	# before resistance so a strong hit is strong before a flat cut.
	if not typed and r.ut_matchup.has(state.units.tmpl[row]):
		var pct := matchup(state, row, dtype)
		if pct != 100:
			var mv := Fixed.round_div(d * pct, 100)
			out["matchup"] = pct
			terms.append(["matchup", mv - d])
			d = mv
		# The defence stage (sw-l1su.18): the hit over the stage's percent.
		var def_pct := ArenaStages.pct(_def_stage(state, row))
		if def_pct != 100:
			var sv := Fixed.round_div(d * 100, def_pct)
			terms.append(["defence_stage", sv - d])
			d = sv

	var res := Fixed.to_int_round(Stats.unit(state, row, r.resist_stats[dtype], Fixed.from_int(r.df_resist[prof * nt + dtype])))
	if res != 0:
		var rv := Fixed.round_div(d * res, 100)
		d -= rv
		out["resisted"] = rv
		terms.append(["resistance", -rv])

	var flat := mini(Stats.unit(state, row, &"defense.flat", r.df_flat[prof]), d)
	if flat > 0:
		d -= flat
		out["flat"] = flat
		terms.append(["flat", -flat])

	var pct := r.df_percent[prof]
	if pct > 0:
		var pv := Fixed.round_div(d * pct, 100)
		d -= pv
		out["percent"] = pv
		terms.append(["percentage", -pv])

	var floor_v := r.df_floor[prof * nt + dtype]
	if d < floor_v:
		out["floored"] = floor_v - d
		terms.append(["floor", floor_v - d])
		d = floor_v
	return maxi(d, 0)
