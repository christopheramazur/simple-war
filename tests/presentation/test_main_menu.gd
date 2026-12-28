extends GutTest
## The main menu and skirmish against an AI profile (sw-ip8.6): the menu lists
## the core controller profiles and the skirmish maps (the factory's first),
## and a skirmish war room plays player 2 with ProfileController.


func _menu() -> MainMenu:
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	return m


func _skirmish(profile: String = "profile_utility", seed_value: int = 3) -> WarRoom:
	var w := MainMenu.skirmish_room(profile, MainMenu.FACTORY_MAP, seed_value)
	add_child_autofree(w)
	return w


func test_menu_lists_profiles_and_skirmish_maps() -> void:
	var m := _menu()
	assert_eq(m.profiles[0], "profile_utility")
	assert_true(m.profiles.has("profile_aggressor") and m.profiles.has("profile_turtle"), str(m.profiles))
	assert_eq(m.maps[0], MainMenu.FACTORY_MAP)
	assert_true(m.maps.has("skirmish_mirror"), str(m.maps))
	assert_false(m.maps.has("angelfall_frontier"), "story maps are not skirmish maps")


func test_skirmish_room_plays_the_profile_as_player_two() -> void:
	var w := _skirmish("profile_turtle")
	assert_eq(w.driver.session.map_id, MainMenu.FACTORY_MAP)
	assert_eq(w.ai.keys(), [2])
	assert_true(w.ai[2] is ProfileController)
	assert_eq(String(w.ai[2].profile.get("name", "")), "Defensive")


func test_the_ai_takes_its_turns() -> void:
	var w := _skirmish()
	var cmds := w.driver.session.state.commanders
	var theirs: Array = Array(cmds.ids()).filter(func(c: int) -> bool: return cmds.get_value(c, &"player") == 2)
	assert_eq(theirs.size(), 1)
	var start: int = cmds.get_value(theirs[0], &"plot")
	for i in 4:
		w.end_turn_requested.emit()
	assert_eq(w.driver.session.turns_resolved(), 4)
	assert_ne(cmds.get_value(theirs[0], &"plot"), start, "the AI commander moved")


func test_a_skirmish_ends_with_a_banner() -> void:
	var w := _skirmish()
	w.driver.session.state.outcome = {"outcome": "lost", "winner": 2, "key": "", "text": "Player 2 wins.", "turn": 5}
	w.driver.session.touch()
	w._refresh()
	assert_false(w._banner.visible, "hidden behind the results screen (sw-nlv4.15)")
	w.results.close()
	w._refresh()
	assert_true(w._banner.visible)
	assert_string_contains(w._banner_text.text, "Defeat")
	var turns := w.driver.session.turns_resolved()
	w.driver.ai_act()
	assert_eq(w.driver.session.turns_resolved(), turns)


## profile_utility's cautious commitment can no longer beat the mirror's idle
## defender: with the caps counted per side per engagement (GDD 02 §2.3, sw-ch0p)
## the side commits its full 3 squads / 250 value once and stays there, which
## the flat mirror terrain no longer favours. profile_aggressor commits the same
## legal maximum and wins on every seed.
func test_the_ai_hunts_down_an_idle_player_on_the_mirror_map() -> void:
	await _hunt("skirmish_mirror", "profile_aggressor")


func test_the_ai_hunts_down_an_idle_player_on_the_factory_map() -> void:
	await _hunt(MainMenu.FACTORY_MAP)  # seed 3 stalled before sw-884.14


## Needs multi-turn routes and the search fallback (UtilityOverworld), and
## for the factory map whole-army estimates with reinforcements (sw-884.14).
func _hunt(map: String, profile: String = "profile_utility") -> void:
	var w := MainMenu.skirmish_room(profile, map, 3)
	add_child_autofree(w)
	var guard := 0
	var reinforced := 0
	while w.driver.session.state.outcome.is_empty() and guard < 40:
		guard += 1
		w.end_turn_requested.emit()
		for e: Dictionary in w.driver.session.observe(2).get("events", []):
			if e["type"] == &"squad_reinforced" and int((e["data"] if e.has("data") else e).get("player", 0)) == 2:
				reinforced += 1
	assert_eq(int(w.driver.session.state.outcome.get("winner", 0)), 2, str(w.driver.session.state.outcome))
	assert_gt(reinforced, 0, "the AI sent its reserves into the battle")


