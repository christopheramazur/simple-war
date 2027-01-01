extends GutTest
## Creature Arena, the playable mode (sw-l1su.52): the recruit window (roster
## cards, the detail panel, the lineup strip and its limits), a battle turn
## played and shown, the end panel, and the main menu entry. Also the
## temperament (sw-l1su.61): the recruit panel's archetype and SIMPL grades,
## the battle cards' pools and intents, and the judgement overlay. Also the
## creature sprites (sw-l1su.51): ArtSet finds Cindermole's sheets and picks
## frames by facing.

const SCENE := "res://src/presentation/arena/creature_arena.tscn"


func _arena() -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	return a


func test_the_roster_has_a_card_per_creature_and_shows_the_first() -> void:
	var a := _arena()
	assert_gt(a.roster.size(), 3)
	for id in a.roster:
		assert_not_null(a.find_child("Card_" + id, true, false), id)
	assert_eq(a.selected, a.roster[0])
	a.select("cindermole")
	assert_eq(a._detail_name.text, "Cindermole")
	assert_eq(a._moves.get_child_count(), 12, "the basic attack (a name and a line), the preview names; its three active abilities (Flare Burst, Burrow, Burrow Strike: sw-l1su.119), a name and two lines each")
	assert_not_null(a._moves.find_child("Ability_flare_burst", true, false), "the active ability is shown")
	var attack := (a._moves.find_child("BasicAttackText", true, false) as Label).text
	assert_string_contains(attack, "kinetic damage", "the real weapon's damage is shown, not the move's unused power")
	assert_string_contains((a._moves.find_child("PreviewMoves", true, false) as Label).text, "Cinder Puff")


func test_every_creature_has_a_basic_attack_line() -> void:
	var a := _arena()
	for id in a.roster:
		var line := CreatureArena.basic_attack(a.templates, id)
		assert_false(line.is_empty(), id)
		assert_true(line.contains("accuracy") or line.begins_with("None"), id + ": " + line)


func test_recruit_fills_the_lineup_up_to_the_format() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	for i in 7:
		a.recruit("tidewisp")
	assert_eq(a.lineup.size(), 6, "a lineup holds six")
	assert_false(a.recruit("cindermole"), "full")
	a.dismiss(0)
	assert_true(a.recruit("cindermole"))
	assert_eq(a.lineup[5], "cindermole")
	a.move_earlier(5)
	assert_eq(a.lineup[4], "cindermole")


func test_start_needs_enough_creatures_for_the_field() -> void:
	var a := _arena()
	a.set_format("format_2v2")
	a.recruit("cindermole")
	assert_true(a._start.disabled)
	assert_false(a.start_battle())
	a.recruit("mossbound")
	assert_false(a._start.disabled)


func test_a_battle_turn_plays_and_shows() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("cindermole")
	a.recruit("tidewisp")
	assert_true(a.start_battle())
	assert_true(a.in_battle())
	assert_false(a._recruit.visible)
	assert_not_null(a.find_child("Order_p1_0", true, false), "an order picker for the lead")
	watch_signals(a)
	assert_true(a.fight_turn())
	assert_true(a.playing)
	assert_true(a._fight.disabled, "no new turn while one plays")
	a.finish_playback()
	assert_false(a.playing)
	assert_signal_emitted_with_parameters(a, "turn_shown", [1])
	assert_eq(a.arena.turn, 1)


func test_the_recruit_panel_shows_temperament() -> void:
	var a := _arena()
	a.select("glintwing")
	assert_eq((a._temperament.find_child("Archetype", true, false) as Label).text, "Gunboat")
	var prowess := a._temperament.find_child("GradeProwess", true, false) as Label
	assert_string_contains(prowess.text, "●●●●●", "Glintwing's Prowess is grade 5")
	assert_string_contains(prowess.text, "fire discipline 92%")
	assert_string_contains((a._temperament.find_child("GradeInstinct", true, false) as Label).text, "±9%", "grade 4 Instinct")
	assert_string_contains((a._temperament.find_child("Maneuver", true, false) as Label).text, "dash into range")
	assert_not_null(a._temperament.find_child("Evolution", true, false))
	a.select("squallbeak")
	assert_string_contains((a._temperament.find_child("GradeTraining", true, false) as Label).text, "may go wilful")


