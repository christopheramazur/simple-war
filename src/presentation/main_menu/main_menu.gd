class_name MainMenu
extends Control
## The game's start screen (sw-ip8.6): Story (the Angelfall slice) or a
## Skirmish against an AI controller profile on a skirmish map (the AI
## factory's maps, GDD 05 §5.4). Presentation only: it reads the core
## package to list profiles and maps, then hands a configured WarRoom the
## choice. Map editor opens the War Data screen on its Maps tab (the same
## panel the Godot editor plugin shows). Runs standalone (F6).

const STORY_SCENE := "res://src/presentation/angelfall/angelfall.tscn"
const WAR_ROOM_SCENE := "res://src/presentation/war_room/war_room.tscn"
const MENU_SCENE := "res://src/presentation/main_menu/main_menu.tscn"
const WORKSHOP_SCENE := "res://src/presentation/workshop/behaviour_workshop.tscn"
## The map the factory plays by default (hx.factory DEFAULTS["scenario"]).
const FACTORY_MAP := "skirmish_seeded"

## Profile and map template IDs offered, in menu order.
var profiles: PackedStringArray = PackedStringArray()
var maps: PackedStringArray = PackedStringArray()

var _templates: TemplateTable
var _profile_pick: OptionButton
var _profile_text: Label
var _map_pick: OptionButton
var _seed: SpinBox
var _error: Label
## The menu's windows: options, the saves and replays lists.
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
		_collect()
	_build_ui()
	if _templates == null:
		_error.text = tr("menu.error.content").format({"errors": "; ".join(l.errors)})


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
			"overworld_map":
				if _templates.values_of(id).get("mirror", false):
					maps.append(id)
	if maps.has(FACTORY_MAP):
		maps.remove_at(maps.find(FACTORY_MAP))
		maps.insert(0, FACTORY_MAP)
	if profiles.has("profile_utility"):
		profiles.remove_at(profiles.find("profile_utility"))
		profiles.insert(0, "profile_utility")


static func _text(key: String) -> String:
	return String(TranslationServer.translate(key))


