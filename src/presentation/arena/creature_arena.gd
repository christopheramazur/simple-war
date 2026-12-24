class_name CreatureArena
extends Control
## Creature Arena, the playable mode (sw-l1su.52): its setup screen. Three steps:
##
## 1. Recruit: a recruit window. The roster of creatures on the left (each
##    card animated); the chosen creature's big portrait on the right, cycling
##    idle, move and attack and turnable through its eight facings, with its
##    element, HP, Value, description and moves; Recruit adds it to the lineup
##    strip at the bottom (up to the format's `brought`; the first `active`
##    start on the field, slot 1 is the lead). Pick a format and start.
## 2. Battle: `battle` (ArenaBattle, sw-4upn.11) plays the match this screen
##    makes (or loads from the saved list) turn by turn.
## 3. End: who won and why (ArenaBattle's end panel); rematch, a new lineup,
##    or the menu come back here as its signals.
##
## Presentation only: ArenaMatch owns the match; this keeps the lineup, the
## loadouts and the setup. Runs standalone (F6).

## The lineup changed (recruit step): creature IDs in roster order.
signal lineup_changed(lineup: PackedStringArray)
const MAX_LINEUP := 6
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
## The opponent's AI handler (an arena controller profile, sw-l1su.95.2) and
## its lineup ([]: the profile draws one the size of the player's).
var opponent_profile: String = BattleCatalog.DEFAULT_PROFILE
var their_lineup: PackedStringArray = PackedStringArray()
## A battle-only skirmish set up in the main menu (sw-l1su.95.3), applied
## when the screen opens: {"format", "mine" (creature IDs; [] recruits
## first), "theirs" ([] the handler draws), "profile", "seed"}.
var skirmish: Dictionary = {}
## The match made or loaded here; the battle screen plays the same one.
var arena: ArenaMatch:
	set(m):
		arena = m
		if battle != null:
			battle.arena = m
var _recruit: Control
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
## Temperament (sw-l1su.61): the recruit panel's archetype and SIMPL section.
var _temperament: VBoxContainer
var _detail_badge: ElementBadge
## The battle screen (sw-4upn.11): hidden until a match starts.
var battle: ArenaBattle


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.ensure(get_window())
	var l := BattleCatalog.arena().loader
	templates = l.templates
	art = BehaviourWorkshop.art_for(BattleCatalog.PACKAGE)
	roster = BattleCatalog.arena().roster()
	seed_value = int(Time.get_unix_time_from_system()) % 100000
	var bg := UiTheme.backdrop("ScreenBackgroundPanel")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_recruit = _build_recruit()
	add_child(_recruit)
	battle = ArenaBattle.new()
	battle.name = "ArenaBattle"
	battle.templates = templates
	battle.offer_menu = not menu_scene.is_empty()
	battle.visible = false
	battle.recruit_requested.connect(show_recruit)
	battle.menu_requested.connect(back_to_menu)
	battle.rematch_requested.connect(rematch)
	add_child(battle)
	show_recruit()
	if not roster.is_empty():
		select(roster[0])
	if not skirmish.is_empty():
		apply_skirmish(skirmish)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	# The battle handles its own Escape (ArenaBattle._unhandled_input).
	if event.is_action("ui_cancel") and _recruit.visible:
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
	var name_row := HBoxContainer.new()
	name_row.name = "NameRow"
	info.add_child(name_row)
	_detail_badge = ElementBadge.make("", templates, 24.0)
	name_row.add_child(_detail_badge)
	_detail_name = UiTheme.label("", "TitleLabel")
	name_row.add_child(_detail_name)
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
	_loadout_box = LoadoutPicker.new()
	_loadout_box.name = "Loadout"
	_loadout_box.theme_type_variation = &"TightGap"
	_loadout_box.catalog = BattleCatalog.arena()
	_loadout_box.head_tail = "tick up to %d; fighting freely tries them in this order" % DataSchema.LOADOUT_MAX
	_loadout_box.toggled.connect(func(cid: String, aid: String, _on: bool) -> void: toggle_loadout(cid, aid))
	info.add_child(_loadout_box)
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
	for f: Dictionary in BattleCatalog.arena().formats():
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
	var saved := Button.new()
	saved.name = "SavedMatches"
	saved.text = "Saved matches"
	saved.tooltip_text = "Resume a saved arena match, or watch it from the start as a replay"
	saved.pressed.connect(show_saved)
	go.add_child(saved)
	_start = Button.new()
	_start.name = "Start"
	_start.theme_type_variation = &"PrimaryButton"
	_start.text = "Start battle"
	_start.pressed.connect(start_battle)
	go.add_child(_start)
	return framed


# --- save, load and replay (sw-l1su.110) -------------------------------------

## Where arena matches are saved (ArenaSave.write: the setup and every
## turn's commands, so a save is also the match's replay).
const SAVE_DIR := "user://saves/arena"
var _saved_popup: PopupPanel


