extends GutTest
## LabelLayout (GDD 08 §8.3, sw-nlv4.12): floating labels yield by priority
## (selected > hovered > own > enemy > note > area > aside), move to a free
## candidate, collapse to a glyph or hide, and no two placed labels overlap.


func _item(r: Rect2, prio: int, extra: Dictionary = {}) -> Dictionary:
	var it := {"rects": [r], "priority": prio}
	it.merge(extra)
	return it


func test_free_labels_are_all_shown_in_place() -> void:
	var a := Rect2(0, 0, 50, 12)
	var b := Rect2(100, 0, 50, 12)
	var res := LabelLayout.resolve([_item(a, LabelLayout.OWN), _item(b, LabelLayout.ENEMY)])
	assert_eq(res[0]["state"], LabelLayout.SHOWN)
	assert_eq(res[0]["rect"], a)
	assert_eq(res[1]["state"], LabelLayout.SHOWN)
	assert_eq(res[1]["rect"], b)


func test_selected_wins_over_everything_whatever_the_order() -> void:
	var r := Rect2(0, 0, 80, 12)
	var items := [_item(r, LabelLayout.AREA), _item(r, LabelLayout.ENEMY), _item(r, LabelLayout.OWN),
		_item(r, LabelLayout.HOVERED), _item(r, LabelLayout.SELECTED)]
	var res := LabelLayout.resolve(items)
	assert_eq(res[4]["state"], LabelLayout.SHOWN, "the selected label is shown")
	for i in 4:
		assert_eq(res[i]["state"], LabelLayout.HIDDEN, "label %d yields" % i)


func test_priority_order_hovered_own_enemy_area() -> void:
	var r := Rect2(0, 0, 80, 12)
	var res := LabelLayout.resolve([_item(r, LabelLayout.ENEMY), _item(r, LabelLayout.OWN)])
	assert_eq(res[1]["state"], LabelLayout.SHOWN, "own beats enemy")
	assert_eq(res[0]["state"], LabelLayout.HIDDEN)
	res = LabelLayout.resolve([_item(r, LabelLayout.OWN), _item(r, LabelLayout.HOVERED)])
	assert_eq(res[1]["state"], LabelLayout.SHOWN, "hovered beats own")
	res = LabelLayout.resolve([_item(r, LabelLayout.AREA), _item(r, LabelLayout.ENEMY)])
	assert_eq(res[1]["state"], LabelLayout.SHOWN, "enemy beats area")


func test_equal_priority_keeps_input_order() -> void:
	var r := Rect2(0, 0, 80, 12)
	var res := LabelLayout.resolve([_item(r, LabelLayout.OWN), _item(r, LabelLayout.OWN)])
	assert_eq(res[0]["state"], LabelLayout.SHOWN)
	assert_eq(res[1]["state"], LabelLayout.HIDDEN)


func test_a_label_moves_to_its_next_free_candidate() -> void:
	var r := Rect2(0, 0, 80, 12)
	var below := Rect2(0, 40, 80, 12)
	var res := LabelLayout.resolve([_item(r, LabelLayout.SELECTED), {"rects": [r, below], "priority": LabelLayout.OWN}])
	assert_eq(res[1]["state"], LabelLayout.SHOWN)
	assert_eq(res[1]["rect"], below)


func test_a_label_with_no_free_place_collapses_to_its_glyph() -> void:
	var r := Rect2(0, 0, 80, 12)
	var glyph := Rect2(30, -16, 14, 14)
	var res := LabelLayout.resolve([_item(r, LabelLayout.SELECTED), _item(r, LabelLayout.ENEMY, {"glyph": glyph})])
	assert_eq(res[1]["state"], LabelLayout.GLYPH)
	assert_eq(res[1]["rect"], glyph)


func test_a_glyph_that_is_covered_too_hides() -> void:
	var r := Rect2(0, 0, 80, 30)
	var res := LabelLayout.resolve([_item(r, LabelLayout.SELECTED), _item(r, LabelLayout.ENEMY, {"glyph": Rect2(10, 10, 14, 14)})])
	assert_eq(res[1]["state"], LabelLayout.HIDDEN)
	assert_eq(res[1]["rect"], Rect2())


func test_touching_within_the_gap_counts_as_overlap() -> void:
	var a := Rect2(0, 0, 50, 12)
	var b := Rect2(50.5, 0, 50, 12)
	var res := LabelLayout.resolve([_item(a, LabelLayout.OWN), _item(b, LabelLayout.ENEMY)], [], 2.0)
	assert_eq(res[1]["state"], LabelLayout.HIDDEN)


