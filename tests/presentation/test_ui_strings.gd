extends GutTest
## Display strings of the main menu, the options screen, the game settings
## messages and the reaction radial (sw-ll4.9.3): each is a key in
## locales/en.csv that resolves to the English the screen showed before, and
## the screens render that English. The source scan keeps English literals
## from coming back into the label setters. Placeholders go through
## String.format, as in the glossary (en.csv rows use {name}).

const SOURCES := [
	"res://src/presentation/main_menu/main_menu.gd",
	"res://src/presentation/main_menu/skirmish_setup.gd",
	"res://src/presentation/main_menu/menu_list.gd",
	"res://src/presentation/main_menu/confirm_window.gd",
	"res://src/presentation/options/options_screen.gd",
	"res://src/presentation/options/game_settings.gd",
	"res://src/presentation/planning/reaction_radial.gd",
	"res://src/presentation/war_room/war_room.gd",
	"res://src/presentation/war_room/command_panel.gd",
	"res://src/presentation/replay_viewer/replay_viewer.gd",
	"res://src/presentation/workshop/behaviour_workshop.gd",
	"res://src/presentation/war_room/dialogue_panel.gd",
	"res://src/presentation/war_room/controls_help.gd",
	"res://src/presentation/war_room/battle_alerts.gd",
	"res://src/presentation/war_room/battle_panel.gd",
	"res://src/presentation/war_room/results_screen.gd",
	"res://src/presentation/ui/ui_layout.gd",
	"res://src/presentation/war_room/overlay_layer.gd",
	"res://src/presentation/war_room/battle_layer.gd",
	"res://src/presentation/war_room/forecast_marks.gd",
	"res://src/presentation/war_room/ongoing_marks.gd",
	"res://src/presentation/war_room/event_marks.gd",
	"res://src/presentation/arena/judgement_layer.gd",
]
## Setters and helpers that take display text: the argument must be a key.
const LITERAL_PATTERNS := [
	"\\.text = \"[A-Za-z]", "tooltip_text = \"[A-Za-z]", "placeholder_text = \"[A-Za-z]",
	"add_item\\(\"[A-Za-z]", "_row\\(\"[A-Za-z]", "_heading\\(\"[A-Za-z]", "_dim\\(\"[A-Za-z]",
	"UiTheme\\.label\\(\"[A-Za-z]", "(note|say\\.call)\\([^\"]*, \"[A-Za-z]", "\\btext = \"[A-Za-z]",
]

var _locale := ""


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_each() -> void:
	TranslationServer.set_locale(_locale)


func _t(key: String) -> String:
	return String(TranslationServer.translate(key))


## Every Label and Button text under `node`.
func _texts(node: Node, out: Array) -> Array:
	if node is Label or node is Button:
		out.append(node.text)
	for c in node.get_children():
		_texts(c, out)
	return out


func _items(pick: OptionButton) -> Array:
	var out: Array = []
	for i in pick.item_count:
		out.append(pick.get_item_text(i))
	return out


func test_plain_keys_resolve_to_the_english_text() -> void:
	assert_eq(_t("menu.title"), "Simple War")
	assert_eq(_t("menu.start"), "Start skirmish")
	assert_eq(_t("menu.editor.play_tip"), "Fight a battle on the open map as it is painted now, saved or not")
	assert_eq(_t("options.said.fullscreen"), "Fullscreen uses the screen's own resolution. Window size applies in Windowed mode.")
	assert_eq(_t("options.telemetry.tip"), "Off by default. Sends only allowlisted match statistics, never a player id.")
	assert_eq(_t("options.mode.borderless"), "Borderless fullscreen")
	assert_eq(_t("planner.close"), "Close")


