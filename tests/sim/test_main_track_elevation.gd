extends GutTest
## Elevation in Simple War battles (sw-l1su.40; arena 05 §8.4, owner decision
## 2 on sw-l1su.1: main track behind a toggle, off). The Field map carries a
## hill on its objective; the core `standard` ruleset keeps height off, so the
## overworld's battles on it (ow_field) are flat and hash as they did without
## the hill. The `standard_elevation` ruleset (scenario ow_field_hills) turns
## it on: the hill is raised ground there, and a squad on it outranges one on
## the flat (R7.2).

const ONE := Fixed.ONE
const HALF := Fixed.HALF

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _loader


func _c(n: int) -> int:
	return n * ONE + HALF


func test_standard_ruleset_keeps_the_field_flat() -> void:
	var r := BattleRules.compile(_l().templates, "ow_field", _l().data_hash)
	assert_eq(r.errors, PackedStringArray())
	assert_false(r.elevation, "core keeps elevation off")
	assert_true(r.elev.is_empty(), "no height layer with the switch off")
	assert_eq(Elevation.level_at(r, _c(90), _c(56)), 0)


func test_the_toggle_raises_the_field_hill() -> void:
	var r := BattleRules.compile(_l().templates, "ow_field_hills", _l().data_hash)
	assert_eq(r.errors, PackedStringArray())
	assert_true(r.elevation)
	assert_eq(r.el_max, 2)
	assert_eq(Elevation.level_at(r, _c(90), _c(56)), 2, "the hilltop on the objective")
	# Repinned by sw-mv0m.9: the hill moved to centre on (90, 60); (78, 50) is still its lower ring.
	assert_eq(Elevation.level_at(r, _c(78), _c(50)), 1, "the hill's lower ring")
	assert_eq(Elevation.level_at(r, _c(10), _c(10)), 0, "the flat")
	var w := r.ut_weapon[Array(r.unit_ids).find("trooper")]
	assert_gt(r.reach(w, _c(90), _c(56), _c(120), _c(56)), r.wp_range[w], "the hill outranges the flat")
	assert_lt(r.reach(w, _c(120), _c(56), _c(90), _c(56)), r.wp_range[w], "shooting up the hill reaches less (R7.2)")


## A battle on ow_field with squads hashes the same, turn by turn, as on a
## copy of the Field map without the hill: elevation entries paint no feature
## and the switch is off.
func test_hill_leaves_flat_battles_hash_equal() -> void:
	var defs := _l().defs.duplicate()
	var m: Dictionary = _l().templates.values_of("field_map").duplicate(true)
	m["cells"] = (m["cells"] as Array).filter(func(c: Dictionary) -> bool: return not c.has("elevation"))
	defs.append({"id": "t_field_flat", "kind": "battle_map", "values": m})
	var sc: Dictionary = _l().templates.values_of("ow_field").duplicate(true)
	for side: Dictionary in sc["sides"]:
		side["squads"] = ["rifle_squad", "heavy_weapons_team", "scout_team"]
	defs.append({"id": "t_hill", "kind": "scenario", "values": sc.duplicate(true)})
	sc["map"] = "t_field_flat"
	defs.append({"id": "t_flat", "kind": "scenario", "values": sc})
	var t := TemplateTable.build(defs)
	var a := BattleSetup.create(1, BattleRules.compile(t, "t_hill"), 7)
	var b := BattleSetup.create(1, BattleRules.compile(t, "t_flat"), 7)
	assert_eq(a.rules.errors, PackedStringArray())
	assert_eq(a.rules.terrain, b.rules.terrain, "the hill paints no feature")
	var sim := BattleSim.new()
	for turn in 3:
		assert_eq(a.state_hash(), b.state_hash(), "turn %d" % turn)
		sim.execute_turn(a)
		sim.execute_turn(b)
	assert_eq(a.state_hash(), b.state_hash())
