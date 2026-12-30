extends GutTest
## Status marks on the battle area (sw-ll4.27.6): a unit shows the crosshair
## only when it fired, holding fire and cooling down have their own marks,
## enemies get no hold reasons (fog), and the mark under a point gives the
## tooltip that names it, in planning and playback alike.

const MOCK := "res://src/presentation/mocks/status_marks_mock.gd"

const HOLD_REASONS: Array = [
	BattleActivity.Hold.FALLING_BACK, BattleActivity.Hold.NO_MOVING_FIRE, BattleActivity.Hold.MIN_RANGE,
	BattleActivity.Hold.OUT_OF_RANGE, BattleActivity.Hold.NO_LOS, BattleActivity.Hold.NOT_SPOTTED,
	BattleActivity.Hold.NO_TARGET, BattleActivity.Hold.MOVING_TO_FIRE,
]

const ALL_KINDS: Array = [
	StatusMarks.MOVING, StatusMarks.ENGAGED, StatusMarks.RELOADING, StatusMarks.HOLDING, StatusMarks.COOLDOWN,
	StatusMarks.HEALTH, StatusMarks.REACTION, StatusMarks.SPOTTED, StatusMarks.IN_RANGE, StatusMarks.NO_LOS,
	StatusMarks.RANGE,
]


func test_a_cooling_unit_does_not_show_the_crosshair() -> void:
	# The sim's ACT_ATTACKING bit is set while a unit waits out its cooldown;
	# the crosshair takes the observation's "fired" flag, which is false then.
	var kinds := StatusMarks.unit_kinds(true, BattleSession.ACT_ATTACKING, BattleActivity.Hold.COOLDOWN, false)
	assert_false(kinds.has(StatusMarks.ENGAGED), "no crosshair")
	assert_true(kinds.has(StatusMarks.COOLDOWN), "its own cooling-down mark")


func test_a_shot_shows_the_crosshair() -> void:
	assert_true(StatusMarks.unit_kinds(true, BattleSession.ACT_ATTACKING, BattleActivity.Hold.NONE, true).has(StatusMarks.ENGAGED))


func test_an_enemy_shot_shows_the_crosshair() -> void:
	# Enemy units have no hold reason (fog); their crosshair is the fired flag alone.
	assert_true(StatusMarks.unit_kinds(false, BattleSession.ACT_ATTACKING, -1, true).has(StatusMarks.ENGAGED))
	assert_false(StatusMarks.unit_kinds(false, BattleSession.ACT_ATTACKING, -1, false).has(StatusMarks.ENGAGED))


func test_a_unit_that_is_not_attacking_never_fires() -> void:
	assert_eq(StatusMarks.unit_kinds(true, 0, BattleActivity.Hold.NONE, false).size(), 0, "no marks at all")


func test_hold_reasons_mark_holding_fire() -> void:
	for code: int in HOLD_REASONS:
		assert_true(StatusMarks.holding_fire(code), BattleActivity.Hold.keys()[code])
		var kinds := StatusMarks.unit_kinds(true, 0, code, false)
		assert_true(kinds.has(StatusMarks.HOLDING), "holding fire for %s" % BattleActivity.Hold.keys()[code])
	for code: int in [BattleActivity.Hold.NONE, BattleActivity.Hold.UNARMED, BattleActivity.Hold.RELOADING,
			BattleActivity.Hold.COOLDOWN]:
		assert_false(StatusMarks.holding_fire(code), "%s is not holding fire" % BattleActivity.Hold.keys()[code])


func test_enemies_never_get_hold_marks() -> void:
	var kinds := StatusMarks.unit_kinds(false, BattleSession.ACT_ATTACKING | BattleSession.ACT_RELOADING,
		BattleActivity.Hold.OUT_OF_RANGE, false)
	assert_false(kinds.has(StatusMarks.HOLDING), "no holding fire on an enemy")
	assert_false(kinds.has(StatusMarks.COOLDOWN), "no cooling down on an enemy")
	assert_true(kinds.has(StatusMarks.RELOADING), "reloading is a fact the bits show")


func test_tray_order_follows_the_bits() -> void:
	var kinds := StatusMarks.unit_kinds(true, BattleSession.ACT_MOVING | BattleSession.ACT_RELOADING,
		BattleActivity.Hold.RELOADING, false)
	assert_eq(Array(kinds), [StatusMarks.MOVING, StatusMarks.RELOADING])


func test_the_mark_under_the_point_wins_first() -> void:
	var marks := [{"kind": "a", "rect": Rect2(0, 0, 10, 10)}, {"kind": "b", "rect": Rect2(5, 5, 10, 10)}]
	assert_eq(StatusMarks.mark_at(marks, Vector2(7, 7))["kind"], "a", "overlap: the first recorded")
	assert_eq(StatusMarks.mark_at(marks, Vector2(12, 12))["kind"], "b")
	assert_true(StatusMarks.mark_at(marks, Vector2(50, 50)).is_empty(), "nothing under the point")


