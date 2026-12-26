class_name ControlsHelp
extends RefCounted
## The war room's list of every control, by where it works (split from
## war_room.gd, sw-ll4.8). Shown by the "Controls" button.

## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return KeyBindings.fill(String(TranslationServer.translate(key)))


## The list, with war room keys read from its GUIDE actions (DefaultKeys),
## so help names the keys the game actually binds. Each entry is
## [section title, body]; the texts are keys in locales/en.csv.
static func help() -> Array:
	var k := DefaultKeys.war_room()
	var end := k.text_of(&"end_turn")
	var cancel := k.text_of(&"cancel")
	var compare := k.text_of(&"compare_squads")
	return [
		[_tr("help.section.anywhere"), _tr("help.anywhere").format({"end": end,
			"next": k.text_of(&"next_battle"), "prev": k.text_of(&"previous_battle"),
			"focus": k.text_of(&"focus_controls"), "cancel": cancel, "deselect": k.text_of(&"deselect_all"),
			"hold": k.text_of(&"hold_card"), "pin": k.text_of(&"pin_card")})],
		[_tr("help.section.overworld"), _tr("help.overworld").format({"route_via": k.text_of(&"route_via"),
			"follow": k.text_of(&"follow"), "army": k.text_of(&"army_window")})],
		[_tr("help.section.battle"), _tr("help.battle").format({"planning": _planning_line(), "compare": compare})],
		[_tr("help.section.deployment"), _tr("help.deployment").format({"next": k.text_of(&"next_squad"),
			"prev": k.text_of(&"previous_squad")})],
		[_tr("help.section.controller"), _controller_text(k)],
		[_tr("help.section.reaction"), _tr("help.reaction")],
		[_tr("help.section.arena"), arena_text()],
		[_tr("help.section.playback"), _tr("help.playback").format({"end": end, "cancel": cancel, "compare": compare})],
	]


## The Creature Arena's battlefield controls (sw-l1su.101, .102), with the
## keys read from DefaultKeys.arena_commands.
static func arena_text() -> String:
	var a := DefaultKeys.arena_commands()
	var keys: PackedStringArray = [_tr("help.arena.abilities").format({"a1": a.text_of(&"arena_ability_1"),
		"a2": a.text_of(&"arena_ability_2"), "a3": a.text_of(&"arena_ability_3")})]
	for pair: Array in [[&"arena_maneuver", "maneuver"], [&"arena_attack", "attack"], [&"arena_move", "move"], [&"arena_guard", "guard"],
			[&"arena_hold", "hold"], [&"arena_free", "free"], [&"arena_fall_back", "fall_back"],
			[&"arena_advance", "advance"], [&"arena_high_ground", "high_ground"], [&"arena_ring", "ring"]]:
		keys.append("%s %s" % [a.text_of(pair[0]), _tr("help.arena." + String(pair[1]))])
	return _tr("help.arena").format({"keys": " · ".join(keys),
		"next": a.text_of(&"arena_next"), "prev": a.text_of(&"arena_previous"),
		"s1": a.text_of(&"arena_select_1"), "s2": a.text_of(&"arena_select_2"), "s3": a.text_of(&"arena_select_3")})


## The gamepad bindings of the same actions, by device-neutral names. Squads
## are picked by cycling or by the pad cursor (sw-wut, GamepadCursor): the
## right stick moves a pointer, and the buttons click where it stands.
static func _controller_text(k: GuideKeys) -> String:
	var p := PlanningInput.new()
	var orders: PackedStringArray = []
	for a: Array in [[&"hold", "hold"], [&"attack_move", "attack_move"], [&"fall_back", "fall_back"], [&"run", "run"], [&"withdraw", "withdraw"], [&"abilities", "abilities"]]:
		orders.append("%s %s" % [" / ".join(p.pad_names.get(a[0], [])), _tr("help.order." + String(a[1]))])
	p.free()
	return _tr("help.controller").format({
		"pan_up": k.pad_text_of(&"pan_up"), "pan_down": k.pad_text_of(&"pan_down"),
		"pan_left": k.pad_text_of(&"pan_left"), "pan_right": k.pad_text_of(&"pan_right"),
		"zoom_in": k.pad_text_of(&"zoom_in"), "zoom_out": k.pad_text_of(&"zoom_out"),
		"click": GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_A)),
		"right_click": GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_RIGHT_SHOULDER)),
		"end": k.pad_text_of(&"end_turn"), "next": k.pad_text_of(&"next_battle"), "prev": k.pad_text_of(&"previous_battle"),
		"cancel": k.pad_text_of(&"cancel"), "follow": k.pad_text_of(&"follow"),
		"next_squad": k.pad_text_of(&"next_squad"), "prev_squad": k.pad_text_of(&"previous_squad"),
		"inspect": k.pad_text_of(&"inspect_squad"),
		"focus": k.pad_text_of(&"focus_controls"), "press": k.pad_text_of(&"inspect_squad"),
		"deselect": k.pad_text_of(&"deselect_all"), "route_via": k.pad_text_of(&"route_via"),
		"compare": k.pad_text_of(&"compare_squads"), "hold": k.pad_text_of(&"hold_card"),
		"orders": " · ".join(orders)})


