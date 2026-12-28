class_name WarRoom
extends Control
## The multi-battle view (GDD 04 §4.8, R2Q19, R3Q20, R4Q15): the overworld
## or a focused battle in the main view, picture-in-picture battle views,
## the battles menu and the player's commanders. Presentation only: what is
## shown lives in ViewContexts; the session is read through observe /
## observe_battle. Runs standalone (F6) on a demo session with two battles.
##
## Controls: Tab / Shift+Tab swap battles (Tab tabs in from the overworld),
## Esc exits a battle, F follows the selected commander, Backspace or a
## right click deselects all, mouse wheel zooms (zooming in on a battle hex
## enters it), left click selects a commander or hex, Space ends the turn.
## PiP views: click to swap into the main view, drag to move. The line at
## the bottom says what the mouse and keys do right now; "Controls" lists
## them all.
##
## Overworld orders (sw-ll4.19): with a commander selected, the hexes it
## can enter this turn are outlined, and
## hovering a hex previews the route. Right click moves there, shift +
## right click adds a waypoint to the planned route, right click on the
## commander clears it. A garrison, convoy or producing feature on a
## selected hex has a "send to" button: the next hex or commander clicked
## is its destination.
##
## Playback (sw-ll4.19, sw-ll4.27.4): with `turn_seconds` above 0, a resolved
## turn is played out over that long (commanders and convoys walk their hexes,
## battles replay tick by tick) before the next Planning is shown. Space or
## Esc skips it; a left click inspects the squad under it (its card shows)
## and selects it as Planning does (sw-bafi.2), but no click or key issues
## orders ("Orders open in Planning"). The game itself has already resolved: playback
## only delays what is drawn.
##
## Planning in the focused battle (sw-ip8.3, GDD 01 Input and UI, 02 §2.2):
## a BattlePlanner per battle keeps the selection, control groups and
## drafted orders; drafts are submitted as they change, and the forecast
## (forecast_battle) draws intent ghosts and coming contacts. Left click
## selects (shift adds, ctrl toggles, double click selects the type), drag
## box-selects, right click moves (alt: into a new line formation) or
## attacks the enemy under the cursor. GUIDE actions (PlanningInput,
## remappable): H hold, A attack-move, B fall back, Shift+W withdraw, R run,
## Q ability menu, 0-9 recall / Ctrl+n assign / Shift+n add control groups,
## F1-F4 recall / Ctrl+F1-F4 set camera bookmarks.
## Reaction window: reactable squads are marked; clicking one opens the
## reaction radial, and the side panel lists every opportunity across
## battles as a scrollable reaction queue.

## Emitted for the Space key / End turn button; the owner advances the
## session. The demo handles it itself.
signal end_turn_requested

const PIP_SIZE: Vector2 = Vector2(240, 160)

@export var player: int = 1
## Applied once the demo is built (the mock uses it): "", "battle" (focus
## the first battle), "pip" (focus the first, pin the second) or "plan"
## (focus the first, select its squads and draft a move into a new line),
## "move" (select a free commander on the overworld) or "play" (a battle
## turn frozen halfway through its playback).
@export var demo_view: String = ""
## A map to play (with no session given): the war room makes its own
## session and plays `player` against the map's guards and triggers.
@export var map_id: String = ""
@export var map_seed: int = 1
## A skirmish (with `map_id`): every other player is played by this
## controller_profile (data, kind controller_profile) through ProfileController,
## the same AI the factory evolves.
@export var ai_profile: String = ""
## How hard it is: a `difficulty` template laid over it ("": as it is).
@export var ai_difficulty: String = ""
## Seconds a resolved turn takes to play out; 0 shows the result at once.
@export var turn_seconds: float = 0.0
## Take `turn_seconds` from the player's saved settings (GameSettings)
## instead; the main menu sets this.
@export var use_settings: bool = false
## Save to the "autosave" slot after every resolved turn (the main menu
## sets this for games started or loaded from it).
@export var autosave: bool = false
## Shown by the "Main menu" button; empty hides it.
@export_file("*.tscn") var menu_scene: String = "res://src/presentation/main_menu/main_menu.tscn"

## This room's handle on the match (GDD 04 §4.5): every read and order goes
## through it; the room never holds the session.
var client: GameClient
## AI opponents: player -> controller (HeadlessOverworld.plan_for/react_for).
var ai: Dictionary = {}
## Runs the match for this room (its server side): the AI seats, ending
## turns, the match log. Set before the room is ready to play a given match
## (a loaded game, a playtest); otherwise the room makes one.
var driver: MatchDriver
## A recorded match to watch (set before the room is ready): ending the
## turn plays the next recorded turn, and the room gives no orders.
var replay: MatchReplay
## Replay: play the next turn as soon as one has been shown.
var auto_play: bool = false
var _end_button: Button
var _menu_button: Button
## The top bar's turn, phase and place.
var _status: Label
## The Value held and what comes in a turn, first in the top bar.
var _purse: Label
## The top bar: where and when, the game menu, End turn (GDD 08 §8.3).
var _top_bar: Control
## How many commanders wait for orders; a press goes to the next of them.
var _idle_button: Button
## Replay: whose view is shown (sw-45su.8).
var _view_pick: PerspectivePicker
var _turn_slider: HSlider
## Write a match log (MatchLog) for sessions this room makes from a map.
@export var record_match: bool = true
var match_log: MatchLog
var _phase_banner: PanelContainer
var _phase_text: Label
var contexts: ViewContexts
## Defined terms for the panel's hoverable titles (sw-ip8.4).
var glossary: Glossary

var _main: ContextView
## The overworld minimap frame (sw-80ee): shows the whole map and moves the camera.
var _minimap: OverworldMinimap
var _pip_layer: Control
## The lists beside the map, each a spec in data/ui/panels.
var _battles: UiPanel
var _commanders: UiPanel
var _events: UiPanel
var _hud: Label
var _dirty: bool = false
## Observations shared by the panels of one refresh (state cannot change inside it).
var _obs_cache: Dictionary = {}
var _caching: bool = false
## The last client.observe() and what it depended on (_obs).
var _kept_obs: Dictionary = {}
var _kept_stamp: Array = []
## The battle view's controls: planning and reactions (sw-4upn.9).
var battle: BattleScreen
## Overworld orders: map clicks, routes, rally points, send to (sw-4upn.10).
var orders := WarRoomOrders.new(self)
var drafts := WarRoomDrafts.new(self)
var input := WarRoomInput.new(self)  ## GUIDE keys and hotkeys (sw-4upn.10)
var camera := WarRoomCamera.new(self)  ## the wheel, held keys and following a turn
var log_panel := WarRoomLogPresenter.new(self)  ## the battle feed and turn log (sw-4upn.10)
var side_panels := WarRoomSidePanels.new(self)  ## pips, the battle menu and commanders (sw-4upn.10)
var cards := WarRoomCards.new(self)  ## the hover and squad cards (sw-4upn.10)
var battle_panel := WarRoomBattlePanel.new(self)  ## the relation tip and squad comparison (sw-4upn.10)
var hud_view := WarRoomHudPresenter.new(self)  ## top bar, purse and phase banner (sw-4upn.10)
var _turn_seen: int = -1
var _planning_input: PlanningInput
var _gamepad_cursor: GamepadCursor
## What is selected on the overworld (SelectionModel, by a spec of its own).
var _selection: UiPanel
var actions := WarRoomActions.new(self)  ## what a press on a data panel does (sw-mv0m.4)
var _banner: PanelContainer
var _banner_text: Label
## What each turn told the player (the Events panel).
var feed := EventFeed.new()
var _log_turn: int = -1
## Dialogues a trigger started and not yet played (sw-62i): dialogue IDs.
var _dialogues: PackedStringArray = PackedStringArray()
var _dialogue_panel: DialoguePanel
## The left column shown in a battle: scores and the squad card.
## Where the panels are (data/ui/layouts/war_room.json).
var layout: UiLayout
## Every panel by id, as the layout places them (kept to place them again).
var _panels: Dictionary = {}
var _battle_box: BattlePanel
## The squad whose card is shown (clicked), and the one under the cursor.
var _inspected: int = -1
var _hovered: int = -1
var _hover_plot: int = -1
## The resolved turn playing out, if any.
var playback := WarRoomPlayback.new()
## The playback frame the battle panel's card was last built for (-1 none):
## the card rebuilds only when the shown moment changes (sw-ll4.27.3).
var _play_card_frame: int = -1
## The screen's windows (sw-ijp.2): modals, the playback blocker, the hover card.
var ui: UiRoot
var _blocker: PlaybackBlocker
## Hover cards that can be kept (GDD 08 §8.3a, PinCard): what the player
## knows about the hex under the cursor (overworld), and the squad under it
## (battle, when no squad is selected to compare it with).
var _hex_card: PinCard
var _squad_card: PinCard
## The hex and squad the cards were last asked for ("" for none).
var _hex_key: String = ""
var _squad_key: String = ""
## Whether the battle view shows a pair-relation tip (no squad card then).
var _relation_on: bool = false
var _terrain_colors: Dictionary = {}
## The results screen, while it is open.
var results: ResultsScreen
var _results_shown: bool = false