func _name(id: String) -> String:
	return String(_templates.values_of(id).get("name", id)) if _templates != null else id


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(UiTheme.backdrop("ScreenBackgroundPanel"))
	# The menu is centred while it fits and scrolls when the window is
	# shorter than it (a small window, or a large UI scale).
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var centre := CenterContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(centre)
	var panel := PanelContainer.new()
	panel.name = "Menu"
	panel.custom_minimum_size = Vector2(460, 0)
	panel.theme_type_variation = &"MenuPanel"
	centre.add_child(panel)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"MenuGap"
	panel.add_child(col)
	var title := Label.new()
	title.text = tr("menu.title")
	title.theme_type_variation = &"BrandLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	col.add_child(HSeparator.new())
	var story := Button.new()
	story.text = tr("menu.story")
	story.custom_minimum_size = Vector2(0, 36)
	story.pressed.connect(start_story)
	col.add_child(story)
	col.add_child(HSeparator.new())
	col.add_child(_heading(tr("menu.skirmish")))
	col.add_child(_dim(tr("menu.opponent")))
	_profile_pick = OptionButton.new()
	for id in profiles:
		_profile_pick.add_item(_name(id))
	_profile_pick.item_selected.connect(func(_i: int) -> void: _describe())
	col.add_child(_profile_pick)
	_profile_text = _dim("")
	_profile_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_profile_text.custom_minimum_size = Vector2(412, 0)
	_profile_text.theme_type_variation = &"SmallDimLabel"
	col.add_child(_profile_text)
	col.add_child(_dim(tr("menu.map")))
	_map_pick = OptionButton.new()
	for id in maps:
		_map_pick.add_item(_name(id) + (tr("menu.map.factory") if id == FACTORY_MAP else ""))
	col.add_child(_map_pick)
	var seed_row := HBoxContainer.new()
	seed_row.add_child(_dim(tr("menu.seed")))
	_seed = SpinBox.new()
	_seed.min_value = 1
	_seed.max_value = 999999
	_seed.value = 1
	_seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(_seed)
	var roll := Button.new()
	roll.text = tr("menu.random")
	roll.pressed.connect(func() -> void: _seed.value = randi_range(1, 999999))
	seed_row.add_child(roll)
	col.add_child(seed_row)
	var go := Button.new()
	go.text = tr("menu.start")
	go.custom_minimum_size = Vector2(0, 36)
	go.disabled = profiles.is_empty() or maps.is_empty()
	go.pressed.connect(func() -> void: start_skirmish(_selected(profiles, _profile_pick),
		_selected(maps, _map_pick), int(_seed.value)))
	col.add_child(go)
	col.add_child(HSeparator.new())
	# The rest in two columns, so the menu stays short.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.theme_type_variation = &"MenuGap"
	col.add_child(grid)
	var load_game := Button.new()
	load_game.name = "Load"
	load_game.text = tr("menu.load_game")
	load_game.pressed.connect(open_saves)
	var replays := Button.new()
	replays.name = "Replays"
	replays.text = tr("menu.replays")
	replays.pressed.connect(open_replays)
	var editor := Button.new()
	editor.text = tr("menu.map_editor")
	editor.pressed.connect(start_editor)
	var arena := Button.new()
	arena.name = "Arena"
	arena.text = tr("menu.arena")
	arena.tooltip_text = tr("menu.arena.tip")
	arena.pressed.connect(start_arena)
	var options := Button.new()
	options.name = "Options"
	options.text = tr("menu.options")
	options.pressed.connect(func() -> void: if ui.find(&"options") == null: OptionsScreen.open_over(self))
	for b: Button in [load_game, replays, editor, arena, options]:
		b.custom_minimum_size = Vector2(0, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
	var quit := Button.new()
	quit.text = tr("menu.quit")
	quit.pressed.connect(func() -> void: get_tree().quit())
	col.add_child(quit)
	_error = UiTheme.label("", "BadLabel")
	col.add_child(_error)
	ui = UiRoot.new()
	add_child(ui)
	_describe()


func _heading(text: String) -> Label:
	return UiTheme.label(text, "HeadingLabel")


func _dim(text: String) -> Label:
	return UiTheme.label(text, "DimLabel")


func _selected(ids: PackedStringArray, pick: OptionButton) -> String:
	return ids[pick.selected] if pick.selected >= 0 and pick.selected < ids.size() else ""


func _describe() -> void:
	var id := _selected(profiles, _profile_pick)
	_profile_text.text = ProfileCard.text(_templates.values_of(id)) if not id.is_empty() else ""


func start_story() -> void:
	get_tree().change_scene_to_file.call_deferred(STORY_SCENE)


## A war room for a skirmish: player 1 against `profile` on `map`.
static func skirmish_room(profile: String, map: String, seed_value: int) -> WarRoom:
	var w: WarRoom = load(WAR_ROOM_SCENE).instantiate()
	w.map_id = map
	w.map_seed = seed_value
	w.ai_profile = profile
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


## The recorded matches, newest first, over the menu. Picking one opens it
## as a replay.
func open_replays() -> Control:
	var parts := _list_overlay("Replays", tr("menu.replays"))
	var list: VBoxContainer = parts["list"]
	var said: Label = parts["said"]
	var found := MatchReplay.list()
	if found.is_empty():
		list.add_child(_dim(tr("menu.replays.empty")))
	for m: Dictionary in found:
		var b := Button.new()
		var map := String(m["map"])
		var versus := String(m["opponent"])
		b.text = tr("menu.replay.row").format({"map": _name(map) if _templates != null and _templates.has(map) else map, "seed": int(m["seed"]),
			"versus": "" if versus.is_empty() else tr("menu.versus").format({"name": _name(versus) if _templates != null and _templates.has(versus) else versus}), "started": String(m["started"])})
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_fit_row_button(b)
		b.pressed.connect(func() -> void:
			var w := replay_room(String(m["dir"]))
			if w == null:
				said.text = tr("menu.replay.cannot").format({"error": MatchReplay.last_error})
				return
			w.use_settings = true
			_swap_to.call_deferred(w))
		list.add_child(b)
	return parts["over"]


## A list over the menu with a heading, a scrolling list, a line for a
## refusal and a Back button: {"over", "list", "said"}.
## A list row's button never widens the dialog: long text ends in an
## ellipsis, with the whole text in its tooltip (GDD 08 §8.2).
static func _fit_row_button(b: Button) -> void:
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = b.text


func _list_overlay(node_name: String, title: String) -> Dictionary:
	var over := UiWindow.new()
	over.name = node_name
	over.id = StringName(node_name)
	var col := over.dialog(560)
	col.theme_type_variation = &"FormGap"
	col.add_child(_heading(title))
	# The dialog's body scrolls; the list sits in it (one scroll per panel).
	var list := VBoxContainer.new()
	list.name = "List"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(list)
	var said := UiTheme.label("", "BadLabel")
	said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(said)
	over.add_action(tr("menu.back"), over.close, "Back")
	UiRoot.of(self).open(over)
	return {"over": over, "list": list, "said": said}


## The list of saved games, newest first, over the menu. Picking one loads
## it.
func open_saves() -> Control:
	var parts := _list_overlay("Saves", tr("menu.load_game"))
	var list: VBoxContainer = parts["list"]
	var said: Label = parts["said"]
	var found := MatchDriver.saves()
	if found.is_empty():
		list.add_child(_dim(tr("menu.saves.empty")))
	for sv: Dictionary in found:
		var row := HBoxContainer.new()
		row.name = "Save_" + String(sv["slot"])
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var map := String(sv["map"])
		var versus := String(sv["profile"])
		b.text = tr("menu.save.row").format({"slot": tr("menu.save.autosave") if sv["slot"] == MatchDriver.AUTOSAVE else String(sv["slot"]),
			"map": _name(map) if _templates != null and _templates.has(map) else map, "turn": int(sv["turn"]),
			"versus": "" if versus.is_empty() else tr("menu.versus").format({"name": _name(versus) if _templates != null and _templates.has(versus) else versus}), "saved": String(sv["saved"])})
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_fit_row_button(b)
		b.pressed.connect(func() -> void:
			var w := load_room(String(sv["path"]))
			if w == null:
				said.text = tr("menu.save.cannot").format({"error": MatchDriver.last_error})
				return
			w.use_settings = true
			w.autosave = true
			_swap_to.call_deferred(w))
		row.add_child(b)
		var name_edit := LineEdit.new()
		name_edit.name = "Name"
		name_edit.placeholder_text = tr("menu.save.rename_hint")
		name_edit.custom_minimum_size = Vector2(110, 0)
		row.add_child(name_edit)
		var rename := Button.new()
		rename.name = "Rename"
		rename.text = tr("menu.save.rename")
		rename.pressed.connect(func() -> void:
			if MatchDriver.rename_save(String(sv["path"]), name_edit.text).is_empty():
				said.text = tr("menu.save.rename_failed").format({"error": MatchDriver.last_error})
				return
			_reopen_saves(parts["over"]))
		row.add_child(rename)
		var del := Button.new()
		del.name = "Delete"
		del.text = tr("menu.save.delete")
		del.pressed.connect(func() -> void:
			if not MatchDriver.delete_save(String(sv["path"])):
				said.text = tr("menu.save.delete_failed").format({"error": MatchDriver.last_error})
				return
			_reopen_saves(parts["over"]))
		row.add_child(del)
		list.add_child(row)
	return parts["over"]


func _reopen_saves(old: Control) -> void:
	if old is UiWindow:
		(old as UiWindow).close()
	open_saves.call_deferred()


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
	var bar := HBoxContainer.new()
	col.add_child(bar)
	var back := Button.new()
	back.text = _text("menu.back_to_menu")
	back.pressed.connect(func() -> void: root.get_tree().change_scene_to_file.call_deferred(MENU_SCENE))
	bar.add_child(back)
	var title := Label.new()
	title.text = _text("menu.map_editor")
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
	bar.add_child(VSeparator.new())
	bar.add_child(opponent)
	bar.add_child(play)
	bar.add_child(said)
	panel.ready.connect(func() -> void:
		panel.show_maps()
		if panel.model.templates != null:
			for id in panel.model.ids_of("controller_profile"):
				opponent.add_item(id)
				if id == "profile_utility":
					opponent.select(opponent.item_count - 1))
	play.pressed.connect(func() -> void:
		var profile := opponent.get_item_text(opponent.selected) if opponent.selected >= 0 else ""
		said.text = play_map(root, panel, profile))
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


## The Creature Arena test bench (sw-l1su): the behaviour workshop listing
## only the arena scenarios, with a button back to this menu.
static func arena_screen() -> Control:
	var w: BehaviourWorkshop = load(WORKSHOP_SCENE).instantiate()
	w.component_filter = "arena"
	w.menu_scene = MENU_SCENE
	return w


func start_arena() -> void:
	_swap_to.call_deferred(arena_screen())


func start_skirmish(profile: String, map: String, seed_value: int) -> void:
	var w := skirmish_room(profile, map, seed_value)
	w.use_settings = true  # turns play out over the player's chosen time
	w.autosave = true
	_swap_to.call_deferred(w)


func _swap_to(scene: Node) -> void:
	var tree := get_tree()
	tree.root.add_child(scene)
	tree.current_scene = scene
	queue_free()
