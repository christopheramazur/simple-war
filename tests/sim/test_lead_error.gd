extends GutTest
## Lead error (sw-l1su.62): a shooter misjudges the flight time it leads by
## up to its Instinct grade's lead_error_pct, over or under, fixed per shot.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _battle() -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var t := st.rules.squad_index("tidewisp")
	var a := BattleSetup.spawn_squad(st, 1, t, 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, t, 40 * ONE, 40 * ONE, Fixed.ANGLE_HALF)
	Centroids.update(st)
	return [st, a, b]


func test_the_error_stays_within_the_grade_cap_and_varies_by_shot() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	assert_eq(st.rules.lead_error_pct.size(), 5, "arena_rules sets a cap per Instinct grade")
	var row := st.squads.row_of(b3[1])
	var uid := st.units.id_at(ProjectileSystem.lead_unit(st, row))
	var info: Dictionary = st.rules.creature_of[st.squads.tmpl[row]]
	var g := int((info.get("simpl", {}) as Dictionary).get("instinct", 3))
	var cap := st.rules.lead_error_pct[g - 1]
	var seen := {}
	for i in 12:
		st.aim_n[uid] = i
		var e := ProjectileSystem.lead_error(st, row, uid)
		assert_true(absi(e) <= cap, "within the cap")
		seen[e] = true
	assert_gt(seen.size(), 3, "it differs from shot to shot")
	st.aim_n[uid] = 5
	assert_eq(ProjectileSystem.lead_error(st, row, uid), ProjectileSystem.lead_error(st, row, uid), "fixed per shot, no dice")


func test_no_error_without_the_rule_and_it_moves_the_lead() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var row := st.squads.row_of(b3[1])
	var uid := st.units.id_at(ProjectileSystem.lead_unit(st, row))
	var vu := ProjectileSystem.lead_unit(st, st.squads.row_of(b3[2]))
	# The target ran 1 m north over the last tick.
	st.prev_pos[st.units.id_at(vu)] = PackedInt64Array([st.units.x[vu], st.units.y[vu] - ONE])
	var exact := ProjectileSystem.lead(st, 20 * ONE, 40 * ONE, vu, ONE, 0)
	var over := ProjectileSystem.lead(st, 20 * ONE, 40 * ONE, vu, ONE, 20)
	assert_gt(int(over[1]), int(exact[1]), "leading 20% long aims further ahead")
	st.rules.lead_error_pct = PackedInt64Array()
	assert_eq(ProjectileSystem.lead_error(st, row, uid), 0, "no lead_error_pct: exact")