func test_placeholder_keys_fill_as_the_formats_did() -> void:
	assert_eq(_t("menu.replay.row").format({"map": "Skirmish Mirror", "versus": "", "when": "Today, 07:00"}),
		"Skirmish Mirror  ·  Today, 07:00")
	assert_eq(_t("menu.replay.tip").format({"map": "Skirmish Mirror", "versus": " vs Turtle", "seed": 3, "when": "Today, 07:00"}),
		"Skirmish Mirror vs Turtle, seed 3, started Today, 07:00")
	assert_eq(_t("menu.versus").format({"name": "Turtle"}), " vs Turtle")
	assert_eq(_t("menu.save.row").format({"name": "Autosave  ·  ", "map": "Mirror", "turn": 4,
		"versus": "", "when": "Today, 07:00"}), "Autosave  ·  Mirror, turn 4  ·  Today, 07:00")
	assert_eq(_t("menu.date.yesterday").format({"time": "22:17"}), "Yesterday, 22:17")
	assert_eq(_t("menu.error.content").format({"errors": "a; b"}), "Content failed to load: a; b")
	assert_eq(_t("menu.playtest.title").format({"name": "Mirror", "scenario": "",
		"unsaved": _t("menu.playtest.unsaved")}), "Playtest: Mirror  (unsaved changes)")
	assert_eq(_t("options.fps.value").format({"fps": 144}), "144 fps")
	assert_eq(_t("options.size.value").format({"w": 1280, "h": 720}), "1280 × 720")
	assert_eq(_t("options.scale.value").format({"percent": 125}), "125%")
	assert_eq(_t("options.seconds").format({"n": 5}), "5 seconds")
	assert_eq(_t("options.err.could_not_write").format({"path": "user://settings.cfg"}),
		"could not write user://settings.cfg")


func test_war_room_keys_resolve_to_the_english_text() -> void:
	## sw-0dz2: the war room's display text is a key in locales/en.csv.
	assert_eq(_t("warroom.title.battles"), "Battles")
	assert_eq(_t("warroom.menu.tip"), "Save, controls, options, main menu")
	assert_eq(_t("warroom.status.line").format({"turn": 3, "phase": "Planning", "where": "Overworld"}),
		"Turn 3  ·  Planning  ·  Overworld")
	assert_eq(_t("warroom.purse.value").format({"value": 12, "income": 3}), "12 (+3 a turn)")
	assert_eq(_t("warroom.battle.go").format({"name": "Crossroads", "count": 1, "s": ""}), "Crossroads (1 commander)")
	## The two tooltips that span two lines keep their newline through the CSV.
	assert_eq(_t("warroom.purse.tip"), "Value: what you spend on squads, commanders, items and production.\nIn brackets: what your villages, mines and other sites pay at the end of each turn.")
	assert_eq(_t("warroom.battle.summary.tip").format({"band": "steady", "pool": "fresh", "squad": "2nd rifle squad", "prev": " (was shaken)"}),
		"Worst SIMPL band across your squads in this battle: steady (fresh, 2nd rifle squad).\nThe trend compares with the last recorded turn (was shaken).")
	## The two rows whose values start with a space keep that space through the CSV.
	assert_eq(_t("warroom.status.following"), "  ·  following {name}")
	assert_eq(_t("warroom.battle.summary.was").format({"band": "shaken"}), " (was shaken)")


func test_command_panel_keys_resolve_to_the_english_text() -> void:
	## sw-0dz2: the command panel's display text is a key in locales/en.csv.
	assert_eq(_t("command.movement.points").format({"spent": 3, "budget": 6}),
		"3 of 6 movement points planned. Right click a hex inside the gold line to move; {key.route_via}+right click adds a waypoint.")
	assert_eq(_t("command.route.clear").format({"n": 2, "es": "es"}), "Clear route (2 hexes)")
	assert_eq(_t("command.detach.what").format({"band": "caravan", "at": "at Ashford", "n": 1, "s": ""}), "caravan at Ashford (1 squad)")
	assert_eq(_t("command.detach.hexes_to_go").format({"n": 2, "es": "es"}), " (2 hexes to go)")
	assert_eq(_t("command.army.title").format({"name": "Voss", "rank": "outrider"}), "Voss, outrider")
	assert_eq(_t("command.army.squads").format({"have": 2, "cap": 4}), "Army: 2 of 4 squads")
	## The padding-space values survive the CSV round trip: two spaces before a
	## squad name, one before the battleforce marker.
	assert_eq(_t("command.army.squad").format({"name": "2nd Rifle squad",
		"alive": 7, "size": 10, "force": _t("command.army.battleforce")}), "  2nd Rifle squad  7/10 units  · battleforce")
	assert_eq(_t("command.hex.your_det").format({"what": "convoy", "dest": _t("command.hex.dest_to").format({"name": "H6"}), "names": "Rifles"}),
		"  Your convoy to H6: Rifles")
	assert_eq(_t("command.hex.last_seen"), "  (last seen; not in sight now)")
	assert_eq(_t("command.owner.buy").format({"name": "Rifles", "price": 12, "cost": 10, "markup": 20}),
		"Buy Rifles: 12 Value (10 plus 20% remote)")
	assert_eq(_t("command.owner.output").format({"check": "✓ ", "name": "Rifles", "turns": 1, "s": "", "cost": 10}),
		"✓ Make Rifles (1 turn, 10 Value)")
	assert_eq(_t("command.line.detail").format({"what": "Goes to", "where": "H6"}), "    Goes to H6.")
	assert_eq(_t("command.sight.terms").format({"terms": "own, contact"}), " (own, contact)")


