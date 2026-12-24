class_name ArenaBattle
extends Control
## Creature Arena's battle (sw-4upn.11, out of creature_arena.gd): the battle
## view plays each turn. The player gives each creature on the field an order
## (fight freely, attack one foe, advance, fall back, take the high ground,
## guard an ally, hold), may order its active ability used (on a foe, an ally
## or itself; energy and cooldown permitting), can give everyone one order at
## once, and makes at most one switch from the bench, then Fight turn. The AI
## handler answers (ArenaMatch). Both lineups show HP and who is on the field.
## Then the end panel: who won and why.
##
## The setup screen (CreatureArena) makes the match and hands it over (open);
## this keeps what is shown and the player's choices for the next turn, and
## asks the setup screen for what lies outside a battle through its signals.
## Presentation only: ArenaMatch owns the match.

## Back to the recruit window (Leave, New lineup, Escape on the end panel).
signal recruit_requested
## The same lineups again with a new seed (the end panel's Rematch).
signal rematch_requested
## Back to the main menu (the end panel's menu button).
signal menu_requested

## A turn finished playing in the view.
signal turn_shown(turn: int)

## Playback speed, battle ticks per second shown.
const PLAY_TPS: float = 20.0

## Planning lives in the seat's order vocabulary (ArenaPlan, sw-4upn.21):
## squad key -> order, the switch {"slot", "in"} or {}, and who fills each
## field slot a faint emptied (slot -> bench key). These read and write it.
var plan: Dictionary:
	get:
		return _orders().plan
	set(v):
		_orders().plan = v
var plan_switch: Dictionary:
	get:
		return _orders().plan_switch
	set(v):
		_orders().plan_switch = v
var plan_fills: Dictionary:
	get:
		return _orders().plan_fills
	set(v):
		_orders().plan_fills = v
## Stands in for the vocabulary while no match is open.
var _no_orders := ArenaPlan.new()
## Playback of the latest turn: frame position (float) and the last frame.
var playing: bool = false
var play_pos: float = 0.0

var _battle: Control
var _end: Control
var _view: ContextView
var _rec: Dictionary = {}
## Whose view the battlefield shows (sw-45su.8): the player's own, or, once the
## match is over, any the picker offers.
var view: Perspective = Perspective.of_player(ArenaMatch.HUMAN)
var _view_pick: PerspectivePicker
## The playback frame the card was last built for (-1 none).
var _card_frame: int = -1
var _turn_label: Label
var _banner: Label
var _mine_box: VBoxContainer
var _theirs_box: VBoxContainer
var _plan_box: VBoxContainer
var _notes: Label
var _fight: Button
var _end_title: Label
var _end_line: Label
var intents: Dictionary = {}
var _intent_labels: Dictionary = {}
var _bars: Dictionary = {}
var _layer: JudgementLayer
var _judge_toggle: CheckButton
## Draw how the stats fuzz each intent (optimal vs judged bands) on the field.
var show_judgement: bool = false
## Placing a creature in your deploy arc (sw-l1su.68): "" (not placing),
## "lead:<key>" (a first creature, before turn 1), "switch" (where the
## switch-in lands) or "fill:<slot>" (who fills a slot a faint emptied).
## Chosen points: the lead's in ArenaMatch.deploy, the switch's as
## plan_switch["at"], a fill's as plan_fills["at_<slot>"].
var placing: String = ""
## Battlefield commands (sw-l1su.87): the own creature selected on the
## field ("" none), and an order or ability chosen from the radial that
## still waits for its target ({} none; see aim_at).
var picked: String = ""
var aiming: Dictionary = {}
## A right press held this long opens the radial (picked on release).
const HOLD_S: float = 0.25
## A creature is under the pointer within this many pixels of its centre.
const PICK_PX: float = 22.0
var _radial: ReactionRadial
var _radial_for: Dictionary = {}
var _hold_timer: Timer
var _right_down: bool = false
var _right_at: Vector2 = Vector2.ZERO
var _left_at: Vector2 = Vector2.ZERO
## Where the pointer last was over the battlefield (view coordinates), for
## quick cast; null when it is not over the battlefield. The rings, acts and
## command keys are the seat's vocabulary's (ArenaPlan, sw-3gop).
var hover: Variant = null
## The own creature a right press started on ("" none: the press was elsewhere).
var _right_from: String = ""
## The vocabulary whose command keys this screen listens to (port()).
var _keyed: ArenaPlan
## The arrangement of the battle screen's frames (sw-l1su.89).
var _layout: UiLayout
## The selected creature's card: the war room's BattlePanel (sw-l1su.89).
var _squad_panel: BattlePanel
## Own creatures selected on the battlefield (sw-l1su.90), keys; `picked`
## is the one the radial and the card are about (the last clicked).
var selection: PackedStringArray = PackedStringArray()
## The screen's keys (DefaultKeys.arena, GUIDE; sw-l1su.91).
var keys: GuideKeys
## Arrow keys pan this many pixels a pulse.
const PAN_STEP: float = 48.0



var templates: TemplateTable
var arena: ArenaMatch
## The match as a BattleSeat (sw-4upn.11): the port the shared battle screen
## reads and deploys through (port() keeps it on the current match).
var seat: ArenaSeat
## The end panel offers the main menu (the setup screen has one to go to).
var offer_menu: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if templates == null:
		templates = BattleCatalog.arena().loader.templates
	_battle = _build_battle()
	_end = _build_end()
	_end.visible = false
	add_child(_battle)
	add_child(_end)
	# Over the whole screen, so its labels may spill past the battlefield
	# (sw-l1su.87); it takes pointer positions in the view's coordinates.
	_radial = ReactionRadial.new()
	_radial.name = "Radial"
	add_child(_radial)
	_radial.picked.connect(_on_radial_chosen)
	keys = DefaultKeys.arena()
	keys.on(&"end_turn", _on_end_turn_key)
	keys.on(&"deselect_all", func() -> void: _battle_key(func() -> void: select_keys([])))
	keys.on(&"select_all", func() -> void: _battle_key(select_all))
	keys.on(&"next_squad", func() -> void: _battle_key(cycle_selection.bind(1)))
	keys.on(&"previous_squad", func() -> void: _battle_key(cycle_selection.bind(-1)))
	keys.on(&"pan_left", func() -> void: _battle_key(func() -> void: _view.pan_camera(Vector2(-PAN_STEP, 0))))
	keys.on(&"pan_right", func() -> void: _battle_key(func() -> void: _view.pan_camera(Vector2(PAN_STEP, 0))))
	keys.on(&"pan_up", func() -> void: _battle_key(func() -> void: _view.pan_camera(Vector2(0, -PAN_STEP))))
	keys.on(&"pan_down", func() -> void: _battle_key(func() -> void: _view.pan_camera(Vector2(0, PAN_STEP))))
	keys.on(&"zoom_in", func() -> void: _battle_key(func() -> void: _view.zoom_camera(1.25, _view.size * 0.5)))
	keys.on(&"zoom_out", func() -> void: _battle_key(func() -> void: _view.zoom_camera(0.8, _view.size * 0.5)))
	keys.on(&"arrange_panels", func() -> void: _battle_key(func() -> void:
		if _layout != null and _layout.frames != null:
			_layout.frames.toggle_arranging()))
	keys.enable(self)
	_fight.tooltip_text = "Play the turn with these orders (%s)" % keys.text_of(&"end_turn")


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo() or not event.is_action("ui_cancel"):
		return
	if not _end.visible and can_command() and cancel_command():
		get_viewport().set_input_as_handled()
	elif _end.visible:
		recruit_requested.emit()
		get_viewport().set_input_as_handled()


## Shows match `m` (a new one or a loaded one) with `note` in the notes; with
## `replay`, plays every turn so far from the start first.
func open(m: ArenaMatch, note: String, replay: bool = false) -> void:
	arena = m
	visible = true
	_enter_battle()
	if replay and arena.turn > 0:
		_rec = arena.watch(view)
		play_pos = 0.0
		playing = true
		_layer.show_items([])
	_notes.text = note
	_refresh_battle()
	if not playing and arena.is_over():
		show_end()


## The order vocabulary of the current match's seat.
func _orders() -> ArenaPlan:
	return _no_orders if arena == null else port().orders


## The seat over the current match (made again when the match changed).
func port() -> ArenaSeat:
	if seat == null or seat.arena != arena:
		seat = ArenaSeat.new(arena)
		seat.orders.name_of = func(k: String) -> String: return _name(String(arena.creature(k)["creature"]))
	_listen_keys(seat.orders)
	return seat


## Takes the command keys (rings, Q W E, D, orders; sw-l1su.97 to .102) from
## vocabulary `v` while in the tree: the last match's go quiet.
func _listen_keys(v: ArenaPlan) -> void:
	if v == _keyed:
		return
	if _keyed != null:
		_keyed.key_pressed.disconnect(key_command)
		if is_inside_tree():
			_keyed.command_keys().disable(self)
	_keyed = v
	if v != null:
		v.key_pressed.connect(key_command)
		if is_inside_tree():
			v.command_keys().enable(self)


## Leaves the battle (the recruit window opens): playback stops, the screen hides.
func close() -> void:
	playing = false
	_end.visible = false
	visible = false


## A line in the battle's notes (the setup screen's messages while it shows).
func note(text: String) -> void:
	_notes.text = text


func _exit_tree() -> void:
	if keys != null:
		keys.disable(self)
	if _keyed != null:
		_keyed.command_keys().disable(self)


func _enter_tree() -> void:
	if _keyed != null:
		_keyed.command_keys().enable(self)


## Runs a battle key's `fn` while the battle screen shows and the keyboard
## is not on a button (Space there presses the button; sw-l1su.91).
func _battle_key(fn: Callable) -> void:
	if _battle == null or not visible or (_end != null and _end.visible):
		return
	if get_viewport() != null and get_viewport().gui_get_focus_owner() is BaseButton:
		return
	fn.call()


## Space: fight the turn, or skip the rest of the one playing.
func _on_end_turn_key() -> void:
	_battle_key(func() -> void:
		if playing:
			finish_playback()
		elif can_command():
			fight_turn())


## Every own creature on the field.
func select_all() -> void:
	var keys_on := []
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			keys_on.append(String(c["key"]))
	select_keys(keys_on)


## Selects the next (or previous) own creature on the field.
func cycle_selection(step: int) -> void:
	var on := []
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			on.append(String(c["key"]))
	if on.is_empty():
		return
	var i := on.find(picked)
	pick(on[posmod(i + step, on.size())] if i >= 0 else on[0])


