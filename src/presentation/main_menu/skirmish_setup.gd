class_name SkirmishSetup
extends UiWindow
## Skirmish setup (GDD 08 §8.5, sw-nlv4.7): its own overlay over the main
## menu, defaults filled in. The opponent with a one-line player-facing
## description at rest and the profile's details (ProfileCard) on hover; the
## map; the seed under an "Advanced" disclosure, closed by default and
## remembered for the session. Start and Back are pinned (GDD 08 §8.2).
## Presentation only: it emits the choice and the menu starts the match.

signal start_requested(profile: String, map: String, seed_value: int)

## Whether Advanced was open last time (GDD 08 §8.3: collapsible sections
## remember the player's last state).
static var advanced_open: bool = false

var profiles: PackedStringArray = PackedStringArray()
var maps: PackedStringArray = PackedStringArray()
var start_button: Button
var _templates: TemplateTable
var _factory_map: String = ""
var _profile_pick: OptionButton
var _profile_line: Label
var _map_pick: OptionButton
var _advanced: Button
var _advanced_box: Control
var _seed: SpinBox


## Opens the setup over `over`'s screen: `profiles` and `maps` are template
## ids in menu order; `factory_map` gets the AI factory's note on hover.
static func open_over(over: Node, templates: TemplateTable, profile_ids: PackedStringArray,
		map_ids: PackedStringArray, factory_map: String = "") -> SkirmishSetup:
	var w := SkirmishSetup.new()
	w.name = "Skirmish"
	w.id = &"skirmish"
	w._templates = templates
	w.profiles = profile_ids
	w.maps = map_ids
	w._factory_map = factory_map
	w._build()
	UiRoot.of(over).open(w)
	return w


func _name(id: String) -> String:
	return String(_templates.values_of(id).get("name", id)) if _templates != null and _templates.has(id) else id


func _build() -> void:
	var col := dialog(520)
	col.theme_type_variation = &"FormGap"
	col.add_child(UiTheme.label(tr("menu.skirmish"), "HeadingLabel"))
	col.add_child(UiTheme.label(tr("menu.opponent"), "DimLabel"))
	_profile_pick = OptionButton.new()
	_profile_pick.name = "Opponent"
	for id in profiles:
		_profile_pick.add_item(_name(id))
	_profile_pick.item_selected.connect(func(_i: int) -> void: _describe())
	col.add_child(_profile_pick)
	_profile_line = UiTheme.label("", "DimLabel", true)
	_profile_line.name = "OpponentLine"
	_profile_line.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(_profile_line)
	col.add_child(UiTheme.label(tr("menu.map"), "DimLabel"))
	_map_pick = OptionButton.new()
	_map_pick.name = "Map"
	for id in maps:
		_map_pick.add_item(_name(id))
	_map_pick.item_selected.connect(func(_i: int) -> void: _describe_map())
	col.add_child(_map_pick)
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
	seed_row.add_child(_seed)
	var roll := Button.new()
	roll.name = "Random"
	roll.text = tr("menu.random")
	roll.tooltip_text = tr("menu.random.tip")
	roll.pressed.connect(func() -> void: _seed.value = randi_range(1, 999999))
	seed_row.add_child(roll)
	_advanced_box = seed_row
	col.add_child(seed_row)
	add_action(tr("menu.back"), close, "Back")
	start_button = add_action(tr("menu.start"), start, "Start")
	if profiles.is_empty() or maps.is_empty():
		start_button.disabled = true
		start_button.tooltip_text = tr("menu.start.none")
	focus_target = start_button
	_advanced.button_pressed = advanced_open
	_show_advanced(advanced_open)
	_describe()
	_describe_map()


func _show_advanced(on: bool) -> void:
	advanced_open = on
	_advanced.text = ("▼ " if on else "▶ ") + tr("menu.advanced")
	_advanced_box.visible = on


func _selected(ids: PackedStringArray, pick: OptionButton) -> String:
	return ids[pick.selected] if pick.selected >= 0 and pick.selected < ids.size() else ""


## The opponent's line at rest; its card (feel, handicap, fuzz, think limit)
## on hover over the line and the picker.
func _describe() -> void:
	var id := _selected(profiles, _profile_pick)
	if id.is_empty() or _templates == null:
		_profile_line.text = ""
		return
	var values := _templates.values_of(id)
	_profile_line.text = ProfileCard.line(id, values)
	var tip := tr("menu.opponent.tip") + "\n" + ProfileCard.text(values)
	_profile_line.tooltip_text = tip
	_profile_pick.tooltip_text = tip


func _describe_map() -> void:
	_map_pick.tooltip_text = tr("menu.map.factory_tip") if _selected(maps, _map_pick) == _factory_map and not _factory_map.is_empty() else ""


## The chosen opponent, map and seed.
func choice() -> Dictionary:
	return {"profile": _selected(profiles, _profile_pick), "map": _selected(maps, _map_pick), "seed": int(_seed.value)}


## Picks an opponent by id (for the tour and tests).
func pick_profile(profile_id: String) -> void:
	var i := profiles.find(profile_id)
	if i >= 0:
		_profile_pick.select(i)
		_describe()


func start() -> void:
	if start_button.disabled:
		return
	var c := choice()
	start_requested.emit(String(c["profile"]), String(c["map"]), int(c["seed"]))