func test_only_avoiding_labels_yield_to_obstacles() -> void:
	var foot := Rect2(0, 0, 100, 100)
	var r := Rect2(10, 10, 40, 12)
	var res := LabelLayout.resolve([_item(r, LabelLayout.OWN), _item(Rect2(10, 40, 40, 12), LabelLayout.AREA, {"avoid": true})], [foot])
	assert_eq(res[0]["state"], LabelLayout.SHOWN, "a squad label may sit over a footprint")
	assert_eq(res[1]["state"], LabelLayout.HIDDEN, "an area label keeps off it")


## A battle view at 640 x 400 with three own squads shoulder to shoulder in
## the deployment area, an enemy beside them and a zone under them.
func _crowded_view(selected: Array) -> ContextView:
	var one := Fixed.ONE
	var v := ContextView.new()
	v.size = Vector2(640, 400)
	add_child_autofree(v)
	var squads := []
	for i in 3:
		squads.append({"id": i + 1, "player": 1, "name": "Rifle squad", "alive": 8, "size": 8,
			"x": (8 + i * 2) * one, "y": (6 + i) * one, "facing": 0})
	squads.append({"id": 9, "player": 2, "name": "Assault squad", "alive": 5, "size": 5, "x": 13 * one, "y": 7 * one, "facing": 0})
	var obs := {"width": 60, "height": 40, "player": 1, "squads": squads,
		"zones": [{"id": "centre", "x": 10 * one, "y": 9 * one, "radius": 3 * one, "owner": 0, "amount": 0, "threshold": 10}]}
	v.show_battle(obs, {"selected": selected,
		"deploy": {"player": 1, "own": [1, 2, 3], "areas": [{"player": 1, "rect": Rect2(4, 4, 12, 30)}, {"player": 2, "rect": Rect2(44, 4, 12, 30)}]}})
	return v


func _visible(v: ContextView) -> Array:
	var out := []
	for l: Dictionary in v.floating_labels:
		if l["state"] != LabelLayout.HIDDEN:
			out.append(l["rect"])
	return out


func test_a_crowded_battle_view_draws_no_overlapping_labels() -> void:
	var v := _crowded_view([3])
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(v.floating_labels.size(), 7, "four plates, two areas, one zone")
	assert_false(LabelLayout.any_overlap(_visible(v)), "no two visible labels overlap")
	var plate: Dictionary = v.floating_labels.filter(func(l: Dictionary) -> bool: return l["squad"] == 3)[0]
	assert_eq(plate["state"], LabelLayout.SHOWN, "the selected squad's plate wins")
	var yielded := v.floating_labels.filter(func(l: Dictionary) -> bool: return l["state"] != LabelLayout.SHOWN)
	assert_gt(yielded.size(), 0, "the crowd made some labels yield")
	for d: Dictionary in v.drawn:
		if d["kind"] == "label":
			assert_ne((d["rect"] as Rect2), Rect2(), "only placed plates are recorded for lint")


func test_selection_decides_which_plate_wins() -> void:
	for id: int in [1, 2]:
		var v := _crowded_view([id])
		await get_tree().process_frame
		await get_tree().process_frame
		var plate: Dictionary = v.floating_labels.filter(func(l: Dictionary) -> bool: return l["squad"] == id)[0]
		assert_eq(plate["state"], LabelLayout.SHOWN, "squad %d selected: its plate is shown" % id)
		assert_false(LabelLayout.any_overlap(_visible(v)))


func test_no_placed_labels_overlap_in_a_crowd() -> void:
	var items := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 40:
		var at := Vector2(rng.randf_range(0, 200), rng.randf_range(0, 120))
		items.append({"rects": [Rect2(at, Vector2(90, 12)), Rect2(at + Vector2(0, 30), Vector2(90, 12))],
			"priority": i % 5, "glyph": Rect2(at + Vector2(38, -16), Vector2(14, 14))})
	var res := LabelLayout.resolve(items)
	var placed := []
	for r: Dictionary in res:
		if r["state"] != LabelLayout.HIDDEN:
			placed.append(r["rect"])
	assert_gt(placed.size(), 3)
	assert_false(LabelLayout.any_overlap(placed), "no two placed labels overlap")


