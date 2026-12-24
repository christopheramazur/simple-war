extends GutTest
## The overworld minimap (sw-80ee): a war room frame that shows the whole
## map, and a click on it centres the overworld camera on that plot (the
## view's world position then matches the plot's centre).


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	add_child_autofree(w)
	return w


## A plot's world-pixel centre at `zoom` (the hex layout of ContextView).
func _world(p: int, width: int, zoom: float) -> Vector2:
	var s := ContextView.HEX_SIZE * zoom
	var col := p % width
	var row := p / width
	return Vector2(sqrt(3.0) * s * (col + 0.5 * (row & 1)), 1.5 * s * row)


func _click(mm: OverworldMinimap, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = at
	mm._gui_input(e)


func test_the_minimap_is_a_frame_of_the_overworld_with_the_whole_map() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var mm: OverworldMinimap = w.find_child("Minimap", true, false)
	assert_not_null(mm, "the minimap node exists")
	if mm == null:
		return
	assert_eq(mm, w._minimap)
	assert_not_null(w.layout.frames.frame("minimap"), "a war room frame holds it")
	var width: int = w.client.rules.width
	var height: int = w.client.rules.height
	assert_eq(mm._w, width, "the minimap paints the whole map")
	assert_eq(mm._h, height)
	assert_not_null(mm._tex, "terrain painted")
	# Every plot has a cell of its own on the minimap.
	for p in width * height:
		assert_eq(mm.plot_at(mm.centre_of(p)), p, "plot %d is clicked where it is drawn" % p)
	assert_eq(mm.plot_at(Vector2(-5, -5)), -1, "outside the map is no plot")


func test_a_click_on_the_minimap_centres_the_camera_on_that_plot() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var mm: OverworldMinimap = w.find_child("Minimap", true, false)
	assert_not_null(mm)
	if mm == null:
		return
	var width: int = w.client.rules.width
	var height: int = w.client.rules.height
	var target := (height - 2) * width + (width - 3)  # far from the start, not the corner
	assert_ne(w.contexts.camera_plot, target, "the camera starts elsewhere")
	_click(mm, mm.centre_of(target))
	assert_eq(w.contexts.camera_plot, target, "the overworld camera is on the clicked plot")
	assert_eq(w.contexts.followed, -1, "a click on the minimap stops following a commander")
	w._refresh()
	await get_tree().process_frame
	# The view's world position is the plot's centre: its centre in plot
	# units is (col + half a column on odd rows, row).
	var zoom: float = w.contexts.zoom
	assert_eq(w._main.overworld_centre_px(), _world(target, width, zoom), "the camera's world position")
	var grid := w._main.overworld_view_grid()
	var col := target % width
	var row := target / width
	assert_almost_eq(grid.get_center(), Vector2(col + 0.5 * (row & 1), row), Vector2(0.01, 0.01),
		"the view is centred on the plot in plot units")
	assert_true(grid.has_point(Vector2(col, row)), "the plot is in view")


func test_a_click_outside_the_map_does_not_move_the_camera() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var mm: OverworldMinimap = w.find_child("Minimap", true, false)
	assert_not_null(mm)
	if mm == null:
		return
	var before: int = w.contexts.camera_plot
	_click(mm, Vector2(-5, -5))
	assert_eq(w.contexts.camera_plot, before, "no plot under the press")


func test_own_commanders_and_the_camera_are_drawn_on_the_minimap() -> void:
	var w := _skirmish()
	await get_tree().process_frame
	var mm: OverworldMinimap = w.find_child("Minimap", true, false)
	assert_not_null(mm)
	if mm == null:
		return
	var obs: Dictionary = w._obs()
	var width: int = mm._w
	var own := 0
	for c: Dictionary in obs.get("commanders", []):
		if int(c["player"]) != int(obs.get("player", 0)):
			continue
		own += 1
		var p := int(c["plot"])
		var colour := mm._tex.get_image().get_pixel(p % width, p / width)
		assert_ne(colour, OverworldMinimap.BG, "an own commander's plot is explored and drawn")
	assert_gt(own, 0, "the player has commanders on the map")
	assert_eq(mm._view, w._main.overworld_view_grid(), "the view rectangle follows the camera")