func test_replay_viewer_keys_resolve_to_the_english_text() -> void:
	## sw-0dz2: the replay viewer's HUD is a key in locales/en.csv.
	assert_eq(_t("replay.error").format({"error": "no replay"}), "Replay viewer: no replay")
	assert_eq(_t("replay.hud.line").format({"turn": 3, "frame": 41, "last": 90, "speed": "1.0", "paused": _t("replay.hud.paused")}),
		"Turn 3   tick 41/90   1.0x  (paused)")
	assert_eq(_t("replay.hud.player").format({"player": 1, "influence": 12, "value": 30}),
		"Player 1   influence 12   value 30")
	assert_eq(_t("replay.hud.result").format({"who": _t("replay.hud.wins").format({"player": 2}), "reason": "the turn limit"}),
		"Result: player 2 wins (the turn limit)")
	assert_string_ends_with(_t("replay.hud.controls"), "{key.replay_restart} restart   wheel zoom   right-drag pan")


func test_workshop_keys_resolve_to_the_english_text() -> void:
	## sw-0dz2: the behaviour workshop's display text is a key in locales/en.csv.
	assert_eq(_t("workshop.error.no_scenario"), "no workshop scenario to load")
	assert_eq(_t("workshop.title.run").format({"scenario": "Barrier road", "variant": "Baseline"}),
		"Barrier road · Baseline")
	assert_eq(_t("workshop.nothing").format({"error": "no workshop scenario to load"}),
		"Nothing to play: no workshop scenario to load")
	assert_eq(_t("workshop.hud.line").format({"when": _t("workshop.hud.tick").format({"turn": 3, "tick": 41}),
		"frame": 41, "last": 90, "speed": "1.0", "paused": _t("workshop.hud.paused")}),
		"turn 3 tick 41   frame 41/90   1.0x  (paused)")
	assert_string_ends_with(_t("workshop.hud.controls"), "{key.workshop_reload} reload   wheel zoom")
	assert_eq(_t("workshop.probe.line").format({"mark": "✓", "id": "s2", "kind": "morale", "when": "end",
		"value": 12, "pending": _t("workshop.probe.pending")}), "✓ s2  morale end = 12  (pending)")
	## The two rows whose values start with a space keep that space through the CSV.
	assert_eq(_t("workshop.hud.paused"), "  (paused)")
	assert_eq(_t("workshop.probe.pending"), "  (pending)")
	assert_eq(_t("workshop.title.component").format({"component": "Duel"}), "Workshop: Duel")


func test_dialogue_panel_key_resolves_to_the_english_text() -> void:
	## sw-0dz2: the dialogue panel's only display literal is a key in
	## locales/en.csv; the line and choice texts go through _say's fallback.
	assert_eq(_t("dialogue.continue"), "Continue ({key.end_turn})", "the panel puts in the key (KeyBindings.fill)")


