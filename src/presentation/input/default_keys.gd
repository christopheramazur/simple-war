class_name DefaultKeys
extends RefCounted
## Default key sets of the war room, the replay viewer and the behaviour
## workshop, as GUIDE
## contexts (sw-ll4.9.2), with default gamepad mappings (sw-dqq). Planning keys live in PlanningInput. Each caller
## builds its own instance and enables it while its scene is in the tree;
## ControlsHelp reads the same builders for display text.


static func war_room() -> GuideKeys:
	var g := GuideKeys.new("War room")
	g.bind(&"end_turn", "End turn / skip playback", [GuideKeys.key(KEY_SPACE, false, false, true), GuideKeys.pad(JOY_BUTTON_START)])
	g.bind(&"next_battle", "Next battle", [GuideKeys.key(KEY_TAB), GuideKeys.pad(JOY_BUTTON_RIGHT_SHOULDER)])
	g.bind(&"previous_battle", "Previous battle", [GuideKeys.key(KEY_TAB, false, true), GuideKeys.pad(JOY_BUTTON_LEFT_SHOULDER)])
	g.bind(&"focus_controls", "Focus the buttons (then Tab walks them)", [GuideKeys.key(KEY_F6, false, false, true), GuideKeys.pad(JOY_BUTTON_BACK)])
	g.bind(&"cancel", "Cancel / skip playback / leave battle", [GuideKeys.key(KEY_ESCAPE, false, false, true), GuideKeys.pad(JOY_BUTTON_B)])
	g.bind(&"follow", "Follow commander", [GuideKeys.key(KEY_F, false, false, true), GuideKeys.pad(JOY_BUTTON_Y)])
	g.bind(&"next_idle", "Next commander without orders", [GuideKeys.key(KEY_N, false, false, true), GuideKeys.pad(JOY_BUTTON_PADDLE4)])
	g.bind(&"deselect_all", "Deselect everything", [GuideKeys.key(KEY_BACKSPACE, false, false, true), GuideKeys.pad(JOY_BUTTON_MISC1)])
	g.bind(&"pan_left", "Pan left", [GuideKeys.key(KEY_LEFT, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_X, false)], GuideKeys.PULSE)
	g.bind(&"pan_right", "Pan right", [GuideKeys.key(KEY_RIGHT, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_X, true)], GuideKeys.PULSE)
	g.bind(&"pan_up", "Pan up", [GuideKeys.key(KEY_UP, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_Y, false)], GuideKeys.PULSE)
	g.bind(&"pan_down", "Pan down", [GuideKeys.key(KEY_DOWN, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_Y, true)], GuideKeys.PULSE)
	g.bind(&"route_via", "Route via the planned route (hold)", [GuideKeys.key(KEY_SHIFT, false, false, true), GuideKeys.stick(JOY_AXIS_TRIGGER_LEFT, true)], GuideKeys.DOWN)
	g.bind(&"zoom_in", "Zoom in", [GuideKeys.key(KEY_PAGEUP, false, false, true), GuideKeys.stick(JOY_AXIS_RIGHT_Y, false)], GuideKeys.PULSE)
	g.bind(&"zoom_out", "Zoom out", [GuideKeys.key(KEY_PAGEDOWN, false, false, true), GuideKeys.stick(JOY_AXIS_RIGHT_Y, true)], GuideKeys.PULSE)
	g.bind(&"next_squad", "Select next own squad (battle)", [GuideKeys.key(KEY_BRACKETRIGHT, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_RIGHT)])
	g.bind(&"previous_squad", "Select previous own squad (battle)", [GuideKeys.key(KEY_BRACKETLEFT, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_LEFT)])
	g.bind(&"inspect_squad", "Show / hide the selected squad's card", [GuideKeys.key(KEY_I, false, false, true), GuideKeys.pad(JOY_BUTTON_A)])
	g.bind(&"next_player", "Next view (replay)", [GuideKeys.key(KEY_V, false, false, true), GuideKeys.pad(JOY_BUTTON_PADDLE1)])
	# The comparison menu (sw-bafi.8): the selected (or inspected) squad against
	# the one under the cursor, else the nearest squad of the other side.
	g.bind(&"compare_squads", "Compare squads (relation menu)", [GuideKeys.key(KEY_C, false, false, true), GuideKeys.pad(JOY_BUTTON_PADDLE2)])
	# The army window (sw-iqz6.2, GDD 08 §8.3a) of the selected commander or
	# band; on a focused squad chip, that squad's window.
	g.bind(&"army_window", "Army window (or the focused squad's details)", [GuideKeys.key(KEY_O, false, false, true)])
	# Floating panels (GDD 08 §8.3a): tap to arrange, tap again to finish, or
	# hold to arrange until let go.
	g.bind(&"arrange_panels", "Arrange the panels (tap, or hold)", [GuideKeys.key(KEY_F10, false, false, true)], GuideKeys.DOWN)
	return card_keys(g)


