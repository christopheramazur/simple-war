class_name BattleUnitProfiles
extends RefCounted
## Compiles the unit side of the battle rules into BattleRules (GDD 03 §3.2):
## movement profiles, defense profiles, weapons and their fire modes, unit
## templates, and the route classes squads share (BattleRoute). Each compile
## appends to the rules' flat arrays in template order and returns the index
## of each template id, which the squad compile reads. Writes only the rules
## it is given; BattleRules stays the facade.


static func compile_movement(r: BattleRules, t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = r.mv_walk_s.size()
		r.mv_walk_s.append(DataSchema.to_fixed(v["walk"]))
		r.mv_run_s.append(DataSchema.to_fixed(v["run"]))
		r.mv_accel.append(Fixed.round_div(DataSchema.to_fixed(v.get("accel", 1000)), r.tps * r.tps))
		r.mv_turn.append(maxi(1, Fixed.round_div(int(v.get("turn_deg_per_s", 360)) * Fixed.ANGLE_FULL, 360 * r.tps)))
		var cruise := DataSchema.to_fixed(v.get("cruise_m", 0))
		r.mv_cruise.append(cruise)
		r.mv_can_fly.append(1 if v.get("can_fly", false) else 0)
		r.mv_uphill.append(0 if cruise > 0 else int(v.get("uphill_speed_pct_per_level", r.el_uphill_pct)))
		r.mv_falls.append(1 if v.get("falls", true) and cruise == 0 else 0)
		r.mv_band.append(DataSchema.SIZE_CLASSES.find(str(v.get("weight_band", ""))))
		var costs: Dictionary = v.get("terrain_cost_pct", {})
		for fi in r.feature_ids.size():
			var fid := r.feature_ids[fi]
			r.mv_cost.append(int(costs[fid]) if costs.has(fid) else _crossing(r.f_cost_default(fi), t.values_of(fid), v.get("crosses", []), cruise))
	return index


## What a feature costs a profile that does not name it: `plain`, or less for
## one that flies over it, steps over it, climbs it or gets through it.
static func _crossing(plain: int, feature: Dictionary, crosses: Array, cruise: int) -> int:
	var tall := DataSchema.to_fixed(feature.get("height_m", 0))
	if cruise > 0:
		return 100 if tall <= cruise else plain
	var best := plain
	for c: Dictionary in crosses:
		var over: bool = c.has("height_m") and feature.has("height_m") and tall <= DataSchema.to_fixed(c["height_m"])
		var through: bool = c.has("opening_m") and feature.has("opening_m") and DataSchema.to_fixed(feature["opening_m"]) >= DataSchema.to_fixed(c["opening_m"])
		if (over or through) and (best <= 0 or int(c["cost_pct"]) < best):
			best = int(c["cost_pct"])
	return best


static func compile_defense(r: BattleRules, t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = r.df_evasion.size()
		r.df_evasion.append(int(v.get("evasion_pct", 0)))
		r.df_block_chance.append(int(v.get("block_chance_pct", 0)))
		r.df_block_amount.append(int(v.get("block_amount_pct", 0)))
		r.df_flat.append(DataSchema.to_fixed(v.get("flat", 0)))
		r.df_percent.append(int(v.get("percent", 0)))
		var res: Dictionary = v.get("resist_pct", {})
		var flo: Dictionary = v.get("floor", {})
		var ab: Dictionary = v.get("absorb", {})
		for dt in r.damage_types:
			r.df_resist.append(int(res.get(dt, 0)))
			r.df_floor.append(DataSchema.to_fixed(flo.get(dt, 0)))
			var a: Dictionary = ab.get(dt, {})
			r.df_absorb_flat.append(DataSchema.to_fixed(a.get("flat", 0)))
			r.df_absorb_pct.append(int(a.get("pct", 0)))
	return index


static func compile_weapons(r: BattleRules, t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		index[tid] = r.wp_range.size()
		r.wp_range.append(DataSchema.to_fixed(v["range"]))
		r.wp_overfly.append(DataSchema.to_fixed(v.get("overfly_m", 0)))
		r.wp_round.append(DataSchema.to_fixed(v["round_m"]) if v.has("round_m") else r.round_size)
		r.wp_min_range.append(DataSchema.to_fixed(v.get("min_range", 0)))
		r.wp_type.append(r.damage_types.find(v["damage_type"]))
		var mz: Dictionary = v.get("muzzle", {})
		r.wp_muzzle_fwd.append(DataSchema.to_fixed(mz.get("forward_m", 0)))
		r.wp_muzzle_side.append(DataSchema.to_fixed(mz.get("side_m", 0)))
		r.wp_arc.append(angle(int(v.get("arc_deg", 360))))
		r.has_arcs = r.has_arcs or r.wp_arc[-1] < Fixed.ANGLE_FULL
		r.wp_magazine.append(int(v.get("magazine", 0)))
		r.wp_reload.append(Timing.ticks(v.get("reload_s", 0), r.tps, "%s reload_s" % tid, r.errors))
		if r.aim != null:
			r.aim.add_weapon(r, v)
		if r.offsets != null:
			r.offsets.add_weapon(r, "weapon %s" % tid, v)
		if r.lanes != null:
			r.lanes.add_weapon(v)
		var modes: Dictionary = v["modes"]
		var names: Array = modes.keys()
		names.sort()
		r.wp_mode_start.append(r.md_shots.size())
		r.wp_mode_count.append(names.size())
		for n: String in names:
			var m: Dictionary = modes[n]
			r.md_name.append(n)
			r.md_shots.append(int(m["shots"]))
			r.md_cooldown.append(Timing.at_least_one(m["cooldown_s"], r.tps, "%s modes.%s.cooldown_s" % [tid, n], r.errors))
			r.md_accuracy.append(DataSchema.to_fixed(m["accuracy"]))
			r.md_damage.append(DataSchema.to_fixed(m["damage"]))
			r.md_moving.append(1 if m.get("moving", false) else 0)
			r.md_aoe.append(DataSchema.to_fixed(m.get("aoe_radius", 0)))
			r.md_indirect.append(1 if m.get("indirect", false) else 0)
			r.md_crit_every.append(int(m.get("crit_every", 0)))
			r.md_crit_bonus.append(int(m.get("crit_bonus_pct", 0)))
			r.md_speed.append(DataSchema.to_fixed(m.get("speed_mps", 0)))
			r.md_lobbed.append(1 if str(m.get("arc", "lobbed" if m.get("indirect", false) else "direct")) == "lobbed" else 0)
			r.md_spread.append(spread_per_m(r, m, DataSchema.to_fixed(v["range"])))
			var heavy := Fixed.to_int_round(DataSchema.to_fixed(m["damage"])) * Fixed.to_int_round(DataSchema.to_fixed(m.get("speed_mps", 0))) / 10
			r.md_weight.append(int(m["weight"]) if m.has("weight") else maxi(heavy, 1))
			r.md_meets.append(1 if m.get("meets", true) else 0)
			if r.aim != null:
				r.aim.add_mode(r, "%s modes.%s" % [tid, n], m)
	return index


## The spread of a projectile mode (sw-l1su.65, arena 07 §7.2): sigma of the
## landing point per metre of range, fixed. `spread_mrad` when given; else
## from accuracy, calibrated so a standing body of the ruleset's reference
## size at the weapon's full range is hit with that chance: for a circular
## normal spread P(r < R) = 1 - exp(-R^2 / 2 sigma^2), so sigma = R /
## sqrt(-2 ln(1 - accuracy)). Floats at compile time only, rounded to fixed.
static func spread_per_m(r: BattleRules, m: Dictionary, range_fx: int) -> int:
	if m.has("spread_mrad"):
		return DataSchema.to_fixed(m["spread_mrad"]) / 1000
	var acc := float(str(m["accuracy"]))
	if acc >= 0.999 or range_fx <= 0:
		return 0
	acc = maxf(acc, 0.01)
	var rad := float(r.fire_reference_body) / Fixed.ONE * 0.5
	var sigma := rad / sqrt(-2.0 * log(1.0 - acc))
	return roundi(sigma / (float(range_fx) / Fixed.ONE) * Fixed.ONE)


static func compile_units(r: BattleRules, t: TemplateTable, ids: PackedStringArray, mv: Dictionary, df: Dictionary, wp: Dictionary) -> Dictionary:
	var index := {}
	for tid in ids:
		index[tid] = compile_unit(r, tid, t.values_of(tid), mv, df, wp)
	return index


## Appends one unit template's rows from its values `v` (a unit template's, or
## one built from a creature: ArenaCreatures); returns its unit index.
static func compile_unit(r: BattleRules, tid: String, v: Dictionary, mv: Dictionary, df: Dictionary, wp: Dictionary) -> int:
	var ui := r.unit_ids.size()
	r.unit_ids.append(tid)
	r.ut_names.append(str(v.get("name", tid)))
	r.ut_hp.append(DataSchema.to_fixed(v["hp"]))
	r.ut_defense.append(df[v["defense"]])
	r.ut_movement.append(mv[v["movement"]])
	r.ut_movement_id.append(str(v["movement"]))
	r.ut_weapon.append(wp[v["weapon"]] if v.has("weapon") else -1)
	r.ut_proficiency.append(int(v.get("proficiency_pct", 100)))
	if r.aim != null:
		r.aim.add_unit(v)
	if r.offsets != null:
		r.offsets.add_unit(r, "unit %s" % tid, v)
	var mt: Dictionary = v.get("mount", {})
	r.ut_mount_fwd.append(DataSchema.to_fixed(mt.get("forward_m", 0)))
	r.ut_mount_side.append(DataSchema.to_fixed(mt.get("side_m", 0)))
	r.ut_mount_face.append(angle(int(mt.get("facing_deg", 0))))
	r.ut_mount_arc.append(angle(int(mt.get("arc_deg", 360))))
	r.has_arcs = r.has_arcs or r.ut_mount_arc[-1] < Fixed.ANGLE_FULL
	r.ut_leader.append(1 if (v.get("tags", []) as Array).has("leader") else 0)
	r.ut_demolish.append(int(v.get("demolish_per_s", 0)))
	var size := str(v.get("size_class", "medium"))
	var sep_r: int = r.separation.get(size, 0)
	r.ut_sep.append(sep_r)
	r.ut_body.append(r.body.get(size, 0))
	var foot := PackedInt64Array([Footprint.CIRCLE, 0])
	var struck := PackedInt64Array([Footprint.CIRCLE, r.body.get(size, 0)])
	if r.motion != null:
		foot = Footprint.compile(r, tid, v, "footprint", r.motion.foot_shape, r.motion.foot.get(size, 0))
		struck = Footprint.compile(r, tid, v, "hit_shape", foot[0], foot[1])
	var plan: BodyPlan = BodyPlan.compile(r, tid, v, foot[1]) if r.motion != null else null
	r.ut_plan.append(plan)
	r.has_plans = r.has_plans or plan != null
	r.alt_on = r.alt_on or r.mv_cruise[r.ut_movement[-1]] > 0
	r.ut_foot_shape.append(foot[0])
	r.ut_foot.append(foot[1])
	r.ut_hit_shape.append(struck[0])
	r.ut_hit.append(struck[1])
	r.ut_size.append(maxi(DataSchema.SIZE_CLASSES.find(size), 0))
	var band := r.mv_band[r.ut_movement[-1]]
	r.ut_band.append(maxi(DataSchema.SIZE_CLASSES.find(str(v["weight_band"])) if v.has("weight_band") else (band if band >= 0 else DataSchema.SIZE_CLASSES.find(size)), 0))
	r.sep_cell = maxi(r.sep_cell, sep_r * Separation.CROWD_PCT / 100)
	r.ut_bundles.append(BattleRules.bundle_list(r, v))
	return ui


## Whole degrees as a binary angle.
static func angle(deg: int) -> int:
	return Fixed.round_div(deg * Fixed.ANGLE_FULL, 360)


## Route classes (BattleRoute): cost per feature for a squad as a whole (what
## its slowest member pays; 0 if any member can't enter). Squad templates
## share a class when their costs match. Run after the squads are compiled.
static func compile_route_classes(r: BattleRules) -> void:
	var known := {}
	var features := r.feature_count()
	for members in r.sq_members:
		var costs := PackedInt32Array()
		costs.resize(features)
		costs.fill(100)
		for f in features:
			var worst := -1
			for ui in members:
				var c := r.mv_cost[r.ut_movement[ui] * features + f]
				if c <= 0:
					worst = 0
					break
				worst = maxi(worst, c)
			if worst >= 0:
				costs[f] = worst
		if not known.has(costs):
			known[costs] = r.rt_cost.size()
			r.rt_cost.append(costs)
		r.sq_route_class.append(known[costs])
