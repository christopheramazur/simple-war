extends GutTest
## The main menu's flow (sw-nlv4.7, sw-nlv4.9, GDD 08 §8.5): Continue first
## and focused when an autosave exists, one column of entries, Esc focuses
## Quit, the Tools submenu, the skirmish setup overlay (the opponent's line
## at rest, its internals on hover, the seed under Advanced, Start pinned),
## and the saves and replays lists (actions on the selected row only, a
## Delete confirm with Cancel focused, readable names, friendly dates, an
## empty state with a next step).

const SAVES := "user://test_menu_saves"


func before_each() -> void:
	_wipe()
	MatchDriver.save_dir = SAVES
	SkirmishSetup.advanced_open = false
	SkirmishSetup.last = {}


func after_all() -> void:
	_wipe()
	MatchDriver.save_dir = "user://saves"
	SkirmishSetup.advanced_open = false
	SkirmishSetup.last = {}


func _wipe() -> void:
	var d := DirAccess.open(SAVES)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(SAVES)


func _menu() -> MainMenu:
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	return m


func _save(slot: String, profile: String = "profile_turtle", difficulty: String = "") -> String:
	var d := MatchDriver.new(MatchDriver.play_session("skirmish_mirror", 3), 1)
	d.meta = {"map": "skirmish_mirror", "seed": 3, "profile": profile, "difficulty": difficulty, "human": 1}
	return d.save_game(slot)


func _entries(m: MainMenu) -> Array:
	return m.find_child("Entries", true, false).get_children().map(func(c: Node) -> String: return String(c.name))


func _esc() -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = KEY_ESCAPE
	k.physical_keycode = KEY_ESCAPE
	k.pressed = true
	return k


func test_without_an_autosave_the_menu_has_no_continue_and_focuses_story() -> void:
	var m := _menu()
	assert_eq(_entries(m), ["Story", "Skirmish", "CreatureArena", "Load", "Replays", "Tools", "Options"])
	assert_not_null(m.find_child("Quit", true, false))
	assert_null(m.find_child("Arena", true, false), "the arena is under Tools")
	assert_null(m.find_child("Opponent", true, false), "the skirmish setup is its own screen")
	await wait_physics_frames(2)
	assert_eq(get_viewport().gui_get_focus_owner(), m.find_child("Story", true, false))


func test_continue_comes_first_and_focused_when_an_autosave_exists() -> void:
	_save("older")
	_save(MatchDriver.AUTOSAVE)
	var m := _menu()
	assert_eq(_entries(m)[0], "Continue")
	var go_on := m.find_child("Continue", true, false) as Button
	assert_eq(go_on.text, "Continue: Mirror skirmish, turn 1")
	assert_string_contains(go_on.tooltip_text, "vs Defensive")
	await wait_physics_frames(2)
	assert_eq(get_viewport().gui_get_focus_owner(), go_on)


## A save made with other content can't be loaded (its orders would play out
## differently), so the menu says so instead of offering it.
func test_a_game_of_another_version_is_not_offered() -> void:
	_save(MatchDriver.AUTOSAVE)
	_save("mine")
	for slot: String in [MatchDriver.AUTOSAVE, "mine"]:
		var path := SAVES + "/%s.sav" % slot
		var data: Dictionary = MatchDriver._read(path)
		data["meta"].erase("content")  # as saves had none before
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(MatchDriver.MAGIC.to_utf8_buffer())
		f.store_buffer(var_to_bytes(data))
		f.close()
	_save("new")
	var m := _menu()
	var go_on := m.find_child("Continue", true, false) as Button
	assert_true(go_on.disabled)
	assert_string_contains(go_on.tooltip_text, "another version")
	await wait_physics_frames(2)
	assert_eq(get_viewport().gui_get_focus_owner(), m.find_child("Story", true, false), "the first entry that does something")
	go_on.mouse_entered.emit()
	assert_string_contains(m._about.text, "can't go on", "said under the menu too")
	var over := m.open_saves()
	var list := over.find_child("List", true, false) as MenuList
	for row in list.rows():
		var old := not String(row.name).ends_with("new")
		assert_eq(MenuList.item_of(row).text.ends_with("older version"), old, row.name)
		assert_eq((row.find_child("Load", true, false) as Button).disabled, old, row.name)
		assert_false((row.find_child("Delete", true, false) as Button).disabled, "it can still be deleted")


