extends GutTest
## Reading a battle that has just ended. The loser's units leave play at the
## end of the turn, outside any tick, so the unit lists by squad must be made
## again for whoever looks at the winner's squads (GDD 02 §2.5, R7Q6).

static var _loader: PackageLoader


func _battle() -> BattleSession:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var t := TemplateTable.build(_loader.defs)
	return BattleSession.create(t, PackageLoader._hash(t), "duel_crossroads", 1)


## Player 1's squads hold the first unit rows, so when they scatter player 2's
## units fill the gaps and every one of them has another row.
func test_the_winners_units_are_still_its_own_after_the_loser_scatters() -> void:
	var s := _battle()
	s.state.begin_turn()
	s.sim.runner.step(s.state)
	TurnResolution.forfeit(s.state, PackedInt64Array([1]))
	assert_true(s.is_over(), "the battle is over")
	var sq := s.state.squads
	var u := s.state.units
	var checked := 0
	for row in sq.count():
		var mine := Centroids.units_of(s.state, row)
		if sq.destroyed[row] == 1:
			assert_eq(mine.size(), 0, "a scattered squad has no units left (row %d)" % row)
			continue
		assert_eq(mine.size(), sq.alive[row], "all of the squad's units are listed (row %d)" % row)
		for urow in mine:
			assert_eq(u.squad[urow], sq.id_at(row), "unit row %d is its own" % urow)
			checked += 1
	assert_gt(checked, 0, "the winner has units to check")


## The same for a player: the last observation reports every unit of the
## winner, without reading a row that is gone.
func test_a_battle_that_is_over_can_be_observed() -> void:
	var s := _battle()
	s.state.begin_turn()
	s.sim.runner.step(s.state)
	TurnResolution.forfeit(s.state, PackedInt64Array([1]))
	var seen := {}
	for unit: Dictionary in s.observe(2)["units"]:
		if int(unit.get("player", 2)) == 2:
			seen[int(unit["id"])] = true
	assert_eq(seen.size(), s.state.units.count(), "every unit left is reported")
	assert_engine_error_count(0, "and nothing went wrong on the way")
