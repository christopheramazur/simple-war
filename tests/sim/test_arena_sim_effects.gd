extends GutTest
## Battle effect rules from the Creature Arena write-ups, built as general
## battle rules (sw-l1su.17, .18, .16, .41, .21, .22, .23, .24, .27, .29):
## the element matchup step, stat stages, strike factors, momentum, statuses,
## locks, weather, feature bundles, element reactions and shields.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## A cindermole (ember) of player 1 at x 20 and a tidewisp (tide) of player 2
## at x 60, both at 120 hp, on open ground at y 50.
func _battle() -> Dictionary:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	assert_eq(r.errors, PackedStringArray(), "the arena scenario compiles")
	var s := BattleState.new(1, r, 1)
	var a := BattleSetup.spawn_squad(s, 1, r.squad_index("cindermole"), 20 * ONE, 50 * ONE, 0)
	var d := BattleSetup.spawn_squad(s, 2, r.squad_index("tidewisp"), 60 * ONE, 50 * ONE, 2)
	Centroids.update(s)
	for sid in [a, d]:
		var urow := s.units.row_of(_unit(s, sid))
		s.units.set_value(s.units.id_at(urow), &"hp_max", 120 * ONE)
		s.units.set_value(s.units.id_at(urow), &"hp_base", 120 * ONE)
		s.units.set_value(s.units.id_at(urow), &"hp", 120 * ONE)
	return {"s": s, "a": a, "d": d, "au": _unit(s, a), "du": _unit(s, d), "r": r}


func _unit(s: BattleState, squad: int) -> int:
	for row in s.units.count():
		if s.units.squad[row] == squad:
			return s.units.id_at(row)
	return -1


func _hp(s: BattleState, uid: int) -> int:
	return s.units.hp[s.units.row_of(uid)]


func _dt(s: BattleState, t: String) -> int:
	return s.rules.damage_types.find(t)


func _strike(power: int, element: String, s: BattleState) -> Dictionary:
	return {"op": "strike", "when": "apply", "power": power, "element": element, "accuracy_pm": 1000, "dtype": _dt(s, element)}


func _bundle(s: BattleState, id: String) -> int:
	return s.rules.fx.index_of(id)


# ---- sw-l1su.17: the matchup step --------------------------------------------

func test_dual_type_matchup_is_the_product() -> void:
	var t := _battle()
	var r: BattleRules = t["r"]
	var ember := r.damage_types.find("ember")
	# 04 R2.3.1: the product of the single matchups, over 100.
	for el in ["bloom", "stone", "frost", "volt"]:
		for el2 in ["gale", "tide", "shade"]:
			var one := ArenaCreatures.matchups(r, PackedStringArray([el]))
			var two := ArenaCreatures.matchups(r, PackedStringArray([el2]))
			var both := ArenaCreatures.matchups(r, PackedStringArray([el, el2]))
			for dt in r.damage_types.size():
				assert_eq(both[dt], one[dt] * two[dt] / 100, "%s/%s against %s" % [el, el2, r.damage_types[dt]])
	assert_eq(ArenaCreatures.matchups(r, PackedStringArray(["tide"]))[ember], 200, "ember on tide is 200 in this chart")
	assert_eq(ArenaCreatures.matchups(r, PackedStringArray(["tide"]))[r.damage_types.find("kinetic")], 100, "kinetic is neutral")


