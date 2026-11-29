extends GutTest
## Glossary terms by keyboard and gamepad (sw-wqc): a label with terms takes
## focus; ui_right/ui_left step its terms, the tip is anchored under the
## focused term (not the mouse), ui_cancel dismisses it, and stepping past
## the ends hands focus on. Mouse hover is covered in test_glossary.gd.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _g() -> Glossary:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return Glossary.from_templates(_loader.templates)


func _label(plain: String) -> GlossaryLabel:
	var l := GlossaryLabel.new()
	l.glossary = _g()
	l.context = {"inspection": {"units": [{"stats": [{"stat": "unit.hp", "value": 15 * ONE, "base": 10 * ONE}]}]}}
	l.position = Vector2(100, 100)
	l.size = Vector2(400, 0)
	add_child_autofree(l)
	l.set_linked(plain)
	return l


func _action(name: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = name
	ev.pressed = true
	return ev


func test_only_labels_with_terms_take_focus() -> void:
	var with := _label("Mind the Bad Hit.")
	var without := _label("Plain heading.")
	assert_eq(with.focus_mode, Control.FOCUS_ALL, "a term is a focus stop")
	assert_ne(without.focus_mode, Control.FOCUS_ALL, "no terms, no focus stop")


func test_arrows_step_terms_and_anchor_the_tip_under_the_term() -> void:
	var l := _label("Mind the Bad Hit, then Morale.")
	assert_eq(l._terms.size(), 2)
	l.grab_focus()
	await get_tree().process_frame
	l._on_gui_input(_action(&"ui_right"))
	assert_eq(l._focus_term, 0)
	assert_true(l._tip.visible, "the focused term shows its tip")
	var r := l.term_rect(0)
	assert_eq(l._tip.global_position.x, r.position.x, "left edge on the term")
	assert_almost_eq(l._tip.global_position.y, r.end.y + GlossaryLabel.TERM_GAP, 0.01, "under the term")
	l._on_gui_input(_action(&"ui_right"))
	assert_eq(l._focus_term, 1, "the next term")
	l._on_gui_input(_action(&"ui_left"))
	assert_eq(l._focus_term, 0, "back to the first term")


func test_stepping_past_the_ends_releases_focus() -> void:
	var l := _label("Mind the Bad Hit, then Morale.")
	l.grab_focus()
	await get_tree().process_frame
	assert_true(l._step_focus(-1), "from no term, left starts at the last")
	assert_eq(l._focus_term, 1)
	assert_true(l._step_focus(-1))
	assert_eq(l._focus_term, 0)
	assert_false(l._step_focus(-1), "left of the first term hands focus on")
	assert_true(l._step_focus(1))
	assert_false(l._step_focus(1), "right of the last term hands focus on")
	assert_eq(l._focus_term, 1)


func test_cancel_dismisses_and_focus_loss_clears() -> void:
	var l := _label("Mind the Bad Hit.")
	l.grab_focus()
	await get_tree().process_frame
	l._on_gui_input(_action(&"ui_right"))
	assert_true(l._tip.visible)
	l._on_gui_input(_action(&"ui_cancel"))
	assert_false(l._tip.visible, "ui_cancel dismisses the tip")
	assert_eq(l._focus_term, 0, "the term keeps its focus ring")
	l._on_gui_input(_action(&"ui_right"))
	assert_true(l._tip.visible, "the next arrow shows it again")
	l.release_focus()
	await get_tree().process_frame
	assert_eq(l._focus_term, -1, "leaving the label clears the focus")
	assert_false(l._tip.visible)


func test_mouse_hover_shows_and_hides() -> void:
	var l := _label("Mind the Bad Hit.")
	l._on_hover("term:term_bad_hit")
	assert_true(l._tip.visible)
	l._on_unhover("term:term_bad_hit")
	assert_false(l._tip.visible, "hover end hides the tip when nothing is focused")


func test_term_tip_stays_inside_the_window() -> void:
	# sw-wqc: the tip under a term near the bottom-right edge flips above the
	# term and is clamped, like the mouse tip (sw-dqj).
	var l := _label("Mind the Bad Hit.")
	var win := l.get_viewport_rect()
	l.position = win.end - Vector2(140, 30)
	l.grab_focus()
	await get_tree().process_frame
	l._on_gui_input(_action(&"ui_right"))
	await get_tree().process_frame
	l._place_tip_near(l.term_rect(0))
	var r := Rect2(l._tip.global_position, l._tip.size)
	assert_true(r.end.x <= win.end.x and r.end.y <= win.end.y, "bottom-right inside: %s in %s" % [r, win])
	assert_lt(r.position.y, l.term_rect(0).position.y, "flipped above the term")
