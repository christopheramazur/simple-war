class_name CreatureArena
extends Control
## Creature Arena, the playable mode (sw-l1su.52). Three steps on one screen:
##
## 1. Recruit: a recruit window. The roster of creatures on the left (each
##    card animated); the chosen creature's big portrait on the right, cycling
##    idle, move and attack and turnable through its eight facings, with its
##    element, HP, Value, description and moves; Recruit adds it to the lineup
##    strip at the bottom (up to the format's `brought`; the first `active`
##    start on the field, slot 1 is the lead). Pick a format and start.
## 2. Battle: the battle view plays each turn. The player gives each creature
##    on the field an order (fight freely, attack one foe, advance, fall back,
##    take the high ground, guard an ally, hold), may order its active ability
##    used (on a foe, an ally or itself; energy and cooldown permitting), can
##    give everyone one order at once, and makes at most one switch from the
##    bench, then Fight turn. The AI handler answers
##    (ArenaMatch). Both lineups show HP and who is on the field.
## 3. End: who won and why; rematch, a new lineup, or the menu.
##
## Presentation only: ArenaMatch owns the match; this keeps what is shown and
## the player's choices for the next turn. Runs standalone (F6).

## The lineup changed (recruit step): creature IDs in roster order.
signal lineup_changed(lineup: PackedStringArray)
## A turn finished playing in the view.
signal turn_shown(turn: int)

const MAX_LINEUP := 6
## Playback speed, battle ticks per second shown.
const PLAY_TPS: float = 20.0

@export_file("*.tscn") var menu_scene: String = ""

var templates: TemplateTable
var art: ArtSet
## Creature IDs on offer, and the one in the detail panel.
var roster: PackedStringArray = PackedStringArray()
var selected: String = ""
## The player's lineup, creature IDs in roster order.
var lineup: PackedStringArray = PackedStringArray()
var format_id: String = "format_2v2"
var seed_value: int = 1
var arena: ArenaMatch
## Planning: squad key -> {"type", "target", "ability": {"target"} or absent};
## the switch {"slot", "in"} or {}.
var plan: Dictionary = {}
var plan_switch: Dictionary = {}
## Who fills each field slot a faint emptied: slot -> bench key.
var plan_fills: Dictionary = {}
## Playback of the latest turn: frame position (float) and the last frame.
var playing: bool = false
var play_pos: float = 0.0

var _recruit: Control
var _battle: Control
var _end: Control
var _cards: Dictionary = {}
var _big: CreaturePortrait
var _detail_name: Label
var _detail_line: Label
var _detail_text: Label
var _moves: VBoxContainer
var _facing_label: Label
var _recruit_button: Button
var _strip: HBoxContainer
var _strip_note: Label
var _format_pick: OptionButton
var _start: Button
var _view: ContextView
var _rec: Dictionary = {}
var _turn_label: Label
var _mine_box: VBoxContainer
var _theirs_box: VBoxContainer
var _plan_box: VBoxContainer
var _notes: Label
var _fight: Button
var _end_title: Label
var _end_line: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.ensure(get_window())
	var l := ArenaMatch.loader()
	templates = l.templates
	art = BehaviourWorkshop.art_for(ArenaMatch.PACKAGE)
	roster = ArenaMatch.roster()
	seed_value = int(Time.get_unix_time_from_system()) % 100000
	var bg := UiTheme.backdrop("ScreenBackgroundPanel")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_recruit = _build_recruit()
	_battle = _build_battle()
	_end = _build_end()
	for c: Control in [_recruit, _battle, _end]:
		add_child(c)
	show_recruit()
	if not roster.is_empty():
		select(roster[0])


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action("ui_cancel"):
		if _battle.visible and _end.visible:
			show_recruit()
		elif _recruit.visible:
			back_to_menu()
		get_viewport().set_input_as_handled()


func back_to_menu() -> void:
	if not menu_scene.is_empty():
		get_tree().change_scene_to_file.call_deferred(menu_scene)


func _name(id: String) -> String:
	return String(templates.values_of(id).get("name", id)) if templates.has(id) else id


func _active() -> int:
	return int(templates.values_of(format_id).get("active", 1)) if templates.has(format_id) else 1


