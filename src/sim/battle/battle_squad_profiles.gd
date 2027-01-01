class_name BattleSquadProfiles
extends RefCounted
## Compiles the squad side of the battle rules into BattleRules (GDD 02 §2.1,
## 02 §2.8, 02 §2.15, 03 §3.2): abilities, squad templates (members, formation,
## pools, fire discipline, innate bundles and abilities) and their battle-order
## behaviours. Writes only the rules it is given; BattleRules stays the facade.


## Abilities (E2Q10, E3Q6, E3Q7): activation costs, upkeep, timing and targeting.
## Returns the ability index per id.
static func compile_abilities(r: BattleRules, t: TemplateTable, ids: PackedStringArray) -> Dictionary:
	var index := {}
	for tid in ids:
		var v := t.values_of(tid)
		var act: Dictionary = v.get("activation", {})
		index[tid] = r.ab_ids.size()
		r.ab_ids.append(tid)
		r.ab_names.append(str(v.get("name", tid)))
		var b := r.fx.index_of(str(v.get("bundle", "")))
		if b < 0:
			r.errors.append("%s: unknown bundle '%s'" % [tid, v.get("bundle", "")])
		r.ab_bundle.append(b)
		var reaction: bool = act.get("timing", "order") == "reaction"
		var toggle: bool = act.get("toggle", false)
		var costs_in: Dictionary = act.get("costs", {})
		if reaction and costs_in.is_empty():
			costs_in = {"instinct": r.sink("instinct_reaction")}
		var upkeep_in: Dictionary = act.get("upkeep_per_s", {})
		var costs := PackedInt64Array()
		var upkeep := PackedInt64Array()
		var sinks_any := false
		for p in r.pool_ids:
			costs.append(DataSchema.to_fixed(costs_in.get(p, 0)))
			var u := DataSchema.to_fixed(upkeep_in.get(p, 0))
			upkeep.append(u)
			sinks_any = sinks_any or u > 0
		r.ab_costs.append(costs)
		r.ab_upkeep.append(upkeep)
		r.ab_auto_off_band.append(BattleRules.BANDS.find(act.get("auto_off_band", "broken")))
		r.ab_toggle.append(1 if toggle else 0)
		r.ab_reaction.append(1 if reaction else 0)
		r.ab_default_on.append(1 if toggle and not sinks_any else 0)
		# Cooldown and wind-up stay in seconds (they are stats); checked here
		# so that their base is a whole number of ticks.
		r.ab_cooldown_s.append(DataSchema.to_fixed(act.get("cooldown_s", 0)))
		Timing.of_fixed(r.ab_cooldown_s[-1], r.tps, "%s cooldown_s" % tid, r.errors)
		r.ab_charges.append(int(act.get("charges", -1)))
		var ready := DataSchema.to_fixed(act.get("ready_s", 0))
		r.ab_ready_s.append(ready)
		Timing.of_fixed(ready, r.tps, "%s ready_s" % tid, r.errors)
		r.ab_ready_prowess.append(DataSchema.to_fixed(act.get("readying_prowess_per_s", r.sink("prowess_readying_per_s"))))
		var ready_pool := r.pool_index(str(act.get("readying_pool", "prowess")))
		if ready_pool < 0:
			r.errors.append("%s: readying_pool '%s' is not a pool" % [tid, act.get("readying_pool")])
			ready_pool = BattleSquads.PROWESS
		r.ab_ready_pool.append(ready_pool)
		for pid: String in costs_in.keys() + upkeep_in.keys():
			var pi := r.pool_index(pid)
			if pi < 0:
				r.errors.append("%s: unknown pool '%s'" % [tid, pid])
		var lose := PackedStringArray(act.get("lose_on", []))
		r.ab_lose_on.append(lose)
		r.ab_lost_on_hits = r.ab_lost_on_hits or lose.has("damaged") or lose.has("casualty") or lose.has("recalled")
		r.ab_range.append(DataSchema.to_fixed(act["range"]) if act.has("range") else -1)
		var targeting := BattleRules.TARGETING.find(act.get("targeting", "none"))
		r.ab_targeting.append(targeting)
		r.ab_radius.append(DataSchema.to_fixed(act.get("radius", 0)))
		r.ab_affects.append(String(act.get("affects", "all")))
		var shape := BattleRules.BURST_SHAPES.find(str(act.get("shape", "circle")))
		r.ab_shape.append(maxi(shape, 0))
		r.ab_length.append(DataSchema.to_fixed(act.get("length", 0)))
		r.ab_width.append(DataSchema.to_fixed(act.get("width", 1)))
		r.ab_cos2.append(int(act.get("arc_cos2", 500)))
		r.ab_inner.append(DataSchema.to_fixed(act.get("inner", 0)))
		r.ab_requires_tag.append(str(act.get("requires_tag", "")))
		r.ab_consumes_tag.append(1 if act.get("consumes_tag", false) else 0)
		r.ab_reveals.append(1 if act.get("reveals", false) else 0)
		if act.get("consumes_tag", false) and str(act.get("requires_tag", "")) == "":
			r.errors.append("%s: consumes_tag needs a requires_tag" % tid)
		if shape == 1 and DataSchema.to_fixed(act.get("length", 0)) <= 0:
			r.errors.append("%s: a line burst needs a length" % tid)
		var dl: Dictionary = v.get("delivery", {})
		r.ab_speed.append(DataSchema.to_fixed(dl.get("speed_mps", 0)))
		r.ab_lobbed.append(1 if str(dl.get("arc", "direct")) == "lobbed" else 0)
		r.ab_spread.append(DataSchema.to_fixed(dl.get("spread_mrad", 0)) / 1000)
		r.ab_weight.append(int(dl.get("weight", 50)))
		r.ab_meets.append(1 if dl.get("meets", true) else 0)
		if r.ab_speed[-1] > 0 and (toggle or reaction or not BattleRules.TARGETING[targeting] in ["squad", "point"]):
			r.errors.append("%s: a delivered ability targets a squad or a point and is not a toggle or reaction" % tid)
		# A point ability that places terrain (sw-l1su.25) acts at its aim and
		# may have no burst radius.
		var places := false
		if r.ab_bundle[-1] >= 0:
			for e: Dictionary in r.fx.bundles[r.ab_bundle[-1]]["effects"]:
				places = places or e["op"] == "place_terrain"
		if BattleRules.TARGETING[targeting] == "point" and (toggle or reaction or (DataSchema.to_fixed(act.get("radius", 0)) <= 0 and not places and shape != 1)):
			r.errors.append("%s: a point ability is not a toggle or reaction and needs a radius (or places terrain)" % tid)
		if reaction and (toggle or ready > 0):
			r.errors.append("%s: a reaction acts at once (no toggle, no ready_s)" % tid)
		if BattleRules.TARGETING[targeting] == "squad" and toggle:
			r.errors.append("%s: a toggle acts on its own squad" % tid)
	return index


