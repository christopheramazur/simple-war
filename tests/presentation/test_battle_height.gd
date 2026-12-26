extends GutTest
## Height in the battle view (Creature Arena 05 §6.1, sw-l1su.31): BattleHeight
## reads the sim's height layer and gives the view its shading, contours,
## cliff faces and shadows. Flat battles draw nothing new. A unit is never
## lifted for its level (sw-iqz6.9): the level shows as a pennant.

## The arena grove (60 by 40; the formats' map from sw-af71 until the vale,
## sw-l1su.57): a level 1 plateau at x 24..35, y 14..25, and a level 2 peak at
## x 28..31, y 18..21 (arena_grove, data/packages/arena). The double format
## played on it, so these checks keep their small, known field.
static func _arena_rules() -> BattleRules:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	var defs := l.defs.duplicate(true)
	var sc: Dictionary = l.templates.values_of("arena_format_2v2").duplicate(true)
	sc["map"] = "arena_grove"
	defs.append({"id": "t_grove_2v2", "kind": "scenario", "values": sc})
	return BattleRules.compile(TemplateTable.build(defs), "t_grove_2v2", l.data_hash)


static func _flat_rules() -> BattleRules:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)


func test_flat_battles_show_no_height() -> void:
	var r := _flat_rules()
	assert_false(BattleHeight.active(r), "core battles have no height layer")
	assert_eq(BattleHeight.contour_segments(r).size(), 0)
	assert_eq(BattleHeight.cliff_faces(r).size(), 0)
	assert_eq(BattleHeight.raised_cells(r).size(), 0)
	var img := BattleHeight.shade_image(r)
	assert_eq(img.get_pixel(0, 0).a, 0.0, "no wash on flat ground")
	assert_eq(BattleHeight.shadow_image(r).get_pixel(0, 0).a, 0.0, "no shadow on flat ground")
	assert_false(BattleHeight.active(null), "a missing rules object is flat")


func test_feet_stay_on_the_cell_at_every_ground_level() -> void:
	# sw-iqz6.9: a creature on the peak, on the plateau and on the base stands
	# on its own cell. Placement takes no level, so no level can lift it.
	var r := _arena_rules()
	var sz := ContextView._unit_px(12.0, 2.6)
	var grounds := [[Vector2(29.5, 19.5), 2], [Vector2(25.5, 15.5), 1], [Vector2(0.5, 0.5), 0]]
	for g: Array in grounds:
		var p: Vector2 = g[0]
		assert_eq(BattleHeight.level_at_m(r, p), int(g[1]), "the ground under %s" % p)
		var cell := p * 12.0
		var still := ContextView.still_rect(cell, sz, Vector2(8, 16))
		assert_almost_eq(still.end.y, cell.y, 1.0, "still feet on the cell at level %s" % g[1])


func test_arena_field_has_levels() -> void:
	var r := _arena_rules()
	assert_true(BattleHeight.active(r))
	assert_eq(BattleHeight.level(r, 29, 19), 2, "the peak")
	assert_eq(BattleHeight.level(r, 25, 15), 1, "the plateau")
	assert_eq(BattleHeight.level(r, 0, 0), 0, "the base")
	assert_eq(BattleHeight.level(r, 99, 99), 0, "off the map is flat")
	assert_eq(BattleHeight.level_at_m(r, Vector2(29.5, 19.5)), 2, "a metre point reads its cell")


func test_shading_lightens_raised_cells_and_darkens_the_base() -> void:
	var r := _arena_rules()
	var img := BattleHeight.shade_image(r)
	assert_almost_eq(img.get_pixel(29, 19).a, 0.16, 0.01, "level 2: 8% a level, white")
	assert_almost_eq(img.get_pixel(25, 15).a, 0.08, 0.01, "level 1")
	assert_almost_eq(img.get_pixel(0, 0).a, BattleHeight.BASE_DARKEN, 0.01, "base is darker once the map rises")
	assert_eq(img.get_pixel(29, 19).r, 1.0, "the wash is white")
	assert_eq(img.get_pixel(0, 0).r, 0.0, "the base wash is black")


func test_contours_sit_on_the_higher_side_of_each_level_edge() -> void:
	var r := _arena_rules()
	var seg := BattleHeight.contour_segments(r)
	assert_eq(seg.size() % 2, 0, "pairs of points")
	# The peak (28, 18) against the plateau (27, 18): its west side, on the peak's cell.
	assert_true(_has_segment(seg, Vector2(28, 18), Vector2(28, 19)), "peak's west edge")
	# The plateau (24, 14) against the base (23, 14): the plateau's west side.
	assert_true(_has_segment(seg, Vector2(24, 14), Vector2(24, 15)), "plateau's west edge")
	# Two plateau cells side by side at the same level: no line between them.
	assert_false(_has_segment(seg, Vector2(25, 14), Vector2(25, 15)), "no line on a flat step")


func test_cliff_faces_hang_on_a_drop_to_the_south() -> void:
	var r := _arena_rules()
	var faces := BattleHeight.cliff_faces(r)
	# The peak's south edge meets the plateau at (28, 22): a drop of 1 level.
	assert_true(_has_face(faces, 28, 22, 1), "level 2 peak drops to level 1 at y 22")
	# The peak's north edge (y 18) is a rise from the plateau, not a drop to the south.
	assert_false(_has_face(faces, 28, 18, 1), "no face where the ground rises")


func test_shadows_fall_down_and_right_and_never_on_a_higher_cell() -> void:
	var r := _arena_rules()
	var img := BattleHeight.shadow_image(r)
	assert_almost_eq(img.get_pixel(32, 22).a, BattleHeight.SHADOW_ALPHA, 0.01, "the peak's shadow on the plateau, one cell down-right")
	assert_almost_eq(img.get_pixel(36, 26).a, BattleHeight.SHADOW_ALPHA, 0.01, "the plateau's shadow on the base")
	assert_eq(img.get_pixel(29, 19).a, 0.0, "the peak is not shaded by itself")
	assert_eq(img.get_pixel(25, 15).a, 0.0, "a plateau cell with no higher cell up-left is in the light")
	assert_eq(img.get_pixel(0, 0).a, 0.0, "open ground in the light")


func test_level_labels_cover_every_raised_cell() -> void:
	var r := _arena_rules()
	var cells := BattleHeight.raised_cells(r)
	var peaks := 0
	for c: Dictionary in cells:
		if int(c["level"]) == 2:
			peaks += 1
	assert_eq(peaks, 16, "the 4 by 4 peak")
	assert_true(cells.size() > peaks, "the plateau is labelled too")


func _has_segment(seg: PackedVector2Array, a: Vector2, b: Vector2) -> bool:
	for i in range(0, seg.size(), 2):
		if (seg[i] == a and seg[i + 1] == b) or (seg[i] == b and seg[i + 1] == a):
			return true
	return false


func _has_face(faces: Array, x: int, y: int, drop: int) -> bool:
	for f: Dictionary in faces:
		if int(f["x"]) == x and int(f["y"]) == y and int(f["drop"]) == drop:
			return true
	return false
