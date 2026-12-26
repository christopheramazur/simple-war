class_name SquadWindow
extends UiWindow
## The squad window (sw-iqz6.2, GDD 08 §8.3a): everything about one of the
## player's overworld squads, as it would enter a battle now (units alive,
## health, weapons, abilities, SIMPL pools: the same InspectionTabs card as a
## battle shows), then what it carries, who leads it and what it adds to a
## band on the overworld. Previous and Next step through its army without
## closing; Esc or a right click goes back one level. Everything comes from
## GameClient.inspect_army_squad, which tells nothing of a squad the player
## may not see in full.

const WIDTH: float = 520.0

var room: WarRoom
## The squads it steps through, and which one it shows.
var ids: Array = []
var index: int = 0
var _tab: String = "squad"
var _unit: int = -1
var _title: Label
var _of: Label
var _box: VBoxContainer
var _prev: Button
var _next: Button


func setup(r: WarRoom, squads: Array, at: int) -> SquadWindow:
	room = r
	ids = squads if not squads.is_empty() else [at]
	index = maxi(ids.find(at), 0)
	id = &"squad_details"
	name = "SquadWindow"
	var body := dialog(WIDTH)
	close_on_right_click()
	var head := HBoxContainer.new()
	head.theme_type_variation = &"TightGap"
	_title = Label.new()
	_title.name = "Title"
	_title.theme_type_variation = &"CardHeadLabel"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title)
	_of = Label.new()
	_of.name = "Of"
	_of.theme_type_variation = &"CaptionDimLabel"
	head.add_child(_of)
	pin_above(head)
	_box = VBoxContainer.new()
	_box.name = "Details"
	_box.theme_type_variation = &"CardGap"
	body.add_child(_box)
	_prev = add_action(Words.say("squad.window.prev"), step.bind(-1), "Previous")
	_next = add_action(Words.say("squad.window.next"), step.bind(1), "Next")
	add_action(Words.say("army.close"), close, "Close")
	draw()
	return self


## The squad shown.
func current() -> int:
	return int(ids[index])


## Shows the next (+1) or previous (-1) squad of the army, wrapping round.
func step(by: int) -> void:
	index = posmod(index + by, ids.size())
	_unit = -1
	draw()


func draw() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_prev.disabled = ids.size() < 2
	_next.disabled = ids.size() < 2
	_of.text = Words.say("squad.window.of", {"n": index + 1, "count": ids.size()})
	var d := room.client.inspect_army_squad(current())
	if d.is_empty():
		_title.text = Words.say("squad.window.unknown")
		_box.add_child(_line(Words.say("squad.window.unknown"), &"DimLabel"))
		return
	var r: BattleRules = d["rules"]
	var squad: Dictionary = d["squad"]
	var sel := SelectionModel.new(room.client, room._obs())
	var ow: Dictionary = d["overworld"]
	_title.text = Words.say("squad.window.title", {"name": room.client.names.squad(ow)})
	var ctx := {"rules": r, "weapon_names": room.battle_panel.weapon_names(r), "glossary": room.glossary}
	_box.add_child(InspectionTabs.build(squad, d["inspect"], room.player, r.tps, true, ctx, _tab, _unit, _pick))
	_box.add_child(_line(Words.say("squad.window.pools"), &"CaptionDimLabel"))
	_box.add_child(_line(Words.say("squad.window.overworld"), &"DimLabel"))
	for t in sel.overworld_lines(ow):
		_box.add_child(_line(t, &"SmallLabel"))


func _pick(tab: String, unit: int) -> void:
	_tab = tab
	_unit = unit
	draw.call_deferred()


func _line(text: String, style: StringName) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
