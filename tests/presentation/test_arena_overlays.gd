extends GutTest
## Arena overlays through the shared battle screen (sw-3kdx): ArenaSeat
## supplies them (overlay_items, ArenaOverlays) and BattleScreen.show_battle
## draws them: forecast marks, deploy arcs and landing pins, the
## JudgementLayer's intents, ground tags, matchup chips, and the perspective
## picker for playback once the match is over.


func _match() -> ArenaMatch:
	var m := ArenaMatch.create("format_2v2", ["cindermole", "tidewisp"], ["shellguard", "glintwing"], 7)
	assert_true(m.start(), m.error)
	return m


## A screen drawing into its own view for seat `s` (not hosted: no pointer).
func _screen(s: ArenaSeat) -> BattleScreen:
	var screen := BattleScreen.new()
	screen.seat = s
	autofree(screen)
	var v := ContextView.new()
	v.size = Vector2(640, 480)
	add_child_autofree(v)
	screen.draw_into(v)
	return screen


func _on_field(m: ArenaMatch, player: int) -> Array:
	return m.lineup(player).filter(func(c: Dictionary) -> bool: return c["on_field"]).map(func(c: Dictionary) -> String: return String(c["key"]))


func test_the_seat_supplies_every_overlay_while_planning() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var it := s.overlay_items(0, false)
	assert_eq(s.overlay_items(1, false), {}, "another battle: nothing")
	assert_eq((it["intents"] as Array).size(), (it["readings"] as Dictionary).size(), "one intent per reading")
	assert_gt((it["intents"] as Array).size(), 0)
	var deploy: Dictionary = it["deploy"]
	assert_false(deploy.is_empty(), "before turn 1 the deploy arcs show")
	assert_true((deploy["areas"] as Array).any(func(a: Dictionary) -> bool: return a["mine"]), "your arc")
	for key: String in _on_field(m, ArenaMatch.HUMAN):
		assert_true((it["ground"] as Dictionary).has(key), "your creatures' ground is tagged")
		assert_false((it["chips"] as Dictionary).has(key), "no chips on your own")
	for g: Dictionary in it["grounds"]:
		assert_ne(g["text"], "Open ground", "plain ground needs no tag on the field")
	assert_eq(it["telegraphs"], [], "the arena has no telegraphs")


## The deploy reach, the pins, the plates and the intents all speak at the
## creatures' feet before turn 1: none covers another.
func test_no_text_on_the_field_covers_another() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var screen := _screen(s)
	screen.view.size = Vector2(1280, 720)
	for key: String in _on_field(m, ArenaMatch.HUMAN):
		m.set_deploy(key, m.pos(key))
	screen.show_battle(0)
	await wait_process_frames(2)
	var seen := screen.view.floating_labels.filter(func(l: Dictionary) -> bool: return l["state"] != LabelLayout.HIDDEN)
	assert_false(LabelLayout.any_overlap(seen.map(func(l: Dictionary) -> Rect2: return l["rect"])))
	var intents := seen.filter(func(l: Dictionary) -> bool: return String(l["text"]).contains("→"))
	assert_gte(intents.size(), _on_field(m, ArenaMatch.HUMAN).size(), "and what each creature will do is there to read")


func test_only_ground_that_does_something_is_tagged_on_the_field() -> void:
	var r := _match().state().rules
	var open := r.feature_ids.find("open")
	var level := r.elev.find(0) if r.elevation else 0
	assert_true(TerrainText.plain(r, open, level))
	for id: String in ["mud", "forest", "road"]:
		assert_false(TerrainText.plain(r, r.feature_ids.find(id), level), "%s matters" % id)
	if r.elevation:
		assert_false(TerrainText.plain(r, open, r.elev.find(1)), "so does height")


func test_landing_pins_follow_the_plan() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var lead := String(m.keys[ArenaMatch.HUMAN][0])
	var arc := m.deploy_arc(ArenaMatch.HUMAN)
	var placed := false
	for f: float in [0.05, 0.1, 0.2, 0.3]:
		var at := (arc["centre"] as Vector2).lerp((arc["field"] as Vector2) * 0.5, f).round()
		if not placed and m.in_deploy_arc(ArenaMatch.HUMAN, at):
			placed = m.set_deploy(lead, at)
	assert_true(placed, "a point in the arc")
	var dep: Dictionary = s.overlay_items(0, false)["deploy"]
	assert_false((dep["own"] as Array).is_empty(), "the first creatures can be dragged")
	assert_true((dep["landings"] as Array).is_empty(), "a placed lead stands on its place, it needs no pin")
	s.orders.placing = "switch"
	assert_true((s.overlay_items(0, false)["deploy"]["areas"] as Array).any(func(a: Dictionary) -> bool: return a["active"]),
		"placing makes your arc active")