func test_esc_at_the_menu_focuses_quit_and_closes_a_window_first() -> void:
	var m := _menu()
	await wait_physics_frames(2)
	var tools := m.open_tools()
	m.ui._unhandled_input(_esc())
	assert_true(tools.is_queued_for_deletion(), "Esc closes the open window")
	await wait_physics_frames(1)
	m._unhandled_input(_esc())
	assert_eq(get_viewport().gui_get_focus_owner(), m.find_child("Quit", true, false))
	assert_true(is_instance_valid(m) and m.is_inside_tree(), "and does not quit")


func test_tools_holds_the_authoring_and_test_screens() -> void:
	var m := _menu()
	var tools := m.open_tools()
	for n: String in ["MapEditor", "Arena", "Workshop"]:
		assert_not_null(tools.find_child(n, true, false), n)
	assert_eq(tools.find_child("Back", true, false).get_parent().name, &"Actions", "Back is pinned")
	assert_eq(m.open_tools(), tools, "one Tools window at a time")


func test_skirmish_setup_shows_a_player_line_and_hides_the_internals() -> void:
	var m := _menu()
	var w := m.open_skirmish()
	assert_eq(m.ui.find(&"skirmish"), w)
	var line := w.find_child("OpponentLine", true, false) as Label
	assert_eq(line.text, "Takes ground and fights when the odds favour it.")
	for internal: String in ["fitness", "Think limit", "Fuzz"]:
		assert_false(line.text.contains(internal), "not at rest: " + internal)
	assert_string_contains(line.tooltip_text, "Think limit", "the details are on hover")
	w.pick_profile("profile_aggressor")
	assert_eq(line.text, "Hunts your forces and keeps up the pressure.", "a style, not how hard it is")
	assert_eq((w.find_child("Map", true, false) as OptionButton).get_item_text(0), "Seeded skirmish", "no developer suffix at rest")


## How hard the opponent is is a choice of its own (sw-mv0m.5): in order, the
## default first chosen, said in words at rest with its limits on hover.
func test_the_difficulty_is_picked_apart_from_the_style() -> void:
	var m := _menu()
	var w := m.open_skirmish()
	var pick := w.find_child("Difficulty", true, false) as OptionButton
	assert_eq(range(pick.item_count).map(func(i: int) -> String: return pick.get_item_text(i)), ["Easy", "Normal", "Hard"])
	assert_eq(w.choice()["difficulty"], "difficulty_normal")
	var said := w.find_child("DifficultyLine", true, false) as Label
	assert_eq(said.text, "Plays its style as it was made: every squad, every reserve.")
	w.pick_profile("profile_turtle", "difficulty_easy")
	assert_eq([w.choice()["profile"], w.choice()["difficulty"]], ["profile_turtle", "difficulty_easy"])
	assert_eq(said.text, "Looks after two squads at a time and sends no reserves into its battles.")
	for limit: String in ["Gives new orders to 2 squads a battle turn.", "Sends no reserves into its battles."]:
		assert_string_contains(said.tooltip_text, limit, "read from what it plays by")
	w.pick_profile("profile_aggressor", "difficulty_hard")
	assert_eq(said.text, "Sends its commanders into a fight as soon as its side is a match for the enemy in sight.")


## The setup keeps its size whatever is chosen (the owner's report on menus
## that jump), and opens on what was played last.
func test_the_setup_stays_put_and_opens_on_the_last_choice() -> void:
	var m := _menu()
	var w := m.open_skirmish()
	await wait_process_frames(3)
	var panel := w._panel
	var rect := panel.get_global_rect()
	for style in w.profiles:
		for level in w.difficulties:
			w.pick_profile(style, level)
			await wait_process_frames(1)
			assert_eq(panel.get_global_rect(), rect, "%s, %s" % [style, level])
	for map in w.maps:
		w.pick_map(map)
		await wait_process_frames(1)
		assert_eq(panel.get_global_rect(), rect, map)
	w.pick_map("skirmish_mirror")
	w.pick_profile("profile_turtle", "difficulty_easy")
	var before := w.choice()
	w.start_requested.disconnect(m.start_skirmish)
	w.start()
	assert_eq(SkirmishSetup.last, before)
	var holder := Control.new()
	add_child_autofree(holder)
	var again := SkirmishSetup.open_over(holder, m._templates, m.profiles, m.maps, m.difficulties)
	for k: String in ["profile", "difficulty", "map"]:
		assert_eq(again.choice()[k], before[k], k)


