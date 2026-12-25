class_name SkirmishSetup
extends UiWindow
## Skirmish setup (GDD 08 §8.5, sw-nlv4.7): its own overlay over the main
## menu, defaults filled in (what was played last this session). The opponent
## is a style (a controller_profile) and a difficulty (laid over it),
## each with a one-line player-facing description at rest and the numbers
## (ProfileCard) on hover; the map with its preview (MapPreviewBox); the seed
## under an "Advanced" disclosure, closed by default and remembered for the
## session. Start and Back are pinned (GDD 08 §8.2). Presentation only: it
## emits the choice and the menu starts the match.
##
## Kind (sw-l1su.95.3): a campaign on a world map (the war room), or a
## battle-only skirmish: two teams on one field, set up from the arena
## package's data (format, each side's team: a saved team sheet, a random
## draw or, for the player, recruiting in the arena; the opponent's AI
## handler profile). It plays in the Creature Arena screen.

signal start_requested(profile: String, map: String, seed_value: int, difficulty: String)
## A battle-only skirmish: {"format", "mine", "theirs" (creature IDs; []:
## recruit / drawn by the handler), "profile", "seed"}.
signal battle_requested(setup: Dictionary)

const CAMPAIGN := 0
const BATTLE := 1

## Whether Advanced was open last time (GDD 08 §8.3: collapsible sections
## remember the player's last state).
static var advanced_open: bool = false
## What the last campaign skirmish was started with this session (`choice`);
## the setup opens on it.
static var last: Dictionary = {}

var profiles: PackedStringArray = PackedStringArray()
var difficulties: PackedStringArray = PackedStringArray()
var maps: PackedStringArray = PackedStringArray()
var start_button: Button
var preview: MapPreviewBox
var _templates: TemplateTable
var _profile_pick: OptionButton
var _profile_line: UiHelpLine
var _difficulty_pick: OptionButton
var _difficulty_line: UiHelpLine
var _map_pick: OptionButton
var _advanced: Button
var _advanced_box: Control
var _seed: SpinBox
var _kind: OptionButton
var _campaign_rows: Array[Control] = []
var _battle_box: VBoxContainer
var _format_pick: OptionButton
var _mine_pick: OptionButton
var _handler_pick: OptionButton
var _theirs_pick: OptionButton
## Battle-only choices, as IDs per picker item: formats, team choices
## (BattleCatalog.skirmish_lineup: "" recruit or drawn, RANDOM_TEAM, a team
## sheet ID), handler profiles.
var formats: PackedStringArray = PackedStringArray()
var mine_choices: PackedStringArray = PackedStringArray()
var their_choices: PackedStringArray = PackedStringArray()
var handlers: PackedStringArray = PackedStringArray()


## Opens the setup over `over`'s screen: `profile_ids`, `map_ids` and
## `difficulty_ids` are template ids in menu order.
static func open_over(over: Node, templates: TemplateTable, profile_ids: PackedStringArray,
		map_ids: PackedStringArray, difficulty_ids: PackedStringArray = PackedStringArray()) -> SkirmishSetup:
	var w := SkirmishSetup.new()
	w.name = "Skirmish"
	w.id = &"skirmish"
	w._templates = templates
	w.profiles = profile_ids
	w.maps = map_ids
	w.difficulties = difficulty_ids
	w._build()
	UiRoot.of(over).open(w)
	return w


func _name(id: String) -> String:
	return String(_templates.values_of(id).get("name", id)) if _templates != null and _templates.has(id) else id


