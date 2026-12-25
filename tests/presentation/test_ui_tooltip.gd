extends GutTest
## The tooltip standard (sw-nlv4.11, GDD 08 §8.4): a width cap with
## wrapping, the delay setting, and the header / value / breakdown / hint
## shape with signed, coloured rows.

const SETTINGS := "user://test_settings_tooltip.cfg"
const LONG := "Watch the Creature Arena scenarios in the behaviour workshop: switching, landing and creature duels. Not playable by hand yet."


func before_each() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = SETTINGS
	GameSettings._loaded_from = ""


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS)
	GameSettings.path = "user://settings.cfg"


func test_rows_are_signed_with_a_real_minus() -> void:
	assert_eq(UiTooltip.signed(15, "%"), "+15%")
	assert_eq(UiTooltip.signed(-15, "%"), "−15%")
	assert_eq(UiTooltip.signed(0), "0")
	assert_eq(UiTooltip.signed(2.5), "+2.5")
	assert_true(UiTooltip.is_good(5))
	assert_false(UiTooltip.is_good(-5))
	assert_false(UiTooltip.is_good(5, true), "a higher cost is worse")


func test_breakdown_puts_the_base_first_then_the_largest_change() -> void:
	var rows := UiTooltip.sorted_rows([
		{"label": "Flank", "amount": 5}, {"label": "Cover", "amount": -15},
		{"label": "Base", "amount": 60, "base": true}, {"label": "Fatigue", "amount": -2}])
	assert_eq(rows.map(func(r: Dictionary) -> String: return r["label"]), ["Base", "Cover", "Flank", "Fatigue"])


func _spec() -> Dictionary:
	return {"title": "Hit chance", "value": "50%", "unit": "%", "hint": "Click to lock",
		"rows": [{"label": "Base", "amount": 60, "base": true, "source": "Rifle"},
			{"label": "Cover", "amount": -15, "source": "Forest"}, {"label": "Flank", "amount": 5}]}


func test_the_card_has_the_fixed_shape() -> void:
	var card := UiTooltip.build(_spec())
	add_child_autofree(card)
	assert_not_null(card.find_child("Header", true, false))
	assert_eq((card.find_child("Value", true, false) as Label).text, "50%")
	var grid := card.find_child("Breakdown", true, false) as GridContainer
	var cells: Array = grid.get_children().map(func(c: Label) -> String: return c.text)
	assert_eq(cells, ["Base · Rifle", "60%", "Cover · Forest", "−15%", "Flank", "+5%"])
	assert_eq(grid.get_child(3).theme_type_variation, &"CardBadLabel", "harmful: red and signed")
	assert_eq(grid.get_child(5).theme_type_variation, &"CardGoodLabel", "beneficial: green and signed")
	assert_eq(grid.get_child(1).theme_type_variation, &"CardLabel", "the base is neither")
	await get_tree().process_frame
	assert_lte(card.get_combined_minimum_size().x, UiTooltip.MAX_WIDTH)


func test_more_is_worse_flips_the_colours_not_the_signs() -> void:
	var spec := _spec()
	spec["higher_is_worse"] = true
	var card := UiTooltip.build(spec)
	autofree(card)
	var grid := card.find_child("Breakdown", true, false) as GridContainer
	assert_eq((grid.get_child(3) as Label).text, "−15%")
	assert_eq(grid.get_child(3).theme_type_variation, &"CardGoodLabel")


func test_the_plain_text_form_keeps_the_signs() -> void:
	assert_eq(UiTooltip.text(_spec()), "Hit chance\n50%\nBase  60%  (Rifle)\nCover  −15%  (Forest)\nFlank  +5%\nClick to lock")


func test_a_long_breakdown_is_cut_to_six_rows() -> void:
	var rows: Array = []
	for i in 9:
		rows.append({"label": "Row %d" % i, "amount": i + 1})
	assert_string_contains(UiTooltip.text({"rows": rows}), "+3 more")
	var card := UiTooltip.build({"rows": rows})
	autofree(card)
	assert_eq((card.find_child("Breakdown", true, false) as GridContainer).get_child_count(), UiTooltip.MAX_ROWS * 2)