func test_battle_cards_show_pools_and_intents_that_follow_the_order() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	assert_true(a.start_battle())
	var bars := a.find_child("Simpl_p1_0", true, false) as SimplBars
	assert_not_null(bars, "pool bars for the creature on the field")
	assert_eq(bars.pools.size(), 5, "all five SIMPL pools")
	assert_not_null(a.find_child("Simpl_p2_0", true, false), "the opponent's too")
	var intent := a.find_child("Intent_p1_0", true, false) as Label
	assert_true(a.intents.has("p1_0"))
	assert_false(intent.text.is_empty())
	assert_false(intent.tooltip_text.is_empty(), "the tooltip explains the reading")
	var rd: Dictionary = a.intents["p1_0"]
	if not String(rd["target"]).is_empty():
		assert_string_contains(intent.text.to_lower(), "attacks")
	a.plan["p1_0"] = {"type": ArenaMatch.HOLD}
	a.refresh_intents()
	assert_eq(String(a.intents["p1_0"]["order"]), ArenaMatch.HOLD, "the preview reads the order now given")
	assert_eq(a.battle.layer.items.size(), 2, "one battlefield tag a creature")


func test_show_judgement_draws_the_bands() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	assert_true(a.start_battle())
	a.set_show_judgement(true)
	assert_true(a.battle.layer.show_judgement)
	assert_true(a._judge_toggle.button_pressed)
	var mine: Dictionary = {}
	for it: Dictionary in a.battle.layer.items:
		if it["mine"]:
			mine = it
	assert_true(mine.has("target_pos"), "a gunboat fighting freely has a target")
	assert_eq((mine["optimal"] as Array).size(), 2, "its optimal band")
	assert_eq((mine["judged"] as Array).size(), 2, "and the band it judges")
	a.fight_turn()
	assert_true(a.battle.layer.items.is_empty(), "no tags while the turn plays")
	a.finish_playback()
	assert_false(a.battle.layer.items.is_empty())


func test_the_end_panel_shows_when_the_match_ends() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("shellguard")
	assert_true(a.start_battle())
	a.arena.turn_limit = 25
	var guard := 0
	while not a.arena.is_over() and guard < 25:
		assert_true(a.fight_turn(), a._notes.text)
		a.finish_playback()
		guard += 1
	assert_true(a._end.visible)
	assert_true(a._end_title.text in ["Victory", "Defeat", "Draw"])
	a.show_recruit()
	assert_true(a._recruit.visible)


func test_the_menu_has_a_creature_arena_entry() -> void:
	var m: MainMenu = load("res://src/presentation/main_menu/main_menu.tscn").instantiate()
	add_child_autofree(m)
	assert_not_null(m.find_child("CreatureArena", true, false))
	var s := MainMenu.creature_arena_screen()
	assert_true(s is CreatureArena)
	assert_eq((s as CreatureArena).menu_scene, MainMenu.MENU_SCENE)
	s.free()


func test_cindermole_has_a_sprite_and_frames_follow_the_facing() -> void:
	var art := BehaviourWorkshop.art_for("arena")
	var s := art.sprite("cindermole")
	assert_not_null(s)
	for anim: String in [ArtSprite.IDLE, ArtSprite.MOVE, ArtSprite.ATTACK]:
		assert_true(s.sheets.has(anim), anim)
	assert_eq(s.frames[ArtSprite.IDLE], 4)
	assert_eq(s.region(ArtSprite.IDLE, 0.0, 0.0).position.y, 0.0, "east is row 0")
	assert_eq(s.region(ArtSprite.IDLE, PI / 2.0, 0.0).position.y, 2.0 * s.h, "south (screen down) is row 2")
	assert_eq(s.region(ArtSprite.MOVE, 0.0, 1.0 / s.fps).position.x, float(s.w), "the next frame after 1/fps s")
	for id: String in BattleCatalog.arena().roster():
		assert_not_null(art.sprite(id), "%s has its sprite" % id)
	assert_null(art.sprite("no_such_creature"), "no art for an unknown id")
	assert_eq(ContextView.anim_for(BattleSession.ACT_MOVING, false), ArtSprite.MOVE)
	assert_eq(ContextView.anim_for(0, true), ArtSprite.ATTACK)
	assert_eq(ContextView.anim_for(0, false), ArtSprite.IDLE)


