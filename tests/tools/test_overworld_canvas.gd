extends GutTest
## The overworld map painter's model (GDD 04 §4.9, sw-96x): OverworldCanvas
## and the wall shapes ConnectShape draws from neighbours. Saves run on a
## copy of the core package.

const CORE := "res://data/packages/core"
## Unique per process: concurrent GUT runs share user:// (sw-yxd2).
var copy := PkgCopyHelper.unique("user://test_pkg_ow_canvas")


func before_each() -> void:
	PkgCopyHelper.copy(CORE, copy)


func after_all() -> void:
	PkgCopyHelper.remove(copy)


func _copy(from: String, to: String) -> void:
	_remove(to)
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	for f in d.get_files():
		if not f.ends_with(".import"):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy(from.path_join(sub), to.path_join(sub))


func _remove(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_remove(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _open(m: PackageEditor, id: String) -> OverworldCanvas:
	return OverworldCanvas.open(m.templates, JSON.parse_string(m.definition_text(id)))


func test_a_map_opens_and_saves_back_to_the_same_game() -> void:
	var m := PackageEditor.open(copy)
	var c := _open(m, "test_vale")
	assert_eq([c.width, c.height, c.fills], [16, 12, PackedStringArray(["hex_plains"])])
	assert_eq(c.features[c.ground_at(3, 2)], "hex_forest")
	assert_eq(c.features[c.path_at(0, 6)], "hex_road", "a road is a path, in the path layer")
	var v := c.object_at(1, 6)
	assert_eq([c.objects[v]["feature"], c.objects[v]["owner"]], ["hex_village", 1])
	assert_eq(c.starts.size(), 4)
	assert_true(c.notes.size() > 0, "the scatter is kept and the editor says so")
	var before := m.templates.values_of("test_vale")
	assert_eq(m.replace("test_vale", c.definition_text()), PackedStringArray())
	var after := m.templates.values_of("test_vale")
	assert_eq(after["starts"], before["starts"])
	assert_eq(after["elimination"], true, "what it does not edit is kept")
	assert_eq(after["battle_scenario"], before["battle_scenario"])
	# The same hexes hold the same features once generated.
	var again := _open(m, "test_vale")
	for row in 12:
		for col in 16:
			assert_eq(again.features_at(col, row).size() > 0, true)
			assert_eq(again.ground_at(col, row), c.ground_at(col, row), "ground %d,%d" % [col, row])
	assert_eq(again.objects.size(), c.objects.size())
	var scatters := 0
	for p: Dictionary in after["passes"]:
		scatters += 1 if p["op"] == "scatter" else 0
	assert_eq(scatters, 1)


func test_painting_merges_into_rectangles_and_undoes() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow", 6, 4, "hex_plains")
	var forest := c.features.find("hex_forest")
	c.begin()
	c.rect(1, 0, 3, 2, forest)
	c.begin()
	c.paint(5, 3, forest)
	assert_eq(c.passes(), [
		{"op": "fill", "feature": "hex_plains"},
		{"op": "rect", "feature": "hex_forest", "col": 1, "row": 0, "w": 3, "h": 3},
		{"op": "rect", "feature": "hex_forest", "col": 5, "row": 3, "w": 1, "h": 1},
	])
	c.undo()
	assert_eq(c.ground_at(5, 3), -1)
	c.redo()
	assert_eq(c.ground_at(5, 3), forest)
	c.begin()
	c.fill(1, 0, -1)
	assert_eq(c.ground_at(2, 1), -1)
	assert_eq(c.ground_at(5, 3), forest, "fill stays inside the joined hexes")


func test_a_line_and_a_brush_use_hexes() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow", 8, 6, "hex_plains")
	var road := c.features.find("hex_road")
	c.begin()
	c.line(0, 3, 7, 3, road)
	for col in 8:
		assert_eq(c.path_at(col, 3), road)
		assert_eq(c.ground_at(col, 3), -1, "a road leaves the ground alone")
	c.begin()
	c.paint(4, 1, c.features.find("hex_hills"), 1)
	var painted := 0
	for i in c.ground:
		painted += 1 if i == c.features.find("hex_hills") else 0
	assert_eq(painted, 7, "a brush of radius 1 is a hex and its six neighbours")


func test_objects_have_owners_and_mirror_ghosts() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow", 10, 8, "hex_plains")
	c.mirror = true
	assert_eq(c.place("hex_village", 1, 2, 1), "")
	assert_eq(c.place("hex_nowhere", 1, 2, 1), "unknown feature 'hex_nowhere'")
	assert_eq(c.place("hex_village", 99, 2, 1), "off the map")
	assert_eq(c.place("hex_village", 1, 2, 2), "")
	assert_eq(c.objects.size(), 1, "placing again changes the owner")
	c.set_owner(0, 1)
	assert_eq(c.add_start(1, "field_commander", 2, 2), "")
	var g := c.ghosts()
	assert_eq(g["objects"], [{"feature": "hex_village", "col": 8, "row": 5, "owner": 2}])
	assert_eq(g["starts"], [{"player": 2, "commander": "field_commander", "col": 7, "row": 5}])
	assert_eq(c.move_object(0, 4, 4), "")
	c.remove_start(0)
	assert_eq(c.starts.size(), 0)
	c.mirror = false
	assert_eq(c.ghosts()["objects"], [])


func test_a_new_map_joins_the_package_and_plays() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow_new", 8, 6, "hex_plains")
	c.place("hex_village", 1, 2, 1)
	c.place("hex_village", 6, 3, 2)
	c.add_start(1, "field_commander", 2, 2)
	c.add_start(2, "field_commander", 5, 3)
	
	assert_eq(m.add(c.definition_text(), m.file_of("test_vale")), PackedStringArray())
	var back := _open(m, "t_ow_new")
	assert_eq([back.width, back.objects.size(), back.starts.size()], [8, 2, 2])


func test_connect_shapes_follow_the_neighbours() -> void:
	assert_eq(ConnectShape.of(0)["shape"], "isolated")
	assert_eq(ConnectShape.of(ConnectShape.N), {"shape": "end", "turn": 0})
	assert_eq(ConnectShape.of(ConnectShape.S), {"shape": "end", "turn": 2})
	assert_eq(ConnectShape.of(ConnectShape.N | ConnectShape.S), {"shape": "straight", "turn": 0})
	assert_eq(ConnectShape.of(ConnectShape.E | ConnectShape.W), {"shape": "straight", "turn": 1})
	assert_eq(ConnectShape.of(ConnectShape.N | ConnectShape.E), {"shape": "corner", "turn": 0})
	assert_eq(ConnectShape.of(ConnectShape.S | ConnectShape.W), {"shape": "corner", "turn": 2})
	assert_eq(ConnectShape.of(ConnectShape.N | ConnectShape.E | ConnectShape.S), {"shape": "tee", "turn": 0})
	assert_eq(ConnectShape.of(ConnectShape.E | ConnectShape.S | ConnectShape.W), {"shape": "tee", "turn": 1})
	assert_eq(ConnectShape.of(15)["shape"], "cross")


func test_a_battle_map_wall_draws_from_its_neighbours() -> void:
	var m := PackageEditor.open(copy)
	var c := MapCanvas.create(m.templates, "t_wall", 5, 5, "open")
	var wall := c.features.find("wall")
	c.begin()
	c.rect(1, 2, 3, 2, wall, 0)
	c.paint(2, 3, wall, 0)
	assert_eq(c.shape_at(1, 2), {"shape": "end", "turn": 1})
	assert_eq(c.shape_at(2, 2), {"shape": "tee", "turn": 1})
	assert_eq(c.shape_at(2, 3), {"shape": "end", "turn": 0})
	assert_eq(c.shape_at(0, 0), {}, "open ground has no `connects`")


func test_a_road_hex_joins_the_road_neighbours_it_connects_to() -> void:
	var m := PackageEditor.open(copy)
	var road: Dictionary = JSON.parse_string(m.definition_text("hex_road"))
	road["values"]["connects"] = []
	assert_eq(m.replace("hex_road", JSON.stringify(road, "\t")), PackedStringArray())
	var c := OverworldCanvas.create(m.templates, "t_ow_road", 5, 5, "hex_plains")
	var r := c.features.find("hex_road")
	c.begin()
	c.line(0, 2, 4, 2, r)
	assert_eq(_sorted(c.joined_path_neighbours(1, 2)), [Vector2i(0, 2), Vector2i(2, 2)], "a road joins the road hexes beside it")
	assert_eq(c.joined_path_neighbours(0, 2), [Vector2i(1, 2)] as Array[Vector2i], "the end of a road joins the one beside it")
	assert_eq(c.path_sides(1, 2), PackedInt32Array([0, 3]), "E and W of hex (1, 2)")
	c.begin()
	c.paint(2, 2, c.features.find("hex_plains"))
	assert_eq(c.joined_path_neighbours(1, 2).size(), 2, "painted ground leaves a road over it")
	c.paint(2, 2, OverworldCanvas.CLEAR_PATH)
	assert_eq(c.joined_path_neighbours(1, 2), [Vector2i(0, 2)] as Array[Vector2i], "clearing the path leaves the ground")
	assert_eq(c.features[c.ground_at(2, 2)], "hex_plains")
	assert_eq(c.joined_path_neighbours(0, 0), [] as Array[Vector2i], "a hex with no road joins nothing")
	assert_eq(c.joined_neighbours(1, 2), [] as Array[Vector2i], "roads are not ground")


func _sorted(hexes: Array[Vector2i]) -> Array:
	var out: Array = hexes.duplicate()
	out.sort()
	return out


## A road over forest (sw-63wt.8): the path layer holds the road, the ground
## holds the forest, and both survive a save and a reopen. An object's layout
## point round-trips too, and a point outside the hex is refused.
func test_a_road_over_forest_and_a_layout_point_round_trip() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow_fr", 6, 4, "hex_plains")
	var forest := c.features.find("hex_forest")
	var road := c.features.find("hex_road")
	c.begin()
	c.paint(2, 1, forest)
	c.paint(2, 1, road)
	assert_eq(c.features_at(2, 1), PackedStringArray(["hex_plains", "hex_forest", "hex_road"]))
	c.place("hex_village", 2, 1, 1)
	assert_eq(c.set_at(0, Vector2i(700, 700)), "outside the hex", "the hex is not the -700..700 square")
	assert_eq(c.set_at(0, Vector2i(0, -600)), "")
	assert_eq(m.add(c.definition_text(), m.file_of("test_vale")), PackedStringArray())
	assert_eq(OverworldRules.compile(m.templates, "t_ow_fr").errors, PackedStringArray(), "the saved map compiles")
	var back := _open(m, "t_ow_fr")
	assert_eq(back.features[back.ground_at(2, 1)], "hex_forest")
	assert_eq(back.features[back.path_at(2, 1)], "hex_road")
	assert_eq(back.objects[0]["at"], Vector2i(0, -600), "the layout point comes back")
	assert_eq(back.objects[0]["col"], 2)
	back.begin()
	back.clear_at(0)
	assert_false(back.objects[0].has("at"))
	back.undo()
	assert_eq(back.objects[0]["at"], Vector2i(0, -600), "clearing is one undo step")
	back.begin()
	assert_eq(back.move_object(0, 3, 3), "")
	assert_false(back.objects[0].has("at"), "a moved object takes its layout slot again")


## A layout point outside the hex is a load error (OverworldRules), and only
## a place pass may carry one.
func test_an_at_outside_the_hex_is_a_load_error() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow_bad", 6, 4, "hex_plains")
	c.place("hex_village", 2, 1, 0)
	c.objects[0]["at"] = Vector2i(700, 700)
	var msgs := m.add(c.definition_text(), m.file_of("test_vale"))
	assert_eq(msgs.size(), 1, "the package refuses the map")
	assert_true(msgs.size() > 0 and "outside the hex" in msgs[0], "says the point is outside the hex")


## A road can't cross a lake: the path is refused on a lake hex, and painting
## a lake over a road takes the road away.
func test_a_road_cannot_cross_a_lake() -> void:
	var m := PackageEditor.open(copy)
	var c := OverworldCanvas.create(m.templates, "t_ow_lake", 5, 3, "hex_plains")
	var lake := c.features.find("hex_lake")
	var road := c.features.find("hex_road")
	c.begin()
	c.paint(1, 0, lake)
	assert_eq(c.refusal(1, 0, road), "a hex_road can't cross hex_lake")
	assert_eq(c.refusal(0, 0, road), "", "a road on plains is fine")
	c.paint(1, 0, road)
	assert_eq(c.path_at(1, 0), -1, "the road is refused on the lake")
	c.line(0, 0, 4, 0, road)
	assert_eq(c.path_at(0, 0), road)
	assert_eq(c.path_at(1, 0), -1)
	assert_eq(c.path_at(2, 0), road, "the road goes on past the lake's side")
	c.begin()
	c.paint(2, 0, lake)
	assert_eq(c.path_at(2, 0), -1, "a lake painted over a road takes the road away")
	assert_eq(c.ground_at(2, 0), lake)


## The mirror partner of a layout point is the half turn of its hex, on the
## skirmish mirror map: the partner hex's centre is the reflection of this
## hex's centre through the map centre, and so is the point in it.
func test_a_mirror_partner_point_is_the_half_turn_on_skirmish_mirror() -> void:
	var m := PackageEditor.open(copy)
	var r := OverworldRules.compile(m.templates, "skirmish_mirror")
	assert_true(r.mirror, "skirmish_mirror is a mirror map")
	var k := _centre(0, 0) + _centre(r.width - 1, r.height - 1)
	for p in r.plot_count():
		var col := p % r.width
		var row := p / r.width
		var q := r.mirror_plot(p)
		var partner_centre := _centre(q % r.width, q / r.width)
		assert_true((_centre(col, row) + partner_centre).distance_to(k) < 0.001, "plot %d reflects to its partner" % p)
	var c := OverworldCanvas.open(m.templates, JSON.parse_string(m.definition_text("skirmish_mirror")))
	c.objects.clear()
	c.place("hex_village", 2, 3, 1)
	c.objects[0]["at"] = Vector2i(120, -300)
	var g: Dictionary = c.ghosts()["objects"][0]
	assert_eq(g["at"], Vector2i(-120, 300), "the partner's point is the half turn")
	var here := _centre(2, 3) + Vector2(120, -300) / 1000.0
	var there := _centre(g["col"], g["row"]) + Vector2(g["at"]) / 1000.0
	assert_true((here + there).distance_to(k) < 0.001, "drawn where the reflection of the point is")


func _centre(col: int, row: int) -> Vector2:
	return Vector2(sqrt(3.0) * (col + 0.5 * (row & 1)), 1.5 * row)
