extends GutTest
## The pair-relation tooltip (sw-bafi.7, U1 C6b): with a squad selected or
## inspected and a different squad hovered, the tooltip lists RelationText's
## lines for the pair, read live in Planning and from the frame shown in
## playback. Nothing for the same squad, an unseen one, or no selection; it
## is a glossary tooltip (the "Relation" term) clamped on screen.

const ROOM := "res://src/presentation/war_room/war_room.tscn"
const MOCK := "res://src/presentation/mocks/relation_tooltip_mock.gd"
const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _fact(kind: String, value: String, data: Dictionary = {}) -> Dictionary:
	return {"kind": kind, "value": value, "from": 1, "to": 2, "rule": "test", "data": data}


func test_the_frame_is_the_one_the_playback_shows() -> void:
	var rec := {"frames": [0, 1, 2, 3, 4]}
	assert_eq(RelationTip.frame_at(rec, 0.0), 0, "the start")
	assert_eq(RelationTip.frame_at(rec, 0.5), 2)
	assert_eq(RelationTip.frame_at(rec, 1.0), 4, "the end, never past it")
	assert_eq(RelationTip.frame_at({"frames": []}, 0.5), -1, "no frames, no frame")
	assert_eq(RelationTip.frame_at({}, 0.5), -1)


func test_no_tip_for_the_same_squad_or_without_a_selection() -> void:
	# Both returns happen before any session is read, so none is needed.
	assert_eq(RelationTip.for_pair(null, 0, false, -1, 7, 7, null), {}, "self")
	assert_eq(RelationTip.for_pair(null, 0, false, -1, -1, 7, null), {}, "no selection")
	assert_eq(RelationTip.for_pair(null, 0, false, -1, 7, -1, null), {}, "nothing hovered")


