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
## Battlefield commands (sw-l1su.87): the own creature selected on the
## field ("" none), and an order or ability chosen from the radial that
## still waits for its target ({} none; see aim_at).
var picked: String = ""
var aiming: Dictionary = {}
## A right press held this long opens the radial (picked on release).
const HOLD_S: float = 0.25
## A creature is under the pointer within this many pixels of its centre.
const PICK_PX: float = 22.0
var _radial: ArenaRadial
var _radial_for: Dictionary = {}
var _hold_timer: Timer
var _right_down: bool = false
var _right_at: Vector2 = Vector2.ZERO
var _left_at: Vector2 = Vector2.ZERO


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
	# Over the whole screen, so its labels may spill past the battlefield
	# (sw-l1su.87); it takes pointer positions in the view's coordinates.
	_radial = ArenaRadial.new()
	_radial.name = "Radial"
	add_child(_radial)
	_radial.chosen.connect(_on_radial_chosen)
	show_recruit()
	if not roster.is_empty():
		select(roster[0])


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action("ui_cancel"):
		if _battle.visible and not _end.visible and can_command() and cancel_command():
			get_viewport().set_input_as_handled()
			return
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
	# The real attack is the body's weapon (sw-l1su.86); the moves are the
	# names team preview shows for it, so they are listed as names only.
	var attack := UiTheme.label("Basic attack", "SmallAccentLabel")
	attack.name = "BasicAttack"
	_moves.add_child(attack)
	var attack_text := UiTheme.label(basic_attack(templates, id), "SmallDimLabel", true)
	attack_text.name = "BasicAttackText"
	_moves.add_child(attack_text)
	var names := PackedStringArray()
	var tips := PackedStringArray()
	for mid: String in v.get("moves", []):
		if templates.has(mid):
			var m := templates.values_of(mid)
			names.append(String(m.get("name", mid)))
			tips.append("%s: %s" % [String(m.get("name", mid)), String(m.get("text", ""))])
	if not names.is_empty():
		var preview := UiTheme.label("Named at team preview: %s" % ", ".join(names), "SmallDimLabel", true)
		preview.name = "PreviewMoves"
		preview.tooltip_text = "\n\n".join(tips)
		preview.mouse_filter = Control.MOUSE_FILTER_PASS
		_moves.add_child(preview)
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


