class_name MainMenu
extends Control
## The game's start screen (sw-ip8.6, sw-nlv4.7, GDD 08 §8.5): one column of
## entries. Continue (the autosave, first and focused when there is one),
## Story (the Angelfall slice), Skirmish (its own setup overlay,
## SkirmishSetup: an AI controller profile on a skirmish map, the AI
## factory's maps, GDD 05 §5.4), Creature Arena (recruit a lineup and fight
## an AI handler, CreatureArena), Load game, Replays, Tools (a submenu: the
## Map editor, the War Data screen on its Maps tab; the arena workshop; the
## behaviour workshop), Options and Quit. Esc at the menu focuses Quit.
## Presentation only: it reads the core package to list profiles and maps,
## then hands a configured WarRoom the choice. Runs standalone (F6).

const STORY_SCENE := "res://src/presentation/angelfall/angelfall.tscn"
const WAR_ROOM_SCENE := "res://src/presentation/war_room/war_room.tscn"
const MENU_SCENE := "res://src/presentation/main_menu/main_menu.tscn"
const WORKSHOP_SCENE := "res://src/presentation/workshop/behaviour_workshop.tscn"
const CREATURE_ARENA_SCENE := "res://src/presentation/arena/creature_arena.tscn"
## The map the factory plays by default (hx.factory DEFAULTS["scenario"]).
const FACTORY_MAP := "skirmish_seeded"
## The separator between parts of a list row.
const DOT := "  ·  "

## Profile, difficulty and map template IDs offered, in menu order.
var profiles: PackedStringArray = PackedStringArray()
var difficulties: PackedStringArray = PackedStringArray()
var maps: PackedStringArray = PackedStringArray()

var _templates: TemplateTable
## The data hash of the content the game has now.
var _content: String = ""
var _error: Label
var _quit: Button
var _about: UiHelpLine
var _abouts: PackedStringArray = []
var _tagline: Label
var _title: Label
var _gap: Control
## The menu's entries, in order; the first one has the focus.
var _column: VBoxContainer
## The menu's windows: options, the skirmish setup, tools, the lists.
var ui: UiRoot


func _ready() -> void:
	PerfRecorder.start_if_requested(get_tree())
	if GameSettings.saved():
		GameSettings.apply(get_window())
	else:
		UiTheme.apply(get_window())
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	if l.is_valid():
		_templates = l.templates
		_content = l.data_hash
		_collect()
	_build_ui()
	if _templates == null:
		_say(_error, tr("menu.error.content").format({"errors": "; ".join(l.errors)}))
	_focus_first.call_deferred()


## Controller profiles, and mirror maps (the skirmish maps) with the factory's
## map first.
func _collect() -> void:
	var ids := _templates.ids()
	ids.sort()
	for id in ids:
		if _templates.is_abstract(id):
			continue
		match _templates.kind_of(id):
			"controller_profile":
				profiles.append(id)
			"difficulty":
				difficulties.append(id)
			"overworld_map":
				if _templates.values_of(id).get("mirror", false):
					maps.append(id)
	if maps.has(FACTORY_MAP):
		maps.remove_at(maps.find(FACTORY_MAP))
		maps.insert(0, FACTORY_MAP)
	if profiles.has("profile_utility"):
		profiles.remove_at(profiles.find("profile_utility"))
		profiles.insert(0, "profile_utility")
	var by_order := Array(difficulties)
	by_order.sort_custom(func(a: String, b: String) -> bool:
		return int(_templates.values_of(a).get("order", 0)) < int(_templates.values_of(b).get("order", 0)))
	difficulties = PackedStringArray(by_order)


static func _text(key: String) -> String:
	return String(TranslationServer.translate(key))


## A template's player-facing name; an unknown id reads as words
## ("playtest_overworld" -> "Playtest overworld"), never as a slug.
func _name(id: String) -> String:
	if _templates != null and _templates.has(id):
		return String(_templates.values_of(id).get("name", id))
	var words := id.replace("_", " ").strip_edges()
	return words.left(1).to_upper() + words.substr(1)