func test_element_damage_on_a_creature_takes_the_matchup() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	Health.queue(s, -1, t["a"], t["du"], t["d"], 10 * ONE, _dt(s, "ember"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	assert_eq(_hp(s, t["du"]), 100 * ONE, "ember on tide (200): 10 becomes 20")


func test_strike_queues_typed_and_keeps_its_worked_numbers() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var m := BattleSetup.spawn_squad(s, 1, s.rules.squad_index("mossbound"), 20 * ONE, 80 * ONE, 0)
	Centroids.update(s)
	assert_eq(ArenaStrike.strike(s, m, t["d"], t["du"], _strike(55, "ember", s)), 110)
	HealthSystem.new().run(s)
	var urow := s.units.row_of(t["du"])
	var evasion := Fixed.to_int_round(Stats.unit(s, urow, &"defense.evasion_pct", Fixed.from_int(s.rules.df_evasion[s.units.defense[urow]]))) \
		+ s.rules.f_cover_evasion[s.rules.feature_at(s.units.x[urow], s.units.y[urow])]
	assert_almost_eq(_hp(s, t["du"]), 120 * ONE - 110 * ONE * (100 - evasion) / 100, 2, "only evasion comes off: the pipeline does not apply the matchup a second time")


func test_core_units_take_no_matchup_step() -> void:
	var t := _battle()
	var r: BattleRules = t["r"]
	for ui in r.unit_ids.size():
		if r.unit_ids[ui] == "rifleman":
			assert_false(r.ut_matchup.has(ui))


# ---- sw-l1su.18: stat stages -------------------------------------------------

func test_stage_clamps_and_decays_unless_changed() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var row := s.squads.row_of(t["a"])
	assert_eq(ArenaStages.change(s, row, ArenaStages.Stat.ATTACK, 8), 6, "clamped at +6")
	ArenaStages.turn_end(s)
	assert_eq(ArenaStages.stage(s, row, ArenaStages.Stat.ATTACK), 6, "changed this turn: no decay")
	ArenaStages.turn_end(s)
	assert_eq(ArenaStages.stage(s, row, ArenaStages.Stat.ATTACK), 5, "then one step toward zero")


func test_attack_and_defence_stages_feed_the_strike() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var arow := s.squads.row_of(t["a"])
	ArenaStages.change(s, arow, ArenaStages.Stat.ATTACK, 2)
	assert_eq(ArenaStrike.strike(s, t["a"], t["d"], t["du"], _strike(55, "", s)), 110, "W-F5: attack +2 doubles 55")
	s.damage_queue = PackedInt64Array()
	ArenaStages.change(s, arow, ArenaStages.Stat.ATTACK, -2)
	ArenaStages.change(s, s.squads.row_of(t["d"]), ArenaStages.Stat.DEFENCE, 2)
	assert_eq(ArenaStrike.strike(s, t["a"], t["d"], t["du"], _strike(55, "", s)), 28, "W-F6: defence +2 halves it, 27.5 up")


func test_defence_stage_cuts_other_hits_on_a_creature() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	ArenaStages.change(s, s.squads.row_of(t["d"]), ArenaStages.Stat.DEFENCE, 2)
	Health.queue(s, -1, t["a"], t["du"], t["d"], 10 * ONE, _dt(s, "kinetic"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	assert_eq(_hp(s, t["du"]), 115 * ONE, "defence +2 (200 %): 10 becomes 5")


func test_stage_op_and_speed_stage_modifier() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var row := s.squads.row_of(t["a"])
	ArenaStages.change(s, row, ArenaStages.Stat.SPEED, 2)
	EffectSystem.new().run(s)
	var urow := s.units.row_of(t["au"])
	var base := s.rules.mv_walk_s[s.rules.ut_movement[s.units.tmpl[urow]]]
	assert_eq(Stats.unit(s, urow, &"movement.walk", base), base * 2, "speed +2 doubles the walk")


# ---- sw-l1su.16: pressure reaches the strike -----------------------------------

func test_weapon_damage_pressure_and_power_reach_the_strike() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	Effects.apply(s, _bundle(s, "status_burn"), t["d"])  # tidewisp burns: not an ember creature
	Effects.apply(s, _bundle(s, "weather_sun_fx"), t["a"])
	EffectSystem.new().run(s)
	var f := ArenaStrike.factors(s, t["a"], t["d"], t["du"], _strike(40, "ember", s))
	assert_eq(f["power"], 50, "sun: ember power +25 %")
	var g := ArenaStrike.factors(s, t["d"], t["a"], t["au"], _strike(40, "tide", s))
	assert_eq(g["attack"], 90, "a burning creature's attack is 10 % lower (its weapon damage more -10)")


# ---- sw-l1su.41: momentum ------------------------------------------------------

func test_momentum_gains_on_landed_hits_and_drains_when_idle() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var mo := s.rules.pool_index("arena_momentum")
	var row := s.squads.row_of(t["a"])
	for i in 3:
		Health.queue(s, t["au"], t["a"], t["du"], t["d"], 2 * ONE, _dt(s, "kinetic"), 0, Health.F_UNAVOIDABLE)
		HealthSystem.new().run(s)
	assert_eq(Pools.value(s, row, mo), 30 * ONE, "W-M1: three landed hits, +30")
	TurnResolution.resolve(s)
	assert_eq(Pools.value(s, row, mo), 30 * ONE, "it landed a hit this turn: no loss")
	TurnResolution.resolve(s)
	assert_eq(Pools.value(s, row, mo), 25 * ONE, "an idle turn: -5")


# ---- sw-l1su.21, .22: statuses ----------------------------------------------------

func test_major_statuses_exclude_each_other_and_immunity_holds() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	assert_eq(Effects.apply(s, _bundle(s, "status_burn"), t["a"]), -1, "an ember creature cannot burn")
	assert_gt(Effects.apply(s, _bundle(s, "status_burn"), t["d"]), -1)
	assert_gt(Effects.apply(s, _bundle(s, "status_poison"), t["d"]), -1)
	var held := []
	for row in s.effects.count():
		if s.effects.holder_squad[row] == t["d"]:
			held.append(s.rules.fx.bundles[s.effects.bundle[row]]["id"])
	assert_eq(held, ["status_poison"], "poison replaced burn")


func test_status_damage_skips_evasion() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var row := s.units.row_of(t["du"])
	var res := DamagePipeline.apply(s, row, 4 * ONE, _dt(s, "kinetic"), 95, Health.F_UNAVOIDABLE)
	assert_eq(res["evaded"], 0, "cover 95 % takes nothing off unavoidable damage")


func test_sleep_locks_fire_and_ends_the_tick_after_a_hit() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	Effects.apply(s, _bundle(s, "status_sleep"), t["d"])
	EffectSystem.new().run(s)
	assert_true(Effects.locked(s, t["d"], Effects.LOCK_FIRE), "asleep: cannot fire")
	assert_true(Effects.locked(s, t["d"], Effects.LOCK_ACT))
	Health.queue(s, t["au"], t["a"], t["du"], t["d"], ONE, _dt(s, "kinetic"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	assert_true(Effects.locked(s, t["d"], Effects.LOCK_FIRE), "still asleep in the tick it was hit")
	s.end_tick()
	EffectSystem.new().run(s)
	assert_false(Effects.locked(s, t["d"], Effects.LOCK_FIRE), "awake the next tick")


func test_freeze_ends_only_on_an_ember_hit() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	Effects.apply(s, _bundle(s, "status_freeze"), t["d"])
	EffectSystem.new().run(s)
	Health.queue(s, -1, t["a"], t["du"], t["d"], ONE, _dt(s, "kinetic"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	s.end_tick()
	EffectSystem.new().run(s)
	assert_true(Effects.locked(s, t["d"], Effects.LOCK_ACT), "a kinetic hit does not thaw it")
	Health.queue(s, -1, t["a"], t["du"], t["d"], 2 * ONE, _dt(s, "ember"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	s.end_tick()
	EffectSystem.new().run(s)
	assert_false(Effects.locked(s, t["d"], Effects.LOCK_ACT), "an ember hit thaws it the next tick")


# ---- sw-l1su.23: weather -----------------------------------------------------------

func test_set_weather_starts_at_the_turn_boundary_and_every_creature_holds_it() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	ArenaField.set_weather(s, "sun", 2)
	EffectSystem.new().run(s)
	assert_eq(ArenaField.weather(s), -1, "not inside a turn")
	TurnResolution.resolve(s)
	assert_eq(s.rules.weather_ids[ArenaField.weather(s)], "sun")
	EffectSystem.new().run(s)
	var holders := {}
	for row in s.effects.count():
		if s.effects.bundle[row] == _bundle(s, "weather_sun_fx"):
			holders[s.effects.holder_squad[row]] = true
	assert_eq(holders.size(), 2, "both creatures hold the sun")
	var h := s.state_hash()
	var c := s.clone()
	assert_eq(c.state_hash(), h, "the field record saves and restores")
	TurnResolution.resolve(s)
	TurnResolution.resolve(s)
	assert_eq(ArenaField.weather(s), -1, "two turns, then clear (no schedule)")
	EffectSystem.new().run(s)
	for row in s.effects.count():
		assert_ne(s.effects.bundle[row], _bundle(s, "weather_sun_fx"), "the sun's bundle ends with it")


# ---- sw-l1su.24, .29: feature bundles and element reactions -----------------------

func _paint(s: BattleState, x: int, y: int, feature: String) -> void:
	s.set_terrain(y * s.rules.width + x, s.terrain_epoch + 1, s.rules.feature_ids.find(feature), s.rules.terrain[y * s.rules.width + x])


func test_caltrops_hurt_on_stepping_in_and_while_standing() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	_paint(s, 60, 50, "caltrops")
	EffectSystem.new().run(s)
	HealthSystem.new().run(s)
	assert_eq(_hp(s, t["du"]), 117 * ONE, "3 on stepping in")
	for i in s.rules.tps:
		s.end_tick()
		EffectSystem.new().run(s)
		HealthSystem.new().run(s)
	assert_eq(_hp(s, t["du"]), 115 * ONE, "then 2 a second")


func test_ember_hit_kindles_grass_and_volt_conducts_through_water() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	_paint(s, 60, 50, "tall_grass")
	Health.queue(s, -1, t["a"], t["du"], t["d"], 4 * ONE, _dt(s, "ember"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	assert_eq(s.effective_feature(50 * s.rules.width + 60), s.rules.feature_ids.find("burning_grass"), "the grass burns")
	# Volt on a creature in shallows conducts half to another creature in shallows nearby.
	var b := BattleSetup.spawn_squad(s, 2, s.rules.squad_index("tidewisp"), 30 * ONE + ONE / 2, 20 * ONE + ONE / 2, 2)
	var c := BattleSetup.spawn_squad(s, 2, s.rules.squad_index("tidewisp"), 33 * ONE + ONE / 2, 20 * ONE + ONE / 2, 2)
	Centroids.update(s)
	_paint(s, 30, 20, "shallows")
	_paint(s, 33, 20, "shallows")
	var cu := _unit(s, c)
	var before := _hp(s, cu)
	Health.queue(s, -1, t["a"], _unit(s, b), b, 10 * ONE, _dt(s, "volt"), 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	assert_eq(_hp(s, cu), before, "not in the tick of the hit (04 R2.9.5)")
	assert_true(s.field.has(ArenaField.K_PENDING), "the derived hit is held in the saved field record")
	s.end_tick()
	EffectSystem.new().run(s)
	HealthSystem.new().run(s)
	assert_lt(_hp(s, cu), before, "the second creature in the water takes it the next tick")
	assert_false(s.field.has(ArenaField.K_PENDING), "and it is gone once queued")
	var after := _hp(s, cu)
	s.end_tick()
	EffectSystem.new().run(s)
	HealthSystem.new().run(s)
	assert_eq(_hp(s, cu), after, "once: the conducted hit does not conduct again")


# ---- sw-l1su.27: shields -------------------------------------------------------------

func test_shield_repeats_give_less() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var e := {"repeat_pct": 50, "repeat_turns": 3}
	var got := []
	for i in 4:
		got.append(ArenaShield.raise(s, t["d"], -1, 12 * ONE, e) / ONE)
		TurnResolution.resolve(s)
	assert_eq(got, [12, 6, 3, 0], "05 R4.3: 100 %, 50 %, 25 %, then nothing")
	assert_eq(s.units.temp_hp[s.units.row_of(t["du"])], 0, "the shield runs out at the end of its turn")
	for i in 4:
		TurnResolution.resolve(s)
	assert_eq(ArenaShield.raise(s, t["d"], -1, 12 * ONE, e) / ONE, 12, "after the window the run starts again")


# ---- sw-l1su.50: burst shapes -------------------------------------------------------

## The first point ability with a burst radius, reshaped in a copy of the rules.
func _point_ability(r: BattleRules) -> int:
	for ab in r.ab_ids.size():
		if BattleRules.TARGETING[r.ab_targeting[ab]] == "point" and r.ab_radius[ab] > 0:
			return ab
	return -1


func test_burst_shapes_line_cone_ring_and_circle_unchanged() -> void:
	var t := _battle()
	var s: BattleState = t["s"]
	var r: BattleRules = t["r"]
	var ab := _point_ability(r)
	assert_gt(ab, -1)
	var me := s.squads.row_of(t["a"])  # at (20, 50)
	var ux := s.squads.cx[me]
	var uy := s.squads.cy[me]
	var old_radius := r.ab_radius[ab]
	r.ab_radius[ab] = 6 * ONE
	# Circle (the default): around the aim.
	assert_true(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 34 * ONE, uy))
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 37 * ONE, uy))
	# Line: 10 m long, 2 m wide, from the user towards the aim.
	r.ab_shape[ab] = 1
	r.ab_length[ab] = 10 * ONE
	r.ab_width[ab] = 2 * ONE
	assert_true(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 8 * ONE, uy + ONE / 2), "inside the beam")
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 12 * ONE, uy), "past its length")
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 5 * ONE, uy + 2 * ONE), "beside it")
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux - 3 * ONE, uy), "behind the user")
	# Cone: 90 degrees, radius 6, from the user.
	r.ab_shape[ab] = 2
	r.ab_cos2[ab] = 500
	assert_true(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 4 * ONE, uy + 3 * ONE), "inside the arc")
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 2 * ONE, uy + 4 * ONE), "outside the arc")
	# Ring: beyond 3, within 6 of the aim.
	r.ab_shape[ab] = 3
	r.ab_inner[ab] = 3 * ONE
	assert_false(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 31 * ONE, uy), "in the hole")
	assert_true(Abilities._in_burst(s, ab, me, ux + 30 * ONE, uy, ux + 35 * ONE, uy), "on the ring")
	r.ab_shape[ab] = 0
	r.ab_radius[ab] = old_radius
