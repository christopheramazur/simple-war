extends GutTest
## Team sheets from outside the scenario (sw-l1su.47; arena 01 §3.2): a
## player's saved team, with its loadouts, replaces the scenario's squads or
## team for its side at battle start; the session keeps the sheets in its save
## and rebuilds from them.

static var _loader: PackageLoader

const MINE := ["tidewisp", "cindermole", "mossbound"]


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session(scenario: String, sheets: Array) -> BattleSession:
	return BattleSession.create(_l().templates, _l().data_hash, scenario, 11, null, 0, sheets)


func test_a_sheet_replaces_the_scenarios_team_for_its_side_only() -> void:
	var s := _session("arena_team_1v1", [{"player": 1, "team": MINE}])
	assert_not_null(s)
	assert_eq(s.rules.teams[1], PackedStringArray(MINE), "player 1 brings its own team")
	assert_eq(s.rules.teams[2], PackedStringArray(["shellguard", "mossbound", "tidewisp"]), "player 2 keeps the scenario's")
	assert_true(s.state.previewing, "the battle opens on the preview")


func test_sheets_replace_a_sides_squads() -> void:
	var s := _session("arena_format_1v1", [{"player": 1, "team": MINE}, {"player": 2, "team": ["shellguard", "glintwing"]}])
	assert_not_null(s, "the format scenario takes team sheets in place of its squads")
	var n := {1: 0, 2: 0}
	for row in s.state.squads.count():
		n[s.state.squads.player[row]] += 1
	assert_eq(n, {1: 3, 2: 2}, "each side is its sheet")


func test_a_sheet_loadout_is_what_the_creature_brings() -> void:
	var learn := BattleCatalog.arena().learnable("cindermole")
	var extra := learn[learn.size() - 1]
	var s := _session("arena_team_1v1", [{"player": 1, "team": MINE, "loadouts": [[], [extra]]}])
	assert_not_null(s)
	var st := s.state
	var ab := Abilities.index_of(st, extra)
	var found := false
	for row in st.squads.count():
		if st.rules.creature_of.get(st.squads.tmpl[row], {}).get("id", "") == "cindermole" and st.squads.player[row] == 1:
			found = Abilities.find(st, st.squads.id_at(row), ab) >= 0
	assert_true(found, "Cindermole brings %s" % extra)
	var bad := BattleRules.compile(_l().templates, "arena_team_1v1", _l().data_hash, [{"player": 1, "team": MINE, "loadouts": [["no_such_move"]]}])
	assert_false(bad.is_valid(), "a loadout it cannot learn is refused")


func test_the_save_keeps_the_sheets_and_rebuilds_from_them() -> void:
	var sheets := [{"player": 1, "team": MINE}]
	var s := _session("arena_team_1v1", sheets)
	for p in s.players():
		s.ready(p)
	for p in s.players():
		s.ready(p)
	var bytes := s.save()
	var loaded := BattleSession.load_save(bytes, _l().templates, _l().data_hash)
	assert_not_null(loaded, BattleSession.last_error)
	assert_eq(loaded.rules.teams[1], PackedStringArray(MINE))
	assert_eq(loaded.state.state_hash_hex(), s.state.state_hash_hex())
	var rebuilt := BattleSession.rebuild(bytes, _l().templates, _l().data_hash)
	assert_not_null(rebuilt, BattleSession.last_error)
	assert_eq(rebuilt.state.state_hash_hex(), s.state.state_hash_hex(), "the input log on the same sheets gives the same battle")
