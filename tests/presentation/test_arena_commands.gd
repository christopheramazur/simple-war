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
	return a.battle._view.to_view(a.arena.pos(key))


func _foe(a: CreatureArena) -> String:
	for c: Dictionary in a.arena.lineup(ArenaMatch.AI):
		if c["on_field"]:
			return String(c["key"])
	return ""


func _item(a: CreatureArena, text: String) -> int:
	for i in a.battle._radial.items.size():
		if String(a.battle._radial.items[i]["text"]).begins_with(text):
			return i
	return -1


## A point on the screen over wedge `i` of the open radial.
func _wedge(a: CreatureArena, i: int) -> Vector2:
	return a.battle._radial.centre - a.battle._radial.offset + a.battle._radial.direction(i) * ((ReactionRadial.INNER + ReactionRadial.OUTER) * 0.5)


func _mouse(button: int, pressed: bool, at: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	e.position = at
	return e


func test_a_left_click_selects_a_creature_and_opens_its_radial() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	assert_gt(a.battle._view.size.x, 0.0, "the view is laid out")
	a.battle.left_click(_screen(a, "p1_0"))
	assert_eq(a.battle.picked, "p1_0")
	assert_true(a.battle._radial.is_open())
	assert_eq(a.battle._radial.mode, "click")
	for t in ["Fight freely", "Advance", "Fall back", "Hold", "Thunderhead", "Storm Sentinel"]:
		assert_gt(_item(a, t), -1, "its own menu offers " + t)
	assert_eq(_item(a, "Guard…"), -1, "no ally on the field to guard")
	# Fixed compass slots (sw-l1su.102): the same command, the same direction.
	assert_eq(a.battle._radial.items.size(), ArenaPlan.SLOTS)
	assert_eq(_item(a, "Fight freely"), ArenaPlan.SLOT_MAIN)
	assert_eq(_item(a, "Hold"), ArenaPlan.SLOT_SOUTH)
	assert_eq(_item(a, "Fall back"), ArenaPlan.SLOT_BACK)
	assert_eq(_item(a, "Advance"), ArenaPlan.SLOT_ADVANCE)
	assert_string_contains(String(a.battle._radial.items[ArenaPlan.SLOT_SOUTH]["text"]), "[H]", "the key is in the label")
	assert_false(a.battle._layer.command.is_empty(), "the selection ring is drawn")
	# A click on a wedge picks it.
	a.battle.left_click(_wedge(a, _item(a, "Hold")))
	assert_false(a.battle._radial.is_open())
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.HOLD)


func test_a_quick_right_click_orders_the_selected_creature() -> void:
	var a := await _battle("format_2v2", ["coilback", "tidewisp"])
	var foe := _foe(a)
	a.battle.right_click(_screen(a, "p1_0"))
	assert_eq(a.battle.picked, "p1_0", "with nothing selected, a right click on an own creature selects it")
	a.battle.right_click(_screen(a, foe))
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.ATTACK)
	assert_eq(String(a.battle.plan["p1_0"]["target"]), foe)
	# A right click on an own creature never orders (sw-l1su.97): another
	# one is selected, the selected one opens its ring.
	a.battle.right_click(_screen(a, "p1_1"))
	assert_eq(a.battle.picked, "p1_1", "another own creature is selected")
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.ATTACK, "and nobody's order changed")
	assert_false(a.battle.plan.has("p1_1"))
	a.battle.right_click(_screen(a, "p1_1"))
	assert_true(a.battle._radial.is_open(), "the selected one's ring opens")
	assert_false(a.battle.plan.has("p1_1"), "no silent hold")
	a.battle.cancel_command()
	a.battle.right_click(_screen(a, "p1_0"))
	var ground := a.battle._view.to_view(a.arena.pos("p1_0") + Vector2(0, 12))
	a.battle.right_click(ground)
	var o: Dictionary = a.battle.plan["p1_0"]
	assert_eq(String(o["type"]), ArenaMatch.MOVE, "the ground is walked to")
	var at := a.battle._view.to_battle(ground)
	assert_almost_eq(float(o["x"]), at.x, 1.0)
	assert_almost_eq(float(o["y"]), at.y, 1.0)
	var pick := a.find_child("Order_p1_0", true, false) as OptionButton
	assert_string_contains(pick.get_item_text(pick.selected), "move to", "the side panel shows the order given on the field")


