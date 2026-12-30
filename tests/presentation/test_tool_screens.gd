extends GutTest
## The tool screens' polish (sw-nlv4.14, audit E1-E4, A1, A2; GDD 08 §8.1,
## §8.2, §8.4, §8.5, §8.6): an outer margin, a label beside every dropdown,
## names at rest with ids in tooltips, empty states that say what to do, a
## Play button in the arena, probe rows with their whole text in a tooltip,
## and toggled-on drawn apart from focus.

const WORKSHOP_SCENE := "res://src/presentation/workshop/behaviour_workshop.tscn"
const SCENARIO := "res://data/sim/workshop/dps_orders.json"


func _panel() -> WarDataPanel:
	var p := WarDataPanel.new()
	add_child_autofree(p)
	return p


func _workshop(path: String = SCENARIO) -> BehaviourWorkshop:
	var w: BehaviourWorkshop = (load(WORKSHOP_SCENE) as PackedScene).instantiate()
	w.scenario_path = path
	add_child_autofree(w)
	return w


func _all(node: Node, type: String) -> Array[Node]:
	var out: Array[Node] = []
	for c in node.find_children("*", type, true, false):
		out.append(c)
	return out


## A dropdown is labelled when its row starts with a Label.
func _labelled(o: OptionButton) -> bool:
	var row := o.get_parent()
	return row is HBoxContainer and row.get_child(0) is Label and row.get_child(0) != o


func test_names_read_as_words() -> void:
	assert_eq(ToolUi.humanize("battle_map"), "Battle map")
	assert_eq(ToolUi.humanize("defs/terrain.json"), "Terrain")
	assert_eq(BehaviourWorkshop.scenario_name("arena_barrier_road", "arena"), "Barrier road")
	assert_eq(BehaviourWorkshop.screen_title("arena"), "Creature Arena")


func test_war_data_has_an_outer_margin() -> void:
	var p := _panel()
	var m := p.get_child(0) as MarginContainer
	assert_not_null(m, "the panel's content sits in a margin")
	if m != null:
		assert_gte(m.get_theme_constant("margin_left"), 8)
		assert_gte(m.get_theme_constant("margin_bottom"), 8)


func test_the_package_shows_by_name_with_its_folder_in_the_tooltip() -> void:
	var p := _panel()
	assert_eq(p._package.text, WarDataPanel.package_name("res://data/packages/core"))
	assert_false(p._package.text.begins_with("res://"), "no path at rest")
	assert_eq(ToolUi.selected_id(p._package), "res://data/packages/core")
	assert_eq(p._package.get_item_tooltip(p._package.selected), "res://data/packages/core")


func test_the_template_tree_shows_names_and_kinds_in_words() -> void:
	var p := _panel()
	var kind := p._tree.get_root().get_first_child()
	assert_false(kind.get_text(0).contains("_"), "kind headings in words: %s" % kind.get_text(0))
	var found := false
	var k := p._tree.get_root().get_first_child()
	while k != null:
		var it := k.get_first_child()
		while it != null:
			if it.get_metadata(0) == "crossroads_map":
				found = true
				assert_eq(it.get_text(0), "Crossroads", "the map's name at rest")
				assert_true(it.get_tooltip_text(0).contains("crossroads_map"), "its id in the tooltip")
			it = it.get_next()
		k = k.get_next()
	assert_true(found, "the tree lists crossroads_map")


func test_the_template_tab_has_an_empty_state_until_a_template_is_chosen() -> void:
	var p := _panel()
	assert_true(p._template_empty.visible, "the empty state shows")
	assert_true(p._template_empty.text.contains("Pick one in the list on the left"), "and says what to do")
	assert_false(p._template_body.visible, "no empty table")
	p.select("crossroads_map")
	assert_false(p._template_empty.visible)
	assert_true(p._template_body.visible)
	assert_true(p._info.text.begins_with("Crossroads"), p._info.text)
	assert_true(p._info.tooltip_text.contains("crossroads_map"), "the id is in the tooltip")


func test_the_new_template_file_is_a_labelled_name() -> void:
	var p := _panel()
	assert_true(_labelled(p._new_file))
	assert_false(p._new_file.text.ends_with(".json"), "a file name, not its path: %s" % p._new_file.text)
	assert_true(ToolUi.selected_id(p._new_file).ends_with(".json"), "the path is the item's id")


