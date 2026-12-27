extends SceneTree
## UI tour (sw-5s7q): plays through the real screens the way a player would
## reach them, and at each stop writes a screenshot plus a layout lint of
## what is on screen. For UI/UX audits and before/after checks of layout fixes.
##
##   hx godot run res://src/presentation/capture/ui_tour.gd --windowed -- \
##       --out docs/design/ui-ux/shots/1280x720 [--size 1280x720] [--scale 1.0] \
##       [--only menu,options,lists,editor,arena,story,skirmish,replay] [--turns 40]
##
## Writes <out>/NN_<stop>.png and <out>/lint.json: per shot, the controls
## that fall outside the window or outside a clipping parent (not counting
## scrolled content), labels and buttons whose text is cut short, text under
## 12 physical pixels, and buttons under 24 physical pixels on a side.
##
## Leaves the player's own files alone: the settings come from a temporary
## file (windowed at --size, --scale UI scale, instant turn playback), the
## skirmish writes no autosave and no match log, the replay is recorded to a
## folder of its own that is deleted again, and nothing is saved.

const MENU := "res://src/presentation/main_menu/main_menu.tscn"
## Per process, so sections of the tour can run side by side.
static var SETTINGS := "user://ui_tour_settings_%d.cfg" % OS.get_process_id()
const MIN_TEXT_PX := 12.0
const MIN_TARGET_PX := 24.0
const LIST_CAP := 30

var _out: String = ""
var _only: PackedStringArray = PackedStringArray()
var _turns: int = 40
var _n: int = 0
var _lint: Dictionary = {}
var _missed: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	var args := CliArgs.read()
	var size_s := String(args.get("size", "1280x720")).split("x")
	var size := Vector2i(int(size_s[0]), int(size_s[1]))
	_out = String(args.get("out", "docs/design/ui-ux/shots/%dx%d" % [size.x, size.y]))
	if not _out.is_absolute_path():
		_out = ProjectSettings.globalize_path("res://").path_join(_out)
	DirAccess.make_dir_recursive_absolute(_out)
	if args.has("only"):
		_only = String(args["only"]).split(",")
	_turns = int(args.get("turns", "40"))
	var cfg := ConfigFile.new()
	for k: String in GameSettings.DEFAULTS:
		cfg.set_value(GameSettings.SECTION, k, GameSettings.DEFAULTS[k])
	cfg.set_value(GameSettings.SECTION, "window_mode", "windowed")
	cfg.set_value(GameSettings.SECTION, "width", size.x)
	cfg.set_value(GameSettings.SECTION, "height", size.y)
	cfg.set_value(GameSettings.SECTION, "ui_scale", float(args.get("scale", "1.0")))
	cfg.set_value(GameSettings.SECTION, "turn_seconds", 0.0)
	cfg.set_value(GameSettings.SECTION, "max_fps", 60)
	cfg.save(SETTINGS)
	GameSettings.path = SETTINGS
	UiMotion.still = true  # stills of a settled screen
	# The shipped panel arrangement, never the owner's (and none saved over it).
	UiLayout.user_dir = "user://ui_tour_layouts_%d" % OS.get_process_id()
	DirAccess.remove_absolute(UiLayout.user_dir + "/war_room.json")
	DisplayServer.window_set_size(size)
	root.mouse_passthrough = true  # the tour's own pointer only, not whoever is at the computer
	root.add_child.call_deferred(PointerShield.new())
	_run.call_deferred()


func _wants(section: String) -> bool:
	return _only.is_empty() or _only.has(section)


