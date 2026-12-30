extends GutTest
## The test quarantine (tests/quarantine.json, read by `hx godot test`;
## sw-ln92.1): every entry says why and which bead ends it, and the tests the
## rest of the sim leans on can never be put in it.

const MANIFEST := "res://tests/quarantine.json"
## Determinism, save and replay, fair sides, fixed-point maths, schema
## validation and the sim's layers: one script (or script:test) of each.
const PROTECTED: Array[String] = [
	"tests/tools/test_quarantine.gd", "tests/sim/test_sim_layers.gd",
	"tests/sim/test_determinism.gd", "tests/api/test_soak_determinism.gd",
	"tests/sim/test_replay.gd", "tests/sim/test_replay_guard.gd", "tests/presentation/test_match_replay.gd",
	"tests/sim/test_battle_cursor.gd", "tests/sim/test_battle_threads.gd", "tests/sim/test_column_writers.gd",
	"tests/sim/test_lockstep_session.gd", "tests/sim/test_fair_sides.gd", "tests/sim/test_mirror_duel.gd",
	"tests/sim/test_centroid_symmetry.gd", "tests/sim/test_fixed.gd", "tests/sim/test_packages.gd",
	"tests/sim/test_game_api.gd:test_save_and_load", "tests/sim/test_x.gd:test_the_schema_refuses",
]


func _manifest() -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	return d if typeof(d) == TYPE_DICTIONARY else {}


func _refused(key: String) -> bool:
	return (_manifest()["never"] as Array).any(func(g: String) -> bool: return key.match(g))


func test_the_protected_tests_can_not_be_quarantined() -> void:
	for key in PROTECTED:
		assert_true(_refused(key), key)
	assert_false(_refused("tests/sim/test_combat_timers.gd:test_reload"), "an ordinary test can be")


func test_every_entry_names_a_test_a_reason_and_a_bead() -> void:
	assert_eq(typeof(_manifest().get("tests")), TYPE_ARRAY)
	for e: Dictionary in _manifest()["tests"]:
		var key := "%s:%s" % [e.get("script", ""), e.get("test", "")]
		assert_false(_refused(key) or _refused(e.get("script", "")), key)
		assert_true(String(e.get("bead", "")).begins_with("sw-"), key)
		assert_gt(String(e.get("why", "")).length(), 10, key)
		var text := FileAccess.get_file_as_string("res://" + String(e.get("script", "")))
		assert_string_contains(text, "func %s(" % e.get("test", ""))
