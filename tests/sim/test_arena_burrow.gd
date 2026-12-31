extends GutTest
## Burrow, Burrow Strike, Tremor and tunnels (sw-l1su.28; arena 05 §2.5),
## built from general rules: the hide lock, an ability's requires_tag,
## consumes_tag and reveals, a trail place_terrain and breaks_to on expiry.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## A cindermole of player 1 at (20.5, 50.5) and a tidewisp of player 2 at
## (`far` + 20.5, 50.5), both at 120 hp.
func _battle(far: int = 2) -> Dictionary:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	assert_eq(r.errors, PackedStringArray(), "the arena scenario compiles")
	var s := BattleState.new(1, r, 1)
	var a := BattleSetup.spawn_squad(s, 1, r.squad_index("cindermole"), 20 * ONE + ONE / 2, 50 * ONE + ONE / 2, 0)
	var d := BattleSetup.spawn_squad(s, 2, r.squad_index("tidewisp"), (20 + far) * ONE + ONE / 2, 50 * ONE + ONE / 2, 2)
	for sid in [a, d]:
		var uid := _unit(s, sid)
		s.units.set_value(uid, &"x", s.squads.cx[s.squads.row_of(sid)])
		s.units.set_value(uid, &"hp_max", 120 * ONE)
		s.units.set_value(uid, &"hp_base", 120 * ONE)
		s.units.set_value(uid, &"hp", 120 * ONE)
	Centroids.update(s)
	return {"s": s, "a": a, "d": d, "au": _unit(s, a), "du": _unit(s, d), "r": r}


func _unit(s: BattleState, squad: int) -> int:
	for row in s.units.count():
		if s.units.squad[row] == squad:
			return s.units.id_at(row)
	return -1


## Gives squad `sid` an ability row for `id`; returns its ID.
func _grant(s: BattleState, sid: int, id: String) -> int:
	var ab := Abilities.index_of(s, id)
	assert_gt(ab, -1, "ability %s is compiled" % id)
	return s.abilities.spawn({"squad": sid, "ability": ab, "charges": s.rules.ab_charges[ab]})


func _ticks(s: BattleState, n: int) -> void:
	for i in n:
		s.end_tick()
		EffectSystem.new().run(s)
		HealthSystem.new().run(s)


func _burrow(s: BattleState, sid: int) -> void:
	Effects.apply(s, s.rules.fx.index_of("burrowed_state"), sid)
	EffectSystem.new().run(s)


func _feature_at(s: BattleState, x: int, y: int) -> String:
	var cell := y * s.rules.width + x
	if not s.terrain_overlay.has(cell):
		return ""
	return s.rules.feature_ids[(s.terrain_overlay[cell] as Array)[1]]


func test_burrow_digs_for_two_seconds_then_hides_and_leaves_a_tunnel() -> void:
	var t := _battle(20)
	var s: BattleState = t["s"]
	var aid := _grant(s, t["a"], "burrow")
	assert_eq(Abilities.can_use(s, aid), "")
	Abilities.use(s, aid, -1)
	EffectSystem.new().run(s)
	assert_true(Effects.locked(s, t["a"], Effects.LOCK_ACT), "digging: cannot move, fire or act")
	assert_false(Effects.locked(s, t["a"], Effects.LOCK_HIDE), "digging is in the open (R5.1)")
	_ticks(s, 2 * s.rules.tps + 1)
	assert_true(Effects.locked(s, t["a"], Effects.LOCK_HIDE), "underground after 2 s")
	assert_true(Effects.locked(s, t["a"], Effects.LOCK_FIRE), "cannot fire underground")
	assert_false(Effects.locked(s, t["a"], Effects.LOCK_ACT), "but can move and use abilities")
	assert_eq(_feature_at(s, 20, 50), "tunnel", "a tunnel under it")
	VisionSystem.new()._compute(s)
	var row := s.squads.row_of(t["a"])
	assert_eq(s.squads.seen_by[row], BattleSquads.bit(1), "only its own side sees it (R10.2)")