func test_every_mark_kind_has_a_named_tooltip() -> void:
	for kind: String in ALL_KINDS:
		var tip := StatusMarks.mark_tip({"kind": kind, "own": true, "hold": BattleActivity.Hold.OUT_OF_RANGE,
			"seconds": 0.2, "value": 0.5})
		assert_false(String(tip.get("title", "")).is_empty(), "%s is named" % kind)
		assert_false(String(tip.get("text", "")).is_empty(), "%s says why" % kind)


func test_tooltips_reuse_the_glossary_wording() -> void:
	var holding := StatusMarks.mark_tip({"kind": StatusMarks.HOLDING, "own": true,
		"hold": BattleActivity.Hold.OUT_OF_RANGE})
	assert_eq(holding["text"], Glossary.hold_text(BattleActivity.Hold.OUT_OF_RANGE, 0))
	var cooling := StatusMarks.mark_tip({"kind": StatusMarks.COOLDOWN, "own": true,
		"hold": BattleActivity.Hold.COOLDOWN, "seconds": 0.3})
	assert_eq(cooling["text"], Glossary.hold_text(BattleActivity.Hold.COOLDOWN, 0.3))
	assert_true(String(cooling["text"]).contains("0.3"), "with the seconds left")
	var firing := StatusMarks.mark_tip({"kind": StatusMarks.ENGAGED, "own": true, "target": "Rifle squad"})
	assert_eq(firing["text"], Glossary.activity_text(BattleActivity.Squad.ENGAGED, "Rifle squad"))
	var unknown := StatusMarks.mark_tip({"kind": StatusMarks.ENGAGED, "own": false})
	assert_true(String(unknown["text"]).contains("the enemy"), "no target name: generic")
	var moving := StatusMarks.mark_tip({"kind": StatusMarks.MOVING, "own": false})
	assert_eq(moving["text"], Glossary.activity_text(BattleActivity.Squad.MOVING))


func test_an_enemy_tooltip_never_names_a_hold_reason() -> void:
	# Fog: an enemy's reloading is named, but never with an own unit's reason.
	var enemy := StatusMarks.mark_tip({"kind": StatusMarks.RELOADING, "own": false,
		"hold": BattleActivity.Hold.OUT_OF_RANGE, "seconds": 0.2})
	assert_ne(enemy["text"], Glossary.hold_text(BattleActivity.Hold.OUT_OF_RANGE, 0))
	assert_ne(enemy["text"], Glossary.hold_text(BattleActivity.Hold.RELOADING, 0.2))
	assert_true(StatusMarks.mark_tip({"kind": StatusMarks.HOLDING, "own": false, "hold": -1})["text"] == "",
		"no hold reason to name")


func test_health_tooltip_shows_the_share_left() -> void:
	var tip := StatusMarks.mark_tip({"kind": StatusMarks.HEALTH, "own": false, "value": 0.62})
	assert_eq(tip["value"], "62% HP")


func test_playback_crosshair_is_the_volley_at_the_shown_frame() -> void:
	var v := ContextView.new()
	add_child_autofree(v)
	var frame := {5: {"player": 1, "facing": 0, "ids": [7, 8], "units": [Vector2(10, 10), Vector2(12, 10)],
		"tmpls": ["", ""], "hp": [1.0, 1.0], "acts": [2, 2], "activity": 3, "holds": [0, 4],
		"reload": [0, 0], "cooldown": [2, 0], "ammo": [1, 1]}}
	v._obs = {"width": 40, "height": 40, "squads": [], "units": []}
	v._play = {"frames": [frame, frame], "volleys": [[1, 7, 99, true]]}
	v._play_t = 0.0
	v._play_frame = 0
	var squads: Array = v._battle_squads()
	assert_eq(squads.size(), 1)
	assert_eq(Array(squads[0]["fired"]), [false, false], "no volley at frame 0: unit 7 is cooling, not firing")
	v._play_frame = 1
	squads = v._battle_squads()
	assert_eq(Array(squads[0]["fired"]), [true, false], "the volley lands at frame 1: unit 7 fired then")


func test_the_battle_view_marks_only_the_unit_that_fired() -> void:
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
	var marks := v.status_marks()
	var engaged := 0
	var cooling: Dictionary = {}
	for m: Dictionary in marks:
		if m["kind"] == StatusMarks.ENGAGED:
			engaged += 1
		if m["kind"] == StatusMarks.COOLDOWN:
			cooling = m
	assert_eq(engaged, 1, "one crosshair: the unit that fired")
	assert_false(cooling.is_empty(), "the cooling unit has its own mark")
	# The lookup finds it from a point on the mark, and the tooltip names it.
	var found := StatusMarks.mark_at(marks, (cooling["rect"] as Rect2).get_center())
	assert_eq(found.get("kind", ""), StatusMarks.COOLDOWN)
	assert_eq(StatusMarks.mark_tip(found)["text"], Glossary.hold_text(BattleActivity.Hold.COOLDOWN, float(found["seconds"])))
	v._show_mark_tip(found)
	assert_true(v._mark_tip != null and v._mark_tip.visible, "a hover shows the glossary tooltip")
	v._show_mark_tip({})
	assert_false(v._mark_tip.visible, "and leaving hides it")