func test_holding_the_right_button_opens_the_radial_and_the_release_picks() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var foe := _foe(a)
	a.battle.pick("p1_0")
	var at := _screen(a, foe)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, at))
	assert_false(a.battle._radial.is_open(), "a press alone opens nothing")
	a.battle._on_hold()
	assert_true(a.battle._radial.is_open())
	assert_eq(a.battle._radial.mode, "hold")
	assert_gt(_item(a, "Attack"), -1)
	assert_gt(_item(a, "Everyone: focus"), -1)
	var bolt := _item(a, "Thunderhead")
	assert_gt(bolt, -1, "a foe-aimed ability on the foe under the press")
	assert_eq(bolt, ArenaPlan.SLOT_ABILITY[0], "the first ability's slot")
	# Whether it reaches is the API's call (sw-l1su.100), and the wedge says so.
	var chk := a.arena.moves().use_check("p1_0", {"id": "thunderhead", "target": foe})
	assert_eq(bool(a.battle._radial.items[bolt]["enabled"]), bool(chk["ok"]))
	assert_string_contains(String(a.battle._radial.items[bolt]["text"]), String(chk["text"]))
	var motion := InputEventMouseMotion.new()
	motion.position = _wedge(a, bolt)
	a.battle._on_view_input(motion)
	assert_eq(a.battle._radial.hot, bolt, "the wedge under the pointer lights")
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, _wedge(a, bolt)))
	assert_false(a.battle._radial.is_open())
	if not chk["ok"]:
		assert_false(a.battle.plan.has("p1_0"), "an aim it cannot reach is not given")
		return
	var use: Dictionary = a.battle.plan["p1_0"]["ability"]
	assert_eq(String(use["id"]), "thunderhead")
	assert_eq(String(use["target"]), foe)


func test_a_release_in_the_middle_cancels() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	a.battle.pick("p1_0")
	var at := _screen(a, _foe(a))
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, at))
	a.battle._on_hold()
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, a.battle._radial.centre - a.battle._radial.offset))
	assert_false(a.battle._radial.is_open())
	assert_false(a.battle.plan.has("p1_0"), "nothing was ordered")


func test_an_order_from_its_own_radial_waits_for_its_target() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var foe := _foe(a)
	a.battle.pick("p1_0")
	a.battle.hover = null
	a.battle.port().orders.key_pressed.emit(&"attack", 0)
	assert_eq(String(a.battle.aiming.get("kind", "")), "attack", "the key arms the next click")
	assert_eq((a.battle._layer.command["targets"] as Array).size(), 1, "the foe is ringed as a target")
	a.battle.left_click(a.battle._view.to_view(a.arena.pos("p1_0") + Vector2(0, 15)))
	assert_false(a.battle.aiming.is_empty(), "the ground is no target for an attack: it still waits")
	a.battle.left_click(_screen(a, foe))
	assert_true(a.battle.aiming.is_empty())
	assert_eq(String(a.battle.plan["p1_0"]["target"]), foe)
	# Esc (cancel_command) clears an aim, then the selection.
	a.battle.command("p1_0", {"aim": {"kind": "move"}})
	assert_true(a.battle.cancel_command())
	assert_true(a.battle.aiming.is_empty())
	assert_true(a.battle.cancel_command())
	assert_eq(a.battle.picked, "")