func _ready() -> void:
	# A click on a button does not leave Space on it: Space ends the turn (sw-iqz6.7).
	add_child(ClickFocus.new(), false, INTERNAL_MODE_FRONT)
	if replay != null:
		driver = MatchDriver.new(null, player)
		driver.follow(replay)
		driver.meta = {"map": "", "seed": map_seed, "profile": "", "human": player}
		map_id = ""
		ai_profile = ""
	elif driver != null:  # a given match: its session, AI seats and tallies
		player = driver.human
		ai = driver.ai
		map_id = ""  # no match log for a loaded game
	else:
		var clock := GameSettings.clock_config()  # the untimed assist (sw-ll4.30)
		driver = MatchDriver.new(MatchDriver.demo_session(clock) if map_id.is_empty() else MatchDriver.play_session(map_id, map_seed, clock), player)
		driver.meta = {"map": map_id, "seed": map_seed, "profile": ai_profile, "difficulty": ai_difficulty, "human": player}
	end_turn_requested.connect(_end_turn)
	client = driver.client(player)
	if ai.is_empty() and not ai_profile.is_empty():
		ai = driver.seat_opponents(ai_profile, map_seed, ai_difficulty)
	driver.ai = ai
	driver.autosave = autosave
	if record_match and not map_id.is_empty() and match_log == null:
		match_log = driver.start_log({"human": player, "opponent": ai_profile if not ai.is_empty() else "story",
			"difficulty": ai_difficulty if not ai.is_empty() else ""})
		if match_log != null:  # developer information: the console, not the feed (GDD 08 §8.1)
			print("Match log: " + match_log.os_path())
	driver.match_log = match_log
	glossary = Glossary.from_templates(client.templates)
	_build_ui()
	input.bind_keys()
	_turn_seen = client.turns_resolved()
	contexts = ViewContexts.new(player)
	contexts.changed.connect(_queue_refresh)
	contexts.camera_changed.connect(_on_camera_changed)
	contexts.sync(_obs())
	match demo_view:
		"battle":
			contexts.tab_in()
		"pip":
			var all := contexts.battles()
			if all.size() >= 2:
				contexts.focus_battle(all[0])
				contexts.pin(all[1])
				contexts.select_commander(contexts.menu()[0]["commanders"][0])
		"plan":
			if contexts.tab_in():
				var pl := planner(contexts.focus)
				pl.select(pl.own_squads())
				pl.move_to(pl.selection_centre() + Vector2(35, 8), true)
		"move":  # the overworld with a free commander selected: its reach
			for cmd: Dictionary in _obs().get("commanders", []):
				if cmd["player"] == player and cmd["engagement"] < 0:
					contexts.select_commander(cmd["id"])
					break
		"play":  # a battle turn frozen halfway through its playback
			if contexts.tab_in():
				_refresh()
				var pl := planner(contexts.focus)
				pl.select(pl.own_squads())
				pl.move_to(pl.selection_centre() + Vector2(35, 8), true)
				turn_seconds = 5.0
				_end_turn()
				if playing():
					playback.t = 0.5
					set_process(false)
	set_process(false)
	_refresh()


## The GUIDE actions hold lambdas that capture the WarRoomInput, which holds
## the actions: a RefCounted cycle. Dropping the keys with the host breaks it.
## PREDELETE comes before _exit_tree, so the mapping context is disabled here
## first: a context left enabled in GUIDE with no owner hangs later rooms.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and input.keys != null:
		input.keys.disable(self)
		input.keys = null


func _exit_tree() -> void:
	if input.keys != null:
		input.keys.disable(self)
	wait_forecasts()
	if contexts != null and contexts.changed.is_connected(_queue_refresh):
		contexts.changed.disconnect(_queue_refresh)
		contexts.camera_changed.disconnect(_on_camera_changed)


