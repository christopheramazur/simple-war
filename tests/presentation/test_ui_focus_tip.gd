extends GutTest
## A pool meter row's ledger tooltip by keyboard (sw-1jy.6): focusing the row
## pops its tooltip beside it (never over it), ui_cancel dismisses it,
## ui_accept brings it back, and losing focus hides it.

const TIP := "Morale: net change by source this battle\nWounds: -7\nDrift toward rest: +2.5"


func _row() -> Control:
	var row := UiPanel._meter({"pool": "morale", "label": "Morale", "pct": 50.0,
		"floors": [0, 25, 75], "text": "50", "tip": TIP})
	row.position = Vector2(100, 100)
	row.size = Vector2(300, 20)
	add_child_autofree(row)
	return row


func _action(name: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = name
	ev.pressed = true
	return ev


func test_meter_row_is_a_focus_stop_with_the_ledger_tip() -> void:
	var row := _row()
	assert_eq(row.focus_mode, Control.FOCUS_ALL)
	assert_eq(row.tooltip_text, TIP)
	assert_null(UiFocusTip.tip_of(row), "no tip node until it is shown")


func test_keyboard_focus_pops_the_tip_beside_the_row() -> void:
	var row := _row()
	row.grab_focus()
	await get_tree().process_frame
	var tip := UiFocusTip.tip_of(row)
	assert_not_null(tip, "focus made the tip")
	assert_true(tip.visible, "focus shows the tip")
	assert_eq(tip._text.text, TIP, "the exact ledger text")
	var r := row.get_global_rect()
	assert_false(r.intersects(tip.get_global_rect()), "beside the row, not over it")
	assert_almost_eq(tip.global_position.x, r.position.x, 0.5, "lined up with the row")


func test_cancel_dismisses_accept_restores_focus_loss_hides() -> void:
	var row := _row()
	var other := Button.new()
	add_child_autofree(other)
	row.grab_focus()
	await get_tree().process_frame
	var tip := UiFocusTip.tip_of(row)
	row.gui_input.emit(_action(&"ui_cancel"))
	assert_false(tip.visible, "ui_cancel dismisses")
	row.gui_input.emit(_action(&"ui_accept"))
	assert_true(tip.visible, "ui_accept brings it back")
	other.grab_focus()
	await get_tree().process_frame
	assert_false(tip.visible, "focus moving on hides it")


func test_a_row_without_a_tip_shows_nothing() -> void:
	var row := UiPanel._meter({"pool": "hp", "label": "HP", "pct": 10.0, "floors": [0], "text": "1"})
	add_child_autofree(row)
	row.grab_focus()
	await get_tree().process_frame
	assert_null(UiFocusTip.tip_of(row))
