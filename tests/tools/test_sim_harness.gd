extends GutTest
## The game side of `hx sim` (GDD 05 §5.1-5.2, R4Q11, R7Q17): variants
## (SimVariant), the metrics library (SimMetrics) and per-system profiling.
## Task sw-884.1.

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _loader


func test_variants_patch_content() -> void:
	var v := SimVariant.load_file("res://data/sim/variants/tough_angels.json")
	assert_eq(v.name, "tough_angels")
	assert_true(v.apply(_l()), "; ".join(v.errors))
	assert_eq(v.templates.values_of("seraph")["hp"], 18)
	assert_eq(_l().templates.values_of("seraph")["hp"], 12, "the shipped content is untouched")
	assert_ne(v.data_hash, _l().data_hash, "patched content has its own hash")
	assert_eq(v.turns(), 12)
	var base := SimVariant.load_file("")
	assert_true(base.apply(_l()))
	assert_eq(base.data_hash, _l().data_hash)
	var bad := SimVariant.new()
	bad.data = {"patches": {"no_such_unit": {"hp": 3}, "seraph": {"hp": "lots"}}}
	assert_false(bad.apply(_l()))
	assert_eq(bad.errors.size(), 2, "; ".join(bad.errors))


func test_controller_profiles() -> void:
	var v := SimVariant.load_file("res://data/sim/variants/cautious.json")
	var c: ProfileController = v.controller(1, "zone")
	assert_eq((c.battle_process() as ZoneController).fall_back_pct, 50)
	assert_true(c.overworld_process() is ExpandController, "a battle profile still plays the overworld")
	var idle: ProfileController = SimVariant.load_file("res://data/sim/variants/idle_defender.json").controller(2, "zone")
	assert_true(idle.battle_process() is SimVariant.IdleController)
	assert_true((SimVariant.new().controller(1, "expand") as ProfileController).overworld_process() is ExpandController)


func _duel(measure: bool) -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 2)
	var m := SimMetrics.new()
	if measure:
		m.watch_battle(s.state, s.sim)
	# Seven turns: on the 300 m Crossroads (sw-iqil) squads fall from turn 5.
	HeadlessDuel.play(s, {1: ZoneController.new(1), 2: ZoneController.new(2)}, 7)
	return [s, m]


func test_battle_metrics() -> void:
	var r := _duel(true)
	var s: BattleSession = r[0]
	var rows := (r[1] as SimMetrics).battle(s.state, s.sim)
	var names := {}
	for row: Dictionary in rows:
		names[row["metric"]] = true
	for m: String in ["vp", "value_destroyed", "value_lost", "units_lost", "squads_lost", "turns",
			"first_contact_tick", "first_casualty_tick", "first_capture_turn"]:
		assert_true(names.has(m), m)
	assert_true(names.keys().any(func(k: String) -> bool: return k.begins_with("band.morale.")), "time in pressure bands")
	assert_true(names.keys().any(func(k: String) -> bool: return k.begins_with("ledger.")), "the SIMPL ledger")
	assert_true(names.has("perf.CombatSystem_usec"), "per-system performance")
	assert_true(names.has("band_changes.morale") or names.has("band_changes.stamina"), "band crossings (Pressure Lab)")
	assert_true(names.has("first_break_tick"))
	var ticks := 0.0
	for row: Dictionary in rows:
		if String(row["metric"]).begins_with("band.stamina.") and row["player"] == 1:
			ticks += row["value"]
	assert_gt(ticks, 0.0)


func test_measuring_changes_nothing() -> void:
	var a: BattleSession = _duel(true)[0]
	var b: BattleSession = _duel(false)[0]
	assert_eq(a.state.state_hash(), b.state.state_hash(), "metrics and profiling are read-only")


static func _val(rows: Array, metric: String, player: int) -> float:
	for r: Dictionary in rows:
		if r["metric"] == metric and r["player"] == player:
			return r["value"]
	return NAN


func test_factory_battle_metrics() -> void:
	var r := _duel(true)
	var s: BattleSession = r[0]
	var m: SimMetrics = r[1]
	var rows := m.battle(s.state, s.sim, "", s.input_log)
	var winner := int(s.state.result.get("winner", 0))
	for p in [1, 2]:
		var sum := _val(rows, "won", p) + _val(rows, "drew", p) + _val(rows, "lost", p) + _val(rows, "forfeited", p)
		assert_eq(sum, 1.0, "exactly one result per player")
		assert_eq(_val(rows, "won", p), 1.0 if p == winner else 0.0)
		assert_eq(_val(rows, "value_destroyed.player", p), _val(rows, "value_destroyed", p), "a duel has only player victims")
		assert_eq(_val(rows, "value_destroyed.neutral", p), 0.0)
		assert_false(is_nan(_val(rows, "idle_turns", p)))
		assert_false(is_nan(_val(rows, "first_contact_tick", p)), "per-player milestones")
		assert_gt(_val(rows, "force_start", p), 0.0)
	assert_gt(_val(rows, "zone_ticks", 1) + _val(rows, "zone_ticks", 2), 0.0, "zones were held")
	assert_eq(_val(rows, "forfeit_turn", 0), -1.0)
	var turns := {}
	for row: Dictionary in m.series:
		if row["metric"] == "force" and row["player"] == 1:
			turns[row["turn"]] = true
	assert_eq(turns.size(), s.state.turn + 1, "a force point per turn, from turn 0")


