extends GutTest
## The sapper legend counts damage of a damage type flagged sapper_legend on
## its tag (sw-686e), not the literal id "explosive": a mod that renames the
## type, or flags another one, moves the legend with the flag.

const ONE := Fixed.ONE

static var _rules_cache: BattleRules


func _rules() -> BattleRules:
	if _rules_cache == null:
		var l := PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
		_rules_cache = BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	return _rules_cache


func _empty() -> BattleState:
	return BattleState.new(1, _rules(), 1)


func _place(s: BattleState, player: int, squad: String, x: int, y: int) -> int:
	var sid := BattleSetup.spawn_squad(s, player, _rules().squad_index(squad), x * ONE, y * ONE, 0)
	Centroids.update(s)
	return sid


## A rocket team (a sapper in the fixture) hits a rifle squad for 50 of the
## named damage type; returns the legend its squad gained from the hit.
func _sapper_legend_from_hit(type_id: String) -> int:
	var s := _empty()
	var attacker := _place(s, 1, "rocket_team", 20, 20)
	var target := _place(s, 2, "rifle_squad", 24, 20)
	var row := s.squads.row_of(attacker)
	var before := Pools.value(s, row, BattleSquads.LEGEND)
	var victim := s.units.id_at(Centroids.units_of(s, s.squads.row_of(target))[0])
	var dtype := s.rules.damage_types.find(type_id)
	Health.queue(s, -1, attacker, victim, target, 50 * ONE, dtype, 0, Health.F_UNAVOIDABLE)
	HealthSystem.new().run(s)
	return Pools.value(s, row, BattleSquads.LEGEND) - before


func test_the_core_explosive_tag_is_flagged() -> void:
	assert_true(_rules().is_sapper_legend(_rules().damage_types.find("explosive")))
	assert_false(_rules().is_sapper_legend(_rules().damage_types.find("kinetic")))


func test_a_sapper_legend_type_counts_toward_sapper_dealt() -> void:
	assert_gt(_sapper_legend_from_hit("explosive"), 0, "explosive is flagged: dealt damage earns legend")


func test_an_unflagged_type_does_not_count_toward_sapper_dealt() -> void:
	assert_eq(_sapper_legend_from_hit("kinetic"), 0, "kinetic is not flagged: the sapper earns nothing")


func test_out_of_range_damage_type_is_not_sapper_legend() -> void:
	assert_false(_rules().is_sapper_legend(-1), "no damage type (healing) never counts")
	assert_false(_rules().is_sapper_legend(999), "an index past the table never counts")
