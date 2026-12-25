extends GutTest
## PinCard (sw-vwye.4, GDD 08 §8.3a, §8.4): hover cards shown after the
## tooltip delay beside their target, kept while hovered, on the way, held or
## locked, and turned into a panel by Pin. The card's clock is driven by
## `tick` so nothing here waits on real time.

const WINDOW := Vector2(1280, 720)
const TARGET := Rect2(100, 100, 60, 60)
const ON_TARGET := Vector2(130, 130)
const FAR := Vector2(600, 650)

var card: PinCard


func before_each() -> void:
	var host := Control.new()
	host.size = WINDOW
	add_child_autofree(host)
	card = PinCard.new()
	card.auto_tick = false
	card.delay_override = 0.4
	host.add_child(card)
	card.size = WINDOW


func _content(text: String = "Frontier town") -> Control:
	var col := VBoxContainer.new()
	col.add_child(Label.new())
	(col.get_child(0) as Label).text = text
	var b := Button.new()
	b.name = "Buy"
	b.text = "Buy"
	col.add_child(b)
	return col


## Shows a card for `key` over TARGET and lets the delay pass.
func _open(key: Variant = &"a", rect: Rect2 = TARGET) -> void:
	card.show_for(key, rect, _content())
	card.tick(0.5, rect.get_center())