## The Creature Arena's battle screen (sw-l1su.91): the war room's keys for
## the same jobs (Space ends the turn, Backspace deselects, brackets walk the
## own creatures, PageUp/PageDown zoom, arrows pan, F10 arranges the
## panels), plus Ctrl+A to select every own creature on the field.
static func arena() -> GuideKeys:
	var g := GuideKeys.new("Creature Arena")
	g.bind(&"end_turn", "Fight the turn / skip playback", [GuideKeys.key(KEY_SPACE, false, false, true), GuideKeys.pad(JOY_BUTTON_START)])
	g.bind(&"deselect_all", "Deselect everything", [GuideKeys.key(KEY_BACKSPACE, false, false, true), GuideKeys.pad(JOY_BUTTON_MISC1)])
	g.bind(&"select_all", "Select every own creature on the field", [GuideKeys.key(KEY_A, true)])
	g.bind(&"next_squad", "Select the next own creature", [GuideKeys.key(KEY_BRACKETRIGHT, false, false, true)])
	g.bind(&"previous_squad", "Select the previous own creature", [GuideKeys.key(KEY_BRACKETLEFT, false, false, true)])
	g.bind(&"pan_left", "Pan left", [GuideKeys.key(KEY_LEFT, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_X, false)], GuideKeys.PULSE)
	g.bind(&"pan_right", "Pan right", [GuideKeys.key(KEY_RIGHT, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_X, true)], GuideKeys.PULSE)
	g.bind(&"pan_up", "Pan up", [GuideKeys.key(KEY_UP, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_Y, false)], GuideKeys.PULSE)
	g.bind(&"pan_down", "Pan down", [GuideKeys.key(KEY_DOWN, false, false, true), GuideKeys.stick(JOY_AXIS_LEFT_Y, true)], GuideKeys.PULSE)
	g.bind(&"zoom_in", "Zoom in", [GuideKeys.key(KEY_PAGEUP, false, false, true), GuideKeys.stick(JOY_AXIS_RIGHT_Y, false)], GuideKeys.PULSE)
	g.bind(&"zoom_out", "Zoom out", [GuideKeys.key(KEY_PAGEDOWN, false, false, true), GuideKeys.stick(JOY_AXIS_RIGHT_Y, true)], GuideKeys.PULSE)
	g.bind(&"arrange_panels", "Arrange the panels", [GuideKeys.key(KEY_F10, false, false, true)])
	return g


## The hover card's keys (sw-vwye.4, PinCard.hold_action): hold to keep the
## card where it is. Both bumpers already cycle battles, so the pad default is
## a paddle; controller players reach cards by focus, which keeps them anyway.
## Locking is a middle click on the card itself (PinCard handles it).
static func card_keys(g: GuideKeys) -> GuideKeys:
	g.bind(&"hold_card", "Keep the hover card (hold)", [GuideKeys.key(KEY_ALT, false, false, true), GuideKeys.pad(JOY_BUTTON_PADDLE3)], GuideKeys.DOWN)
	# Pin the card the pointer shows without reaching for its button (sw-af41).
	g.bind(&"pin_card", "Pin the hover card as a panel", [GuideKeys.key(KEY_P, false, false, true)])
	return g


## Creature Arena commands (sw-l1su.101, docs/design/arena/12): for the
## selected creature (the first on the field when none is), each acting at
## once on what is under the pointer when that is a valid target (quick
## cast), else arming the next click. Q W E are the abilities in the order its
## command ring shows them, D its archetype maneuver; 1-3 and Tab select.
static func arena_commands() -> GuideKeys:
	var g := GuideKeys.new("Creature Arena")
	g.bind(&"arena_ability_1", "Ability 1", [GuideKeys.key(KEY_Q), GuideKeys.pad(JOY_BUTTON_X)])
	g.bind(&"arena_ability_2", "Ability 2", [GuideKeys.key(KEY_W), GuideKeys.pad(JOY_BUTTON_Y)])
	g.bind(&"arena_ability_3", "Ability 3", [GuideKeys.key(KEY_E), GuideKeys.pad(JOY_BUTTON_B)])
	g.bind(&"arena_maneuver", "Maneuver (dodge, dash, charge or brace)", [GuideKeys.key(KEY_D), GuideKeys.pad(JOY_BUTTON_RIGHT_SHOULDER)])
	g.bind(&"arena_attack", "Attack (the foe under the pointer, or click one)", [GuideKeys.key(KEY_A), GuideKeys.stick(JOY_AXIS_TRIGGER_RIGHT, true)])
	g.bind(&"arena_move", "Move (to the pointer, or click)", [GuideKeys.key(KEY_M)])
	g.bind(&"arena_guard", "Guard (the ally under the pointer, or click one)", [GuideKeys.key(KEY_G)])
	g.bind(&"arena_hold", "Hold", [GuideKeys.key(KEY_H), GuideKeys.pad(JOY_BUTTON_DPAD_UP)])
	g.bind(&"arena_free", "Fight freely", [GuideKeys.key(KEY_F), GuideKeys.pad(JOY_BUTTON_LEFT_STICK)])
	g.bind(&"arena_fall_back", "Fall back", [GuideKeys.key(KEY_B), GuideKeys.pad(JOY_BUTTON_DPAD_DOWN)])
	g.bind(&"arena_advance", "Advance", [GuideKeys.key(KEY_V)])
	g.bind(&"arena_high_ground", "Take the high ground", [GuideKeys.key(KEY_T)])
	g.bind(&"arena_ring", "Open the selected creature's command ring", [GuideKeys.key(KEY_R), GuideKeys.pad(JOY_BUTTON_A)])
	g.bind(&"arena_next", "Select the next creature", [GuideKeys.key(KEY_TAB), GuideKeys.pad(JOY_BUTTON_DPAD_RIGHT)])
	g.bind(&"arena_previous", "Select the previous creature", [GuideKeys.key(KEY_TAB, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_LEFT)])
	for n in 3:
		g.bind(StringName("arena_select_%d" % (n + 1)), "Select creature %d" % (n + 1), [GuideKeys.key([KEY_1, KEY_2, KEY_3][n])])
	return g


