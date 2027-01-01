extends GutTest
## The battlefield's three steps of brightness, and the changes the sim tells
## (FieldFog, FogSide.reveals; sw-ln92.12, sw-ln92.30).


func after_each() -> void:
	UiMotion.still = DisplayServer.get_name() == "headless"


func _fog(sight: int, explored: int, reveals: Array = [], tick: int = 0) -> Dictionary:
	return {"cell": 4, "w": 4, "h": 1, "words": 1, "turned": false, "x": 0, "y": 0, "tps": 20, "tick": tick,
		"explored": PackedInt64Array([explored]), "sight": PackedInt64Array([sight]), "reveals": PackedInt64Array(reveals)}


func _shown(f: FieldFog, x: int) -> float:
	return f._image.get_pixel(x, 0).r  # headless, a texture does not take updates


func test_unknown_remembered_and_seen_show_apart() -> void:
	var f := FieldFog.new()
	f.sync(_fog(1, 3), "1 a")
	assert_eq([_shown(f, 0), _shown(f, 2)], [1.0, 0.0], "in sight, unknown")
	assert_almost_eq(_shown(f, 1), 2.0 / 3.0, 0.001, "as last seen")
	assert_false(f.step(0.1), "the sim told of no change")
	f.sync(_fog(4, 7), "1 a")
	assert_eq(_shown(f, 2), 1.0, "nor does the drawing make one up")
	f.sync({}, "2 a")
	assert_null(f.field(), "no fog, no texture")


## Cell 2 comes into sight from tick 100 to 120: where it stands depends on the
## battle's time alone, whichever way that is reached.
func test_a_reveal_is_drawn_at_the_battle_s_time() -> void:
	var f := FieldFog.new()
	var fog := _fog(4, 4, [2, 0, 2000, 100, 120])
	var at := {}
	for t: float in [100.0, 105.0, 110.0, 115.5, 120.0, 130.0]:
		f.sync(fog, "1 a", t)
		at[t] = _shown(f, 2)
	assert_eq([at[100.0], at[120.0], at[130.0]], [0.0, 1.0, 1.0])
	assert_almost_eq(at[110.0], 2.0 / 3.0, 0.001, "half way: as explored ground shows")
	assert_between(at[115.5], 0.67, 0.99)
	f.sync(fog, "1 a", 105.0)
	assert_eq(_shown(f, 2), at[105.0], "sought back")
	assert_false(f.step(1.0), "a paused turn stands still")
	assert_eq(_shown(f, 2), at[105.0])


## Between turns what the sim began is carried to its end.
func test_an_observed_reveal_runs_to_its_end() -> void:
	var f := FieldFog.new()
	UiMotion.still = false
	f.sync(_fog(4, 4, [2, 0, 2000, 100, 120], 110), "1 a")
	assert_almost_eq(_shown(f, 2), 2.0 / 3.0, 0.001)
	assert_true(f.step(0.25))
	f.sync(_fog(4, 4, [2, 0, 2000, 100, 120], 110), "1 a")
	assert_between(_shown(f, 2), 0.7, 0.99, "the same observation again does not start over")
	assert_true(f.step(0.25))
	assert_eq(_shown(f, 2), 1.0)
	assert_false(f.step(0.25))
	UiMotion.still = true
	var g := FieldFog.new()
	g.sync(_fog(4, 4, [2, 0, 2000, 100, 120], 110), "1 a")
	assert_eq(_shown(g, 2), 1.0, "a still of it is settled")
