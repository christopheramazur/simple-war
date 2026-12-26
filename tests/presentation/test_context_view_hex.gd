extends GutTest
## ContextView's hex view (sw-63wt.5, GDD 04 §4.8): plot_at and feature_at
## at the floor, default and ceiling zooms, the layout cache and the zoom
## constants.

const NAMES := ["hex_plains", "hex_road", "hex_village", "hex_depot", "hex_mine", "hex_forest"]
const VALUES := {
	"hex_plains": {"layer": "ground", "draw_order": 0, "color": "5d6b4c", "name": "Plains"},
	"hex_forest": {"layer": "ground", "draw_order": 2, "color": "3f5a40", "name": "Forest"},
	"hex_road": {"layer": "path", "color": "8b8476", "name": "Road"},
	"hex_village": {"layout_priority": 3, "color": "b9a46a", "name": "Village"},
	"hex_depot": {"layout_priority": 2, "color": "8f8a6c", "name": "Supply depot",
		"produces": [{"squad": "x", "turns": 2}]},
	"hex_mine": {"layout_priority": 2, "color": "6f6a64", "name": "Mine"},
}
const W := 4
const H := 3
const VIEW := Vector2(900, 700)
## Plot 5 (col 1, row 1): three sites. Plot 6: a village on a road running
## east into plot 7. Plot 9: forest over plains, no sites.
const THREE := 5
const ROADED := 6


func _plots() -> Dictionary:
	var plots := {}
	var fid := 100
	for p in W * H:
		plots[p] = {"visible": true, "turn": 0, "features": [{"id": fid, "tmpl": 0, "owner": 0}]}
		fid += 1
	var f5: Array = plots[THREE]["features"]
	f5.append({"id": 51, "tmpl": 4, "owner": 0})
	f5.append({"id": 52, "tmpl": 2, "owner": 1})
	f5.append({"id": 53, "tmpl": 3, "owner": 1})
	(plots[ROADED]["features"] as Array).append_array([{"id": 61, "tmpl": 1, "owner": 0}, {"id": 62, "tmpl": 2, "owner": 2}])
	(plots[7]["features"] as Array).append({"id": 71, "tmpl": 1, "owner": 0})
	(plots[9]["features"] as Array).append({"id": 91, "tmpl": 5, "owner": 0})
	return plots


func _info() -> Dictionary:
	var out := {}
	for id: String in VALUES:
		out[id] = HexBoard.info(id, VALUES[id])
	return out


func _view(zoom: float, obs: Dictionary = {}, layout: Dictionary = {}) -> ContextView:
	var v: ContextView = autofree(ContextView.new())
	v.size = VIEW
	v.hex_board.feature_info = _info()
	v.hex_board.layout_at = layout
	var ctx := ViewContexts.new(1)
	ctx.camera_plot = THREE
	ctx.zoom = zoom
	if obs.is_empty():
		obs = {"width": W, "height": H, "plots": _plots()}
	v.show_overworld(obs, PackedStringArray(NAMES), ctx)
	return v


## A plot's centre on screen (the camera's plot sits at the view's centre).
func _at(p: int, zoom: float) -> Vector2:
	return VIEW / 2.0 + _raw(p, zoom) - _raw(THREE, zoom)


func _raw(p: int, zoom: float) -> Vector2:
	var s := HexCamera.HEX_SIZE * zoom
	var col := p % W
	var row := p / W
	return Vector2(sqrt(3.0) * s * (col + 0.5 * (row & 1)), 1.5 * s * row)


## Where a site of plot p is drawn: HexLayout's point, scaled.
func _site(p: int, zoom: float, sites: Array, roads: PackedInt32Array, i: int) -> Vector2:
	var lay := HexLayout.compute(sites, roads)
	return _at(p, zoom) + Vector2(lay["points"][i]) * (HexCamera.HEX_SIZE * zoom / 1000.0)