## Creature `id`'s basic attack in words (sw-l1su.86), from the weapon its
## body carries: each fire mode's shots, damage, rate, accuracy, range and
## how the shot flies (instant, direct bolt or lob; spread; splash).
static func basic_attack(t: TemplateTable, id: String, tps: int = 10) -> String:
	var body := String(t.values_of(id).get("unit", ""))
	var wid := String(t.values_of(body).get("weapon", "")) if t.has(body) else ""
	if wid.is_empty() or not t.has(wid):
		return "None: it fights only with its abilities."
	var w := t.values_of(wid)
	var dtype := String(w.get("damage_type", "kinetic"))
	var lines := PackedStringArray()
	var modes: Dictionary = w.get("modes", {})
	for mode: String in modes:
		var md: Dictionary = modes[mode]
		var shots := int(md.get("shots", 1))
		var every := float(md.get("cooldown_ticks", tps)) / float(tps)
		var bits := PackedStringArray()
		if shots > 1:
			bits.append("%d shots, %d %s damage each" % [shots, int(md.get("damage", 0)), dtype])
		else:
			bits.append("%d %s damage" % [int(md.get("damage", 0)), dtype])
		bits.append("every %s s" % String.num(every, 1))
		bits.append("%d%% accuracy" % roundi(float(md.get("accuracy", 1.0)) * 100.0))
		var reach := "range %d m" % int(w.get("range", 0))
		if int(w.get("min_range", 0)) > 0:
			reach = "range %d to %d m" % [int(w["min_range"]), int(w.get("range", 0))]
		bits.append(reach)
		var speed := float(md.get("speed_mps", 0))
		if speed <= 0.0:
			bits.append("lands at once (it cannot be dodged)")
		elif String(md.get("arc", "direct")) == "lobbed":
			bits.append("lobbed at %d m/s: slow enough to run from" % roundi(speed))
		else:
			bits.append("a direct shot at %d m/s%s" % [roundi(speed), ": fast, hard to dodge" if speed >= 60.0 else ""])
		if int(md.get("spread_mrad", 0)) > 0:
			bits.append("spreads %d mrad" % int(md["spread_mrad"]))
		if float(md.get("aoe_radius", 0)) > 0.0:
			bits.append("splashes %s m" % String.num(float(md["aoe_radius"]), 1))
		if not bool(md.get("moving", false)):
			bits.append("only while standing")
		lines.append("%s (%s): %s." % [String(w.get("name", wid)), mode, ", ".join(bits)])
	return "\n".join(lines)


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
	_hold_timer = Timer.new()
	_hold_timer.one_shot = true
	_hold_timer.wait_time = HOLD_S
	_hold_timer.timeout.connect(_on_hold)
	col.add_child(_hold_timer)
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
	_show_command()
	_show_ongoing()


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
		if _radial.is_open():
			_radial.hover_at(mm.position)
		elif _right_down and mm.position.distance_to(_right_at) > 10.0:
			_hold_timer.stop()
			_on_hold()
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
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
				_hold_timer.start()
		elif _right_down:
			_right_down = false
			_hold_timer.stop()
			if _radial.is_open() and _radial.mode == "hold":
				_radial.release_at(mb.position)
			else:
				right_click(mb.position)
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
	if now.has("x"):
		# Aimed at a point on the battlefield (sw-l1su.87).
		pick.add_item("  %s at %d, %d m" % [String(arena.ability(key, String(now.get("id", ""))).get("name", "ability")), int(now["x"]), int(now["y"])])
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
	_show_ongoing(roundi(play_pos))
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


# --- battlefield commands (sw-l1su.87) ---------------------------------------

## Whether the battlefield takes commands now: a battle being planned.
func can_command() -> bool:
	return arena != null and _battle.visible and not playing and not arena.is_over()


## The creature on the field under `screen` (the view's coordinates): the
## nearest within PICK_PX of its drawn centre, of either side; "" none.
func creature_at(screen: Vector2) -> String:
	var best := ""
	var best_d := PICK_PX
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in arena.lineup(p):
			if not c["on_field"]:
				continue
			var d := _view.to_view(arena._pos(String(c["key"]))).distance_to(screen)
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
	picked = key
	aiming = {}
	if not key.is_empty():
		_notes.text = ("%s selected. Right-click a foe to attack it, an ally to guard it or the ground to move there; "
			+ "hold right-click (or click it again) for every order and ability.") % _name(arena.creature(key)["creature"])
	_show_command()


