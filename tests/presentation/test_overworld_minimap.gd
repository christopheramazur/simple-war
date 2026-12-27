extends GutTest
## The overworld minimap (sw-80ee): a war room frame that shows the whole
## map, and a click on it centres the overworld camera on that plot (the
## view's world position then matches the plot's centre).


func _skirmish() -> WarRoom:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 3)
	add_child_autofree(w)
	return w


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
	# The plot is in the middle of the view, whose centre in plot units is
	# (col + half a column on odd rows, row).
	assert_almost_eq(w._main.hex_camera.spot(target), w._main.size / 2.0, Vector2(0.01, 0.01), "the camera is over the plot")
	var grid := w._main.hex_camera.grid_rect()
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
	assert_eq(mm._view, w._main.hex_camera.grid_rect(), "the view rectangle follows the camera")
	w._main.pan_camera(Vector2(150, 90))
	assert_eq(mm._view, w._main.hex_camera.grid_rect(), "also when the player pans")


## What an observation knows of a hex shows on the minimap: made out from afar
## is dimmer than explored, and a change within the turn is painted.
func test_the_minimap_paints_what_changed() -> void:
	var mm: OverworldMinimap = autofree(OverworldMinimap.new())
	var board := HexBoard.new()
	board.feature_info = {"hex_plains": HexBoard.info("hex_plains", {"layer": "ground"})}
	var here := {"features": [{"id": 1, "tmpl": 0, "owner": 0}], "visible": true, "turn": 1}
	var there := {"features": [{"id": 2, "tmpl": 0, "owner": -1}], "turn": 0}
	var obs := {"width": 3, "height": 1, "player": 1, "perspective": "1", "plots": {0: here}, "surveyed": {1: there}}
	board.sync(obs, PackedStringArray(["hex_plains"]))
	mm.show_overworld(obs, board, Rect2())
	var seen := mm._img.get_pixel(0, 0)
	assert_lt(mm._img.get_pixel(1, 0).get_luminance(), seen.get_luminance())
	assert_almost_eq(mm._img.get_pixel(2, 0).get_luminance(), OverworldMinimap.BG.get_luminance(), 0.01, "unknown")
	var taken := here.duplicate()
	taken["features"] = [{"id": 1, "tmpl": 0, "owner": 2}]
	var next := obs.duplicate()
	next["plots"] = {0: taken}
	next["contacts"] = [{"kind": "commander", "id": 5, "player": 2, "tmpl": 0, "plot": 1, "turn": 1}]
	board.sync(next, PackedStringArray(["hex_plains"]))
	mm.show_overworld(next, board, Rect2())
	assert_ne(mm._img.get_pixel(0, 0), seen, "the site changed hands within the turn")
	assert_eq(mm._marks.size(), 1)
	assert_true(mm._marks[0][2], "where a force was last seen is a hollow mark")


## Each observation of a 4x2 map: plots seen, remembered, surveyed or not
## known, a site changing hands, a plot falling back to surveyed.
func _turns() -> Array:
	var site := func(owner: int) -> Array: return [{"id": 1, "tmpl": 0, "owner": owner}]
	var a := {"width": 4, "height": 2, "player": 1, "perspective": "1",
		"plots": {0: {"features": site.call(0), "visible": true, "turn": 1}, 1: {"features": [], "visible": true, "turn": 1},
			5: {"features": site.call(1), "visible": false, "turn": 0}},
		"surveyed": {2: {"features": [], "turn": 0}, 6: {"features": site.call(2), "turn": 0}}}
	var b: Dictionary = a.duplicate(true)  # a fresh copy: nothing changed
	var c: Dictionary = b.duplicate(true)
	c["plots"][0]["features"] = site.call(2)  # taken
	c["plots"][1]["visible"] = false  # out of sight
	c["plots"].erase(5)  # only surveyed now
	c["surveyed"][5] = {"features": site.call(1), "turn": 0}
	c["surveyed"].erase(6)  # forgotten
	c["plots"][7] = {"features": [], "visible": true, "turn": 2}
	var d: Dictionary = c.duplicate(true)
	d["plots"].erase(0)
	return [a, b, c, d]


func _board(obs: Dictionary) -> HexBoard:
	var board: HexBoard = autofree(HexBoard.new())
	board.feature_info = {"hex_plains": HexBoard.info("hex_plains", {"layer": "ground"})}
	board.sync(obs, PackedStringArray(["hex_plains"]))
	return board


func test_painting_turn_by_turn_matches_a_fresh_paint() -> void:
	# The minimap repaints only plots whose look changed (sw-iqz6.13); after
	# every turn its image is the one a new minimap paints from scratch.
	var kept: OverworldMinimap = autofree(OverworldMinimap.new())
	for obs: Dictionary in _turns():
		var board := _board(obs)
		kept.show_overworld(obs, board, Rect2())
		var fresh: OverworldMinimap = autofree(OverworldMinimap.new())
		fresh.show_overworld(obs, board, Rect2())
		assert_eq(kept._img.get_data(), fresh._img.get_data(), "same image as a fresh paint")