func _brought() -> int:
	return mini(int(templates.values_of(format_id).get("brought", MAX_LINEUP)), MAX_LINEUP) if templates.has(format_id) else MAX_LINEUP


# --- recruit -------------------------------------------------------------------

func _build_recruit() -> Control:
	var col := VBoxContainer.new()
	col.name = "Recruit"
	col.theme_type_variation = &"CardGap"
	var framed := ToolUi.margin(col)
	framed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var head := HBoxContainer.new()
	col.add_child(head)
	if not menu_scene.is_empty():
		var back := Button.new()
		back.name = "Menu"
		back.text = tr("menu.back_to_menu")
		back.pressed.connect(back_to_menu)
		head.add_child(back)
	var title := UiTheme.label("Creature Arena: recruit your lineup", "HeadingLabel")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.theme_type_variation = &"CardGap"
	col.add_child(body)
	# The roster: one card per creature.
	var left := PanelContainer.new()
	left.theme_type_variation = &"SideColumnPanel"
	left.custom_minimum_size = Vector2(250, 0)
	body.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	var grid := GridContainer.new()
	grid.name = "Roster"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for id in roster:
		var card := _roster_card(id)
		grid.add_child(card)
		_cards[id] = card
	# The detail panel: the recruit window proper.
	var right := PanelContainer.new()
	right.theme_type_variation = &"FramePanel"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	var detail := HBoxContainer.new()
	detail.theme_type_variation = &"CardGap"
	right.add_child(detail)
	var stage := VBoxContainer.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_stretch_ratio = 0.8
	detail.add_child(stage)
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"PipFramePanel"
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_child(frame)
	_big = CreaturePortrait.new()
	_big.name = "Portrait"
	_big.custom_minimum_size = Vector2(200, 150)
	_big.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_big.cycle = true
	frame.add_child(_big)
	var turn := HBoxContainer.new()
	turn.alignment = BoxContainer.ALIGNMENT_CENTER
	stage.add_child(turn)
	turn.add_child(_small_button("◀", "Turn it left", func() -> void: _turn_big(1)))
	_facing_label = UiTheme.label("", "SmallDimLabel")
	_facing_label.custom_minimum_size = Vector2(96, 0)
	_facing_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn.add_child(_facing_label)
	turn.add_child(_small_button("▶", "Turn it right", func() -> void: _turn_big(-1)))
	var anims := HBoxContainer.new()
	anims.alignment = BoxContainer.ALIGNMENT_CENTER
	stage.add_child(anims)
	for a: String in ["cycle", ArtSprite.IDLE, ArtSprite.MOVE, ArtSprite.ATTACK]:
		var b := _small_button(a.capitalize(), "Play %s" % ("every animation in turn" if a == "cycle" else "the %s animation" % a),
			func() -> void: _play_big(a))
		b.name = "Anim" + a.capitalize()
		anims.add_child(b)
	var info_scroll := ScrollContainer.new()
	info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_child(info_scroll)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info_scroll.add_child(info)
	_detail_name = UiTheme.label("", "TitleLabel")
	info.add_child(_detail_name)
	_detail_line = UiTheme.label("", "AccentLabel")
	info.add_child(_detail_line)
	_detail_text = UiTheme.label("", "DimLabel", true)
	info.add_child(_detail_text)
	info.add_child(UiTheme.label("Moves", "SubheadLabel"))
	_moves = VBoxContainer.new()
	_moves.name = "Moves"
	_moves.theme_type_variation = &"TightGap"
	info.add_child(_moves)
	_recruit_button = Button.new()
	_recruit_button.name = "RecruitButton"
	_recruit_button.text = "Recruit"
	_recruit_button.tooltip_text = "Add this creature to your lineup"
	_recruit_button.pressed.connect(func() -> void: recruit(selected))
	stage.add_child(_recruit_button)
	# The lineup strip and the start.
	var bottom := PanelContainer.new()
	bottom.theme_type_variation = &"TopBarPanel"
	col.add_child(bottom)
	var row := HBoxContainer.new()
	row.theme_type_variation = &"CardGap"
	bottom.add_child(row)
	var strip_col := VBoxContainer.new()
	strip_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(strip_col)
	_strip_note = UiTheme.label("", "SmallDimLabel", true)
	strip_col.add_child(_strip_note)
	var strip_scroll := ScrollContainer.new()
	strip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_col.add_child(strip_scroll)
	_strip = HBoxContainer.new()
	_strip.name = "Lineup"
	strip_scroll.add_child(_strip)
	var go := VBoxContainer.new()
	go.custom_minimum_size = Vector2(150, 0)
	row.add_child(go)
	_format_pick = OptionButton.new()
	_format_pick.name = "Format"
	_format_pick.tooltip_text = "The format: how many creatures fight at once; the rest wait on the bench"
	for f: Dictionary in ArenaMatch.formats():
		_format_pick.add_item("%s (%d)" % [f["name"], f["active"]])
		_format_pick.set_item_metadata(_format_pick.item_count - 1, f["id"])
		if f["id"] == format_id:
			_format_pick.select(_format_pick.item_count - 1)
	_format_pick.item_selected.connect(func(i: int) -> void: set_format(String(_format_pick.get_item_metadata(i))))
	go.add_child(_format_pick)
	var random := Button.new()
	random.name = "RandomLineup"
	random.text = "Random lineup"
	random.pressed.connect(random_lineup)
	go.add_child(random)
	_start = Button.new()
	_start.name = "Start"
	_start.text = "Start battle"
	_start.pressed.connect(start_battle)
	go.add_child(_start)
	return framed