func _name(id: String) -> String:
	return String(templates.values_of(id).get("name", id)) if templates.has(id) else id


## Saves the match to `path` (default: a new file in SAVE_DIR named by its
## format, turn and time). Returns the path, or "" (the notes say why).
func save_match(path: String = "") -> String:
	if arena == null:
		return ""
	if path.is_empty():
		var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
		path = "%s/%s_turn%d_%s.arena" % [CreatureArena.SAVE_DIR, arena.format_id.trim_prefix("format_"), arena.turn, stamp]
	if not ArenaSave.write(arena, path):
		_notes.text = "Could not save: %s" % ArenaSave.last_error
		return ""
	_notes.text = "Saved as %s. Open it from Saved matches in the recruit window." % path.get_file()
	return path


func _small_button(text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(on_press)
	return b


## Shows the battle screen for `arena` (a new match or a loaded one): plans
## and selection cleared, the view's colours and names from the content.
func _enter_battle() -> void:
	_end.visible = false
	_orders().reset()
	placing = ""
	_rec = {}
	view = Perspective.of_player(ArenaMatch.HUMAN)
	selection = PackedStringArray()
	picked = ""
	inspected = ""
	aiming = {}
	_view.terrain_colors = ContextView.feature_colors(templates)
	_view.terrain_labels = TerrainText.names_of(templates)
	_view.weather_colors = ContextView.weather_colors_of(templates)
	# Fields that touch everyone take their creature's element colour (sw-l1su.94).
	var colors := {}
	for k: String in arena.run.sids:
		colors[int(arena.run.sids[k])] = CreaturePortrait.element_color(
			String(templates.values_of(String(arena.creature(k)["creature"])).get("element", "")))
	_view.squad_colors = colors
	_show_view()


func _build_battle() -> Control:
	# The war room's arrangement (sw-l1su.89): the battlefield fills the
	# screen and every panel is a frame the player may move, resize, fold
	# and group (F10 or the Arrange button), from data/ui/layouts/creature_arena.json.
	var root := Control.new()
	root.name = "Battle"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := HBoxContainer.new()
	top.name = "TopBar"
	var leave := _small_button("Leave", "Forfeit and go back to the recruit window", forfeit)
	leave.name = "Leave"
	top.add_child(leave)
	var save := _small_button("Save", "Save this match to resume or watch later (the recruit window's Saved matches)", func() -> void: save_match())
	save.name = "SaveMatch"
	top.add_child(save)
	_turn_label = UiTheme.label("", "SubheadLabel")
	_turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_turn_label)
	# The forced-switch banner (sw-l1su.38): a faint emptied a slot.
	_banner = UiTheme.label("", "SmallAccentLabel")
	_banner.name = "ForcedBanner"
	_banner.visible = false
	top.add_child(_banner)
	# Whose view (sw-45su.8): offered once the match is over, also in a replay
	# of it. While it runs the player has only their own.
	_view_pick = PerspectivePicker.new()
	_view_pick.tooltip_text = "Whose view of the battle is shown"
	_view_pick.offer(PerspectivePicker.offered([ArenaMatch.HUMAN, ArenaMatch.AI]), {ArenaMatch.HUMAN: "you", ArenaMatch.AI: "opponent"})
	_view_pick.picked.connect(view_as)
	_view_pick.visible = false
	top.add_child(_view_pick)
	var arrange := _small_button("Arrange panels", "Move, resize, fold and group the panels (F10); again to finish", func() -> void:
		if _layout != null and _layout.frames != null:
			_layout.frames.toggle_arranging())
	arrange.name = "Arrange"
	top.add_child(arrange)
	_judge_toggle = CheckButton.new()
	_judge_toggle.name = "ShowJudgement"
	_judge_toggle.text = "Show judgement"
	_judge_toggle.tooltip_text = ("Show how each creature's stats fuzz its intent: the green ring is the band its archetype should "
		+ "fight from around its target, the amber rings where it will really stand from its misread distance, and the cross "
		+ "where it believes the target is. The opponent's intents show too.")
	_judge_toggle.toggled.connect(set_show_judgement)
	top.add_child(_judge_toggle)
	_fight = Button.new()
	_fight.name = "Fight"
	_fight.theme_type_variation = &"PrimaryButton"
	_fight.text = "Fight turn"
	_fight.tooltip_text = "Play the turn with these orders (Space)"
	_fight.pressed.connect(fight_turn)
	top.add_child(_fight)
	_view = ContextView.new()
	_view.name = "View"
	_view.art = BehaviourWorkshop.art_for(BattleCatalog.PACKAGE)
	_view.title = ""
	_layer = JudgementLayer.new()
	_layer.name = "Judgement"
	_layer.view = _view
	_view.add_child(_layer)
	_view.draw.connect(_layer.queue_redraw)
	_view.gui_input.connect(_on_view_input)
	_view.battle_pressed.connect(_on_battle_pressed)
	_view.battle_box.connect(_on_battle_box)
	_hold_timer = Timer.new()
	_hold_timer.one_shot = true
	_hold_timer.wait_time = HOLD_S
	_hold_timer.timeout.connect(_on_hold)
	root.add_child(_hold_timer)
	var lineup_box := VBoxContainer.new()
	lineup_box.name = "LineupPanel"
	_mine_box = VBoxContainer.new()
	_mine_box.name = "Mine"
	lineup_box.add_child(_mine_box)
	var orders := VBoxContainer.new()
	orders.name = "OrdersPanel"
	_plan_box = VBoxContainer.new()
	_plan_box.name = "Plan"
	orders.add_child(_plan_box)
	_theirs_box = VBoxContainer.new()
	_theirs_box.name = "Theirs"
	_notes = UiTheme.label("", "SmallDimLabel", true)
	_notes.name = "Notes"
	_notes.custom_minimum_size = Vector2(220, 0)
	_squad_panel = BattlePanel.new()
	_squad_panel.name = "SquadPanel"
	var panels := {"map": _view, "top_bar": top, "lineup": lineup_box, "orders": orders, "opponent": _theirs_box,
		"notes": _notes, "squad": _squad_panel}
	_layout = UiLayout.build(UiLayout.spec("creature_arena", panels.keys()), panels, root, false)
	_layout.set_view("battle")
	return root