func test_the_triggers_tab_says_what_to_pick() -> void:
	var p := _panel()
	assert_true(_labelled(p._owners), "the map or scenario picker is labelled")
	assert_true(_labelled(p._trig_pick), "the trigger picker is labelled")
	assert_eq(p._owners.selected, -1, "nothing drawn before a choice")
	assert_true(p._trig_empty.visible, "the graph's place has an empty state")
	assert_true(p._trig_empty.text.contains("Choose a map or scenario"), p._trig_empty.text)
	assert_true(p._trig_pick.disabled, "no trigger to pick yet")
	assert_true(p._trig_pick._get_tooltip(Vector2.ZERO).contains("first"), "and the greyed-out picker says why")
	var owner := ToolUi.id_at(p._owners, 0)
	p._owners.select(0)
	p._owners.item_selected.emit(0)
	await get_tree().process_frame
	assert_eq(p._graph_owner, owner)
	assert_false(p._trig_empty.visible, "the graph replaces the empty state")
	assert_false(p._trig_pick.disabled)
	assert_ne(p._owners.text, owner, "the owner shows by name")
	assert_true(p._owners._get_tooltip(Vector2.ZERO).contains(owner), "with its id in the tooltip")


func test_the_dialogues_tab_is_labelled_with_an_empty_state() -> void:
	var p := _panel()
	assert_true(_labelled(p._dialogues))
	assert_true(p._dlg_empty.visible)
	assert_false(p._dlg_empty.text.is_empty())


func test_every_painter_dropdown_is_labelled() -> void:
	var p := _panel()
	for painter: Control in [p.painter(), p.world_painter()]:
		for o in _all(painter, "OptionButton"):
			assert_true(_labelled(o as OptionButton), "%s: '%s' has a label" % [painter.name, (o as OptionButton).tooltip_text])


func test_the_maps_tab_shows_names_and_a_greyed_scenario_picker_without_a_map() -> void:
	var p := _panel()
	var mp := p.painter()
	assert_eq(mp._maps.selected, -1)
	assert_eq(mp._maps.text, "Choose a map", "the empty map picker says what to do")
	assert_true(mp._scenarios.disabled, "no scenario without a map")
	assert_true(mp._scenarios._get_tooltip(Vector2.ZERO).contains("Open a map first"), "and it says why")
	var i := ToolUi.index_of(mp._maps, "crossroads_map")
	assert_eq(mp._maps.get_item_text(i), "Crossroads", "maps by name")
	assert_true(mp.open_map("crossroads_map"))
	assert_false(mp._scenarios.disabled)
	assert_eq(mp._maps.text, "Crossroads")
	for f in mp._features.item_count:
		assert_false(mp._features.get_item_text(f).contains("("), "features by name: %s" % mp._features.get_item_text(f))
		assert_true(mp._features.get_item_tooltip(f).begins_with("Id: "))


func test_the_arena_has_a_margin_and_a_play_button() -> void:
	var w := _workshop()
	assert_true(w.get_child(1) is MarginContainer, "the screen sits in a margin")
	assert_not_null(w._play)
	assert_eq(w._play.text, "Play")
	assert_true(w._play.tooltip_text.contains("Space"), "the button names its key")
	w._play.pressed.emit()
	assert_true(w.playing)
	assert_eq(w._play.text, "Pause")
	w._play.pressed.emit()
	assert_false(w.playing)
	assert_eq(w._play.text, "Play")


func test_arena_pickers_are_labelled_names() -> void:
	var w := _workshop()
	assert_true(_labelled(w._scenario_pick))
	assert_true(_labelled(w._variant_pick))
	assert_eq(w._variant_pick.text, "Base")
	assert_eq(ToolUi.selected_id(w._variant_pick), "base")


func test_probe_rows_end_in_an_ellipsis_with_the_whole_text_in_the_tooltip() -> void:
	var w := _workshop()
	assert_gt(w._probes.item_count, 0)
	assert_eq(w._probes.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS)
	for i in w._probes.item_count:
		assert_true(w._probes.get_item_tooltip(i).begins_with(w._probes.get_item_text(i)), "row %d's tooltip has its whole text" % i)


func test_layer_toggles_are_not_drawn_like_focus() -> void:
	var w := _workshop()
	var cb := w._layer_box.find_child("Layer_ranges", true, false) as CheckBox
	assert_eq(cb.get_theme_stylebox("pressed"), cb.get_theme_stylebox("normal"), "on shows by the check mark, not an outline")
	assert_ne(cb.get_theme_stylebox("pressed"), cb.get_theme_stylebox("focus"))