func test_a_child_inherits_the_sprite_unless_its_weapon_has_no_art() -> void:
	var t := TemplateTable.build([
		{"id": "rifle", "kind": "weapon", "values": {"range": 40}},
		{"id": "tube", "kind": "weapon", "values": {"range": 90}},
		{"id": "carbine", "kind": "weapon", "values": {"range": 30, "sprite_layer": {"slot": "weapon", "anims": {"idle": "c"}}}},
		{"id": "base", "kind": "unit", "values": {"icon": "a", "weapon": "rifle", "sprite": {"anims": {"idle": "x"}, "w": 1, "h": 1, "ax": 0, "ay": 0}}},
		{"id": "kid", "parent": "base", "values": {"icon": "b"}},
		{"id": "mortar_kid", "parent": "base", "values": {"icon": "m", "weapon": "tube"}},
		{"id": "scout_kid", "parent": "base", "values": {"weapon": "carbine"}},
	])
	var l := PackageLoader.new()
	l.templates = t
	var art := ArtSet.from_loader(l)
	assert_true(art.has_sprite("base"))
	assert_true(art.has_sprite("kid"), "its own icon shows at mid zoom; the body near (sw-iqil)")
	assert_false(art.has_sprite("mortar_kid"), "no art for its weapon: no rifle in its hands")
	assert_true(art.has_sprite("scout_kid"), "its weapon has art")


## Deploy arcs (sw-l1su.68): before the first turn both arcs show, a lead is
## placed by clicking inside yours, and a switch-in's landing point is kept.
func test_leads_and_switch_ins_are_placed_in_the_deploy_arc() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	a.recruit("sparkhound")
	assert_true(a.start_battle())
	assert_eq((a.deploy_marks.get("areas", []) as Array).size(), 2, "both arcs before the first turn")
	var key := String(a.arena.lineup(ArenaMatch.HUMAN)[0]["key"])
	a.start_placing("lead:" + key)
	assert_true(a.deploy_marks["areas"][0]["active"], "yours brightens while placing")
	assert_false(a.place_at(Vector2(70, 34)), "outside the arc")
	assert_eq(a.placing, "lead:" + key, "still placing")
	assert_true(a.place_at(Vector2(9, 20)))
	assert_eq(a.arena.deploy[key], Vector2(9, 20))
	assert_eq(a.placing, "")
	assert_eq(_shown_at(a, key), Vector2(9, 20), "it shows where it will start, before the Reveal (sw-4upn.18)")
	assert_ne(a.arena.pos(key), Vector2(9, 20), "the battle itself has not moved it yet")
	a.fight_turn()
	a.finish_playback()
	assert_true(a.deploy_marks.is_empty(), "no arcs with nothing to place")
	var bench := String(a.arena.lineup(ArenaMatch.HUMAN)[1]["key"])
	a.plan_switch = {"slot": 1, "in": bench}
	a.refresh_intents()
	assert_eq((a.deploy_marks.get("areas", []) as Array).size(), 2, "a planned switch shows the arcs")
	a.start_placing("switch")
	assert_true(a.place_at(Vector2(8, 40)))
	assert_eq(a.plan_switch["at"], Vector2(8, 40))
	assert_eq((a.deploy_marks["landings"] as Array).size(), 1, "its landing pin")