func _build() -> void:
	var col := dialog(520)
	col.theme_type_variation = &"FormGap"
	col.add_child(UiTheme.label(tr("menu.skirmish"), "HeadingLabel"))
	col.add_child(UiTheme.label(tr("menu.skirmish.kind"), "DimLabel"))
	_kind = OptionButton.new()
	_kind.name = "Kind"
	_kind.add_item(tr("menu.skirmish.campaign"))
	_kind.add_item(tr("menu.skirmish.battle"))
	_kind.tooltip_text = tr("menu.skirmish.kind.tip")
	_kind.item_selected.connect(func(i: int) -> void: show_kind(i))
	col.add_child(_kind)
	var who := HBoxContainer.new()
	who.name = "Who"
	who.theme_type_variation = &"FormGap"
	_profile_pick = _picker(_half(who), "Opponent", tr("menu.opponent"))
	for id in profiles:
		_profile_pick.add_item(_name(id))
	_profile_pick.item_selected.connect(func(_i: int) -> void: _describe())
	var right := _half(who)
	_difficulty_pick = _picker(right, "Difficulty", tr("menu.difficulty"))
	for id in difficulties:
		_difficulty_pick.add_item(_name(id))
		if bool(_templates.values_of(id).get("default", false)):
			_difficulty_pick.select(_difficulty_pick.item_count - 1)
	_difficulty_pick.item_selected.connect(func(_i: int) -> void: _describe())
	right.visible = not difficulties.is_empty()
	col.add_child(who)
	_profile_line = _help_line("OpponentLine", profiles_in_words())
	col.add_child(_profile_line)
	_difficulty_line = _help_line("DifficultyLine", difficulties_in_words())
	_difficulty_line.visible = not difficulties.is_empty()
	col.add_child(_difficulty_line)
	var map_label := UiTheme.label(tr("menu.map"), "DimLabel")
	col.add_child(map_label)
	_map_pick = OptionButton.new()
	_map_pick.name = "Map"
	for id in maps:
		_map_pick.add_item(_name(id))
	_map_pick.item_selected.connect(func(_i: int) -> void: _describe_map())
	col.add_child(_map_pick)
	preview = MapPreviewBox.new()
	preview.setup(_templates)
	preview.roll_requested.connect(roll_seed)
	col.add_child(preview)
	_campaign_rows = [who, _profile_line, map_label, _map_pick, preview]
	if not difficulties.is_empty():
		_campaign_rows.append(_difficulty_line)
	_battle_box = _build_battle()
	col.add_child(_battle_box)
	_advanced = Button.new()
	_advanced.name = "Advanced"
	_advanced.flat = true
	_advanced.toggle_mode = true
	_advanced.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_advanced.toggled.connect(_show_advanced)
	col.add_child(_advanced)
	var seed_row := HBoxContainer.new()
	seed_row.name = "SeedRow"
	seed_row.theme_type_variation = &"MenuGap"
	var seed_label := UiTheme.label(tr("menu.seed"), "DimLabel")
	seed_label.tooltip_text = tr("menu.seed.tip")
	seed_label.mouse_filter = Control.MOUSE_FILTER_PASS
	seed_row.add_child(seed_label)
	_seed = SpinBox.new()
	_seed.name = "Seed"
	_seed.min_value = 1
	_seed.max_value = 999999
	_seed.value = 1
	_seed.tooltip_text = tr("menu.seed.tip")
	_seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed.value_changed.connect(func(_v: float) -> void: _describe_map())
	seed_row.add_child(_seed)
	var roll := Button.new()
	roll.name = "Random"
	roll.text = tr("menu.random")
	roll.tooltip_text = tr("menu.random.tip")
	roll.pressed.connect(roll_seed)
	seed_row.add_child(roll)
	_advanced_box = seed_row
	col.add_child(seed_row)
	add_action(tr("menu.back"), close, "Back")
	start_button = add_action(tr("menu.start"), start, "Start")
	start_button.theme_type_variation = &"PrimaryButton"
	if profiles.is_empty() or maps.is_empty():
		start_button.disabled = true
		start_button.tooltip_text = tr("menu.start.none")
	focus_target = start_button
	_advanced.button_pressed = advanced_open
	_show_advanced(advanced_open)
	show_kind(CAMPAIGN)
	_pick(profiles, _profile_pick, String(last.get("profile", "")))
	_pick(difficulties, _difficulty_pick, String(last.get("difficulty", "")))
	_pick(maps, _map_pick, String(last.get("map", "")))
	_describe()
	_describe_map()