func test_a_point_ability_can_be_aimed_at_the_ground() -> void:
	var a := await _battle("format_1v1", ["hoarmite"])
	var spot := a.arena.pos("p1_0") + Vector2(8, 0)
	var list := a.battle.radial_options("p1_0", "", spot)
	var names := []
	for it: Dictionary in list:
		names.append(it["text"])
	assert_true(String(names[0]).begins_with("Move here"))
	var frost := -1
	for i in list.size():
		if String(list[i]["text"]).begins_with("Frost Field here"):
			frost = i
	assert_gt(frost, -1, "Frost Field can be placed on the ground: %s" % [names])
	a.battle.command("p1_0", list[frost]["act"])
	var use: Dictionary = a.battle.plan["p1_0"]["ability"]
	assert_eq(String(use["id"]), "frost_field")
	assert_eq(int(use["x"]), roundi(spot.x))


func test_fields_and_runtime_terrain_are_recorded_and_laid_out() -> void:
	var a := await _battle("format_1v1", ["hoarmite"])
	var spot := a.arena.pos("p1_0") + Vector2(8, 0)
	a.battle.plan["p1_0"] = {"type": ArenaMatch.HOLD, "ability": {"id": "frost_field", "x": roundi(spot.x), "y": roundi(spot.y)}}
	assert_true(a.battle.fight_turn())
	assert_false((a.battle._rec.get("ongoing", []) as Array).is_empty(), "the playback records what lasts per frame")
	assert_eq((a.battle._rec["ongoing"] as Array).size(), (a.battle._rec["frames"] as Array).size())
	a.battle.finish_playback()
	var v := a.battle.ongoing_view()
	var rime := {}
	for g: Dictionary in v["ground"]:
		if g["feature"] == "rime":
			rime = g
	assert_false(rime.is_empty(), "the rime it laid is drawn: %s" % [v["ground"]])
	assert_gt(float(rime["left_s"]), 0.0, "with the time it has left")
	assert_gt((rime["rects"] as Array).size(), 0)
	assert_false((a.battle._view.ongoing_items()["ground"] as Array).is_empty(), "the battle view draws it")


func test_a_field_shows_its_reach_and_a_buff_its_time() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	a.battle.plan["p1_0"] = {"type": ArenaMatch.HOLD, "ability": {"id": "storm_sentinel", "target": ""}}
	assert_true(a.battle.fight_turn())
	a.battle.finish_playback()
	var field := {}
	for e: Dictionary in a.battle.ongoing_view()["effects"]:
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
	for f in (a.battle._rec["frames"] as Array).size():
		for e: Dictionary in a.battle.ongoing_view(f)["effects"]:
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


# --- controls research (docs/design/arena/12, sw-l1su.97 to .102) -------------

func test_a_right_drag_from_a_creature_orders_it_in_one_stroke() -> void:
	var a := await _battle("format_2v2", ["coilback", "tidewisp"])
	var foe := _foe(a)
	assert_eq(a.battle.picked, "", "nothing selected first")
	var motion := InputEventMouseMotion.new()
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, _screen(a, "p1_1")))
	motion.position = _screen(a, foe)
	a.battle._on_view_input(motion)
	assert_false(a.battle._radial.is_open(), "dragging opens nothing")
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, _screen(a, foe)))
	assert_eq(String(a.battle.plan["p1_1"]["type"]), ArenaMatch.ATTACK, "released on a foe: attack it")
	assert_eq(String(a.battle.plan["p1_1"]["target"]), foe)
	assert_eq(a.battle.picked, "p1_1", "and it is selected")
	# Onto the ground: move there; onto an ally: guard it.
	var ground := a.battle._view.to_view(a.arena.pos("p1_0") + Vector2(0, 14))
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, _screen(a, "p1_0")))
	motion.position = ground
	a.battle._on_view_input(motion)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, ground))
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.MOVE)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, _screen(a, "p1_0")))
	motion.position = _screen(a, "p1_1")
	a.battle._on_view_input(motion)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, _screen(a, "p1_1")))
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.GUARD)


