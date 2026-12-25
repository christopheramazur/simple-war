extends GutTest
## The overworld hex hover card (sw-3zs, sw-vwye.6): a PinCard beside the hex
## under the cursor. It goes when the view stops being the overworld, it is
## only as tall as its text, it offers orders for the player's own sites,
## and Pin makes it a panel of its own.

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const SETTINGS := "user://test_settings_hover.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"


## The demo room (player 1 in two battles), with the cursor resting on the
## hex of one of the player's own commanders, and the card's delay run out.
func _hovering() -> WarRoom:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	w._hex_card.auto_tick = false
	var plot: int = w.driver.session.observe(1)["commanders"].filter(
		func(c: Dictionary) -> bool: return c["player"] == 1)[0]["plot"]
	w._main._hover_plot = plot
	w._main.hex_hovered.emit(plot)
	w._hex_card.tick(5.0, _on_hex(w))
	return w


func _on_hex(w: WarRoom) -> Vector2:
	return w._main.plot_rect(w._hover_plot).get_center()


func test_the_card_shows_beside_the_hex_and_fits_its_text() -> void:
	var w := _hovering()
	assert_true(w._hex_card.is_shown())
	assert_true(w._hex_card.is_visible_in_tree())
	await wait_frames(4)
	var card := w._hex_card.card_rect()
	assert_lt(card.size.y, 360.0, "a few lines of text, not a column")
	assert_false(card.intersects(w._main.plot_rect(w._hover_plot)), "never over the hex it describes")


## The same hex asked for again (every refresh of the screen does) gives the
## card new content of the same size.
func test_a_refreshed_card_still_fits_its_text() -> void:
	var w := _hovering()
	await wait_frames(6)
	var fitted := w._hex_card.card_rect().size
	assert_lt(fitted.y, 360.0)
	w._on_hex_hovered(w._hover_plot)
	await wait_frames(6)
	assert_eq(w._hex_card.card_rect().size, fitted)


func test_entering_a_battle_with_the_cursor_on_the_map_hides_the_card() -> void:
	var w := _hovering()
	assert_true(w.contexts.tab_in())
	await wait_frames(2)
	assert_false(w._hex_card.is_visible_in_tree())
	w.contexts.exit()
	await wait_frames(2)
	assert_false(w._hex_card.is_visible_in_tree(), "not back until the cursor is on a hex again")


func test_the_cursor_leaving_the_map_hides_the_card() -> void:
	var w := _hovering()
	w._main.notification(Control.NOTIFICATION_MOUSE_EXIT)
	assert_eq(w._hover_plot, -1)
	w._hex_card.tick(1.0, Vector2(-500, -500))
	assert_false(w._hex_card.is_shown())


func test_holding_keeps_the_card_when_the_cursor_moves_away() -> void:
	var w := _hovering()
	w._hex_card.set_held(true)
	w._main.notification(Control.NOTIFICATION_MOUSE_EXIT)
	w._hex_card.tick(1.0, Vector2(-500, -500))
	assert_true(w._hex_card.is_shown(), "Alt held: it stays where it is")
	w._hex_card.set_held(false)
	w._hex_card.tick(1.0, Vector2(-500, -500))
	assert_false(w._hex_card.is_shown())


## Overworld playback keeps the hex card (sw-bafi.9 U1 C8: information views
## stay open while a turn plays out).
func test_overworld_playback_keeps_the_card() -> void:
	var w := _hovering()
	w.turn_seconds = 5.0
	for i in 4:  # past any reaction window, until the turn has resolved
		if not w.playing():
			w.end_turn_requested.emit()
	assert_true(w.playing())
	w._hex_card.tick(0.1, _on_hex(w))
	assert_true(w._hex_card.is_shown(), "the card stays during overworld playback")
	w.skip_playback()
	w._hex_card.tick(0.1, _on_hex(w))
	assert_true(w._hex_card.is_shown(), "the cursor never left the hex")


func test_pin_makes_the_card_a_panel() -> void:
	var w := _hovering()
	var before := w.layout.frames.frames.size()
	var place := w.client.names.heading(int(w._hex_card.shown_key().get_slice(":", 1)))
	w._hex_card.pin_requested.emit(w._hex_card.shown_key())
	await wait_frames(2)
	assert_eq(w.layout.frames.frames.size(), before + 1, "a pinned panel")
	var f: UiFrame = w.layout.frames.frames[-1]
	assert_true(f.visible)
	assert_string_contains(str(f.pages()[0]["title"]), place)
	assert_not_null(f.find_child("Close", true, false), "a pinned panel can be closed")
	assert_false(w.layout.frames.to_data().any(func(d: Dictionary) -> bool: return d.get("transient", false)), "and is not saved")
	w.layout.frames.close_pinned(f)
	assert_eq(w.layout.frames.frames.size(), before)


func test_an_own_site_offers_its_orders() -> void:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	var obs: Dictionary = w.driver.session.observe(1)
	var own := -1
	for p: int in (obs["plots"] as Dictionary):
		var info := w.client.inspect_plot(p)
		for f: Dictionary in info.get("features", []):
			if int(f.get("owner", 0)) == 1:
				own = p
	if own < 0:
		pass_test("the demo gives player 1 no site")
		return
	var content := w._hex_content(w.client.inspect_plot(own))
	autofree(content)
	var buttons := content.find_children("*", "Button", true, false)
	assert_false(buttons.is_empty(), "an orders button per own site")
	assert_string_contains((buttons[0] as Button).text, "Orders for")