func _versus(profile: String, difficulty: String = "") -> String:
	if profile.is_empty():
		return ""
	return tr("menu.versus").format({"name": _name(profile)}) if difficulty.is_empty() \
		else tr("menu.versus.level").format({"name": _name(profile), "level": _name(difficulty)})


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(MenuBackdrop.new())
	# On the left, over the dark side of the picture; scrolls only when the
	# window is shorter than the menu (GDD 08 §8.2).
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var side := MarginContainer.new()
	side.theme_type_variation = &"MenuSide"
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(side)
	var col := VBoxContainer.new()
	col.name = "Menu"
	col.custom_minimum_size = Vector2(540, 0)
	col.theme_type_variation = &"TightGap"
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_child(col)
	_title = UiTheme.label(tr("menu.title"), "WordmarkLabel")
	_title.uppercase = true
	col.add_child(_title)
	_tagline = UiTheme.label(tr("menu.tagline"), "SubheadDimLabel")
	col.add_child(_tagline)
	resized.connect(_fit_window)
	_gap = Control.new()
	_gap.custom_minimum_size = Vector2(0, 14)
	col.add_child(_gap)
	_column = VBoxContainer.new()
	_column.name = "Entries"
	_column.theme_type_variation = &"TightGap"
	col.add_child(_column)
	var auto := autosave_info()
	if not auto.is_empty():
		var fits := _fits(auto)
		var go_on := _entry("Continue", tr("menu.continue").format({"map": _name(String(auto["map"])), "turn": int(auto["turn"])}),
			continue_game, "" if fits else tr("menu.old.game"))
		_fit_row_button(go_on)
		go_on.disabled = not fits
		go_on.tooltip_text = tr("menu.old.tip") if not fits \
			else tr("menu.continue.tip").format({"versus": _versus(String(auto["profile"]), String(auto["difficulty"])),
				"when": MenuList.friendly_date(String(auto["saved"]))})
	_entry("Story", tr("menu.story"), start_story)
	_entry("Skirmish", tr("menu.skirmish"), open_skirmish)
	_entry("CreatureArena", tr("menu.creature_arena"), start_creature_arena)
	_entry("Load", tr("menu.load_game"), open_saves)
	_entry("Replays", tr("menu.replays"), open_replays)
	_entry("Tools", tr("menu.tools"), open_tools)
	_entry("Options", tr("menu.options"), func() -> void: if ui.find(&"options") == null: OptionsScreen.open_over(self))
	_quit = Button.new()
	_quit.name = "Quit"
	_quit.text = tr("menu.quit")
	_style_entry(_quit)
	_quit.pressed.connect(func() -> void: get_tree().quit())
	col.add_child(_quit)
	# What the entry under the pointer (or the focus) is for.
	_about = UiHelpLine.new()
	_about.name = "About"
	_about.theme_type_variation = &"SoftLabel"
	_about.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	col.add_child(_about)
	_about.reserve(_abouts)
	_error = UiTheme.label("", "BadLabel", true)
	_error.name = "Error"
	_error.visible = false
	col.add_child(_error)
	ui = UiRoot.new()
	add_child(ui)
	_fit_window()


## Whether a save or a recording was made with the content the game has now.
## Any other can't be opened (MatchDriver.saves).
func _fits(entry: Dictionary) -> bool:
	return String(entry["content"]) == _content


## The part of a list row that says it can't be opened, and its action then.
func _mark_old(entry: Dictionary, open: Button) -> void:
	open.disabled = not _fits(entry)
	if open.disabled:
		open.tooltip_text = tr("menu.old.tip")


## An entry of the menu. `about` is what the line under the menu says of it
## ("": the entry's own words).
func _entry(node_name: String, text: String, on_press: Callable, about: String = "") -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	_style_entry(b)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void: on_press.call())
	if about.is_empty():
		about = tr("menu.about.%s" % node_name.to_snake_case())
	_abouts.append(about)
	b.focus_entered.connect(func() -> void: _about.say(about))
	b.mouse_entered.connect(func() -> void: _about.say(about))
	_column.add_child(b)
	return b