func test_playing_out_a_turn_hides_the_planning_overlays() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var it := s.overlay_items(0, true)
	assert_eq(it["forecast"], {})
	assert_eq(it["deploy"], {})
	assert_eq(it["intents"], [])
	assert_eq(it["grounds"], [])


func test_the_battle_screen_draws_the_seat_overlays() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var screen := _screen(s)
	screen.show_battle(0)
	var it := s.overlay_items(0, false)
	assert_eq(screen.layer.get_parent(), screen.view, "the screen's layer sits over the view")
	assert_eq(screen.layer.items.size(), (it["intents"] as Array).size(), "the intents are on the screen's layer")
	assert_eq(screen.layer.grounds.size(), (it["grounds"] as Array).size(), "the ground tags too")
	assert_eq(screen.view._overlay.get("deploy"), it["deploy"], "the deploy arcs go to the view")
	assert_eq(screen.view._overlay.get("forecast"), it["forecast"], "the forecast marks too")
	assert_eq(screen.overlay.get("chips"), it["chips"], "the chips stay for the host's cards")
	screen.set_show_judgement(true)
	assert_true(screen.layer.show_judgement)
	screen.show_command({"picked": Vector2(3, 4), "targets": []})
	assert_eq(screen.layer.command["picked"], Vector2(3, 4))


func test_a_turn_played_back_clears_the_layer() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var screen := _screen(s)
	screen.show_battle(0)
	assert_gt(screen.layer.items.size(), 0)
	assert_true(s.end_turn())
	screen.show_frame(0, m.watch(s.view), 0.5)
	assert_eq(screen.layer.items, [], "no intents while a turn plays")
	assert_eq(screen.layer.grounds, [])


func test_the_perspective_picker_offers_other_views_once_over() -> void:
	var m := _match()
	var s := ArenaSeat.new(m)
	var screen := _screen(s)
	screen.show_battle(0)
	assert_false(screen.view_pick.visible, "a running match has only the player's own view")
	assert_false(s.view_as(Perspective.omniscient()), "refused while it runs")
	m.turn_limit = m.turn
	assert_true(m.is_over())
	screen.sync_perspectives()
	assert_true(screen.view_pick.visible)
	watch_signals(screen)
	screen.pick_perspective(Perspective.of_player(ArenaMatch.AI))
	assert_signal_emitted(screen, "perspective_changed")
	assert_true(s.view.equals(Perspective.of_player(ArenaMatch.AI)), "the seat observes through it")


func test_matchup_chips_name_your_creatures_on_foes() -> void:
	var m := _match()
	var chips: Dictionary = ArenaSeat.new(m).overlay_items(0, false)["chips"]
	for key: String in chips:
		assert_true(key.begins_with("p%d_" % ArenaMatch.AI))
		assert_true(String(chips[key]).begins_with("Yours hit / it hits: "))
	assert_eq(ArenaOverlays.times(500), "×½")
	assert_eq(ArenaOverlays.times(2000), "×2")


func test_creature_arena_hosts_the_battle_screen() -> void:
	var a: CreatureArena = load("res://src/presentation/arena/creature_arena.tscn").instantiate()
	add_child_autofree(a)
	a.open_battle(_match(), "")
	assert_true(a.battle is BattleScreen)
	assert_true(a.battle.is_inside_tree(), "the screen is hosted in the arena's tree")
	assert_eq(a.battle.layer.get_parent(), a.battle.view)
	assert_eq(a.battle.seat, a.seat)
	assert_eq(a.battle.planning.vocabulary, a.seat.orders, "the screen listens to the seat's vocabulary")
	assert_eq(a.battle.radial.get_parent(), a, "the ring sits over the whole arena")
	assert_eq(a.deploy_marks, a.battle.overlay.get("deploy"), "the arcs come from the seat's overlay")
	assert_eq(a.intents, a.battle.overlay.get("readings"))
	assert_eq(a.battle.view_pick.get_parent().name, "TopBar", "the picker sits in the top bar")
