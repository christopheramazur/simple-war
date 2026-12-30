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
## 2. Battle: this hosts the shared battle screen (`battle`, a BattleScreen
##    with the match's ArenaSeat; sw-iyvk) as the war room does: the screen
##    draws the battlefield with the seat's overlays and owns the command ring
##    and keys of the seat's vocabulary (ArenaPlan); this lays out the frames,
##    the lineups, the plan panel and the creature card, plays each turn back
##    and carries out the commands (creature_acted, creature_key).
## 3. End: who won and why (the end panel); rematch, a new lineup, or the menu.
##
## Presentation only: ArenaMatch owns the match; this keeps the lineup, the
## loadouts, the setup and the player's choices for the next turn. Runs
## standalone (F6).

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
## Seconds of battle between orders, one of the format's turn lengths (0: the
## format's default, Normal) (sw-iqz6.11). Set before the match starts.
var turn_s: float = 0.0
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
var arena: ArenaMatch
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
var _turn_pick: OptionButton
var _start: Button
## Temperament (sw-l1su.61): the recruit panel's archetype and SIMPL section.
var _temperament: VBoxContainer
var _detail_badge: ElementBadge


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
	offer_menu = not menu_scene.is_empty()
	_build_battle_screen()
	show_recruit()
	if not roster.is_empty():
		select(roster[0])
	if not skirmish.is_empty():
		apply_skirmish(skirmish)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	# Escape in battle: cancel the command, or leave the end panel.
	_battle_unhandled_input(event)
	if event.is_action("ui_cancel") and _recruit.visible and not get_viewport().is_input_handled():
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
	_big.custom_minimum_size = Vector2(200, 118)  # more where there is room; the lineup's buttons must fit at 853 x 480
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
	_turn_pick = OptionButton.new()
	_turn_pick.name = "TurnLength"
	_turn_pick.tooltip_text = "How much battle time passes between orders"
	_turn_pick.item_selected.connect(func(i: int) -> void: set_turn_length(float(_turn_pick.get_item_metadata(i))))
	go.add_child(_turn_pick)
	_fill_turn_pick()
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
	turn_s = 0.0 if is_equal_approx(m.turn_s, ArenaMatch.default_turn_s(format_id)) else m.turn_s
	if _saved_popup != null:
		_saved_popup.hide()
	_recruit.visible = false
	if replay and arena.turn > 0:
		open_battle(arena, KeyBindings.fill("Replay of %s: %d turns. {key.end_turn} skips to where it was saved.") % [path.get_file(), arena.turn], true)
	else:
		open_battle(arena, "Loaded %s at turn %d." % [path.get_file(), arena.turn + 1])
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
	b.set_drag_forwarding(_roster_drag.bind(id, b), Callable(), Callable())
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
## Creature template ID -> true: its loadout is the player's own choice, which
## Random lineup leaves alone.
var _hand_picked: Dictionary = {}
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
	_hand_picked[id] = true
	_refusal = ""
	_refresh_recruit()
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
static func basic_attack(t: TemplateTable, id: String) -> String:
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
		var every := float(str(md.get("cooldown_s", 1)))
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


## Fills the lineup by chance, each creature with a full loadout
## (ArenaAI.drawn_loadout); a kind whose loadout the player chose keeps it.
func random_lineup() -> void:
	lineup = BattleCatalog.arena().ai_team(roster, _brought(), seed_value + lineup.size() * 31 + 7)
	seed_value += 1
	for id: String in lineup:
		if not _hand_picked.has(id):
			loadouts[id] = ArenaAI.drawn_loadout(id, seed_value, _active(), format_id)
	_refresh_recruit()
	if lineup.has(selected):
		_fill_loadout(selected)
	lineup_changed.emit(lineup)


func set_format(id: String) -> void:
	if not templates.has(id):
		return
	format_id = id
	while lineup.size() > _brought():
		lineup.remove_at(lineup.size() - 1)
	if not _has_turn(id, turn_s):
		turn_s = 0.0
	_fill_turn_pick()
	_refresh_recruit()


## Picks the match's turn length (seconds of battle between orders), one of the
## format's turn_lengths; 0 is the format's default (sw-iqz6.11). Returns
## whether it was taken.
func set_turn_length(seconds: float) -> bool:
	if seconds != 0.0 and not _has_turn(format_id, seconds):
		return false
	turn_s = 0.0 if is_equal_approx(seconds, ArenaMatch.default_turn_s(format_id)) else seconds
	_fill_turn_pick()
	return true


func _has_turn(id: String, seconds: float) -> bool:
	return ArenaMatch.turn_lengths(id).any(func(t: Dictionary) -> bool: return is_equal_approx(t["turn_s"], seconds))


func _fill_turn_pick() -> void:
	if _turn_pick == null:
		return
	_turn_pick.clear()
	var want := turn_s if turn_s > 0.0 else ArenaMatch.default_turn_s(format_id)
	for t: Dictionary in ArenaMatch.turn_lengths(format_id):
		_turn_pick.add_item("%s turns (%s s)" % [t["name"], String.num(t["turn_s"])])
		_turn_pick.set_item_metadata(_turn_pick.item_count - 1, t["turn_s"])
		if is_equal_approx(t["turn_s"], want):
			_turn_pick.select(_turn_pick.item_count - 1)