## What creature `key` may be told about `target` (a creature key; itself
## for its own menu) or about battlefield point `point` (target ""):
## [{"text", "glyph", "tip", "enabled", "act"}] for ArenaRadial. An act is
## {"order": {...}}, {"ability": {...}}, {"everyone": {...}} or {"aim":
## {"kind", "id", "aim", "point"}} (still needs a target: see aim_at).
func radial_options(key: String, target: String, point: Variant = null) -> Array:
	var out := []
	var abilities := arena.abilities(key)
	if target.is_empty():
		if point == null:
			return out
		var at: Vector2 = point
		out.append({"text": "Move here", "glyph": "➜", "tip": "Walk to this point and stand there",
			"act": {"order": {"type": ArenaMatch.MOVE, "x": roundi(at.x), "y": roundi(at.y)}}})
		for info: Dictionary in abilities:
			if bool(info.get("point", false)) and String(info["aim"]) != "self":
				out.append(_ability_item(info, "%s here" % info["name"], {"id": info["id"], "x": roundi(at.x), "y": roundi(at.y)}))
		return out
	var who := _name(arena.creature(target)["creature"])
	if target == key:
		out.append({"text": "Fight freely", "glyph": "✦", "tip": "Its own judgement: it picks its foe and uses its abilities when it sees a use",
			"act": {"order": {"type": ArenaMatch.AUTO}}})
		out.append({"text": "Attack…", "glyph": "⚔", "tip": "Then click the foe to attack", "act": {"aim": {"kind": "attack"}}})
		var allies := 0
		for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
			if c["on_field"] and c["key"] != key:
				allies += 1
		if allies > 0:
			out.append({"text": "Guard…", "glyph": "⛨", "tip": "Then click the ally to stand by", "act": {"aim": {"kind": "guard"}}})
		out.append({"text": "Move…", "glyph": "➜", "tip": "Then click where to go", "act": {"aim": {"kind": "move"}}})
		for o: Array in [[ArenaMatch.ADVANCE, "Advance", "▲", "Attack-move on the nearest foe"],
				[ArenaMatch.FALL_BACK, "Fall back", "▼", "Retreat from the nearest foe it sees"],
				[ArenaMatch.HIGH_GROUND, "High ground", "⛰", "Climb to the nearest highest ground"],
				[ArenaMatch.HOLD, "Hold", "■", "Stand where it is and fight what comes in reach"]]:
			out.append({"text": o[1], "glyph": o[2], "tip": o[3], "act": {"order": {"type": o[0]}}})
		for info: Dictionary in abilities:
			if String(info["aim"]) == "self":
				out.append(_ability_item(info, String(info["name"]), {"id": info["id"], "target": ""}))
			else:
				var item := _ability_item(info, "%s…" % info["name"], {})
				item["act"] = {"aim": {"kind": "ability", "id": info["id"], "aim": info["aim"], "point": info.get("point", false)}}
				out.append(item)
		if not abilities.is_empty():
			out.append({"text": "No abilities", "glyph": "∅", "tip": "Keep its pools: it uses no ability this turn",
				"act": {"ability": {"none": true}}})
		return out
	if not _is_mine(target):
		out.append({"text": "Attack %s" % who, "glyph": "⚔", "tip": "Go for %s and fight it" % who,
			"act": {"order": {"type": ArenaMatch.ATTACK, "target": target}}})
		for info: Dictionary in abilities:
			if String(info["aim"]) == "foe":
				out.append(_ability_item(info, "%s → %s" % [info["name"], who], {"id": info["id"], "target": target}))
		out.append({"text": "Everyone: focus %s" % who, "glyph": "⌖", "tip": "Every creature on the field attacks %s" % who,
			"act": {"everyone": {"type": ArenaMatch.ATTACK, "target": target}}})
		return out
	out.append({"text": "Guard %s" % who, "glyph": "⛨", "tip": "Stand by %s and fight what comes" % who,
		"act": {"order": {"type": ArenaMatch.GUARD, "target": target}}})
	for info: Dictionary in abilities:
		if String(info["aim"]) == "ally":
			out.append(_ability_item(info, "%s → %s" % [info["name"], who], {"id": info["id"], "target": target}))
	return out


## A radial item for ability `info` with ability order `use`: its cost in
## the label, its text as the tip, disabled (with why) when not ready.
func _ability_item(info: Dictionary, text: String, use: Dictionary) -> Dictionary:
	var ready := bool(info["ready"])
	var cost := String(info["cost_short"])
	return {"text": "%s (%s)" % [text, cost] if not cost.is_empty() else text, "glyph": "✺",
		"tip": String(info["text"]) if ready else "Not now: %s" % String(info["why"]),
		"enabled": ready, "act": {"ability": use}}