func test_a_pause_on_the_drag_target_opens_its_ring_for_the_dragged_creature() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var foe := _foe(a)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, true, _screen(a, "p1_0")))
	var motion := InputEventMouseMotion.new()
	motion.position = _screen(a, foe)
	a.battle._on_view_input(motion)
	a.battle._on_hold()
	assert_true(a.battle._radial.is_open())
	assert_eq(a.battle._radial.mode, "hold")
	assert_eq(String(a.battle._radial_for["key"]), "p1_0")
	var hit := _item(a, "Attack")
	assert_eq(hit, ArenaPlan.SLOT_MAIN)
	a.battle._on_view_input(_mouse(MOUSE_BUTTON_RIGHT, false, _wedge(a, hit)))
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.ATTACK)


func test_keys_command_the_selected_creature() -> void:
	var a := await _battle("format_2v2", ["coilback", "tidewisp"])
	var c: ArenaBattle = a.battle
	var keys: ArenaPlan = a.battle.port().orders
	c.hover = null
	keys.key_pressed.emit(&"hold", 0)
	assert_eq(a.battle.picked, "p1_0", "with none selected, the first on the field")
	assert_eq(String(a.battle.plan["p1_0"]["type"]), ArenaMatch.HOLD)
	keys.key_pressed.emit(&"select", 1)
	assert_eq(a.battle.picked, "p1_1")
	keys.key_pressed.emit(&"next", 0)
	assert_eq(a.battle.picked, "p1_0", "Tab wraps round")
	keys.key_pressed.emit(&"previous", 0)
	assert_eq(a.battle.picked, "p1_1")
	# Quick cast: the foe under the pointer is attacked at once.
	var foe := _foe(a)
	c.hover = _screen(a, foe)
	keys.key_pressed.emit(&"attack", 0)
	assert_eq(String(a.battle.plan["p1_1"]["type"]), ArenaMatch.ATTACK)
	assert_eq(String(a.battle.plan["p1_1"]["target"]), foe)
	# The maneuver: a dodge or brace goes on at once, a dash or charge aims.
	var man := a.arena.moves().maneuver("p1_1")
	c.hover = null
	keys.key_pressed.emit(&"maneuver", 0)
	if man.is_empty():
		pass
	elif man["moves"]:
		assert_eq(String(a.battle.aiming.get("kind", "")), "maneuver")
		a.battle.aim_at("", a.arena.pos("p1_1") + Vector2(0, 10))
		assert_eq(String(a.battle.plan["p1_1"]["type"]), ArenaMatch.MOVE)
		assert_true(a.battle.plan["p1_1"]["maneuver"])
	else:
		assert_true(a.battle.plan["p1_1"]["maneuver"], "ordered now")
	# Ability 1 with the pointer on a foe: used, approached, or refused, as
	# the API judges it.
	a.battle.cancel_command()
	keys.key_pressed.emit(&"select", 0)
	c.hover = _screen(a, foe)
	var chk := a.arena.moves().use_check("p1_0", {"id": "thunderhead", "target": foe, "approach": true})
	keys.key_pressed.emit(&"ability", 0)
	var o: Dictionary = a.battle.plan["p1_0"]
	if not chk["ok"]:
		assert_false(o.has("ability"), "an aim it cannot reach is refused")
		assert_string_contains(a.battle._notes.text, "out of reach")
	elif chk["status"] == OrderReach.APPROACH:
		assert_eq(String(o["type"]), ArenaMatch.USE, "closes in first")
	else:
		assert_eq(String(o["ability"]["id"]), "thunderhead")


func test_the_arena_keys_are_remappable_and_in_the_controls_help() -> void:
	var g := DefaultKeys.arena_commands()
	var want := {&"arena_ability_1": KEY_Q, &"arena_ability_2": KEY_W, &"arena_ability_3": KEY_E, &"arena_maneuver": KEY_D,
		&"arena_attack": KEY_A, &"arena_hold": KEY_H, &"arena_next": KEY_TAB}
	for name: StringName in want:
		assert_eq(((g.keys[name] as Array)[0] as GUIDEInputKey).key, want[name], String(name))
		assert_true((g.actions[name] as GUIDEAction).is_remappable)
	var text := ""
	for part: Array in ControlsHelp.help():
		text += part[1]
	assert_string_contains(text, "Q W E abilities")
	assert_string_contains(text, "D maneuver")
	assert_string_contains(text, "Right-drag")