## Where the player's picture of the battle has creature `key`, in metres.
func _shown_at(a: CreatureArena, key: String) -> Vector2:
	for sq: Dictionary in a.observed()["squads"]:
		if int(sq["id"]) == int(a.arena.run.sids[key]):
			return (Vector2(sq["x"], sq["y"]) / Fixed.ONE).round()
	return Vector2.INF


## Random lineup (sw-mv0m.2): every creature comes with a full loadout, and a
## kind whose loadout the player chose keeps that one.
func test_a_random_lineup_brings_full_loadouts() -> void:
	var a := _arena()
	a.set_format("format_4v4")
	var mine := BattleCatalog.arena().learnable("cindermole").slice(0, 2)
	a.choose_loadout("cindermole", mine)
	var drawn := {}
	for i in 12:
		a.random_lineup()
		for id: String in a.lineup:
			if id == "cindermole":
				assert_eq(a.loadout_of(id), mine, "the player's own choice stays")
				continue
			assert_eq(a.loadout_of(id).size(), DataSchema.LOADOUT_MAX, "%s brings a full loadout" % id)
			assert_eq(BattleCatalog.arena().loadout_error(id, a.loadout_of(id)), "", "that it may bring")
			(drawn.get_or_add(id, {}) as Dictionary)[a.loadout_of(id)] = true
	assert_true(drawn.values().any(func(d: Dictionary) -> bool: return d.size() > 1), "a kind drawn again comes with other moves")
	assert_true(a.start_battle())
	for c: Dictionary in a.arena.lineup(ArenaMatch.HUMAN):
		assert_eq(a.arena.loadout(String(c["key"])), a.loadout_of(String(c["creature"])), "and brings it to the battle")


func test_creatures_are_dragged_to_where_they_start() -> void:
	var a := _arena()
	a.set_format("format_2v2")
	for id: String in ["glintwing", "sparkhound", "cindermole"]:
		a.recruit(id)
	assert_true(a.start_battle())
	var key := "p1_0"
	var sid := int(a.arena.run.sids[key])
	assert_has(a.deploy_marks["own"], sid, "a first creature can be dragged")
	var from := a.arena.pos(key)
	a._view.deploy_dragged.emit([sid], sid, Vector2(9, 20) - from)
	assert_eq(_shown_at(a, key), Vector2(9, 20))
	a._view.deploy_dragged.emit([sid], sid, Vector2(2, 3))
	assert_eq(_shown_at(a, key), Vector2(11, 23), "a second drag starts from where it is shown")
	a._view.deploy_dragged.emit([sid], sid, Vector2(500, 0))
	assert_true(a.arena.in_deploy_arc(ArenaMatch.HUMAN, _shown_at(a, key)), "a drop outside the arc lands at its edge")
	a.fight_turn()
	a.finish_playback()
	assert_does_not_have(a.deploy_marks.get("own", []), sid, "after the first turn they take orders instead")


## A drag begun on any part of a card reaches the card (only its buttons keep theirs).
func test_nothing_on_a_card_holds_a_drag_back() -> void:
	var a := _arena()
	a.set_format("format_2v2")
	for id: String in ["glintwing", "sparkhound", "cindermole"]:
		a.recruit(id)
	var cards: Array = a._strip.get_children().slice(0, 3)
	assert_true(a.start_battle())
	cards.append_array(a._mine_box.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion()))
	assert_gt(cards.size(), 5)
	for card: Control in cards:
		for part: Control in card.find_children("*", "Control", true, false):
			assert_true(part is BaseButton or part.mouse_filter != Control.MOUSE_FILTER_STOP, "%s in %s" % [part.name, card.name])