## One lineup row in battle: portrait, name and archetype, HP bar, where it
## is, its live SIMPL pools and its intent (sw-l1su.61).
func _battle_card(c: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var p := CreaturePortrait.new()
	p.custom_minimum_size = Vector2(56, 44)
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN  # beside the name, not lost down a tall card
	p.pedestal = false
	p.facing = 3 if int(c["player"]) == ArenaMatch.HUMAN else 1
	p.show_creature(c["creature"], _view.art, templates)
	p.dimmed = c["fainted"]
	p.anim = ArtSprite.IDLE
	row.add_child(p)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var where := "fainted" if c["fainted"] else ("slot %d" % int(c["slot"]) if c["on_field"] else (
		"arriving in slot %d" % int(c.get("arriving_slot", 0)) if c.get("arriving", false) else "bench"))
	var on := ground_tag(String(c["key"])) if c["on_field"] and _sees(String(c["key"])) else ""
	if not on.is_empty():
		where += " · on %s" % on
	if c.get("locked", false) and not String(c.get("contact", "")).is_empty() and _sees(String(c["key"])):
		# Held in melee (sw-l1su.114): it moves away slowly.
		where += " · locked with %s (moves away slowly)" % display_name(String(c["contact"]))
	var arch := ArenaCreatures.archetype_of(templates, templates.values_of(c["creature"]) if templates.has(c["creature"]) else {})
	var head := "%s · %s" % [display_name(c["key"]), where]
	if not arch.is_empty():
		head += " · %s" % String(arch.get("name", ""))
	var el := String(templates.values_of(c["creature"]).get("element", "")) if templates.has(c["creature"]) else ""
	col.add_child(ElementBadge.labelled(UiTheme.label(head, "SmallLabel" if not c["fainted"] else "SmallDimLabel", true), el, templates))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(120, 8)
	bar.max_value = int(c["hp_max"])
	bar.value = int(c["hp"])
	bar.tooltip_text = "HP %d/%d" % [int(c["hp"]), int(c["hp_max"])]
	var fill := StyleBoxFlat.new()
	var frac := float(c["hp"]) / maxf(float(c["hp_max"]), 1.0)
	fill.bg_color = Color("74d18a") if frac > 0.5 else (Color("f2c14e") if frac > 0.25 else Color("e5534b"))
	bar.add_theme_stylebox_override("fill", fill)
	col.add_child(bar)
	col.add_child(UiTheme.label("HP %d/%d" % [int(c["hp"]), int(c["hp_max"])], "CaptionDimLabel"))
	var chips := matchup_chips(String(c["key"]))
	if not chips.is_empty():
		var ml := UiTheme.label(chips, "CaptionDimLabel", true)
		ml.name = "Matchup_" + String(c["key"])
		ml.tooltip_text = "Element matchups against your creatures on the field: how hard each of yours hits it, and how hard it hits each of yours (×2 double, ×½ half, ×0 none)."
		ml.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(ml)
	var abl :=arena.moves().abilities(c["key"]) if c["on_field"] else []
	if not abl.is_empty():
		# Each active ability and whether it is ready (sw-l1su.71).
		var bits := PackedStringArray()
		var tips := PackedStringArray()
		for ab: Dictionary in abl:
			bits.append("%s: %s" % [ab["name"], "ready" if ab["ready"] else ("cooling" if String(ab["why"]).contains("cooling") else String(ab["why"]))])
			tips.append("%s: %s" % [ab["name"], ab["text"]])
		var line := UiTheme.label(" · ".join(bits), "CaptionDimLabel", true)
		line.tooltip_text = "
".join(tips)
		line.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(line)
	if c["on_field"]:
		var bars := SimplBars.new()
		bars.name = "Simpl_" + String(c["key"])
		bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(bars)
		_bars[c["key"]] = bars
		var intent := UiTheme.label("", "CaptionLabel", true)
		intent.name = "Intent_" + String(c["key"])
		intent.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(intent)
		_intent_labels[c["key"]] = intent
	return row


## Matchup chips for opponent creature `key` on the field (sw-l1su.39):
## each of your creatures on the field, how hard it hits this one and how
## hard this one hits it, as text ("Glintwing ×2 / ×½"), so the chart reads
## without colour. "" for your own creatures or one off the field.
func matchup_chips(key: String) -> String:
	if arena == null or _is_mine(key) or not arena.creature(key).get("on_field", false):
		return ""
	var parts := PackedStringArray()
	for m: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if not m["on_field"]:
			continue
		var mk := String(m["key"])
		var deal := arena.matchup(mk, key)
		var take := arena.matchup(key, mk)
		if deal == 1000 and take == 1000:
			continue
		parts.append("%s %s / %s" % [display_name(mk), _times(deal), _times(take)])
	return ("Yours hit / it hits: " + " · ".join(parts)) if not parts.is_empty() else ""


static func _times(pm: int) -> String:
	match pm:
		0:
			return "×0"
		500:
			return "×½"
		1000:
			return "×1"
		2000:
			return "×2"
	return "×%s" % str(snappedf(pm / 1000.0, 0.01))


## The forced-switch banner's text (sw-l1su.38): "" unless a faint emptied
## one of your field slots and the bench can fill it; it says which slot,
## that the fill is free and when the default goes in.
func forced_banner() -> String:
	if arena == null or playing or arena.is_over():
		return ""
	var slots := arena.forced_slots(ArenaMatch.HUMAN)
	if slots.is_empty():
		return ""
	var names := PackedStringArray()
	for s: int in slots:
		names.append(str(s))
	var fmt := templates.values_of(arena.format_id) if templates.has(arena.format_id) else {}
	var secs := int((fmt.get("switch", {}) as Dictionary).get("forced_timer_s", 30)) if fmt.get("switch") is Dictionary else 30
	return "Slot %s is empty: choose who goes in (free) · %d s, then the first on the bench" % [", ".join(names), secs]


func _refresh_battle() -> void:
	if arena == null:
		return
	_turn_label.text = "Turn %d of %d · %s" % [arena.turn + 1 if not arena.is_over() else arena.turn, arena.turn_limit,
		String(templates.values_of(arena.format_id).get("name", arena.format_id))]
	# Over: there is no turn left to fight, only views to watch it through.
	_view_pick.visible = arena.is_over()
	_fight.visible = not arena.is_over()
	_view_pick.show_view(view)
	_banner.text = forced_banner()
	_banner.visible = not _banner.text.is_empty()
	for box: VBoxContainer in [_mine_box, _theirs_box]:
		for c in box.get_children():
			c.queue_free()
	_intent_labels = {}
	_bars = {}
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		_mine_box.add_child(_battle_card(c))
	for c: Dictionary in arena.lineup(ArenaMatch.AI):
		_theirs_box.add_child(_battle_card(c))
	_fill_plan()
	_fight.disabled = playing or arena.is_over()
	refresh_intents()
	_refit_frames()


## A hidden frame hears nothing when its panel fills, so each is asked
## again whether it has something to show.
func _refit_frames() -> void:
	if _layout != null and _layout.frames != null:
		for f: UiFrame in _layout.frames.frames:
			f.queue_refit()


## Reads every creature on the field (sw-l1su.61) and shows the readings on
## the cards and the battlefield layer. While planning: how each would judge
## the order it is given now (the opponent's: fighting freely, as its handler
## orders); while a turn plays: the readings that turn was fought on.
func refresh_intents() -> void:
	if arena == null:
		return
	intents = {}
	var items := []
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in arena.lineup(p):
			if not c["on_field"]:
				continue
			var key: String = c["key"]
			var rd: Dictionary
			if playing or arena.is_over():
				rd = arena.readings.get(key, {})
			else:
				var want: Dictionary = plan.get(key, {"type": ArenaMatch.AUTO}) if p == ArenaMatch.HUMAN else {"type": ArenaMatch.AUTO}
				rd = arena.reading(key, want)
			if rd.is_empty():
				continue
			intents[key] = rd
			if _bars.has(key) and is_instance_valid(_bars[key]):
				(_bars[key] as SimplBars).set_pools(rd.get("pools", {}))
			if _intent_labels.has(key) and is_instance_valid(_intent_labels[key]):
				var l: Label = _intent_labels[key]
				l.text = intent_line(rd)
				l.tooltip_text = "\n".join(rd.get("why", PackedStringArray()))
				l.add_theme_color_override("font_color", JudgementLayer.OBEY_COLORS.get(String(rd.get("obey", "obeys")), Color.WHITE))
			items.append(_layer_item(key, p == ArenaMatch.HUMAN, rd))
	_layer.show_items([] if playing else items)
	# The battle view draws the forecast and the arcs (sw-l1su.96).
	forecast_marks = {} if playing or arena.is_over() else forecast_view(ArenaForecast.of(arena, plan, plan_switch, plan_fills))
	_show_arcs()
	_show_command()
	_show_grounds()
	_refresh_card()


## The deploy arcs (sw-l1su.68) while there is something to place: before
## the first turn, with a switch or a fill planned, or while placing.
## The opponent's arc shows faintly; chosen landing points get a pin.
func _show_arcs() -> void:
	var arcs := []
	var marks := []
	if not playing and not arena.is_over() and (arena.turn == 0 or not plan_switch.is_empty()
			or not arena.forced_slots(ArenaMatch.HUMAN).is_empty() or not placing.is_empty()):
		for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
			var a := arena.deploy_arc(p)
			if float(a["radius"]) <= 0.0:
				continue
			var mine := p == ArenaMatch.HUMAN
			arcs.append({"player": p, "arc": a, "mine": mine, "active": mine and not placing.is_empty(),
				"text": ("Deploy reach %d m · command %d" % [roundi(float(a["radius"])),
					int((arena.handlers[p] as Dictionary).get("command", 3))]) if mine else ""})
		# Your drafted leads (sw-4upn.18): the battle keeps them hidden until
		# turn 1's Reveal, so the creature still stands on its stand; the pin
		# shows where it will start.
		if arena.turn == 0:
			for key: String in arena.keys[ArenaMatch.HUMAN]:
				if arena.deploy.has(key):
					marks.append({"at": arena.deploy[key], "text": "%s starts" % _name(arena.creature(key)["creature"])})
		if plan_switch.has("at"):
			marks.append({"at": plan_switch["at"], "text": "%s lands" % _name(arena.creature(plan_switch["in"])["creature"])})
		for slot: int in arena.forced_slots(ArenaMatch.HUMAN):
			if plan_fills.has("at_%d" % slot) and plan_fills.has(slot):
				marks.append({"at": plan_fills["at_%d" % slot], "text": "%s lands" % _name(arena.creature(plan_fills[slot])["creature"])})
	deploy_marks = {} if arcs.is_empty() and marks.is_empty() else {"player": ArenaMatch.HUMAN, "own": [], "areas": arcs, "landings": marks}
	if not playing:
		_show_view()


## Starts placing `what` (see `placing`): the next click inside your arc on
## the battlefield sets its point; a right-click cancels.
func start_placing(what: String) -> void:
	placing = what
	_notes.text = "Click inside your blue deploy arc to place it. Right-click to cancel."
	_show_arcs()


func cancel_placing() -> void:
	placing = ""
	_notes.text = ""
	_show_arcs()


## Places what is being placed at `m` (battlefield metres). False, and
## placing goes on, when the point is outside your arc.
func place_at(m: Vector2) -> bool:
	if arena == null or placing.is_empty() or not arena.in_deploy_arc(ArenaMatch.HUMAN, m):
		return false
	var at := Vector2(roundi(m.x), roundi(m.y))
	if placing.begins_with("lead:"):
		# Through the seat port the shared battle screen deploys with (sw-4upn.11).
		var sid := int(arena.run.sids.get(placing.substr(5), -1))
		if not port().submit_deployment(port().eid, [{"squad": sid, "x": int(at.x) * Fixed.ONE, "y": int(at.y) * Fixed.ONE}]).is_empty():
			return false
		_show_view()
	elif placing == "switch":
		if plan_switch.is_empty():
			return false
		plan_switch["at"] = at
	elif placing.begins_with("fill:"):
		plan_fills["at_%d" % int(placing.substr(5))] = at
	placing = ""
	_notes.text = ""
	_refresh_battle()
	return true


func _on_view_input(event: InputEvent) -> void:
	if placing.is_empty():
		_command_input(event)
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if not place_at(_view.to_battle(mb.position)):
			_notes.text = "That point is outside your deploy arc. Click inside the blue half-circle, or right-click to cancel."
		_view.accept_event()
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		cancel_placing()
		_view.accept_event()


## Battlefield commands (sw-l1su.87): a left click selects an own creature
## and opens its radial (a foe's, with one selected); a quick right click
## orders the selected creature at what is under it; a right press held
## HOLD_S (or dragged) opens the radial there, picked on release. Middle
## drag and the wheel still pan and zoom (left to the view).
func _command_input(event: InputEvent) -> void:
	if not can_command():
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		hover = mm.position
		if _radial.is_open():
			_radial.hover_at(mm.position)
		elif _right_down and not _right_from.is_empty():
			# A right-drag from an own creature (sw-l1su.102): a pause on
			# the target opens its ring; the release otherwise orders.
			_hold_timer.start()
		elif _right_down and mm.position.distance_to(_right_at) > 10.0:
			_hold_timer.stop()
			_on_hold()
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		# Clicks and drag boxes go to the view (battle_pressed, battle_box:
		# sw-l1su.90), unless the radial is open.
		if not _radial.is_open():
			return
		if mb.pressed:
			_left_at = mb.position
		elif mb.position.distance_to(_left_at) <= 8.0:
			left_click(mb.position)
		_view.accept_event()
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			if (_radial.is_open() and _radial.mode == "click") or not aiming.is_empty():
				cancel_command()
			else:
				_right_down = true
				_right_at = mb.position
				var on := creature_at(mb.position)
				_right_from = on if _is_mine(on) else ""
				_hold_timer.start()
		elif _right_down:
			_right_down = false
			_hold_timer.stop()
			var from := _right_from
			_right_from = ""
			if _radial.is_open() and _radial.mode == "hold":
				_radial.release_at(mb.position)
			elif not from.is_empty() and mb.position.distance_to(_right_at) > 10.0:
				drag_release(from, mb.position)
			else:
				right_click(mb.position)
		_view.accept_event()


## The forecast (ArenaForecast.of) laid out for the battlefield layer
## (sw-l1su.66): paths with HP changes, one arrow a shooter and victim with
## hits of shots, where lobs land, and ability uses with their names.
func forecast_view(fc: Dictionary) -> Dictionary:
	if fc.is_empty():
		return {}
	var out := {"paths": [], "attacks": [], "lobs": [], "abilities": []}
	var ends := {}
	# The opponent's plan is a guess (sw-l1su.82): its marks say so.
	var guess: Array = fc.get("predicted", [])
	var sids: Dictionary = arena.run.sids
	for k: String in fc["paths"]:
		var pts: PackedVector2Array = fc["paths"][k]
		ends[k] = pts[pts.size() - 1]
		var hp: Array = fc["hp"][k]
		(out["paths"] as Array).append({"squad": int(sids.get(k, -1)), "pts": pts, "mine": k.begins_with("p%d_" % ArenaMatch.HUMAN),
			"predicted": guess.has(k), "fainted": k in fc["fainted"], "dhp": int(hp[1]) - int(hp[0])})
	var pairs := {}
	for s: Dictionary in fc["shots"]:
		var from := String(s["from"])
		if from.is_empty() or not ends.has(from):
			continue
		if s["lobbed"]:
			(out["lobs"] as Array).append({"squad": int(sids.get(from, -1)), "at": s["to"], "radius": maxf(float(s["aoe"]), 1.0), "mine": from.begins_with("p%d_" % ArenaMatch.HUMAN)})
		var v := String(s["victim"])
		var pk := "%s>%s" % [from, v]
		if not pairs.has(pk):
			pairs[pk] = {"from": from, "victim": v, "shots": 0, "hits": 0, "to": s["to"]}
		pairs[pk]["shots"] += 1
		if not v.is_empty():
			pairs[pk]["hits"] += 1
	# Misses fold into the shooter's arrow at its most-hit victim.
	var by_shooter := {}
	for pk: String in pairs:
		var d: Dictionary = pairs[pk]
		if String(d["victim"]).is_empty():
			continue
		var cur: Variant = by_shooter.get(d["from"])
		if cur == null or int(d["hits"]) > int((cur as Dictionary)["hits"]):
			by_shooter[d["from"]] = d
	for pk: String in pairs:
		var d: Dictionary = pairs[pk]
		var shots: int = d["shots"]
		var hits: int = d["hits"]
		if String(d["victim"]).is_empty():
			if by_shooter.has(d["from"]):
				continue
		var misses := 0
		if pairs.has("%s>" % d["from"]) and by_shooter.get(d["from"]) == d:
			misses = int(pairs["%s>" % d["from"]]["shots"])
		var to: Vector2 = ends.get(d["victim"], d["to"])
		(out["attacks"] as Array).append({"squad": int(sids.get(d["from"], -1)), "predicted": guess.has(d["from"]), "from": ends[d["from"]], "to": to, "mine": String(d["from"]).begins_with("p%d_" % ArenaMatch.HUMAN),
			"text": "%d/%d hit" % [hits, shots + misses] if not String(d["victim"]).is_empty() else "%d missed" % shots})
	for u: Dictionary in fc["abilities"]:
		var k := String(u["key"])
		if not ends.has(k):
			continue
		var aid := String(u["ability"])
		var name := String(templates.values_of(aid).get("name", aid)) if templates.has(aid) else aid
		var mine := k.begins_with("p%d_" % ArenaMatch.HUMAN)
		var tgt := String(u["target"])
		if u["point"] != null:
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "point", "at": u["point"], "radius": u["radius"], "text": name, "mine": mine,
				"ally": String(u["affects"]) == "allies"})
		elif not tgt.is_empty() and tgt != k and ends.has(tgt):
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "target", "at": ends[k], "to": ends[tgt], "text": name, "mine": mine,
				"ally": tgt.get_slice("_", 0) == k.get_slice("_", 0)})
		else:
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "self", "at": ends[k], "text": name, "mine": mine, "ally": true})
	return out