func test_the_intent_line_says_whether_the_ability_reaches() -> void:
	var a := await _battle("format_1v1", ["cindermole"])
	var foe := _foe(a)
	a.battle.plan["p1_0"] = {"type": ArenaMatch.USE, "ability": {"id": "flare_burst", "target": foe, "approach": true}}
	a.battle.refresh_intents()
	var chk := a.arena.moves().use_check("p1_0", a.battle.plan["p1_0"]["ability"])
	assert_string_contains(a.battle.intent_line(a.battle.intents["p1_0"]), "Flare Burst: " + String(chk["text"]))


## Targeting indicators (sw-l1su.37): an ability being aimed shows its reach,
## its area at the pointer and who the area would catch, before it is committed.
func test_an_aimed_ability_shows_its_reach_area_and_who_it_catches() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	a.battle.pick("p1_0")
	var info := {}
	for ab: Dictionary in a.arena.moves().abilities("p1_0"):
		if float(ab["range"]) > 0.0:
			info = ab
	assert_false(info.is_empty(), "coilback has a ranged ability")
	a.battle.aiming = {"kind": "ability", "id": info["id"], "aim": info["aim"], "key": "p1_0"}
	a.battle._show_command()
	assert_almost_eq(float(a.battle._layer.command["range"]), float(info["range"]), 0.01, "its reach")
	assert_true(a.battle._layer.command.has("radius"))
	assert_false((a.battle._layer.command["units"] as Array).is_empty(), "the creatures it could catch")
	assert_true(a.battle._layer.aim_point().distance_to(a.arena.pos("p1_0")) <= float(info["range"]) + 0.01, "the aim stays in its reach")
	a.battle._layer.command = {"picked": Vector2.ZERO, "range": 20.0, "radius": 5.0, "affects": "foes", "units": [
		{"at": Vector2(0, 0), "mine": false}, {"at": Vector2(1, 0), "mine": true}, {"at": Vector2(9, 0), "mine": false}]}
	assert_eq(a.battle._layer.caught_at(Vector2.ZERO).size(), 1, "only the foe inside the area")


## Conditional orders in the plan picker (sw-l1su.116): a "when" and a "then"
## picker per trigger slot; a choice writes the plan's when list and the turn
## plays with it; "no reaction" leaves an empty slot the judgement drops.
func test_when_rows_write_conditional_orders() -> void:
	var a := await _battle("format_1v1", ["coilback"])
	var slots := a.arena.trigger_slots("p1_0")
	if slots <= 0:
		pass_test("no trigger slots in this format")
		return
	var picks := a.battle.when_picks(a.arena.creature("p1_0"))
	assert_eq(picks.size(), 2 * slots, "a when and a then picker per slot")
	for p: Control in picks:
		p.free()
	a.battle.set_when("p1_0", 0, {"if": "foe_winds_up", "then": "dodge", "n": 15})
	assert_eq(String(a.battle.when_of("p1_0", 0)["then"]), "dodge")
	assert_false(a.battle.forecast_marks.is_empty(), "the forecast still runs with a trigger")
	a.battle.set_when("p1_0", 0, {})
	assert_true(a.battle.when_of("p1_0", 0).is_empty(), "no reaction clears the slot")
	a.battle.set_when("p1_0", 0, {"if": "foe_in_reach", "then": "hold", "n": 0})
	assert_true(a.battle.fight_turn(), "the turn plays with the trigger")
	assert_eq(ArenaBattle.trigger_words("ally_below_pct", 50), "an ally drops below 50% HP")
