extends GutTest
## Simulated projectiles (sw-l1su.65, arena 07: option C, spread pattern S1):
## accuracy calibrated as the hit chance at full range, the fixed spread
## pattern, leads on moving targets, direct shots that fly and hit, lobbed
## shots that land late and splash, and a snapshot taken mid-flight. The
## spine barrage is Hoarmite's and the lobbed glob Pyrestag's (sw-l1su.73 gave
## Glintwing and Coilback weapons of their own).


func _match(mine: String, theirs: String, seed_value: int = 5) -> ArenaMatch:
	var m := ArenaMatch.create("format_1v1", PackedStringArray([mine]), PackedStringArray([theirs]), seed_value)
	assert_true(m.start(), m.error)
	return m


func _turns(m: ArenaMatch, mine: Dictionary, n: int) -> void:
	for i in n:
		var list := [ArenaOrders.read_form(mine), {"squad": "p2_0", "type": "hold"}]
		assert_true(m.run.play_next(list), "turn plays: %s" % "\n".join(m.run.errors))


func _flights(m: ArenaMatch) -> Array:
	var out := []
	var t := m.run.state.flight_trace
	for o in range(0, t.size(), BattleState.FLIGHT_STRIDE):
		out.append(t.slice(o, o + BattleState.FLIGHT_STRIDE))
	return out


func test_the_arena_fires_projectiles() -> void:
	var m := _match("hoarmite", "shellguard")
	assert_true(m.run.rules.fire_projectiles, "arena_rules: fire.resolution projectile")


func test_accuracy_is_the_hit_chance_on_a_reference_body_at_full_range() -> void:
	var r := _match("hoarmite", "shellguard").run.rules
	# Reference body 2.6 m (radius 1.3): sigma = 1.3 / sqrt(-2 ln 0.1) = 0.606 m at 24 m.
	var per_m := BattleUnitProfiles.spread_per_m(r, {"accuracy": "0.9"}, 24 * Fixed.ONE)
	assert_almost_eq(float(per_m) / Fixed.ONE, 0.606 / 24.0, 0.0003)
	assert_eq(BattleUnitProfiles.spread_per_m(r, {"accuracy": "1.0"}, 24 * Fixed.ONE), 0, "perfect accuracy: no spread")
	assert_almost_eq(float(BattleUnitProfiles.spread_per_m(r, {"accuracy": "0.5", "spread_mrad": 12}, 24 * Fixed.ONE)) / Fixed.ONE,
		0.012, 0.0001, "spread_mrad overrides")


func test_the_spread_pattern_is_a_standard_normal() -> void:
	var p := ProjectileSystem.PATTERN
	var n := p.size() / 2
	var sx := 0.0
	var sy := 0.0
	var ss := 0.0
	var inside := 0
	for i in n:
		var x := p[2 * i] / 1000.0
		var y := p[2 * i + 1] / 1000.0
		sx += x
		sy += y
		ss += x * x + y * y
		if sqrt(x * x + y * y) <= 1.1774:
			inside += 1
	assert_almost_eq(sx / n, 0.0, 0.1, "centred across")
	assert_almost_eq(sy / n, 0.0, 0.1, "centred along")
	assert_almost_eq(sqrt(ss / (2 * n)), 1.0, 0.1, "unit sigma")
	assert_eq(inside, n / 2, "half the points inside the median radius")


func test_a_unit_walks_its_pattern_one_point_a_shot() -> void:
	var st := _match("hoarmite", "shellguard").run.state
	var a := ProjectileSystem.pattern_point(st, 7)
	var b := ProjectileSystem.pattern_point(st, 7)
	assert_ne(a, b, "the next shot takes the next point")
	assert_eq(st.aim_n[7], 2)
	st.aim_n[7] = 0
	assert_eq(ProjectileSystem.pattern_point(st, 7), a, "the same count gives the same point: no dice")


func test_the_lead_aims_where_a_moving_target_will_be() -> void:
	var m := _match("hoarmite", "shellguard")
	var st := m.run.state
	var u := st.units
	var victim: int = Centroids.units_of(st, st.squads.row_of(m.run.sids["p2_0"]))[0]
	var vid := u.id_at(victim)
	var sx := u.x[victim] - 20 * Fixed.ONE
	var sy := u.y[victim]
	assert_eq(ProjectileSystem.lead(st, sx, sy, victim, Fixed.ONE * 6), [u.x[victim], u.y[victim]], "a standing target: aim at it")
	# It moved 0.5 m up (y) last tick; the shot covers 6 m a tick, 20 m off: about 3.4 ticks.
	st.prev_pos[vid] = PackedInt64Array([u.x[victim], u.y[victim] - Fixed.ONE / 2])
	var aim: Array = ProjectileSystem.lead(st, sx, sy, victim, Fixed.ONE * 6)
	var ahead := float(int(aim[1]) - u.y[victim]) / Fixed.ONE
	assert_between(ahead, 1.6, 1.8, "it leads by the flight time (%.2f m)" % ahead)
	assert_eq(ProjectileSystem.lead(st, sx, sy, victim, 0), [u.x[victim], u.y[victim]], "an instant shot needs no lead")


