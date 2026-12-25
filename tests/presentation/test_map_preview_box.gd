extends GutTest
## The map preview in the skirmish setup (GDD 08 §8.5, sw-mv0m.5): the picture
## beside the map's size, sides and sites; the same room for every map; large
## maps made off the main thread.

const LARGE := "skirmish_great_cross"

var _t: TemplateTable


func before_all() -> void:
	_t = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).templates


func _box() -> MapPreviewBox:
	var b := MapPreviewBox.new()
	b.setup(_t)
	add_child_autofree(b)
	return b


func _said(b: MapPreviewBox) -> Array:
	return [b._size_line.text, b._sides_line.text, b._sites_line.text]


func test_a_small_map_is_shown_at_once_with_its_size_sides_and_sites() -> void:
	var b := _box()
	b.show_map("skirmish_mirror", 1)
	assert_false(b.busy())
	assert_eq(_said(b), ["20 × 10 hexes", "2 players", "14 sites"])
	assert_not_null(b.picture._tex, "its picture is drawn")
	assert_eq([b.picture._w, b.picture._h], [20, 10])
	assert_eq(b.picture._marks.size(), 2, "where each side's commander starts")
	assert_eq(b.picture._marks.back()[1], OverworldMinimap.FRAME, "the player's own on top, as on the minimap")
	assert_string_contains(b._sites_line.tooltip_text, "Village: ", "which kinds, on hover")


func test_every_map_gets_the_same_room() -> void:
	var b := _box()
	b.show_map("skirmish_mirror", 1)
	await wait_process_frames(2)
	var room := b.get_combined_minimum_size()
	assert_gte(room.x, MapPreviewBox.PICTURE.x)
	for id: String in ["skirmish_seeded", LARGE, "no_such_map"]:
		b.show_map(id, 1)
		await wait_process_frames(2)
		assert_eq(b.get_combined_minimum_size().y, room.y, id)


func test_new_terrain_is_offered_where_the_seed_makes_it() -> void:
	var b := _box()
	watch_signals(b)
	b.show_map("skirmish_mirror", 1)
	assert_true(b.roll.disabled)
	assert_eq(b.roll.tooltip_text, "This map is always the same.")
	b.show_map("skirmish_seeded", 1)
	assert_false(b.roll.disabled)
	b.roll.pressed.emit()
	assert_signal_emitted(b, "roll_requested")


func test_a_large_map_is_made_beside_the_game_and_shown_when_ready() -> void:
	var b := _box()
	b.show_map(LARGE, 1)
	assert_true(b.busy(), "not made on the main thread")
	assert_eq(_said(b).slice(0, 2), ["256 × 256 hexes", "Drawing the map…"], "its size is known at once")
	# Another map asked for meanwhile is shown at once, and stays shown.
	b.show_map("skirmish_mirror", 1)
	assert_eq(_said(b)[0], "20 × 10 hexes")
	await wait_until(func() -> bool: return b._job.is_empty(), 20.0)
	assert_eq(_said(b)[0], "20 × 10 hexes", "the map asked for last")
	b.show_map(LARGE, 1)
	assert_false(b.busy(), "what was made meanwhile is kept")
	assert_eq(_said(b).slice(0, 2), ["256 × 256 hexes", "4 players"])
	b.show_map(LARGE, 9)
	assert_true(b.busy(), "another seed scatters other terrain")


func test_only_the_last_maps_are_kept() -> void:
	var b := _box()
	for seed_value in range(1, MapPreviewBox.KEPT + 6):
		b.show_map("skirmish_seeded", seed_value)
	assert_eq(b._made.size(), MapPreviewBox.KEPT)
	assert_false(b.busy(), "the one shown is among them")


func test_the_box_can_go_away_while_a_map_is_being_made() -> void:
	var b := MapPreviewBox.new()
	b.setup(_t)
	add_child(b)
	b.show_map(LARGE, 1)
	assert_true(b.busy())
	b.free()
	pass_test("nothing is left writing to it")


func test_the_picture_is_not_a_map_to_click() -> void:
	var b := _box()
	b.show_map("skirmish_mirror", 1)
	b.picture.size = MapPreviewBox.PICTURE
	watch_signals(b.picture)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = b.picture.centre_of(5)
	b.picture._gui_input(e)
	assert_signal_not_emitted(b.picture, "plot_clicked")
	b.picture.clear()
	assert_null(b.picture._tex)
	assert_eq(b.picture.plot_at(Vector2(5, 5)), -1, "no map, no plots")
