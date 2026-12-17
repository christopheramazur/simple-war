extends GutTest
## The comparison menu (sw-bafi.8, U1 C7): every relation fact of a pair with
## its rule reference, the two cards on request, centring the camera, and the
## order actions. Right click during playback opens it and issues no order;
## compare_squads opens it in any phase, and its Attack goes through the planner
## in Planning. Esc closes it.

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const ONE := Fixed.ONE

static var _loader: PackageLoader
static var _glossary: Glossary


func _g() -> Glossary:
	if _glossary == null:
		_glossary = Glossary.from_templates(PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).templates)
	return _glossary


func _fact(kind: String, value: String, data: Dictionary = {}) -> Dictionary:
	return {"kind": kind, "value": value, "from": 1, "to": 2, "rule": "test", "data": data}


func _find_button(root: Node, text: String) -> Button:
	for c: Node in root.get_children():
		if c is Button and (c as Button).text == text:
			return c
		var deeper := _find_button(c, text)
		if deeper != null:
			return deeper
	return null


func _labels(root: Node) -> Array:
	var out := []
	for c: Node in root.get_children():
		if c is GlossaryLabel:
			out.append(c)
		out.append_array(_labels(c))
	return out


# --- the lines ---------------------------------------------------------------

func test_all_lines_lists_every_fact_past_the_tooltip_cap() -> void:
	var facts := [_fact("range", "in_range"), _fact("targeting", "firing"), _fact("moving", "toward"),
		_fact("fleeing", "retreating"), _fact("sight", "own")]
	var all := RelationText.all_lines(facts)
	assert_eq(all.size(), 5, "every fact, not the tooltip's %d" % RelationText.MAX_LINES)
	assert_eq(all[0], "Firing at the enemy", "the targeting line leads, as in the tooltip")
	assert_eq(RelationText.lines(facts).size(), RelationText.MAX_LINES, "the tooltip still caps")


func test_all_lines_drops_duplicates_and_unknown_kinds() -> void:
	var all := RelationText.all_lines([_fact("range", "in_range"), _fact("range", "in_range"), _fact("gossip", "rumour")])
	assert_eq(all, PackedStringArray(["In range"]))


func test_all_lines_is_empty_with_no_facts() -> void:
	assert_eq(RelationText.all_lines([]).size(), 0)


func test_all_lines_keeps_a_hold_reason_no_other_line_says() -> void:
	var all := RelationText.all_lines([_fact("targeting", "aiming", {"hold": BattleActivity.Hold.MIN_RANGE})])
	assert_true(all.has("Too close to fire"), "the hold reason is listed")
	assert_true(all.has("Aiming at the enemy"), "and the targeting line")


# --- the menu ------------------------------------------------------------------

func test_the_model_titles_the_pair_and_carries_its_lines() -> void:
	var m := RelationMenu.model("Rifles", "Mortars", [_fact("range", "in_range")], true, "")
	assert_eq(m["title"], "Rifles and Mortars")
	assert_eq(m["lines"], PackedStringArray(["In range"]))
	assert_true(m["orders"])


func test_every_row_links_the_relation_rule() -> void:
	var m := RelationMenu.new()
	m.setup(RelationMenu.model("A", "B", [_fact("range", "in_range"), _fact("sight", "own")], false, ""), _g(), [])
	add_child_autofree(m)
	var rows := _labels(m)
	var found := 0
	for l: GlossaryLabel in rows:
		if l.get_linked().contains("(see Relation)"):
			found += 1
	assert_eq(found, 2, "each fact row names its rule, the Relation term")


func test_order_buttons_are_disabled_outside_planning_with_the_reason() -> void:
	var m := RelationMenu.new()
	m.setup(RelationMenu.model("A", "B", [], false, "Orders open in Planning"), _g(), [])
	add_child_autofree(m)
	for text: String in ["Attack", "Attack-move toward"]:
		var b := _find_button(m, text)
		assert_not_null(b, text)
		assert_true(b.disabled, "%s is disabled" % text)
		assert_eq(b.tooltip_text, "Orders open in Planning", "and says why")