## The saved arena matches in `dir`, newest first: [{"path", "name", "time"
## (unix seconds)}].
static func saved_matches(dir: String = SAVE_DIR) -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".arena"):
			var path := dir.path_join(f)
			out.append({"path": path, "name": f.get_basename().replace("_", " "), "time": FileAccess.get_modified_time(path)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["time"]) > int(b["time"]))
	return out


## Loads the match saved at `path` and shows it where it was left; with
## `replay`, plays every turn so far from the start first. False when it
## cannot be loaded (the notes say why).
func load_match(path: String, replay: bool = false) -> bool:
	var m := ArenaSave.read(path)
	if m == null:
		_strip_note.text = "Could not load %s: %s" % [path.get_file(), ArenaSave.last_error]
		return false
	arena = m
	format_id = m.format_id
	if _saved_popup != null:
		_saved_popup.hide()
	_recruit.visible = false
	if replay and arena.turn > 0:
		battle.open(arena, "Replay of %s: %d turns. Space skips to where it was saved." % [path.get_file(), arena.turn], true)
	else:
		battle.open(arena, "Loaded %s at turn %d." % [path.get_file(), arena.turn + 1])
	return true


## The saved matches list: each with Resume and Watch.
func show_saved() -> void:
	if _saved_popup == null:
		_saved_popup = PopupPanel.new()
		_saved_popup.name = "SavedPopup"
		add_child(_saved_popup)
	for c in _saved_popup.get_children():
		c.queue_free()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_saved_popup.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	var list := saved_matches()
	if list.is_empty():
		box.add_child(UiTheme.label("No saved arena matches yet. Save one with the Save button during a battle.", "SmallDimLabel", true))
	for s: Dictionary in list:
		var row := HBoxContainer.new()
		var l := UiTheme.label(String(s["name"]), "SmallLabel", true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var path := String(s["path"])
		row.add_child(_small_button("Resume", "Go on from where it was saved", func() -> void: load_match(path)))
		row.add_child(_small_button("Watch", "Watch every turn so far from the start", func() -> void: load_match(path, true)))
		box.add_child(row)
	_saved_popup.popup_centered()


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
	col.add_child(ElementBadge.labelled(n, String(v.get("element", "")), templates, true))
	var line := UiTheme.label("%s · HP %d" % [_element_name(String(v.get("element", ""))), int(v.get("hp", 0))], "SmallDimLabel")
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(line)
	var role := UiTheme.label(String(v.get("role", "")).capitalize(), "CaptionDimLabel")
	role.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(role)
	for c: Control in [n, line, role]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## `label` after element `e`'s badge in a row (sw-l1su.92).
func _set_badge(b: ElementBadge, e: String) -> void:
	b.values = templates.values_of(e) if templates.has(e) else {}
	b.element = e
	var nm := String(b.values.get("name", e.capitalize()))
	b.tooltip_text = nm if not b.values.has("description") else "%s: %s" % [nm, b.values["description"]]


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
	_set_badge(_detail_badge, e)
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
		var aname := UiTheme.label("Active ability: %s" % String(av.get("name", aid)), "SmallAccentLabel")
		aname.name = "Ability_" + aid
		_moves.add_child(aname)
		_moves.add_child(UiTheme.label(String(av.get("text", "")), "SmallDimLabel", true))
		_moves.add_child(UiTheme.label(ability_terms(aid), "SmallDimLabel", true))
	_fill_loadout(id)
	_fill_temperament(v)
	_refresh_recruit()


## Ability `aid`'s terms in one line: its costs, range and cooldown (the
## loadout picker's, shared with the War Data team-sheet form).
func ability_terms(aid: String) -> String:
	return LoadoutPicker.terms_of(templates, aid)


# --- battle loadout (sw-l1su.103) --------------------------------------------

## Creature template ID -> the abilities it brings to battle, in priority
## order (ArenaMatch.set_loadout); absent: its default `abilities`. Kept per
## kind, so two of one kind bring the same moves.
var loadouts: Dictionary = {}
## The shared picker (LoadoutPicker) of the selected creature's loadout.
var _loadout_box: LoadoutPicker
## The last refusal ("" once a pick is taken); shown under the boxes.
var _refusal := ""


## The abilities creature kind `id` brings: its chosen loadout, else its default.
func loadout_of(id: String) -> PackedStringArray:
	if loadouts.has(id):
		return loadouts[id]
	return PackedStringArray(templates.values_of(id).get("abilities", [])) if templates.has(id) else PackedStringArray()


## Chooses the loadout of creature kind `id` (1 to DataSchema.LOADOUT_MAX of
## BattleCatalog.arena().learnable(id)). Checked by the match's own rule, so the reason
## a pick is refused is the API's. "" when taken, else why not.
func choose_loadout(id: String, ids: PackedStringArray) -> String:
	if ids.is_empty():
		return _refuse_loadout("a creature brings at least one ability")
	var probe := ArenaMatch.create(format_id, PackedStringArray([id]), PackedStringArray([id]), seed_value)
	var err := probe.set_loadout("p1_0", ids)
	if not err.is_empty():
		return _refuse_loadout(err)
	if ids == PackedStringArray(templates.values_of(id).get("abilities", [])):
		loadouts.erase(id)
	else:
		loadouts[id] = ids.duplicate()
	_refusal = ""
	if _loadout_box != null:
		_loadout_box.set_note("")
	if selected == id and _loadout_box != null:
		_fill_loadout.call_deferred(id)
	return ""


## Adds `aid` to or drops it from the loadout of `id`.
func toggle_loadout(id: String, aid: String) -> String:
	var ids := loadout_of(id).duplicate()
	if ids.has(aid):
		ids.remove_at(ids.find(aid))
	else:
		ids.append(aid)
	return choose_loadout(id, ids)


func _refuse_loadout(why: String) -> String:
	_refusal = "Not taken: %s." % why
	if _loadout_box != null:
		_loadout_box.set_note(_refusal)
	if selected != "" and _loadout_box != null:
		_fill_loadout.call_deferred(selected)
	return why


## The detail panel's loadout section: every move `id` can learn, a box
## each (ticked: it brings it), its terms on the line and its text in the
## tooltip; the count against the cap and why a pick was refused.
func _fill_loadout(id: String) -> void:
	if _loadout_box == null:
		return
	_loadout_box.show_for(id, loadout_of(id))
	_loadout_box.set_note(_refusal)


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
			if g <= ArenaJudgement.int_knob("wilful_training"):
				t += ", may go wilful"
			elif g >= ArenaJudgement.int_knob("beyond_training"):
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
	lineup = BattleCatalog.arena().ai_team(roster, _brought(), seed_value + lineup.size() * 31 + 7)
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
	# Clicking the portrait brings its card back up on the right (sw-l1su.92).
	var id: String = lineup[i]
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = "%s: show it on the right" % _name(id)
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			select(id))
	var n := UiTheme.label(_name(lineup[i]), "SmallLabel")
	box.add_child(ElementBadge.labelled(n, String(templates.values_of(id).get("element", "")) if templates.has(id) else "", templates, true))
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
	battle.close()
	_recruit.visible = true
	_refresh_recruit()