func _small_button(text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(on_press)
	return b


func _roster_card(id: String) -> Control:
	var b := Button.new()
	b.name = "Card_" + id
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(112, 142)
	b.tooltip_text = "%s: show it on the right (double-click to recruit)" % _name(id)
	b.pressed.connect(func() -> void: select(id))
	b.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.double_click and e.button_index == MOUSE_BUTTON_LEFT:
			recruit(id))
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 4
	col.offset_right = -4
	col.offset_top = 4
	col.offset_bottom = -4
	b.add_child(col)
	var p := CreaturePortrait.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(100, 72)
	p.show_creature(id, art, templates)
	col.add_child(p)
	var v := templates.values_of(id)
	var n := UiTheme.label(_name(id), "CardHeadLabel")
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(n)
	var line := UiTheme.label("%s · HP %d" % [_element_name(String(v.get("element", ""))), int(v.get("hp", 0))], "SmallDimLabel")
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(line)
	var role := UiTheme.label(String(v.get("role", "")).capitalize(), "CaptionDimLabel")
	role.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(role)
	for c: Control in [n, line, role]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _element_name(e: String) -> String:
	return String(templates.values_of(e).get("name", e.capitalize())) if templates.has(e) else e.capitalize()


## Shows `id` in the recruit window's detail panel.
func select(id: String) -> void:
	if not templates.has(id):
		return
	selected = id
	for k: String in _cards:
		(_cards[k] as Button).set_pressed_no_signal(k == id)
	var v := templates.values_of(id)
	_big.show_creature(id, art, templates)
	_turn_big(0)
	_detail_name.text = _name(id)
	var e := String(v.get("element", ""))
	_detail_line.text = "%s   ·   %s   ·   HP %d   ·   Value %d" % [_element_name(e), String(v.get("role", "")).capitalize(),
		int(v.get("hp", 0)), int(v.get("value", 0))]
	_detail_line.add_theme_color_override("font_color", CreaturePortrait.element_color(e).lightened(0.25))
	var desc := String(v.get("text", ""))
	if templates.has(e):
		desc += "\n%s" % String(templates.values_of(e).get("description", ""))
	if art.sprite(id) == null:
		desc += "\n(No art yet: it shows as a disc.)"
	_detail_text.text = desc
	for c in _moves.get_children():
		_moves.remove_child(c)
		c.queue_free()
	for mid: String in v.get("moves", []):
		if not templates.has(mid):
			continue
		var m := templates.values_of(mid)
		var bits := PackedStringArray([_element_name(String(m.get("element", "")))])
		if String(m.get("class", "")) == "support":
			bits.append("support")
		else:
			bits.append("power %d" % int(m.get("power", 0)))
		bits.append("%d%% accuracy" % (int(m.get("accuracy_pm", 1000)) / 10))
		bits.append("self or an ally" if int(m.get("range_m", 0)) == 0 else "range %d m" % int(m.get("range_m", 0)))
		for pool: String in (m.get("costs", {}) as Dictionary):
			bits.append("%s %s" % [m["costs"][pool], String(templates.values_of(pool).get("name", pool)) if templates.has(pool) else pool])
		if int(m.get("cooldown_turns", 0)) > 0:
			bits.append("cooldown %d" % int(m["cooldown_turns"]))
		var mname := UiTheme.label(String(m.get("name", mid)), "SmallAccentLabel")
		mname.tooltip_text = String(m.get("text", ""))
		mname.mouse_filter = Control.MOUSE_FILTER_PASS
		_moves.add_child(mname)
		_moves.add_child(UiTheme.label(" · ".join(bits), "SmallDimLabel", true))
	for aid: String in v.get("abilities", []):
		if not templates.has(aid):
			continue
		var av := templates.values_of(aid)
		var act: Dictionary = av.get("activation", {})
		var abits := PackedStringArray(["active ability"])
		for pool: String in (act.get("costs", {}) as Dictionary):
			abits.append("%s %s" % [act["costs"][pool], String(templates.values_of(pool).get("name", pool)) if templates.has(pool) else pool])
		if act.has("range"):
			abits.append("range %d m" % int(act["range"]))
		if float(act.get("cooldown_s", 0)) > 0.0:
			abits.append("ready again in %s s" % str(act["cooldown_s"]))
		var aname := UiTheme.label("Active ability: %s" % String(av.get("name", aid)), "SmallAccentLabel")
		aname.name = "Ability_" + aid
		_moves.add_child(aname)
		_moves.add_child(UiTheme.label(String(av.get("text", "")), "SmallDimLabel", true))
		_moves.add_child(UiTheme.label(" · ".join(abits.slice(1)), "SmallDimLabel", true))
	_refresh_recruit()