func test_plot_at_three_zooms() -> void:
	for z: float in [ViewContexts.ZOOM_MIN, ViewContexts.ZOOM_DEFAULT, ViewContexts.ZOOM_MAX]:
		var v := _view(z)
		for p in W * H:
			var c := _at(p, z)
			if Rect2(Vector2.ZERO, VIEW).has_point(c):
				assert_eq(v.plot_at(c), p, "zoom %s: centre of plot %d" % [z, p])
		var s := HexCamera.HEX_SIZE * z
		assert_eq(v.plot_at(_at(THREE, z) + Vector2(s * 0.8, 0)), THREE, "zoom %s: inside near the east side" % z)
		assert_eq(v.plot_at(_at(THREE, z) + Vector2(s * 0.9, 0)), THREE + 1, "zoom %s: past the east side" % z)


func test_feature_at_three_sites() -> void:
	# Slot order: village (priority 3) first, then depot and mine (2, by ID).
	var sites := [{"id": "hex_mine", "priority": 2}, {"id": "hex_village", "priority": 3}, {"id": "hex_depot", "priority": 2}]
	for z: float in [ViewContexts.ZOOM_DEFAULT, ViewContexts.ZOOM_MAX]:
		var v := _view(z)
		assert_eq(v.feature_at(_site(THREE, z, sites, PackedInt32Array(), 0)), 51, "zoom %s: the mine" % z)
		assert_eq(v.feature_at(_site(THREE, z, sites, PackedInt32Array(), 1)), 52, "zoom %s: the village" % z)
		assert_eq(v.feature_at(_site(THREE, z, sites, PackedInt32Array(), 2)), 53, "zoom %s: the depot" % z)
		var s := HexCamera.HEX_SIZE * z
		assert_eq(v.feature_at(_at(THREE, z) + Vector2(0, s * 0.62)), -1, "zoom %s: the lane is open ground" % z)
		assert_eq(v.feature_at(_at(9, z)), -1, "zoom %s: ground only" % z)
	# Floor zoom (s = 16, below the glyph band): one glyph per hex, its first site.
	var lo := _view(ViewContexts.ZOOM_MIN)
	assert_eq(lo.feature_at(_at(THREE, ViewContexts.ZOOM_MIN)), 52, "glyph: the first site (village)")
	assert_eq(lo.feature_at(_at(THREE, ViewContexts.ZOOM_MIN) + Vector2(0, 10)), -1, "outside the glyph")
	assert_eq(lo.feature_at(_at(9, ViewContexts.ZOOM_MIN)), -1, "no glyph on a ground-only hex")


func test_village_on_a_road_stands_off_it() -> void:
	var sites := [{"id": "hex_village", "priority": 3}]
	var roads := PackedInt32Array([0])  # east, into plot 7
	for z: float in [ViewContexts.ZOOM_DEFAULT, ViewContexts.ZOOM_MAX]:
		var v := _view(z)
		var at := _site(ROADED, z, sites, roads, 0)
		assert_eq(v.feature_at(at), 62, "zoom %s: the village where HexLayout put it" % z)
		assert_eq(v.feature_at(_at(ROADED, z)), -1, "zoom %s: the road through the centre is not a site" % z)
		assert_true(at.distance_to(_at(ROADED, z)) > 0.25 * HexCamera.HEX_SIZE * z, "offset off the road")


## Map layout points (sw-63wt.14): a known site with an `at` on its plot is
## drawn there, as the map editor draws it; a site without one keeps its slot.
func test_layout_point_places_a_known_site() -> void:
	var z := ViewContexts.ZOOM_DEFAULT
	var at := Vector2i(-400, 150)
	var pinned := {THREE: {2: at}}  # tmpl 2 = hex_village
	var v := _view(z, {}, pinned)
	var s := HexCamera.HEX_SIZE * z / 1000.0
	assert_eq(v.feature_at(_at(THREE, z) + Vector2(at) * s), 52, "the village at its layout point")
	# Input order is mine, village, depot: the village is point 1.
	var lay: Dictionary = v.hex_board.layouts[THREE]["lay"]
	assert_eq(lay["points"][1], Vector2i(at), "HexLayout takes the point as given")
	assert_eq(v.feature_at(_at(THREE, z) + Vector2(lay["points"][0]) * s), 51, "the mine keeps its slot and stays a site")


