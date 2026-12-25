class_name RelationMenu
extends UiWindow
## The comparison menu (sw-bafi.8, U1 C7): every relation fact of a pair of
## squads, each with its rule reference (the "Relation" glossary term, a link),
## the two squads' cards on request, and the actions on the pair. Opened by a
## right click during playback, or by the compare_squads key in any phase.
##
## A window, not a game state: the war room builds the model (RelationMenu.model)
## and the cards, and this emits what the player chose. Order actions are
## shown for the war room to give through the planner, and only where it says
## they can be given (Planning); elsewhere they are disabled with the reason.
## Esc closes it (UiWindow), and the buttons and the rule links take keyboard
## focus in turn.

## An order on the pair: ORDER_ATTACK or ORDER_ATTACK_MOVE.
signal order_pressed(name: StringName)
## The camera is asked to centre on the pair.
signal centre_pressed

const ORDER_ATTACK := &"attack"
const ORDER_ATTACK_MOVE := &"attack_move"
const WIDTH := 480.0
const RULE_TERM := "Relation"

var _cards: Control


## The menu's data from the pair's names and facts: the title, one line per
## fact (RelationText.all_lines), and whether the order actions are given here
## (`note` says why not, when they are not). `me`: the squad the lines are
## about (the selected one), see RelationText.lines.
static func model(a_name: String, b_name: String, facts: Array, orders_ok: bool, note: String, me: int = -1) -> Dictionary:
	return {"title": "%s and %s" % [a_name, b_name], "lines": RelationText.all_lines(facts, me),
		"orders": orders_ok, "note": note}


## Builds the body from `m` (model), the glossary for the links, and `cards`
## (the two squads' cards, shown when "Show both cards" is pressed).
func setup(m: Dictionary, glossary: Glossary, cards: Array) -> void:
	id = &"relation"
	contexts = PackedStringArray(["battle", "playback"])
	var col := dialog(WIDTH)
	col.add_child(_term(String(m["title"]), glossary, &"AccentLabel"))
	var lines: PackedStringArray = m["lines"]
	if lines.is_empty():
		col.add_child(_term("Nothing between them yet: no %s fact to show." % RULE_TERM.to_lower(), glossary, &"SmallLabel"))
	for line: String in lines:
		col.add_child(_term("%s  (see %s)" % [line, RULE_TERM], glossary, &"SmallLabel"))
	_cards = HBoxContainer.new()
	_cards.visible = false
	for c: Control in cards:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_cards.add_child(c)
	col.add_child(_cards)
	var views := HBoxContainer.new()
	views.add_child(_button("Show both cards", _toggle_cards))
	views.add_child(_button("Centre camera on the pair", _centre))
	col.add_child(views)
	var orders := HBoxContainer.new()
	var can: bool = m["orders"]
	var note: String = m["note"]
	for o: Array in [[ORDER_ATTACK, "Attack"], [ORDER_ATTACK_MOVE, "Attack-move toward"]]:
		var b := _button(o[1], _order.bind(o[0]))
		b.disabled = not can
		b.tooltip_text = "" if can else note
		orders.add_child(b)
	col.add_child(orders)
	add_action("Close", close, "Close")
	focus_target = views.get_child(0) as Control


## The menu's text in the glossary's links (the terms in it are hoverable).
func _term(text: String, glossary: Glossary, style: StringName) -> GlossaryLabel:
	var l := GlossaryLabel.new()
	l.glossary = glossary
	l.theme_type_variation = style
	l.set_linked(text)
	return l


func _button(text: String, fn: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(fn)
	return b


func _toggle_cards() -> void:
	_cards.visible = not _cards.visible


func _centre() -> void:
	centre_pressed.emit()
	close()


func _order(name: StringName) -> void:
	order_pressed.emit(name)
	close()


## Whether the cards are shown (tests read it).
func cards_shown() -> bool:
	return _cards != null and _cards.visible