func test_direct_shots_fly_hit_and_miss() -> void:
	var m := _match("hoarmite", "shellguard")
	_turns(m, {"squad": "p1_0", "type": "attack_move", "x": roundi(m.pos("p2_0").x), "y": roundi(m.pos("p2_0").y),
		"keep": [14, 20]}, 10)
	var fl := _flights(m)
	assert_gt(fl.size(), 6, "it fired")
	var hits := 0
	var slow := 0
	for f: PackedInt64Array in fl:
		assert_eq(f[8], 0, "barrage flies direct")
		if f[7] >= 0:
			hits += 1
		var d := Fixed.distance(f[3], f[4], f[5], f[6]) / float(Fixed.ONE)
		if d > 7.0 and f[1] > f[0]:
			slow += 1
	assert_gt(hits, 0, "some shots hit")
	assert_lt(hits, fl.size(), "some miss")
	assert_gt(slow, 0, "60 m/s takes ticks to cross 7 m and more")
	assert_lt(m.creature("p2_0")["hp"], m.creature("p2_0")["hp_max"])


func test_lobbed_shots_land_late_and_burst() -> void:
	var m := _match("pyrestag", "shellguard")
	_turns(m, {"squad": "p1_0", "type": "attack_move", "x": roundi(m.pos("p2_0").x), "y": roundi(m.pos("p2_0").y),
		"keep": [26, 34]}, 10)
	var lobbed := 0
	for f: PackedInt64Array in _flights(m):
		if f[8] != 1:
			continue
		lobbed += 1
		var d := Fixed.distance(f[3], f[4], f[5], f[6]) / float(Fixed.ONE)
		var ticks := f[1] - f[0]
		assert_almost_eq(float(ticks), ceilf(d / 16.0 * m.run.rules.tps), 1.0, "16 m/s (%.1f m)" % d)
		assert_eq(f[9], 2 * Fixed.ONE, "its burst radius is traced")
	assert_gt(lobbed, 0, "it lobbed")


func test_a_snapshot_mid_flight_plays_on_the_same() -> void:
	var m := _match("pyrestag", "shellguard")
	_turns(m, {"squad": "p1_0", "type": "attack_move", "x": roundi(m.pos("p2_0").x), "y": roundi(m.pos("p2_0").y),
		"keep": [26, 34]}, 4)
	var st := m.run.state
	var sim := BattleSim.new()
	var guard := 0
	while st.shots.is_empty() and guard < 200:
		sim.runner.step(st)
		guard += 1
	assert_false(st.shots.is_empty(), "a shot in flight")
	var copy := BattleState.new(st.id, st.rules)
	copy.restore(st.snapshot())
	assert_eq(copy.state_hash_hex(), st.state_hash_hex(), "the snapshot keeps the flights")
	for i in 30:
		sim.runner.step(st)
		sim.runner.step(copy)
	assert_eq(copy.state_hash_hex(), st.state_hash_hex(), "and plays on the same")


## A miss flies on past the weapon's range by its overfly_m, and ends at its
## range without one.
func test_a_miss_flies_on_by_the_weapons_own_distance() -> void:
	var far := {}
	for more: int in [0, 10]:
		var sc := WorkshopScenario.find("mf1_aim_characters")
		sc.raw["tune"]["range_lmg"] = {"overfly_m": more}
		sc.raw["turns"] = 1
		var run := WorkshopRun.execute(WorkshopScenario.from_dict(sc.raw, sc.path), "base", true, true)
		assert_eq(run.errors, PackedStringArray())
		var t := run.state.flight_trace
		for o in range(0, t.size(), BattleState.FLIGHT_STRIDE):
			if run.state.squads.id_at(0) == run.state.units.squad[run.state.units.row_of(t[o + 2])] and t[o + 7] < 0:
				far[more] = maxf(far.get(more, 0.0), Fixed.distance(t[o + 3], t[o + 4], t[o + 5], t[o + 6]) / float(Fixed.ONE))
	assert_almost_eq(float(far.get(0, 0.0)), 50.0, 0.1, "nothing set: its range")
	assert_almost_eq(float(far.get(10, 0.0)), 60.0, 0.1, "ten metres more")