func test_an_order_button_emits_its_order_and_closes_the_menu() -> void:
	var m := RelationMenu.new()
	m.setup(RelationMenu.model("A", "B", [], true, ""), _g(), [])
	add_child_autofree(m)
	var got: Array = []
	m.order_pressed.connect(func(n: StringName) -> void: got.append(n))
	assert_false(_find_button(m, "Attack").disabled, "given here")
	_find_button(m, "Attack-move toward").pressed.emit()
	assert_eq(got, [RelationMenu.ORDER_ATTACK_MOVE])
	assert_true(m.is_queued_for_deletion(), "closed after the order")


func test_centre_emits_and_closes_and_show_both_cards_toggles() -> void:
	var m := RelationMenu.new()
	var cards: Array = [Label.new(), Label.new()]
	m.setup(RelationMenu.model("A", "B", [], false, ""), _g(), cards)
	add_child_autofree(m)
	assert_false(m.cards_shown(), "the cards start hidden")
	_find_button(m, "Show both cards").pressed.emit()
	assert_true(m.cards_shown(), "shown on request")
	assert_true(cards[1].is_inside_tree(), "the second card is in the menu")
	var centred := []
	m.centre_pressed.connect(func() -> void: centred.append(true))
	_find_button(m, "Centre camera on the pair").pressed.emit()
	assert_eq(centred.size(), 1)
	assert_true(m.is_queued_for_deletion(), "closed after centring")


func test_the_keys_reach_every_entry() -> void:
	var m := RelationMenu.new()
	m.setup(RelationMenu.model("A", "B", [_fact("range", "in_range")], true, ""), _g(), [])
	add_child_autofree(m)
	for text: String in ["Show both cards", "Centre camera on the pair", "Attack", "Attack-move toward", "Close"]:
		assert_eq(_find_button(m, text).focus_mode, Control.FOCUS_ALL, "%s takes focus" % text)
	assert_eq(m.focus_target, _find_button(m, "Show both cards"), "the first button has it on open")
	assert_true(m.esc_closes, "Esc closes it")


# --- the war room --------------------------------------------------------------

## Player 1's field commander joins the demo's bandit camp battle; an enemy
## rifle squad 20 m off its first squad is spotted, so the pair has a relation
## in Planning (as in test_relation_tooltip). Returns [room, eid, own, enemy].
func _planning_room() -> Array:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	var s := w.driver.session
	var plot := Hex.plot(11, 3, s.rules.width)
	var eid := s.state.engagement_at(plot)
	var c := Commanders.spawn(s.state, 1, "field_commander", plot)
	s.state.commanders.set_value(c, &"engagement", eid)
	OverworldBattleforce.deploy(s.state, c, eid)
	var bs: BattleState = (s.battles[eid] as OverworldBattle).state
	var own := -1
	for row in bs.squads.count():
		if own < 0 and bs.squads.player[row] == 1:
			own = row
	# The enemy belongs to a player the battle has (its score table is keyed by it).
	var foe := -1
	for p: int in bs.players:
		if p != 1 and foe < 0:
			foe = p
	var enemy := BattleSetup.spawn_squad(bs, foe, bs.rules.squad_index("rifle_squad"),
		bs.squads.ax[own] + 20 * ONE, bs.squads.ay[own], 0)
	# Past deployment (Reveal, with no placements): neither side hides the other,
	# so the enemy is in sight of the observation the menu reads.
	BattleDeploy.reveal(bs, {})
	Centroids.update(bs)
	VisionSystem.new().run(bs)
	w._refresh()
	w.contexts.focus_battle(eid)
	w._refresh()
	return [w, eid, bs.squads.id_at(own), enemy]


func test_compare_key_opens_the_menu_in_planning_and_attack_goes_through_the_planner() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	var own: int = r[2]
	var enemy: int = r[3]
	var pl := w.planner(eid)
	pl.select([own])
	w._inspected = own
	w._hovered = -1
	w._compare_keys()
	var menu := w.ui.find(&"relation") as RelationMenu
	assert_not_null(menu, "the menu opens in Planning")
	if menu == null:
		return
	assert_false(_find_button(menu, "Attack").disabled, "Attack is given in Planning")
	_find_button(menu, "Attack").pressed.emit()
	var attacks := pl.orders().filter(func(o: Dictionary) -> bool: return o["type"] == "attack")
	assert_eq(attacks.size(), 1, "the attack is drafted in the planner")
	assert_eq(attacks[0]["squad"], own)
	assert_eq(attacks[0]["target"], enemy, "against the other squad")
	assert_true(menu.is_queued_for_deletion(), "the menu closes after the order")