func test_beside_tries_the_named_side_first_then_the_rest_and_the_corners() -> void:
	var box := Rect2(100, 100, 40, 20)
	var sz := Vector2(30, 10)
	var at := LabelLayout.beside(box, sz, 5.0, LabelLayout.BELOW)
	assert_eq(at.size(), 8)
	assert_eq(at[0], Rect2(Vector2(105, 125), sz), "below, centred")
	assert_eq(at[1], Rect2(Vector2(145, 105), sz), "right, centred")
	for r: Rect2 in at:
		assert_false(r.intersects(box), "none covers what it stands beside")


func test_a_clear_label_moves_off_an_obstacle_and_shows_anyway_when_it_cannot() -> void:
	var r := Rect2(0, 0, 40, 10)
	var aside := Rect2(0, 60, 40, 10)
	var block := Rect2(0, 0, 100, 30)
	var res := LabelLayout.resolve([{"rects": [r, aside], "clear": true}], [block])
	assert_eq(res[0]["rect"], aside, "off the squad when there is a place")
	res = LabelLayout.resolve([{"rects": [r], "clear": true}], [block])
	assert_eq(res[0]["state"], LabelLayout.SHOWN, "over it when there is none")
	res = LabelLayout.resolve([{"rects": [r, aside], "clear": true, "own": block}], [block])
	assert_eq(res[0]["rect"], r, "its own squad does not push it away")


func test_a_label_keeps_the_place_it_had_until_it_is_taken() -> void:
	var a := Rect2(0, 0, 40, 10)
	var b := Rect2(0, 60, 40, 10)
	var res := LabelLayout.resolve([{"rects": [a, b], "last": 1}])
	assert_eq([res[0]["rect"], res[0]["place"]], [b, 1])
	res = LabelLayout.resolve([{"rects": [a, b], "last": 1, "priority": LabelLayout.NOTE}, _item(b, LabelLayout.OWN)])
	assert_eq([res[0]["rect"], res[0]["place"]], [a, 0], "a name plate took it")


func test_labels_stay_in_sight_when_they_can() -> void:
	var out_of_sight := Rect2(-30, 0, 40, 10)
	var inside := Rect2(10, 0, 40, 10)
	var bounds := Rect2(0, 0, 200, 100)
	var res := LabelLayout.resolve([{"rects": [out_of_sight, inside], "clear": true}], [], 1.0, bounds)
	assert_eq(res[0]["rect"], inside)
	res = LabelLayout.resolve([{"rects": [out_of_sight], "clear": true}, {"rects": [Rect2(-30, 40, 40, 10)], "avoid": true}], [], 1.0, bounds)
	assert_eq([res[0]["state"], res[1]["state"]], [LabelLayout.SHOWN, LabelLayout.HIDDEN])


## Whatever else draws over a battle says its texts through ContextView.note.
## All of a corner lies under panels: the text is said over one of them, not
## half outside the window.
func test_a_label_with_no_clear_place_stays_in_sight() -> void:
	var window := Rect2(0, 0, 400, 300)
	var spot := Rect2(350, 100, 20, 20)
	var it := {"rects": LabelLayout.beside(spot, Vector2(80, 16)), "priority": LabelLayout.SELECTED, "clear": true}
	var r: Dictionary = LabelLayout.resolve([it], [Rect2(200, 0, 200, 300)], 1.0, window)[0]
	assert_eq(r["state"], LabelLayout.SHOWN)
	assert_true(window.encloses(r["rect"]), str(r["rect"]))


func test_notes_keep_clear_of_the_plates_and_of_each_other() -> void:
	var v := _crowded_view([3])
	v.texts_from = [func() -> void:
		for id: int in [1, 2, 3, 9]:
			v.note(Vector2.ZERO, "will attack", Color.WHITE, 11, {"about": id, "box": Color.WHITE, "first": LabelLayout.BELOW})
			v.note(Vector2(300 + id, 200), "-12", Color.RED, 11)]
	v.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(v.floating_labels.size(), 15, "four plates, two areas, one zone, eight notes")
	assert_false(LabelLayout.any_overlap(_visible(v)), "no two visible texts overlap")
	var numbers := v.floating_labels.filter(func(l: Dictionary) -> bool: return l["text"] == "-12" and l["state"] == LabelLayout.SHOWN)
	assert_eq(numbers.size(), 4, "four texts for one spot find four places round it")