## Squad templates. `ut` and `ab` are the unit and ability indices.
static func compile_squads(r: BattleRules, t: TemplateTable, ids: PackedStringArray, ut: Dictionary, ab: Dictionary) -> void:
	for tid in ids:
		compile_squad(r, t, tid, t.values_of(tid), ut, ab)


## Appends one squad template's rows from its values `v` (a squad template's,
## or one built from a creature: ArenaCreatures).
static func compile_squad(r: BattleRules, t: TemplateTable, tid: String, v: Dictionary, ut: Dictionary, ab: Dictionary) -> void:
	r.squad_ids.append(tid)
	r.sq_names.append(str(v.get("name", tid)))
	r.sq_value.append(int(v["value"]))
	r.sq_cr.append(int(v.get("capture_rate", 0)))
	r.sq_sight.append(DataSchema.to_fixed(v["sight"]))
	var form: Dictionary = v.get("formation", {})
	r.sq_shape.append(maxi(BattleRules.SHAPES.find(form.get("shape", "line")), 0))
	r.sq_spacing.append(DataSchema.to_fixed(form.get("spacing", 2)))
	r.sq_archetype.append(maxi(BattleRules.ARCHETYPES.find(v.get("legend_archetype", "")), 0))
	# Members: leaders first, then template order (R6Q5).
	var leaders := PackedInt64Array()
	var others := PackedInt64Array()
	var leader_looks := PackedInt64Array()
	var looks := PackedInt64Array()
	for m: Dictionary in v["members"]:
		var ui: int = ut[m["unit"]]
		var look := BattleUnitProfiles.angle(int(m.get("facing_deg", 0)))
		for _i in int(m["count"]):
			if r.ut_leader[ui] == 1:
				leaders.append(ui)
				leader_looks.append(look)
			else:
				others.append(ui)
				looks.append(look)
	leaders.append_array(others)
	r.sq_members.append(leaders)
	leader_looks.append_array(looks)
	r.sq_looks.append(leader_looks)
	# The ground it needs to get through, and the ground each of it takes up.
	var foot := 0
	var span := 0
	var cruise := 1
	for ui in leaders:
		var plan := r.ut_plan[ui]
		foot = maxi(foot, plan.narrow if plan != null else r.ut_foot[ui])
		span = maxi(span, plan.span if plan != null else r.ut_foot[ui])
		cruise = mini(cruise, int(r.mv_cruise[r.ut_movement[ui]] > 0))
	r.sq_foot.append(foot)
	r.sq_cruise.append(cruise if not leaders.is_empty() else 0)
	var band := 0
	for ui in leaders:
		band = maxi(band, r.ut_band[ui])
	r.sq_band.append(band)
	if r.motion != null:
		# Room to pass and to shoot between two footprints (GDD 02 §2.16).
		r.sq_spacing[-1] = maxi(r.sq_spacing[-1], span + r.motion.clear_ground)
	var half := Formation.half_width(r.sq_shape[-1], leaders.size(), r.sq_spacing[-1])
	var default_coherency := half + Fixed.from_int(4)
	r.sq_coherency.append(DataSchema.to_fixed(form["coherency"]) if form.has("coherency") else default_coherency)
	if r.motion != null:
		# The radius holds the farthest place of the formation, a deep one's
		# rear too, with room to stretch; one that data sets still
		# has to hold everybody.
		var far := Formation.reach(r.sq_shape[-1], leaders.size(), r.sq_spacing[-1])
		r.sq_coherency[-1] = maxi(r.sq_coherency[-1], far + r.motion.lag_keep) if form.has("coherency") else far + r.motion.coherency_room
	r.sq_footprint.append(maxi(2 * half, r.sq_spacing[-1]))
	compile_behaviours(r, t, tid, v.get("behaviours", {}), r.sq_coherency[-1])
	r.sq_bundles.append(BattleRules.bundle_list(r, v))
	r.sq_keywords.append(PackedStringArray(v.get("keywords", [])))
	var abl := PackedInt64Array()
	for a: String in v.get("abilities", []):
		abl.append(ab[a])
	r.sq_abilities.append(abl)
	r.sq_concealment.append(DataSchema.to_fixed(v.get("concealment_pct", 0)))
	r.sq_detection.append(DataSchema.to_fixed(v.get("detection_radius", 0)))
	r.sq_deploy_forward.append(DataSchema.to_fixed(v.get("deploy_forward_m", 0)))
	var sfire: Dictionary = v.get("fire", {})
	r.sq_fire_discipline.append(Fixed.from_int(int(sfire.get("discipline_pct", r.fire_discipline_pct))))
	r.sq_fire_coordination.append(Fixed.from_int(int(sfire.get("coordination_pct", r.fire_coordination_pct))))
	r.sq_fire_datalink.append(1 if sfire.get("datalink", false) else 0)
	var pools: Dictionary = v.get("pools", {})
	for s in BattleRules.SYSTEMS:
		var d: Dictionary = r._pool_defaults.get(s, {})
		var o: Dictionary = pools.get(s, {})
		var cap := int(o.get("capacity", d.get("capacity", 100)))
		r.sq_pool_cap.append(Fixed.from_int(cap))
		r.sq_pool_start.append(Fixed.round_div(Fixed.from_int(cap) * int(o.get("start_pct", d.get("start_pct", 52))), 100))
		r.sq_pool_neutral.append(Fixed.round_div(Fixed.from_int(cap) * int(o.get("neutral_pct", d.get("neutral_pct", 52))), 100))
		var drift_pct := DataSchema.to_fixed(o.get("drift_pct_per_s", d.get("drift_pct_per_s", 1)))
		r.sq_pool_drift.append(Fixed.round_div(drift_pct * cap, 100 * r.tps))