func _turn_big(step: int) -> void:
	_big.facing = posmod(_big.facing + step, ArtSprite.DIRS.size())
	_facing_label.text = "facing %s" % ArtSprite.DIRS[_big.facing]
	_big.queue_redraw()


func _play_big(anim: String) -> void:
	_big.cycle = anim == "cycle"
	if not _big.cycle:
		_big.anim = anim


## Adds `id` to the end of the lineup (refused when it is full).
func recruit(id: String) -> bool:
	if not templates.has(id) or lineup.size() >= _brought():
		return false
	lineup.append(id)
	_refresh_recruit()
	lineup_changed.emit(lineup)
	return true


## Takes the creature at `index` out of the lineup.
func dismiss(index: int) -> void:
	if index < 0 or index >= lineup.size():
		return
	lineup.remove_at(index)
	_refresh_recruit()
	lineup_changed.emit(lineup)


## Moves the creature at `index` one place earlier (toward the lead).
func move_earlier(index: int) -> void:
	if index <= 0 or index >= lineup.size():
		return
	var id := lineup[index]
	lineup[index] = lineup[index - 1]
	lineup[index - 1] = id
	_refresh_recruit()
	lineup_changed.emit(lineup)


func random_lineup() -> void:
	lineup = ArenaMatch.ai_team(roster, _brought(), seed_value + lineup.size() * 31 + 7)
	seed_value += 1
	_refresh_recruit()
	lineup_changed.emit(lineup)


func set_format(id: String) -> void:
	if not templates.has(id):
		return
	format_id = id
	while lineup.size() > _brought():
		lineup.remove_at(lineup.size() - 1)
	_refresh_recruit()


func _refresh_recruit() -> void:
	if _strip == null:
		return
	for c in _strip.get_children():
		c.queue_free()
	var active := _active()
	for i in _brought():
		_strip.add_child(_lineup_slot(i, active))
	var need := active - lineup.size()
	_strip_note.text = "Lineup %d/%d · the first %d start on the field (slot 1 leads), the rest wait on the bench%s" % [
		lineup.size(), _brought(), active, "" if need <= 0 else " · recruit %d more to start" % need]
	_start.disabled = need > 0
	_start.tooltip_text = "Fight an AI handler with this lineup" if need <= 0 else "Recruit at least %d creature(s)" % active
	_recruit_button.disabled = lineup.size() >= _brought() or selected.is_empty()
	_recruit_button.text = "Recruit %s" % _name(selected) if not selected.is_empty() else "Recruit"
	if lineup.size() >= _brought():
		_recruit_button.tooltip_text = "The lineup is full: take one out first"