## Half the width of row `box`, to hold a picker.
func _half(box: HBoxContainer) -> VBoxContainer:
	var half := VBoxContainer.new()
	half.theme_type_variation = &"FormGap"
	half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	half.size_flags_stretch_ratio = 1.0
	box.add_child(half)
	return half


func _help_line(node_name: String, texts: Array) -> UiHelpLine:
	var l := UiHelpLine.new()
	l.name = node_name
	l.theme_type_variation = &"DimLabel"
	l.reserve(PackedStringArray(texts))
	return l


## Another seed, at random.
func roll_seed() -> void:
	_seed.value = randi_range(int(_seed.min_value), int(_seed.max_value))


## The battle-only rows: format, your team, the opponent's handler and team.
func _build_battle() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = "BattleOnly"
	box.theme_type_variation = &"FormGap"
	for f: Dictionary in BattleCatalog.arena().formats():
		formats.append(String(f["id"]))
	handlers = BattleCatalog.arena().handler_profiles()
	var sheets := BattleCatalog.arena().team_sheets()
	mine_choices = PackedStringArray(["", BattleCatalog.RANDOM_TEAM])
	their_choices = PackedStringArray(["", BattleCatalog.RANDOM_TEAM])
	for sh: Dictionary in sheets:
		mine_choices.append(String(sh["id"]))
		their_choices.append(String(sh["id"]))
	var t := BattleCatalog.arena().loader.templates
	var name_of := func(id: String) -> String: return String(t.values_of(id).get("name", id)) if t.has(id) else id
	_format_pick = _picker(box, "Format", tr("menu.format"))
	for id in formats:
		_format_pick.add_item(name_of.call(id))
	_mine_pick = _picker(box, "YourTeam", tr("menu.your_team"))
	_handler_pick = _picker(box, "Handler", tr("menu.opponent"))
	for id in handlers:
		_handler_pick.add_item(name_of.call(id))
		_handler_pick.set_item_tooltip(_handler_pick.item_count - 1, String(t.values_of(id).get("text", "")))
	_theirs_pick = _picker(box, "TheirTeam", tr("menu.their_team"))
	for pick: OptionButton in [_mine_pick, _theirs_pick]:
		pick.add_item(tr("menu.team.recruit") if pick == _mine_pick else tr("menu.team.drawn"))
		pick.add_item(tr("menu.team.random"))
		for sh: Dictionary in sheets:
			pick.add_item(String(sh["name"]))
			pick.set_item_tooltip(pick.item_count - 1, "%s\n%s" % [sh["text"], ", ".join(Array(sh["team"]).map(name_of))])
	var i := formats.find("format_2v2")
	if i >= 0:
		_format_pick.select(i)
	return box


func _picker(box: VBoxContainer, node_name: String, text: String) -> OptionButton:
	box.add_child(UiTheme.label(text, "DimLabel"))
	var pick := OptionButton.new()
	pick.name = node_name
	pick.fit_to_longest_item = false  # as wide as its place, whatever it lists
	pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(pick)
	return pick


## Shows the campaign rows (CAMPAIGN) or the battle-only rows (BATTLE).
func show_kind(kind: int) -> void:
	_kind.select(kind)
	for c in _campaign_rows:
		c.visible = kind == CAMPAIGN
	_battle_box.visible = kind == BATTLE
	var ok := (not formats.is_empty() and not handlers.is_empty()) if kind == BATTLE else not (profiles.is_empty() or maps.is_empty())
	start_button.disabled = not ok
	start_button.tooltip_text = "" if ok else tr("menu.start.none")


func _show_advanced(on: bool) -> void:
	advanced_open = on
	_advanced.text = ("▼ " if on else "▶ ") + tr("menu.advanced")
	_advanced_box.visible = on


func _selected(ids: PackedStringArray, pick: OptionButton) -> String:
	return ids[pick.selected] if pick.selected >= 0 and pick.selected < ids.size() else ""