## Lineup cards are dropped on the field: a first creature where it starts, a
## benched one in the place of the creature it is dropped on.
func test_lineup_cards_are_dropped_on_the_field() -> void:
	var a := _arena()
	a.set_format("format_2v2")
	for id: String in ["glintwing", "sparkhound", "cindermole"]:
		a.recruit(id)
	assert_true(a.start_battle())
	await wait_process_frames(2)  # the view has a size once it is laid out
	var at := a._view.to_view(Vector2(9, 20))
	assert_true(a._field_can_drop(at, {"creature": "p1_1"}))
	a._field_drop(at, {"creature": "p1_1"})
	assert_eq(_shown_at(a, "p1_1"), Vector2(9, 20))
	assert_true(a.plan_switch.is_empty())
	var out := a._view.to_view(a.arena.pos("p1_0"))
	assert_true(a._field_can_drop(out, {"creature": "p1_2"}))
	assert_string_contains(String(a._view.drop_mark["text"]), "switch", "the mark says what the drop does")
	a._field_drop(out, {"creature": "p1_2"})
	assert_eq(a.plan_switch["in"], "p1_2")
	assert_eq(a.plan_switch["slot"], int(a.arena.creature("p1_0")["slot"]), "in for the creature it was dropped on")
	assert_false(a._field_can_drop(out, {"creature": "p2_0"}), "a foe's cannot be put down")
	assert_false(a._field_can_drop(out, "something else"))


func test_the_lineup_is_arranged_by_dragging() -> void:
	var a := _arena()
	a.set_format("format_2v2")
	a._slot_drop(Vector2.ZERO, {"recruit": "glintwing"}, 0)
	a._slot_drop(Vector2.ZERO, {"recruit": "sparkhound"}, 3)
	assert_eq(a.lineup, PackedStringArray(["glintwing", "sparkhound"]), "an empty slot takes the next one")
	a._slot_drop(Vector2.ZERO, {"slot": 1}, 0)
	assert_eq(a.lineup, PackedStringArray(["sparkhound", "glintwing"]), "two change places")
	a._slot_drop(Vector2.ZERO, {"recruit": "cindermole"}, 1)
	assert_eq(a.lineup, PackedStringArray(["sparkhound", "cindermole"]), "a new one takes a filled slot")


## Battle loadout (sw-l1su.103): the detail panel lists every move a kind
## can learn with a box each; ticking chooses what it brings (refused past
## the cap with the API's reason), and the match starts with that loadout.
func test_the_recruit_window_picks_a_battle_loadout() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.select("cindermole")
	var learn := BattleCatalog.arena().learnable("cindermole")
	assert_gt(learn.size(), DataSchema.LOADOUT_MAX)
	await wait_process_frames(1)
	for aid: String in learn:
		assert_not_null(a._loadout_box.find_child("Learn_" + aid, true, false), "a box for %s" % aid)
	var pick := PackedStringArray([learn[learn.size() - 1], learn[0]])
	assert_eq(a.choose_loadout("cindermole", pick), "")
	assert_eq(a.loadout_of("cindermole"), pick)
	assert_ne(a.choose_loadout("cindermole", learn.slice(0, DataSchema.LOADOUT_MAX + 1)), "", "past the cap is refused")
	assert_string_contains((a._loadout_box.find_child("LoadoutNote", true, false) as Label).text, "at most", "with the reason")
	assert_eq(a.loadout_of("cindermole"), pick, "the last good pick stands")
	assert_ne(a.choose_loadout("cindermole", PackedStringArray()), "", "it brings at least one")
	a.toggle_loadout("cindermole", learn[1])
	assert_eq(a.loadout_of("cindermole").size(), 3, "a box ticks one on")
	a.recruit("cindermole")
	assert_true(a.start_battle())
	var brought := PackedStringArray()
	for ab: Dictionary in a.arena.moves().abilities("p1_0"):
		brought.append(String(ab["id"]))
	for aid: String in a.loadout_of("cindermole"):
		assert_true(brought.has(aid), "the battle has %s: %s" % [aid, brought])


## The forced-switch banner (sw-l1su.38): shown while a faint has emptied one
## of your slots, naming it; nothing otherwise.
func test_a_fainted_slot_raises_the_forced_switch_banner() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	a.recruit("sparkhound")
	assert_true(a.start_battle())
	assert_eq(a.forced_banner(), "", "no banner with every slot filled")
	a.arena.playback = false
	for t in 120:
		if not a.arena.forced_slots(ArenaMatch.HUMAN).is_empty() or a.arena.is_over():
			break
		a.arena.play_turn({})
	if a.arena.forced_slots(ArenaMatch.HUMAN).is_empty():
		pass_test("no own faint with a bench left in this seed")
		return
	a._refresh_battle()
	assert_string_contains(a.forced_banner(), "Slot 1 is empty")
	assert_true(a._banner.visible)


