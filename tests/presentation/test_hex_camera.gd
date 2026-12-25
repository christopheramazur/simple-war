extends GutTest
## HexCamera (GDD 04 §4.8): the overworld camera's goal, its glide and the
## maths between hexes and pixels.

const VIEW := Vector2(800, 600)


func _camera(glide: float = 0.0) -> HexCamera:
	var c := HexCamera.new()
	c.width = 20
	c.height = 10
	c.size = VIEW
	c.lag.seconds = glide
	c.aim(_plot(10, 5), 1.0)
	return c


func _plot(col: int, row: int) -> int:
	return row * 20 + col


func test_the_camera_hex_is_in_the_middle_of_the_view() -> void:
	var c := _camera()
	assert_almost_eq(c.origin() + c.centre(_plot(10, 5)), VIEW / 2.0, Vector2(0.01, 0.01))
	assert_eq(c.plot_at(VIEW / 2.0), _plot(10, 5))
	assert_eq(c.hex_size(), HexCamera.HEX_SIZE)


func test_every_hex_in_view_is_found_under_its_own_centre() -> void:
	var c := _camera()
	c.aim(_plot(4, 3), 0.7)
	var checked := 0
	for p in c.in_view():
		var at := c.origin() + c.centre(p)
		if Rect2(Vector2.ZERO, VIEW).has_point(at):
			assert_eq(c.plot_at(at), p)
			checked += 1
	assert_gt(checked, 30)
	assert_eq(c.plot_at(c.to_view(c.world(0)) - Vector2(200, 0)), -1, "nothing left of the map")


func test_without_a_glide_it_is_there_at_once() -> void:
	var c := _camera()
	c.aim(_plot(2, 2), 1.5)
	assert_true(c.is_settled())
	assert_almost_eq(c.to_view(c.world(_plot(2, 2))), VIEW / 2.0, Vector2(0.01, 0.01))
	assert_false(c.step(0.1))


func test_with_a_glide_it_gets_there_without_passing_it() -> void:
	var c := _camera(0.4)
	assert_true(c.is_settled(), "the first hex shows at once")
	c.aim(_plot(14, 5), 1.0)
	var goal := c.goal()
	var last := c.to_world(VIEW / 2.0).distance_to(goal)
	var frames := 0
	while c.step(1.0 / 60.0):
		var left := c.to_world(VIEW / 2.0).distance_to(goal)
		assert_lte(left, last)
		last = left
		frames += 1
	assert_true(c.is_settled())
	assert_almost_eq(c.to_view(c.world(_plot(14, 5))), VIEW / 2.0, Vector2(0.01, 0.01))
	assert_between(frames, 20, 70, "it takes about its glide time to look settled")


## The wheel zooms about the cursor: what lies under it stays there, at every
## step of the glide and not only at its end.
func test_the_point_zoomed_about_does_not_move() -> void:
	for glide: float in [0.0, 0.4]:
		var c := _camera(glide)
		var cursor := Vector2(610, 180)
		var under := c.to_world(cursor)
		c.zoom_about(cursor, 1.25)
		c.aim(c.plot, 1.25)
		while c.step(1.0 / 60.0):
			assert_almost_eq(c.to_view(under), cursor, Vector2(0.05, 0.05))
		assert_almost_eq(c.to_view(under), cursor, Vector2(0.05, 0.05))
		assert_almost_eq(c.hex_size(), HexCamera.HEX_SIZE * 1.25, 0.001)


func test_a_new_camera_hex_drops_the_pan() -> void:
	var c := _camera()
	c.pan_by(Vector2(120, -40))
	assert_eq(c.pan, Vector2(120, -40))
	c.aim(c.plot, 1.0)
	assert_eq(c.pan, Vector2(120, -40), "the same hex keeps it")
	c.aim(_plot(3, 3), 1.0)
	assert_eq(c.pan, Vector2.ZERO)


func test_a_pan_is_in_view_pixels_at_any_zoom() -> void:
	var c := _camera()
	c.aim(c.plot, 2.0)
	var under := c.to_world(Vector2(400, 300))
	c.pan_by(Vector2(100, 0))
	assert_almost_eq(c.to_view(under), Vector2(300, 300), Vector2(0.01, 0.01))


func test_it_never_looks_past_the_map() -> void:
	var c := _camera()
	c.pan_by(Vector2(-9000, -9000))
	assert_almost_eq(c.goal(), Vector2.ZERO, Vector2(0.01, 0.01))
	c.pan_by(Vector2(90000, 90000))
	assert_almost_eq(c.goal(), Vector2(HexCamera.COL * 20.5, HexCamera.ROW * 10), Vector2(0.01, 0.01))


func test_the_minimap_frame_is_what_the_view_shows() -> void:
	var c := _camera()
	var r := c.grid_rect()
	assert_almost_eq(r.size, Vector2(800.0 / HexCamera.COL, 600.0 / HexCamera.ROW), Vector2(0.001, 0.001))
	assert_almost_eq(r.get_center(), c.world(_plot(10, 5)) / Vector2(HexCamera.COL, HexCamera.ROW), Vector2(0.001, 0.001))


## A drag moves the map by the pointer's way, also in the middle of a glide.
func test_a_drag_is_at_once_and_leaves_a_glide_alone() -> void:
	var c := _camera(0.4)
	c.pan_by(Vector2(200, 0))
	c.step(1.0 / 60.0)
	var under := c.to_world(Vector2(100, 100))
	c.drag_by(Vector2(-25, 10))
	assert_almost_eq(c.to_view(under), Vector2(125, 90), Vector2(0.01, 0.01))
	assert_false(c.is_settled())


## Following a force: the view moves only when it would leave the box, and only
## as far as that takes.
func test_keep_in_moves_as_little_as_it_must() -> void:
	var c := _camera()
	var inside := Rect2(100, 100, 600, 400)
	var at := func(view: Vector2) -> Rect2: return Rect2(c.to_world(view), Vector2.ZERO)
	var before := c.goal()
	c.keep_in(at.call(Vector2(650, 450)), inside)
	assert_eq(c.goal(), before, "still in the box")
	var out: Rect2 = at.call(Vector2(740, 300))
	c.keep_in(out, inside)
	assert_almost_eq(c.to_view(out.position), Vector2(700, 300), Vector2(0.01, 0.01), "back at the box's edge")
	var wide := Rect2(c.to_world(Vector2(0, 200)), Vector2(900, 50))
	c.keep_in(wide, inside)
	assert_almost_eq(c.to_view(wide.get_center()).x, inside.get_center().x, 0.01, "too wide: centred")
