class_name ControlsHelp
extends RefCounted
## The war room's list of every control, by where it works (split from
## war_room.gd, sw-ll4.8). Shown by the "Controls" button.

## The list, with war room keys read from its GUIDE actions (DefaultKeys),
## so help names the keys the game actually binds.
static func help() -> Array:
	var k := DefaultKeys.war_room()
	var end := k.text_of(&"end_turn")
	var cancel := k.text_of(&"cancel")
	var nxt := k.text_of(&"next_battle")
	var prev := k.text_of(&"previous_battle")
	var follow := k.text_of(&"follow")
	var focus := k.text_of(&"focus_controls")
	var deselect := k.text_of(&"deselect_all")
	var compare := k.text_of(&"compare_squads")
	return [
		["Anywhere", "%s: end the turn (or skip a turn that is playing out)
%s / %s: next / previous battle (with no button focused)
%s: focus the buttons; then Tab / Shift+Tab walk them and Space or Enter presses one. While a button has focus, Tab and Space belong to it; Escape lets go
%s: leave a battle for the overworld (or skip a turn that is playing out)
Mouse wheel: zoom; zooming in on a battle hex enters it
%s: deselect everything" % [end, nxt, prev, focus, cancel, deselect]],
		["Overworld", "Left click: select a commander or a hex (the panel on the right says what is there)
Left click a site: select it (or click its row in the panel); a commander or convoy token on top of it is picked first. Remembered sites show as last seen; enemy sites are for inspection
Right click with one of your producing sites selected: set its rally point (a hex, or one of your commanders)
Right click: move the selected commander there. The gold line is what it can reach this turn; pointing at a hex shows the route and its cost
%s + right click: add a waypoint, so the route goes there next
Right click the commander itself: clear its route
%s: follow the selected commander
Garrisons, convoys and producing sites: select them, press \"Send to\" or \"Set rally point…\", then click a hex or one of your commanders" % [k.text_of(&"route_via"), follow]],
		["Battle", "Left click or drag a box: select your squads (Shift adds, Ctrl toggles, double click selects the type)
Left click any squad: show its card on the left. Hovering shows its weapon range
Right click: move the selection there (Alt: in a new line). Right click an enemy: attack it
E / Shift+E: turn the selection an eighth: the way it faces once it stands (a squad with no order holds and turns; a move turns at its point; an attack faces its target)
%s
%s
%s
%s: compare the selected squad with the one under the cursor (the relation menu: every fact between them, both cards, centre the camera, and the orders in Planning)" % [_planning_line(), "1-9: recall a control group · Ctrl+1-9: make one · Shift+1-9: add to one", "F1-F4: go to a camera bookmark · Ctrl+F1-F4: set one", compare]],
		["Deployment", "Turn 1 of a battle: place your squads anywhere in your lit area; the hatched areas are the enemy's, and neither side sees the other until Reveal
Drag one of your squads to place it (a drop outside your area lands on its edge; a cross marks ground it can't stand on, the ghost shows where it goes instead)
Select several (box or Shift) and drag one of them: the group moves and keeps its shape
Drag the knob in front of a selected squad, or press E / Shift+E: turn it (eight directions)
Arrows or the left stick: nudge the selected squads · %s / %s: next / previous squad
\"Reset to automatic\" puts every squad back. Squads you leave keep their automatic places; turn-1 orders work as in Planning" % [k.text_of(&"next_squad"), k.text_of(&"previous_squad")]],
		["Controller", _controller_text(k)],
		["Reaction window", "Marked squads can react to an enemy: click one, or use the Reactions list on the right. Moves are locked until the turn has played"],
		["Creature Arena", arena_text()],
		["Playback", "While a turn plays out: %s or %s skips to its end
Left click a squad (yours or a visible enemy): its card shows for the moment being shown
Right click a squad: the relation menu compares it with the selected squad (no orders: the turn has already resolved). %s also opens it
Clicks issue no orders — the turn has already resolved" % [end, cancel, compare]],
	]


## The Creature Arena's battlefield controls (sw-l1su.101, .102), with the
## keys read from DefaultKeys.arena_commands.
static func arena_text() -> String:
	var a := DefaultKeys.arena_commands()
	var keys: PackedStringArray = ["%s %s %s abilities" % [a.text_of(&"arena_ability_1"), a.text_of(&"arena_ability_2"), a.text_of(&"arena_ability_3")]]
	for pair: Array in [[&"arena_maneuver", "maneuver"], [&"arena_attack", "attack"], [&"arena_move", "move"], [&"arena_guard", "guard"],
			[&"arena_hold", "hold"], [&"arena_free", "fight freely"], [&"arena_fall_back", "fall back"],
			[&"arena_advance", "advance"], [&"arena_high_ground", "high ground"], [&"arena_ring", "command ring"]]:
		keys.append("%s %s" % [a.text_of(pair[0]), pair[1]])
	return ("Right-drag from your creature to a foe, the ground or an ally: attack, move or guard (one stroke, no selection needed); "
		+ "pause on the target to open its ring, release on a wedge to pick\n"
		+ "Right click with a creature selected: the same at what is clicked. Right click your creature: its ring (never an order)\n"
		+ "Hold right click: the ring where you press; flick and release to pick, release in the middle to cancel\n"
		+ "%s (with the pointer on a target it acts at once, else click one)\n"
		+ "%s / %s: next / previous creature · %s, %s, %s: select creature 1-3\n"
		+ "Abilities say whether they reach: in range, closes in first, or out of reach (greyed)") % [
			" · ".join(keys), a.text_of(&"arena_next"), a.text_of(&"arena_previous"),
			a.text_of(&"arena_select_1"), a.text_of(&"arena_select_2"), a.text_of(&"arena_select_3")]


## The gamepad bindings of the same actions, by device-neutral names. Squads
## are picked by cycling or by the pad cursor (sw-wut, GamepadCursor): the
## right stick moves a pointer, and the buttons click where it stands.
static func _controller_text(k: GuideKeys) -> String:
	var p := PlanningInput.new()
	var orders: PackedStringArray = []
	for a: Array in [[&"hold", "hold"], [&"attack_move", "attack-move"], [&"fall_back", "fall back"], [&"run", "run"], [&"withdraw", "withdraw"], [&"abilities", "abilities"]]:
		orders.append("%s %s" % [" / ".join(p.pad_names.get(a[0], [])), a[1]])
	p.free()
	return "Pan: %s, %s, %s, %s (left stick)
Zoom: %s / %s
Cursor (right stick): a pointer for the battle. %s clicks where it stands; hold it and move to drag a box or a squad; %s is a right click (move or attack)
%s: end the turn or skip playback · %s / %s: next / previous battle · %s: leave a battle · %s: follow commander
%s / %s: select next / previous own squad (battle) · %s: show or hide its card
%s: focus the buttons and the Reactions list, then the Dpad walks them and %s presses one
%s: deselect everything · Hold %s: route via the planned route
%s: compare the selected squad with the one in sight (relation menu)
Orders: %s" % [k.pad_text_of(&"pan_up"), k.pad_text_of(&"pan_down"), k.pad_text_of(&"pan_left"), k.pad_text_of(&"pan_right"),
		k.pad_text_of(&"zoom_in"), k.pad_text_of(&"zoom_out"),
		GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_A)), GuideKeys.pad_text(GuideKeys.pad(JOY_BUTTON_RIGHT_SHOULDER)),
		k.pad_text_of(&"end_turn"), k.pad_text_of(&"next_battle"), k.pad_text_of(&"previous_battle"), k.pad_text_of(&"cancel"), k.pad_text_of(&"follow"),
		k.pad_text_of(&"next_squad"), k.pad_text_of(&"previous_squad"), k.pad_text_of(&"inspect_squad"),
		k.pad_text_of(&"focus_controls"), k.pad_text_of(&"inspect_squad"),
		k.pad_text_of(&"deselect_all"), k.pad_text_of(&"route_via"),
		k.pad_text_of(&"compare_squads"),
		" · ".join(orders)]


## "H hold · A attack-move ..." from the planning context's own keys.
static func _planning_line() -> String:
	var p := PlanningInput.new()
	var parts: PackedStringArray = []
	for a: Array in [[&"hold", "hold"], [&"attack_move", "attack-move (then right click)"], [&"fall_back", "fall back"], [&"run", "run"], [&"withdraw", "withdraw"], [&"abilities", "abilities"]]:
		var ims: Array = []
		for m: GUIDEActionMapping in p.context.mappings:
			if m.action.name == a[0]:
				for im: GUIDEInputMapping in m.input_mappings:
					if im.input is GUIDEInputKey:
						ims.append(GuideKeys.key_text(im.input))
		parts.append("%s %s" % [" / ".join(ims), a[1]])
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
	col.add_child(UiTheme.label("Controls", "TitleLabel"))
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
	orders.add_child(UiTheme.label("Battle orders (hover for details)", "AccentLabel"))
	var pi := PlanningInput.new()
	for id in OrderTips.ids():
		var k := OrderTips.key_of(id, pi)
		var row := UiTheme.label("%s%s" % [OrderTips.name_of(id), (" (%s)" % k) if k != "" else ""], "SmallLabel")
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.tooltip_text = OrderTips.tip(id, pi)
		orders.add_child(row)
	pi.free()
	grid.add_child(orders)
	var close := w.add_action("Close", w.close, "Close")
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