func _refresh_recruit() -> void:
	if _strip == null:
		return
	for c in _strip.get_children():
		c.queue_free()
	var active := _active()
	for i in _brought():
		_strip.add_child(_lineup_slot(i, active))
	var need := active - lineup.size()
	_strip_note.text = "Lineup %d/%d · the first %d start on the field (slot 1 leads), the rest wait on the bench · drag to add or rearrange%s" % [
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
	box.set_drag_forwarding(_slot_drag.bind(i), _slot_can_drop, _slot_drop.bind(i))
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
		_let_drags_through(box)
		return box
	p.show_creature(lineup[i], art, templates)
	# Clicking the portrait brings its card back up on the right (sw-l1su.92).
	var id: String = lineup[i]
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var brings := loadout_of(id)
	p.tooltip_text = "%s brings %s. Click to show it on the right." % [_name(id),
		", ".join(Array(brings).map(func(a: String) -> String: return _name(a))) if not brings.is_empty() else "no abilities"]
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			select(id))
	var n := UiTheme.label(_name(lineup[i]), "SmallLabel")
	box.add_child(ElementBadge.labelled(n, String(templates.values_of(id).get("element", "")) if templates.has(id) else "", templates, true))
	# How full its loadout is, brighter while there is room for more.
	var room := mini(DataSchema.LOADOUT_MAX, BattleCatalog.arena().learnable(id).size())
	var moves := UiTheme.label("%d of %d abilities" % [brings.size(), room], "CaptionDimLabel" if brings.size() >= room else "SmallAccentLabel")
	moves.name = "Brings"
	moves.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(moves)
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
	_let_drags_through(box)
	return box


# --- dragging creatures (sw-mv0m.3) --------------------------------------------
# What is dragged is a Dictionary: {"recruit": creature template ID} from the
# roster, {"slot": index} from the lineup strip, or {"creature": key} from a
# card in battle.


## What the pointer carries while creature kind `id` is dragged.
func _drag_picture(id: String) -> Control:
	var hold := Control.new()
	var p := CreaturePortrait.new()
	p.size = Vector2(84, 60)
	p.position = -p.size * 0.5
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.pedestal = false
	p.show_creature(id, art, templates)
	hold.add_child(p)
	return hold


func _roster_drag(_at: Vector2, id: String, from: Control) -> Variant:
	from.set_drag_preview(_drag_picture(id))
	return {"recruit": id}


func _slot_drag(_at: Vector2, i: int) -> Variant:
	if i >= lineup.size():
		return null
	_strip.set_drag_preview(_drag_picture(lineup[i]))
	return {"slot": i}