func test_the_tip_is_the_relation_term_with_the_lines_as_its_body() -> void:
	var g := Glossary.from_templates(PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"])).templates)
	var facts := [_fact("range", "in_range"), _fact("targeting", "firing")]
	var tip := RelationTip.from_facts(facts, g)
	assert_eq(tip["title"], g.name_of("term_relation"), "named by the glossary term")
	assert_eq(tip["title"], "Relation")
	assert_eq(tip["text"], "Firing at the enemy\nIn range", "RelationText's lines, one per line")
	assert_eq(tip["value"], "", "no live value")
	assert_eq(RelationTip.from_facts([], g), {}, "no facts, no tip")
	assert_eq(RelationTip.from_facts([_fact("gossip", "rumour")], g), {}, "unknown kinds say nothing")


func test_the_tip_is_kept_on_screen() -> void:
	var win := Rect2(0, 0, 800, 600)
	var box := Vector2(300, 120)
	var at := GlossaryTooltip.at_cursor(Vector2(790, 590), box, win)
	assert_true(win.encloses(Rect2(at, box)), "right and bottom edges clamped")
	var near := GlossaryTooltip.at_cursor(Vector2(100, 100), box, win)
	assert_false(Rect2(near, box).has_point(Vector2(100, 100)), "room to spare: clear of the pointer")
	assert_gt(near.y, 100.0, "below it")
	# Beside the squad it describes, never over it (sw-o0oz).
	var squad := Rect2(380, 250, 90, 120)
	var by := GlossaryTooltip.at_cursor(Vector2(420, 300), box, win, squad)
	assert_false(Rect2(by, box).intersects(squad), "clear of the squad")
	assert_true(win.encloses(Rect2(by, box)))


func test_planning_and_playback_read_the_session() -> void:
	var s := _session()
	s.open_view = true  # the test lists every squad a frame holds
	var fighter := ZoneController.new(1)
	var planned := 0
	var played := 0
	for i in 40:
		_turn(s, fighter)
		if s.clock.phase == PulseClock.Phase.PLANNING:
			for eid: int in s.battles:
				var ids := _squad_ids(s.battles[eid].state)
				for a: int in ids:
					for b: int in ids:
						var tip := RelationTip.for_pair(GameClient.new(s, 1), eid, false, -1, a, b, null)
						assert_eq(tip, RelationTip.from_facts(s.battle_relation(1, eid, a, b), null), "planning reads the live relation")
						planned += int(not tip.is_empty())
		for eid: int in s._playback:
			var frames: Array = s.playback(Perspective.omniscient())[eid]["frames"]
			var f := RelationTip.frame_at(s.playback(Perspective.omniscient())[eid], 0.5)
			var ids := _squad_ids_at(frames[f])
			for a: int in ids:
				for b: int in ids:
					var tip := RelationTip.for_pair(GameClient.new(s, 1), eid, true, f, a, b, null)
					assert_eq(tip, RelationTip.from_facts(s.playback_relation(1, eid, f, a, b), null), "playback reads the frame")
					played += int(not tip.is_empty())
		if planned > 0 and played > 0:
			break
	assert_gt(planned, 0, "a planned battle shows a pair relation")
	assert_gt(played, 0, "a played battle shows a pair relation at the frame")


func test_the_battle_view_shows_the_tip_only_over_a_squad() -> void:
	var root: Control = load(MOCK).build()
	add_child_autofree(root)
	await wait_process_frames(2)
	var v: ContextView = null
	for c: Node in root.get_children():
		if c is ContextView:
			v = c
	assert_not_null(v, "the mock's battle view")
	if v == null:
		return
	var tip := {"title": "Relation", "text": "In range", "value": "", "change": 0, "see": []}
	v.set_relation_tip(tip)
	assert_false(v.relation_tip_shown(), "no squad under the cursor: nothing")
	v._hover_squad = 1
	v._refresh_relation_tip()
	assert_true(v.relation_tip_shown(), "over a squad, with a tip: shown")
	v._hover_mark = {"kind": StatusMarks.COOLDOWN}
	v._refresh_relation_tip()
	assert_false(v.relation_tip_shown(), "a status mark under the cursor has its own tooltip")
	v._hover_mark = {}
	v.set_relation_tip({})
	assert_false(v.relation_tip_shown(), "no tip, nothing shown")


## The war room, Planning: the inspected squad against a hovered enemy with a
## relation, shown; hovering the same squad shows nothing.
func test_war_room_planning_hover_shows_the_pair() -> void:
	var w: WarRoom = load(ROOM).instantiate()
	w.record_match = false
	add_child_autofree(w)
	var s := w.driver.session
	# Player 1's field commander joins the demo's bandit camp battle, as the
	# joiner test does for player 2; an enemy squad 20 m off its first squad
	# is spotted by it (VisionSystem), so a pair has a relation in Planning.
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
	assert_gt(own, -1, "our squad is in the battle")
	if own < 0:
		return
	var enemy := BattleSetup.spawn_squad(bs, 2, bs.rules.squad_index("rifle_squad"),
		bs.squads.ax[own] + 20 * ONE, bs.squads.ay[own], 0)
	Centroids.update(bs)
	VisionSystem.new().run(bs)
	w._refresh()
	w.contexts.focus_battle(eid)
	w._refresh()
	var mine := bs.squads.id_at(own)
	assert_false(s.battle_relation(1, eid, mine, enemy).is_empty(), "the pair has a relation in Planning")
	# Inspected: the selected squad. Hovering the enemy: the tooltip.
	w._inspected = mine
	w._main._hover_squad = enemy  # the cursor is over it (ContextView's own hover)
	w._on_squad_hovered(enemy)
	assert_false(w._main._relation_tip.is_empty(), "the tip is set for the pair")
	assert_eq(w._main._relation_tip["title"], "Relation")
	assert_true(w._main.relation_tip_shown(), "and shown over the squad")
	# The same squad: nothing.
	w._main._hover_squad = mine
	w._on_squad_hovered(mine)
	assert_true(w._main._relation_tip.is_empty(), "the selected squad itself: no tip")
	assert_false(w._main.relation_tip_shown())
	# An unseen squad (no such ID here) gives nothing either.
	assert_true(RelationTip.for_pair(GameClient.new(s, 1), eid, false, -1, mine, 999999, null).is_empty(), "unseen: no tip")

func _squad_ids(st: BattleState) -> Array:
	var out := []
	for row in st.squads.count():
		out.append(st.squads.id_at(row))
	return out


func _squad_ids_obs(obs: Dictionary) -> Array:
	var out := []
	for sq: Dictionary in obs.get("squads", []):
		out.append(sq["id"])
	return out


func _squad_ids_at(frame: Dictionary) -> Array:
	return frame.keys()


## A skirmish-like session with a commander marching on the battle (as in
## test_playback_relation), keep_playback on.
func _session() -> OverworldSession:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	s.keep_playback = true
	var a := Commanders.spawn(s.state, 1, "field_commander", Hex.plot(12, 4, 16))
	assert_eq(s.set_route(1, a, PackedInt64Array([Hex.plot(11, 3, 16)])), "")
	return s


func _turn(s: OverworldSession, fighter: ZoneController) -> void:
	if s.clock.phase == PulseClock.Phase.PLANNING and not s.battles.is_empty():
		var eid0: int = s.battles.keys()[0]
		s.submit_battle_orders(1, eid0, fighter.orders(s.observe_battle(1, eid0)))
	for p in s.players():
		s.ready(p)