func test_the_preview_follows_the_map_and_the_seed() -> void:
	var m := _menu()
	var w := m.open_skirmish()
	assert_eq(w.preview._size_line.text, "20 × 10 hexes")
	var shown := w.preview._wanted
	w.preview.roll_requested.emit()
	assert_ne(w.preview._wanted, shown, "another seed, another ground")
	assert_string_contains(w.preview._wanted, str(w.choice()["seed"]), "the ground of the seed it will start with")


func test_skirmish_seed_is_under_advanced_and_start_is_pinned_and_focused() -> void:
	var holder := Control.new()
	add_child_autofree(holder)
	var m := _menu()
	var w := SkirmishSetup.open_over(holder, m._templates, m.profiles, m.maps, m.difficulties)
	var seed_row := w.find_child("SeedRow", true, false) as Control
	assert_false(seed_row.visible, "Advanced is closed by default")
	(w.find_child("Advanced", true, false) as Button).button_pressed = true
	assert_true(seed_row.visible)
	assert_true(SkirmishSetup.advanced_open, "remembered for the session")
	(w.find_child("Seed", true, false) as SpinBox).value = 42
	assert_eq(w.start_button.get_parent().name, &"Actions", "Start is pinned outside the scroll")
	assert_eq(w.focus_target, w.start_button)
	watch_signals(w)
	w.start_button.pressed.emit()
	assert_signal_emitted_with_parameters(w, "start_requested", ["profile_utility", MainMenu.FACTORY_MAP, 42, "difficulty_normal"])
	var again := SkirmishSetup.open_over(holder, m._templates, m.profiles, m.maps)
	assert_true((again.find_child("SeedRow", true, false) as Control).visible, "opens as it was left")


## A battle-only skirmish (sw-l1su.95.3): format, both teams and the
## opponent's handler from the arena package's data; Start asks for the
## battle with each team resolved, the same choices giving the same teams.
func test_a_battle_only_skirmish_is_set_up_from_data() -> void:
	var holder := Control.new()
	add_child_autofree(holder)
	var m := _menu()
	var w := SkirmishSetup.open_over(holder, m._templates, m.profiles, m.maps, m.difficulties)
	assert_false((w.find_child("BattleOnly", true, false) as Control).visible, "a campaign by default")
	w.pick_battle("format_1v1", "team_starter", BattleCatalog.RANDOM_TEAM, "arena_handler_careful")
	assert_true((w.find_child("BattleOnly", true, false) as Control).visible)
	assert_false((w.find_child("Map", true, false) as Control).visible, "no world map for one battle")
	assert_false(w.start_button.disabled)
	var c := w.battle_choice()
	assert_eq([c["format"], c["profile"]], ["format_1v1", "arena_handler_careful"])
	assert_eq(c["mine"], PackedStringArray(["cindermole", "tidewisp", "mossbound", "shellguard", "glintwing", "cragbulk"]), "the saved team")
	assert_eq((c["theirs"] as PackedStringArray).size(), 6, "a random draw of the format's size")
	assert_eq(w.battle_choice(), c, "the same choices and seed give the same teams")
	assert_eq((c["mine_loadouts"] as Array).size(), 6, "the sheet's six loadout entries (sw-4upn.12)")
	for lo: PackedStringArray in c["mine_loadouts"]:
		assert_true(lo.is_empty(), "the shipped sheet brings defaults")
	assert_eq(c["theirs_loadouts"], [], "a random draw has no loadouts")
	watch_signals(w)
	w.start_button.pressed.emit()
	assert_signal_emitted_with_parameters(w, "battle_requested", [c])
	assert_signal_not_emitted(w, "start_requested")