## A short window (a large interface scale) gets the entries alone, closer
## together, so the menu still shows without scrolling.
func _fit_window() -> void:
	var short := size.y < 620.0
	_title.theme_type_variation = &"TitleLabel" if short else &"WordmarkLabel"
	_tagline.visible = not short
	_gap.visible = not short
	_about.visible = not short
	for b: Node in _column.get_children() + [_quit]:
		if b is Button:
			(b as Button).custom_minimum_size.y = 32.0 if short else 40.0


static func _style_entry(b: Button) -> void:
	b.theme_type_variation = &"EntryButton"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 40)


func _focus_first() -> void:
	if not is_inside_tree() or ui.top() != null:
		return
	for c in _column.get_children():
		if c is Button and (c as Button).is_visible_in_tree() and not (c as Button).disabled:
			(c as Button).grab_focus()
			return


## Esc at the menu focuses Quit rather than quitting (GDD 08 §8.5); with a
## window open, the screen's UiRoot closes the window first.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and ui != null and ui.top() == null:
		_quit.grab_focus()
		get_viewport().set_input_as_handled()


func _heading(text: String) -> Label:
	return UiTheme.label(text, "HeadingLabel")


## Shows a refusal, or hides the line when there is none (no empty gap).
static func _say(line: Label, text: String) -> void:
	line.text = text
	line.visible = not text.is_empty()


## The autosave's listing (MatchDriver.saves), or {} when there is none.
static func autosave_info() -> Dictionary:
	for sv: Dictionary in MatchDriver.saves():
		if sv["slot"] == MatchDriver.AUTOSAVE:
			return sv
	return {}


## Loads the autosave (the Continue entry).
func continue_game() -> void:
	var w := load_room(String(autosave_info().get("path", "")))
	if w == null:
		_say(_error, tr("menu.continue.cannot").format({"error": MatchDriver.last_error}))
		return
	w.use_settings = true
	w.autosave = true
	_swap_to.call_deferred(w)


## The skirmish setup over the menu; its Start starts the match.
func open_skirmish() -> SkirmishSetup:
	var found := ui.find(&"skirmish")
	if found != null:
		return found as SkirmishSetup
	var w := SkirmishSetup.open_over(self, _templates, profiles, maps, difficulties)
	w.start_requested.connect(start_skirmish)
	w.battle_requested.connect(start_battle_skirmish)
	return w


## The Tools submenu over the menu: authoring and test screens, each with
## its one-line description at rest (GDD 08 §8.5).
func open_tools() -> UiWindow:
	var found := ui.find(&"tools")
	if found != null:
		return found
	var over := UiWindow.new()
	over.name = "Tools"
	over.id = &"tools"
	var col := over.dialog(480)
	col.theme_type_variation = &"FormGap"
	col.add_child(_heading(tr("menu.tools.title")))
	for t: Array in [["MapEditor", "menu.map_editor", "menu.map_editor.line", start_editor],
			["Arena", "menu.arena", "menu.arena.tip", start_arena],
			["Workshop", "menu.workshop", "menu.workshop.line", start_workshop],
			["Sounds", "menu.sounds", "menu.sounds.line", SoundBoard.open_over.bind(self)]]:
		var b := Button.new()
		b.name = t[0]
		b.text = tr(t[1])
		b.custom_minimum_size = Vector2(0, 36)
		b.pressed.connect(t[3])
		col.add_child(b)
		col.add_child(UiTheme.label(tr(t[2]), "SmallDimLabel", true))
	over.add_action(tr("menu.back"), over.close, "Back")
	ui.open(over)
	return over


func start_story() -> void:
	get_tree().change_scene_to_file.call_deferred(STORY_SCENE)


## A war room for a skirmish: player 1 against `profile` at `difficulty` ("":
## as the profile is) on `map`.
static func skirmish_room(profile: String, map: String, seed_value: int, difficulty: String = "") -> WarRoom:
	var w: WarRoom = load(WAR_ROOM_SCENE).instantiate()
	w.map_id = map
	w.map_seed = seed_value
	w.ai_profile = profile
	w.ai_difficulty = difficulty
	return w