## Opens the radial for creature `key` about `target` or `point` at
## `screen` (the view's coordinates), "click" or "hold" (ArenaRadial.mode).
func open_radial(key: String, target: String, point: Variant, screen: Vector2, how: String) -> bool:
	var list := radial_options(key, target, point)
	if list.is_empty():
		return false
	var me := _name(arena.creature(key)["creature"])
	var title := me if target == key else ("%s → %s" % [me, _name(arena.creature(target)["creature"])] if not target.is_empty() else "%s → here" % me)
	_radial_for = {"key": key, "items": list}
	_radial.open(screen, list, title, how, _view.get_global_rect().position - _radial.get_global_rect().position)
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
		if now.has("ability"):
			next["ability"] = now["ability"]
		plan[key] = next
		_notes.text = "%s: %s" % [who, _order_words(next)]
	if act.has("ability"):
		now = (plan.get(key, now) as Dictionary).duplicate()
		now["ability"] = (act["ability"] as Dictionary).duplicate()
		plan[key] = now
		var use: Dictionary = act["ability"]
		_notes.text = "%s: %s" % [who, "no abilities this turn" if use.has("none") else "uses %s" % String(arena.ability(key, String(use.get("id", ""))).get("name", "its ability"))]
	aiming = {}
	_fill_plan()
	refresh_intents()


func _order_words(o: Dictionary) -> String:
	var t := String(o.get("type", ArenaMatch.AUTO))
	match t:
		ArenaMatch.ATTACK:
			return "attack %s" % _name(arena.creature(String(o["target"]))["creature"])
		ArenaMatch.GUARD:
			return "guard %s" % _name(arena.creature(String(o["target"]))["creature"])
		ArenaMatch.MOVE:
			return "move to %d, %d m" % [int(o["x"]), int(o["y"])]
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
		"ability":
			var name := String(arena.ability(who_key(), String(aiming["id"])).get("name", "the ability"))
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
		"ability":
			var id := String(aiming["id"])
			match String(aiming.get("aim", "foe")):
				"ally":
					if hit.is_empty() or not _is_mine(hit):
						return false
					act = {"ability": {"id": id, "target": hit}}
				"ground":
					act = {"ability": {"id": id, "x": x, "y": y}}
				_:
					if not hit.is_empty() and not _is_mine(hit):
						act = {"ability": {"id": id, "target": hit}}
					elif hit.is_empty() and aiming.get("point", false):
						act = {"ability": {"id": id, "x": x, "y": y}}
					else:
						return false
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
	else:
		pick("")


## A quick right click at `screen`: with a creature selected, attack the
## foe, guard the ally, hold (on itself) or move to the ground clicked;
## with none, selects an own creature under it.
func right_click(screen: Vector2) -> void:
	var hit := creature_at(screen)
	if picked.is_empty():
		if _is_mine(hit):
			pick(hit)
		return
	var m := _view.to_battle(screen)
	if hit.is_empty():
		command(picked, {"order": {"type": ArenaMatch.MOVE, "x": roundi(m.x), "y": roundi(m.y)}})
	elif hit == picked:
		command(picked, {"order": {"type": ArenaMatch.HOLD}})
	elif _is_mine(hit):
		command(picked, {"order": {"type": ArenaMatch.GUARD, "target": hit}})
	else:
		command(picked, {"order": {"type": ArenaMatch.ATTACK, "target": hit}})


## The right button held past HOLD_S (or dragged): the radial for what is
## under the press, picked on release.
func _on_hold() -> void:
	if not _right_down or _radial.is_open() or not can_command():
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
		cmd["picked"] = arena._pos(picked)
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
						or (kind == "ability" and ((aim == "foe" and not mine) or (aim == "ally" and mine)))
					if ok:
						targets.append(arena._pos(String(c["key"])))
			cmd["aim"] = String(aiming.get("kind", ""))
		cmd["targets"] = targets
	_layer.show_command(cmd)


# --- what lasts (sw-l1su.88) --------------------------------------------------