# --- building ----------------------------------------------------------------

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UiTheme.ensure(get_window())  # standalone (F6): the menu did not set it
	var bg := UiTheme.backdrop("ScreenBackgroundPanel")
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	# Every panel is built here and registered by id; where each goes is
	# data (data/ui/layouts/war_room.json, UiLayout).
	var panels := {}
	_battle_box = BattlePanel.new()
	_battle_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panels["battle_panel"] = _battle_box
	_terrain_colors = ContextView.feature_colors(client.templates)
	_main = ContextView.new()
	_main.terrain_colors = _terrain_colors
	_main.terrain_labels = TerrainText.names_of(client.templates)
	_main.hex_board.feature_info = HexBoard.infos_of(client.templates)
	_main.hex_board.layout_at = client.rules.layout_at
	_main.art = ArtSet.core()
	_main.commander_ids = client.rules.commander_ids
	_main.hex_clicked.connect(_on_hex_clicked)
	_main.zoomed.connect(camera.on_zoomed)
	_main.map_moved.connect(camera.on_map_moved)
	_main.battle_camera.connect(func(z: float, c: Vector2) -> void: contexts.set_battle_camera(z, c))
	_main.hex_hovered.connect(_on_hex_hovered)
	_main.feature_hovered.connect(_light_site)
	_main.squad_hovered.connect(_on_squad_hovered)
	panels["map"] = _main
	_minimap = OverworldMinimap.new()
	_minimap.plot_clicked.connect(func(p: int) -> void: contexts.look_at(p))
	panels["minimap"] = _minimap
	_pip_layer = Control.new()
	_pip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panels["pips"] = _pip_layer
	_hex_card = PinCard.new()
	_hex_card.name = "HexCard"
	_hex_card.contexts = PackedStringArray(["overworld", "playback"])
	_hex_card.avoid = cards.in_the_way
	_hex_card.dock = PinCard.dock_for("hex")
	_hex_card.pin_requested.connect(cards.pin_card.bind(_hex_card))
	_squad_card = PinCard.new()
	_squad_card.name = "SquadHoverCard"
	_squad_card.contexts = PackedStringArray(["battle", "playback"])
	_squad_card.avoid = cards.in_the_way
	_squad_card.pin_requested.connect(cards.pin_card.bind(_squad_card))
	_build_battle_screen()
	panels["radial"] = battle.radial
	_planning_input = PlanningInput.new()
	_planning_input.command.connect(_on_command)
	add_child(_planning_input)
	# Pad cursor (sw-wut): drives the same pointer path as the mouse, so it
	# goes last to draw over the panels.
	_gamepad_cursor = GamepadCursor.new()
	add_child(_gamepad_cursor)
	_hud = UiTheme.label("", "HudLabel")
	_hud.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panels["hud"] = _hud
	_battles = _data_panel()
	panels["battles"] = _battles
	_commanders = _data_panel()
	panels["commanders"] = _commanders
	_selection = _data_panel()
	panels["commander"] = _selection
	panels["orders"] = battle.orders_box
	panels["reactions"] = battle.reactions_box
	_events = _data_panel()
	panels["events"] = _events
	_banner = PanelContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.theme_type_variation = &"BannerPanel"
	_banner_text = UiTheme.label("", "HeadingLabel")
	_banner.add_child(_banner_text)
	_banner.hide()
	panels["outcome_banner"] = _banner
	_phase_banner = PanelContainer.new()
	_phase_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_phase_banner.theme_type_variation = &"BannerPanel"
	_phase_text = UiTheme.label("", "AccentLabel", true)
	_phase_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Centred between the floating panels, as wide as a line needs (it wraps).
	_phase_text.custom_minimum_size.x = 600
	_phase_banner.add_child(_phase_text)
	_phase_banner.hide()
	panels["phase_banner"] = _phase_banner
	# The top bar (GDD 08 §8.3): where and when, the game menu, End turn.
	var bar := PanelContainer.new()
	bar.name = "TopStrip"
	bar.theme_type_variation = &"TopBarPanel"
	var bar_row := HBoxContainer.new()
	bar_row.theme_type_variation = &"MenuGap"
	bar.add_child(bar_row)
	_purse = UiTheme.label("", "AccentLabel", false)
	_purse.name = "Purse"
	_purse.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_purse.mouse_filter = Control.MOUSE_FILTER_PASS
	bar_row.add_child(_purse)
	bar_row.add_child(VSeparator.new())
	_status = UiTheme.label("", "", false)
	_status.name = "Status"
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_PASS
	bar_row.add_child(_status)
	_idle_button = Button.new()
	_idle_button.name = "Idle"
	_idle_button.tooltip_text = _tr("warroom.idle.tip")
	_idle_button.focus_mode = Control.FOCUS_NONE
	_idle_button.custom_minimum_size.y = 36
	_idle_button.pressed.connect(side_panels.next_idle)
	_idle_button.hide()
	bar_row.add_child(_idle_button)
	var menu := Button.new()
	menu.name = "Menu"
	_menu_button = menu
	menu.tooltip_text = _tr("warroom.menu.tip")
	menu.focus_mode = Control.FOCUS_NONE  # Space stays "end turn"
	menu.custom_minimum_size.y = 36
	menu.pressed.connect(toggle_menu)
	bar_row.add_child(menu)
	var end := Button.new()
	end.name = "EndTurn"
	end.custom_minimum_size = Vector2(150, 36)
	end.pressed.connect(func() -> void: end_turn_requested.emit())
	bar_row.add_child(end)
	_end_button = end
	panels["top_bar"] = bar
	_top_bar = bar
	panels["replay_controls"] = null
	if replay != null:
		var watch := HBoxContainer.new()
		var auto := Button.new()
		auto.text = _tr("warroom.replay.play_all")
		auto.toggle_mode = true
		auto.tooltip_text = _tr("warroom.replay.play_all.tip")
		auto.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		auto.toggled.connect(func(on: bool) -> void:
			auto_play = on
			if on and not playing():
				end_turn_requested.emit())
		watch.add_child(auto)
		_view_pick = PerspectivePicker.new()
		_view_pick.offer(PerspectivePicker.offered(client.players()), _player_names())
		_view_pick.show_view(client.view)
		_view_pick.picked.connect(view_as)
		watch.add_child(_view_pick)
		var back := Button.new()
		back.name = "StepBack"
		back.text = _tr("warroom.replay.back")
		back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		back.pressed.connect(step_back)
		watch.add_child(back)
		var slider := HSlider.new()
		slider.name = "TurnSlider"
		slider.min_value = 1
		slider.max_value = replay.turns() + 1
		slider.step = 1
		slider.value = 1
		slider.custom_minimum_size = Vector2(120, 0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.tooltip_text = _tr("warroom.replay.slider.tip")
		slider.value_changed.connect(func(v: float) -> void:
			if int(v) != client.turns_resolved() + 1:
				go_to_turn(int(v)))
		_turn_slider = slider
		watch.add_child(slider)
		panels["replay_controls"] = watch
	add_to_group(UiLive.GROUP)
	_panels = panels
	layout = UiLayout.build(UiLayout.spec("war_room", panels.keys()), panels, self, use_settings)
	var stage: Control = layout.regions.get("stage", self)
	if layout.frames != null:
		layout.frames.changed.connect(_sync_ui_context)  # regrouped: the blocker's regions change
	# A dialogue sits bottom-centre over the map, above the hint line (GDD 08
	# §8.3); windows (help, options) are later siblings and draw over it.
	_dialogue_panel = DialoguePanel.new()
	_dialogue_panel.name = "Dialogue"
	_dialogue_panel.visible = false
	_dialogue_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_dialogue_panel.offset_bottom = -DIALOGUE_LIFT
	_dialogue_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dialogue_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dialogue_panel.picked.connect(_on_dialogue_picked)
	_dialogue_panel.closed.connect(_next_dialogue)
	stage.add_child(_dialogue_panel)
	ui = UiRoot.new()  # its own, last, so it draws and hears keys first
	add_child(ui)
	ui.open(_hex_card, stage)
	ui.open(_squad_card, stage)
	# While a turn plays out, the blocker keeps input from the side panels (no
	# orders mid-turn). Over a battle the stage is left to the view: a left
	# click inspects the squad under it, the wheel zooms and middle-drag pans
	# (sw-bafi.1). Space and Esc still skip.
	_blocker = PlaybackBlocker.new()
	_blocker.layer = UiWindow.Layer.BLOCKER
	_blocker.contexts = PackedStringArray(["playback"])
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.open(_blocker)
	_sync_ui_context()


## The dialogue on screen, "" when none.
func current_dialogue() -> String:
	return _dialogues[0] if _dialogue_panel != null and _dialogue_panel.visible and not _dialogues.is_empty() else ""


## Queues a started dialogue and shows it if none is open.
func queue_dialogue(id: String) -> void:
	if replay != null or client.locked() or id in _dialogues or client.dialogue_state(id) == Dialogue.END:
		return
	_dialogues.append(id)
	if _dialogues.size() == 1:
		_show_dialogue()


func _show_dialogue() -> void:
	if _dialogues.is_empty():
		return
	var err := client.dialogue_begin(_dialogues[0])
	if not err.is_empty():
		_note(err)
		_dialogues.remove_at(0)
		_show_dialogue()
		return
	_dialogue_panel.show_view(client.dialogue_view(_dialogues[0]))
	_hold_end_turn()


func _on_dialogue_picked(choice: int) -> void:
	var id := _dialogues[0]
	var err := client.dialogue_pick(id, choice)
	if not err.is_empty():
		_note(err)
	_dialogue_panel.show_view(client.dialogue_view(id))
	_hold_end_turn()


func _next_dialogue() -> void:
	if not _dialogues.is_empty():
		_dialogues.remove_at(0)
	_show_dialogue()
	_hold_end_turn()


func _hold_end_turn() -> void:
	refresh_turn_button()
	_queue_refresh()


## The main button says what it and its key do now: end the turn, play it after
## the reactions, skip what is playing (then it is not the thing to press, so
## not the bright one), or go on in a replay. It waits while a dialogue is on
## screen, and says why (GDD 08 §8.4).
func refresh_turn_button() -> void:
	if _end_button == null:
		return
	var says := "warroom.turn.end"
	if playing():
		says = "warroom.turn.skip"
	elif replay != null:
		says = "warroom.turn.next"
	elif client.is_reaction():
		says = "warroom.turn.react"
	_end_button.theme_type_variation = &"" if playing() else &"PrimaryButton"
	_end_button.text = _tr(says)
	UiTheme.hold_width(_end_button, ["warroom.turn.end", "warroom.turn.skip", "warroom.turn.next", "warroom.turn.react"].map(_tr))
	var held := input.dialogue_holds_turn()
	_end_button.disabled = held
	_end_button.tooltip_text = _tr("warroom.dialogue.hold") if held else ""
	_menu_button.text = _tr("warroom.menu.button")


## Opens or closes the game menu (save, controls, options, main menu).
func toggle_menu() -> void:
	ui.toggle(&"game_menu", GameMenu.window.bind(self))


## Opens the options over the room; their changes redraw it.
func open_options() -> void:
	if ui.find(&"options") != null:
		return
	var o := OptionsScreen.open_over(self)
	# Palette and theme changes redraw the views and panels (sw-ijp.5).
	o.setting_changed.connect(func(_key: String) -> void:
		_forget_panels()
		_queue_refresh())
	o.closed.connect(func() -> void:
		input.show_keys()  # they may have been rebound
		_forget_panels()
		_queue_refresh())


## Whether the room can go back to a main menu scene.
func has_main_menu() -> bool:
	return not menu_scene.is_empty() and ResourceLoader.exists(menu_scene)


func to_main_menu() -> void:
	if has_main_menu():
		get_tree().change_scene_to_file.call_deferred(menu_scene)


## Opens or closes the controls list.
func toggle_help() -> void:
	ui.toggle(&"help", ControlsHelp.window)


## Tells the windows which view is showing: the overworld, a battle, or a
## turn playing out.
func _sync_ui_context() -> void:
	if ui == null or contexts == null:
		return
	var view := &"overworld" if contexts.focus == ViewContexts.OVERWORLD else &"battle"
	layout.set_view(view)
	# A hover card belongs to its view: it goes when the view changes.
	var stale: PinCard = _squad_card if view == &"overworld" else _hex_card
	if stale != null and stale.is_shown():
		stale.dismiss()
	# The side panel shows the context's content only (GDD 08 §8.3): in a
	# battle, the overworld's commanders and their orders step aside.
	var on_map := view == &"overworld"
	for c: Control in [_commanders, _selection]:
		c.visible = on_map
	ui.context = &"playback" if playing() else view
	# A battle's stage stays open during playback (inspect, zoom, pan;
	# sw-bafi.1). On the overworld the side panels' lists open too, so the
	# commanders, hexes and battles can be inspected: every planning control
	# in them is disabled with the reason (sw-bafi.9). The footer stays covered.
	if _blocker != null:
		var open: Array[Control] = [_main, _top_bar]
		var shut: Array[Control] = []
		# The panels that only inspect stay open; Orders stays covered.
		var inspect := ["events", "battles", "commanders", "selection"] if contexts.focus == ViewContexts.OVERWORLD else ["events", "battles", "squad"]
		if layout.frames != null:
			for f: UiFrame in layout.frames.frames:
				if inspect.has(f.id()):
					open.append(f)
				else:
					shut.append(f)
		_blocker.uncovered = open
		_blocker.covered = shut


## Live UI editing (UiLive, sw-iqz6.5): the files under data/ui at `paths`
## changed and every table was dropped. Draws the panels again from their
## specs and, if the layout changed, builds it again around the same panels,
## so the match, the selection and the open cards stay. Returns what could not
## be used (the last good look stays for it).
func ui_live_reload(paths: PackedStringArray) -> PackedStringArray:
	var wrong := PackedStringArray()
	if layout != null and Array(paths).any(func(p: String) -> bool: return p.get_file() == "war_room.json"):
		var errs := {}
		var data := UiLayout.spec("war_room", _panels.keys(), errs, false)
		if not data.is_empty():
			_rebuild_layout(data)
		for path: String in errs:
			wrong.append("%s: %s" % [path, errs[path]])
	_forget_panels()  # the panels skip a rebuild when their data is the same
	_refresh()
	return wrong


## Builds layout `data` in place of the one on screen around the same panels;
## the cards and windows on the stage move to the new stage.
func _rebuild_layout(data: Dictionary) -> void:
	var extras: Array[Control] = []
	var at := layout.take_apart(_panels, extras)
	layout = UiLayout.build(data, _panels, self, use_settings)
	if at >= 0:
		for i: int in layout._own.size():
			move_child(layout._own[i], at + i)
	var stage: Control = layout.regions.get("stage", self)
	for c: Control in extras:
		if c is UiWindow:
			ui.open(c as UiWindow, stage)
		else:
			stage.add_child(c)
	if layout.frames != null:
		layout.frames.changed.connect(_sync_ui_context)
	input.show_keys()
	_sync_ui_context()


func _clear(parent: Node) -> void:
	for c in parent.get_children():
		parent.remove_child(c)
		c.queue_free()


## A panel whose content is a spec of data/ui/panels: what is pressed on it goes
## to WarRoomActions, and what is folded stays so.
func _data_panel() -> UiPanel:
	var p := UiPanel.new()
	p.glossary = glossary
	p.remember = use_settings
	p.action_invoked.connect(actions.run)
	return p


## Shows what is selected on the overworld. `locked`: why nothing can be
## ordered now ("" when it can); looking still works.
func show_selection(locked: String = "") -> void:
	var m := SelectionModel.new(client, _obs(), locked).of(orders.own_selected(), contexts.selected_plot, orders.own_detachment(), contexts.selected_feature)
	_selection.locked_reason = locked
	_selection.show_model(UiPanel.spec(m["spec"]) if m.has("spec") else {}, m)


## A site the pointer is on on the map (-1: none) lights its row in the panel.
func _light_site(fid: int) -> void:
	if fid < 0:
		_selection.point_at()
	else:
		_selection.point_at("site", [fid, int(client.feature(fid).get("plot", -1))])


## A panel heading; defined terms in it are hoverable.
func _title(text: String) -> GlossaryLabel:
	var l := GlossaryLabel.new()
	l.glossary = glossary
	l.theme_type_variation = &"DimLabel"
	l.set_linked(text)
	return l


# --- projection ----------------------------------------------------------------

## Redraws once per frame, after the input that changed the contexts (a
## button may not be freed while it emits).
func _queue_refresh() -> void:
	if not _dirty:
		_dirty = true
		_refresh.call_deferred()


## Panel name -> hash of what it last showed (see _changed).
var _panel_shown: Dictionary = {}


## True when a panel's data differs from what it last showed (and records it),
## so a panel's nodes are rebuilt only when what they draw changed (sw-w8x).
## Whatever else outdates the nodes must call _forget_panels.
func _changed(panel: StringName, data: Array) -> bool:
	var k := data.hash()
	if _panel_shown.get(panel) == k:
		return false
	_panel_shown[panel] = k
	return true


## The next refresh rebuilds every panel: what their buttons call was
## replaced (_reset_view), or a setting they draw with changed.
func _forget_panels() -> void:
	_panel_shown = {}
	battle.planning.forget_panel()


func _refresh() -> void:
	PerfRecorder.begin(&"ui_refresh")
	_obs_cache = {}
	_caching = true
	_refresh_inner()
	_caching = false
	_obs_cache = {}
	PerfRecorder.end(&"ui_refresh")


## client.observe(), read-only for callers. Kept while nothing changed the
## match (GameClient.observation_stamp), so a refresh after a selection or a
## hover hands the board, fog and minimap the very same plots and they skip
## their repaint (sw-iqz6.13); only the clock's time left is read anew.
func _obs() -> Dictionary:
	var stamp: Array = [client] + client.observation_stamp()
	if _kept_obs.is_empty() or _kept_stamp.size() != stamp.size() or not _same_stamp(stamp):
		_kept_obs = client.observe()
		_kept_stamp = stamp
	else:
		_kept_obs["remaining_ms"] = client.remaining_ms()
	return _kept_obs


func _same_stamp(stamp: Array) -> bool:
	for i in stamp.size():
		if typeof(stamp[i]) != typeof(_kept_stamp[i]) or not is_same(stamp[i], _kept_stamp[i]):
			return false
	return true


## Drops the kept observation: the next _obs() observes anew.
func forget_observation() -> void:
	_kept_obs = {}
	_kept_stamp = []


## client.observe_battle(eid), computed once per refresh.
func _obs_battle(eid: int) -> Dictionary:
	if not _caching:
		return _read_battle(eid)
	if not _obs_cache.has(eid):
		_obs_cache[eid] = _read_battle(eid)
	return _obs_cache[eid]


## The battle as this player sees it: observe_battle with, in Planning, the
## squads of its arriving at the next Reveal merged in (GameClientSeat.observe).
## While a turn plays out, the battle as it stood at the moment shown.
func _read_battle(eid: int) -> Dictionary:
	if playback.plays(eid):
		return client.playback_moment(eid, playback.frame_in(eid))
	return battle.seat.observe(eid)


## A squad's inspection as the player sees it now: during playback at the
## moment shown, with the shots and hits up to it.
func _inspect(eid: int, id: int) -> Dictionary:
	if id < 0:
		return {}
	if playback.plays(eid):
		var f := playback.frame_in(eid)
		return SquadCard.tally(playback.battles[eid], f, client.playback_inspect(eid, f, id))
	return client.inspect_battle(eid, id)


func _refresh_inner() -> void:
	_dirty = false
	if not is_inside_tree():
		return
	if client.turns_resolved() != _turn_seen:
		_new_turn()
	battle.planning.prune()
	battle.sync_radial()
	_sync_ui_context()
	refresh_turn_button()
	if playing():
		hud_view.refresh_playback_side()
		_show_play()
		return
	_show_main()
	side_panels.refresh_pips()
	side_panels.show_battles()
	side_panels.show_commanders()
	battle.refresh_panels()
	show_selection()
	_refresh_log()
	hud_view.refresh_phase_banner()
	battle_panel.refresh_battle_panel()
	hud_view.refresh_hud()


## A camera moved: only the main view redraws. The overworld's zoom only
## aims the map's camera and moves the minimap's frame (sw-iqz6.3).
func _on_camera_changed() -> void:
	if contexts.focus == ViewContexts.OVERWORLD:
		_main.aim_overworld(contexts)
		_minimap.set_view(_main.hex_camera.grid_rect())
	elif playing():
		_show_play()
	else:
		_show_main()


## The overworld as the screen shows it: a moment of the turn playing out, else
## the present.
func shown_obs() -> Dictionary:
	return playback.obs() if playing() else _obs()


## Shows an overworld observation on the map and the minimap (`extra` as in
## ContextView.show_overworld).
func _show_map(obs: Dictionary, extra: Dictionary) -> void:
	PerfRecorder.begin(&"show_map")
	_main.show_overworld(obs, client.rules.feature_ids, contexts, extra)
	PerfRecorder.end(&"show_map")
	PerfRecorder.begin(&"minimap")
	_minimap.show_overworld(obs, _main.hex_board, _main.hex_camera.grid_rect())
	PerfRecorder.end(&"minimap")


## Draws the focused context into the main view (cheap: no panels).
func _show_main() -> void:
	PerfRecorder.set_context("overworld" if contexts.focus == ViewContexts.OVERWORLD else "battle")
	_main.set_camera(contexts.zoom, contexts.battle_centre)
	if contexts.focus == ViewContexts.OVERWORLD:
		var extra := drafts.extra()
		extra["summaries"] = side_panels.battle_summaries()
		_show_map(_obs(), extra)
		return
	_main.title = ""  # the top bar names the battle; the view keeps its space
	battle.show_battle(contexts.focus, _inspected)


## "Value 12 (+5 a turn)", or per player when the observation holds several.
static func purse_text(obs: Dictionary) -> String:
	var values: Dictionary = obs.get("values", {})
	var incomes: Dictionary = obs.get("incomes", {})
	var parts := PackedStringArray()
	for p: int in values:
		var held := _tr("warroom.purse.value").format({"value": int(values[p]), "income": int(incomes.get(p, 0))})
		parts.append(held if values.size() == 1 else _tr("warroom.purse.per_player").format({"player": p, "value": held}))
	return "" if parts.is_empty() else _tr("warroom.purse.prefix").format({"values": "  ·  ".join(parts)})


## Watches through another perspective (a Perspective, or a player's ID): its
## fog, battles and armies. The turn, the moment being played, the camera and
## the selection stay, where the new view still shows them. Refused
## (GameClient.view_as) while a match is being played.
func view_as(v: Variant) -> void:
	var to := Perspective.of(v)
	if to.equals(client.view) or not client.view_as(to):
		return
	player = client.player
	if _view_pick != null:
		_view_pick.show_view(to)
	contexts.watch(to)
	var kept := card_squad()
	_forget_view()
	if playing():
		playback.watch(client)
		_play_card_frame = -1
		if contexts.focus != ViewContexts.OVERWORLD and not playback.plays(contexts.focus):
			contexts.exit()  # a battle this view saw nothing of
	else:
		contexts.sync(_obs())
	if contexts.focus != ViewContexts.OVERWORLD and not _squad_obs(contexts.focus, kept).is_empty():
		_inspected = kept
	if playing():
		# Playback leaves these as they were (_refresh_playback_side); they told
		# the old view's side of it. The turn's events still wait for its end.
		side_panels.show_battles()
		log_panel.draw_log()
		battle_panel.refresh_battle_panel()
	_queue_refresh()


## Replay: the players' names for the picker, from the match's record.
func _player_names() -> Dictionary:
	var out := {}
	var human := int(replay.info.get("human", 0))
	var other := String(replay.info.get("opponent", ""))
	for p in client.players():
		if p == human:
			out[p] = Words.say("view.you")
		elif not other.is_empty() and other != "story":
			out[p] = String(client.templates.values_of(other).get("name", other)) if client.templates.has(other) else other
	return out


## Replay: goes to the start of turn `n` (1 = the beginning), going back by
## running the recording again from the start.
func go_to_turn(n: int) -> void:
	if replay == null:
		return
	if playing():
		skip_playback()
	var replaced := replay.seek(n - 1)
	if replaced:
		driver.follow(replay)
		var shown := client.view
		client = driver.client(player)
		client.view_as(shown)
		_results_shown = false
	_turn_seen = client.turns_resolved()
	auto_play = false
	_hud_note = ""
	_reset_view()


func step_back() -> void:
	go_to_turn(client.turns_resolved())


func _reset_view() -> void:
	if contexts.changed.is_connected(_queue_refresh):
		contexts.changed.disconnect(_queue_refresh)
		contexts.camera_changed.disconnect(_on_camera_changed)
	contexts = ViewContexts.new(client.view)
	contexts.changed.connect(_queue_refresh)
	contexts.camera_changed.connect(_on_camera_changed)
	_forget_view()
	contexts.sync(_obs())
	_queue_refresh()


## Drops what the screen made for the view or session shown before.
func _forget_view() -> void:
	battle.seat = GameClientSeat.new(client)  # the viewer or the client may have changed
	battle.planning.reset()
	_forget_panels()  # their buttons call the old contexts and planners
	_inspected = -1
	_log_turn = -1
	feed.clear()


## Replay: watch through the next perspective in the picker.
func view_next_player() -> void:
	if _view_pick != null:
		view_as(_view_pick.after(client.view))


## What the mouse and keys do in the present context, in one line.
func hints() -> String:
	if not playing() and input.dialogue_holds_turn():
		if _dialogue_panel.has_choices():
			return _tr("warroom.hints.dialogue.choices")
		return _tr("warroom.hints.dialogue.continue")
	if playing():
		if contexts.focus == ViewContexts.OVERWORLD:
			return _tr("warroom.hints.playback.overworld").format({"turn": playback.turn, "locked": PLANNING_ONLY_NOTE})
		return _tr("warroom.hints.playback.battle").format({"turn": playback.turn})
	if replay != null:
		var where := _tr("warroom.hints.replay.ended") if replay.at_end() else _tr("warroom.hints.replay.where").format({"done": client.turns_resolved() + 1, "total": replay.turns()})
		var odd := "" if replay.diverged_turn < 0 else _tr("warroom.hints.replay.diverged").format({"turn": replay.diverged_turn})
		return _tr("warroom.hints.replay.line").format({"view": PerspectivePicker.phrase(client.view), "where": where, "odd": odd})
	if not orders.target.is_empty():
		return _tr("warroom.hints.target.send").format({"what": orders.target["what"]})
	if client.is_reaction():
		return _tr("warroom.hints.reaction.overworld" if contexts.focus == ViewContexts.OVERWORLD else "warroom.hints.reaction")
	if contexts.focus == ViewContexts.OVERWORLD:
		if orders.own_detachment() >= 0:
			return _tr("warroom.hints.overworld.convoy")
		if orders.own_selected() >= 0:
			return _tr("warroom.hints.overworld.commander")
		return _tr("warroom.hints.overworld.idle")
	var pl := _focused_planner()
	if deploying_now(pl) and not pl.deploying and not battle.planning.attack_armed:
		if pl.selection.is_empty():
			return _tr("warroom.hints.arrival")
		if not pl.selection.filter(pl.can_place).is_empty():
			return _tr("warroom.hints.arrival.group")
	elif deploying_now(pl) and not battle.planning.attack_armed:
		if pl.selection.is_empty():
			return _tr("warroom.hints.deploy.none")
		return _tr("warroom.hints.deploy.group")
	if battle.planning.attack_armed:
		return _tr("warroom.hints.attack_move")
	if pl != null and not pl.selection.is_empty():
		return _tr("warroom.hints.selection")
	return _tr("warroom.hints.idle")


func _on_hex_hovered(p: int) -> void:
	_hover_plot = p
	cards.refresh_hover_card()
	if not playing() and contexts.focus == ViewContexts.OVERWORLD and (orders.own_selected() >= 0 or orders.own_detachment() >= 0):
		_show_main()


## The squad under the cursor changed: its card shows (planning, and during
## playback too, where the card is for the shown moment). The view emits only
## on a change; a repeat of the same id is ignored (sw-bafi.1).
func _on_squad_hovered(id: int) -> void:
	if id == _hovered:
		return
	_hovered = id
	battle_panel.refresh_battle_panel()
	cards.refresh_squad_card()


## A short, stable name for a battle while it lasts (its engagement slot).
func battle_name(eid: int) -> String:
	return client.names.battle(eid)


# --- battle screen ---------------------------------------------------------------
# Planning and reactions live in BattleScreen's controllers (sw-4upn.9); the
# war room hosts the screen, answers its queries and hears its signals.

func _build_battle_screen() -> void:
	battle = BattleScreen.new()
	battle.name = "BattleScreen"
	battle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle.seat = GameClientSeat.new(client)
	battle.glossary = glossary
	battle.focus_of = func() -> int:
		return -1 if contexts == null or contexts.focus == ViewContexts.OVERWORLD else contexts.focus
	battle.playing = playing
	battle.replaying = func() -> bool: return replay != null
	battle.observer = _obs_battle
	add_child(battle)
	battle.attach(_main)
	battle.refresh_requested.connect(_queue_refresh)
	battle.redraw_requested.connect(_show_main)
	battle.noted.connect(_note)
	battle.hud_noted.connect(func(text: String) -> void: _hud_note = text)
	battle.squad_clicked.connect(_on_battle_squad_clicked)
	battle.compare_requested.connect(_compare_with)
	battle.card_refresh_requested.connect(battle_panel.refresh_battle_panel)
	battle.focus_requested.connect(func(eid: int) -> void: contexts.focus_battle(eid))
	battle.deselect_requested.connect(func() -> void: contexts.deselect_all())


## A left click on the battlefield: any squad in sight gets its card (empty
## ground closes it).
func _on_battle_squad_clicked(hit: int) -> void:
	_inspected = hit
	if hit >= 0:
		layout.reveal("battle")  # the card column opens unless the player folded it
	_queue_refresh()


## The planner for one of the player's battles (made on first use).
func planner(eid: int) -> BattlePlanner:
	return battle.planning.planner(eid)


func _focused_planner() -> BattlePlanner:
	return battle.planning.focused()


## Whether the player can place squads in the focused battle now.
func deploying_now(pl: BattlePlanner) -> bool:
	return battle.planning.deploying_now(pl)


## "Reset to automatic": the focused battle's placements dropped.
func reset_deployment() -> void:
	battle.planning.reset_deployment()


## Waits for every running forecast (the turn must not resolve while one runs).
func wait_forecasts() -> void:
	if battle != null:
		battle.planning.wait_forecasts()


## A new turn: the shared observations, forecasts and reactions start over.
func _new_turn() -> void:
	_obs_cache = {}
	forget_observation()
	_turn_seen = client.turns_resolved()
	battle.new_turn()


## How many more squads the player can send into battle `eid` this turn.
func reserves_ready(eid: int) -> int:
	return battle.planning.reserves_ready(eid)


func reserves_model(eid: int) -> Dictionary:
	return battle.planning.reserves_model(eid)


## Sends a squad from the commander's army into its battle.
func send_reserve(cid: int, squad: int) -> String:
	return battle.planning.send_reserve(cid, squad)


## A UI action for the match log.
func _note(text: String) -> void:
	driver.note(text)


func _squad_obs(eid: int, squad: int) -> Dictionary:
	return battle.squad_obs(eid, squad)


## An order action during playback is refused, with the reason shown.
func _refuse_orders() -> void:
	battle.planning.refuse_orders()


## A planning or activity action (route, rally, supply line, battleforce,
## activity, pick-up, reaction, reinforcement) while a turn plays out: it is
## refused, with the reason in the status line (sw-bafi.9 U1 C8). True if
## refused; nothing in the session or the drafts changes.
func _refused_in_playback() -> bool:
	return battle.refused_in_playback()


## Standard button semantics win while a control has focus (sw-hk0): Tab and
## Shift+Tab walk the controls, Space and Enter press the focused button, and
## the Tab / Space hotkeys stand down (_hotkey_free). Any other war-room key
## first drops a button's focus, so the hotkey acts as it always did.
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_TAB, KEY_SPACE]:
		return
	var owner := get_viewport().gui_get_focus_owner()
	if not owner is BaseButton:
		return
	# A window that keeps the keys (options, dialogs) keeps its focus too.
	var n: Node = owner
	while n != null and n != self:
		if n is UiWindow and (n as UiWindow).captures_keys:
			return
		n = n.get_parent()
	owner.release_focus()


