extends GutTest
## Creature Arena battlefield commands (sw-l1su.87): a left click selects an
## own creature and opens its radial; a quick right click orders the
## selected creature at what is under it; a held right press opens the
## radial there and the release picks. And what lasts (sw-l1su.88): fields,
## buffs, debuffs and runtime terrain are recorded per playback frame and
## laid out for the battlefield layer.

const SCENE := "res://src/presentation/arena/creature_arena.tscn"


func _battle(format: String, ids: Array) -> CreatureArena:
	var a: CreatureArena = load(SCENE).instantiate()
	add_child_autofree(a)
	a.seed_value = 11
	a.set_format(format)
	for id: String in ids:
		a.recruit(id)
	assert_true(a.start_battle(), "the battle starts")
	await wait_process_frames(2)
	return a


func _screen(a: CreatureArena, key: String) -> Vector2:
	return a._view.to_view(a.arena._pos(key))


func _foe(a: CreatureArena) -> String:
	for c: Dictionary in a.arena.lineup(ArenaMatch.AI):
		if c["on_field"]:
			return String(c["key"])
	return ""


func _item(a: CreatureArena, text: String) -> int:
	for i in a._radial.items.size():
		if String(a._radial.items[i]["text"]).begins_with(text):
			return i
	return -1


## A point on the screen over wedge `i` of the open radial.
func _wedge(a: CreatureArena, i: int) -> Vector2:
	return a._radial.centre - a._radial.offset + a._radial.direction(i) * ((ArenaRadial.INNER + ArenaRadial.OUTER) * 0.5)


func _mouse(button: int, pressed: bool, at: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = at
	return e


func test_a_left_click_selects_a_creature_and_opens_its_radial() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	assert_gt(a._view.size.x, 0.0, "the view is laid out")
	a.left_click(_screen(a, "p1_0"))
	assert_eq(a.picked, "p1_0")
	assert_true(a._radial.is_open())
	assert_eq(a._radial.mode, "click")
	for t in ["Fight freely", "Attack…", "Move…", "Advance", "Fall back", "Hold", "Thunderhead", "Storm Sentinel"]:
		assert_gt(_item(a, t), -1, "its own menu offers " + t)
	assert_eq(_item(a, "Guard…"), -1, "no ally on the field to guard")
	assert_false(a._layer.command.is_empty(), "the selection ring is drawn")
	# A click on a wedge picks it.
	a.left_click(_wedge(a, _item(a, "Hold")))
	assert_false(a._radial.is_open())
	assert_eq(String(a.plan["p1_0"]["type"]), ArenaMatch.HOLD)


func test_a_quick_right_click_orders_the_selected_creature() -> void:
	var a := await _battle("format_2v2", ["coilback", "tidewisp"])
	var foe := _foe(a)
	a.right_click(_screen(a, "p1_0"))
	assert_eq(a.picked, "p1_0", "with nothing selected, a right click on an own creature selects it")
	a.right_click(_screen(a, foe))
	assert_eq(String(a.plan["p1_0"]["type"]), ArenaMatch.ATTACK)
	assert_eq(String(a.plan["p1_0"]["target"]), foe)
	a.right_click(_screen(a, "p1_1"))
	assert_eq(String(a.plan["p1_0"]["type"]), ArenaMatch.GUARD, "an ally is guarded")
	var ground := a._view.to_view(a.arena._pos("p1_0") + Vector2(0, 12))
	a.right_click(ground)
	var o: Dictionary = a.plan["p1_0"]
	assert_eq(String(o["type"]), ArenaMatch.MOVE, "the ground is walked to")
	var at := a._view.to_battle(ground)
	assert_almost_eq(float(o["x"]), at.x, 1.0)
	assert_almost_eq(float(o["y"]), at.y, 1.0)
	var pick := a.find_child("Order_p1_0", true, false) as OptionButton
	assert_string_contains(pick.get_item_text(pick.selected), "move to", "the side panel shows the order given on the field")


func test_holding_the_right_button_opens_the_radial_and_the_release_picks() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var foe := _foe(a)
	a.pick("p1_0")
	var at := _screen(a, foe)
	a._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, at))
	assert_false(a._radial.is_open(), "a press alone opens nothing")
	a._on_hold()
	assert_true(a._radial.is_open())
	assert_eq(a._radial.mode, "hold")
	assert_gt(_item(a, "Attack"), -1)
	assert_gt(_item(a, "Everyone: focus"), -1)
	var bolt := _item(a, "Thunderhead")
	assert_gt(bolt, -1, "a foe-aimed ability on the foe under the press")
	var motion := InputEventMouseMotion.new()
	motion.position = _wedge(a, bolt)
	a._on_view_input(motion)
	assert_eq(a._radial.hot, bolt, "the wedge under the pointer lights")
	a._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, _wedge(a, bolt)))
	assert_false(a._radial.is_open())
	var use: Dictionary = a.plan["p1_0"]["ability"]
	assert_eq(String(use["id"]), "thunderhead")
	assert_eq(String(use["target"]), foe)


