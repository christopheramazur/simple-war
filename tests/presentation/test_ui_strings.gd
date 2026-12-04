extends GutTest
## Display strings of the main menu, the options screen, the game settings
## messages and the reaction radial (sw-ll4.9.3): each is a key in
## locales/en.csv that resolves to the English the screen showed before, and
## the screens render that English. The source scan keeps English literals
## from coming back into the label setters. Placeholders go through
## String.format, as in the glossary (en.csv rows use {name}).

const SOURCES := [
	"res://src/presentation/main_menu/main_menu.gd",
	"res://src/presentation/options/options_screen.gd",
	"res://src/presentation/options/game_settings.gd",
	"res://src/presentation/planning/reaction_radial.gd",
]
## Setters and helpers that take display text: the argument must be a key.
const LITERAL_PATTERNS := [
	"\\.text = \"[A-Za-z]", "tooltip_text = \"[A-Za-z]", "placeholder_text = \"[A-Za-z]",
	"add_item\\(\"[A-Za-z]", "_row\\(\"[A-Za-z]", "_heading\\(\"[A-Za-z]", "_dim\\(\"[A-Za-z]",
	"UiTheme\\.label\\(\"[A-Za-z]",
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
	assert_eq(_t("menu.replay.row").format({"map": "Skirmish Mirror", "seed": 3,
		"versus": "", "started": "2026-11-30 07:00"}), "Skirmish Mirror  ·  seed 3  ·  2026-11-30 07:00")
	assert_eq(_t("menu.versus").format({"name": "Turtle"}), " vs Turtle")
	assert_eq(_t("menu.save.row").format({"slot": "Autosave", "map": "Mirror", "turn": 4,
		"versus": "", "saved": "today"}), "Autosave  ·  Mirror, turn 4  ·  today")
	assert_eq(_t("menu.error.content").format({"errors": "a; b"}), "Content failed to load: a; b")
	assert_eq(_t("menu.playtest.title").format({"name": "Mirror", "scenario": "",
		"unsaved": _t("menu.playtest.unsaved")}), "Playtest: Mirror  (unsaved changes)")
	assert_eq(_t("options.fps.value").format({"fps": 144}), "144 fps")
	assert_eq(_t("options.size.value").format({"w": 1280, "h": 720}), "1280 × 720")
	assert_eq(_t("options.scale.value").format({"percent": 125}), "125%")
	assert_eq(_t("options.seconds").format({"n": 5}), "5 seconds")
	assert_eq(_t("options.err.could_not_write").format({"path": "user://settings.cfg"}),
		"could not write user://settings.cfg")


func test_main_menu_renders_english() -> void:
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	var texts := _texts(m, [])
	for want: String in ["Simple War", "Story: Angelfall", "Skirmish", "Opponent", "Map", "Seed",
			"Random", "Start skirmish", "Load game", "Replays", "Map editor", "Options", "Quit"]:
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
		["Gameplay", "Controls", "Display", "Interface", "Accessibility"])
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