## A creature's reading as one line: whether it obeys, what it does, the band
## it will stand at, whether it runs, and the maneuver or evolution it uses.
func intent_line(rd: Dictionary) -> String:
	var act := String(rd.get("act", ""))
	var target := String(rd.get("target", ""))
	var verb: String
	if not target.is_empty():
		verb = "attacks %s" % _name(arena.creature(target)["creature"])
	else:
		verb = {ArenaMatch.HOLD: "holds", ArenaMatch.FALL_BACK: "falls back", ArenaMatch.ADVANCE: "advances",
			ArenaMatch.HIGH_GROUND: "takes the high ground", ArenaMatch.GUARD: "guards", ArenaMatch.MOVE: "moves",
			ArenaMatch.AUTO: "looks for a foe", ArenaMatch.ATTACK: "looks for its foe"}.get(act, act.replace("_", " "))
	var head: String = {"beyond": "Above and beyond: ", "balks": "Balks: ", "wilful": "Wilful: ", "cornered": "Cornered: "}.get(String(rd.get("obey", "")), "")
	var line := head + verb
	var jd: Dictionary = rd.get("judged", {})
	var band: Array = jd.get("band", [])
	if band.size() == 2:
		line += " from %d-%d m" % [roundi(float(band[0])), roundi(float(band[1]))]
	if bool(jd.get("run", false)):
		line += ", running"
	for k: String in ["maneuver", "evolution"]:
		var id := String(rd.get(k, ""))
		if not id.is_empty():
			line += ", %s%s" % ["evolves: " if k == "evolution" else "", String(templates.values_of(id).get("name", id)) if templates.has(id) else id]
	# Whether its ordered ability reaches (sw-l1su.100, ArenaMatch.use_check).
	var chk: Dictionary = rd.get("ability_check", {})
	if not chk.is_empty():
		line += "; %s: %s" % [String(chk["name"]), String(chk["text"])]
	return line[0].to_upper() + line.substr(1)


## A short tag for the battlefield, and what the layer draws for `rd`.
func _layer_item(key: String, mine: bool, rd: Dictionary) -> Dictionary:
	var it := {"pos": arena.pos(key), "obey": String(rd.get("obey", "obeys")), "mine": mine}
	var bits := PackedStringArray()
	if String(rd["obey"]) != "obeys":
		bits.append(String(rd["obey"]))
	var target := String(rd.get("target", ""))
	var jd: Dictionary = rd.get("judged", {})
	var od: Dictionary = rd.get("optimal", {})
	var named := -1
	if not target.is_empty():
		named = bits.size()
		bits.append("→ %s" % _name(arena.creature(target)["creature"]))
		var band: Array = jd.get("band", [])
		if band.size() == 2:
			bits.append("%d-%d m" % [roundi(float(band[0])), roundi(float(band[1]))])
		it["target_pos"] = arena.pos(target)
		it["optimal"] = od.get("band", [])
		it["judged"] = band
		it["dist"] = float(od.get("dist", 0.0))
		it["seen"] = float(jd.get("dist", 0.0))
	else:
		bits.append(String(rd.get("act", "")).replace("_", " "))
	if bool(jd.get("run", false)):
		bits.append("run")
	if not String(rd.get("maneuver", "")).is_empty():
		var m := String(rd["maneuver"])
		bits.append(String(templates.values_of(m).get("name", m)) if templates.has(m) else m)
	if not String(rd.get("evolution", "")).is_empty():
		bits.append("EVOLVES")
	it["text"] = " ".join(bits)
	if named >= 0:
		bits[named] = "→"
	it["short"] = " ".join(bits)
	return it


## Turns the battlefield's judgement overlay on or off.
func set_show_judgement(on: bool) -> void:
	show_judgement = on
	if _judge_toggle != null:
		_judge_toggle.set_pressed_no_signal(on)
	if _layer != null:
		_layer.set_show_judgement(on)


## The planning controls (sw-l1su.56): the side's energy; one order for
## everyone; per creature on the field an order picker and an ability picker;
## the fills for slots a faint emptied; and one switch picker.
func _fill_plan() -> void:
	for c in _plan_box.get_children():
		_plan_box.remove_child(c)
		c.queue_free()
	var foes := []
	for c: Dictionary in arena.lineup(ArenaMatch.AI):
		if c["on_field"]:
			foes.append(c)
	var bench := []
	var field := []
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"]:
			field.append(c)
		elif not c["fainted"]:
			bench.append(c)
	var costs := UiTheme.label("Abilities cost each creature's own pools (in brackets)", "SmallDimLabel", true)
	costs.tooltip_text = ("An ability costs the creature's own Stamina, Instinct or Prowess (sw-l1su.70). Fighting freely, it uses "
		+ "its ability when it sees a use and its pools stay out of Broken. Ordered, it spends what it has; Morale pays the "
		+ "deficit back and drains itself, so using abilities faster than about one a turn wears a creature's Morale down. "
		+ "Each ability winds up before it lands and then cools down.")
	costs.mouse_filter = Control.MOUSE_FILTER_PASS
	costs.name = "Costs"
	_plan_box.add_child(costs)
	# One order for everyone on the field (keeps each creature's ability choice).
	var all := _picker()
	all.name = "Everyone"
	all.tooltip_text = "Give every creature on the field the same order"
	var all_opts := [{}]
	all.add_item("Everyone: …")
	for o: Array in [[ArenaMatch.AUTO, "fight freely"], [ArenaMatch.ADVANCE, "advance"], [ArenaMatch.FALL_BACK, "fall back"],
			[ArenaMatch.HIGH_GROUND, "take the high ground"], [ArenaMatch.HOLD, "hold"]]:
		all.add_item("Everyone: %s" % o[1])
		all_opts.append({"type": o[0]})
	for f: Dictionary in foes:
		all.add_item("Everyone: focus %s" % _name(f["creature"]))
		all_opts.append({"type": ArenaMatch.ATTACK, "target": f["key"]})
	all.item_selected.connect(func(i: int) -> void:
		if i > 0:
			order_everyone(all_opts[i]))
	_plan_box.add_child(all)
	if arena.turn == 0:
		# Before the first turn: place each first creature in the deploy arc.
		var leads := HFlowContainer.new()
		leads.name = "Leads"
		for c: Dictionary in field:
			var key := String(c["key"])
			var b := _small_button("Place %s" % _name(c["creature"]),
				"Choose where %s starts: click inside your blue deploy arc" % _name(c["creature"]),
				func() -> void: start_placing("lead:" + key))
			b.name = "Place_" + key
			leads.add_child(b)
		_plan_box.add_child(leads)
	for c: Dictionary in field:
		_plan_box.add_child(_order_pick(c, foes, field))
		var ab := _ability_pick(c, foes, field)
		if ab != null:
			_plan_box.add_child(ab)
		for w: Control in when_picks(c):
			_plan_box.add_child(w)
	# Slots a faint emptied: who goes in (the first on the bench by default).
	var sending := {}
	for slot: int in arena.forced_slots(ArenaMatch.HUMAN):
		var fill := _picker()
		fill.name = "Fill%d" % slot
		fill.tooltip_text = "Slot %d is empty: choose who goes in (free, beside the one switch)" % slot
		var keys := []
		for b: Dictionary in bench:
			if sending.has(b["key"]):
				continue
			fill.add_item("Slot %d is empty: send %s" % [slot, _name(b["creature"])])
			keys.append(String(b["key"]))
		if keys.is_empty():
			continue
		var chosen := String(plan_fills.get(slot, keys[0]))
		if not chosen in keys:
			chosen = keys[0]
		fill.select(keys.find(chosen))
		plan_fills[slot] = chosen
		sending[chosen] = true
		var s_slot := slot
		fill.item_selected.connect(func(i: int) -> void:
			plan_fills[s_slot] = keys[i]
			_fill_plan())
		fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fill_row := HBoxContainer.new()
		fill_row.add_child(fill)
		var fill_place := _small_button("Place", "Choose where it lands: click inside your blue deploy arc",
			func() -> void: start_placing("fill:%d" % s_slot))
		fill_place.name = "PlaceFill%d" % slot
		fill_row.add_child(fill_place)
		_plan_box.add_child(fill_row)
	var sw := _picker()
	sw.name = "Switch"
	sw.tooltip_text = "At most one switch a turn: recall a creature to its orb and send one from the bench"
	var sw_opts := [{}]
	sw.add_item("No switch")
	for f: Dictionary in field:
		for b: Dictionary in bench:
			if sending.has(b["key"]):
				continue
			sw.add_item("Switch %s for %s" % [_name(f["creature"]), _name(b["creature"])])
			sw_opts.append({"slot": int(f["slot"]), "in": String(b["key"])})
	for i in sw_opts.size():
		if not plan_switch.is_empty() and sw_opts[i].get("slot") == plan_switch.get("slot") and sw_opts[i].get("in") == plan_switch.get("in"):
			sw.select(i)
	sw.disabled = sw_opts.size() == 1
	sw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sw_row := HBoxContainer.new()
	sw_row.add_child(sw)
	var sw_place := _small_button("Place", "Choose where the switch-in lands: click inside your blue deploy arc",
		func() -> void: start_placing("switch"))
	sw_place.name = "PlaceSwitch"
	sw_place.disabled = plan_switch.is_empty()
	sw_row.add_child(sw_place)
	sw.item_selected.connect(func(i: int) -> void:
		plan_switch = (sw_opts[i] as Dictionary).duplicate()
		sw_place.disabled = plan_switch.is_empty()
		refresh_intents())
	_plan_box.add_child(sw_row)