func _slot_can_drop(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and ((data as Dictionary).has("recruit") or (data as Dictionary).has("slot"))


## Dropped on slot `i`: a creature of the roster takes the slot, one of the
## lineup changes places with the slot's.
func _slot_drop(_at: Vector2, data: Variant, i: int) -> void:
	var d: Dictionary = data
	if d.has("recruit"):
		if i >= lineup.size():
			recruit(String(d["recruit"]))
			return
		lineup[i] = String(d["recruit"])
	else:
		var from := int(d["slot"])
		var to := mini(i, lineup.size() - 1)
		if from >= lineup.size() or from == to:
			return
		var id := lineup[from]
		lineup[from] = lineup[to]
		lineup[to] = id
	_refresh_recruit()
	lineup_changed.emit(lineup)


## The own creature a card is being dragged for ("" none).
var dragging: String = ""


## A lineup card in battle can be dragged onto the field: a first creature to
## where it starts, a benched one to go in (ArenaPlan.drop_at says what a drop does).
func _make_draggable(card: Control, c: Dictionary) -> void:
	if int(c["player"]) != ArenaMatch.HUMAN or c["fainted"] or (c["on_field"] and arena.turn > 0) or arena.is_over():
		return
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_MOVE
	card.tooltip_text = "Drag it onto the field: %s" % ("where it starts" if c["on_field"] else "it goes in for the creature you drop it on")
	card.set_drag_forwarding(_card_drag.bind(String(c["key"]), card), Callable(), Callable())
	_let_drags_through(card)


## A drag that begins or ends on any part of `box` but a button reaches `box`
## itself: a control that stops the pointer keeps the drag to itself too.
func _let_drags_through(box: Control) -> void:
	for part: Control in box.find_children("*", "Control", true, false):
		if part.mouse_filter == Control.MOUSE_FILTER_STOP and not part is BaseButton:
			part.mouse_filter = Control.MOUSE_FILTER_PASS


func _card_drag(_at: Vector2, key: String, card: Control) -> Variant:
	if not can_command():
		return null
	dragging = key
	placing = "drag"  # lights your deploy arc
	card.set_drag_preview(_drag_picture(String(arena.creature(key)["creature"])))
	_show_view()
	return {"creature": key}


func _field_can_drop(at: Vector2, data: Variant) -> bool:
	if not (data is Dictionary) or not (data as Dictionary).has("creature") or arena == null:
		return false
	var key := String((data as Dictionary)["creature"])
	place_hover(at)  # the marker by the pointer, as for a click (sw-iqz6.8)
	var d := _orders().drop_at(key, _view.to_battle(at))
	if d.is_empty():
		return false
	if String(d["do"]) == "lead":
		var sid := int(arena.run.sids[key])
		_view.carry([sid], sid, at)
	else:
		_view.drop_mark = {"at": d["at"], "text": d["text"]}
	return true


func _field_drop(at: Vector2, data: Variant) -> void:
	put_down(String((data as Dictionary)["creature"]), _view.to_battle(at))


## Puts own creature `key` down at battlefield point `m` (ArenaPlan.put_down).
func put_down(key: String, m: Vector2) -> bool:
	var said := _orders().drop_at(key, m)
	if not _orders().put_down(key, m):
		battle_note("%s cannot be put down there." % display_name(key))
		return false
	battle_note("%s." % String(said["text"]))
	_refresh_battle()
	return true


## Own creatures `ids` (squad IDs) dragged on the field by `delta` metres
## before the first turn (ContextView.deploy_dragged).
func _on_deploy_dragged(ids: Array, _anchor: int, delta: Vector2) -> void:
	if arena == null or arena.turn > 0 or not can_command():
		return
	for sid: int in ids:
		var key := arena.key_of(sid)
		if _is_mine(key):
			arena.set_deploy(key, arena.deploy_point(key, arena.start_pos(key) + delta))
	_refresh_battle()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and not dragging.is_empty():
		dragging = ""
		if placing == "drag":
			placing = ""
		_view.carry([])
		_view.drop_mark = {}
		_show_view()


func show_recruit() -> void:
	close_battle()
	_recruit.visible = true
	# A loaded match or a skirmish may have set the format and turn length.
	if _format_pick != null:
		for i in _format_pick.item_count:
			if String(_format_pick.get_item_metadata(i)) == format_id:
				_format_pick.select(i)
	_fill_turn_pick()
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
	turn_s = float(setup.get("turn_s", 0.0))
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
			_hand_picked[lineup[i]] = true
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
	if turn_s > 0.0 and not arena.set_turn_s(turn_s):
		_strip_note.text = "Could not start: %s" % arena.error
		return false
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
	open_battle(arena, "Your lineup (west) against the AI's (east). Drag your creatures to where they start, inside your blue arc, "
		+ "give orders, then Fight turn.")
	return true


# === battle: the host of the shared BattleScreen (sw-iyvk) =====================

## A turn finished playing in the view.
signal turn_shown(turn: int)

## How long a turn takes to play at 1x (sw-iqz6.10). The turn's ticks are spread
## over it, so the arena_speed setting (GameSettings) is the only thing that
## changes the pace. A turn records one frame more than its ticks (the state
## before it), so a fixed ticks-per-second would make it 3.1 s, not 3 s.
const PLAY_SECONDS: float = 3.0
## Ticks shown per second for the turn being played (fight_turn sets it).
var _play_tps: float = 0.0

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
## match is over, any the picker offers. The seat's (ArenaSeat.view, sw-3kdx).
var view: Perspective:
	get:
		return seat.view if seat != null and seat.arena == arena and arena != null else Perspective.of_player(ArenaMatch.HUMAN)
## The shared battle screen the overlays are drawn through (sw-3kdx): not
## hosted (sw-iyvk), it draws into _view with the seat's overlay items.
var battle: BattleScreen
## Its perspective picker, in the top bar.
var _view_pick: PerspectivePicker:
	get:
		return battle.view_pick if battle != null else null
## The playback frame the card was last built for (-1 none).
var _card_frame: int = -1
var _turn_label: Label
var _banner: Label
var _mine_box: VBoxContainer
var _theirs_box: VBoxContainer
var _plan_box: VBoxContainer
var _notes: Label
## The match's log as the playback reaches each moment (sw-iqz6.12).
var _log: PlaybackLog
## The squads the log's hovered or pinned line names, ringed instead of the
## selection while set (sw-iqz6.12).
var log_marked: Array = []
var _told_rec: Dictionary = {}
var _told: Array = []
var _log_frame: int = -2
var _fight: Button
var _end_title: Label
var _end_line: Label
var intents: Dictionary = {}
var _intent_labels: Dictionary = {}
var _bars: Dictionary = {}
## The screen's layer over the view (intents, ground tags, command marks).
var _layer: JudgementLayer:
	get:
		return battle.layer if battle != null else null
var _judge_toggle: CheckButton
## Draw how the stats fuzz each intent (optimal vs judged bands) on the field.
var show_judgement: bool = false
## Placing a creature in your deploy arc (sw-l1su.68): "" (not placing),
## "lead:<key>" (a first creature, before turn 1), "switch" (where the
## switch-in lands) or "fill:<slot>" (who fills a slot a faint emptied).
## Chosen points: the lead's in ArenaMatch.deploy, the switch's as
## plan_switch["at"], a fill's as plan_fills["at_<slot>"]. Part of the plan
## (ArenaPlan.placing, sw-3kdx), so the seat's deploy overlay sees it.
var placing: String:
	get:
		return _orders().placing
	set(v):
		_orders().placing = v
		# The marker by the pointer shows only while something is placed.
		if v.is_empty() and _view != null:
			_view.place_mark = {}
## Battlefield commands (sw-l1su.87): the own creature selected on the
## field ("" none), and an order or ability chosen from the radial that
## still waits for its target ({} none; see aim_at).
var picked: String = ""
var aiming: Dictionary = {}
## A right press held this long opens the radial (picked on release).
const HOLD_S: float = 0.25
## A creature is under the pointer within this many pixels of its centre.
const PICK_PX: float = 22.0
## The screen's ring (BattleScreen.radial), placed over this whole screen.
var _radial: ReactionRadial:
	get:
		return battle.radial if battle != null else null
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
## The arrangement of the battle screen's frames (sw-l1su.89).
var _layout: UiLayout
## The selected creature's card: the war room's BattlePanel (sw-l1su.89).
var _squad_panel: BattlePanel
## Own creatures selected on the battlefield (sw-l1su.90), keys; `picked`
## is the one the radial and the card are about (the last clicked).
var selection: PackedStringArray = PackedStringArray()
## The screen's keys (DefaultKeys.arena, GUIDE; sw-l1su.91).
var keys: GuideKeys


## Whether the battle (not the recruit window) shows.
func in_battle() -> bool:
	return _battle != null and _battle.visible


## The match as a BattleSeat (sw-4upn.11): the port the shared battle screen
## reads and deploys through (port() keeps it on the current match).
var seat: ArenaSeat
## The end panel offers the main menu (the setup screen has one to go to).
var offer_menu: bool = false


func _build_battle_screen() -> void:
	_battle = _build_battle()
	_battle.visible = false
	_end = _build_end()
	_end.visible = false
	add_child(_battle)
	add_child(_end)
	# The screen's ring over the whole screen, so its labels may spill past
	# the battlefield (sw-l1su.87); it takes pointer positions in the view's
	# coordinates. Its picks come back as BattleScreen.creature_acted.
	battle.radial.name = "Radial"
	add_child(battle.radial)
	keys = DefaultKeys.arena()
	keys.on(&"end_turn", _on_end_turn_key)
	keys.on(&"deselect_all", func() -> void: _battle_key(func() -> void: select_keys([])))
	keys.on(&"select_all", func() -> void: _battle_key(select_all))
	keys.on(&"next_squad", func() -> void: _battle_key(cycle_selection.bind(1)))
	keys.on(&"previous_squad", func() -> void: _battle_key(cycle_selection.bind(-1)))
	var pan := KeyPan.new(keys, _battle_keys_free)
	pan.panned.connect(func(by: Vector2) -> void: _view.pan_camera(by))
	add_child(pan, false, INTERNAL_MODE_FRONT)  # a helper: the windows stay the last child
	# A click on an order or picker button does not leave Space on that button (sw-iqz6.7).
	add_child(ClickFocus.new(), false, INTERNAL_MODE_FRONT)
	keys.on(&"zoom_in", func() -> void: _battle_key(func() -> void: _view.zoom_camera(1.25, _view.size * 0.5)))
	keys.on(&"zoom_out", func() -> void: _battle_key(func() -> void: _view.zoom_camera(0.8, _view.size * 0.5)))
	keys.on(&"arrange_panels", func() -> void: _battle_key(func() -> void:
		if _layout != null and _layout.frames != null:
			_layout.frames.toggle_arranging()))
	keys.enable(self)
	_fight.tooltip_text = "Play the turn with these orders (%s)" % keys.text_of(&"end_turn")


func _battle_unhandled_input(event: InputEvent) -> void:
	if not in_battle() or not event.is_pressed() or event.is_echo() or not event.is_action("ui_cancel"):
		return
	# Esc stops placing first (keeping the plan's default point); a drag is not placing.
	if placing != "" and placing != "drag":
		cancel_placing()
		get_viewport().set_input_as_handled()
	elif not _end.visible and can_command() and cancel_command():
		get_viewport().set_input_as_handled()
	elif _end.visible:
		show_recruit()
		get_viewport().set_input_as_handled()


## Shows match `m` (a new one or a loaded one) with `note` in the notes; with
## `replay`, plays every turn so far from the start first.
func open_battle(m: ArenaMatch, note: String, replay: bool = false) -> void:
	arena = m
	_battle.visible = true
	_enter_battle()
	if replay and arena.turn > 0:
		_rec = arena.watch(view)
		play_pos = 0.0
		playing = true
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
		seat.templates = templates
		seat.orders.name_of = func(k: String) -> String: return _name(String(arena.creature(k)["creature"]))
		if battle != null:
			battle.seat = seat
			battle.planning.planners.clear()
			# The vocabulary's command keys go up as BattleScreen.creature_key.
			battle.planning.listen_vocabulary()
	return seat


## Leaves the battle (the recruit window opens): playback stops, the screen hides.
func close_battle() -> void:
	playing = false
	_end.visible = false
	_battle.visible = false


## A line in the battle's notes (the setup screen's messages while it shows).
func battle_note(text: String) -> void:
	_notes.text = text


func _exit_tree() -> void:
	if keys != null:
		keys.disable(self)


## Runs a battle key's `fn` while the battle screen has the keys.
func _battle_key(fn: Callable) -> void:
	if _battle_keys_free():
		fn.call()


## Whether the battle screen shows and the keyboard is not on a button (Space
## there presses the button; sw-l1su.91).
func _battle_keys_free() -> bool:
	return in_battle() and not (_end != null and _end.visible) \
		and not (get_viewport() != null and get_viewport().gui_get_focus_owner() is BaseButton)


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


## Shows the battle screen for `arena` (a new match or a loaded one): plans
## and selection cleared, the view's colours and names from the content.
func _enter_battle() -> void:
	_end.visible = false
	_orders().reset()
	placing = ""
	_rec = {}
	port().view = Perspective.of_player(ArenaMatch.HUMAN)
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
	# The shared battle screen this hosts (sw-iyvk): the seat is the match's
	# (port), given at each match; the arena's own pointer input stays here.
	battle = BattleScreen.new()
	battle.name = "BattleScreen"
	battle.hosted = true
	battle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle.playing = func() -> bool: return playing
	battle.observer = func(_eid: int) -> Dictionary: return observed()
	battle.perspective_changed.connect(_on_perspective_changed)
	battle.creature_acted.connect(command)
	battle.creature_key.connect(key_command)
	root.add_child(battle)
	top.add_child(battle.view_pick)
	var arrange := _small_button("Arrange panels", "Move, resize, fold and group the panels ({key.arrange_panels}); again to finish", func() -> void:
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
	_fight.pressed.connect(fight_turn)
	top.add_child(_fight)
	_view = ContextView.new()
	_view.name = "View"
	_view.art = BehaviourWorkshop.art_for(BattleCatalog.PACKAGE)
	_view.title = ""
	battle.draw_into(_view)
	# Callouts at the creatures as a turn plays (sw-iqz6.12): the arena's only.
	_view.callouts_on = true
	_view.tell_names_of = tell_names
	_view.gui_input.connect(_on_view_input)
	_view.mouse_exited.connect(func() -> void: _view.place_mark = {})
	_view.battle_pressed.connect(_on_battle_pressed)
	_view.battle_box.connect(_on_battle_box)
	_view.deploy_dragged.connect(_on_deploy_dragged)
	_view.set_drag_forwarding(Callable(), _field_can_drop, _field_drop)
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
	var notes_box := VBoxContainer.new()
	notes_box.name = "NotesPanel"
	notes_box.add_child(_notes)
	_log = PlaybackLog.new()
	_log.name = "PlaybackLog"
	_log.squads_marked.connect(_on_log_marked)
	notes_box.add_child(_log)
	_squad_panel = BattlePanel.new()
	_squad_panel.name = "SquadPanel"
	var panels := {"map": _view, "top_bar": top, "lineup": lineup_box, "orders": orders, "opponent": _theirs_box,
		"notes": notes_box, "squad": _squad_panel}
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
	var on := String((_overlay().get("ground", {}) as Dictionary).get(String(c["key"]), ""))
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
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	var fill := StyleBoxFlat.new()
	var frac := float(c["hp"]) / maxf(float(c["hp_max"]), 1.0)
	fill.bg_color = Color("74d18a") if frac > 0.5 else (Color("f2c14e") if frac > 0.25 else Color("e5534b"))
	bar.add_theme_stylebox_override("fill", fill)
	col.add_child(bar)
	col.add_child(UiTheme.label("HP %d/%d" % [int(c["hp"]), int(c["hp_max"])], "CaptionDimLabel"))
	var chips := String((_overlay().get("chips", {}) as Dictionary).get(String(c["key"]), ""))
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
	_make_draggable(row, c)
	return row


## Matchup chips for opponent creature `key` on the field (sw-l1su.39;
## ArenaOverlays.matchup_chips, the seat's overlay "chips").
func matchup_chips(key: String) -> String:
	return ArenaOverlays.matchup_chips(arena, templates, key)


## The seat's overlay items of the last draw (BattleScreen.overlay).
func _overlay() -> Dictionary:
	return battle.overlay if battle != null else {}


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
	_fight.visible = not arena.is_over()
	_banner.text = forced_banner()
	_banner.visible = not _banner.text.is_empty()
	for box: VBoxContainer in [_mine_box, _theirs_box]:
		for c in box.get_children():
			c.queue_free()
	_intent_labels = {}
	_bars = {}
	# The seat's overlay items first: the cards read their ground tags and
	# matchup chips from them (BattleScreen.overlay).
	_show_view()
	for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
		_mine_box.add_child(_battle_card(c))
	for c: Dictionary in arena.lineup(ArenaMatch.AI):
		_theirs_box.add_child(_battle_card(c))
	_fill_plan()
	_fight.disabled = playing or arena.is_over()
	refresh_intents(true)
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
## `drawn`: the view was just drawn with the current plan (skip redrawing).
func refresh_intents(drawn: bool = false) -> void:
	if arena == null:
		return
	# The seat supplies the readings, the forecast, the arcs and the ground
	# tags; the shared screen draws them (sw-3kdx, ArenaOverlays).
	if not drawn:
		_show_view()
	intents = _overlay().get("readings", {})
	for key: String in intents:
		var rd: Dictionary = intents[key]
		if _bars.has(key) and is_instance_valid(_bars[key]):
			(_bars[key] as SimplBars).set_pools(rd.get("pools", {}))
		if _intent_labels.has(key) and is_instance_valid(_intent_labels[key]):
			var l: Label = _intent_labels[key]
			l.text = intent_line(rd) + now_line(key)
			l.tooltip_text = "\n".join(rd.get("why", PackedStringArray()))
			l.add_theme_color_override("font_color", JudgementLayer.OBEY_COLORS.get(String(rd.get("obey", "obeys")), Color.WHITE))
	_show_command()
	_refresh_card()


## Starts placing `what` (see `placing`): the next click inside your arc on
## the battlefield sets its point. A right-click or Esc stops it and keeps the
## plan with its default landing point (cancel_placing).
func start_placing(what: String) -> void:
	placing = what
	_notes.text = _placing_note(what)
	_show_view()


## Stops placing. A switch or a fill keeps its creature, with its default
## landing point, and the notes line says so.
func cancel_placing() -> void:
	var was := placing
	placing = ""
	_notes.text = _kept_note(was)
	_show_view()


## Moves the placing marker (ContextView.place_mark) to view point `px`: the
## pointer, or a card dragged over the field. Its tip says whether that point is
## inside your deploy arc. Nothing while not placing.
func place_hover(px: Vector2) -> void:
	if arena == null or _view == null or placing.is_empty():
		return
	_show_placing(px, _view.to_battle(px))


## The placing marker at view pixels `px`, where battlefield point `m` is.
func _show_placing(px: Vector2, m: Vector2) -> void:
	_view.place_mark = {"at": px, "text": _name_of_key(_placing_key()),
		"inside": arena.in_deploy_arc(ArenaMatch.HUMAN, m)}


## The creature key being placed: a lead's, a fill's, the switch-in's or the
## one dragged ("" none).
func _placing_key() -> String:
	if placing == "drag":
		return dragging
	if placing.begins_with("lead:"):
		return placing.substr(5)
	if placing == "switch":
		return String(plan_switch.get("in", ""))
	if placing.begins_with("fill:"):
		return String(plan_fills.get(int(placing.substr(5)), ""))
	return ""


func _name_of_key(key: String) -> String:
	if arena == null or key.is_empty():
		return "it"
	return _name(String(arena.creature(key)["creature"]))


## Who is in slot `slot` for the notes: the one on the field, or (`fallen`) the
## one a faint emptied it for.
func _slot_who(slot: int, fallen: bool) -> String:
	if arena != null:
		for c: Dictionary in arena.lineup(ArenaMatch.HUMAN):
			if int(c["slot"]) == slot and bool(c["fainted"] if fallen else c["on_field"]):
				return _name(String(c["creature"]))
	return "the empty slot"


## The notes line while placing `what`: what is placed, and for whom.
func _placing_note(what: String) -> String:
	var who := _name_of_key(_placing_key())
	if what == "switch":
		return "Placing %s for %s: click inside your blue deploy arc where it lands. Right-click or Esc keeps its default landing point." % [who, _slot_who(int(plan_switch.get("slot", -1)), false)]
	if what.begins_with("fill:"):
		var slot := int(what.substr(5))
		return "Placing %s into slot %d for %s: click inside your blue deploy arc. Right-click or Esc keeps its default landing point." % [who, slot, _slot_who(slot, true)]
	return "Placing %s: click inside your blue deploy arc where it starts. Right-click or Esc to stop." % who


## The notes line after placing `was` is stopped without a point.
func _kept_note(was: String) -> String:
	if was == "switch" and not plan_switch.is_empty():
		return "Stopped placing. %s for %s keeps its default landing point." % [_name_of_key(String(plan_switch["in"])), _slot_who(int(plan_switch["slot"]), false)]
	if was.begins_with("fill:"):
		return "Stopped placing. %s keeps its default landing point." % _name_of_key(String(plan_fills.get(int(was.substr(5)), "")))
	return ""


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
	var mm := event as InputEventMouseMotion
	if mm != null:
		place_hover(mm.position)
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


## The forecast (ArenaForecast.of) laid out for the battle view
## (ArenaOverlays.forecast_view, the seat's overlay "forecast").
func forecast_view(fc: Dictionary) -> Dictionary:
	return ArenaOverlays.forecast_view(arena, templates, fc)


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


## Turns the battlefield's judgement overlay on or off.
func set_show_judgement(on: bool) -> void:
	show_judgement = on
	if _judge_toggle != null:
		_judge_toggle.set_pressed_no_signal(on)
	if battle != null:
		battle.set_show_judgement(on)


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
		var how := UiTheme.label("Drag your creatures on the field to where they start, or:", "SmallDimLabel", true)
		how.name = "DragHint"
		_plan_box.add_child(how)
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
			# Picking who goes in starts placing at once; the default point is the slot's stand.
			plan_fills.erase("at_%d" % s_slot)
			_fill_plan()
			start_placing("fill:%d" % s_slot))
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
		# A pick starts placing at once, at the default point until one is clicked.
		# "No switch" stops a switch being placed (a fill in progress is left alone).
		plan_switch = (sw_opts[i] as Dictionary).duplicate()
		sw_place.disabled = plan_switch.is_empty()
		if plan_switch.is_empty():
			if placing == "switch":
				placing = ""
				_notes.text = ""
				_show_view()
		else:
			start_placing("switch")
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
	_play_tps = (float(arena.run.frame_turn.size() - 1) - play_pos) / PLAY_SECONDS
	playing = true
	var lines := PackedStringArray(["Turn %d." % arena.turn])
	lines.append_array(arena.notes)
	_notes.text = "\n".join(lines)
	refresh_log()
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


## The names a playback record `rec` tells by (PlaybackTell.build): each
## creature's squad id to its name, and the moves, abilities and statuses it
## names to theirs.
func tell_names(rec: Dictionary) -> Dictionary:
	var names := {}
	if arena == null or arena.run == null:
		return names
	for k: String in arena.run.sids:
		names[int(arena.run.sids[k])] = display_name(k)
	for list: String in ["facts", "marks"]:
		for m: Array in rec.get(list, []):
			var d: Dictionary = m[2]
			for key: String in ["ability", "move", "bundle"]:
				var id := String(d.get(key, ""))
				if id != "" and not names.has(id) and templates.has(id):
					names[id] = String(templates.values_of(id).get("name", id))
	return names


## The match log's lines by the moment shown (all of them when nothing
## plays): PlaybackTell's lines of the whole match's record as the watched
## view saw it, with a heading where each turn starts.
func log_entries() -> Array:
	if arena == null or arena.run == null or arena.turn <= 0:
		return []
	var rec := _rec if not _rec.is_empty() else arena.watch(view)
	if not is_same(rec, _told_rec):
		_told_rec = rec
		_told = PlaybackTell.build(rec, tell_names(rec))["log"]
	var frame := float(play_frame()) if playing else INF
	var ft: PackedInt64Array = arena.run.frame_turn
	# Every turn reached gets its heading, a quiet one (creatures closing in)
	# included.
	var reached: int = arena.turn
	if playing and play_frame() >= 0 and play_frame() < ft.size():
		reached = ft[play_frame()]
	var out: Array = []
	var turn := 0
	for l: Dictionary in PlaybackTell.told(_told, frame):
		var f := int(l["frame"])
		var t: int = ft[f] if f < ft.size() else turn
		while turn < t:
			turn += 1
			out.append({"text": "Turn %d" % turn, "squads": [], "heading": true})
		out.append(l)
	while turn < reached:
		turn += 1
		out.append({"text": "Turn %d" % turn, "squads": [], "heading": true})
	return out


## Shows the log up to the moment shown.
func refresh_log() -> void:
	if _log == null:
		return
	var f := play_frame() if playing else -1
	if f == _log_frame and playing:
		return
	_log_frame = f
	_log.show_lines(log_entries())
	# Each card's line follows the moment too: its intent, then what it was
	# last seen doing.
	for key: String in _intent_labels:
		if intents.has(key) and is_instance_valid(_intent_labels[key]):
			(_intent_labels[key] as Label).text = intent_line(intents[key]) + now_line(key)


## While a turn plays: a new line, "Now: " and the latest log line that names creature
## `key` up to the moment shown ("" when nothing plays or nothing names it).
func now_line(key: String) -> String:
	if not playing or arena == null or arena.run == null or not arena.run.sids.has(key) or _told.is_empty():
		return ""
	var said := PlaybackTell.latest(_told, float(play_frame()), int(arena.run.sids[key]))
	return "" if said.is_empty() else "\n" + Words.say("tell.now", {"line": said})


func _on_log_marked(squads: Array) -> void:
	log_marked = squads
	if not playing:
		_show_view()


## The squads the view rings: those a log line marks, else the selection's.
func _ringed() -> Array:
	if not log_marked.is_empty():
		return log_marked.duplicate()
	var sids := []
	for k: String in selection:
		if arena.run.sids.has(k):
			sids.append(int(arena.run.sids[k]))
	return sids


## Skips the rest of the turn's playback.
func finish_playback() -> void:
	if not playing:
		return
	play_pos = float(arena.run.frame_turn.size() - 1)
	_process(0.0)


func _process(delta: float) -> void:
	# The view's clock (walk cycles, field sweeps, the ambient pulse) runs at the
	# playback speed while a turn plays, so it slows with the ticks (sw-iqz6.10).
	var speed := float(GameSettings.value("arena_speed"))
	if battle != null and battle.view != null:
		battle.view.clock_rate = speed if playing else 1.0
	if not playing or arena == null or _rec.is_empty():
		return
	var last := float(arena.run.frame_turn.size() - 1)
	play_pos = minf(play_pos + delta * _play_tps * speed, last)
	battle.select_squads(port().eid, _ringed())
	battle.show_frame(port().eid, _rec, play_pos / maxf(last, 1.0), observed())
	if play_frame() != _card_frame:
		_card_frame = play_frame()
		_refresh_card()  # the card follows the moment shown
		refresh_log()
	if play_pos >= last:
		playing = false
		refresh_log()
		_show_view()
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
		rematch())
	again.name = "Rematch"
	again.theme_type_variation = &"PrimaryButton"
	acts.add_child(again)
	var other := _small_button("New lineup", "Back to the recruit window", show_recruit)
	other.name = "NewLineup"
	acts.add_child(other)
	var stay := _small_button("Look at the field", "Close this and look at the last turn", hide_end)
	stay.name = "Look"
	acts.add_child(stay)
	if offer_menu:
		var menu := _small_button(tr("menu.back_to_menu"), "", back_to_menu)
		acts.add_child(menu)
	return shade