func test_forfeit_and_idle() -> void:
	var m := SimMetrics.new()
	m.forfeit(2, 3)
	var res := m._results(PackedInt64Array([1, 2]), 0, 3)
	assert_eq(_val(res, "forfeited", 2), 1.0)
	assert_eq(_val(res, "won", 1), 1.0, "the other side wins a forfeit")
	assert_eq(_val(res, "forfeit_turn", 0), 3.0)
	var log := [{"turn": 1, "player": 1, "kind": "orders", "payload": [{"squad": 1}]},
		{"turn": 1, "player": 2, "kind": "orders", "payload": []}, {"turn": 2, "player": 2, "kind": "ready", "payload": null}]
	var idle := SimMetrics._idle(log, PackedInt64Array([1, 2]), 2)
	assert_eq(_val(idle, "idle_turns", 1), 1.0)
	assert_eq(_val(idle, "idle_turns", 2), 2.0, "empty orders and ready alone are idle")


## Plays up to max_turns overworld turns, stopping once the war has an outcome.
## Returns [session, metrics, turns played].
func _overworld_run(watch: bool, max_turns: int) -> Array:
	var x := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 3)
	var ctl := {1: ExpandController.new(1), 2: ExpandController.new(2)}
	var m := SimMetrics.new()
	if watch:
		m.watch_overworld(x)
	var played := 0
	while played < max_turns and x.state.outcome.is_empty():
		played += 1
		HeadlessOverworld.play(x, ctl, played)
		if watch:
			m.after_turn(x)
	return [x, m, played]


func test_factory_overworld_metrics() -> void:
	# Play until one side loses every commander (A2Q2). Which side and on which
	# turn depends on the battles (separation, AI and balance changes move it),
	# so the test only caps the length and accepts either winner.
	var r := _overworld_run(true, 30)
	var x: OverworldSession = r[0]
	var m: SimMetrics = r[1]
	var turns: int = r[2]
	var rows := m.overworld(x)
	assert_eq(x.state.outcome.get("key", ""), "elimination", "a side loses every commander (A2Q2)")
	var winner := int(x.state.outcome.get("winner", 0))
	assert_true(winner in [1, 2], "a winner: %s" % x.state.outcome)
	assert_eq(_val(rows, "won", winner), 1.0)
	assert_eq(_val(rows, "lost", 3 - winner), 1.0)
	for p in [1, 2]:
		assert_false(is_nan(_val(rows, "feature_turns", p)))
		assert_false(is_nan(_val(rows, "first_contact_turn", p)))
		assert_eq(_val(rows, "commanders_start", p), 2.0)
		assert_eq(_val(rows, "force", p), m.series.filter(func(s: Dictionary) -> bool:
			return s["metric"] == "force" and s["player"] == p and s["turn"] == turns)[0]["value"], "the last series point is the end state")
	var points := m.series.filter(func(s: Dictionary) -> bool: return s["metric"] == "hexes_explored" and s["player"] == 1)
	assert_eq(points.size(), turns, "one point per turn")
	assert_true(points[turns - 1]["value"] >= points[0]["value"])
	for metric in ["fog_pct", "contact", "threat", "enemy_force_seen"]:
		assert_eq(m.series.filter(func(s: Dictionary) -> bool: return s["metric"] == metric and s["player"] == 2).size(), turns, metric)
	assert_eq(_val(rows, "feature_turns", 1), _sum_series(m, "features_owned", 1), "feature-turns held")
	if _val(rows, "battles", 0) > 0:
		assert_false(is_nan(_val(rows, "battle.value_lost", 1)), "battle metrics summed into the overworld run")
	var plain_r := _overworld_run(false, 30)
	var plain: OverworldSession = plain_r[0]
	assert_eq(plain_r[2], turns, "the unwatched run ends on the same turn")
	assert_eq(x.state_hash_hex(), plain.state_hash_hex(), "watching an overworld changes nothing")


static func _sum_series(m: SimMetrics, metric: String, p: int) -> float:
	var t := 0.0
	for s: Dictionary in m.series:
		if s["metric"] == metric and s["player"] == p:
			t += s["value"]
	return t


func test_overworld_metrics() -> void:
	var x := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 3)
	var ctl := {1: ExpandController.new(1), 2: ExpandController.new(2)}
	var events := []
	for t in 3:
		HeadlessOverworld.play(x, ctl, t + 1)
		for e in x.last_events:
			var d := e.to_dict()
			d["turn"] = x.turns_resolved()
			events.append(d)
	var rows := SimMetrics.new().overworld(x, events)
	var explored := rows.filter(func(r: Dictionary) -> bool: return r["metric"] == "hexes_explored" and r["player"] == 1)
	assert_gt(explored[0]["value"], 0.0)
	var turns := rows.filter(func(r: Dictionary) -> bool: return r["metric"] == "turns")
	assert_eq(turns[0]["value"], 3.0)