## Gives every creature on the field order `o`, keeping its ability choice.
func order_everyone(o: Dictionary) -> void:
	if arena == null:
		return
	_orders().order_everyone(o)
	_fill_plan()
	refresh_intents()


## One creature's order picker.
func _order_pick(c: Dictionary, foes: Array, field: Array) -> OptionButton:
	var pick := _picker()
	pick.name = "Order_" + String(c["key"])
	var who := _name(c["creature"])
	pick.tooltip_text = "What %s does next turn" % who
	var opts := [{"type": ArenaMatch.AUTO}]
	pick.add_item("%s: fight freely" % who)
	for f: Dictionary in foes:
		pick.add_item("%s: attack %s" % [who, _name(f["creature"])])
		opts.append({"type": ArenaMatch.ATTACK, "target": f["key"]})
	for o: Array in [[ArenaMatch.ADVANCE, "advance"], [ArenaMatch.FALL_BACK, "fall back"], [ArenaMatch.HIGH_GROUND, "take the high ground"]]:
		pick.add_item("%s: %s" % [who, o[1]])
		opts.append({"type": o[0]})
	for a: Dictionary in field:
		if a["key"] != c["key"]:
			pick.add_item("%s: guard %s" % [who, _name(a["creature"])])
			opts.append({"type": ArenaMatch.GUARD, "target": a["key"]})
	pick.add_item("%s: hold" % who)
	opts.append({"type": ArenaMatch.HOLD})
	var now: Dictionary = plan.get(c["key"], {"type": ArenaMatch.AUTO}).duplicate()
	if String(now.get("type", "")) == ArenaMatch.USE:
		# An ability order (sw-l1su.100): shown so the picker keeps it.
		pick.add_item("%s: %s" % [who, _order_words(now, String(c["key"]))])
		opts.append({"type": ArenaMatch.USE})
	now.erase("ability")
	now.erase("maneuver")
	if String(now.get("type", "")) == ArenaMatch.MOVE:
		# Given on the battlefield (sw-l1su.87): shown so the picker keeps it.
		pick.add_item("%s: move to %d, %d m" % [who, int(now["x"]), int(now["y"])])
		opts.append(now)
	for i in opts.size():
		if opts[i] == now:
			pick.select(i)
	var key: String = c["key"]
	pick.item_selected.connect(func(i: int) -> void:
		var next: Dictionary = opts[i].duplicate()
		var was: Dictionary = plan.get(key, {})
		for k: String in ["ability", "maneuver"]:
			if was.has(k):
				next[k] = was[k]
		plan[key] = next
		refresh_intents()
		# The ability picker's choices follow the order (its own call only
		# while fighting freely).
		_fill_plan.call_deferred())
	return pick


## One creature's ability picker, or null when it has no active ability:
## its own call (or not this turn, under an order), hold them back, then each
## of its abilities (sw-l1su.71) with its targets and costs.
func _ability_pick(c: Dictionary, foes: Array, field: Array) -> OptionButton:
	var list := arena.moves().abilities(c["key"])
	if list.is_empty():
		return null
	var pick := _picker()
	pick.name = "Ability_" + String(c["key"])
	var tips := PackedStringArray()
	for info: Dictionary in list:
		tips.append("%s (%s%s; winds up %.1f s, then every %d s)%s
%s" % [String(info["name"]), String(info["cost_text"]),
			", range %d m" % int(info["range"]) if float(info["range"]) >= 0.0 else "", float(info["ready_s"]),
			int(info["cooldown_s"]), "" if info["ready"] else " - %s" % String(info["why"]), info["text"]])
	pick.tooltip_text = "

".join(tips)
	var key: String = c["key"]
	var who := _name(c["creature"]) if list.size() > 1 else String(list[0]["name"])
	var free := String((plan.get(key, {"type": ArenaMatch.AUTO}) as Dictionary).get("type", ArenaMatch.AUTO)) == ArenaMatch.AUTO
	var opts := [{}]
	pick.add_item(("  %s: its own call" if free else "  %s: no ability this turn") % who)
	if free:
		pick.add_item("  %s: hold %s back" % [who, "them" if list.size() > 1 else "it"])
		opts.append({"none": true})
	for info: Dictionary in list:
		var aname := String(info["name"])
		var cost := String(info["cost_short"])
		var id := String(info["id"])
		if not info["ready"]:
			continue
		match String(info["aim"]):
			"self":
				pick.add_item("  %s: use it (%s)" % [aname, cost])
				opts.append({"id": id, "target": ""})
			"ally":
				for a: Dictionary in field:
					pick.add_item("  %s → %s (%s)" % [aname, "itself" if a["key"] == c["key"] else _name(a["creature"]), cost])
					opts.append({"id": id, "target": a["key"]})
			_:
				for f: Dictionary in foes:
					pick.add_item("  %s → %s (%s)" % [aname, _name(f["creature"]), cost])
					opts.append({"id": id, "target": f["key"]})
	var now: Dictionary = (plan.get(key, {}) as Dictionary).get("ability", {})
	if now.has("x"):
		# Aimed at a point on the battlefield (sw-l1su.87).
		pick.add_item("  %s at %d, %d m" % [String(arena.moves().ability(key, String(now.get("id", ""))).get("name", "ability")), int(now["x"]), int(now["y"])])
		opts.append(now.duplicate())
	for i in opts.size():
		var o: Dictionary = opts[i]
		if o == now or (not now.has("id") and o.has("id") and String(o["id"]) == String(list[0]["id"]) and o.get("target") == now.get("target")):
			pick.select(i)
	pick.disabled = opts.size() == 1
	pick.item_selected.connect(func(i: int) -> void:
		var next: Dictionary = (plan.get(key, {"type": ArenaMatch.AUTO}) as Dictionary).duplicate()
		if opts[i].is_empty():
			next.erase("ability")
		else:
			next["ability"] = opts[i]
		plan[key] = next)
	return pick


## Conditional orders (sw-l1su.116, arena 11 2b): one "when" picker and one
## "then" picker a trigger slot of creature `c` (ArenaMatch.trigger_slots,
## from its training), the noticing delay (its Instinct) in the tooltip.
## A choice writes plan[key]["when"]; "no reaction" clears that slot.
func when_picks(c: Dictionary) -> Array:
	var out := []
	var key := String(c["key"])
	var slots := arena.trigger_slots(key)
	if slots <= 0:
		return out
	var menu := ArenaMatch.trigger_menu()
	var delay := arena.trigger_delay_s(key)
	var abilities := arena.moves().abilities(key)
	var thens := []
	for a: String in menu["then"]:
		if a == "ability":
			for info: Dictionary in abilities:
				thens.append({"then": "ability", "ability": {"id": info["id"], "target": "foe" if String(info["aim"]) in ["foe", "ground"] else ""},
					"text": "use %s" % info["name"]})
		else:
			thens.append({"then": a, "text": a.replace("_", " ")})
	var who := display_name(key)
	for i in slots:
		var cur: Dictionary = when_of(key, i)
		var ifs := _picker()
		ifs.name = "When_%s_%d" % [key, i]
		ifs.tooltip_text = ("A reaction %s keeps in mind (%d of %d, from its training). It notices %.1f s after the trigger "
			+ "(its Instinct), then does it within the turn.") % [who, i + 1, slots, delay]
		ifs.add_item("  %s: no reaction %d" % [who, i + 1])
		var ifs_ids := [""]
		for t in (menu["if"] as Array).size():
			var id := String(menu["if"][t])
			ifs.add_item("  when %s" % trigger_words(id, int(menu["n"][t])))
			ifs_ids.append(id)
		ifs.select(maxi(ifs_ids.find(String(cur.get("if", ""))), 0))
		var then := _picker()
		then.name = "Then_%s_%d" % [key, i]
		then.tooltip_text = ifs.tooltip_text
		var pick_then := 0
		for j in thens.size():
			then.add_item("    then %s" % String(thens[j]["text"]))
			if String(thens[j]["then"]) == String(cur.get("then", "")) and (thens[j].get("ability", {}) as Dictionary).get("id") == (cur.get("ability", {}) as Dictionary).get("id"):
				pick_then = j
		then.select(pick_then)
		then.disabled = cur.is_empty()
		var write := func() -> void:
			var trig := String(ifs_ids[ifs.selected])
			var t: Dictionary = thens[then.selected]
			var row := {} if trig.is_empty() else {"if": trig, "then": t["then"], "n": int(menu["n"][(menu["if"] as Array).find(trig)])}
			if not row.is_empty() and t.has("ability"):
				row["ability"] = (t["ability"] as Dictionary).duplicate()
			set_when(key, i, row)
			then.disabled = row.is_empty()
		ifs.item_selected.connect(func(_i: int) -> void: write.call())
		then.item_selected.connect(func(_i: int) -> void: write.call())
		out.append(ifs)
		out.append(then)
	return out