func test_help_alerts_and_layout_keys_resolve_to_the_english_text() -> void:
	## sw-0dz2: the controls help, battle alerts and layout tooltips.
	assert_eq(_t("help.title"), "Controls")
	assert_eq(_t("help.section.reaction"), "Reaction window")
	assert_eq(_t("help.reaction"), "Marked squads can react to an enemy: click one, or use the Reactions list on the right. Moves are locked until the turn has played")
	assert_eq(_t("help.arena.abilities").format({"a1": "Q", "a2": "W", "a3": "R"}), "Q W R abilities")
	assert_eq(_t("help.playback").format({"end": "Space", "cancel": "Esc", "compare": "C"}).get_slice("
", 0),
		"While a turn plays out: Space or Esc skips to its end")
	assert_true(_t("help.overworld").contains("press \"Send to\" or \"Set rally point…\""), "quotes survive the CSV")
	assert_eq(_t("alerts.title_new").format({"count": 2}), "Battle alerts (2 new)")
	assert_eq(_t("alerts.row_new").format({"mark": _t("alerts.kind.start"), "turn": 3, "text": "Ford"}),
		"NEW  ⚔ Battle start · T3 · Ford")
	assert_eq(_t("alerts.tip_new"), "New since you last looked. Click to go to this battle")
	assert_eq(_t("layout.strip.hide").format({"title": "map"}), "Hide the map (more room for the view)")
	assert_eq(_t("layout.grip.tip"), "Drag to make the panel wider or narrower")


func test_controls_help_has_no_unfilled_placeholders() -> void:
	for part: Array in ControlsHelp.help():
		assert_false(String(part[0]).begins_with("help."), "section title resolved: %s" % part[0])
		assert_false(String(part[1]).contains("{"), "body filled: %s" % part[0])


func test_main_menu_renders_english() -> void:
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	var texts := _texts(m, [])
	for want: String in ["Simple War", "Story: Angelfall", "Skirmish", "Creature Arena", "Load game", "Replays", "Tools", "Options", "Quit"]:
		assert_has(texts, want)
	texts = _texts(m.open_skirmish(), [])
	for want: String in ["Skirmish", "Opponent", "Map", "Seed", "Random", "Back", "Start skirmish"]:
		assert_has(texts, want)
	texts = _texts(m.open_tools(), [])
	for want: String in ["Tools", "Map editor", "Arena workshop (test)", "Behaviour workshop", "Sound board", "Back"]:
		assert_has(texts, want)


func test_options_render_english_labels_and_choices() -> void:
	var o := OptionsScreen.new()
	add_child_autofree(o)
	var texts := _texts(o, [])
	for want: String in ["Options", "Window mode", "Window size", "VSync", "Frame rate limit",
			"Theme", "Your own themes", "Open themes folder", "Tooltips show after", "Team colours", "UI scale",
			"Display changes revert after", "A turn plays out over",
			"Battle alerts stay new for", "Forecast detail", "Privacy", "Telemetry", "Close (Esc)"]:
		assert_has(texts, want)
	var bar := o.find_child("Tabs", true, false) as TabBar
	assert_eq(range(bar.tab_count).map(func(i: int) -> String: return bar.get_tab_title(i)),
		["Gameplay", "Controls", "Display", "Sound", "Interface", "Accessibility"])
	assert_eq(_items(o.find_child("Mode", true, false)), ["Windowed", "Borderless fullscreen", "Exclusive fullscreen"])
	assert_has(_items(o.find_child("MaxFps", true, false)), "Unlimited")
	assert_has(_items(o.find_child("Turn", true, false)), "Instant")
	assert_has(_items(o.find_child("AlertSeconds", true, false)), "Until dismissed")
	assert_eq(_items(o.find_child("ForecastDetail", true, false)), ["Summary", "Numbers (tick, reactions)"])
	assert_has(_items(o.find_child("Scale", true, false)), "100%")


func test_settings_errors_are_english() -> void:
	assert_eq(GameSettings.set_value("no_such_setting", 1), "no such setting")


func test_reaction_radial_skip_says_close() -> void:
	var r := ReactionRadial.new()
	add_child_autofree(r)
	r.open(Vector2.ZERO, ["halt"])
	var tips: Array = []
	for c in r.get_children():
		if c is Button:
			tips.append((c as Button).tooltip_text)
	assert_has(tips, "Close")


func test_screens_set_no_english_literal_as_display_text() -> void:
	for path: String in SOURCES:
		var f := FileAccess.open(path, FileAccess.READ)
		assert_not_null(f, "%s opens" % path)
		if f == null:
			continue
		var lines := f.get_as_text().split("\n")
		for pattern: String in LITERAL_PATTERNS:
			var re := RegEx.create_from_string(pattern)
			for i in lines.size():
				assert_null(re.search(lines[i]), "%s:%d has a literal: %s" % [path, i + 1, lines[i].strip_edges()])
