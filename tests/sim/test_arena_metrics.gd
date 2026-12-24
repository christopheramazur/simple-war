extends GutTest
## Arena harness metrics and the variant team key (sw-l1su.36, arena 03
## step 18, G10 G17 G19): SimMetrics' arena.* counters on a plain duel and on
## an arena battle, and SimVariant team sheets reaching the compiled rules.

const ONE := Fixed.ONE

static var _fixture: PackageLoader


func _l() -> PackageLoader:
	if _fixture == null:
		_fixture = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _fixture


## Metric rows as "metric|player" -> value.
static func _rows(rows: Array) -> Dictionary:
	var out := {}
	for row: Dictionary in rows:
		out["%s|%d" % [row["metric"], row["player"]]] = row["value"]
	return out


## A rifle squad (player 1) attacks a passive squad (player 2), as in
## test_fire_metrics; `fall_back` orders player 2 to fall back instead of
## standing.
func _duel(fall_back: bool = false) -> Dictionary:
	var r := BattleRules.compile(_l().templates, "duel_crossroads", _l().data_hash)
	var s := BattleState.new(1, r, 1)
	var rifle := r.squad_index("rifle_squad")
	var a := BattleSetup.spawn_squad(s, 1, rifle, 50 * ONE, 70 * ONE, 0)
	var b := BattleSetup.spawn_squad(s, 2, rifle, 70 * ONE, 70 * ONE, 0)
	Centroids.update(s)
	for urow in Centroids.units_of(s, s.squads.row_of(b)):
		s.units.set_value(s.units.id_at(urow), &"weapon", -1)
	BattleOrders.set_order(s, s.squads.row_of(a), BattleSquads.Order.ATTACK, 0, 0, b, 0)
	if fall_back:
		BattleOrders.set_order(s, s.squads.row_of(b), BattleSquads.Order.FALL_BACK, 95 * ONE, 70 * ONE, -1, 0)
	var sim := BattleSim.new()
	var m := SimMetrics.new()
	m.watch_battle(s, sim)
	for _t in 3:
		if s.is_over():
			break
		sim.execute_turn(s)
	return {"rows": _rows(m.battle(s, sim)), "series": m.series}


func test_every_battle_reports_the_arena_counters() -> void:
	var v: Dictionary = _duel()["rows"]
	for name: String in SimMetrics.ARENA:
		for p in [1, 2]:
			assert_true(v.has("arena.%s|%d" % [name, p]), "arena.%s for player %d" % [name, p])
	assert_eq(v["arena.switches|1"], 0.0, "no switching outside the arena")
	assert_eq(v["arena.status_stack_turns|1"], 0.0, "no statuses in a rifle duel")


func test_damage_share_credits_the_attacker() -> void:
	var v: Dictionary = _duel()["rows"]
	assert_gt(v["fire.dealt|1"], 0.0, "the attacker hits within three turns")
	assert_eq(v["arena.damage_share|1"], 1.0, "the passive side deals nothing")
	assert_eq(v["arena.damage_share|2"], 0.0)


func test_distance_moved_counts_the_walk_to_a_firing_position() -> void:
	var v: Dictionary = _duel()["rows"]
	assert_gt(v["arena.distance_moved|1"], 0.0, "the attacker walks to its firing position")
	assert_eq(v["arena.distance_moved|2"], 0.0, "the passive squad stands")


func test_fall_backs_count_squad_turns() -> void:
	var still: Dictionary = _duel()["rows"]
	assert_eq(still["arena.fall_backs|2"], 0.0)
	var v: Dictionary = _duel(true)["rows"]
	assert_gte(v["arena.fall_backs|2"], 1.0, "a squad under a fall-back order counts")
	assert_lte(v["arena.fall_backs|2"], 3.0, "once per turn at most")
	assert_eq(v["arena.fall_backs|1"], 0.0)
	assert_gt(v["arena.distance_moved|2"], 0.0, "falling back moves the squad")


func test_status_stacks_count_on_the_holders_enemies() -> void:
	var l := WorkshopRun.loader_for("arena")
	assert_true(l.is_valid(), "the arena package loads")
	var s := BattleSession.create(l.templates, l.data_hash, "arena_team_2v2", 1)
	assert_not_null(s, BattleSession.last_error)
	var st := s.state
	var foe := -1
	for row in st.squads.count():
		if st.squads.player[row] == 2:
			foe = st.squads.id_at(row)
			break
	var poison := st.rules.fx.index_of("status_poison")
	assert_gte(poison, 0)
	assert_gte(Effects.apply(st, poison, foe), 0, "poison takes")
	var held := SimMetrics.status_stacks(st)
	assert_gt(int(held.get(2, 0)), 0, "player 2 holds the poison")
	assert_false(held.has(1), "player 1 holds no status")
	var m := SimMetrics.new()
	var v := _rows(m.battle(st, s.sim))
	assert_eq(v["arena.status_stack_turns|1"], float(held[2]), "player 1's enemies hold the stacks")
	assert_eq(v["arena.status_stack_turns|2"], 0.0)


func test_variant_team_key_gives_team_sheets() -> void:
	var v := SimVariant.new()
	v.data = {"package": "arena", "controllers": {
		"2": {"team": ["tidewisp", "cindermole"]},
		"1": {"profile": "utility", "team": {"active": ["mossbound", "shellguard"], "reserve": ["tidewisp"]}},
		"3": {"profile": "utility"}}}
	assert_eq(v.package(), "arena")
	var sheets := v.team_sheets()
	assert_eq(sheets.size(), 2, "only controllers with a team")
	assert_eq(sheets[0]["player"], 1, "in player order")
	assert_eq(sheets[0]["team"], ["mossbound", "shellguard", "tidewisp"], "active first, then reserve")
	assert_eq(sheets[1]["team"], ["tidewisp", "cindermole"])
	assert_eq(SimVariant.new().package(), "core", "core by default")
	assert_eq(SimVariant.new().team_sheets(), [], "no team: the scenario's own")


func test_variant_team_replaces_the_scenarios_team() -> void:
	var l := WorkshopRun.loader_for("arena")
	var v := SimVariant.new()
	v.data = {"controllers": {"1": {"team": ["tidewisp", "cindermole"]}}}
	assert_true(v.apply(l))
	var r := BattleRules.compile(v.templates, "arena_team_2v2", v.data_hash, v.team_sheets())
	assert_true(r.is_valid(), "; ".join(r.errors))
	assert_eq(Array(r.teams[1]), ["tidewisp", "cindermole"], "the variant's team for player 1")
	assert_eq(Array(r.teams[2]), ["shellguard", "mossbound", "tidewisp", "cindermole"], "the scenario's team stands for player 2")
