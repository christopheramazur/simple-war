class_name SoundBoard
extends UiWindow
## The sound board (GDD 08 §8.9; menu: Tools): every cue of the game with a
## button that plays it, what it is heard for, and a slider for how loud it is
## in the mix. A mix can only be judged by ear, so it is set here; Save writes
## it into data/ui/sound.json (in a checkout: an exported game can't).

const WIDTH: float = 820.0
## The slider's quietest (dB).
const FLOOR_DB: float = -30.0
## How many uses a row names; its tooltip has the rest.
const NAMED: int = 3
const TOLD: int = 30

## Cue ID -> its loudness as set here and not saved yet (dB).
var changes: Dictionary = {}
## Loops switched on here.
var _held: Dictionary = {}
var _save: Button
var _status: Label


static func open_over(parent: Node) -> SoundBoard:
	var b := SoundBoard.new()
	b.id = &"sounds"
	UiRoot.of(parent).open(b)
	return b


func _ready() -> void:
	UiTheme.ensure(get_window())
	var col := dialog(WIDTH)
	pin_above(UiTheme.label(tr("sounds.title"), "TitleLabel"))
	pin_above(UiTheme.label(tr("sounds.line"), "SmallDimLabel", true))
	var uses := uses_of()
	for g: String in SoundTable.groups():
		col.add_child(UiTheme.label(tr("options.row.volume_" + g), "AccentLabel"))
		for id in SoundTable.cue_ids():
			if String(SoundTable.cue(id)["group"]) == g:
				col.add_child(_row(id, uses.get(id, [])))
	_status = UiTheme.label("", "SoftLabel", true)
	_status.name = "Status"
	pin_below(_status)
	_save = add_action(tr("sounds.save"), save, "Save")
	_save.visible = OS.has_feature("editor")
	add_action(tr("options.close"), close, "Close")
	_refresh()


func _process(_delta: float) -> void:
	for id: String in _held:
		SoundDeck.hold(id)


## What each cue is heard for: cue ID -> words, from the table and from what
## its rules make of the packages' weapons and abilities.
static func uses_of() -> Dictionary:
	var out := {}
	var add := func(cue: String, what: String) -> void:
		if not cue.is_empty():
			(out.get_or_add(cue, []) as Array).append(what)
	for id in SoundTable.cue_ids():
		var what := String(SoundTable.cue(id).get("what", ""))
		if not what.is_empty():
			add.call(id, what)
	for part: String in ["controls", "map", "battle", "marks"]:
		for k: String in SoundTable.part(part):
			if k != "_doc":
				add.call(String(SoundTable.part(part)[k]), k.capitalize().to_lower())
	for place: String in SoundTable.part("places"):
		if place != "_doc":
			for layer: Dictionary in SoundTable.part("places")[place].get("layers", []):
				add.call(String(layer.get("cue", "")), "the %s ambience" % place)
	var events := SoundTable.part("events")
	for e: String in events:
		var whose := {}  # cue -> whose it is then
		if events[e] is Dictionary:
			for who: String in events[e]:
				(whose.get_or_add(String(events[e][who]), []) as Array).append(who.replace("_", " "))
		for cue: String in whose:
			add.call(cue, "%s (%s)" % [e.replace("_", " "), ", ".join(whose[cue])])
	var loader := BattleCatalog.arena().loader
	var sounds := SoundSet.from_loader(loader)
	for id in loader.templates.ids():
		if loader.templates.is_abstract(id):
			continue
		var name := String(loader.templates.values_of(id).get("name", id))
		match loader.templates.kind_of(id):
			"weapon":
				var w := sounds.weapon(id)
				add.call(String(w["fire"]), name)
				add.call(String(w["land"]), name)
			"ability":
				add.call(sounds.ability(id), name)
	return out


func _row(id: String, uses: Array) -> HBoxContainer:
	var cue := SoundTable.cue(id)
	var row := HBoxContainer.new()
	row.name = id.to_pascal_case()
	var play := Button.new()
	play.name = "Play"
	play.theme_type_variation = &"CompactButton"
	play.text = "▶ " + id.capitalize()
	play.alignment = HORIZONTAL_ALIGNMENT_LEFT
	play.custom_minimum_size = Vector2(150, 0)
	play.set_meta(UiSounds.CUE, "")  # it is heard as its cue
	if bool(cue["loop"]):
		play.toggle_mode = true
		play.toggled.connect(func(on: bool) -> void:
			if on:
				_held[id] = true
			else:
				_held.erase(id))
	else:
		play.pressed.connect(func() -> void: SoundDeck.play(id))
	row.add_child(play)
	var level := LevelSlider.new()
	level.name = "Level"
	level.slider.min_value = FLOOR_DB
	level.slider.max_value = 0.0
	level.slider.step = 1.0
	level.say = func(v: float) -> String: return "%d dB" % roundi(v)
	level.value = float(cue["db"])
	level.custom_minimum_size = Vector2(230, 0)
	level.slider.set_meta(UiSounds.CUE, "")
	level.changed.connect(func(v: float) -> void:
		changes[id] = v
		SoundTable.set_db(id, v)
		if not bool(cue["loop"]):
			SoundDeck.play(id)
		_refresh())
	row.add_child(level)
	var said := UiTheme.label(_named(uses), "SmallDimLabel", true)
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	said.tooltip_text = ", ".join(uses.slice(0, TOLD)) + ("" if uses.size() <= TOLD else ", …")
	said.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(said)
	return row


func _named(uses: Array) -> String:
	var out := ", ".join(uses.slice(0, NAMED))
	return out if uses.size() <= NAMED else tr("sounds.more").format({"named": out, "n": uses.size() - NAMED})


## Writes the changed loudness into the table's file.
func save() -> void:
	var err := SoundTable.save_mix(changes)
	if err.is_empty():
		changes = {}
	_refresh()
	_status.text = tr("sounds.saved") if err.is_empty() else err


func _refresh() -> void:
	_save.disabled = changes.is_empty()
	_status.text = "" if changes.is_empty() else tr("sounds.changed").format({"n": changes.size()})