## Appends one bh_* entry per battle order for the squad template `tid`
## (sw-txnj.9): the default, overridden by the components of the behaviour
## its `behaviours` map names for that order.
static func compile_behaviours(r: BattleRules, t: TemplateTable, tid: String, by_order: Dictionary, coherency: int) -> void:
	for o in BattleRules.BH_ORDERS:
		var order_name: String = DataSchema.BATTLE_ORDERS[o]
		var bid := str(by_order.get(order_name, ""))
		var comps := {}
		if not bid.is_empty():
			if not t.has(bid) or t.kind_of(bid) != "behaviour":
				r.errors.append("%s: behaviours/%s names unknown behaviour '%s'" % [tid, order_name, bid])
				bid = ""
			else:
				for entry: Dictionary in t.values_of(bid).get("components", []):
					comps[str(entry.get("c", ""))] = entry
		r.bh_ids.append(bid)
		var fp: Dictionary = comps.get("firing_position", {})
		if fp.has("coherency_m"):
			r.bh_coherency.append(DataSchema.to_fixed(fp["coherency_m"]))
		else:
			r.bh_coherency.append(maxi(coherency + DataSchema.to_fixed(fp.get("extra_m"), 0), 0))
		r.bh_stand_off.append(DataSchema.to_fixed(fp.get("stand_off_m"), BattleRules.BH_STAND_OFF))
		r.bh_cadence.append(Timing.at_least_one(fp["cadence_s"], Timing.BEATS_PER_S, "%s firing_position.cadence_s" % bid, r.errors) if fp.has("cadence_s") else BattleRules.BH_CADENCE)
		r.bh_hysteresis.append(Timing.ticks(fp.get("hysteresis_s", BattleRules.BH_HYSTERESIS_S), r.tps, "%s firing_position.hysteresis_s" % bid, r.errors))
		var kd: Dictionary = comps.get("keep_distance", {})
		r.bh_keep_min.append(DataSchema.to_fixed(kd.get("min_m"), -1))
		r.bh_keep_max.append(DataSchema.to_fixed(kd.get("max_m"), -1))
		var default_leash := r.chase_leash if o == BattleSquads.Order.ATTACK_MOVE else -1
		r.bh_leash.append(DataSchema.to_fixed(comps["leash"].get("chase_m"), default_leash) if comps.has("leash") else default_leash)
		r.bh_fire_on_move.append(1 if comps.get("fire_on_move", {}).get("allow", true) else 0)
		var sw: Dictionary = comps.get("stand_while", {})
		r.bh_stand_firing.append(1 if sw.get("firing", true) else 0)
		r.bh_stand_reloading.append(1 if sw.get("reloading", false) else 0)
		var sep_m: int = DataSchema.to_fixed(comps["separate"].get("radius_m"), -1) if comps.has("separate") else -1
		r.bh_separate.append(sep_m)
		if sep_m > 0:  # the broadphase cell must cover the widest crowd distance
			r.sep_cell = maxi(r.sep_cell, sep_m * Separation.CROWD_PCT / 100)