## Closes the end panel (to look at the field).
func hide_end() -> void:
	_end.visible = false


func show_end() -> void:
	var w := arena.winner()
	_end_title.text = "Victory" if w == ArenaMatch.HUMAN else ("Defeat" if w == ArenaMatch.AI else "Draw")
	SoundDeck.play({ArenaMatch.HUMAN: "victory", ArenaMatch.AI: "defeat"}.get(w, "fell"))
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
	return arena != null and in_battle() and not playing and not arena.is_over()


## The creature on the field under `screen` (the view's coordinates): the
## nearest within PICK_PX of its drawn centre, of either side; "" none.
func creature_at(screen: Vector2) -> String:
	var best := ""
	var best_d := PICK_PX
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in arena.lineup(p):
			if not c["on_field"]:
				continue
			var d := _view.to_view(arena.start_pos(String(c["key"]))).distance_to(screen)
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
		open_radial(key, key, null, _view.to_view(arena.start_pos(key)), "click")
	elif r.has("act"):
		command(key, r["act"])


## Opens the radial for creature `key` about `target` or `point` at
## `screen` (the view's coordinates), "click" or "hold" (ReactionRadial.mode).
func open_radial(key: String, target: String, point: Variant, screen: Vector2, how: String) -> bool:
	if arena == null:
		return false
	port()
	return battle.open_creature_ring(key, target, point, screen, how, _view.get_global_rect().position - _radial.get_global_rect().position)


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
	if battle == null:
		return
	if arena != null and not picked.is_empty() and not arena.creature(picked)["on_field"]:
		picked = ""
		aiming = {}
	if _radial != null and not can_command():
		_radial.close()
		aiming = {}
	var cmd := {}
	if arena != null and not picked.is_empty() and can_command():
		cmd["picked"] = arena.start_pos(picked)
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
						targets.append(arena.start_pos(String(c["key"])))
			cmd["aim"] = String(aiming.get("kind", ""))
			if kind == "ability":
				cmd.merge(targeting(picked, String(aiming.get("id", ""))))
		cmd["targets"] = targets
	battle.show_command(cmd)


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
				units.append({"at": arena.start_pos(String(c["key"])), "mine": p == ArenaMatch.HUMAN})
	return {"range": float(info["range"]), "radius": float(info["radius"]), "line_m": line, "units": units,
		"affects": "allies" if aim == "ally" else ("foes" if aim == "foe" else "all")}


