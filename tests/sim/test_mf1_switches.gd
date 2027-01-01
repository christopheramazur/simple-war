extends GutTest
## The Round MF1 ruleset switches (GDD 02 §2.16, Mf1Switches; sw-ln92.1):
## defaults are the rules from before the round, spelling a default out
## changes no battle, and a value nobody built yet is refused by name.

static var _loader: PackageLoader


func _rules(patch: Dictionary) -> BattleRules:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	var defs := _loader.defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			for k: String in patch:
				var v: Dictionary = (d["values"].get(k, {}) as Dictionary).duplicate(true)
				v.merge(patch[k], true)
				d["values"][k] = v
	var t := TemplateTable.build(defs)
	assert_true(t.is_valid(), "\n".join(t.errors))
	return BattleRules.compile(t, "duel_crossroads")


func _hash_after_a_turn(r: BattleRules) -> String:
	var s := BattleSetup.create(1, r, 3)
	BattleSim.new().execute_turn(s)
	return s.state_hash_hex()


func test_absent_switches_keep_the_old_rules() -> void:
	var r := _rules({})
	assert_true(r.is_valid(), "\n".join(r.errors))
	assert_eq(Mf1Switches.MOVEMENT_MODELS[r.movement_model], "anchor")
	assert_eq(Mf1Switches.AIM_MODELS[r.aim_model], "pattern")
	assert_null(r.squad_lanes)
	for on: bool in [r.bodies_block, r.friendly_fire, r.lane_discipline, r.coordination]:
		assert_false(on)


func test_spelled_out_defaults_change_no_battle() -> void:
	var r := _rules({"movement": {"model": "anchor"}, "bodies": {"blocking": false}, "coordination": {"enabled": false},
		"fire": {"aim_model": "pattern", "friendly_fire": false, "lane_discipline": false, "squad_lanes": false}})
	assert_true(r.is_valid(), "\n".join(r.errors))
	assert_eq(_hash_after_a_turn(r), _hash_after_a_turn(_rules({})))


func test_an_unbuilt_value_is_refused_by_name() -> void:
	for key: String in Mf1Switches.UNBUILT:
		var path := key.get_slice("=", 0).split(".")
		var text := key.get_slice("=", 1)
		var r := _rules({path[0]: {path[1]: true if text == "true" else text}})
		assert_false(r.is_valid(), key)
		assert_string_contains("\n".join(r.errors), key.get_slice("=", 0))
		assert_string_contains("\n".join(r.errors), Mf1Switches.UNBUILT[key])