## The trigger in slot `i` of `key`'s plan ({} none).
func when_of(key: String, i: int) -> Dictionary:
	return _orders().when_of(key, i)


## Sets trigger slot `i` of `key`'s plan to `row` ({} clears it).
func set_when(key: String, i: int, row: Dictionary) -> void:
	_orders().set_when(key, i, row)
	refresh_intents()


## A trigger in words (ArenaPlan.trigger_words).
static func trigger_words(id: String, n: int) -> String:
	return ArenaPlan.trigger_words(id, n)


## A planning picker that keeps to the side panel's width (long choices clip;
## the full text is in the list and the tooltip).
func _picker() -> OptionButton:
	var p := OptionButton.new()
	p.fit_to_longest_item = false
	p.clip_text = true
	p.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return p


## Plays the next turn with the planned orders and switch, then shows it.
func fight_turn() -> bool:
	if arena == null or playing or arena.is_over():
		return false
	# The seat plays it (ArenaPlan.play: the plan, the switch and the fills),
	# as BattleScreen.end_turn would.
	if not port().end_turn():
		_notes.text = "That turn could not be played: %s" % port().orders.error
		return false
	_rec = arena.watch(view)
	play_pos = float(arena.turn_start_frame(arena.turn))
	playing = true
	_layer.show_items([])
	var lines := PackedStringArray(["Turn %d." % arena.turn])
	lines.append_array(arena.notes)
	lines.append_array(turn_log_lines(arena.turn))
	_notes.text = "\n".join(lines)
	_refresh_battle()
	return true


## The log lines of turn `t` (sw-l1su.108, .113, .114, .116): its entries,
## lost targets, flying abilities, sidesteps, wards, meeting shots, melee and
## reactions, told by EventText.battle_line as the war room's feed tells
## them: the marks of the turn's playback, so only what was seen when it
## happened. At most LOG_LINES.
const LOG_LINES: int = 8
func turn_log_lines(t: int) -> PackedStringArray:
	var out := PackedStringArray()
	if arena == null or arena.run == null:
		return out
	var names := {}
	for k: String in arena.run.sids:
		names[int(arena.run.sids[k])] = display_name(k)
	var rec := _rec if not _rec.is_empty() else arena.watch(view)
	for m: Array in rec.get("marks", []):
		if arena.run.frame_turn[int(m[0])] != t:
			continue
		var d: Dictionary = m[2]
		if d.has("ability") and templates.has(String(d["ability"])):
			names[String(d["ability"])] = String(templates.values_of(String(d["ability"])).get("name", d["ability"]))
		var line := EventText.battle_line({"type": m[1], "data": d}, names)
		if not line.is_empty() and not out.has(line):
			out.append(line)
	if out.size() > LOG_LINES:
		var more := out.size() - LOG_LINES
		out = out.slice(0, LOG_LINES)
		out.append("… and %d more." % more)
	return out


## Skips the rest of the turn's playback.
func finish_playback() -> void:
	if not playing:
		return
	play_pos = float(arena.run.frame_turn.size() - 1)
	_process(0.0)


func _process(delta: float) -> void:
	if not playing or arena == null or _rec.is_empty():
		return
	var last := float(arena.run.frame_turn.size() - 1)
	play_pos = minf(play_pos + delta * PLAY_TPS, last)
	var sids := []
	for k: String in selection:
		if arena.run.sids.has(k):
			sids.append(int(arena.run.sids[k]))
	_view.show_playback(_rec, play_pos / maxf(last, 1.0), observed(), -1, sids)
	if play_frame() != _card_frame:
		_card_frame = play_frame()
		_refresh_card()  # the card follows the moment shown
	if play_pos >= last:
		playing = false
		_show_view()
		_refresh_battle()
		turn_shown.emit(arena.turn)
		if arena.is_over():
			show_end()


func forfeit() -> void:
	if arena != null and not arena.is_over() and arena.turn > 0:
		_notes.text = "You left the arena."
	recruit_requested.emit()


# --- end -----------------------------------------------------------------------

func _build_end() -> Control:
	var shade := UiTheme.backdrop("ScreenShadePanel")
	shade.name = "End"
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"ModalPanel"
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"ModalGap"
	col.custom_minimum_size = Vector2(420, 0)
	panel.add_child(col)
	_end_title = UiTheme.label("", "TitleLabel")
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_end_title)
	_end_line = UiTheme.label("", "DimLabel", true)
	_end_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_end_line)
	var acts := HBoxContainer.new()
	acts.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(acts)
	var again := _small_button("Rematch", "The same lineups again, with a new seed", func() -> void:
		rematch_requested.emit())
	again.name = "Rematch"
	again.theme_type_variation = &"PrimaryButton"
	acts.add_child(again)
	var other := _small_button("New lineup", "Back to the recruit window", recruit_requested.emit)
	other.name = "NewLineup"
	acts.add_child(other)
	var stay := _small_button("Look at the field", "Close this and look at the last turn", hide_end)
	stay.name = "Look"
	acts.add_child(stay)
	if offer_menu:
		var menu := _small_button(tr("menu.back_to_menu"), "", menu_requested.emit)
		acts.add_child(menu)
	return shade


## Closes the end panel (to look at the field).
func hide_end() -> void:
	_end.visible = false


func show_end() -> void:
	var w := arena.winner()
	_end_title.text = "Victory" if w == ArenaMatch.HUMAN else ("Defeat" if w == ArenaMatch.AI else "Draw")
	var mine := arena.standing(ArenaMatch.HUMAN)
	var theirs := arena.standing(ArenaMatch.AI)
	_end_line.text = "After %d turns: %s.\nCreatures standing: yours %d, theirs %d. HP left: yours %d/%d (%d%%), theirs %d/%d (%d%%)." % [
		arena.turn, end_reason(arena.result_reason(), w), mine[0], theirs[0], mine[1], mine[2], _pct(mine), theirs[1], theirs[2], _pct(theirs)]
	_end.visible = true


## How a match ended, in words for the end screen (sw-l1su.38; reasons from
## the win conditions of sw-l1su.14 and ArenaMatch.result_reason).
static func end_reason(why: String, winner: int) -> String:
	var side := "you" if winner == ArenaMatch.HUMAN else "the opponent"
	if why.begins_with("turn limit"):
		var how := why.get_slice(": ", 1)
		return "the turn limit was reached and %s" % ("it is a draw: creatures standing and HP share were even" if winner == 0
			else "%s won on %s" % [side, how])
	match why:
		"annihilation":
			return "every creature on %s side fainted" % ("the opponent's" if winner == ArenaMatch.HUMAN else "your")
		"withdrawal":
			return "%s withdrew from the field" % ("the opponent" if winner == ArenaMatch.HUMAN else "you")
		"forfeit":
			return "%s forfeited" % ("both sides" if winner == 0 else ("the opponent" if winner == ArenaMatch.HUMAN else "you"))
	return why.replace("_", " ") if not why.is_empty() else "the battle is over"


static func _pct(s: Array) -> int:
	return roundi(100.0 * float(s[1]) / maxf(float(s[2]), 1.0))


# --- battlefield commands (sw-l1su.87) ---------------------------------------

## Whether the battlefield takes commands now: a battle being planned.
func can_command() -> bool:
	return arena != null and visible and not playing and not arena.is_over()


## The creature on the field under `screen` (the view's coordinates): the
## nearest within PICK_PX of its drawn centre, of either side; "" none.
func creature_at(screen: Vector2) -> String:
	var best := ""
	var best_d := PICK_PX
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in arena.lineup(p):
			if not c["on_field"]:
				continue
			var d := _view.to_view(arena.pos(String(c["key"]))).distance_to(screen)
			if d < best_d:
				best_d = d
				best = String(c["key"])
	return best


func _is_mine(key: String) -> bool:
	return not key.is_empty() and int(arena.creature(key).get("player", 0)) == ArenaMatch.HUMAN


## Selects own creature `key` on the battlefield ("" clears it).
func pick(key: String) -> void:
	if not key.is_empty() and not _is_mine(key):
		return
	select_keys([key] if not key.is_empty() else [])
	if not key.is_empty():
		_notes.text = ("%s selected. Right-click a foe to attack it or the ground to move there (or right-drag from any creature); "
			+ "right-click it, or hold right-click, for its ring. Q W E abilities, D maneuver. Drag a box to select several.") % display_name(key)


## What creature `key` may be told about `target` (a creature key; itself
## for its own ring) or about battlefield point `point` (target ""): the
## fixed 8-slot ring of the seat's vocabulary (ArenaPlan.ring, sw-l1su.102).
func radial_options(key: String, target: String, point: Variant = null) -> Array:
	return _orders().ring(key, target, point)


## A command key (ArenaPlan.key_pressed) for the selected creature, the
## first on the field when none is (ArenaPlan.key_act): quick cast on what
## is under the pointer when it is valid, else the next click is armed.
func key_command(cmd: StringName, arg: int) -> void:
	if not can_command():
		return
	var hit := ""
	var at := Vector2(-1, -1)
	if hover is Vector2:
		hit = creature_at(hover)
		at = _view.to_battle(hover)
	var r := _orders().key_act(cmd, arg, picked, hit, at, hover is Vector2)
	if r.has("pick"):
		pick(String(r["pick"]))
		return
	if not r.has("key"):
		return
	var key := String(r["key"])
	if picked != key:
		pick(key)
	if r.has("note"):
		_notes.text = String(r["note"])
	elif r.has("ring"):
		open_radial(key, key, null, _view.to_view(arena.pos(key)), "click")
	elif r.has("act"):
		command(key, r["act"])


## Opens the radial for creature `key` about `target` or `point` at
## `screen` (the view's coordinates), "click" or "hold" (ReactionRadial.mode).
func open_radial(key: String, target: String, point: Variant, screen: Vector2, how: String) -> bool:
	var list := radial_options(key, target, point)
	if list.is_empty():
		return false
	_radial_for = {"key": key, "items": list}
	_radial.open_ring(screen, list, _orders().ring_title(key, target), how, _view.get_global_rect().position - _radial.get_global_rect().position)
	return true


