extends GutTest
## Overworld tuning table (U1 E1, sw-63wt.1; draft 05 §5 B1). Pins the shipped
## numbers so a change to them is a deliberate edit of this table. The rule
## behind the commanders' numbers is checked in test_overworld_pace.gd.

const CORE := "res://data/packages/core"


func _templates() -> TemplateTable:
	var l := PackageLoader.load_dirs(PackedStringArray([CORE]))
	assert_true(l.is_valid(), "\n".join(l.errors))
	return l.templates


func test_commander_movement_sight_survey_and_claim() -> void:
	var t := _templates()
	var table := {
		"field_commander": [50, 5, 4, 1],
		"outrider": [70, 7, 5, 1],
		"siege_captain": [40, 4, 3, 1],
		"jeff_commander": [45, 4, 3, 1],
	}
	for id: String in table:
		var v := t.values_of(id)
		assert_eq([v["movement_points"], v["sight"], v["survey"], v["claim"]], table[id], id)


func test_feature_sight() -> void:
	var t := _templates()
	var table := {
		"hex_village": 3,
		"hex_frontier_town": 3,
		"hex_barracks": 2,
		"hex_depot": 2,
		"hex_mine": 1,
	}
	for id: String in table:
		assert_eq(t.values_of(id)["sight"], table[id], "%s sight" % id)


## A caravan keeps up with the field commander it feeds. Only the great cross
## overrides it.
func test_convoy_movement() -> void:
	var t := _templates()
	assert_eq(t.values_of("band_caravan")["movement_points"], t.values_of("field_commander")["movement_points"])
	for map in ["test_vale", "skirmish_mirror", "angelfall_frontier"]:
		assert_false(t.values_of(map).has("convoy_movement"), "%s uses the caravan's own" % map)
	assert_eq(t.values_of("skirmish_great_cross")["convoy_movement"], 60)
	assert_eq(OverworldRules.DEFAULT_CONVOY_MOVEMENT, 30, "code default convoy movement")


func test_ground() -> void:
	var t := _templates()
	assert_eq(t.values_of("hex_road")["move_cost"], -3, "a road hex costs 7 where open ground costs 10")
	assert_eq(t.values_of("hex_hills")["vantage"], 1, "a hex of sight for the climb")