func test_attack_move_toward_drafts_an_attack_move_at_the_enemy() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	var own: int = r[2]
	var enemy: int = r[3]
	var pl := w.planner(eid)
	pl.select([own])
	w._inspected = own
	w._hovered = enemy
	w._compare_keys()
	var menu := w.ui.find(&"relation") as RelationMenu
	assert_not_null(menu)
	if menu == null:
		return
	_find_button(menu, "Attack-move toward").pressed.emit()
	var moves := pl.orders().filter(func(o: Dictionary) -> bool: return o["type"] == "attack_move")
	assert_eq(moves.size(), 1, "an attack-move is drafted")
	assert_eq(moves[0]["squad"], own)


func test_right_click_in_playback_opens_the_menu_and_issues_no_order() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	var own: int = r[2]
	var enemy: int = r[3]
	var pl := w.planner(eid)
	pl.select([own])
	w._inspected = own
	var before := pl.orders().size()
	# A playback with no frames for the battle: no facts, but the menu opens.
	w._play = {"t": 0.0, "obs": {}, "before": {}, "walks": {}, "battles": {}, "turn": 1}
	w._compare_with(enemy)
	assert_not_null(w.ui.find(&"relation"), "the menu opens during playback")
	assert_eq(pl.orders().size(), before, "no order is drafted")
	assert_eq(w.planner(eid).selection, [own], "and the selection is kept")
	w._play = {}


func test_the_compare_key_needs_a_squad_to_compare_from() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	w._inspected = -1
	w.planner(eid).deselect()
	w._compare_keys()
	assert_null(w.ui.find(&"relation"), "no anchor, no menu")
	assert_eq(w._hud_note, WarRoom.COMPARE_NEED_NOTE)


func test_the_compare_key_is_bound_and_in_the_controls_help() -> void:
	var k := DefaultKeys.war_room()
	assert_true(k.actions.has(&"compare_squads"), "a GUIDE action")
	assert_eq(k.text_of(&"compare_squads"), "C", "on C")
	assert_ne(k.pad_text_of(&"compare_squads"), "", "and a pad button")
	assert_true(str(ControlsHelp.help()).contains("relation menu"), "listed in the controls help")


func test_escape_closes_the_menu() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	var own: int = r[2]
	w._inspected = own
	w._compare_keys()
	var menu := w.ui.find(&"relation") as RelationMenu
	assert_not_null(menu)
	if menu == null:
		return
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	w.ui._unhandled_input(esc)
	assert_true(menu.is_queued_for_deletion(), "Esc closes it")


func test_the_right_click_handler_opens_the_menu_in_playback_and_attacks_in_planning() -> void:
	var r := _planning_room()
	var w: WarRoom = r[0]
	var eid: int = r[1]
	var own: int = r[2]
	var enemy: int = r[3]
	var pl := w.planner(eid)
	pl.select([own])
	w._inspected = own
	var at := w._view_pos(eid, enemy)
	w._play = {"t": 0.0, "obs": {}, "before": {}, "walks": {}, "battles": {}, "turn": 1}
	w.battle.planning.on_battle_pressed(at, MOUSE_BUTTON_RIGHT, false, false, false, false)
	assert_not_null(w.ui.find(&"relation"), "playback: the right click opens the menu on the squad under it")
	assert_eq(pl.orders().size(), 0, "playback: no order")
	w._play = {}
	w.ui.find(&"relation").close()
	# Planning: the same right click is still the attack order.
	w.battle.planning.on_battle_pressed(at, MOUSE_BUTTON_RIGHT, false, false, false, false)
	var attacks := pl.orders().filter(func(o: Dictionary) -> bool: return o["type"] == "attack")
	assert_eq(attacks.size(), 1, "Planning: right click on an enemy attacks, as before")
	assert_null(w.ui.find(&"relation"), "and opens no menu")