func _on_radial_chosen(i: int) -> void:
	var list: Array = _radial_for.get("items", [])
	if i < 0 or i >= list.size():
		return
	command(String(_radial_for["key"]), list[i]["act"])


## Carries out `act` (see radial_options) for creature `key`: an order keeps
## its ability choice and an ability its order, as the side panel's pickers
## do; an aim waits for the next click on the battlefield.
func command(key: String, act: Dictionary) -> void:
	if arena == null or not _is_mine(key):
		return
	var who := _name(arena.creature(key)["creature"])
	if act.has("everyone"):
		order_everyone(act["everyone"])
		_notes.text = "Everyone: %s" % _order_words(act["everyone"])
		return
	if act.has("aim"):
		aiming = (act["aim"] as Dictionary).duplicate()
		aiming["key"] = key
		picked = key
		_notes.text = _aim_prompt(who)
		_show_command()
		return
	var now: Dictionary = (plan.get(key, {"type": ArenaMatch.AUTO}) as Dictionary).duplicate()
	if act.has("order"):
		var next: Dictionary = (act["order"] as Dictionary).duplicate()
		for k: String in ["ability", "maneuver"]:
			if now.has(k) and not next.has(k):
				next[k] = now[k]
		plan[key] = next
		_notes.text = "%s: %s" % [who, _order_words(next, key)]
	if act.has("maneuver"):
		# Its archetype maneuver this turn (sw-l1su.98): true now, false never.
		now = (plan.get(key, now) as Dictionary).duplicate()
		now["maneuver"] = bool(act["maneuver"])
		plan[key] = now
		var man := arena.moves().maneuver(key)
		_notes.text = "%s: %s%s" % [who, _order_words(now, key) + ", " if act.has("order") else "",
			("%s now" if act["maneuver"] else "no %s") % String(man.get("name", "maneuver")).to_lower()]
	if act.has("ability"):
		now = (plan.get(key, now) as Dictionary).duplicate()
		now["ability"] = (act["ability"] as Dictionary).duplicate()
		plan[key] = now
		var use: Dictionary = act["ability"]
		_notes.text = "%s: %s" % [who, "no abilities this turn" if use.has("none") else "uses %s" % String(arena.moves().ability(key, String(use.get("id", ""))).get("name", "its ability"))]
	aiming = {}
	_fill_plan()
	refresh_intents()


func _order_words(o: Dictionary, key: String = "") -> String:
	var t := String(o.get("type", ArenaMatch.AUTO))
	match t:
		ArenaMatch.ATTACK:
			return "attack %s" % _name(arena.creature(String(o["target"]))["creature"])
		ArenaMatch.GUARD:
			return "guard %s" % _name(arena.creature(String(o["target"]))["creature"])
		ArenaMatch.MOVE:
			return "move to %d, %d m" % [int(o["x"]), int(o["y"])]
		ArenaMatch.USE:
			var chk := arena.moves().use_check(who_key() if key.is_empty() else key, o.get("ability", {}))
			return "use %s (%s)" % [String(chk.get("name", "its ability")), String(chk.get("text", ""))]
	return {ArenaMatch.AUTO: "fight freely", ArenaMatch.ADVANCE: "advance", ArenaMatch.FALL_BACK: "fall back",
		ArenaMatch.HIGH_GROUND: "take the high ground", ArenaMatch.HOLD: "hold"}.get(t, t)


func _aim_prompt(who: String) -> String:
	var what := "Click"
	match String(aiming.get("kind", "")):
		"attack":
			what = "Click the foe %s should attack" % who
		"guard":
			what = "Click the ally %s should guard" % who
		"move":
			what = "Click where %s should go" % who
		"maneuver":
			what = "Click the ground, a foe or an ally: %s %s there" % [who, String(arena.moves().maneuver(who_key()).get("name", "maneuver")).to_lower()]
		"ability":
			var name := String(arena.moves().ability(who_key(), String(aiming["id"])).get("name", "the ability"))
			match String(aiming.get("aim", "foe")):
				"ally":
					what = "Click the ally (or %s itself) for %s" % [who, name]
				"ground":
					what = "Click the ground where %s goes" % name
				_:
					what = "Click the foe for %s%s" % [name, " (or a point on the ground)" if aiming.get("point", false) else ""]
	return what + ". Right-click or Esc to cancel."


func who_key() -> String:
	return String(aiming.get("key", picked))


## Finishes an aim with a click: on creature `hit` ("" for the ground) at
## battlefield point `m`. False (and the aim waits) when that is not a
## valid target for it.
func aim_at(hit: String, m: Vector2) -> bool:
	if aiming.is_empty():
		return false
	var key := who_key()
	var x := roundi(m.x)
	var y := roundi(m.y)
	var act := {}
	match String(aiming["kind"]):
		"attack":
			if hit.is_empty() or _is_mine(hit):
				return false
			act = {"order": {"type": ArenaMatch.ATTACK, "target": hit}}
		"guard":
			if hit.is_empty() or not _is_mine(hit) or hit == key:
				return false
			act = {"order": {"type": ArenaMatch.GUARD, "target": hit}}
		"move":
			act = {"order": {"type": ArenaMatch.MOVE, "x": x, "y": y}}
		"maneuver":
			# A dash or charge into a move, an attack or a guard (sw-l1su.98).
			if hit == key:
				return false
			act = ArenaPlan.maneuver_act(_is_mine(hit), hit, m)
		"ability":
			# Aimed where it may not reach yet: it closes in first when it can
			# this turn, and an aim it clearly cannot reach is refused
			# (ArenaMatch.use_check, sw-l1su.100).
			var use := _orders().aimed_use(key, String(aiming["id"]), hit, m)
			if use.is_empty():
				return false
			act = _orders().ability_act(key, use)
			if act.has("refused"):
				_notes.text = "%s: %s. %s" % [String(arena.moves().ability(key, String(aiming["id"])).get("name", "ability")), act["refused"],
					_aim_prompt(_name(arena.creature(key)["creature"]))]
				return false
			act.erase("check")
	aiming = {}
	command(key, act)
	return true


func cancel_command() -> bool:
	if _radial.is_open():
		_radial.close()
		return true
	if not aiming.is_empty():
		aiming = {}
		_notes.text = ""
		_show_command()
		return true
	if not picked.is_empty():
		pick("")
		_notes.text = ""
		return true
	return false


## A left click on the battlefield at `screen`.
func left_click(screen: Vector2) -> void:
	if _radial.is_open():
		if _radial.mode == "click":
			_radial.release_at(screen)
		return
	var hit := creature_at(screen)
	var m := _view.to_battle(screen)
	if not aiming.is_empty():
		if not aim_at(hit, m):
			_notes.text = "Not a target for that. " + _aim_prompt(_name(arena.creature(who_key())["creature"]))
		return
	if _is_mine(hit):
		if hit != picked:
			pick(hit)
		open_radial(hit, hit, null, screen, "click")
	elif not hit.is_empty() and not picked.is_empty():
		open_radial(picked, hit, null, screen, "click")
	elif not hit.is_empty():
		inspected = hit
		_after_selection()
	else:
		pick("")


## A quick right click at `screen` (sw-l1su.97): with a creature selected,
## attack the foe or move to the ground clicked. A right click on an own
## creature never orders: on the selected one it opens its ring, on another
## it selects that one.
func right_click(screen: Vector2) -> void:
	var hit := creature_at(screen)
	if _is_mine(hit):
		if hit == picked:
			open_radial(hit, hit, null, screen, "click")
		else:
			pick(hit)
		return
	if picked.is_empty():
		return
	var m := _view.to_battle(screen)
	# The whole selection (sw-l1su.90): each attacks the foe or moves there.
	var who: Array = Array(selection) if not selection.is_empty() else [picked]
	for k: String in who:
		if hit.is_empty():
			command(k, {"order": {"type": ArenaMatch.MOVE, "x": roundi(m.x), "y": roundi(m.y)}})
		else:
			command(k, {"order": {"type": ArenaMatch.ATTACK, "target": hit}})


## A right-drag from own creature `from` released at `screen` (sw-l1su.102):
## attack the foe, guard the ally or move to the ground there (ArenaPlan
## .drag_act); released back on itself, its ring opens.
func drag_release(from: String, screen: Vector2) -> void:
	var hit := creature_at(screen)
	var act := _orders().drag_act(from, hit, _view.to_battle(screen))
	if act.is_empty():
		open_radial(from, from, null, screen, "click")
		return
	if picked != from:
		pick(from)
	command(from, act)


## The right button held past HOLD_S (or dragged): the radial for what is
## under the press, picked on release. On a right-drag from an own creature
## the pause opens the ring of what is under the pointer now, for it.
func _on_hold() -> void:
	if not _right_down or _radial.is_open() or not can_command():
		return
	if not _right_from.is_empty() and hover is Vector2:
		var at: Vector2 = hover
		var over := creature_at(at)
		if picked != _right_from:
			pick(_right_from)
		open_radial(_right_from, over, _view.to_battle(at) if over.is_empty() else null, at, "hold")
		return
	var hit := creature_at(_right_at)
	var who := picked
	if _is_mine(hit) and (who.is_empty() or hit == who):
		who = hit
		if picked != hit:
			pick(hit)
	if who.is_empty():
		return
	open_radial(who, hit, _view.to_battle(_right_at) if hit.is_empty() else null, _right_at, "hold")


## The selection ring, the aim's valid targets and the hint on the layer.
func _show_command() -> void:
	if _layer == null:
		return
	if arena != null and not picked.is_empty() and not arena.creature(picked)["on_field"]:
		picked = ""
		aiming = {}
	if _radial != null and not can_command():
		_radial.close()
		aiming = {}
	var cmd := {}
	if arena != null and not picked.is_empty() and can_command():
		cmd["picked"] = arena.pos(picked)
		var targets := []
		if not aiming.is_empty():
			var kind := String(aiming["kind"])
			var aim := String(aiming.get("aim", "foe"))
			for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
				for c: Dictionary in arena.lineup(p):
					if not c["on_field"]:
						continue
					var mine := p == ArenaMatch.HUMAN
					var ok: bool = (kind == "attack" and not mine) or (kind == "guard" and mine and c["key"] != picked) \
						or (kind == "ability" and ((aim == "foe" and not mine) or (aim == "ally" and mine))) \
						or (kind == "maneuver" and c["key"] != picked)
					if ok:
						targets.append(arena.pos(String(c["key"])))
			cmd["aim"] = String(aiming.get("kind", ""))
			if kind == "ability":
				cmd.merge(targeting(picked, String(aiming.get("id", ""))))
		cmd["targets"] = targets
	_layer.show_command(cmd)