func _run() -> void:
	if _wants("menu"):
		await _menu_tour()
	if _wants("options"):
		await _options_tour()
	if _wants("lists"):
		await _lists_tour()
	if _wants("editor"):
		await _editor_tour()
	if _wants("arena"):
		await _arena_tour()
	if _wants("story"):
		await _story_tour()
	if _wants("skirmish"):
		await _skirmish_tour()
	if _wants("replay"):
		await _replay_tour()
	var f := FileAccess.open(_out.path_join("lint.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"window": DisplayServer.window_get_size(), "scale": GameSettings.value("ui_scale"),
		"missed": _missed, "shots": _lint}, "\t"))
	f.close()
	print("ui_tour: %d shots in %s; missed: %s" % [_n, _out, ", ".join(_missed)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	quit(0)


# --- tours ---------------------------------------------------------------

func _to_menu() -> void:
	change_scene_to_file(MENU)
	await _wait(20)


## The menu, its Tools submenu with the sound board, and the skirmish setup (sw-nlv4.7): the
## opponent's details on hover, the picker open, another opponent, another
## difficulty and the largest map's preview (sw-mv0m.5), Advanced open.
func _menu_tour() -> void:
	await _to_menu()
	await _shot("main_menu")
	if await _press("Tools"):
		await _shot("main_menu_tools")
		if await _press("Sound board"):
			await _shot("sound_board")
			_key(KEY_ESCAPE)
			await _wait()
		_key(KEY_ESCAPE)
		await _wait()
	if not await _press("Skirmish"):
		return
	await _shot("skirmish_setup")
	var line := current_scene.find_child("OpponentLine", true, false) as Control
	if line != null:
		await _hover(line)
		await _secs(1.2)
		await _shot("skirmish_setup_tooltip")
	var pick := current_scene.find_child("Opponent", true, false) as OptionButton
	if pick != null:
		pick.show_popup()
		await _wait(6)
		await _shot("skirmish_setup_profile_dropdown")
		pick.get_popup().hide()
		if pick.item_count > 1:
			pick.select(pick.item_count - 1)
			pick.item_selected.emit(pick.item_count - 1)
			await _shot("skirmish_setup_other_profile")
	var campaign := (current_scene as MainMenu).ui.find(&"skirmish") as SkirmishSetup
	if campaign != null:
		var was := campaign.choice()
		campaign.pick_profile(String(was["profile"]), campaign.difficulties[0])
		await _wait()
		var level := current_scene.find_child("DifficultyLine", true, false) as Control
		await _hover(level)
		await _secs(1.2)
		await _shot("skirmish_setup_difficulty")
		campaign.pick_map("skirmish_great_cross")
		await _wait(2)
		await _shot("skirmish_setup_map_being_made")
		for i in 200:
			if not campaign.preview.busy():
				break
			await _secs(0.1)
		await _shot("skirmish_setup_large_map")
		campaign.pick_map(String(was["map"]))
		campaign.pick_profile(String(was["profile"]), String(was["difficulty"]))
	var advanced := current_scene.find_child("Advanced", true, false) as Button
	if advanced != null:
		advanced.button_pressed = true
		await _wait()
		await _shot("skirmish_setup_advanced")
		advanced.button_pressed = false  # the setup remembers it for the session
	# A battle-only skirmish (sw-l1su.95.3).
	var setup := (current_scene as MainMenu).ui.find(&"skirmish") as SkirmishSetup
	if setup != null:
		setup.pick_battle("", "team_starter")
		await _wait()
		await _shot("skirmish_setup_battle_only")
		setup.show_kind(SkirmishSetup.CAMPAIGN)
	_key(KEY_ESCAPE)
	await _wait()


func _options_tour() -> void:
	await _to_menu()
	if not await _press("Options"):
		return
	await _shot("options")
	var top := (current_scene as MainMenu).ui.top()
	var bar := top.find_child("Tabs", true, false) as TabBar if top != null else null
	if bar != null:
		# Every tab, then the display revert prompt (the scale picked again,
		# so nothing changes size).
		for i in range(1, bar.tab_count):
			top.call("show_tab", i)
			await _wait(6)
			await _shot("options_tab_%s" % bar.get_tab_title(i).to_snake_case())
			var scale := top.find_child("Scale", true, false) as OptionButton
			if scale != null and scale.is_visible_in_tree():
				scale.item_selected.emit(scale.selected)
				await _wait(6)
				await _shot("options_keep_prompt")
				top.call("revert")
	_key(KEY_ESCAPE)
	await _wait()


## The saves and replays lists (sw-nlv4.9): each as it opens, then with its
## first row selected; for saves, the delete confirm too. The confirm is
## only ever cancelled (Esc): the tour deletes nothing.
func _lists_tour() -> void:
	await _to_menu()
	for b: String in ["Load game", "Replays"]:
		if not await _press(b):
			continue
		var stop := b.to_snake_case()
		await _shot(stop)
		var list := current_scene.find_child("List", true, false) as MenuList
		if list != null and not list.rows().is_empty():
			list.select(list.rows()[0])
			await _wait()
			await _shot(stop + "_selected")
			var del := list.rows()[0].find_child("Delete", true, false) as Button
			if del != null:
				del.pressed.emit()
				await _wait()
				await _shot(stop + "_delete_confirm")
				_key(KEY_ESCAPE)
				await _wait()
		_key(KEY_ESCAPE)
		await _wait()


func _editor_tour() -> void:
	await _to_menu()
	if not await _press("Tools") or not await _press("Map editor"):
		return
	await _wait(30)
	await _shot("editor")
	var tabs := _first(current_scene, "TabContainer") as TabContainer
	if tabs != null:
		for i in tabs.get_tab_count():
			tabs.current_tab = i
			await _wait(10)
			await _shot("editor_tab_%s" % tabs.get_tab_title(i).to_snake_case())
	else:
		var bar := _first(current_scene, "TabBar") as TabBar
		if bar != null:
			for i in bar.tab_count:
				bar.current_tab = i
				bar.tab_changed.emit(i)
				await _wait(10)
				await _shot("editor_tab_%s" % bar.get_tab_title(i).to_snake_case())


func _arena_tour() -> void:
	await _to_menu()
	if not await _press("Tools") or not await _press("Arena"):
		return
	await _wait(30)
	await _shot("arena")
	_key(KEY_SPACE)
	await _secs(2.5)
	await _shot("arena_playing")
	# The playable mode (sw-l1su.52): the recruit window, a battle turn, the end.
	await _to_menu()
	if not await _press("Creature Arena"):
		return
	await _wait(20)
	var a := current_scene as CreatureArena
	if a == null:
		_missed.append("creature_arena")
		return
	a.seed_value = 5
	a.set_format("format_2v2")
	# Cragbulk (sw-l1su.71) knows three active abilities: the recruit panel
	# lists them and the plan picker offers each.
	for id: String in ["cragbulk", "sparkhound", "puddlefin"]:
		a.recruit(id)
	a.select("cragbulk")
	await _wait(10)
	await _shot("creature_arena_recruit")
	# The strip is arranged by dragging: the third creature to the front and back.
	for places: Array in [[2, 0], [0, 2]]:
		var was := a.lineup.duplicate()
		var from := a._strip.get_child(places[0]) as Control
		await _drag(from.get_global_rect().get_center(), (a._strip.get_child(places[1]) as Control).get_global_rect().get_center())
		_let_go()
		await _wait()
		if a.lineup == was:
			_missed.append("creature_arena_drag_slot")
	a.start_battle()
	# Where the first creatures start (sw-mv0m.3): one dragged on the field
	# with the pointer, one from its card, each looked at before it is let go.
	await _wait(10)
	var on_field := a._view.get_global_transform() * a._view.to_view(a.arena.start_pos("p1_0"))
	await _drag(on_field, a._view.get_global_transform() * a._view.to_view(Vector2(12, 22)))
	await _shot("creature_arena_deploy")
	_let_go()
	await _wait()
	if a.arena.start_pos("p1_0").distance_to(Vector2(12, 22)) > 1.5:
		_missed.append("creature_arena_drag_on_field")
	var card := a._mine_box.get_child(2) as Control
	var list: Node = card
	while list != null and not list is ScrollContainer:
		list = list.get_parent()
	if list != null:
		(list as ScrollContainer).ensure_control_visible(card.get_child(0))
		await _wait()
	card = card.get_child(0)  # its portrait: the card may be taller than the list
	await _drag(card.get_global_rect().get_center(), a._view.get_global_transform() * a._view.to_view(a.arena.start_pos("p1_1")))
	await _shot("creature_arena_drag_card")
	_let_go()
	await _wait()
	if a.plan_switch.get("in") != "p1_2" or a.plan_switch.get("at") != a.arena.start_pos("p1_1"):
		_missed.append("creature_arena_drag_card_drop")
	# A switch picked starts placing at once (sw-iqz6.8): the marker by the pointer
	# and the notes line say what goes where. Esc keeps the switch at its default point.
	a._fill_plan()
	var sw := a._plan_box.find_child("Switch", true, false) as OptionButton
	if sw != null and sw.item_count > 1:
		sw.select(1)
		sw.item_selected.emit(1)
		a.place_hover(a._view.to_view(Vector2(12, 22)))
		await _wait(10)
		await _shot("creature_arena_switch_placing")
		if a.placing != "switch" or a._view.place_mark.is_empty():
			_missed.append("creature_arena_switch_placing")
		_key(KEY_ESCAPE)
		await _wait()
		if a.placing != "" or not a._view.place_mark.is_empty() or a.plan_switch.has("at"):
			_missed.append("creature_arena_switch_placing_esc")
	a.plan_switch = {}
	a._refresh_battle()
	# The planning panel with an order for everyone and an ability chosen (sw-l1su.56).
	a.order_everyone({"type": ArenaMatch.ADVANCE})
	a.plan["p1_0"]["ability"] = {"id": "bedrock_brace", "target": ""}
	a._fill_plan()
	await _wait(10)
	await _shot("creature_arena_plan")
	# How the stats fuzz each intent: optimal vs judged bands (sw-l1su.61).
	a.order_everyone({"type": ArenaMatch.AUTO})
	a.set_show_judgement(true)
	await _wait(10)
	await _shot("creature_arena_judgement")
	a.set_show_judgement(false)
	a.fight_turn()
	await _secs(1.0)
	await _shot("creature_arena_turn_playing")
	# Mid-match planning: the forecast ghosts, arrows and abilities (sw-l1su.66).
	a.finish_playback()
	a.fight_turn()
	a.finish_playback()
	a.set_show_judgement(true)
	await _wait(10)
	await _shot("creature_arena_forecast")
	a.set_show_judgement(false)
	# A busy moment (sw-iqz6.12): callouts at the creatures, the log following
	# the playback with earlier turns kept, each card's Now line.
	if not a.arena.is_over() and a.fight_turn():
		await _secs(1.5)
		await _shot("creature_arena_callouts")
		a.finish_playback()
	# Battlefield commands (sw-l1su.87): a click opens the creature's radial;
	# a held right press on a foe opens the radial for that foe.
	if a.arena.creature("p1_0")["on_field"]:
		a.left_click(a.battle.view.to_view(a.arena.pos("p1_0")))
		await _wait(10)
		await _shot("creature_arena_radial")
		a.cancel_command()
		var foe := ""
		for c: Dictionary in a.arena.lineup(ArenaMatch.AI):
			if c["on_field"] and foe.is_empty():
				foe = String(c["key"])
		if not foe.is_empty():
			a.pick("p1_0")
			a._right_down = true
			a._right_at = a.battle.view.to_view(a.arena.pos(foe))
			a._on_hold()
			a._right_down = false
			if a.battle.radial.is_open():
				a.battle.radial.hover_at(a.battle.radial.centre - a.battle.radial.offset + a.battle.radial.direction(0) * 50.0)
			await _wait(10)
			await _shot("creature_arena_hold")
			a.cancel_command()
			a.cancel_command()
	# The formats run to 80+ turns: end this one at most 30 turns on.
	a.arena.turn_limit = mini(a.arena.turn_limit, a.arena.turn + 30)
	var guard := 0
	while not a.arena.is_over() and guard < 35:
		a.finish_playback()
		a.fight_turn()
		guard += 1
	a.finish_playback()
	await _wait(10)
	await _shot("creature_arena_end")
	# The match is over: its last turn again through every view (sw-45su.8).
	a.hide_end()
	a.play_pos = float(a.arena.turn_start_frame(a.arena.turn) + 20)
	a.playing = true
	a.set_process(false)
	a.view_as(Perspective.all_players())
	await _shot("creature_arena_view_all_players")
	a.set_process(true)
	a.finish_playback()
	# What lasts (sw-l1su.88): a weather field round its caster and rime laid
	# on the ground, each with its time left, and a buff ring.
	a.hide_end()
	a.show_recruit()
	a.set_format("format_2v2")
	while not a.lineup.is_empty():
		a.dismiss(0)
	for id: String in ["drizzlecrest", "chillmire", "puddlefin"]:
		a.recruit(id)
	a.start_battle()
	var spot := a.arena.pos("p1_1") + Vector2(10, 0)
	a.plan["p1_0"] = {"type": ArenaMatch.HOLD, "ability": {"id": "downpour", "target": ""}}
	a.plan["p1_1"] = {"type": ArenaMatch.HOLD, "ability": {"id": "frost_field", "x": roundi(spot.x), "y": roundi(spot.y)}}
	a.fight_turn()
	a.finish_playback()
	await _wait(10)
	await _shot("creature_arena_ongoing")


func _story_tour() -> void:
	await _to_menu()
	# As the menu's Story button does, but recording no match log.
	var story: WarRoom = load(MainMenu.STORY_SCENE).instantiate()
	story.record_match = false
	_swap(story)
	await _wait(40)
	await _shot("story_start")
	for i in 4:
		_key(KEY_SPACE)
		await _secs(0.6)
	await _shot("story_after_dialogue")
	var help := _btn("Controls")
	if help != null:
		help.pressed.emit()
		await _wait()
		await _shot("story_controls")


func _skirmish_tour() -> void:
	await _to_menu()
	await _shot("skirmish_menu")
	var w := MainMenu.skirmish_room("profile_utility", MainMenu.FACTORY_MAP, 1)
	w.use_settings = true
	w.record_match = false
	w.autosave = false
	_swap(w)
	await _wait(30)
	await _shot("war_room_start")
	var help := _btn("Controls")
	if help != null:
		help.pressed.emit()
		await _wait()
		await _shot("war_room_controls")
		help.pressed.emit()
		await _wait()
	var own := _own_commander(w)
	if own >= 0:
		w.contexts.select_commander(own)
		await _wait(10)
		await _shot("war_room_commander_selected")
		await _route_stop(w, own)
		await _army_stops(w, own)
		# Arrange mode (GDD 08 §8.3a): the panels outlined over a paused view.
		w.toggle_arranging()
		await _wait(5)
		await _shot("war_room_arranging")
		w.toggle_arranging()
		await _wait(2)
		# The hex card beside the hovered hex, then pinned as a panel (§8.3a).
		var plot: int = w.contexts.camera_plot
		for c: Dictionary in w.client.observe().get("commanders", []):
			if int(c["id"]) == own:
				plot = int(c["plot"])
		w._hex_card.auto_tick = false
		w._main._hover_plot = plot
		w._main.hex_hovered.emit(plot)
		w._hex_card.tick(5.0, w._main.plot_rect(plot).get_center())
		await _wait(5)
		await _shot("war_room_hex_card")
		w._hex_card.pin_requested.emit(w._hex_card.shown_key())
		await _wait(5)
		await _shot("war_room_pinned_card")
		w.layout.frames.close_pinned(w.layout.frames.frames[-1])
		w._hex_card.auto_tick = true
		w._main.notification(Control.NOTIFICATION_MOUSE_EXIT)
		await _wait(2)
	# The AI plays the human's side too, so battles come without clicking.
	w.driver.seat_everyone("profile_utility", 1)
	var shot_battle := 0
	await _playback_stops(w, "playback_overworld")
	for t in _turns:
		w.end_turn_requested.emit()
		await _wait(8)
		if w.results != null:
			break
		var battles: Array[int] = w.contexts.battles()
		if not battles.is_empty() and shot_battle < 2:
			shot_battle += 1
			await _battle_stops(w, battles[0], shot_battle)
			if shot_battle == 2:
				await _playback_stops(w, "playback_battle", battles[0])
		if t == 5 or t == 15:
			w.contexts.exit()
			await _wait()
			await _shot("war_room_turn_%d" % (t + 1))
	if w.results != null:
		await _wait(10)
		await _shot("results")
	else:
		_missed.append("results (no winner in %d turns)" % _turns)


## The route drafted to the hovered hex, for the way that takes most sites.
func _route_stop(w: WarRoom, own: int) -> void:
	var best := -1
	var most := -1
	for p: int in w.client.reach(own)["reach"]:
		var n: int = w.client.route_takes(own, w.client.path(own, p)).size()
		if n > most:
			most = n
			best = p
	w._hex_card.auto_tick = false
	w._main._hover_plot = best
	w._main.hex_hovered.emit(best)
	await _wait(5)
	await _shot("war_room_route_preview")
	w._main.notification(Control.NOTIFICATION_MOUSE_EXIT)
	w._hex_card.auto_tick = true


## The army window of the selected commander, then its first squad's window
## over it (sw-iqz6.2, GDD 08 §8.3a).
func _army_stops(w: WarRoom, own: int) -> void:
	var army := w.actions.open_army("commander", own)
	await _wait(6)
	await _shot("war_room_army_window")
	var ids := army.squad_ids()
	if ids.is_empty():
		_missed.append("war_room_squad_window (the army has no squads)")
	else:
		var sq := w.actions.open_squad(int(ids[0]))
		await _wait(6)
		await _shot("war_room_squad_window")
		sq.close()
	army.close()
	await _wait(2)


## A recorded match watched through each perspective (sw-45su.8).
func _replay_tour() -> void:
	MatchLog.dir_override = "user://ui_tour_matches_%d" % OS.get_process_id()
	var w := MainMenu.skirmish_room("profile_utility", MainMenu.FACTORY_MAP, 1)
	w.use_settings = true
	w.autosave = false
	_swap(w)
	await _wait(10)
	w.driver.seat_everyone("profile_utility", 1)
	var fought := -1
	for t in _turns:
		w.end_turn_requested.emit()
		await _wait(2)
		if fought < 0 and not w.contexts.battles().is_empty():
			fought = w.client.turns_resolved()
		if w.results != null or (fought >= 0 and w.client.turns_resolved() >= fought + 2):
			break
	var dir: String = w.match_log.dir
	var r := MainMenu.replay_room(dir)
	if r == null or fought < 0:
		_missed.append("replay (no battle in %d turns)" % _turns)
	else:
		r.use_settings = false
		r.turn_seconds = 5.0
		_swap(r)
		await _wait(20)
		await _shot("replay_start")
		var pick := r.find_child("PerspectivePicker", true, false) as PerspectivePicker
		pick.show_popup()
		await _wait(6)
		await _shot("replay_view_picker")
		pick.get_popup().hide()
		r.go_to_turn(fought + 1)
		await _wait(10)
		r.contexts.focus_battle(r.contexts.battles()[0])
		r.end_turn_requested.emit()
		r.set_process(false)
		r.playback.t = 0.6
		for v: Perspective in pick.views:
			r.view_as(v)
			await _wait(6)
			await _shot("replay_battle_%s" % v.key())
	MatchLog.dir_override = ""
	var d := DirAccess.open(dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _battle_stops(w: WarRoom, eid: int, k: int) -> void:
	w.contexts.focus_battle(eid)
	await _wait(12)
	await _shot("battle%d_focused" % k)
	var pl := w.planner(eid)
	# Nothing selected: the squad under the cursor gets a hover card (§8.3a).
	if pl != null and not pl.own_squads().is_empty() and k == 1:
		var sid: int = pl.own_squads()[0]
		w._squad_card.auto_tick = false
		w._on_squad_hovered(sid)
		w._squad_card.tick(5.0, w._main.squad_rect(sid).get_center())
		await _wait(5)
		await _shot("battle%d_squad_hover_card" % k)
		w._on_squad_hovered(-1)
		w._squad_card.dismiss()
		w._squad_card.auto_tick = true
	if pl != null and not pl.own_squads().is_empty():
		pl.select([pl.own_squads()[0]])
		w.battle.planning.on_selection(eid)
		w.layout.reveal("battle")  # as clicking the squad does: its card opens
		await _wait(8)
		await _shot("battle%d_squad_selected" % k)
		pl.select(pl.own_squads())
		w.battle.planning.on_selection(eid)
		await _wait(8)
		await _shot("battle%d_all_selected" % k)
		pl.deselect()
	var menu_btn := _btn("Battles")
	if menu_btn != null:
		menu_btn.pressed.emit()
		await _wait()
		await _shot("battle%d_battles_menu" % k)
		_key(KEY_ESCAPE)
		await _wait()
	w.contexts.exit()
	await _wait(8)


## The turn just ended, frozen at three moments of its playback: what the
## player watches between plans (overworld walks and fog; `eid` >= 0: that
## battle's fighting).
func _playback_stops(w: WarRoom, stop: String, eid: int = -1) -> void:
	w.use_settings = false
	w.turn_seconds = 5.0
	if eid >= 0:
		w.contexts.focus_battle(eid)
	for i in 4:  # a turn may stop at reaction windows before it resolves
		if not w.playing():
			w.end_turn_requested.emit()
	w.set_process(false)
	for t: float in [0.05, 0.45, 0.85]:
		if not w.playing():
			_missed.append("%s_%d" % [stop, int(t * 100.0)])
			break
		w.playback.t = t
		w._show_play()
		await _wait(4)
		await _shot("%s_%d" % [stop, int(t * 100.0)])
	w.set_process(true)
	w.skip_playback()
	w.use_settings = true
	await _wait(4)


func _swap(scene: Node) -> void:
	var old := current_scene
	root.add_child(scene)
	current_scene = scene
	if old != null:
		old.queue_free()


func _own_commander(w: WarRoom) -> int:
	for c: Dictionary in w.client.observe().get("commanders", []):
		if int(c["player"]) == w.player:
			return int(c["id"])
	return -1


# --- driving -------------------------------------------------------------

func _wait(frames: int = 8) -> void:
	for i in frames:
		await process_frame


func _secs(t: float) -> void:
	await create_timer(t).timeout


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)


func _hover(c: Control) -> void:
	var p := root.get_final_transform() * c.get_global_rect().get_center()
	var ev := InputEventMouseMotion.new()
	ev.device = POINTER
	ev.position = p
	ev.global_position = p
	Input.parse_input_event(ev)
	await _wait(2)


## Drags with the left button from `from` to `to` (screen points) and holds it there.
func _drag(from: Vector2, to: Vector2) -> void:
	_point(from, 0)
	_button(from, true)
	for i in 8:
		_point(from.lerp(to, (i + 1) / 8.0), MOUSE_BUTTON_MASK_LEFT)
		await _wait(2)
	_dragged_to = to
	await _wait(4)


var _dragged_to := Vector2.ZERO
var _pointed := Vector2.ZERO
## The device number of the tour's own pointer events.
const POINTER := 77


## Swallows mouse events that are not the tour's: a pointer resting over the
## window still sends some, which moved a drag in progress.
class PointerShield extends Node:
	func _input(event: InputEvent) -> void:
		if event is InputEventMouse and event.device != POINTER:
			get_viewport().set_input_as_handled()


func _let_go() -> void:
	_button(_dragged_to, false)


func _point(at: Vector2, held: int) -> void:
	if held != 0:
		_window_under_pointer(at)
	var ev := InputEventMouseMotion.new()
	ev.position = at
	ev.global_position = at
	ev.button_mask = held
	ev.relative = at - _pointed  # Godot counts how far a press has moved by it
	_pointed = at
	ev.device = POINTER
	root.push_input(ev, true)


## Moves the window so that the computer's own pointer rests on `at`. When a
## control is dragged Godot asks the system where the pointer is, and drops
## there, whatever events were sent. The pointer belongs to whoever is at the
## computer, so the window moves and not the pointer.
func _window_under_pointer(at: Vector2) -> void:
	DisplayServer.window_set_position(DisplayServer.mouse_get_position() - Vector2i((root.get_final_transform() * at).round()))


func _button(at: Vector2, down: bool) -> void:
	_window_under_pointer(at)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	ev.device = POINTER
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)


func _press(text: String) -> bool:
	var b := _btn(text)
	if b == null:
		_missed.append("button '%s' on %s" % [text, current_scene.name if current_scene else "?"])
		return false
	b.pressed.emit()
	await _wait(12)
	return true


## The visible button whose text is `text` (any case), else the first that
## contains it.
func _btn(text: String) -> BaseButton:
	var want := text.to_lower()
	var near: BaseButton = null
	for n in _all(root):
		if n is Button and (n as Button).is_visible_in_tree():
			var t := (n as Button).text.to_lower()
			if t == want:
				return n
			if near == null and t.contains(want):
				near = n
	return near


func _first(from: Node, cls: String) -> Node:
	for n in _all(from):
		if n.is_class(cls) and (not n is CanvasItem or (n as CanvasItem).is_visible_in_tree()):
			return n
	return null


func _all(from: Node) -> Array[Node]:
	var out: Array[Node] = []
	var stack: Array[Node] = [from]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		out.append(n)
		var kids := n.get_children()
		kids.reverse()
		stack.append_array(kids)
	return out


# --- shots and lint ------------------------------------------------------

func _shot(stop: String) -> void:
	await _wait(4)
	await RenderingServer.frame_post_draw
	_n += 1
	var file := "%02d_%s.png" % [_n, stop]
	root.get_texture().get_image().save_png(_out.path_join(file))
	_lint[file] = _lint_now()
	print("ui_tour: %s" % file)


func _lint_now() -> Dictionary:
	var found := {"outside": [], "cut_text": [], "small_text": [], "small_target": []}
	var px := root.get_final_transform().get_scale().y
	_walk(root, root.get_visible_rect(), Vector2i.ZERO, px, found)
	var out := {}
	for k: String in found:
		var seen := {}
		var rows: Array = []
		for r: String in found[k]:
			if not seen.has(r):
				seen[r] = true
				rows.append(r)
		out[k] = {"count": rows.size(), "items": rows.slice(0, LIST_CAP)}
	return out


## `free` says which axes the content may run past `clip` on because a
## ScrollContainer above scrolls that way: x, y.
func _walk(n: Node, clip: Rect2, free: Vector2i, px: float, found: Dictionary) -> void:
	for c in n.get_children():
		if c is Window:
			continue
		if c is CanvasItem and not (c as CanvasItem).visible:
			continue
		var sub := clip
		var sub_free := free
		if c is Control:
			var ctl := c as Control
			var r := ctl.get_global_rect()
			if r.size.x >= 1.0 and r.size.y >= 1.0 and ctl.modulate.a > 0.01:
				_check(ctl, r, clip, free, px, found)
			if c is ScrollContainer:
				var sc := c as ScrollContainer
				sub_free = Vector2i(int(_scrolls(sc.horizontal_scroll_mode)), int(_scrolls(sc.vertical_scroll_mode)))
				sub = clip.intersection(r)
			elif ctl.clip_contents:
				sub = clip.intersection(r)
		_walk(c, sub, sub_free, px, found)


## Whether a player can see and reach content past the edge on this axis:
## SHOW_NEVER scrolls in code but shows no bar, so overflow there is cut.
static func _scrolls(mode: ScrollContainer.ScrollMode) -> bool:
	return mode == ScrollContainer.SCROLL_MODE_AUTO or mode == ScrollContainer.SCROLL_MODE_SHOW_ALWAYS 		or mode == ScrollContainer.SCROLL_MODE_RESERVE


func _check(c: Control, r: Rect2, clip: Rect2, free: Vector2i, px: float, found: Dictionary) -> void:
	var text := _text_of(c)
	var leaf := not text.is_empty() or c is Range or c is TextureRect or c is LineEdit
	var out_x := r.position.x < clip.position.x - 2.0 or r.end.x > clip.end.x + 2.0
	var out_y := r.position.y < clip.position.y - 2.0 or r.end.y > clip.end.y + 2.0
	if leaf and ((out_x and free.x == 0) or (out_y and free.y == 0)):
		found["outside"].append("%s '%s' at %s (clip %s)" % [c.get_class(), text.left(40), _rect(r), _rect(clip)])
	if text.is_empty():
		return
	var font := c.get_theme_font("font")
	var fs := c.get_theme_font_size("font_size")
	if c is RichTextLabel:
		font = c.get_theme_font("normal_font")
		fs = c.get_theme_font_size("normal_font_size")
	if fs * px < MIN_TEXT_PX:
		found["small_text"].append("%s %dpx (%.1f on screen) '%s'" % [c.get_class(), fs, fs * px, text.left(40)])
	if c is BaseButton and minf(r.size.x, r.size.y) * px < MIN_TARGET_PX:
		found["small_target"].append("%s '%s' %s" % [c.get_class(), text.left(40), _rect(r)])
	var trims := false
	if c is Label:
		var l := c as Label
		trims = l.autowrap_mode == TextServer.AUTOWRAP_OFF and (l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING)
	elif c is Button:
		var b := c as Button
		trims = b.clip_text or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
	# An ellipsis with the whole text in the tooltip is the rule, not a cut
	# (GDD 08 §8.2); a hard clip, or an ellipsis with no way to read the rest, is.
	if trims and c.tooltip_text.contains(text) and not text.is_empty() 			and not (c is Label and (c as Label).clip_text) and not (c is Button and (c as Button).clip_text):
		trims = false
	if trims and font != null:
		var w := 0.0
		for line in text.split("\n"):
			w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		if w > r.size.x + 1.0:
			found["cut_text"].append("%s '%s' needs %d px, has %d" % [c.get_class(), text.left(40), int(w), int(r.size.x)])


static func _text_of(c: Control) -> String:
	if c is Label:
		return (c as Label).text
	if c is Button:
		return (c as Button).text
	if c is RichTextLabel:
		return (c as RichTextLabel).get_parsed_text()
	if c is LineEdit:
		return (c as LineEdit).text
	return ""


static func _rect(r: Rect2) -> String:
	return "[%d,%d %dx%d]" % [int(r.position.x), int(r.position.y), int(r.size.x), int(r.size.y)]