func _press(button: MouseButton, at: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = at
	ev.global_position = at
	card._input(ev)


func test_shows_after_the_delay_and_sooner_for_a_neighbour() -> void:
	card.show_for(&"a", TARGET, _content())
	card.tick(0.3, ON_TARGET)
	assert_false(card.is_shown(), "not before the delay")
	assert_eq(card.pending_key(), &"a")
	card.tick(0.15, ON_TARGET)
	assert_true(card.is_shown(), "after 400 ms")
	assert_eq(card.shown_key(), &"a")
	card.hide_for(&"a")
	card.tick(0.016, FAR)
	assert_false(card.is_shown(), "left for somewhere else")
	var next := Rect2(300, 300, 60, 60)
	card.show_for(&"b", next, _content())
	card.tick(0.16, next.get_center())
	assert_true(card.is_shown(), "a neighbour within 500 ms waits only 150 ms")


func test_uses_the_tooltip_delay_setting_by_default() -> void:
	card.delay_override = -1.0
	card.show_for(&"a", TARGET, _content())
	card.tick(UiTooltip.delay() - 0.05, ON_TARGET)
	assert_false(card.is_shown())
	card.tick(0.1, ON_TARGET)
	assert_true(card.is_shown())


func test_placement_right_left_below_above_and_clamped() -> void:
	var bounds := Rect2(Vector2.ZERO, WINDOW)
	var size := Vector2(300, 200)
	var r := PinCard.place(TARGET, size, bounds)
	assert_eq(r["side"], PinCard.Placement.RIGHT)
	assert_eq(r["position"], Vector2(TARGET.end.x + PinCard.GAP, TARGET.position.y))
	var at_edge := Rect2(1100, 100, 60, 60)
	r = PinCard.place(at_edge, size, bounds)
	assert_eq(r["side"], PinCard.Placement.LEFT, "no room on the right")
	var wide := Rect2(200, 100, 900, 60)
	r = PinCard.place(wide, size, bounds)
	assert_eq(r["side"], PinCard.Placement.BELOW, "no room either side")
	var low_wide := Rect2(200, 600, 900, 60)
	r = PinCard.place(low_wide, size, bounds)
	assert_eq(r["side"], PinCard.Placement.ABOVE)
	var low := Rect2(100, 690, 60, 20)
	r = PinCard.place(low, size, bounds)
	var pos: Vector2 = r["position"]
	assert_eq(pos.y + size.y, WINDOW.y - PinCard.EDGE, "clamped to the bottom edge")
	for t: Rect2 in [TARGET, at_edge, wide, low_wide, low, Rect2(0, 0, 20, 20), Rect2(1250, 690, 30, 30)]:
		var p := PinCard.place(t, size, bounds)
		var placed := Rect2(p["position"], size)
		assert_false(placed.intersects(t), "never over the target %s" % t)
		assert_true(bounds.encloses(placed), "inside the window for %s" % t)


func test_of_the_sides_that_fit_it_takes_the_one_that_hides_least() -> void:
	var bounds := Rect2(Vector2.ZERO, WINDOW)
	var size := Vector2(200, 100)
	var target := Rect2(600, 300, 80, 80)
	var right := Rect2(690, 310, 120, 24)
	assert_eq(PinCard.place(target, size, bounds, [right])["side"], PinCard.Placement.LEFT, "the words on the right stay readable")
	var left := Rect2(300, 200, 295, 300)
	assert_eq(PinCard.place(target, size, bounds, [right, left])["side"], PinCard.Placement.BELOW)
	var foot := Rect2(400, 390, 500, 300)
	var head := Rect2(400, 0, 500, 295)
	assert_eq(PinCard.place(target, size, bounds, [right, left, foot, head])["side"], PinCard.Placement.RIGHT, "nowhere is free: where it hides least")


func test_a_live_card_asks_what_to_keep_off() -> void:
	card.avoid = func() -> Array: return [Rect2(TARGET.end.x, TARGET.position.y, 200, 40)]
	_open()
	assert_ne(card.side(), PinCard.Placement.RIGHT)


func test_live_card_sits_beside_its_target_inside_the_window() -> void:
	var near_corner := Rect2(1200, 650, 50, 50)
	_open(&"a", near_corner)
	var r := card.card_rect()
	assert_true(r.size.x > 0 and r.size.x <= PinCard.MAX_WIDTH + 1.0, "at most MAX_WIDTH wide")
	assert_false(r.intersects(near_corner))
	assert_true(Rect2(Vector2.ZERO, WINDOW).encloses(r))


func test_grace_path_keeps_it_on_the_way_to_the_card() -> void:
	_open()
	var r := card.card_rect()
	assert_eq(card.side(), PinCard.Placement.RIGHT)
	var gap := Vector2(TARGET.end.x + PinCard.GAP * 0.5, ON_TARGET.y)
	card.hide_for(&"a")
	card.tick(0.1, gap)
	assert_true(card.is_shown(), "between the target and the card")
	card.tick(0.1, r.get_center())
	assert_true(card.is_shown(), "reached the card")
	card.tick(2.0, r.get_center())
	assert_true(card.is_shown(), "stays while hovered")
	card.tick(0.016, FAR)
	assert_false(card.is_shown(), "leaving the card closes it")


func test_leaving_the_target_away_from_the_card_closes_it() -> void:
	_open()
	card.tick(0.016, Vector2(TARGET.position.x - 30, ON_TARGET.y))
	assert_false(card.is_shown(), "left on the far side")


func test_grace_path_times_out() -> void:
	_open()
	var gap := Vector2(TARGET.end.x + PinCard.GAP * 0.5, ON_TARGET.y)
	card.tick(0.016, gap)
	assert_true(card.is_shown())
	card.tick(0.2, gap)
	card.tick(0.2, gap)
	assert_false(card.is_shown(), "lingering short of the card")


func test_hold_keeps_it_where_it_is() -> void:
	_open()
	var before := card.card_rect()
	card.set_held(true)
	card.tick(0.016, FAR)
	card.tick(1.0, FAR)
	assert_true(card.is_shown(), "held")
	assert_true(card.is_pinned())
	assert_eq(card.card_rect(), before, "did not move")
	assert_false(card.show_for(&"b", Rect2(500, 500, 40, 40), _content()), "held: a new target waits")
	assert_eq(card.shown_key(), &"a")
	card.set_held(false)
	card.tick(0.016, FAR)
	assert_false(card.is_shown(), "released away from it")


func test_hold_action_keeps_it() -> void:
	var g := DefaultKeys.card_keys(GuideKeys.new("Cards"))
	assert_true(g.actions.has(&"hold_card"))
	assert_eq(((g.keys[&"hold_card"] as Array)[0] as GUIDEInputKey).key, KEY_ALT, "Alt by default")
	assert_gt((g.pads[&"hold_card"] as Array).size(), 0, "a pad input too")
	assert_true(DefaultKeys.war_room().actions.has(&"hold_card"), "bound in the war room")
	card.hold_action = g.actions[&"hold_card"]
	assert_false(card.is_held(), "not held at rest")


func test_middle_click_locks_and_unlocks() -> void:
	_open()
	watch_signals(card)
	var centre := card.card_rect().get_center()
	_press(MOUSE_BUTTON_MIDDLE, centre)
	assert_true(card.is_locked())
	assert_signal_emitted_with_parameters(card, "lock_changed", [true])
	assert_true((card.find_child("LockMark", true, false) as Control).visible, "lock mark shows")
	card.tick(0.016, FAR)
	card.tick(1.0, FAR)
	assert_true(card.is_shown(), "locked")
	assert_false(card.show_for(&"b", Rect2(500, 500, 40, 40), _content()), "locked: a new target waits")
	card.tick(0.016, centre)
	_press(MOUSE_BUTTON_MIDDLE, centre)
	assert_false(card.is_locked(), "middle click again unlocks")
	assert_true(card.is_shown(), "still hovered")
	card.tick(0.016, FAR)
	assert_false(card.is_shown())


func test_click_outside_closes_a_locked_card() -> void:
	_open()
	_press(MOUSE_BUTTON_MIDDLE, card.card_rect().get_center())
	_press(MOUSE_BUTTON_LEFT, FAR)
	assert_false(card.is_shown())


func test_click_on_the_card_or_its_target_keeps_a_hover_card() -> void:
	_open()
	_press(MOUSE_BUTTON_LEFT, card.card_rect().get_center())
	assert_true(card.is_shown(), "a click on the card")
	_press(MOUSE_BUTTON_LEFT, ON_TARGET)
	assert_true(card.is_shown(), "a click on the target (selecting it)")


func test_esc_closes() -> void:
	_open()
	_press(MOUSE_BUTTON_MIDDLE, card.card_rect().get_center())
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	card._input(ev)
	assert_false(card.is_shown())
	assert_false(card.is_locked())


func test_a_new_target_replaces_a_card_that_does_not_stay() -> void:
	_open()
	var b := Rect2(400, 400, 60, 60)
	card.tick(0.016, b.get_center())
	assert_false(card.is_shown(), "the pointer left for b")
	assert_true(card.show_for(&"b", b, _content()))
	card.tick(0.16, b.get_center())
	assert_eq(card.shown_key(), &"b")


func test_a_new_target_waits_while_the_card_is_hovered() -> void:
	_open()
	var r := card.card_rect()
	card.tick(0.1, r.get_center())
	var b := Rect2(r.position.x, r.end.y + 40, 60, 60)
	assert_false(card.show_for(&"b", b, _content()), "hovered: waits")
	assert_eq(card.queued_key(), &"b")
	card.tick(0.016, b.get_center())
	assert_false(card.is_shown(), "left the card")
	assert_eq(card.pending_key(), &"b", "the waiting target is still under the pointer")
	card.tick(0.16, b.get_center())
	assert_eq(card.shown_key(), &"b")


func test_a_new_target_waits_on_the_grace_path() -> void:
	_open()
	var gap := Vector2(TARGET.end.x + PinCard.GAP * 0.5, ON_TARGET.y)
	card.tick(0.016, gap)
	assert_false(card.show_for(&"b", Rect2(gap - Vector2(2, 2), Vector2(4, 4)), _content()), "heading to the card")
	assert_eq(card.shown_key(), &"a")


func test_same_key_refreshes_the_content_at_once() -> void:
	_open()
	var old := card.content()
	var fresh := _content("Frontier town (2)")
	assert_true(card.show_for(&"a", TARGET, fresh))
	assert_eq(card.content(), fresh)
	await get_tree().process_frame
	assert_false(is_instance_valid(old), "the old content is freed")


func test_pin_requests_a_panel_and_hands_over_the_content() -> void:
	_open()
	watch_signals(card)
	var taken: Array = []
	card.pin_requested.connect(func(_k: Variant) -> void: taken.append(card.take_content()))
	(card.find_child("Pin", true, false) as Button).pressed.emit()
	assert_signal_emitted_with_parameters(card, "pin_requested", [&"a"])
	assert_signal_emitted(card, "dismissed")
	assert_false(card.is_shown())
	assert_eq(taken.size(), 1)
	await get_tree().process_frame
	assert_true(is_instance_valid(taken[0]), "the caller owns the content now")
	(taken[0] as Node).free()


func test_pin_button_is_optional() -> void:
	card.show_pin = false
	_open()
	assert_false((card.find_child("Header", true, false) as Control).visible)


func test_show_now_opens_at_once_and_takes_focus() -> void:
	var c := _content()
	card.show_now(TARGET, c, &"inspect")
	assert_true(card.is_shown(), "no delay for focus or an inspect button")
	assert_eq(card.shown_key(), &"inspect")
	assert_true(card.focus_card())
	assert_eq(get_viewport().gui_get_focus_owner(), c.get_node("Buy"))
	card.hide_for(&"inspect")
	card.tick(0.016, FAR)
	assert_true(card.is_shown(), "focus is inside the card")
	c.get_node("Buy").release_focus()
	card.tick(0.016, FAR)
	assert_false(card.is_shown(), "focus and the pointer are elsewhere")


func test_show_now_stays_until_released() -> void:
	card.show_now(TARGET, _content())
	card.tick(1.0, FAR)
	assert_true(card.is_shown(), "a focus card ignores the pointer")
	card.hide_for(&"focus")
	card.tick(0.016, FAR)
	assert_false(card.is_shown())


func test_hide_before_the_delay_drops_the_request() -> void:
	var c := _content()
	card.show_for(&"a", TARGET, c)
	card.hide_for(&"a")
	card.tick(1.0, ON_TARGET)
	assert_false(card.is_shown())
	await get_tree().process_frame
	assert_false(is_instance_valid(c), "dropped content is freed")


## Key reminders (sw-af41): the pin key in the Pin button's corner, the hold
## key and the middle click beside it; the pin key pins as the button does.
func test_the_header_reminds_of_the_keys_and_the_pin_key_pins() -> void:
	card.pin_key = "P"
	card.hold_key = "Alt"
	_open()
	var pin := card.find_child("Pin", true, false) as Button
	var corner := pin.get_node_or_null(^"KeyHint") as Label
	assert_not_null(corner, "a key in the Pin button's corner")
	assert_eq(corner.text, "P")
	assert_eq(corner.mouse_filter, Control.MOUSE_FILTER_IGNORE, "it never takes the pointer")
	assert_lt(corner.modulate.a, 1.0, "faint")
	var hint := card.find_child("KeyHint", true, false) as Label
	assert_string_contains(hint.text, "hold Alt")
	assert_string_contains(hint.text, "middle-click")
	card.set_locked(true)
	assert_string_contains(hint.text, "unlock")
	card.set_locked(false)
	watch_signals(card)
	assert_true(card.pin())
	assert_signal_emitted_with_parameters(card, "pin_requested", [&"a"])
	assert_false(card.is_shown())
	assert_false(card.pin(), "nothing shows: nothing to pin")
