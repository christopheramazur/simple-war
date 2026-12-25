extends GutTest
## Interface motion (GDD 08 §8.5): UiMotion's one table and the Reduced motion
## setting, and that both cameras of a view and its fog go by them.

const SETTINGS := "user://test_ui_motion.cfg"
const VIEW := Vector2(800, 600)


func before_each() -> void:
	GameSettings.path = SETTINGS
	GameSettings.set_value("reduced_motion", false)  # the last test's stays loaded otherwise
	UiMotion.still = false


func after_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"
	UiMotion.still = true


func _battle_view() -> ContextView:
	var v: ContextView = autofree(ContextView.new())
	v.size = VIEW
	v.show_battle({"engagement": 3, "width": 200, "height": 150, "squads": []})
	return v


func test_the_table_times_every_motion_and_the_setting_stops_them_all() -> void:
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(UiMotion.PATH))
	for id: String in table:
		if not id.begins_with("_"):
			assert_between(UiMotion.seconds(id), 0.05, 2.0, id)
	GameSettings.set_value("reduced_motion", true)
	for id: String in table:
		if not id.begins_with("_"):
			assert_eq(UiMotion.seconds(id), 0.0, id)


func test_the_overworlds_camera_and_fog_go_by_the_setting() -> void:
	for reduced: bool in [false, true]:
		GameSettings.set_value("reduced_motion", reduced)
		var cam := HexCamera.new()
		cam.width = 20
		cam.height = 10
		cam.size = VIEW
		cam.aim(5, 1.0)
		cam.aim(90, 1.0)
		assert_eq(cam.is_settled(), reduced)
		var fog := HexFog.new()
		fog.sync({"width": 2, "height": 1, "plots": {}, "surveyed": {}})
		fog.sync({"width": 2, "height": 1, "plots": {0: {"visible": true}}, "surveyed": {}})
		assert_eq(fog.clarity(0), HexFog.SEEN if reduced else HexFog.UNKNOWN)


func test_a_battles_camera_glides_and_holds_the_point_zoomed_about() -> void:
	var v := _battle_view()
	var cursor := Vector2(610, 180)
	v.set_camera(2.0, Vector2(100, 75))
	v.field_lag.settle()
	var under := v.to_battle(cursor)
	var width := v.battle_area().size.x
	v.zoom_camera(1.25, cursor)
	assert_almost_eq(v.battle_area().size.x, width, 0.05, "it sets off from what showed")
	var frames := 0
	while not v.field_lag.is_settled() and frames < 200:
		v.field_lag.step(1.0 / 60.0, v._field_goal().z)
		assert_almost_eq(v.to_view(under), cursor, Vector2(0.1, 0.1))
		frames += 1
	assert_between(frames, 10, 60)
	assert_almost_eq(v.battle_area().size.x, width * 1.25, 0.05)


func test_a_drag_moves_a_battle_at_once_and_by_as_much() -> void:
	var v := _battle_view()
	v.set_camera(2.0, Vector2(100, 75))
	v.field_lag.settle()
	var under := v.to_battle(Vector2(400, 300))
	v.pan_camera(Vector2(-30, 12), false)
	assert_almost_eq(v.to_view(under), Vector2(430, 288), Vector2(0.05, 0.05))
	assert_true(v.field_lag.is_settled())
	v.pan_camera(Vector2(-30, 12))
	assert_almost_eq(v.to_view(under), Vector2(430, 288), Vector2(0.05, 0.05), "keys glide: nothing moved yet")
	assert_false(v.field_lag.is_settled())


func test_another_battle_shows_at_rest() -> void:
	var v := _battle_view()
	v.set_camera(3.0, Vector2(20, 20))
	assert_false(v.field_lag.is_settled())
	v.show_battle({"engagement": 4, "width": 200, "height": 150, "squads": []})
	assert_true(v.field_lag.is_settled())
