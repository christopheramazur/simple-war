extends GutTest
## The Creature Arena on the war room's shared pieces (sw-l1su.89 to .93):
## movable frames from data/ui/layouts/creature_arena.json, the war room's
## squad card, drag-box selection with the view's range and sight rings,
## Space to fight the turn, same-kind creatures told apart, element badges,
## terrain explained, and a camera that pans past the field's edge.

const SCENE := "res://src/presentation/arena/creature_arena.tscn"


func _battle(format: String, ids: Array) -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format(format)
	for id: String in ids:
		a.recruit(id)
	assert_true(a.start_battle(), "the battle starts")
	await wait_process_frames(3)
	return a


func _mine_on_field(a: CreatureArena) -> Array:
	var out := []
	for c: Dictionary in a.arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			out.append(String(c["key"]))
	return out


func test_the_battle_screen_is_laid_out_as_movable_frames() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	assert_not_null(a.battle._layout, "built from a layout")
	var ids := []
	for f: UiFrame in a.battle._layout.frames.frames:
		ids.append(String(f.spec["id"]))
		if String(f.spec["id"]) != "squad":
			assert_true(f.visible, "frame %s shows" % f.spec["id"])
	for want: String in ["lineup", "orders", "opponent", "notes", "squad"]:
		assert_has(ids, want)
	assert_false(a.battle._layout.frames.frame("squad").visible, "the card's frame waits for a creature to be picked")
	a.battle.pick(String(a.arena.lineup(ArenaMatch.HUMAN)[0]["key"]))
	await wait_process_frames(2)
	assert_true(a.battle._layout.frames.frame("squad").visible, "and shows once one is")
	a.battle._layout.frames.toggle_arranging()
	assert_true(a.battle._layout.frames.arranging, "the Arrange button and F10 let the player move and resize them")
	a.battle._layout.frames.toggle_arranging()


func test_a_drag_box_selects_own_creatures_and_the_view_rings_them() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	var mine := _mine_on_field(a)
	assert_eq(mine.size(), 2)
	var st := a.arena.state()
	a.battle._on_battle_box(Rect2(0, 0, st.rules.width, st.rules.height), false)
	assert_eq(a.battle.selection.size(), 2, "every own creature on the field is in the box")
	var sids: Array = a.battle._view._overlay.get("selected", [])
	assert_eq(sids.size(), 2, "the view draws their weapon range and sight, as in the war room")
	# One right click on the ground orders the whole selection there.
	a.battle.right_click(a.battle._view.to_view(Vector2(60, 40)))
	for k: String in mine:
		assert_eq(String(a.battle.plan[k]["type"]), ArenaMatch.MOVE, "%s moves" % k)
	a.battle.select_keys([])
	assert_true(a.battle.selection.is_empty())


func test_the_card_is_the_war_rooms_squad_card() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	a.battle.pick(_mine_on_field(a)[0])
	await wait_process_frames(1)
	var key: String = a.battle.picked
	assert_gt(a.battle._squad_panel.get_child_count(), 2, "the selected creature's card is filled")
	assert_true((a.battle._squad_panel.get_child(0) as Label).text.begins_with(a.battle.display_name(key)), "headed by its name")
	assert_false(a.battle._squad_panel._last[2].is_empty(), "with its squad entry: strength, pools, order, weapons")


func test_space_fights_the_turn() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	var turn := a.arena.turn
	a.battle.keys.actions[&"end_turn"].triggered.emit()
	assert_true(a.battle.playing or a.arena.turn > turn, "Space plays the turn")
	a.battle.keys.actions[&"end_turn"].triggered.emit()
	assert_false(a.battle.playing, "and skips the playback when pressed again")


func test_the_same_creature_on_both_sides_is_told_apart() -> void:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 3
	a.set_format("format_2v2")
	a.arena = ArenaMatch.create("format_2v2", ["cragbulk", "cragbulk", "sparkhound"], ["cragbulk", "eddyfin", "duskprowl"], 3)
	assert_true(a.arena.start())
	var names := []
	for c: Dictionary in a.arena.lineup(ArenaMatch.HUMAN):
		names.append(a.battle.display_name(String(c["key"])))
	assert_has(names, "Cragbulk 1")
	assert_has(names, "Cragbulk 2")
	var theirs := a.battle.display_name(String(a.arena.lineup(ArenaMatch.AI)[0]["key"]))
	assert_eq(theirs, "Cragbulk (foe)")


func test_names_carry_an_element_badge_and_a_lineup_slot_shows_its_card() -> void:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	await wait_process_frames(1)
	var card: Control = a._cards[a.roster[0]]
	assert_not_null(_find_class(card, "ElementBadge"), "the roster card shows the element's symbol")
	a.recruit("cragbulk")
	a.recruit("sparkhound")
	a.select("sparkhound")
	var slot := _find(a, "Slot1")
	assert_not_null(slot)
	var portrait := _find_class(slot, "CreaturePortrait") as Control
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	portrait.gui_input.emit(click)
	assert_eq(a.selected, "cragbulk", "clicking a lineup creature brings its data back up")


func test_terrain_is_explained_from_the_rules() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	var r := a.arena.state().rules
	var mud := TerrainText.describe(r, r.feature_ids.find("mud"), "Mud")
	assert_string_contains(String(mud["text"]), "Slow going")
	var boulder := TerrainText.describe(r, r.feature_ids.find("boulder"), "Boulder")
	assert_string_contains(String(boulder["text"]), "Nothing can walk through it")
	assert_string_contains(String(boulder["text"]), "Blocks sight")
	# The legend's items carry those words as tooltips.
	a.battle._view.queue_redraw()
	await wait_process_frames(2)
	assert_false(a.battle._view._legend_items.is_empty(), "the legend lists the field's terrain")
	var it: Dictionary = a.battle._view._legend_items[0]
	var tip := a.battle._view.legend_at((it["rect"] as Rect2).get_center())
	assert_false(String(tip["tip"]["text"]).is_empty(), "hovering a legend item explains it")
	# Every creature names the ground it stands on.
	for k: String in _mine_on_field(a):
		assert_false(a.battle.ground_tag(k).is_empty(), "%s has a ground tag" % k)
	assert_false(a.battle._layer.grounds.is_empty(), "the tags show on the battlefield")


func test_the_fitted_field_pans_until_its_edge_reaches_the_centre() -> void:
	var a := await _battle("format_2v2", ["cragbulk", "sparkhound", "puddlefin"])
	var v := a.battle._view
	var fit := v.battle_area()
	a.battle.keys.actions[&"pan_left"].triggered.emit()
	assert_almost_eq(v.battle_area().position.x, fit.position.x + ArenaBattle.PAN_STEP, 0.5, "the arrows pan a fitted field")
	for _i in 100:
		v.pan_camera(Vector2(-100, 0))
	assert_almost_eq(v.battle_area().position.x, v.view_centre().x, 0.5, "until its west edge is at the centre of the free part of the view")


func _find(n: Node, name: String) -> Node:
	return n.find_child(name, true, false)


func _find_class(n: Node, cls: String) -> Node:
	for c in n.get_children():
		if c.get_script() != null and (c.get_script() as Script).get_global_name() == cls:
			return c
		var deep := _find_class(c, cls)
		if deep != null:
			return deep
	return null