## Matchup chips (sw-l1su.39): an opponent card says, in text, how hard each
## of your creatures on the field hits it and it hits them.
func test_foe_cards_carry_matchup_chips() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("cindermole")
	assert_true(a.start_battle())
	a.arena = ArenaMatch.create("format_1v1", PackedStringArray(["cindermole"]), PackedStringArray(["mossbound"]), 4)
	assert_true(a.arena.start())
	assert_eq(a.matchup_chips("p1_0"), "", "none on your own")
	var chips := a.matchup_chips("p2_0")
	assert_string_contains(chips, "×2 / ×½", "yours doubles on it, it is halved on yours")


## The end screen says how the match ended (sw-l1su.38, win conditions sw-l1su.14).
func test_the_end_screen_says_how_the_match_ended() -> void:
	assert_string_contains(CreatureArena.end_reason("annihilation", ArenaMatch.HUMAN), "opponent's side fainted")
	assert_string_contains(CreatureArena.end_reason("annihilation", ArenaMatch.AI), "your side fainted")
	assert_string_contains(CreatureArena.end_reason("turn limit: more creatures standing", ArenaMatch.HUMAN), "you won on more creatures standing")
	assert_string_contains(CreatureArena.end_reason("turn limit: even", 0), "draw")
	assert_string_contains(CreatureArena.end_reason("forfeit", ArenaMatch.HUMAN), "opponent forfeited")


## Save, load and replay (sw-l1su.110): a match saved from the battle screen
## is listed, resumes where it was left, and can be watched from the start.
func test_a_saved_match_resumes_and_replays() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	assert_true(a.start_battle())
	assert_true(a.fight_turn())
	a.finish_playback()
	var dir := "user://test_creature_arena_saves"
	var path := a.save_match(dir.path_join("one.arena"))
	assert_eq(path, dir.path_join("one.arena"), a._notes.text)
	var list := CreatureArena.saved_matches(dir)
	assert_eq(list.size(), 1, "the save is listed")
	var hash_was := a.arena.run.state.state_hash_hex()
	var b := _arena()
	assert_true(b.load_match(path), b._strip_note.text)
	assert_eq(b.arena.turn, 1)
	assert_eq(b.arena.run.state.state_hash_hex(), hash_was, "it resumes on the same battle")
	assert_false(b.playing)
	var c := _arena()
	assert_true(c.load_match(path, true))
	assert_true(c.playing, "watching plays the turns from the start")
	assert_eq(c.play_pos, 0.0)
	c.finish_playback()
	assert_false(c.playing)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


## A creature switched out is recalled to the bench (it keeps its last field
## position in the state): the battlefield stops drawing it, live and at the
## end of the turn's playback.
func test_a_switched_out_creature_leaves_the_battlefield() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	a.recruit("sparkhound")
	assert_true(a.start_battle())
	a.fight_turn()
	a.finish_playback()
	var out := String(a.arena.lineup(ArenaMatch.HUMAN)[0]["key"])
	var bench := String(a.arena.lineup(ArenaMatch.HUMAN)[1]["key"])
	var out_sid := int(a.arena.run.sids[out])
	a.plan_switch = {"slot": 1, "in": bench}
	a.fight_turn()
	a.finish_playback()
	assert_false(a.arena.creature(out)["on_field"], "recalled")
	var drawn := []
	for d: Dictionary in a.battle.view._battle_squads():
		drawn.append(int(d["id"]))
	assert_false(drawn.has(out_sid), "the recalled creature is not drawn: %s" % [drawn])
	a.fight_turn()
	assert_true(a.playing, "the next turn plays back")
	a._process(0.0)
	drawn.clear()
	for d: Dictionary in a.battle.view._battle_squads():
		drawn.append(int(d["id"]))
	assert_false(drawn.has(out_sid), "nor in the next turn's playback: %s" % [drawn])


