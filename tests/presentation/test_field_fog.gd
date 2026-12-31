extends GutTest
## The battlefield's three steps of brightness and their fade (FieldFog;
## sw-ln92.12).


func _fog(sight: int, explored: int) -> Dictionary:
	return {"cell": 4, "w": 4, "h": 1, "words": 1, "turned": false, "x": 0, "y": 0,
		"explored": PackedInt64Array([explored]), "sight": PackedInt64Array([sight])}


func _shown(f: FieldFog, x: int) -> float:
	return f._image.get_pixel(x, 0).r  # headless, a texture does not take updates


func test_unknown_remembered_and_seen_show_apart_and_fade() -> void:
	var f := FieldFog.new()
	f.seconds = 0.4
	f.sync(_fog(1, 3), "1 a")
	assert_eq(_shown(f, 0), 1.0, "in sight")
	assert_almost_eq(_shown(f, 1), 2.0 / 3.0, 0.001, "as last seen")
	assert_eq(_shown(f, 2), 0.0, "unknown")
	assert_false(f.step(0.1), "another battle shows at once")
	f.sync(_fog(4, 7), "1 a")
	assert_eq(_shown(f, 2), 0.0, "the same battle fades")
	assert_true(f.step(0.05))
	assert_between(_shown(f, 2), 0.05, 0.95)
	for _i in 40:
		f.step(0.05)
	assert_false(f.step(0.05), "until it is there")
	assert_eq(_shown(f, 2), 1.0)
	assert_almost_eq(_shown(f, 0), 2.0 / 3.0, 0.001)
	f.sync({}, "2 a")
	assert_null(f.field(), "no fog, no texture")