func test_layout_point_change_lays_the_hex_out_again() -> void:
	var z := ViewContexts.ZOOM_DEFAULT
	var obs := {"width": W, "height": H, "plots": _plots()}
	var v := _view(z, obs)
	var before: Vector2i = v.hex_board.layouts[THREE]["lay"]["points"][1]
	v.hex_board.layout_at = {THREE: {2: Vector2i(-400, 150)}}
	var ctx := ViewContexts.new(1)
	ctx.camera_plot = THREE
	v.show_overworld(obs, PackedStringArray(NAMES), ctx)
	assert_eq(v.hex_board.layouts[THREE]["lay"]["points"][1], Vector2i(-400, 150), "the new point is used")
	assert_ne(before, Vector2i(-400, 150))


func test_off_view_and_unknown() -> void:
	var v := _view(1.0)
	assert_eq(v.plot_at(Vector2(-5000, -5000)), -1)
	assert_eq(v.feature_at(Vector2(-5000, -5000)), -1)
	var plots := _plots()
	plots.erase(THREE)  # fogged: nothing known there
	var fog := _view(1.0, {"width": W, "height": H, "plots": plots})
	assert_eq(fog.feature_at(_at(THREE, 1.0)), -1, "an unknown hex has no sites")


func test_layout_cache_keeps_unchanged_plots_and_redoes_changed_ones() -> void:
	var obs := {"width": W, "height": H, "plots": _plots()}
	var v := _view(1.0, obs)
	var before: Dictionary = v.hex_board.layouts[THREE]
	var road_before: Dictionary = v.hex_board.layouts[ROADED]
	var ctx := ViewContexts.new(1)
	ctx.camera_plot = THREE
	# A new observation: plot 7 loses its road (fog or capture), plot 5 only
	# changes owner.
	var plots := _plots()
	(plots[7]["features"] as Array).resize(1)
	(plots[THREE]["features"] as Array)[2]["owner"] = 2
	v.show_overworld({"width": W, "height": H, "plots": plots}, PackedStringArray(NAMES), ctx)
	assert_true(is_same(v.hex_board.layouts[THREE], before), "an owner change keeps the layout")
	assert_false(is_same(v.hex_board.layouts[ROADED], road_before), "a neighbour's road change lays the hex out again")
	assert_eq(int(v.hex_board.layouts[ROADED]["lay"]["open"]), -1, "no road side left")


func test_ground_by_draw_order_and_paths() -> void:
	var v := _view(1.0)
	assert_eq(int(v.hex_board.layouts[9]["ground"]), 5, "forest (draw_order 2) over plains")
	assert_eq(int(v.hex_board.layouts[THREE]["ground"]), 0)
	var paths: Array = v.hex_board.layouts[ROADED]["paths"]
	assert_eq(paths.size(), 1)
	assert_eq(Array(paths[0][1]), [0], "the road strip runs east")


func test_zoom_constants() -> void:
	assert_eq(HexCamera.HEX_SIZE, 64.0)
	assert_eq(ViewContexts.ZOOM_MIN, 0.25)
	assert_eq(ViewContexts.ZOOM_MAX, 3.0)
	assert_eq(ViewContexts.ZOOM_ENTER, 2.5)


## Hit-test priority (sw-63wt.7): a mover token under the cursor wins over a
## site (pick_at gives -1, so the war room selects the mover by its hex); a
## site wins over open ground.
func test_pick_at_prefers_a_mover_token_over_a_site() -> void:
	var z := ViewContexts.ZOOM_DEFAULT
	var sites := [{"id": "hex_mine", "priority": 2}, {"id": "hex_village", "priority": 3}, {"id": "hex_depot", "priority": 2}]
	var obs := {"width": W, "height": H, "plots": _plots(), "commanders": [{"id": 7, "player": 1, "plot": THREE, "engagement": -1}]}
	var v := _view(z, obs)
	var village := _site(THREE, z, sites, PackedInt32Array(), 1)
	assert_eq(v.pick_at(village), 52, "a site away from the lane is picked")
	var token := _at(THREE, z) + Vector2(v.hex_board.place("commander", 7)["at"]) * (HexCamera.HEX_SIZE * z / 1000.0)
	assert_true(v.mover_at(token), "the commander stands in its lane")
	assert_eq(v.pick_at(token), -1, "the token wins over anything under it")
	assert_false(v.mover_at(village))
	assert_eq(v.pick_at(_at(9, z)), -1, "open ground picks no site")


