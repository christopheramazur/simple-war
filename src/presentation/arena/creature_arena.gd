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
## Planning: squad key -> {"type", "target", "ability": {"id", "target"} or
## {"none": true} or absent};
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
## Temperament (sw-l1su.61): the recruit panel's archetype and SIMPL section;
## in battle, each creature's reading (ArenaJudgement) by squad key, its
## intent line and pool bars, and the battlefield layer.
var _temperament: VBoxContainer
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
	info.add_child(UiTheme.label("Temperament", "SubheadLabel"))
	_temperament = VBoxContainer.new()
	_temperament.name = "Temperament"
	_temperament.theme_type_variation = &"TightGap"
	info.add_child(_temperament)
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
	_fill_temperament(v)
	_refresh_recruit()


## The recruit panel's temperament section (sw-l1su.61): the archetype and
## its doctrine, the SIMPL grades and training as pips with what each grade
## means in the judgement table, the maneuver and the Legend evolution.
func _fill_temperament(v: Dictionary) -> void:
	for c in _temperament.get_children():
		_temperament.remove_child(c)
		c.queue_free()
	var arch := ArenaCreatures.archetype_of(templates, v)
	var jt := ArenaCreatures.judgement(templates)
	if arch.is_empty():
		_temperament.add_child(UiTheme.label("No archetype: it fights on the standard rules.", "SmallDimLabel", true))
		return
	var head := UiTheme.label(String(arch.get("name", "")), "SmallAccentLabel")
	head.name = "Archetype"
	_temperament.add_child(head)
	_temperament.add_child(UiTheme.label(String(arch.get("text", "")), "SmallDimLabel", true))
	var band: Array = arch.get("band_pct", [])
	var doctrine := PackedStringArray(["fights from %d-%d%% of its reach" % [int(band[0]), int(band[1])] if band.size() == 2 else "closes in"])
	doctrine.append("%s gait" % String(arch.get("gait", "steady")))
	doctrine.append("boldness %d" % int(arch.get("boldness", 50)))
	doctrine.append({"hold": "balks by holding", "withdraw": "balks by withdrawing", "press": "presses on when afraid"}.get(String(arch.get("balk", "hold")), ""))
	_temperament.add_child(UiTheme.label(" · ".join(doctrine), "SmallDimLabel", true))
	var g := ArenaCreatures.grades(v)
	var training := clampi(int(v.get("training", ArenaCreatures.MID_GRADE)), 1, 5)
	var rows := [["Stamina", int(g["stamina"]), _grade_text("stamina", int(g["stamina"]), jt)],
		["Instinct", int(g["instinct"]), _grade_text("instinct", int(g["instinct"]), jt)],
		["Morale", int(g["morale"]), _grade_text("morale", int(g["morale"]), jt)],
		["Prowess", int(g["prowess"]), _grade_text("prowess", int(g["prowess"]), jt)],
		["Training", training, _grade_text("training", training, jt)]]
	for r: Array in rows:
		var line := UiTheme.label("%s %s  %s" % [r[0], "●".repeat(r[1]) + "○".repeat(5 - r[1]), r[2]], "SmallLabel", true)
		line.name = "Grade" + String(r[0])
		_temperament.add_child(line)
	var legend := String(arch.get("legend", ""))
	var man := String(arch.get("maneuver", ""))
	if templates.has(man):
		var mv := templates.values_of(man)
		var use: String = {"dodge": "to slip incoming fire", "dash_in": "to dash into range", "dash_out": "to dash out of reach",
			"charge": "to charge home", "brace": "to brace for blows"}.get(String(arch.get("maneuver_use", "")), "")
		var ml := UiTheme.label("Maneuver: %s, %s" % [String(mv.get("name", man)), use], "SmallAccentLabel", true)
		ml.name = "Maneuver"
		_temperament.add_child(ml)
		_temperament.add_child(UiTheme.label(String(mv.get("text", "")), "SmallDimLabel", true))
	var evo := String(arch.get("evolution", ""))
	if templates.has(evo):
		var ev := templates.values_of(evo)
		var how: String = {"damage": "dealing damage", "tank": "taking hits", "support": "healing allies", "scout": "spotting foes", "sapper": "working the ground"}.get(legend, "its deeds")
		var el := UiTheme.label("Evolution: %s, when Legend surges (it grows by %s)" % [String(ev.get("name", evo)), how], "SmallAccentLabel", true)
		el.name = "Evolution"
		_temperament.add_child(el)
		_temperament.add_child(UiTheme.label(String(ev.get("text", "")), "SmallDimLabel", true))