func _lineup_slot(i: int, active: int) -> Control:
	var box := VBoxContainer.new()
	box.name = "Slot%d" % (i + 1)
	box.custom_minimum_size = Vector2(84, 0)
	var tag := "Lead" if i == 0 else ("Field %d" % (i + 1) if i < active else "Bench")
	var head := UiTheme.label(tag, "SmallAccentLabel" if i < active else "SmallDimLabel")
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var p := CreaturePortrait.new()
	p.custom_minimum_size = Vector2(84, 52)
	p.pedestal = i < lineup.size()
	box.add_child(p)
	if i >= lineup.size():
		p.initial = ""
		p.element = ""
		p.dimmed = true
		box.add_child(UiTheme.label("empty", "SmallDimLabel"))
		return box
	p.show_creature(lineup[i], art, templates)
	var n := UiTheme.label(_name(lineup[i]), "SmallLabel")
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(n)
	var acts := HBoxContainer.new()
	acts.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(acts)
	if i > 0:
		var up := _small_button("◀", "Move it one place earlier", func() -> void: move_earlier(i))
		up.name = "Earlier"
		acts.add_child(up)
	var out := _small_button("✕", "Take it out of the lineup", func() -> void: dismiss(i))
	out.name = "Dismiss"
	acts.add_child(out)
	return box


func show_recruit() -> void:
	playing = false
	_recruit.visible = true
	_battle.visible = false
	_end.visible = false
	_refresh_recruit()


# --- battle --------------------------------------------------------------------

## Starts a match: this lineup against an AI lineup of the same size.
func start_battle() -> bool:
	if lineup.size() < _active():
		return false
	var theirs := ArenaMatch.ai_team(roster, lineup.size(), seed_value)
	arena = ArenaMatch.create(format_id, lineup, theirs, seed_value)
	if not arena.start():
		_strip_note.text = "Could not start: %s" % arena.error
		return false
	_recruit.visible = false
	_end.visible = false
	_battle.visible = true
	plan = {}
	plan_switch = {}
	plan_fills = {}
	_rec = {}
	_view.terrain_colors = ContextView.feature_colors(templates)
	_view.show_battle(BattleSession.observe_state(arena.state(), 0), {"terrain": arena.run.rules})
	_notes.text = "Your lineup (west) against the AI's (east). Give orders, then Fight turn."
	_refresh_battle()
	return true


func _build_battle() -> Control:
	var col := VBoxContainer.new()
	col.name = "Battle"
	var framed := ToolUi.margin(col)
	framed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var top := HBoxContainer.new()
	col.add_child(top)
	var leave := _small_button("Leave", "Forfeit and go back to the recruit window", forfeit)
	leave.name = "Leave"
	top.add_child(leave)
	_turn_label = UiTheme.label("", "SubheadLabel")
	_turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_turn_label)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.theme_type_variation = &"CardGap"
	col.add_child(body)
	# The lineup and the orders scroll; Fight turn stays below them, always
	# in reach (the orders grew with abilities and the Everyone order).
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(340, 0)
	body.add_child(side)
	var scroll := ScrollContainer.new()
	scroll.name = "PlanScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(left)
	left.add_child(UiTheme.label("Your lineup", "CardHeadLabel"))
	_mine_box = VBoxContainer.new()
	_mine_box.name = "Mine"
	left.add_child(_mine_box)
	left.add_child(UiTheme.label("Orders for the next turn", "CardHeadLabel"))
	_plan_box = VBoxContainer.new()
	_plan_box.name = "Plan"
	left.add_child(_plan_box)
	_fight = Button.new()
	_fight.name = "Fight"
	_fight.text = "Fight turn"
	_fight.pressed.connect(fight_turn)
	side.add_child(_fight)
	_view = ContextView.new()
	_view.name = "View"
	_view.art = BehaviourWorkshop.art_for(ArenaMatch.PACKAGE)
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.title = "Creature Arena"
	body.add_child(_view)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(230, 0)
	body.add_child(right)
	right.add_child(UiTheme.label("Opponent", "CardHeadLabel"))
	_theirs_box = VBoxContainer.new()
	_theirs_box.name = "Theirs"
	right.add_child(_theirs_box)
	_notes = UiTheme.label("", "SmallDimLabel", true)
	_notes.custom_minimum_size = Vector2(220, 0)
	right.add_child(_notes)
	return framed