func test_a_release_in_the_middle_cancels() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	a.pick("p1_0")
	var at := _screen(a, _foe(a))
	a._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, at))
	a._on_hold()
	a._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, a._radial.centre - a._radial.offset))
	assert_false(a._radial.is_open())
	assert_false(a.plan.has("p1_0"), "nothing was ordered")


func test_an_order_from_its_own_radial_waits_for_its_target() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var foe := _foe(a)
	a.left_click(_screen(a, "p1_0"))
	a.left_click(_wedge(a, _item(a, "Attack…")))
	assert_eq(String(a.aiming.get("kind", "")), "attack")
	assert_eq((a._layer.command["targets"] as Array).size(), 1, "the foe is ringed as a target")
	a.left_click(a._view.to_view(a.arena._pos("p1_0") + Vector2(0, 15)))
	assert_false(a.aiming.is_empty(), "the ground is no target for an attack: it still waits")
	a.left_click(_screen(a, foe))
	assert_true(a.aiming.is_empty())
	assert_eq(String(a.plan["p1_0"]["target"]), foe)
	# Esc (cancel_command) clears an aim, then the selection.
	a.command("p1_0", {"aim": {"kind": "move"}})
	assert_true(a.cancel_command())
	assert_true(a.aiming.is_empty())
	assert_true(a.cancel_command())
	assert_eq(a.picked, "")


func test_a_point_ability_can_be_aimed_at_the_ground() -> void:
	var a := await _battle("format_1v1", ["hoarmite"])
	var spot := a.arena._pos("p1_0") + Vector2(8, 0)
	var list := a.radial_options("p1_0", "", spot)
	var names := []
	for it: Dictionary in list:
		names.append(it["text"])
	assert_eq(String(names[0]), "Move here")
	var frost := -1
	for i in list.size():
		if String(list[i]["text"]).begins_with("Frost Field here"):
			frost = i
	assert_gt(frost, -1, "Frost Field can be placed on the ground: %s" % [names])
	a.command("p1_0", list[frost]["act"])
	var use: Dictionary = a.plan["p1_0"]["ability"]
	assert_eq(String(use["id"]), "frost_field")
	assert_eq(int(use["x"]), roundi(spot.x))


func test_fields_and_runtime_terrain_are_recorded_and_laid_out() -> void:
	var a := await _battle("format_1v1", ["hoarmite"])
	var spot := a.arena._pos("p1_0") + Vector2(8, 0)
	a.plan["p1_0"] = {"type": ArenaMatch.HOLD, "ability": {"id": "frost_field", "x": roundi(spot.x), "y": roundi(spot.y)}}
	assert_true(a.fight_turn())
	assert_false((a._rec.get("ongoing", []) as Array).is_empty(), "the playback records what lasts per frame")
	assert_eq((a._rec["ongoing"] as Array).size(), (a._rec["frames"] as Array).size())
	a.finish_playback()
	var v := a.ongoing_view()
	var rime := {}
	for g: Dictionary in v["ground"]:
		if g["feature"] == "rime":
			rime = g
	assert_false(rime.is_empty(), "the rime it laid is drawn: %s" % [v["ground"]])
	assert_gt(float(rime["left_s"]), 0.0, "with the time it has left")
	assert_gt((rime["rects"] as Array).size(), 0)
	assert_false(a._layer.ground.is_empty(), "the layer has it")


func test_a_field_shows_its_reach_and_a_buff_its_time() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	a.plan["p1_0"] = {"type": ArenaMatch.HOLD, "ability": {"id": "storm_sentinel", "target": ""}}
	assert_true(a.fight_turn())
	a.finish_playback()
	var field := {}
	for e: Dictionary in a.ongoing_view()["effects"]:
		if e["name"] == "Storm Sentinel":
			field = e
	assert_false(field.is_empty(), "the storm field is shown")
	assert_eq(String(field["kind"]), "field")
	assert_almost_eq(float(field["radius"]), 22.0, 0.01, "at its reach")
	assert_eq(String(field["affects"]), "enemies")
	assert_gt(float(field["left_s"]), 0.0)
	assert_true(float(field["share"]) > 0.0 and float(field["share"]) < 1.0, "part of its time is spent")
	# A frame in the middle of the turn has it too, once it was raised.
	var seen := false
	for f in (a._rec["frames"] as Array).size():
		for e: Dictionary in a.ongoing_view(f)["effects"]:
			seen = seen or e["name"] == "Storm Sentinel"
	assert_true(seen, "it shows in the frames after it was raised")


func test_bundles_are_described_by_what_they_do() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var r := a.arena.state().rules
	var kinds := {}
	for id: String in ["downpour_fx", "tailwind_fx", "storm_sentinel_fx", "frostbite_fx"]:
		var b := r.fx.index_of(id)
		if b >= 0:
			kinds[id] = BattleOngoing.describe(r, b)
	assert_eq(String(kinds["downpour_fx"]["kind"]), "field")
	assert_almost_eq(float(kinds["downpour_fx"]["radius"]), 30.0, 0.01)
	assert_eq(String(kinds["downpour_fx"]["affects"]), "all")
	assert_eq(String(kinds["tailwind_fx"]["kind"]), "buff")
	if kinds.has("frostbite_fx"):
		assert_eq(String(kinds["frostbite_fx"]["kind"]), "debuff")