func test_burrow_strike_needs_the_burrow_and_ends_it() -> void:
	var t := _battle(2)
	var s: BattleState = t["s"]
	var aid := _grant(s, t["a"], "burrow_strike_up")
	assert_string_contains(Abilities.can_use(s, aid), "needs burrowed")
	_burrow(s, t["a"])
	assert_eq(Abilities.can_use(s, aid), "", "usable from underground")
	Abilities.use(s, aid, t["d"])
	assert_false(Effects.holds_tag(s, t["a"], "burrowed"), "the strike surfaces it at once")
	var sim := BattleSim.new()
	var bites := func() -> Array: return s.turn_log.filter(func(e: SimEvent) -> bool:
		return e.type == &"strike" and e.data["element"] == "stone")
	for _t in s.rules.tps:
		sim.runner.step(s)
	assert_eq(bites.call().size(), 0, "not before its second on the surface is over")
	sim.runner.step(s)
	assert_eq(bites.call().size(), 1, "then it bites")
	assert_gt(int(bites.call()[0].data["damage"]), 0)


func test_hidden_squads_take_no_burst_unless_it_reveals() -> void:
	var t := _battle(2)
	var s: BattleState = t["s"]
	var r: BattleRules = t["r"]
	_burrow(s, t["a"])
	var ab := Abilities.index_of(s, "tremor")
	var x := s.squads.cx[s.squads.row_of(t["a"])]
	var y := s.squads.cy[s.squads.row_of(t["a"])]
	r.ab_reveals[ab] = 0
	assert_eq(Abilities.burst_at(s, ab, t["d"], x, y), 0, "an ordinary burst passes a burrowed foe by")
	assert_true(Effects.holds_tag(s, t["a"], "burrowed"))
	r.ab_reveals[ab] = 1
	assert_eq(Abilities.burst_at(s, ab, t["d"], x, y), 1, "Tremor reaches it")
	assert_false(Effects.holds_tag(s, t["a"], "burrowed"), "and throws it to the surface")


func test_hidden_squads_make_and_take_no_melee_contact() -> void:
	var t := _battle(2)
	var s: BattleState = t["s"]
	var ra := s.squads.row_of(t["a"])
	var rd := s.squads.row_of(t["d"])
	assert_eq(MeleeContact.contact_of(s, ra), rd, "2 m apart: in contact")
	_burrow(s, t["a"])
	assert_eq(MeleeContact.contact_of(s, ra), -1, "the burrower touches no one")
	assert_eq(MeleeContact.contact_of(s, rd), -1, "and no one touches it")


func test_tunnel_collapses_into_a_sinkhole_that_hurts() -> void:
	var t := _battle(20)
	var s: BattleState = t["s"]
	var e: Dictionary = {}
	for x: Dictionary in s.rules.fx.bundles[s.rules.fx.index_of("burrowed_state")]["effects"]:
		if x["op"] == "place_terrain":
			e = x
	assert_true(e["trail"])
	var cell := ArenaTerrain.trail(s, t["a"], s.squads.cx[s.squads.row_of(t["a"])], s.squads.cy[s.squads.row_of(t["a"])], e)
	assert_eq(cell, 50 * s.rules.width + 20)
	assert_eq(ArenaTerrain.trail(s, t["a"], s.squads.cx[s.squads.row_of(t["a"])], s.squads.cy[s.squads.row_of(t["a"])], e), -1,
		"a cell with a record is left alone")
	s.tick = (s.terrain_overlay[cell] as Array)[4]
	ArenaTerrain.tick(s)
	assert_eq(_feature_at(s, 20, 50), "sinkhole", "the tunnel collapses (R5.4)")
	EffectSystem.new().run(s)
	HealthSystem.new().run(s)
	assert_eq(s.units.hp[s.units.row_of(t["au"])], 116 * ONE, "4 Crush on whoever stands on it")