## Runtime terrain colours by feature ID (walls, rocks, frost, growth).
const GROUND_COLORS: Dictionary = {
	"boulder": Color("a08a6a"), "barrier": Color("9a8f80"), "rubble": Color("7d746a"), "ice_wall": Color("9fd8f0"),
	"rime": Color("c8ecff"), "bramble": Color("6fae5a"), "scree": Color("b3a48c"), "gloom_wall": Color("6a5a8c"),
	"mud": Color("7a5c3a"), "shallows": Color("5aa0d0"), "tall_grass": Color("8fbf5a"), "swept_ground": Color("d8d0b0"),
}


## What lasts on the battlefield, laid out for the layer (JudgementLayer
## show_ongoing): {"effects": [...], "ground": [...]}. `frame` -1 reads the
## match now (planning); otherwise that frame of the turn being played back.
func ongoing_view(frame: int = -1) -> Dictionary:
	var out := {"effects": [], "ground": []}
	if arena == null or arena.run == null:
		return out
	var rules: BattleRules
	var eff := PackedInt64Array()
	var gr := PackedInt64Array()
	var pos := {}
	var key_of := {}
	for k: String in arena.run.sids:
		key_of[int(arena.run.sids[k])] = k
	if frame < 0 or _rec.is_empty():
		var st := arena.state()
		rules = st.rules
		eff = BattleOngoing.sample_effects(st)
		gr = BattleOngoing.sample_ground(st)
		for sid: int in key_of:
			var c := arena.creature(String(key_of[sid]))
			if c["on_field"]:
				pos[sid] = arena._pos(String(key_of[sid]))
	else:
		rules = _rec["rules"]
		var frames: Array = _rec.get("frames", [])
		var ongoing: Array = _rec.get("ongoing", [])
		var grounds: Array = _rec.get("ground", [])
		var f := clampi(frame, 0, frames.size() - 1)
		if f < 0:
			return out
		eff = ongoing[f] if f < ongoing.size() else PackedInt64Array()
		gr = grounds[f] if f < grounds.size() else PackedInt64Array()
		var fr: Dictionary = frames[f]
		for sid: int in fr:
			var pts: Array = fr[sid]["units"]
			if pts.is_empty():
				continue
			var c := Vector2.ZERO
			for p: Vector2 in pts:
				c += p
			pos[sid] = c / pts.size()
	for e: Dictionary in BattleOngoing.effects(rules, eff):
		var sid: int = e["squad"]
		if not pos.has(sid) or not key_of.has(sid):
			continue
		var key := String(key_of[sid])
		var el := String(e["element"])
		if el.is_empty():
			el = String(templates.values_of(String(arena.creature(key)["creature"])).get("element", ""))
		var col := CreaturePortrait.element_color(el) if String(e["affects"]) == "all" else (
			Color("ff8a5c") if String(e["affects"]) == "enemies" else Color("6ee59a"))
		var it := e.duplicate()
		it["at"] = pos[sid]
		it["color"] = col
		it["mine"] = key.begins_with("p1_")
		it["key"] = key
		(out["effects"] as Array).append(it)
	for g: Dictionary in BattleOngoing.ground(rules, gr):
		var fid := String(g["feature"])
		var rects := []
		for cell: int in g["cells"]:
			rects.append(Rect2(Vector2(cell % rules.width, cell / rules.width), Vector2.ONE))
		(out["ground"] as Array).append({"rects": rects, "feature": fid, "left_s": g["left_s"],
			"name": String(templates.values_of(fid).get("name", fid.capitalize())) if templates.has(fid) else fid.capitalize(),
			"color": GROUND_COLORS.get(fid, Color("b0b0b0"))})
	return out


func _show_ongoing(frame: int = -1) -> void:
	if _layer == null:
		return
	var v := ongoing_view(frame if playing else -1)
	_layer.show_ongoing(v["effects"], v["ground"])
