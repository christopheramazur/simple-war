class_name LoadoutPicker
extends VBoxContainer
## One creature's battle loadout as a list of tick boxes (sw-4upn.12): every
## ability the creature can learn gets a box (ticked when it brings it, the
## tick order being the order it tries them), its terms on the line below
## and its text in the tooltip; the head counts the picks against the cap.
## Shared by the arena's detail panel and the War Data team-sheet form.
##
## It displays and reports intent only: a tick emits `toggled` and the
## caller decides whether to take it (the arena checks the match's own rule
## in CreatureArena.choose_loadout, the team-sheet form checks
## BattleCatalog.loadout_error). The caller hands the taken set back with
## show_for() and a refusal reason with set_note().

## The creature `id`'s ability `ability_id` was ticked (true) or unticked (false).
signal toggled(creature_id: String, ability_id: String, on: bool)

## The catalog the creature's learnable abilities are read from (set before
## show_for).
var catalog: BattleCatalog
## Extra words for the head after the count, in parentheses ("" none).
var head_tail := ""

var _creature := ""
var _chosen := PackedStringArray()
var _head: Label
var _note: Label


func _init() -> void:
	_head = UiTheme.label("", "SmallAccentLabel", true)
	_head.name = "LoadoutHead"
	add_child(_head)
	_note = UiTheme.label("", "SmallDimLabel", true)
	_note.name = "LoadoutNote"
	add_child(_note)


## Ability `aid`'s terms in one line: its costs, range and cooldown.
static func terms_of(t: TemplateTable, aid: String) -> String:
	var act: Dictionary = t.values_of(aid).get("activation", {}) if t.has(aid) else {}
	var abits := PackedStringArray()
	for pool: String in (act.get("costs", {}) as Dictionary):
		abits.append("%s %s" % [act["costs"][pool], String(t.values_of(pool).get("name", pool)) if t.has(pool) else pool])
	if act.has("range"):
		abits.append("range %d m" % int(act["range"]))
	if float(act.get("cooldown_s", 0)) > 0.0:
		abits.append("ready again in %s s" % str(act["cooldown_s"]))
	return " · ".join(abits)


## Shows creature `id`'s loadout: its learnable abilities as boxes (in
## learnable order), `chosen` ticked and the count in the head. Frees the
## boxes of the previous creature and clears the note.
func show_for(id: String, chosen: PackedStringArray) -> void:
	_creature = id
	_chosen = chosen.duplicate()
	var known := catalog.learnable(id) if catalog != null else PackedStringArray()
	var t: TemplateTable = catalog.loader.templates if catalog != null else null
	for c in get_children():
		if c != _head and c != _note:
			remove_child(c)
			c.queue_free()
	var head := "Battle loadout: %d of %d" % [_chosen.size(), DataSchema.LOADOUT_MAX]
	_head.text = "%s%s" % [head, " (%s)" % head_tail if not head_tail.is_empty() else ""]
	for aid: String in known:
		if t != null and not t.has(aid):
			continue
		var av: Dictionary = t.values_of(aid) if t != null else {}
		var box := CheckBox.new()
		box.name = "Learn_" + aid
		var at := _chosen.find(aid)
		box.text = "%s%s" % ["%d. " % (at + 1) if at >= 0 else "", String(av.get("name", aid))]
		box.tooltip_text = String(av.get("text", ""))
		box.button_pressed = at >= 0
		box.toggled.connect(_on_toggled.bind(aid))
		add_child(box)
		# The terms wrap on their own line, so a long one never widens the panel.
		var terms := UiTheme.label(LoadoutPicker.terms_of(t, aid) if t != null else "", "CaptionDimLabel", true)
		terms.name = "Terms_" + aid
		terms.tooltip_text = box.tooltip_text
		terms.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(terms)
	# The note stays below the boxes.
	remove_child(_note)
	add_child(_note)
	_note.text = ""


## Shows why a pick was refused in the note ("" clears it).
func set_note(text: String) -> void:
	_note.text = text


## The abilities currently ticked (what show_for was last given, plus the
## ticks taken since; the caller's accepted set is what it should pass back).
func chosen_ids() -> PackedStringArray:
	return _chosen.duplicate()


func _on_toggled(on: bool, aid: String) -> void:
	var ids := _chosen.duplicate()
	if on:
		if not ids.has(aid):
			ids.append(aid)
	elif ids.has(aid):
		ids.remove_at(ids.find(aid))
	_chosen = ids
	var head := "Battle loadout: %d of %d" % [_chosen.size(), DataSchema.LOADOUT_MAX]
	_head.text = "%s%s" % [head, " (%s)" % head_tail if not head_tail.is_empty() else ""]
	toggled.emit(_creature, aid, on)