## How far above the stage's bottom edge a dialogue sits (clear of the hint line).
const DIALOGUE_LIFT: float = 72.0

## The phase banner while the focused battle deploys (sw-bafi.12); a key in
## locales/en.csv (sw-0dz2).
const DEPLOY_BANNER_KEY: String = "warroom.banner.deploy"
## The banner while only arriving squads can be placed (sw-bafi.19).
const ARRIVAL_BANNER_KEY: String = "warroom.banner.arrival"
## Display IDs of arriving squads in the battle view: this plus the overworld
## squad ID, above any battle squad ID (GameClientSeat.merge_arrival).
const ARRIVAL_BASE: int = GameClientSeat.ARRIVAL_BASE

## The status line's reason when an order is asked for during playback (sw-bafi.2).
const ORDERS_LOCKED_NOTE: String = BattleScreen.ORDERS_LOCKED_NOTE

## The comparison menu's reasons (sw-bafi.8): no squad to compare from, no other
## squad in sight, a pair on one side (no order to give), and the zoom the
## camera centres a pair at.
const COMPARE_NEED_KEY: String = "warroom.compare.need"
const COMPARE_NONE_KEY: String = "warroom.compare.none"
const COMPARE_SIDE_KEY: String = "warroom.compare.side"
const COMPARE_ZOOM: float = 2.0