# --- what lasts (sw-l1su.88) --------------------------------------------------

## What lasts on the battlefield now (sw-l1su.88, .94): the battle view
## draws it for every battle (ContextView.ongoing_items, OngoingMarks); this
## reads it back: {"effects": [...], "ground": [...]}. `frame` (>= 0) shows
## that frame of the turn being played back first.
func ongoing_view(frame: int = -1) -> Dictionary:
	if frame >= 0 and not _rec.is_empty():
		_view.show_playback_frame(_rec, frame, port().observe_frame(port().eid, frame))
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
var forecast_marks: Dictionary:
	get:
		return _overlay().get("forecast", {})
var deploy_marks: Dictionary:
	get:
		return _overlay().get("deploy", {})


## The battlefield as the player sees it (sw-l1su.90): the HUMAN side's
## observation (fog as in any battle), the selected creatures ringed with
## their weapon range and sight and the fire cues, as the war room draws them.
func _show_view() -> void:
	if arena == null or _view == null or battle == null:
		return
	port()
	battle.select_squads(seat.eid, _ringed())
	battle.show_battle(seat.eid, int(arena.run.sids[inspected]) if arena.run.sids.has(inspected) else -1)


## What the shown view knows of the match: now, or while a turn plays out at
## the moment shown (sw-45su.5). Squads are named so two of the same creature
## are told apart (sw-l1su.92).
func observed() -> Dictionary:
	return port().observe_frame(port().eid, play_frame())


