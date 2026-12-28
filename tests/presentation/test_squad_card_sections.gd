extends GutTest
## sw-nlv4.18: the squad card folds its Weapons and per-unit-type blocks (they
## start collapsed); the pools' numbers and sources live in the bar tooltips;
## the range ring is neutral, not a team colour; the context view clips what it
## draws. The fold state comes from data/ui/panels/squad_card.json.

var _session: BattleSession
var _sid: int = -1


func before_each() -> void:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	_session = BattleSession.create(l.templates, l.data_hash, "duel_crossroads", 11)
	for q: Dictionary in _session.observe(1)["squads"]:
		if q["player"] == 1:
			_sid = q["id"]
			break


func _squad() -> Dictionary:
	for q: Dictionary in _session.observe(1)["squads"]:
		if q["id"] == _sid:
			return q
	return {}


func _card() -> VBoxContainer:
	var card := SquadCard.build(_squad(), _session.inspect(1, _sid), 1, 10, false)
	autofree(card)
	return card


func _all(node: Node, cls: Variant, out: Array = []) -> Array:
	if is_instance_of(node, cls):
		out.append(node)
	for c in node.get_children():
		_all(c, cls, out)
	return out


func _texts(node: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	if node is Label:
		out.append((node as Label).text)
	for c in node.get_children():
		_texts(c, out)
	return out


func _tips(node: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	if node is Control and not (node as Control).tooltip_text.is_empty():
		out.append((node as Control).tooltip_text)
	for c in node.get_children():
		_tips(c, out)
	return out


func test_weapons_and_unit_blocks_start_folded() -> void:
	var folds := _all(_card(), UiFold)
	assert_eq(folds.size(), 2, "one fold for Weapons, one for the per-unit-type blocks")
	for f: UiFold in folds:
		assert_true(f.is_folded(), "a section starts collapsed")


func test_at_rest_the_card_keeps_name_strength_order_and_pools() -> void:
	var text := "\n".join(_texts(_card()))
	var sq := _squad()
	assert_string_contains(text, String(sq["name"]), "the squad's name stays at rest")
	assert_string_contains(text, "%d / %d units" % [int(sq["alive"]), int(sq["size"])],
		"strength stays at rest")
	# A holding squad shows its activity line in place of an Order line (sw-ll4.27.7).
	var holding := Glossary.activity_text(BattleActivity.Squad.HOLDING)
	assert_true(text.contains("Order:") or text.contains(holding),
		"the order stays at rest, as its line or as the activity")


func test_the_pool_tooltip_holds_the_value_and_its_sources() -> void:
	var sq := _squad()
	var pd: Dictionary = sq["pools"]["morale"]
	var want := "Morale: %s / %s" % [Fixed.to_display(pd["value"]), Fixed.to_display(pd["capacity"])]
	var found := false
	for t: String in _tips(_card()):
		found = found or t.begins_with(want)
	assert_true(found, "the morale tooltip carries its value and capacity")
	for t: String in _texts(_card()):
		assert_false(t.begins_with("Morale: "), "the number is not at rest on the bar")


func test_the_range_ring_is_neutral_and_not_a_deployment_colour() -> void:
	var ring := Color(MapMarks.color("range.ring"), 1.0)
	for p in [1, 2]:
		var team := Color(TeamPalette.color(p, Color.WHITE), 1.0)
		assert_false(ring.is_equal_approx(team), "the range ring is not team %d's colour" % p)
	assert_false(ring.is_equal_approx(Color(MapMarks.color("sight.ring"), 1.0)),
		"the range ring and the sight ring read apart")


func test_the_context_view_clips_what_it_draws_to_its_rect() -> void:
	var view := ContextView.new()
	autofree(view)
	assert_true(view.clip_contents, "rings past the view's edge are cut, not drawn over the panels")