func test_a_battle_only_skirmish_opens_the_arena_on_its_setup() -> void:
	var a := MainMenu.battle_skirmish_screen({"format": "format_1v1", "seed": 4, "profile": "arena_handler_brawler",
		"mine": PackedStringArray(["cindermole", "tidewisp"]), "theirs": PackedStringArray(["shellguard", "mossbound"])}) as CreatureArena
	add_child_autofree(a)
	assert_not_null(a.arena, "with the player's team chosen, the battle starts at once")
	assert_eq(a.arena.format_id, "format_1v1")
	var theirs := Array(a.arena.teams[ArenaMatch.AI])
	theirs.sort()
	assert_eq(theirs, ["mossbound", "shellguard"], "the chosen team; the AI handler orders its own leads (prepare_ai)")
	assert_eq(a.arena.profiles[ArenaMatch.AI], "arena_handler_brawler")
	var r := MainMenu.battle_skirmish_screen({"format": "format_2v2", "seed": 4, "profile": BattleCatalog.DEFAULT_PROFILE, "mine": [], "theirs": []}) as CreatureArena
	add_child_autofree(r)
	assert_null(r.arena, "no team chosen: the player recruits first")
	assert_eq(r.format_id, "format_2v2")


## A saved team's loadouts (sw-4upn.12) reach the arena's loadout state: each
## non-empty entry seeds that creature kind's loadout (so the battle starts
## with the saved abilities); an empty entry leaves the creature's default.
func test_a_saved_teams_loadouts_seed_the_arena_loadouts() -> void:
	var live := BattleCatalog.arena()
	var alt := PackedStringArray()
	for a: String in live.learnable("cindermole"):
		if not live.default_loadout("cindermole").has(a):
			alt.append(a)
	assert_false(alt.is_empty(), "cindermole can learn something beyond its defaults")
	var a := MainMenu.battle_skirmish_screen({"format": "format_2v2", "seed": 4, "profile": BattleCatalog.DEFAULT_PROFILE,
		"mine": PackedStringArray(["cindermole", "tidewisp"]), "theirs": PackedStringArray(["shellguard", "mossbound"]),
		"mine_loadouts": [PackedStringArray([alt[0]]), PackedStringArray()]}) as CreatureArena
	add_child_autofree(a)
	assert_not_null(a.arena, "with the team chosen, the battle starts at once")
	assert_eq(a.loadouts.get("cindermole"), PackedStringArray([alt[0]]), "cindermole brings the saved ability")
	assert_false(a.loadouts.has("tidewisp"), "an empty entry leaves the default")


func test_skirmish_without_content_disables_start_and_says_why() -> void:
	var holder := Control.new()
	add_child_autofree(holder)
	var w := SkirmishSetup.open_over(holder, null, PackedStringArray(), PackedStringArray())
	assert_true(w.start_button.disabled)
	assert_ne(w.start_button.tooltip_text, "")


func test_an_unknown_profile_says_only_its_difficulty() -> void:
	assert_eq(ProfileCard.line("mod_profile", {"difficulty": "Hard", "text": "Internals."}), "Hard opponent.")


func test_empty_lists_say_what_is_missing_and_offer_a_skirmish() -> void:
	var m := _menu()
	var saves := m.open_saves()
	var list := saves.find_child("List", true, false)
	assert_true((list.get_child(0) as Label).text.begins_with("No saved games yet"))
	var go := list.find_child("EmptySkirmish", true, false) as Button
	assert_eq(saves.focus_target, go)
	go.pressed.emit()
	assert_true(saves.is_queued_for_deletion())
	assert_not_null(m.ui.find(&"skirmish"), "the next step opens")


func test_save_rows_show_actions_for_the_selected_row_only() -> void:
	_save("first")
	_save("")
	_save(MatchDriver.AUTOSAVE)
	var m := _menu()
	var over := m.open_saves()
	var list := over.find_child("List", true, false) as MenuList
	var rows := list.rows()
	assert_eq(rows.size(), 3)
	var texts := rows.map(func(r: Control) -> String: return MenuList.item_of(r).text)
	assert_true(texts.has("Autosave  ·  Mirror skirmish, turn 1 vs Defensive  ·  " + MenuList.friendly_date(Time.get_datetime_string_from_system(false, true))), str(texts))
	assert_true(texts.any(func(t: String) -> bool: return t.begins_with("first  ·  Mirror skirmish")), str(texts))
	assert_true(texts.any(func(t: String) -> bool: return t.begins_with("Mirror skirmish, turn 1")), "a generated slot shows no slug: %s" % str(texts))
	for r in rows:
		assert_false(MenuList.actions_of(r).visible, "nothing selected, no actions")
	list.select(rows[1])
	for i in rows.size():
		assert_eq(MenuList.actions_of(rows[i]).visible, i == 1)
	for n: String in ["Load", "Rename", "Delete"]:
		assert_not_null(MenuList.actions_of(rows[1]).find_child(n, false, false), n)
	assert_eq((over.find_child("Back", true, false) as Button).get_parent().name, &"Actions")