static func replay() -> GuideKeys:
	return _transport(GuideKeys.new("Replay viewer"))


## The behaviour workshop (sw-tho3.8): the replay viewer's transport plus a
## tick at a time (comma / period) and reloading the scenario file (F5).
static func workshop() -> GuideKeys:
	var g := _transport(GuideKeys.new("Behaviour workshop"))
	g.bind(&"workshop_prev_tick", "Previous tick", [GuideKeys.key(KEY_COMMA, false, false, true), GuideKeys.pad(JOY_BUTTON_LEFT_SHOULDER)], GuideKeys.PULSE)
	g.bind(&"workshop_next_tick", "Next tick", [GuideKeys.key(KEY_PERIOD, false, false, true), GuideKeys.pad(JOY_BUTTON_RIGHT_SHOULDER)], GuideKeys.PULSE)
	g.bind(&"workshop_reload", "Reload the scenario file", [GuideKeys.key(KEY_F5, false, false, true), GuideKeys.pad(JOY_BUTTON_START)])
	return g


static func _transport(g: GuideKeys) -> GuideKeys:
	g.bind(&"replay_toggle", "Play / pause", [GuideKeys.key(KEY_SPACE, false, false, true), GuideKeys.pad(JOY_BUTTON_A)])
	g.bind(&"replay_faster", "Faster", [GuideKeys.key(KEY_EQUAL, false, false, true), GuideKeys.key(KEY_KP_ADD, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_UP)])
	g.bind(&"replay_slower", "Slower", [GuideKeys.key(KEY_MINUS, false, false, true), GuideKeys.key(KEY_KP_SUBTRACT, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_DOWN)])
	g.bind(&"replay_next_turn", "Next turn", [GuideKeys.key(KEY_RIGHT, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_RIGHT)])
	g.bind(&"replay_prev_turn", "Previous turn", [GuideKeys.key(KEY_LEFT, false, false, true), GuideKeys.pad(JOY_BUTTON_DPAD_LEFT)])
	g.bind(&"replay_restart", "Restart", [GuideKeys.key(KEY_HOME, false, false, true), GuideKeys.pad(JOY_BUTTON_BACK)])
	return g


## The key sets the Controls options list for rebinding (sw-ll4.10), by the
## screens where they are on together, so a key is checked against every
## other key it could clash with: [title, [[category, context, skip]]].
## `skip(name)` leaves an action off the list (its key stays fixed but still
## counts as taken): planning's numbered families (control groups 0-9 and
## camera bookmarks), whose keys go with their numbers.
static func rebind_groups() -> Array:
	var keep := func(_n: StringName) -> bool: return false
	var war := war_room()
	var p := PlanningInput.new()
	var planning := p.context
	p.free()
	var families := func(n: StringName) -> bool: return PlanningInput.command_of(n) != n
	var arena_keys := arena()
	var commands := arena_commands()
	var rep := replay()
	var shop := workshop()
	return [
		[TranslationServer.translate("options.keys.group.war_room"), [[war.category, war.context, keep], ["Planning", planning, families]]],
		[TranslationServer.translate("options.keys.group.arena"), [[arena_keys.category, arena_keys.context, keep], [commands.category, commands.context, keep]]],
		[TranslationServer.translate("options.keys.group.replay"), [[rep.category, rep.context, keep]]],
		[TranslationServer.translate("options.keys.group.workshop"), [[shop.category, shop.context, keep]]],
	]