## The reason on every overworld planning or activity control while a turn
## plays out (disabled buttons' tooltips, refused actions; sw-bafi.9).
const PLANNING_ONLY_NOTE: String = BattleScreen.PLANNING_ONLY_NOTE

var _hud_note: String = ""


## Whether the player can give overworld orders now: not in a replay, while a
## turn plays out, or once the match is over.
func can_order() -> bool:
	return replay == null and not playing() and client.is_planning() and client.outcome().is_empty()


## The results screen, once, when the match ends.
func _open_results(result: String, reason: String) -> void:
	driver.stats["turns"] = client.turns_resolved()
	var replay := not String(driver.meta.get("map", "")).is_empty() and not String(driver.meta.get("profile", "")).is_empty()
	results = ResultsScreen.open_over(self, result, reason, driver.stats, player, {
		"replay": replay, "menu": not menu_scene.is_empty() and ResourceLoader.exists(menu_scene),
		"note": ""})  # the match log's path goes to the console (GDD 08 §8.1)
	results.main_menu.connect(func() -> void: get_tree().change_scene_to_file.call_deferred(menu_scene))
	results.play_again.connect(play_again)
	results.closed.connect(_queue_refresh)  # the banner comes back once it closes
	_banner.hide()


## A new game on the same map, seed and opponent, in place of this one.
func play_again() -> void:
	var w := MainMenu.skirmish_room(String(driver.meta["profile"]), String(driver.meta["map"]), int(driver.meta["seed"]),
		String(driver.meta.get("difficulty", "")))
	w.use_settings = use_settings
	w.autosave = autosave
	w.menu_scene = menu_scene
	var tree := get_tree()
	tree.root.add_child.call_deferred(w)
	tree.set_deferred(&"current_scene", w)
	queue_free()