## The playback frame shown, -1 while nothing plays.
func play_frame() -> int:
	if not playing or _rec.is_empty():
		return -1
	return RelationTip.frame_at(_rec, play_pos / maxf(float(arena.run.frame_turn.size() - 1), 1.0))


## Shows the battle through another perspective: the moment, the camera and
## the selection stay. Refused while the match runs (ArenaMatch.may_view).
func view_as(to: Perspective) -> void:
	if arena == null or battle == null:
		return
	battle.pick_perspective(to)


## The seat now observes through `to` (BattleScreen.perspective_changed):
## the turn playing out is watched again through it.
func _on_perspective_changed(_to: Perspective) -> void:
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
	return ArenaOverlays.display_name(arena, templates, key)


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
		if c["on_field"] and rect.has_point(arena.start_pos(String(c["key"]))):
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
	if _squad_panel == null or arena == null or not in_battle():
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

## The ground under creature `key` (ArenaOverlays.ground_tag): "Mud",
## "Open ground · L2". The seat's overlay draws it beside the creature.
func ground_tag(key: String) -> String:
	return ArenaOverlays.ground_tag(arena, templates, key)


## Whether the player sees creature `key` now (own, or a foe in sight): the
## seat's overlay tags the ground of exactly those.
func _sees(key: String) -> bool:
	return (_overlay().get("ground", {}) as Dictionary).has(key)