## What grade `g` (1-5) of `stat` means in judgement table `jt`.
func _grade_text(stat: String, g: int, jt: Dictionary) -> String:
	if jt.is_empty():
		return ""
	var i := g - 1
	match stat:
		"stamina":
			return "pool %d, recovers %.1f/s" % [int(jt["stamina_capacity"][i]), float(jt["stamina_recovery_tenths"][i]) / 10.0]
		"instinct":
			return "misreads range up to ±%d%%, ±%d%% when fraying" % [int(jt["instinct_error_pct"][i]), int(jt["fray_error_pct"][i])]
		"morale":
			return "settles at %d%%" % int(jt["morale_pct"][i])
		"prowess":
			return "fire discipline %d%%" % int(jt["discipline_pct"][i])
		"training":
			var t := "nerve %+d" % int(jt["training_nerve"][i])
			if g <= ArenaJudgement.WILFUL_TRAINING:
				t += ", may go wilful"
			elif g >= ArenaJudgement.BEYOND_TRAINING:
				t += ", can go above and beyond"
			return t
	return ""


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
	placing = ""
	_rec = {}
	_view.terrain_colors = ContextView.feature_colors(templates)
	_view.show_battle(BattleSession.observe_state(arena.state(), 0), {"terrain": arena.run.rules})
	_notes.text = ("Your lineup (west) against the AI's (east). Place your first creatures inside your blue deploy arc "
		+ "if you like, give orders, then Fight turn.")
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
	_judge_toggle = CheckButton.new()
	_judge_toggle.name = "ShowJudgement"
	_judge_toggle.text = "Show judgement"
	_judge_toggle.tooltip_text = ("Show how each creature's stats fuzz its intent: the green ring is the band its archetype should "
		+ "fight from around its target, the amber rings where it will really stand from its misread distance, and the cross "
		+ "where it believes the target is. The opponent's intents show too.")
	_judge_toggle.toggled.connect(set_show_judgement)
	top.add_child(_judge_toggle)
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
	_layer = JudgementLayer.new()
	_layer.name = "Judgement"
	_layer.view = _view
	_view.add_child(_layer)
	_view.draw.connect(_layer.queue_redraw)
	_view.gui_input.connect(_on_view_input)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(230, 0)
	body.add_child(right)
	right.add_child(UiTheme.label("Opponent", "CardHeadLabel"))
	_theirs_box = VBoxContainer.new()
	_theirs_box.name = "Theirs"
	right.add_child(_theirs_box)
	# The turn's notes can run long (every creature's balks and wilful acts):
	# they scroll instead of growing the body past the window.
	var notes_scroll := ScrollContainer.new()
	notes_scroll.name = "NotesScroll"
	notes_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	notes_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(notes_scroll)
	_notes = UiTheme.label("", "SmallDimLabel", true)
	_notes.custom_minimum_size = Vector2(220, 0)
	notes_scroll.add_child(_notes)
	return framed


## One lineup row in battle: portrait, name and archetype, HP bar, where it
## is, its live SIMPL pools and its intent (sw-l1su.61).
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
	var arch := ArenaCreatures.archetype_of(templates, templates.values_of(c["creature"]) if templates.has(c["creature"]) else {})
	var head := "%s · %s" % [_name(c["creature"]), where]
	if not arch.is_empty():
		head += " · %s" % String(arch.get("name", ""))
	col.add_child(UiTheme.label(head, "SmallLabel" if not c["fainted"] else "SmallDimLabel"))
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
	var abl := arena.abilities(c["key"]) if c["on_field"] else []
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


