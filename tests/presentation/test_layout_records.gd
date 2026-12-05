extends GutTest
## Layout records (sw-tho3.12, U1 B12): ContextView.drawn lists each squad's
## label and footprint for hx visual lint. A label records its text colour;
## a squad that is not selected is dimmed, and its text keeps WCAG AA over the field.

const FIRE_CUES := "res://src/presentation/mocks/fire_cues_mock.gd"


func _view() -> ContextView:
	var root: Control = load(FIRE_CUES).build()
	add_child_autofree(root)
	await get_tree().process_frame
	await get_tree().process_frame
	return root.find_children("*", "ContextView", true, false)[0] as ContextView


func test_labels_record_their_text_colour() -> void:
	var v := await _view()
	var labels := v.drawn.filter(func(d: Dictionary) -> bool: return d["kind"] == "label")
	assert_gt(labels.size(), 0, "the view drew labels")
	for d: Dictionary in labels:
		assert_true(d.has("fg"), "label of squad %s carries its text colour" % d["squad"])
		var fg: Color = d["fg"]
		assert_gte(fg.a, 0.9, "even a dimmed label stays near full strength")
	var footprints := v.drawn.filter(func(d: Dictionary) -> bool: return d["kind"] == "footprint")
	for d: Dictionary in footprints:
		assert_false(d.has("fg"), "footprints have no text")


func test_selected_label_is_full_strength_and_others_are_dimmed() -> void:
	var v := await _view()
	var alphas := []
	for d: Dictionary in v.drawn:
		if d["kind"] == "label":
			alphas.append(snappedf((d["fg"] as Color).a, 0.001))
	assert_has(alphas, 1.0, "the selected mortar team's label")
	assert_has(alphas, 0.92, "the dimmed labels")


func test_floating_labels_never_overlap_and_the_selected_one_is_shown() -> void:
	# GDD 08 §8.3 (sw-nlv4.12): squad plates and area or zone labels yield by priority.
	var v := await _view()
	assert_gt(v.floating_labels.size(), 0, "the view laid out labels")
	var shown := []
	var selected_shown := false
	for l: Dictionary in v.floating_labels:
		if l["state"] != LabelLayout.HIDDEN:
			shown.append(l["rect"])
		if l["priority"] == LabelLayout.SELECTED:
			selected_shown = l["state"] == LabelLayout.SHOWN
	assert_false(LabelLayout.any_overlap(shown), "no two visible floating labels overlap")
	assert_true(selected_shown, "the selected squad's name plate is shown in full")


## What a squad draws (sw-o0oz): squad_rect covers every unit's art, so a
## card or tooltip placed beside it never covers the squad.
func test_squad_rect_covers_everything_the_squad_draws() -> void:
	var v := await _view()
	var bodies := v.drawn.filter(func(d: Dictionary) -> bool: return d["kind"] == "body")
	assert_gt(bodies.size(), 0)
	for d: Dictionary in v.drawn:
		if d["kind"] != "footprint":
			continue
		var r := v.squad_rect(int(d["squad"]))
		var foot: Rect2 = d["rect"]
		assert_true(r.encloses(Rect2(v.get_global_transform() * foot.position, foot.size)), "the footprint of squad %s" % d["squad"])
		assert_gt(r.size.y, foot.size.y, "and the art above the feet")
