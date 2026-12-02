extends GutTest
## Height in the battle view (Creature Arena 05 §6.1, sw-l1su.31): BattleHeight
## reads the sim's height layer and gives the view its shading, contours,
## cliff faces, shadows and unit lift. Flat battles draw nothing new.

## The arena field (24 by 16): a level 1 plateau at x 8..15, y 6..11, and a
## level 2 peak at x 11..12, y 8..9 (arena_field, data/packages/arena).
static func _arena_rules() -> BattleRules:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return BattleRules.compile(l.templates, "arena_format_2v2", l.data_hash)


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


func test_arena_field_has_levels_and_lift() -> void:
	var r := _arena_rules()
	assert_true(BattleHeight.active(r))
	assert_eq(BattleHeight.level(r, 12, 9), 2, "the peak")
	assert_eq(BattleHeight.level(r, 9, 7), 1, "the plateau")
	assert_eq(BattleHeight.level(r, 0, 0), 0, "the base")
	assert_eq(BattleHeight.level(r, 99, 99), 0, "off the map is flat")
	assert_eq(BattleHeight.level_at_m(r, Vector2(12.5, 9.5)), 2, "a metre point reads its cell")
	assert_eq(BattleHeight.lift_px(0), 0.0)
	assert_eq(BattleHeight.lift_px(2), 16.0, "8 px a level (05 §6.1)")


func test_shading_lightens_raised_cells_and_darkens_the_base() -> void:
	var r := _arena_rules()
	var img := BattleHeight.shade_image(r)
	assert_almost_eq(img.get_pixel(12, 9).a, 0.16, 0.01, "level 2: 8% a level, white")
	assert_almost_eq(img.get_pixel(9, 7).a, 0.08, 0.01, "level 1")
	assert_almost_eq(img.get_pixel(0, 0).a, BattleHeight.BASE_DARKEN, 0.01, "base is darker once the map rises")
	assert_eq(img.get_pixel(12, 9).r, 1.0, "the wash is white")
	assert_eq(img.get_pixel(0, 0).r, 0.0, "the base wash is black")


func test_contours_sit_on_the_higher_side_of_each_level_edge() -> void:
	var r := _arena_rules()
	var seg := BattleHeight.contour_segments(r)
	assert_eq(seg.size() % 2, 0, "pairs of points")
	# The peak (11, 8) against the plateau (10, 8): its west side, on the peak's cell.
	assert_true(_has_segment(seg, Vector2(11, 8), Vector2(11, 9)), "peak's west edge")
	# The plateau (8, 6) against the base (7, 6): the plateau's west side.
	assert_true(_has_segment(seg, Vector2(8, 6), Vector2(8, 7)), "plateau's west edge")
	# Two plateau cells side by side at the same level: no line between them.
	assert_false(_has_segment(seg, Vector2(9, 6), Vector2(9, 7)), "no line on a flat step")


func test_cliff_faces_hang_on_a_drop_to_the_south() -> void:
	var r := _arena_rules()
	var faces := BattleHeight.cliff_faces(r)
	# The peak's south edge meets the plateau at (11, 10): a drop of 1 level.
	assert_true(_has_face(faces, 11, 10, 1), "level 2 peak drops to level 1 at y 10")
	# The peak's north edge (y 8) is a rise from the plateau, not a drop to the south.
	assert_false(_has_face(faces, 11, 8, 1), "no face where the ground rises")


func test_shadows_fall_down_and_right_and_never_on_a_higher_cell() -> void:
	var r := _arena_rules()
	var img := BattleHeight.shadow_image(r)
	assert_almost_eq(img.get_pixel(13, 10).a, BattleHeight.SHADOW_ALPHA, 0.01, "the peak's shadow on the plateau, one cell down-right")
	assert_almost_eq(img.get_pixel(16, 12).a, BattleHeight.SHADOW_ALPHA, 0.01, "the plateau's shadow on the base")
	assert_eq(img.get_pixel(12, 9).a, 0.0, "the peak is not shaded by itself")
	assert_eq(img.get_pixel(9, 7).a, 0.0, "a plateau cell with no higher cell up-left is in the light")
	assert_eq(img.get_pixel(0, 0).a, 0.0, "open ground in the light")


func test_level_labels_cover_every_raised_cell() -> void:
	var r := _arena_rules()
	var cells := BattleHeight.raised_cells(r)
	var peaks := 0
	for c: Dictionary in cells:
		if int(c["level"]) == 2:
			peaks += 1
	assert_eq(peaks, 4, "the 2 by 2 peak")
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