## What an ability aim shows before it is committed (sw-l1su.37): {"range"
## (m, -1 none: its reach from the creature), "radius" (m, its area round
## the aim point), "line_m" (m, a wall's length; 0 none), "affects" ("foes",
## "allies", "all"), "units": [{"at" m, "mine"}] every creature on the field
## (the layer marks those inside the area under the pointer)}.
func targeting(key: String, id: String) -> Dictionary:
	var info := arena.moves().ability(key, id) if arena != null else {}
	if info.is_empty():
		return {}
	var line := 0.0
	if templates.has(id):
		var bundle := String(templates.values_of(id).get("bundle", ""))
		for e: Dictionary in (templates.values_of(bundle).get("effects", []) if templates.has(bundle) else []):
			if String(e.get("shape", "")) == "line":
				line = float(e.get("length", 0))
	var aim := String(info["aim"])
	var units := []
	# Only creatures the player sees (fog).
	var seen := {}
	for sq: Dictionary in observed().get("squads", []):
		seen[int(sq["id"])] = true
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in arena.lineup(p):
			if c["on_field"] and seen.has(int(arena.run.sids.get(c["key"], -1))):
				units.append({"at": arena.pos(String(c["key"])), "mine": p == ArenaMatch.HUMAN})
	return {"range": float(info["range"]), "radius": float(info["radius"]), "line_m": line, "units": units,
		"affects": "allies" if aim == "ally" else ("foes" if aim == "foe" else "all")}


# --- what lasts (sw-l1su.88) --------------------------------------------------

## What lasts on the battlefield now (sw-l1su.88, .94): the battle view
## draws it for every battle (ContextView.ongoing_items, OngoingMarks); this
## reads it back: {"effects": [...], "ground": [...]}. `frame` (>= 0) shows
## that frame of the turn being played back first.
func ongoing_view(frame: int = -1) -> Dictionary:
	if frame >= 0 and not _rec.is_empty():
		_view.show_playback_frame(_rec, frame, _named(arena.observe(view, frame)))
		var out := _view.ongoing_items()
		_show_view()
		return out
	return _view.ongoing_items()


# --- selection, the view and the card (sw-l1su.89, .90) ----------------------

var _glossary: Glossary
## The creature the card shows when no own creature is picked (a foe clicked).
var inspected: String = ""
## The coming turn's forecast and the deploy arcs, as the battle view draws
## them (ForecastMarks format; ContextView "deploy" with arc areas and
## landing pins; sw-l1su.96). {} none.
var forecast_marks: Dictionary = {}
var deploy_marks: Dictionary = {}


## The battlefield as the player sees it (sw-l1su.90): the HUMAN side's
## observation (fog as in any battle), the selected creatures ringed with
## their weapon range and sight and the fire cues, as the war room draws them.
func _show_view() -> void:
	if arena == null or _view == null:
		return
	var sids := []
	for k: String in selection:
		if arena.run.sids.has(k):
			sids.append(int(arena.run.sids[k]))
	var overlay := {"terrain": arena.state().rules, "selected": sids,
		"inspected": int(arena.run.sids[inspected]) if arena.run.sids.has(inspected) else -1,
		"forecast": forecast_marks, "deploy": deploy_marks}
	_view.show_battle(observed(), overlay)


## What the shown view knows of the match: now, or while a turn plays out at
## the moment shown (sw-45su.5). Squads are named so two of the same creature
## are told apart (sw-l1su.92).
func observed() -> Dictionary:
	return _named(arena.observe(view, play_frame()))


## The playback frame shown, -1 while nothing plays.
func play_frame() -> int:
	if not playing or _rec.is_empty():
		return -1
	return RelationTip.frame_at(_rec, play_pos / maxf(float(arena.run.frame_turn.size() - 1), 1.0))


## A copy of observation `obs` with the creatures' display names.
func _named(obs: Dictionary) -> Dictionary:
	var key_of := {}
	for k: String in arena.run.sids:
		key_of[int(arena.run.sids[k])] = k
	var out := obs.duplicate()
	out["squads"] = (obs.get("squads", []) as Array).map(func(sq: Dictionary) -> Dictionary:
		var d := sq.duplicate()
		if key_of.has(int(sq["id"])):
			d["name"] = display_name(String(key_of[int(sq["id"])]))
		return d)
	return out


## Shows the battle through another perspective: the moment, the camera and
## the selection stay. Refused while the match runs (ArenaMatch.may_view).
func view_as(to: Perspective) -> void:
	if arena == null or not arena.may_view(to):
		return
	view = to
	_view_pick.show_view(to)
	_card_frame = -1
	if not _rec.is_empty():
		_rec = arena.watch(view)
	if playing:
		_process(0.0)
	else:
		_show_view()
		_refresh_card()


## A creature's name for the screen (sw-l1su.92): its kind's name, with a
## mark when the same kind is fielded more than once: "(foe)" on the
## opponent's when both sides have it, and a number for copies on one side.
func display_name(key: String) -> String:
	if arena == null:
		return key
	var c := arena.creature(key)
	var id := String(c["creature"])
	var base := _name(id)
	var mine := int(c["player"]) == ArenaMatch.HUMAN
	var same_side := []
	var other_side := false
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for o: Dictionary in arena.lineup(p):
			if String(o["creature"]) != id:
				continue
			if int(o["player"]) == int(c["player"]):
				same_side.append(String(o["key"]))
			else:
				other_side = true
	var out := base
	if same_side.size() > 1:
		out += " %d" % (same_side.find(key) + 1)
	if other_side and not mine:
		out += " (foe)"
	return out


## Selects own creatures `keys` (sw-l1su.90): `add` keeps the selection,
## `toggle` flips each. The last becomes the picked one.
func select_keys(keys: Array, add: bool = false, toggle: bool = false) -> void:
	var next := PackedStringArray() if not (add or toggle) else selection.duplicate()
	for k: String in keys:
		if not _is_mine(k) or not arena.creature(k)["on_field"]:
			continue
		if toggle and next.has(k):
			next.remove_at(next.find(k))
		elif not next.has(k):
			next.append(k)
	selection = next
	picked = selection[selection.size() - 1] if not selection.is_empty() else ""
	if not picked.is_empty():
		inspected = ""
	aiming = {}
	_after_selection()


func _after_selection() -> void:
	_show_view()
	_show_command()
	_refresh_card()


## A left click the view passed on (no drag): select or inspect what is under it.
func _on_battle_pressed(at: Vector2, button: int, shift: bool, ctrl: bool, _alt: bool, _double: bool) -> void:
	if button != MOUSE_BUTTON_LEFT or not can_command() or not placing.is_empty():
		return
	var screen := _view.to_view(at)
	if shift or ctrl:
		var hit := creature_at(screen)
		if _is_mine(hit):
			select_keys([hit], shift, ctrl)
		return
	left_click(screen)


## A drag box on the battlefield (metres): selects the own creatures in it.
func _on_battle_box(rect: Rect2, add: bool) -> void:
	if not can_command() or not placing.is_empty():
		return
	var keys := []
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if c["on_field"] and rect.has_point(arena.pos(String(c["key"]))):
			keys.append(String(c["key"]))
	if keys.is_empty() and not add:
		select_keys([])
		return
	select_keys(keys, add)
	if selection.size() > 1:
		_notes.text = ("%d creatures selected. Right-click a foe to have them all attack it, or the ground to move them; "
			+ "click one to give it its own orders.") % selection.size()


## The card of the picked creature, else of the inspected foe (the war
## room's BattlePanel: strength, pools, order, weapons, effects).
func _refresh_card() -> void:
	if _squad_panel == null or arena == null or not visible:
		return
	var key := picked if not picked.is_empty() else inspected
	# Its frame shows only while a creature is picked or inspected.
	_squad_panel.visible = not key.is_empty()
	if key.is_empty():
		_refit_frames()
		return
	var obs := observed()
	obs.erase("scores")  # the arena keeps no influence or value score
	obs.erase("zones")
	var squad := {}
	var insp := {}
	var sid := int(arena.run.sids.get(key, -1))
	for sq: Dictionary in obs.get("squads", []):
		if int(sq["id"]) == sid:
			squad = sq
	if not squad.is_empty():
		insp = arena.inspect(view, key, play_frame())
		if playing:
			insp = SquadCard.tally(_rec, play_frame(), insp)
	if _glossary == null:
		_glossary = Glossary.from_templates(templates)
	var names := {}
	var r := arena.state().rules
	for wid: String in r.weapon_index:
		names[wid] = String(templates.values_of(wid).get("name", wid)) if templates.has(wid) else wid
	_squad_panel.show_battle(display_name(key) if not key.is_empty() else "Creature Arena", obs, squad, insp,
		view.player, r.tps, false, {"rules": r, "weapon_names": names, "glossary": _glossary})
	_refit_frames()


# --- ground under the creatures (sw-l1su.92) -----------------------------------

var _feature_names: Dictionary = {}


## The ground under creature `key`: its feature (placed terrain included)
## and, on raised ground, its level: "Mud", "Open ground · L2".
func ground_tag(key: String) -> String:
	if arena == null or not arena.creature(key)["on_field"]:
		return ""
	if _feature_names.is_empty():
		_feature_names = TerrainText.names_of(templates)
	var st := arena.state()
	var m := arena.pos(key)
	var cx := clampi(int(floor(m.x)), 0, st.rules.width - 1)
	var cy := clampi(int(floor(m.y)), 0, st.rules.height - 1)
	var cell := cy * st.rules.width + cx
	return TerrainText.cell_tag(st.rules, st.effective_feature(cell), cell, _feature_names)


## Whether the player sees creature `key` now (own, or a foe in sight).
func _sees(key: String) -> bool:
	if _is_mine(key):
		return true
	var st := arena.state()
	if _seen_at != [st, st.tick]:
		_seen_at = [st, st.tick]
		_seen = {}
		for sq: Dictionary in BattleSession.observe_state(st, ArenaMatch.HUMAN).get("squads", []):
			_seen[int(sq["id"])] = true
	return _seen.has(int(arena.run.sids.get(key, -1)))


var _seen_at: Array = []
var _seen: Dictionary = {}


## The ground tags beside every creature the player sees, while planning.
func _show_grounds() -> void:
	if _layer == null:
		return
	var list := []
	if not playing and arena != null and not arena.is_over():
		for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
			for c: Dictionary in arena.lineup(p):
				var key := String(c["key"])
				if c["on_field"] and _sees(key):
					list.append({"pos": arena.pos(key), "text": ground_tag(key)})
	_layer.show_grounds(list)