func test_a_long_plain_tooltip_wraps_at_the_cap_and_a_short_one_does_not() -> void:
	var long := Label.new()
	long.text = LONG
	long.theme_type_variation = &"TooltipLabel"
	add_child_autofree(long)
	UiTooltip.wrap_label(long)
	assert_eq(long.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	assert_eq(long.custom_minimum_size.x, UiTooltip.MAX_WIDTH)
	await get_tree().process_frame
	assert_lte(long.get_combined_minimum_size().x, UiTooltip.MAX_WIDTH)
	assert_gt(long.get_line_count(), 1, "it wraps instead of spanning the window")
	var short := Label.new()
	short.text = "Quit"
	add_child_autofree(short)
	UiTooltip.wrap_label(short)
	assert_eq(short.autowrap_mode, TextServer.AUTOWRAP_OFF)


func test_godots_own_tooltip_label_is_wrapped_as_it_enters_the_tree() -> void:
	UiTooltip.install(get_tree())
	var panel := PopupPanel.new()
	panel.theme_type_variation = &"TooltipPanel"
	var l := Label.new()
	l.theme_type_variation = &"TooltipLabel"
	l.text = LONG
	panel.add_child(l)
	add_child_autofree(panel)
	assert_eq(l.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)


func test_a_tooltip_names_the_key_as_it_opens() -> void:
	UiTooltip.install(get_tree())
	var host: Button = add_child_autofree(Button.new())
	host.tooltip_text = "Move the panels ({key.arrange_panels})"  # written before the screen has keys
	var k := DefaultKeys.arena()
	var l := Label.new()
	l.theme_type_variation = &"TooltipLabel"
	l.text = host.tooltip_text
	add_child_autofree(l)
	assert_eq(l.text, "Move the panels (%s)" % k.text_of(&"arrange_panels"))
	UiFocusTip.show_for(host)
	assert_eq(UiFocusTip.tip_of(host)._text.text, l.text, "on keyboard focus too")


func test_the_delay_setting_holds_the_tooltip_back() -> void:
	assert_eq(float(GameSettings.value("tooltip_delay")), 0.4, "about 400 ms by default")
	assert_eq(float(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec")), 0.0,
		"Godot's own delay is off; the setting does the waiting")
	GameSettings.set_value("tooltip_delay", 0.2)
	UiTooltip._last_closed_ms = -1000000
	UiTooltip.install(get_tree())
	var panel := PopupPanel.new()
	panel.theme_type_variation = &"TooltipPanel"
	add_child_autofree(panel)
	panel.show()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(panel.visible, "held hidden at first")
	await get_tree().create_timer(0.35).timeout
	assert_true(panel.visible, "shown once the delay has passed")


## Placement (sw-o0oz): a tooltip never covers what it describes.
func test_a_tooltip_sits_beside_its_object_never_over_it() -> void:
	var win := Rect2(0, 0, 1280, 720)
	var box := Vector2(300, 90)
	for x in range(0, 1280, 80):
		for y in range(0, 720, 60):
			var obj := Rect2(x, y, 64, 32)
			var p := obj.get_center()
			var o := UiTooltip.hovered(obj, p, win)
			var at: Vector2 = UiTooltip.beside(o, box, win, p)["position"]
			var tip := Rect2(at, box)
			assert_true(win.encloses(tip), "inside the window for %s" % obj)
			assert_false(tip.intersects(obj), "never over the object at %s" % obj)
			assert_false(tip.has_point(p), "never over the pointer at %s" % obj)


func test_below_first_then_above_right_left() -> void:
	var win := Rect2(0, 0, 1280, 720)
	var box := Vector2(200, 80)
	var mid := Rect2(600, 300, 80, 30)
	assert_eq(UiTooltip.beside(mid, box, win, mid.get_center())["side"], UiTooltip.Side.BELOW)
	var low := Rect2(600, 680, 80, 30)
	assert_eq(UiTooltip.beside(low, box, win, low.get_center())["side"], UiTooltip.Side.ABOVE)
	var tall := Rect2(100, 0, 60, 720)
	assert_eq(UiTooltip.beside(tall, box, Rect2(0, 0, 1280, 720), Vector2(130, 300), UiTooltip.ORDER)["side"], UiTooltip.Side.RIGHT,
		"a full-height column: beside it")


func test_a_control_too_big_to_be_one_object_stands_in_as_the_pointer() -> void:
	var win := Rect2(0, 0, 1280, 720)
	var o := UiTooltip.hovered(win, Vector2(640, 360), win)
	assert_lt(o.size.x, 100.0, "a whole-window map is not the object")
	assert_true(o.has_point(Vector2(640, 360)))
	assert_true(o.encloses(Rect2(Vector2(640, 360), UiTooltip.CURSOR)), "the cursor's arrow is kept clear")


func test_a_list_tooltip_describes_the_row_under_the_pointer() -> void:
	var il := ItemList.new()
	il.size = Vector2(200, 300)
	for i in 6:
		il.add_item("Row %d" % i)
	add_child_autofree(il)
	await get_tree().process_frame
	var r := UiTooltip.item_rect(il, il.get_item_rect(3).get_center())
	assert_lt(r.size.y, 100.0, "one row, not the list")
	assert_true(r.has_point(il.get_item_rect(3).get_center()))
	assert_eq(UiTooltip.item_rect(il, Vector2(100, 290)), Rect2(Vector2.ZERO, il.size), "below the rows: the list")


func test_godots_own_tooltip_moves_beside_its_control() -> void:
	UiTooltip.install(get_tree())
	var b := Button.new()
	b.text = "Recruit"
	b.position = Vector2(300, 200)
	b.size = Vector2(120, 40)
	add_child_autofree(b)
	var panel := PopupPanel.new()
	panel.theme_type_variation = &"TooltipPanel"
	panel.add_child(UiTheme.label("Add this creature to your lineup"))
	b.add_child(panel)
	panel.position = Vector2i(310, 210)  # where Godot puts it: on the button
	panel.size = Vector2i(220, 40)
	panel.show()
	await get_tree().process_frame
	await get_tree().process_frame
	var tip := Rect2(Vector2(panel.position), Vector2(panel.size))
	assert_false(tip.intersects(b.get_global_rect()), "moved off the button: %s" % tip)
	assert_true(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).encloses(tip))