func _refresh_battle() -> void:
	if arena == null:
		return
	_turn_label.text = "Turn %d of %d · %s" % [arena.turn + 1 if not arena.is_over() else arena.turn, arena.turn_limit,
		String(templates.values_of(format_id).get("name", format_id))]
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
	_layer.show_forecast({} if playing or arena.is_over() else forecast_view(arena.forecast(plan, plan_switch, plan_fills)))
	_show_arcs()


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
			a["mine"] = p == ArenaMatch.HUMAN
			a["active"] = a["mine"] and not placing.is_empty()
			a["text"] = ("Deploy reach %d m · command %d" % [roundi(float(a["radius"])),
				int((arena.handlers[p] as Dictionary).get("command", 3))]) if a["mine"] else ""
			arcs.append(a)
		if plan_switch.has("at"):
			marks.append({"at": plan_switch["at"], "text": "%s lands" % _name(arena.creature(plan_switch["in"])["creature"])})
		for slot: int in arena.forced_slots(ArenaMatch.HUMAN):
			if plan_fills.has("at_%d" % slot) and plan_fills.has(slot):
				marks.append({"at": plan_fills["at_%d" % slot], "text": "%s lands" % _name(arena.creature(plan_fills[slot])["creature"])})
	_layer.show_arcs(arcs, marks)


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
		if not arena.set_deploy(placing.substr(5), at):
			return false
		_view.show_battle(BattleSession.observe_state(arena.state(), 0), {"terrain": arena.run.rules})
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
	var mb := event as InputEventMouseButton
	if placing.is_empty() or mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if not place_at(_view.to_battle(mb.position)):
			_notes.text = "That point is outside your deploy arc. Click inside the blue half-circle, or right-click to cancel."
		_view.accept_event()
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		cancel_placing()
		_view.accept_event()


## The forecast (ArenaMatch.forecast) laid out for the battlefield layer
## (sw-l1su.66): paths with HP changes, one arrow a shooter and victim with
## hits of shots, where lobs land, and ability uses with their names.
func forecast_view(fc: Dictionary) -> Dictionary:
	if fc.is_empty():
		return {}
	var out := {"paths": [], "attacks": [], "lobs": [], "abilities": []}
	var ends := {}
	for k: String in fc["paths"]:
		var pts: PackedVector2Array = fc["paths"][k]
		ends[k] = pts[pts.size() - 1]
		var hp: Array = fc["hp"][k]
		(out["paths"] as Array).append({"pts": pts, "mine": k.begins_with("p%d_" % ArenaMatch.HUMAN),
			"fainted": k in fc["fainted"], "dhp": int(hp[1]) - int(hp[0])})
	var pairs := {}
	for s: Dictionary in fc["shots"]:
		var from := String(s["from"])
		if from.is_empty() or not ends.has(from):
			continue
		if s["lobbed"]:
			(out["lobs"] as Array).append({"at": s["to"], "radius": maxf(float(s["aoe"]), 1.0), "mine": from.begins_with("p%d_" % ArenaMatch.HUMAN)})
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
		(out["attacks"] as Array).append({"from": ends[d["from"]], "to": to, "mine": String(d["from"]).begins_with("p%d_" % ArenaMatch.HUMAN),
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
			(out["abilities"] as Array).append({"kind": "point", "at": u["point"], "radius": u["radius"], "text": name, "mine": mine,
				"ally": String(u["affects"]) == "allies"})
		elif not tgt.is_empty() and tgt != k and ends.has(tgt):
			(out["abilities"] as Array).append({"kind": "target", "at": ends[k], "to": ends[tgt], "text": name, "mine": mine,
				"ally": tgt.get_slice("_", 0) == k.get_slice("_", 0)})
		else:
			(out["abilities"] as Array).append({"kind": "self", "at": ends[k], "text": name, "mine": mine, "ally": true})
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
	return line[0].to_upper() + line.substr(1)


## A short tag for the battlefield, and what the layer draws for `rd`.
func _layer_item(key: String, mine: bool, rd: Dictionary) -> Dictionary:
	var it := {"pos": arena._pos(key), "obey": String(rd.get("obey", "obeys")), "mine": mine}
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
		it["target_pos"] = arena._pos(target)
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
	var costs := UiTheme.label("Abilities cost each creature's own pools (in brackets)", "SmallAccentLabel")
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
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		if not c["on_field"]:
			continue
		var now: Dictionary = plan.get(c["key"], {})
		var next := o.duplicate()
		if now.has("ability"):
			next["ability"] = now["ability"]
		plan[c["key"]] = next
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
	var list := arena.abilities(c["key"])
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
	_layer.show_items([])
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