## A war room on a saved game (MatchDriver.load_game), or null with the
## reason in MatchDriver.last_error.
static func load_room(path: String) -> WarRoom:
	var driver := MatchDriver.load_game(path)
	if driver == null:
		return null
	var w: WarRoom = load(WAR_ROOM_SCENE).instantiate()
	w.driver = driver
	w.ai_profile = String(driver.meta.get("profile", ""))
	w.ai_difficulty = String(driver.meta.get("difficulty", ""))
	w.map_seed = int(driver.meta.get("seed", 1))
	return w


## A war room watching a recorded match (MatchReplay.open), or null with
## the reason in MatchReplay.last_error.
static func replay_room(dir: String) -> WarRoom:
	var r := MatchReplay.open(dir)
	if r == null:
		return null
	var w: WarRoom = load(WAR_ROOM_SCENE).instantiate()
	w.replay = r
	w.player = int(r.info.get("human", 1))
	w.record_match = false
	return w


## A list row's button never widens the dialog: long text ends in an
## ellipsis, with the whole text in its tooltip (GDD 08 §8.2).
static func _fit_row_button(b: Button) -> void:
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = b.text


## A list over the menu (GDD 08 §8.5, sw-nlv4.9): a heading, the rows
## (MenuList, in the dialog's scrolling body), a line for a refusal and a
## pinned Back. {"over", "list", "said"}.
func _list_overlay(node_name: String, title: String) -> Dictionary:
	var over := UiWindow.new()
	over.name = node_name
	over.id = StringName(node_name)
	var col := over.dialog(560)
	col.theme_type_variation = &"FormGap"
	col.add_child(_heading(title))
	var list := MenuList.new()
	col.add_child(list)
	var said := UiTheme.label("", "BadLabel", true)
	said.name = "Said"
	said.visible = false
	col.add_child(said)
	over.add_action(tr("menu.back"), over.close, "Back")
	ui.open(over)
	return {"over": over, "list": list, "said": said}


## An empty list says what is missing and offers the next step: a skirmish
## (GDD 08 §8.5).
func _empty_state(list: MenuList, over: UiWindow, text: String) -> void:
	var said := UiTheme.label(text, "DimLabel", true)
	said.name = "Empty"
	list.add_child(said)
	var go := Button.new()
	go.name = "EmptySkirmish"
	go.text = tr("menu.empty.skirmish")
	go.custom_minimum_size = Vector2(0, 36)
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	go.pressed.connect(func() -> void:
		over.close()
		open_skirmish())
	list.add_child(go)
	over.focus_target = go


## The recorded matches, newest first, over the menu: one row per match
## (map, opponent, a friendly date; the seed on hover). Selecting a row
## shows Watch; a double click watches it.
func open_replays() -> UiWindow:
	var parts := _list_overlay("Replays", tr("menu.replays"))
	var over: UiWindow = parts["over"]
	var list: MenuList = parts["list"]
	var said: Label = parts["said"]
	var found := MatchReplay.list()
	if found.is_empty():
		_empty_state(list, over, tr("menu.replays.empty"))
	for m: Dictionary in found:
		var fill := {"map": _name(String(m["map"])), "versus": _versus(String(m["opponent"]), String(m["difficulty"])),
			"when": MenuList.friendly_date(String(m["started"])), "seed": int(m["seed"])}
		var row_name := "Replay_" + String(m["name"]).validate_node_name()
		var row := list.add_row(row_name, tr("menu.replay.row").format(fill) + ("" if _fits(m) else DOT + tr("menu.old")),
			tr("menu.replay.tip").format(fill))
		var watch := MenuList.add_action(row, tr("menu.replay.watch"), func() -> void:
			var w := replay_room(String(m["dir"]))
			if w == null:
				_say(said, tr("menu.replay.cannot").format({"error": MatchReplay.last_error}))
				return
			w.use_settings = true
			_swap_to.call_deferred(w), "Watch")
		_mark_old(m, watch)
	return over