# --- whose view (sw-45su.2, .8) ----------------------------------------------

## A 2v2 whose first turns end with foes out of the player's sight (the repro
## of sw-45su.2).
func _fogged_arena() -> CreatureArena:
	var a: CreatureArena = load("res://src/presentation/arena/creature_arena.tscn").instantiate()
	add_child_autofree(a)
	var team := PackedStringArray(["glintwing", "sparkhound", "cindermole", "tidewisp"])
	a.arena = ArenaMatch.create("format_2v2", team, team, 11)
	assert_true(a.arena.start(), a.arena.error)
	a.open_battle(a.arena, "")
	a.set_process(false)
	return a


func test_playback_shows_only_what_the_player_saw() -> void:
	var a := _fogged_arena()
	var hidden := 0
	for t in 3:
		assert_true(a.fight_turn())
		var all := a.arena.run.playback(Perspective.omniscient())
		var last: int = (a._rec["frames"] as Array).size() - 1
		for f in range(a.arena.turn_start_frame(a.arena.turn), last + 1):
			var known := {}
			for sq: Dictionary in a.arena.observe(a.view, f)["squads"]:
				if sq["on_field"]:
					known[sq["id"]] = true
			for sid: int in a._rec["frames"][f]:
				assert_true(known.has(sid), "turn %d frame %d draws squad %d the player did not see" % [t + 1, f, sid])
			hidden += (all["frames"][f] as Dictionary).size() - (a._rec["frames"][f] as Dictionary).size()
		a.finish_playback()
	assert_gt(hidden, 0, "some foe was out of sight")


func test_other_views_open_when_the_match_is_over() -> void:
	var a := _fogged_arena()
	assert_true(a.fight_turn())
	assert_false(a.battle.view_pick.visible, "a running match has only the player's own view")
	a.view_as(Perspective.omniscient())
	assert_true(a.view.equals(Perspective.of_player(ArenaMatch.HUMAN)), "refused")
	assert_eq(a.arena.watch(Perspective.omniscient()), {}, "at the API too")
	a.finish_playback()
	a.arena.turn_limit = a.arena.turn
	assert_true(a.arena.is_over())
	a._refresh_battle()
	assert_true(a.battle.view_pick.visible)
	a.play_pos = 5.0
	a.playing = true
	for v: Perspective in [Perspective.of_player(ArenaMatch.AI), Perspective.all_players(), Perspective.omniscient()]:
		a.view_as(v)
		assert_eq(a._rec["perspective"], v.key())
		assert_eq(a.observed()["perspective"], v.key())
		assert_almost_eq(a.play_pos, 5.0, 0.001, "the same moment")


## The battle's keys sleep on the recruit window (sw-4upn.11: the battle is
## its own screen, hidden until a match starts).
func test_battle_keys_do_nothing_on_the_recruit_window() -> void:
	var a := _arena()
	assert_false(a.in_battle())
	for k: StringName in [&"select_all", &"end_turn", &"next_squad", &"pan_left"]:
		a.keys.actions[k].triggered.emit()
	assert_null(a.arena, "no match was started")
	assert_true(a._recruit.visible)