## "H hold · A attack-move ..." from the planning context's own keys.
static func _planning_line() -> String:
	var p := PlanningInput.new()
	var parts: PackedStringArray = []
	for a: Array in [[&"hold", "hold"], [&"attack_move", "attack_move_then"], [&"fall_back", "fall_back"], [&"run", "run"], [&"withdraw", "withdraw"], [&"abilities", "abilities"]]:
		var ims: Array = []
		for m: GUIDEActionMapping in p.context.mappings:
			if m.action.name == a[0]:
				for im: GUIDEInputMapping in m.input_mappings:
					if im.input is GUIDEInputKey:
						ims.append(GuideKeys.key_text(im.input))
		parts.append("%s %s" % [" / ".join(ims), _tr("help.order." + String(a[1]))])
	p.free()
	return " · ".join(parts)


## The body's design width at 100% for one column; it only ever shrinks
## to fit the viewport.
const BODY_WIDTH := 640.0
## Windows at least this wide (logical px) show the sections in two columns.
const TWO_COLUMNS_FROM := 1100.0


## The list as a window: a centred, opaque panel titled "Controls" that
## leaves the keys to the game, so it can stay open while playing (no screen
## shade). Esc or Close shuts it. It is the modal dialog shape (GDD 08 §8.2,
## sw-nlv4.6): the sections scroll inside a region capped to the window, the
## Close button is pinned under them, and on a wide window the sections sit in
## two columns so the list rarely needs to scroll at all. The body narrows to
## the viewport so a large UI scale wraps instead of clipping (sw-opt, XAG 101).
static func window() -> UiWindow:
	var w := UiWindow.new()
	w.id = &"help"
	w.captures_keys = false
	var col := w.dialog(BODY_WIDTH * 2.0, false)
	col.add_child(UiTheme.label(_tr("help.title"), "TitleLabel"))
	var grid := GridContainer.new()
	grid.name = "Sections"
	grid.theme_type_variation = &"FormGap"
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(grid)
	var bodies: Array[Label] = []
	for part: Array in help():
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(UiTheme.label(part[0], "AccentLabel"))
		var body := UiTheme.label(part[1], "SmallLabel", true)
		body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bodies.append(body)
		cell.add_child(body)
		grid.add_child(cell)
	var orders := VBoxContainer.new()
	orders.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	orders.add_child(UiTheme.label(_tr("help.orders"), "AccentLabel"))
	var pi := PlanningInput.new()
	for id in OrderTips.ids():
		var k := OrderTips.key_of(id, pi)
		var row := UiTheme.label("%s%s" % [OrderTips.name_of(id), (" (%s)" % k) if k != "" else ""], "SmallLabel")
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.tooltip_text = OrderTips.tip(id, pi)
		orders.add_child(row)
	pi.free()
	grid.add_child(orders)
	var close := w.add_action(_tr("help.close"), w.close, "Close")
	close.focus_mode = Control.FOCUS_NONE  # Space stays "end turn"
	# One or two columns by the window's width; each body wraps at its column.
	var fit := func() -> void:
		var avail := w.size.x - UiWindow.DIALOG_MARGIN * 2.0 - 48.0
		grid.columns = 2 if w.size.x >= TWO_COLUMNS_FROM else 1
		var cw := (avail - 24.0) / 2.0 if grid.columns == 2 else minf(avail, BODY_WIDTH)
		for b: Label in bodies:
			b.custom_minimum_size.x = maxf(cw, 200.0)
		w.set_dialog_width(BODY_WIDTH * 2.0 if grid.columns == 2 else BODY_WIDTH + 48.0)
	w.resized.connect(fit)
	fit.call_deferred()
	return w