## The saved games, newest first, over the menu: one row per save (its
## name if the player gave one, the map, turn, opponent and a friendly
## date). Selecting a row shows Load, Rename and Delete for that row only;
## Delete asks first (ConfirmWindow, Cancel focused). A double click loads.
func open_saves() -> UiWindow:
	var parts := _list_overlay("Saves", tr("menu.load_game"))
	var list: MenuList = parts["list"]
	# Selecting a row closes any rename left open on another.
	list.selected_changed.connect(func(_r: Control) -> void:
		for r in list.rows():
			var rr := r.get_node_or_null("RenameRow") as Control
			if rr != null:
				rr.visible = false)
	_fill_saves(parts["over"], parts["list"], parts["said"])
	return parts["over"]


## The name the player sees for a save slot: "Autosave", the name they gave
## it, or "" for a slot named from the map and the time (MatchDriver).
func save_name(sv: Dictionary) -> String:
	var slot := String(sv["slot"])
	if slot == MatchDriver.AUTOSAVE:
		return tr("menu.save.autosave")
	var made := RegEx.create_from_string("^%s-turn\\d+-\\d{8}-\\d{6}$" % String(sv["map"]))
	return "" if made.search(slot) != null else slot


## Rebuilds the save rows in place; selects the row whose file is
## `select_path`, or focuses the first row.
func _fill_saves(over: UiWindow, list: MenuList, said: Label, select_path: String = "") -> void:
	list.clear()
	var found := MatchDriver.saves()
	if found.is_empty():
		_empty_state(list, over, tr("menu.saves.empty"))
		_focus_later(list.get_node("EmptySkirmish"))
		return
	var pick: Control = null
	for sv: Dictionary in found:
		var shown := save_name(sv)
		var text: String = tr("menu.save.row").format({"name": "" if shown.is_empty() else shown + DOT,
			"map": _name(String(sv["map"])), "turn": int(sv["turn"]), "versus": _versus(String(sv["profile"]), String(sv["difficulty"])),
			"when": MenuList.friendly_date(String(sv["saved"]))}) + ("" if _fits(sv) else DOT + tr("menu.old"))
		var row_name := "Save_" + String(sv["slot"]).validate_node_name()
		var row := list.add_row(row_name, text)
		var path := String(sv["path"])
		# The confirm names the save short: "Autosave: Seeded skirmish, turn 13".
		var what := ("" if shown.is_empty() else shown + ": ") + tr("menu.save.what").format({"map": _name(String(sv["map"])), "turn": int(sv["turn"])})
		if path == select_path:
			pick = row
		var open := MenuList.add_action(row, tr("menu.save.load"), func() -> void:
			var w := load_room(path)
			if w == null:
				_say(said, tr("menu.save.cannot").format({"error": MatchDriver.last_error}))
				return
			w.use_settings = true
			w.autosave = true
			_swap_to.call_deferred(w), "Load")
		_mark_old(sv, open)
		var name_edit := LineEdit.new()
		var rename_row := HBoxContainer.new()
		MenuList.add_action(row, tr("menu.save.rename"), func() -> void:
			MenuList.actions_of(row).visible = false
			rename_row.visible = true
			name_edit.text = shown if String(sv["slot"]) != MatchDriver.AUTOSAVE else ""
			name_edit.grab_focus()
			name_edit.select_all(), "Rename")
		MenuList.add_action(row, tr("menu.save.delete"), func() -> void:
			var ask := ConfirmWindow.ask(self, tr("menu.save.delete_title"),
				tr("menu.save.delete_text").format({"name": what}), tr("menu.save.delete_confirm"))
			ask.confirmed.connect(func() -> void:
				if not MatchDriver.delete_save(path):
					_say(said, tr("menu.save.delete_failed").format({"error": MatchDriver.last_error}))
					return
				_say(said, "")
				_fill_saves(over, list, said)), "Delete")
		# Rename in place: the name field and its buttons replace the row's
		# actions until saved or cancelled.
		rename_row.name = "RenameRow"
		rename_row.theme_type_variation = &"MenuGap"
		rename_row.visible = false
		var indent := Control.new()
		indent.custom_minimum_size = Vector2(16, 0)
		rename_row.add_child(indent)
		name_edit.name = "Name"
		name_edit.placeholder_text = tr("menu.save.rename_hint")
		name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rename_row.add_child(name_edit)
		var commit := func() -> void:
			var to := MatchDriver.rename_save(path, name_edit.text)
			if to.is_empty():
				_say(said, tr("menu.save.rename_failed").format({"error": MatchDriver.last_error}))
				return
			_say(said, "")
			_fill_saves(over, list, said, to)
		name_edit.text_submitted.connect(func(_t: String) -> void: commit.call())
		var ok := Button.new()
		ok.name = "RenameOk"
		ok.text = tr("menu.save.rename_ok")
		ok.custom_minimum_size = Vector2(0, 36)
		ok.pressed.connect(commit)
		rename_row.add_child(ok)
		var cancel := Button.new()
		cancel.name = "RenameCancel"
		cancel.text = tr("menu.cancel")
		cancel.custom_minimum_size = Vector2(0, 36)
		cancel.pressed.connect(func() -> void:
			rename_row.visible = false
			MenuList.actions_of(row).visible = true
			MenuList.item_of(row).grab_focus())
		rename_row.add_child(cancel)
		row.add_child(rename_row)
	if pick != null:
		list.select(pick)
	_focus_later(MenuList.item_of(pick if pick != null else list.rows()[0]))