## The words over the map (LabelQueue): a place's name, a commander's, what a
## route costs and how a battle goes never lie on each other, on a token or a
## site, or under a panel.
func test_words_over_the_map_keep_clear() -> void:
	var obs := {"width": W, "height": H, "player": 1, "plots": _plots(),
		"names": {"places": {THREE: "Millwick", ROADED: "Coldstead", 9: "Larkbourne", 2: "Oakbridge"}, "commanders": {7: "Dlamini", 8: "Salter"}},
		"commanders": [{"id": 7, "player": 1, "plot": THREE, "army": [], "engagement": 3}, {"id": 8, "player": 2, "plot": THREE, "engagement": 3}],
		"battles": [{"engagement": 3, "plot": THREE}]}
	var v := ContextView.new()
	v.size = VIEW
	v.hex_board.feature_info = _info()
	add_child_autofree(v)
	var ctx := ViewContexts.new(1)
	ctx.camera_plot = THREE
	v._hover_plot = ROADED
	v.show_overworld(obs, PackedStringArray(NAMES), ctx, {"preview": PackedInt64Array([ROADED]), "preview_from": THREE, "preview_to": ROADED,
		"preview_cost": 8, "budget": 50, "summaries": {3: {"band": "neutral", "trend": "steady"}}})
	# A panel over Larkbourne's hex.
	var panel := Rect2(v.hex_camera.spot(9) - Vector2(90, 40), Vector2(180, 130))
	v.set_keep_clear([panel])
	await get_tree().process_frame
	await get_tree().process_frame
	var said := {}
	var seen: Array = []
	for l: Dictionary in v.floating_labels:
		said[l["text"]] = l
		if l["state"] != LabelLayout.HIDDEN:
			seen.append(l["rect"])
	assert_false(LabelLayout.any_overlap(seen), "no two texts overlap")
	assert_eq(said["Larkbourne"]["state"], LabelLayout.HIDDEN, "a name under a panel is not drawn")
	for text: String in ["Millwick", "Dlamini", "Salter", Words.say("map.route.cost", {"cost": 8, "budget": 50})]:
		assert_eq(said[text]["state"], LabelLayout.SHOWN, text)
		assert_false(panel.intersects(said[text]["rect"]), "%s: not under the panel" % text)
		for m: Dictionary in v.hex_board.standing:
			var at := v.hex_camera.spot(m["plot"]) + Vector2(m["at"]) * v.hex_camera.hex_size() / 1000.0
			assert_gt((said[text]["rect"] as Rect2).get_center().distance_to(at), HexBoard.token_px(m["radius"], v.hex_camera.hex_size() / 1000.0),
				"%s: not on a token" % text)


## While the camera glides, the hexes' roads and sites are drawn from chunks
## recorded once and moved (sw-iqz6.3); a settled camera draws them itself,
## and a new observation drops the chunks.
func test_a_glide_moves_recorded_chunks() -> void:
	var still := UiMotion.still
	UiMotion.still = false  # the camera glides
	var v := _view(1.0)
	add_child(v)
	v.hex_fog.settle()
	await wait_process_frames(2)
	var layer := v.overworld_layer
	assert_true(layer._chunks.is_empty(), "settled: the hexes are drawn as they are")
	v.hex_camera.zoom_about(VIEW / 2.0, 0.5)
	v.queue_redraw()
	await wait_process_frames(2)
	assert_false(v.hex_camera.is_settled(), "still gliding")
	assert_eq(layer._chunks.size(), 1, "a 4 x 3 map is one chunk")
	var ch: Node2D = layer._chunks.values()[0]
	assert_eq(ch.get_parent(), v)
	assert_false((ch.get("bodies") as Array).is_empty(), "it put the sites down")
	v.hex_camera.settle()
	v.queue_redraw()
	await wait_process_frames(2)
	assert_true(layer._shown.is_empty(), "settled again: no chunk shows")
	assert_eq(layer._chunks.size(), 1, "kept for the next glide")
	v.show_overworld({"width": W, "height": H, "plots": _plots()}, PackedStringArray(NAMES), ViewContexts.new(1))
	assert_true(layer._chunks.is_empty(), "a new observation drops them")
	UiMotion.still = still