## The style's and the difficulty's lines at rest; the card (feel, limits,
## fuzz, think limit) on hover over them and their pickers.
func _describe() -> void:
	var id := _selected(profiles, _profile_pick)
	if id.is_empty() or _templates == null:
		_profile_line.text = ""
		_difficulty_line.text = ""
		return
	var level := _selected(difficulties, _difficulty_pick)
	var played := MatchDriver.opponent_values(_templates, id, level)
	_profile_line.text = ProfileCard.line(id, _templates.values_of(id))
	_difficulty_line.text = ProfileCard.difficulty_line(level, _templates.values_of(level)) if not level.is_empty() else ""
	var tip := tr("menu.opponent.tip") + "\n" + ProfileCard.text(played)
	for c: Control in [_profile_line, _profile_pick, _difficulty_line, _difficulty_pick]:
		c.tooltip_text = tip


## What each opponent offered is like, one line each.
func profiles_in_words() -> Array:
	return Array(profiles).map(func(id: String) -> String: return ProfileCard.line(id, _templates.values_of(id)))


## What each difficulty offered is like, one line each.
func difficulties_in_words() -> Array:
	return Array(difficulties).map(func(id: String) -> String: return ProfileCard.difficulty_line(id, _templates.values_of(id)))


func _describe_map() -> void:
	preview.show_map(_selected(maps, _map_pick), int(_seed.value))


## The chosen opponent, map and seed.
func choice() -> Dictionary:
	return {"profile": _selected(profiles, _profile_pick), "difficulty": _selected(difficulties, _difficulty_pick),
		"map": _selected(maps, _map_pick), "seed": int(_seed.value)}


## The battle-only setup as chosen (battle_requested's): each side's team
## resolved now (BattleCatalog.skirmish_lineup), so the same choices and seed
## give the same battle.
func battle_choice() -> Dictionary:
	var fmt := _selected(formats, _format_pick)
	var handler := _selected(handlers, _handler_pick)
	var seed_number := int(_seed.value)
	return {"format": fmt, "profile": handler, "seed": seed_number,
		"mine": BattleCatalog.arena().skirmish_lineup(_selected(mine_choices, _mine_pick), fmt, BattleCatalog.DEFAULT_PROFILE, seed_number * 31 + 7),
		"theirs": BattleCatalog.arena().skirmish_lineup(_selected(their_choices, _theirs_pick), fmt, handler, seed_number),
		# A saved team sheet's per-creature loadouts (sw-4upn.12), aligned
		# with each side's lineup; [] when a side is not a saved team.
		"mine_loadouts": BattleCatalog.arena().skirmish_loadouts(_selected(mine_choices, _mine_pick), fmt),
		"theirs_loadouts": BattleCatalog.arena().skirmish_loadouts(_selected(their_choices, _theirs_pick), fmt)}


## Picks battle-only choices by ID (for the tour and tests); an empty
## argument leaves that picker as it is.
func pick_battle(fmt: String = "", mine: String = "", theirs: String = "", handler: String = "") -> void:
	show_kind(BATTLE)
	for pair: Array in [[formats, _format_pick, fmt], [mine_choices, _mine_pick, mine], [their_choices, _theirs_pick, theirs], [handlers, _handler_pick, handler]]:
		var i := (pair[0] as PackedStringArray).find(pair[2])
		if not String(pair[2]).is_empty() and i >= 0:
			(pair[1] as OptionButton).select(i)


## Selects `id` in `pick`, whose items are `ids`; an unknown one changes
## nothing.
func _pick(ids: PackedStringArray, pick: OptionButton, id: String) -> void:
	var i := ids.find(id)
	if i >= 0:
		pick.select(i)


## Picks an opponent by id, and a difficulty (for the tour and tests).
func pick_profile(profile_id: String, difficulty_id: String = "") -> void:
	_pick(profiles, _profile_pick, profile_id)
	_pick(difficulties, _difficulty_pick, difficulty_id)
	_describe()


## Picks a map by id (for the tour and tests).
func pick_map(map: String) -> void:
	_pick(maps, _map_pick, map)
	_describe_map()


func start() -> void:
	if start_button.disabled:
		return
	if _kind.selected == BATTLE:
		battle_requested.emit(battle_choice())
		return
	last = choice()
	start_requested.emit(String(last["profile"]), String(last["map"]), int(last["seed"]), String(last["difficulty"]))