## One lineup row in battle: portrait, name, HP bar, where it is.
func _battle_card(c: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var p := CreaturePortrait.new()
	p.custom_minimum_size = Vector2(56, 44)
	p.pedestal = false
	p.facing = 3 if int(c["player"]) == ArenaMatch.HUMAN else 1
	p.show_creature(c["creature"], art, templates)
	p.dimmed = c["fainted"]
	p.anim = ArtSprite.IDLE
	row.add_child(p)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var where := "fainted" if c["fainted"] else ("slot %d" % int(c["slot"]) if c["on_field"] else "bench")
	col.add_child(UiTheme.label("%s · %s" % [_name(c["creature"]), where], "SmallLabel" if not c["fainted"] else "SmallDimLabel"))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(140, 8)
	bar.max_value = int(c["hp_max"])
	bar.value = int(c["hp"])
	bar.tooltip_text = "HP %d/%d" % [int(c["hp"]), int(c["hp_max"])]
	var fill := StyleBoxFlat.new()
	var frac := float(c["hp"]) / maxf(float(c["hp_max"]), 1.0)
	fill.bg_color = Color("74d18a") if frac > 0.5 else (Color("f2c14e") if frac > 0.25 else Color("e5534b"))
	bar.add_theme_stylebox_override("fill", fill)
	col.add_child(bar)
	col.add_child(UiTheme.label("HP %d/%d" % [int(c["hp"]), int(c["hp_max"])], "CaptionDimLabel"))
	var ab := arena.ability(c["key"]) if c["on_field"] else {}
	if not ab.is_empty():
		var line := UiTheme.label("%s: %s" % [ab["name"], "ready" if ab["ready"] else String(ab["why"])], "CaptionDimLabel")
		line.tooltip_text = String(ab["text"])
		line.mouse_filter = Control.MOUSE_FILTER_PASS
		col.add_child(line)
	return row


func _refresh_battle() -> void:
	if arena == null:
		return
	_turn_label.text = "Turn %d of %d · %s" % [arena.turn + 1 if not arena.is_over() else arena.turn, arena.turn_limit,
		String(templates.values_of(format_id).get("name", format_id))]
	for box: VBoxContainer in [_mine_box, _theirs_box]:
		for c in box.get_children():
			c.queue_free()
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		_mine_box.add_child(_battle_card(c))
	for c: Dictionary in arena.lineup(ArenaMatch.AI):
		_theirs_box.add_child(_battle_card(c))
	_fill_plan()
	_fight.disabled = playing or arena.is_over()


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
	var energy := UiTheme.label("Energy %d · abilities spend it (cost in brackets)" % arena.energy(ArenaMatch.HUMAN), "SmallAccentLabel")
	energy.tooltip_text = "The side's shared energy: 6 at the start, +3 each turn from turn 2, up to 10"
	energy.mouse_filter = Control.MOUSE_FILTER_PASS
	energy.name = "Energy"
	_plan_box.add_child(energy)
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
	for c: Dictionary in field:
		_plan_box.add_child(_order_pick(c, foes, field))
		var ab := _ability_pick(c, foes, field)
		if ab != null:
			_plan_box.add_child(ab)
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
		_plan_box.add_child(fill)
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
		if sw_opts[i] == plan_switch:
			sw.select(i)
	sw.disabled = sw_opts.size() == 1
	sw.item_selected.connect(func(i: int) -> void: plan_switch = sw_opts[i])
	_plan_box.add_child(sw)


## Gives every creature on the field order `o`, keeping its ability choice.
func order_everyone(o: Dictionary) -> void:
	if arena == null:
		return
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if not c["on_field"]:
			continue
		var now: Dictionary = plan.get(c["key"], {})
		var next := o.duplicate()
		if now.has("ability"):
			next["ability"] = now["ability"]
		plan[c["key"]] = next
	_fill_plan()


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
	now.erase("ability")
	for i in opts.size():
		if opts[i] == now:
			pick.select(i)
	var key: String = c["key"]
	pick.item_selected.connect(func(i: int) -> void:
		var next: Dictionary = opts[i].duplicate()
		var was: Dictionary = plan.get(key, {})
		if was.has("ability"):
			next["ability"] = was["ability"]
		plan[key] = next)
	return pick


## One creature's ability picker, or null when it has no active ability.
func _ability_pick(c: Dictionary, foes: Array, field: Array) -> OptionButton:
	var info := arena.ability(c["key"])
	if info.is_empty():
		return null
	var pick := _picker()
	pick.name = "Ability_" + String(c["key"])
	var aname := String(info["name"])
	pick.tooltip_text = "%s (%d energy%s)\n%s" % [aname, int(info["cost"]),
		", range %d m" % int(info["range"]) if float(info["range"]) >= 0.0 else "", info["text"]]
	var opts := [{}]
	pick.add_item("  %s: not this turn%s" % [aname, "" if info["ready"] else " (%s)" % info["why"]])
	if info["ready"]:
		match String(info["aim"]):
			"self":
				pick.add_item("  %s: use it (%d)" % [aname, int(info["cost"])])
				opts.append({"target": ""})
			"ally":
				for a: Dictionary in field:
					pick.add_item("  %s → %s (%d)" % [aname, "itself" if a["key"] == c["key"] else _name(a["creature"]), int(info["cost"])])
					opts.append({"target": a["key"]})
			_:
				for f: Dictionary in foes:
					pick.add_item("  %s → %s (%d)" % [aname, _name(f["creature"]), int(info["cost"])])
					opts.append({"target": f["key"]})
	var key: String = c["key"]
	var now: Dictionary = (plan.get(key, {}) as Dictionary).get("ability", {})
	for i in opts.size():
		if opts[i] == now:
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
	if not arena.play_turn(plan, plan_switch, plan_fills):
		_notes.text = "That turn could not be played: %s" % arena.error
		return false
	plan_switch = {}
	plan_fills = {}
	# Orders stand until changed; an ability use is for one turn only. Drop
	# the orders of creatures no longer on the field.
	for k: String in plan.keys():
		if not arena.creature(k)["on_field"]:
			plan.erase(k)
		else:
			(plan[k] as Dictionary).erase("ability")
	_rec = arena.run.playback()
	play_pos = float(arena.turn_start_frame(arena.turn))
	playing = true
	var lines := PackedStringArray(["Turn %d." % arena.turn])
	lines.append_array(arena.notes)
	_notes.text = "\n".join(lines)
	_refresh_battle()
	return true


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
	_view.show_playback(_rec, play_pos / maxf(last, 1.0), BattleSession.observe_state(arena.state(), 0))
	if play_pos >= last:
		playing = false
		_view.show_battle(BattleSession.observe_state(arena.state(), 0), {"terrain": arena.run.rules})
		_refresh_battle()
		turn_shown.emit(arena.turn)
		if arena.is_over():
			show_end()


func forfeit() -> void:
	if arena != null and not arena.is_over() and arena.turn > 0:
		_notes.text = "You left the arena."
	show_recruit()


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
		seed_value += 1
		start_battle())
	again.name = "Rematch"
	acts.add_child(again)
	var other := _small_button("New lineup", "Back to the recruit window", show_recruit)
	other.name = "NewLineup"
	acts.add_child(other)
	var stay := _small_button("Look at the field", "Close this and look at the last turn", hide_end)
	stay.name = "Look"
	acts.add_child(stay)
	if not menu_scene.is_empty():
		var menu := _small_button(tr("menu.back_to_menu"), "", back_to_menu)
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
	var why := arena.result_reason()
	_end_line.text = "After %d turns%s.
Creatures standing: yours %d, theirs %d. HP left: yours %d/%d, theirs %d/%d." % [arena.turn,
		"" if why.is_empty() else " (%s)" % why.replace("_", " "), mine[0], theirs[0], mine[1], mine[2], theirs[1], theirs[2]]
	_end.visible = true