## Saves the game to a slot (MatchDriver.save_game; a blank name makes one
## from the map and the turn). Returns the path or "".
func save_game(slot: String = "") -> String:
	if replay != null:
		_hud_note = _tr("warroom.save.replay")
		_queue_refresh()
		return ""
	var path := driver.save_game(slot.strip_edges())
	_hud_note = _tr("warroom.save.failed").format({"error": MatchDriver.last_error}) if path.is_empty() else _tr("warroom.save.done").format({"name": path.get_file().get_basename()})
	_note(_hud_note)
	_queue_refresh()
	return path


## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return KeyBindings.fill(String(TranslationServer.translate(key)))


## A message's translation, its text as the fallback.
static func _say(key: String, fallback: String) -> String:
	var s := String(TranslationServer.translate(key)) if not key.is_empty() else key
	return fallback if s.is_empty() or s == key else s


## Readies every player until planning comes round again, stopping at a
## reaction window that offers this player something. The drafts were
## consumed: the next planning starts clean.
func _end_turn() -> void:
	if playing():
		skip_playback()
		return
	wait_forecasts()
	# End turn is an ordinary press like every other control: the same cue, not a stamp.
	# The key path (no button) plays it here; a click already played it in its own frame.
	SoundDeck.play("press")
	_hud_note = ""
	orders.target = {}
	_note("end turn (%s)" % client.phase_name())
	var starts := _turn_starts()
	var resolved := client.turns_resolved()
	# A recording keeps its turns for the relations at a frame (sw-bafi.5).
	client.set_keep_playback(turn_time() > 0.0 or replay != null)
	var played := false
	if replay != null:
		played = replay.step()
		if played:
			driver.tally_last()
		else:
			auto_play = false
			_hud_note = _tr("warroom.hints.replay.ended")
	else:
		PerfRecorder.begin(&"end_turn_driver")
		played = driver.end_turn()
		PerfRecorder.end(&"end_turn_driver")
		PerfRecorder.mark("turn %d resolved=%s" % [client.turns_resolved(), played])
	if client.turns_resolved() != _turn_seen:
		_new_turn()
	battle.planning.flush_pending()
	if played and turn_time() > 0.0:
		_start_play(starts, resolved + 1)
		return
	contexts.sync(_obs())
	if played:
		_main.sounds.at_once(starts.get(client.view.key(), {}), _obs())
	_sound_phase()
	_queue_refresh()