func test_reinforcements_are_spare_squads_strongest_first() -> void:
	var s := MatchDriver.demo_session()
	var obs := s.observe(1)
	var out := ProfileController.new(1, {}).reinforcements(obs, s.rules)
	var spare := {}
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == 1 and int(c["engagement"]) >= 0:
			var fighting := {}
			for id: int in c.get("battleforce", []):
				fighting[id] = true
			for q: Dictionary in c.get("army", []):
				if not bool(q["own"]) and not fighting.has(int(q["id"])) and int(q["alive"]) > 0:
					spare[int(q["id"])] = SimCriteria.squads_value(s.rules, [q])
	assert_eq(out.size(), spare.size())
	for i in range(1, out.size()):
		if out[i]["commander"] == out[i - 1]["commander"]:
			assert_true(spare[out[i - 1]["squad"]] >= spare[out[i]["squad"]], "strongest first")
	var idle := ProfileController.new(1, {"battle": {"process": "idle"}})
	assert_eq(idle.reinforcements(obs, s.rules), [])


func test_the_map_editor_opens_on_the_maps_tab() -> void:
	var screen := MainMenu.editor_screen()
	add_child_autofree(screen)
	var panel: WarDataPanel = screen.find_child("WarData", true, false)
	assert_not_null(panel)
	assert_eq(panel._tabs.get_current_tab_control(), panel._maps)
	assert_true(panel._maps.open_map("crossroads_map"))


func test_play_this_map_opens_a_battle_on_the_painted_map() -> void:
	var screen := MainMenu.editor_screen()
	add_child_autofree(screen)
	var panel: WarDataPanel = screen.find_child("WarData", true, false)
	assert_string_contains(MainMenu.play_map(screen, panel, "profile_utility"), "No map is open")
	var mp := panel.painter()
	mp.open_map("field_map")
	# Unsaved paint is played: a wall across the middle with one gap.
	var wall := mp.canvas.features.find("wall")
	mp.canvas.begin()
	mp.canvas.rect(90, 0, 90, 55, wall, 0)
	mp.canvas.rect(90, 65, 90, 119, wall, 0)
	assert_eq(MainMenu.play_map(screen, panel, "profile_utility"), "")
	var w: WarRoom = screen.find_child("Playtest", false, false).get_child(1)
	assert_eq(w.driver.session.battles.size(), 1)
	var b: OverworldBattle = w.driver.session.battles.values()[0]
	assert_eq([b.rules.width, b.rules.height], [180, 120])
	assert_eq(b.rules.feature_ids[b.rules.terrain[10 * 180 + 90]], "wall", "the unsaved wall is on the field")
	assert_eq(Array(b.state.players), [1, 2])
	assert_eq(w.ai.keys(), [2], "the profile plays player 2")
	assert_eq(w.contexts.focus, b.engagement, "the room opens on the battle")
	assert_false(PackageEditor.open("res://data/packages/core").templates.has(MapPlaytest.SCENARIO), "nothing was written")
	w.end_turn_requested.emit()
	await get_tree().process_frame
	assert_true(mp.canvas.dirty, "the editor still holds the unsaved paint")


func test_creature_arena_opens_the_workshop_on_the_arena_scenarios() -> void:
	var m := _menu()
	assert_not_null(m.open_tools().find_child("Arena", true, false), "Tools has a Creature Arena button")
	var w := MainMenu.arena_screen() as BehaviourWorkshop
	add_child_autofree(w)
	assert_eq(w.component_filter, "arena")
	var names := Array(BehaviourWorkshop.listed("arena")).map(func(p: String) -> String: return p.get_file().get_basename())
	assert_true(names.has("arena_creature_duel") and names.has("arena_switch_landing"), str(names))
	for p: String in BehaviourWorkshop.listed("arena"):
		assert_eq(WorkshopScenario.load_file(p).component, "arena", p)
	assert_true(w.run != null and w.run.is_ok(), "the first arena scenario runs: %s" % w.error)
	assert_not_null(w.find_child("Menu", true, false), "a button goes back to the menu")


## The entries stay where they are whichever one is pointed at: the line that
## says what an entry is for keeps room for the longest (sw-mv0m.1).
func test_pointing_at_an_entry_moves_nothing() -> void:
	for view: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		var vp := SubViewport.new()
		vp.size = view
		add_child_autofree(vp)
		var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
		vp.add_child(m)
		await wait_process_frames(3)
		var entries := m.find_child("Entries", true, false)
		var was := (entries as Control).get_global_rect()
		var moved := []
		for b: Button in entries.get_children():
			b.mouse_entered.emit()
			await wait_process_frames(1)
			if (entries as Control).get_global_rect() != was:
				moved.append(b.text)
		assert_eq(moved, [], "at %s" % view)