## The same lineups again, with a new seed (the end panel's Rematch).
func rematch() -> void:
	seed_value += 1
	start_battle()


# --- starting a match ---------------------------------------------------------


## Applies a battle-only skirmish's setup (`skirmish`): its format, seed,
## opponent and lineups; with the player's lineup given, the battle starts
## at once, else the recruit screen opens on that format.
func apply_skirmish(setup: Dictionary) -> void:
	format_id = String(setup.get("format", format_id))
	seed_value = int(setup.get("seed", seed_value))
	opponent_profile = String(setup.get("profile", opponent_profile))
	their_lineup = PackedStringArray(setup.get("theirs", []))
	lineup = PackedStringArray(setup.get("mine", [])).slice(0, _brought())
	# A saved team sheet's per-creature loadouts (sw-4upn.12), aligned with
	# the lineup; empty entries leave the creature at its default. The AI
	# side's sheet loadouts are the handler's to read (ArenaAI).
	var sheet_loadouts: Array = setup.get("mine_loadouts", [])
	for i in lineup.size():
		if i < sheet_loadouts.size() and not (sheet_loadouts[i] as PackedStringArray).is_empty():
			loadouts[lineup[i]] = PackedStringArray(sheet_loadouts[i])
	if lineup.size() >= _active():
		start_battle()
	else:
		show_recruit()


## Starts a match: this lineup against the opponent's (their_lineup, else
## one its handler profile draws of the same size).
func start_battle() -> bool:
	if lineup.size() < _active():
		return false
	var theirs := their_lineup if their_lineup.size() >= _active() else BattleCatalog.arena().profile_lineup(opponent_profile, roster, lineup.size(), seed_value)
	arena = ArenaMatch.create(format_id, lineup, theirs, seed_value)
	arena.profiles[ArenaMatch.AI] = opponent_profile
	# Each creature brings its kind's chosen loadout (sw-l1su.103).
	for i in lineup.size():
		if loadouts.has(lineup[i]):
			var err := arena.set_loadout("p%d_%d" % [ArenaMatch.HUMAN, i], loadouts[lineup[i]])
			if not err.is_empty():
				_strip_note.text = "Could not start: %s" % err
				return false
	# The AI handler reads this lineup's public sheet for its leads and
	# loadouts (ArenaAI, sw-l1su.78, .104).
	arena.prepare_ai(ArenaMatch.AI)
	if not arena.start():
		_strip_note.text = "Could not start: %s" % arena.error
		return false
	_recruit.visible = false
	battle.open(arena, "Your lineup (west) against the AI's (east). Place your first creatures inside your blue deploy arc "
		+ "if you like, give orders, then Fight turn.")
	return true