func test_delete_asks_first_with_cancel_focused() -> void:
	var path := _save("doomed")
	var m := _menu()
	var over := m.open_saves()
	var list := over.find_child("List", true, false) as MenuList
	var row := list.rows()[0]
	list.select(row)
	(MenuList.actions_of(row).find_child("Delete", false, false) as Button).pressed.emit()
	var ask := m.ui.find(&"confirm") as ConfirmWindow
	assert_not_null(ask)
	assert_eq(String(ask.focus_target.name), "Cancel")
	assert_eq((ask.find_child("Confirm", true, false) as Button).text, "Delete save")
	await wait_physics_frames(2)
	assert_eq(get_viewport().gui_get_focus_owner(), ask.focus_target, "Cancel has the focus")
	m.ui._unhandled_input(_esc())
	assert_true(FileAccess.file_exists(path), "Esc cancels")
	(MenuList.actions_of(row).find_child("Delete", false, false) as Button).pressed.emit()
	ask = m.ui.find(&"confirm") as ConfirmWindow
	(ask.find_child("Confirm", true, false) as Button).pressed.emit()
	assert_false(FileAccess.file_exists(path))
	assert_true(list.rows().is_empty())
	assert_not_null(list.find_child("EmptySkirmish", false, false), "the empty state shows")


func test_rename_happens_in_place_on_the_selected_row() -> void:
	_save("old")
	var m := _menu()
	var over := m.open_saves()
	var list := over.find_child("List", true, false) as MenuList
	var row := list.rows()[0]
	list.select(row)
	(MenuList.actions_of(row).find_child("Rename", false, false) as Button).pressed.emit()
	var edit := row.find_child("Name", true, false) as LineEdit
	assert_true(edit.is_visible_in_tree())
	assert_eq(edit.text, "old")
	edit.text = "kept"
	edit.text_submitted.emit("kept")
	assert_true(FileAccess.file_exists(SAVES + "/kept.sav"))
	assert_eq(list.rows().size(), 1)
	assert_string_contains(MenuList.item_of(list.selected).text, "kept  ·  ", "the renamed row stays selected")


func test_friendly_dates() -> void:
	var now := {"year": 2026, "month": 12, "day": 4, "hour": 10, "minute": 0, "second": 0}
	assert_eq(MenuList.friendly_date("2026-12-04 09:05:00", now), "Today, 09:05")
	assert_eq(MenuList.friendly_date("2026-12-03T22:17:57", now), "Yesterday, 22:17")
	assert_eq(MenuList.friendly_date("2026-11-30T22:17:57", now), "30 Nov, 22:17")
	assert_eq(MenuList.friendly_date("2025-12-31 23:59:00", {"year": 2026, "month": 1, "day": 1}), "Yesterday, 23:59")
	assert_eq(MenuList.friendly_date("2024-02-29 08:00:00", now), "29 Feb 2024, 08:00")
	assert_eq(MenuList.friendly_date("", now), "")
	assert_eq(MenuList.friendly_date("junk", now), "junk")


func test_a_replay_row_watches_on_selection_only() -> void:
	var holder := Control.new()
	add_child_autofree(holder)
	var list := MenuList.new()
	holder.add_child(list)
	var row := list.add_row("R", "Mirror skirmish vs Turtle  ·  Today, 10:00", "seed 3")
	var watched := [0]
	MenuList.add_action(row, "Watch", func() -> void: watched[0] += 1, "Watch")
	assert_false(MenuList.actions_of(row).visible)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.double_click = true
	MenuList.item_of(row).gui_input.emit(click)
	assert_eq(watched[0], 1, "a double click runs the row's first action")
	assert_true(MenuList.actions_of(row).visible)
