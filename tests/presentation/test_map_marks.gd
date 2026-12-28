extends GutTest
## The map-mark colours (data/ui/map_marks.json, MapMarks): every key the
## war room draws with loads from the table, a table value is what is drawn,
## and the alpha scale a fade passes multiplies the table's alpha.


func _table() -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(MapMarks.PATH))
	assert_true(d is Dictionary, "%s parses" % MapMarks.PATH)
	return d if d is Dictionary else {}


func test_every_mark_colour_is_in_the_table() -> void:
	var table := _table()
	for k: String in MapMarks.DEFAULTS:
		assert_true(table.has(k), "%s is in %s" % [k, MapMarks.PATH])


func test_the_table_has_no_mark_the_code_does_not_know() -> void:
	for k: String in _table():
		if k.begins_with("_"):
			continue
		assert_true(MapMarks.DEFAULTS.has(k), "%s has a shipped value" % k)


func test_a_table_value_is_the_colour_drawn() -> void:
	MapMarks.forget()
	var c := MapMarks.color("ally")
	assert_eq(c.to_html(false), String(_table()["ally"]), "ally is drawn as the table says")
	assert_almost_eq(MapMarks.color("range.ring").a, 0.6, 0.001, "an alpha in the table is kept")


func test_the_alpha_scale_multiplies_the_table_alpha() -> void:
	MapMarks.forget()
	assert_almost_eq(MapMarks.color("lob.shadow", 0.5).a, 0.175, 0.001, "0.35 times 0.5")
	assert_almost_eq(MapMarks.color("ally", 0.25).a, 0.25, 0.001, "a solid mark takes the scale as its alpha")


func test_a_key_not_in_the_table_is_magenta() -> void:
	assert_eq(MapMarks.color("no_such_mark"), Color.MAGENTA, "visible, so a typo shows")


func test_forget_reads_the_table_again() -> void:
	MapMarks.color("ally")
	MapMarks.forget()
	assert_true(MapMarks._colors.is_empty(), "the cache is dropped")
	assert_eq(MapMarks.color("ally").to_html(false), String(_table()["ally"]), "and read again")