## Lets it be heard that the player may act again, and on what.
func _sound_phase() -> void:
	if replay == null and (_obs().get("outcome", {}) as Dictionary).is_empty():
		SoundDeck.play("react" if client.is_reaction() else "turn")


## Seconds a resolved turn plays out over (0 = at once).
func turn_time() -> float:
	return float(GameSettings.value("turn_seconds")) if use_settings else turn_seconds


## Whether the last turn is playing out on screen.
func playing() -> bool:
	return playback.is_active()


## The overworld as it stands, for every view the turn about to play can be
## watched through (Perspective.key -> observation): the player's own, and in
## a replay all the picker offers.
func _turn_starts() -> Dictionary:
	var out := {client.view.key(): client.observe()}
	if _view_pick != null and turn_time() > 0.0:
		for v in _view_pick.views:
			if not out.has(v.key()):
				out[v.key()] = client.observe_as(v)
	return out


## Starts playing back the turn that just resolved (`starts`: _turn_starts
## from before it), unless nothing was seen to happen in it. The contexts are
## not synced until it ends, so a battle that ended can still be watched.
func _start_play(starts: Dictionary, turn: int) -> void:
	if not playback.start(turn, starts, client):
		_main.sounds.at_once(starts.get(client.view.key(), {}), _obs())
		skip_playback()
		return
	_main.sounds.map.learn(starts.get(client.view.key(), {}))
	_play_card_frame = -1
	camera.start_turn()
	battle.radial.hide()
	refresh_turn_button()
	cards.refresh_hover_card()
	battle_panel.refresh_battle_panel()  # the card shows the turn being played, not the last planning
	hud_view.refresh_playback_side()  # the side lists lock at once (sw-bafi.9)
	set_process(true)
	_show_play()