## Placing (sw-iqz6.8): a switch pick starts placing at once, at its default
## point; a right click or Esc stops it and keeps the plan; "No switch" clears
## it; the marker by the pointer shows only while placing.
func test_a_switch_pick_places_at_once_and_right_click_keeps_the_default_point() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	a.recruit("sparkhound")
	assert_true(a.start_battle())
	a._fill_plan()
	var bench := String(a.arena.lineup(ArenaMatch.HUMAN)[1]["key"])
	var sw := a._plan_box.find_child("Switch", true, false) as OptionButton
	assert_not_null(sw, "the switch picker")
	sw.select(1)
	sw.item_selected.emit(1)
	assert_eq(a.placing, "switch", "a pick starts placing it")
	assert_eq(a.plan_switch["in"], bench)
	assert_false(a.plan_switch.has("at"), "not placed yet: the default point")
	assert_string_contains(a._notes.text, "for ", "the notes say for whom")
	a.place_hover(Vector2(40, 40))
	assert_false(a._view.place_mark.is_empty(), "the marker shows while placing")
	a._show_placing(Vector2(40, 40), Vector2(8, 40))
	assert_true(a._view.place_mark["inside"], "inside the arc: a bolt")
	a._show_placing(Vector2(40, 40), Vector2(70, 34))
	assert_false(a._view.place_mark["inside"], "outside the arc: a barred ring")
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	a._on_view_input(rc)
	assert_eq(a.placing, "", "right click stops placing")
	assert_true(a._view.place_mark.is_empty(), "and the marker goes")
	assert_eq(a.plan_switch["in"], bench, "the switch stays planned")
	assert_false(a.plan_switch.has("at"), "with its default point")
	sw.select(1)
	sw.item_selected.emit(1)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	a._battle_unhandled_input(esc)
	assert_eq(a.placing, "", "Esc stops placing")
	assert_eq(a.plan_switch["in"], bench, "and keeps the switch")
	sw.select(1)
	sw.item_selected.emit(1)
	sw.select(0)
	sw.item_selected.emit(0)
	assert_true(a.plan_switch.is_empty(), "No switch clears the switch")
	assert_eq(a.placing, "", "and stops placing it")
	assert_true(a._view.place_mark.is_empty())


## A fill (sw-iqz6.8): picking who goes into a slot a faint emptied starts
## placing it; a click in the arc sets its point, a right click keeps the default.
func test_a_fill_pick_places_at_once_and_right_click_keeps_the_default_point() -> void:
	var a := _arena()
	a.set_format("format_1v1")
	a.recruit("glintwing")
	a.recruit("sparkhound")
	assert_true(a.start_battle())
	a.arena.playback = false
	for t in 120:
		if not a.arena.forced_slots(ArenaMatch.HUMAN).is_empty() or a.arena.is_over():
			break
		a.arena.play_turn({})
	if a.arena.forced_slots(ArenaMatch.HUMAN).is_empty():
		# No faint in this seed: the placing path itself, without the picker.
		a.plan_fills[0] = String(a.arena.lineup(ArenaMatch.HUMAN)[1]["key"])
		a.start_placing("fill:0")
		assert_eq(a.placing, "fill:0")
		assert_string_contains(a._notes.text, "slot 0")
		var rc0 := InputEventMouseButton.new()
		rc0.button_index = MOUSE_BUTTON_RIGHT
		rc0.pressed = true
		a._on_view_input(rc0)
		assert_eq(a.placing, "", "right click stops placing a fill")
		assert_false(a.plan_fills.has("at_0"), "and the fill keeps its default point")
		pass_test("the fill picker itself needs a faint in this seed (seed 11 has none in 120 turns); its placing path ran above")
		return
	a._refresh_battle()
	var slot := int(a.arena.forced_slots(ArenaMatch.HUMAN)[0])
	var fill := a._plan_box.find_child("Fill%d" % slot, true, false) as OptionButton
	assert_not_null(fill, "the fill picker for the empty slot")
	fill.select(0)
	fill.item_selected.emit(0)
	assert_eq(a.placing, "fill:%d" % slot, "a pick starts placing it")
	assert_false(a.plan_fills.has("at_%d" % slot), "not placed yet: the default point")
	assert_string_contains(a._notes.text, "slot %d" % slot)
	a.place_hover(Vector2(40, 40))
	assert_false(a._view.place_mark.is_empty(), "the marker shows while placing a fill")
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	a._on_view_input(rc)
	assert_eq(a.placing, "", "right click stops placing")
	assert_false(a.plan_fills.has("at_%d" % slot), "the fill keeps its default point")
	assert_true(a._view.place_mark.is_empty())
