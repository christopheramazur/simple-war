extends GutTest
## The element chart grid's helper (ElementChartEdit, sw-4upn.14): cell reads
## and writes on a chart's values, and that the shipped arena chart still
## previews clean after a grid-style edit.

const ARENA := "res://data/packages/arena"


## The `values` of a chart definition text, parsed as PackageEditor parses it.
func _values(text: String) -> Dictionary:
	var j := JSON.new()
	assert_eq(j.parse(text), OK, "test text is JSON")
	return (j.data as Dictionary)["values"]


func test_cell_reads_the_entry_or_neutral() -> void:
	var v := {"rows": [{"attack": "fire", "against": {"water": 50}}]}
	assert_eq(ElementChartEdit.cell(v, "fire", "water"), 50)
	assert_eq(ElementChartEdit.cell(v, "fire", "earth"), 100, "unnamed defender is neutral")
	assert_eq(ElementChartEdit.cell(v, "ice", "water"), 100, "attacker without a row is neutral")


func test_set_cell_writes_and_drops_neutral() -> void:
	var v := {"rows": [{"attack": "fire", "against": {"water": 50}}]}
	assert_eq(ElementChartEdit.set_cell(v, "fire", "earth", 200), "")
	assert_eq(ElementChartEdit.cell(v, "fire", "earth"), 200)
	assert_eq(ElementChartEdit.set_cell(v, "fire", "water", 100), "")
	assert_false((v["rows"][0]["against"] as Dictionary).has("water"), "neutral drops the entry")
	assert_eq(ElementChartEdit.cell(v, "fire", "water"), 100)


func test_new_attacker_gets_a_row() -> void:
	var v := {"rows": []}
	assert_eq(ElementChartEdit.set_cell(v, "ice", "fire", 200), "")
	assert_eq((v["rows"] as Array).size(), 1)
	assert_eq(ElementChartEdit.cell(v, "ice", "fire"), 200)


func test_refused_edits_change_nothing() -> void:
	var v := {"rows": [{"attack": "fire", "against": {"water": 50}}]}
	var before := v.duplicate(true)
	assert_ne(ElementChartEdit.set_cell(v, "fire", "water", 75), "", "75 is not a chart value")
	assert_eq(v, before)
	assert_ne(ElementChartEdit.set_cell({}, "fire", "water", 200), "", "no rows list")
	assert_eq(ElementChartEdit.cell({}, "fire", "water"), 100)


func test_grid_edit_of_the_shipped_chart_adds_no_error() -> void:
	var model := PackageEditor.open(ARENA)
	var text := model.definition_text("arena_chart")
	assert_ne(text, "", "the shipped chart is in the package")
	# The arena package alone has load errors of its own (its parent templates
	# live in core), so the test compares against that baseline instead of
	# expecting a clean preview.
	var baseline := model.preview("arena_chart", text)
	var values := _values(text)
	var attackers: Array[String] = []
	for r: Variant in values.get("rows", []):
		attackers.append(str((r as Dictionary).get("attack", "")))
	var attack := ""
	var defend := ""
	for a in attackers:
		for d in attackers:
			if a != d and ElementChartEdit.cell(values, a, d) == 100 and attack.is_empty():
				attack = a
				defend = d
	assert_false(attack.is_empty(), "the shipped chart has a neutral pair")
	# A neutral cell set to 200 only adds a strong entry, so the schema's
	# rules still hold; the edit must add no error, and the number must stay
	# an int through the text round trip.
	assert_eq(ElementChartEdit.set_cell(values, attack, defend, 200), "")
	var def: Dictionary = JSON.parse_string(text)
	def["values"] = values
	var edited := JSON.stringify(def, "\t")
	assert_eq(model.preview("arena_chart", edited), baseline, "a grid edit adds no error")