func _process(delta: float) -> void:
	if not playing():
		set_process(false)
	elif playback.advance(delta, turn_time()):
		_show_play()
	else:
		skip_playback()


## Draws the moment of the playback in the main view and the PiPs.
func _show_play() -> void:
	PerfRecorder.set_context("playback_overworld" if contexts.focus == ViewContexts.OVERWORLD else "playback_battle")
	var t := playback.t
	var battles := playback.battles
	var eid := contexts.focus
	if eid == ViewContexts.OVERWORLD:
		_show_map(playback.obs(), {"walkers": playback.walkers()})
		camera.follow_walkers()
		_main.sounds.overworld(playback.news(), playback.obs())
		_main.sounds.walking(playback.walkers(), player)
	elif battles.has(eid):
		_main.title = ""
		_main.set_camera(contexts.zoom, contexts.battle_centre)
		var selected: Array = (battle.planning.planners[eid] as BattlePlanner).selection if battle.planning.planners.has(eid) else []
		_main.show_playback(battles[eid], t, _obs_battle(eid), _inspected, selected)
		# The squad card follows the shown moment: rebuild it when the frame
		# changes, not on every draw (sw-ll4.27.3).
		var fi := playback.frame_in(eid)
		if fi != _play_card_frame:
			_play_card_frame = fi
			_refresh_relation_tip()  # the relation at the frame shown (sw-bafi.7)
			if card_squad() >= 0:
				battle_panel.refresh_battle_panel()
	_panel_shown.erase(&"pips")  # they show the playback now, not what the key describes
	for pip in _pip_layer.get_children():
		if pip is PipPanel and battles.has((pip as PipPanel).engagement):
			var e := (pip as PipPanel).engagement
			(pip as PipPanel).view.show_playback(battles[e], t, _obs_battle(e))
	_phase_banner.show()
	_phase_text.text = _tr("warroom.playback.progress").format({"turn": playback.turn, "pct": int(t * 100.0),
		"extra": "" if replay == null else ", " + PerspectivePicker.phrase(client.view)})
	hud_view.refresh_hud()


## Ends the playback: the view shows the present again.
func skip_playback() -> void:
	if not playing():
		return
	playback.stop()
	_play_card_frame = -1
	if _hud_note in [ORDERS_LOCKED_NOTE, PLANNING_ONLY_NOTE]:
		_hud_note = ""  # the refusal was for playback; Planning takes orders again
	cards.refresh_hover_card()
	set_process(false)
	contexts.sync(_obs())
	_sound_phase()
	_queue_refresh()
	if auto_play and replay != null and not replay.at_end():
		end_turn_requested.emit.call_deferred()


# --- orders (WarRoomOrders) delegators: other scripts and tests call these -----------

var _target: Dictionary:
	get:
		return orders.target
	set(v):
		orders.target = v


func _on_hex_clicked(p: int, button: int, shift: bool = false, feature: int = -1) -> void:
	orders.on_hex_clicked(p, button, shift, feature)


func select_feature(fid: int, p: int) -> void:
	orders.select_feature(fid, p)


func _rally_feature() -> int:
	return orders.rally_feature()


func steer_to(p: int, append: bool = false) -> String:
	return orders.steer_to(p, append)


func halt_detachment() -> String:
	return orders.halt_detachment()


func route_to(p: int, append: bool = false) -> String:
	return orders.route_to(p, append)


func clear_route() -> String:
	return orders.clear_route()


func rally(detachment: int, to_plot: int, to_commander: int, what: String) -> String:
	return orders.rally(detachment, to_plot, to_commander, what)


func supply_line(feature: int, to_plot: int, to_commander: int, what: String) -> String:
	return orders.supply_line(feature, to_plot, to_commander, what)


func arm_target(kind: String, id: int, what: String) -> void:
	orders.arm_target(kind, id, what)


func send_to(p: int) -> String:
	return orders.send_to(p)


func set_battleforce(preset: String, lead: bool) -> String:
	return orders.set_battleforce(preset, lead)


func set_activity(activity: String, option: String = "") -> String:
	return orders.set_activity(activity, option)


func owner_action(fid: int, action: String, option: String) -> String:
	return orders.owner_action(fid, action, option)


func cancel_owner_buy(fid: int, index: int) -> String:
	return orders.cancel_owner_buy(fid, index)


func pick_up(detachment_id: int) -> String:
	return orders.pick_up(detachment_id)


# --- input (WarRoomInput) delegators: other scripts and tests call these -----------

func _on_command(name: StringName, arg: int) -> void:
	input.on_command(name, arg)


var keys: GuideKeys:
	get:
		return input.keys
	set(v):
		input.keys = v


func _keys_free() -> bool:
	return input.keys_free()


func arranging_panels() -> bool:
	return input.arranging_panels()


func toggle_arranging() -> void:
	input.toggle_arranging()


func _on_nudge(dir: Vector2) -> void:
	input.on_nudge(dir)


func _cycle_squad(dir: int) -> void:
	input.cycle_squad(dir)


func _on_cancel_key() -> void:
	input.on_cancel_key()


func _on_end_turn_key() -> void:
	input.on_end_turn_key()


# --- battle_panel (WarRoomBattlePanel) delegators: other scripts and tests call these -----------

func _refresh_relation_tip() -> void:
	battle_panel.refresh_relation_tip()


func card_squad() -> int:
	return battle_panel.card_squad()


func _compare_keys() -> void:
	battle_panel.compare_keys()


func _compare_with(hit: int) -> void:
	battle_panel.compare_with(hit)


func _shown(eid: int, id: int) -> Array:
	return battle_panel.shown(eid, id)


func _view_pos(eid: int, id: int) -> Vector2:
	return battle_panel.view_pos(eid, id)


func _battle_rules(eid: int) -> BattleRules:
	return battle_panel.battle_rules(eid)


# --- cards (WarRoomCards) delegators: other scripts and tests call these -----------

func _hex_content(info: Dictionary) -> Control:
	return cards.hex_content(info)


# --- log_panel (WarRoomLogPresenter) delegators: other scripts and tests call these -----------

func _refresh_log() -> void:
	log_panel.refresh_log()