## Focuses `c` after the frame's changes, if it is still shown then (a
## refilled list keeps the keyboard in it).
func _focus_later(c: Control) -> void:
	var at := c.get_instance_id()  # an id, not the node: it may be freed by then
	(func() -> void:
		var now := instance_from_id(at) as Control
		if now != null and now.is_visible_in_tree():
			now.grab_focus()).call_deferred()


## The map editor as a screen: the War Data panel on its Maps tab, with a
## way back to this menu and "Play this map" (MapPlaytest) against a chosen
## controller profile.
static func editor_screen() -> Control:
	var root := Control.new()
	root.name = "MapEditor"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(UiTheme.backdrop("ScreenBackgroundPanel"))
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(col)
	# The bar keeps the tool screens' outer margin (GDD 08 §8.2, sw-nlv4.14).
	var bar := HBoxContainer.new()
	bar.name = "Bar"
	bar.theme_type_variation = &"MenuGap"
	var bar_box := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top"]:
		bar_box.add_theme_constant_override(side, ToolUi.MARGIN)
	bar_box.add_child(bar)
	col.add_child(bar_box)
	var back := Button.new()
	back.text = _text("menu.back_to_menu")
	back.pressed.connect(func() -> void: root.get_tree().change_scene_to_file.call_deferred(MENU_SCENE))
	bar.add_child(back)
	var title := UiTheme.label(_text("menu.map_editor"), "HeadingLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	var panel := WarDataPanel.new()
	panel.name = "WarData"
	var opponent := OptionButton.new()
	opponent.name = "Opponent"
	opponent.tooltip_text = _text("menu.editor.opponent_tip")
	var play := Button.new()
	play.name = "Play"
	play.text = _text("menu.editor.play")
	play.tooltip_text = _text("menu.editor.play_tip")
	var said := Label.new()
	said.name = "Said"
	said.theme_type_variation = &"BadLabel"
	opponent.custom_minimum_size.x = 200
	bar.add_child(said)
	bar.add_child(ToolUi.field(_text("menu.opponent"), opponent, 0))
	bar.add_child(play)
	panel.ready.connect(func() -> void:
		panel.show_maps()
		if panel.model.templates != null:
			# Names at rest, ids in the tooltip (sw-nlv4.14).
			for id in panel.model.ids_of("controller_profile"):
				ToolUi.add_template(opponent, panel.model, id)
			ToolUi.select_id(opponent, "profile_utility"))
	play.pressed.connect(func() -> void:
		said.text = play_map(root, panel, ToolUi.selected_id(opponent)))
	col.add_child(panel)
	return root


## Opens a playtest of the editor's open map over the editor screen `root`.
## Returns why not, or "".
static func play_map(root: Control, panel: WarDataPanel, profile: String) -> String:
	var canvas := panel.painter().canvas
	if canvas == null and panel.model.templates != null and panel.model.templates.has(panel.selected_id) \
			and panel.model.templates.kind_of(panel.selected_id) == "battle_map":
		panel.painter().open_map(panel.selected_id)  # the map selected on the left
		canvas = panel.painter().canvas
	if canvas == null:
		return String(TranslationServer.translate("menu.editor.no_map"))
	var made := MapPlaytest.start(panel.model, canvas, 1, panel.painter().scenario)
	if made["session"] == null:
		return String(TranslationServer.translate("menu.editor.cannot_play")).format({"error": "; ".join(made["errors"] as PackedStringArray)})
	var editor := root.get_child(1) as Control
	var over := VBoxContainer.new()
	over.name = "Playtest"
	over.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bar := HBoxContainer.new()
	over.add_child(bar)
	var back := Button.new()
	back.text = _text("menu.editor.back")
	back.pressed.connect(func() -> void:
		editor.visible = true
		over.queue_free())
	bar.add_child(back)
	var title := Label.new()
	var sc := panel.painter().scenario
	title.text = String(TranslationServer.translate("menu.playtest.title")).format({"name": canvas.name,
		"scenario": "" if sc == null else String(TranslationServer.translate("menu.playtest.scenario")).format({"id": sc.id}),
		"unsaved": String(TranslationServer.translate("menu.playtest.unsaved")) if canvas.dirty or (sc != null and sc.dirty) else ""})
	bar.add_child(title)
	var w: WarRoom = load(WAR_ROOM_SCENE).instantiate()
	w.driver = MatchDriver.new(made["session"], w.player)
	w.use_settings = true
	w.ai_profile = profile
	w.menu_scene = ""
	w.record_match = false
	w.size_flags_vertical = Control.SIZE_EXPAND_FILL
	w.ready.connect(func() -> void: w.contexts.tab_in())
	over.add_child(w)
	editor.visible = false
	root.add_child(over)
	return ""


func start_editor() -> void:
	_swap_to.call_deferred(editor_screen())


## Creature Arena, the playable mode (sw-l1su.52): recruit a lineup, then
## fight an AI handler turn by turn; its Menu button comes back here.
static func creature_arena_screen() -> Control:
	var a: CreatureArena = load(CREATURE_ARENA_SCENE).instantiate()
	a.menu_scene = MENU_SCENE
	return a


func start_creature_arena() -> void:
	_swap_to.call_deferred(creature_arena_screen())


## A battle-only skirmish (sw-l1su.95.3; SkirmishSetup.battle_choice): the
## Creature Arena screen on that setup, straight into the battle when the
## player's team is chosen, else its recruit screen on that format.
static func battle_skirmish_screen(setup: Dictionary) -> Control:
	var a := creature_arena_screen() as CreatureArena
	a.skirmish = setup.duplicate(true)
	return a


func start_battle_skirmish(setup: Dictionary) -> void:
	_swap_to.call_deferred(battle_skirmish_screen(setup))


## The Creature Arena test bench (sw-l1su): the behaviour workshop listing
## only the arena scenarios, with a button back to this menu.
static func arena_screen() -> Control:
	var w: BehaviourWorkshop = load(WORKSHOP_SCENE).instantiate()
	w.component_filter = "arena"
	w.menu_scene = MENU_SCENE
	return w


func start_arena() -> void:
	_swap_to.call_deferred(arena_screen())


## The behaviour workshop on every scenario (Tools), with a button back to
## this menu.
static func workshop_screen() -> Control:
	var w: BehaviourWorkshop = load(WORKSHOP_SCENE).instantiate()
	w.menu_scene = MENU_SCENE
	return w


func start_workshop() -> void:
	_swap_to.call_deferred(workshop_screen())


func start_skirmish(profile: String, map: String, seed_value: int, difficulty: String = "") -> void:
	var w := skirmish_room(profile, map, seed_value, difficulty)
	w.use_settings = true  # turns play out over the player's chosen time
	w.autosave = true
	_swap_to.call_deferred(w)


func _swap_to(scene: Node) -> void:
	var tree := get_tree()
	tree.root.add_child(scene)
	tree.current_scene = scene
	queue_free()
