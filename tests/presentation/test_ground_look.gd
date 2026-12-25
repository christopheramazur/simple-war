extends GutTest
## The look table (data/ui/terrain_look.json, GroundLook) and the shaders that
## paint from it (ground.gdshaderinc) must mean the same by a pattern, and what
## is packed into a texel must come back out of it.

const SHADER := "res://src/presentation/art/ground.gdshaderinc"


func test_the_shader_numbers_the_patterns_as_the_table_does() -> void:
	var src := FileAccess.get_file_as_string(SHADER)
	for i in GroundLook.PATTERNS.size():
		assert_string_contains(src, "const int %s = %d;" % [GroundLook.PATTERNS[i].to_upper(), i])


func test_every_look_in_the_table_can_be_painted() -> void:
	for id: String in GroundLook.table():
		if id.begins_with("_"):
			continue
		var look: Dictionary = GroundLook.table()[id]
		if look.has("glyph"):
			continue
		assert_true(Color.html_is_valid(String(look["color"])), "%s: a colour" % id)
		assert_between(float(look.get("rough", 0.4)), 0.0, 1.0, "%s: rough" % id)
		assert_has(Array(GroundLook.PATTERNS), String(look.get("pattern", "plain")), "%s: a pattern the shaders draw" % id)


## A texel read back as the shader does (pattern_of, hard_of, rough_of).
func test_a_look_survives_the_texel() -> void:
	for id: String in ["open", "forest", "wall", "water", "hex_mountain", "hex_wastes"]:
		var look: Dictionary = GroundLook.table()[id]
		var t := GroundLook.pack(id, Color.MAGENTA)
		var bits := t.a8 - 128
		assert_gte(bits, 0, "%s is ground at all" % id)
		assert_eq(GroundLook.PATTERNS[(bits >> 3) & 7], String(look.get("pattern", "plain")), "%s: pattern" % id)
		assert_eq((bits & 64) != 0, bool(look.get("hard", false)), "%s: edge" % id)
		assert_almost_eq((bits & 7) / GroundLook.ROUGH_STEPS, float(look["rough"]), 0.5 / GroundLook.ROUGH_STEPS + 0.001, "%s: roughness" % id)
		assert_eq(Color(t, 1.0).to_html(false), String(look["color"]), "%s: colour" % id)


func test_a_feature_not_in_the_table_keeps_its_package_colour() -> void:
	var t := GroundLook.pack("no_such_feature", Color("123456"), true)
	assert_eq(Color(t, 1.0).to_html(false), "123456")
	assert_true(((t.a8 - 128) & 64) != 0, "hard, since it blocks movement")
