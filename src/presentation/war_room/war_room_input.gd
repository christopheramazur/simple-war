class_name WarRoomInput
extends RefCounted
## The war room's input (sw-4upn.10): GUIDE key bindings, hotkeys that stand
## down for button focus or a window that keeps the keys, nudging, squad
## cycling and the planning commands. The host keeps `_input` (a Node virtual)
## and delegators for the names other scripts and tests call.

var room: WarRoom
## The war room's GUIDE actions (DefaultKeys.war_room), enabled while it is
## in the tree. Name -> GUIDEAction is `keys.actions`.
var keys := DefaultKeys.war_room()


func _init(r: WarRoom) -> void:
	room = r


## GUIDE commands (PlanningInput): bookmarks are the view's, the rest go to
## the battle screen.
func on_command(name: StringName, arg: int) -> void:
	match name:
		&"recall_bookmark":
			room.contexts.recall_bookmark(arg)
		&"set_bookmark":
			room.contexts.set_bookmark(arg)
		_:
			room.battle.planning.on_command(name, arg)


func bind_keys() -> void:
	for dir: Array in [[&"pan_left", Vector2.LEFT], [&"pan_right", Vector2.RIGHT], [&"pan_up", Vector2.UP], [&"pan_down", Vector2.DOWN]]:
		keys.on(dir[0], on_nudge.bind(dir[1]))
	room.camera.bind_keys(keys)
	keys.on(&"next_battle", func() -> void: hotkey_free(func() -> void: room.contexts.cycle(1)))
	keys.on(&"previous_battle", func() -> void: hotkey_free(func() -> void: room.contexts.cycle(-1)))
	keys.on(&"focus_controls", focus_first_control)
	keys.on(&"cancel", func() -> void:
		if arranging_panels():
			room.layout.frames.set_arranging(false)
		else:
			key_command(on_cancel_key))
	var arrange: GUIDEAction = keys.actions[&"arrange_panels"]
	arrange.just_triggered.connect(func() -> void:
		var w := room.ui.top() if room.ui != null else null
		if room.layout.frames != null and (w == null or not w.captures_keys):
			room.layout.frames.hold_key_down())
	arrange.completed.connect(func() -> void:
		if room.layout.frames != null:
			room.layout.frames.hold_key_up())
	keys.on(&"follow", func() -> void: key_command(room.contexts.follow))
	keys.on(&"next_idle", func() -> void: key_command(room.side_panels.next_idle))
	keys.on(&"next_player", func() -> void: key_command(on_next_player_key))
	keys.on(&"deselect_all", func() -> void: key_command(room.contexts.deselect_all))
	keys.on(&"end_turn", func() -> void: hotkey_free(on_end_turn_key))
	keys.on(&"zoom_in", func() -> void: key_command(func() -> void: room.contexts.zoom_by(1.25)))
	keys.on(&"zoom_out", func() -> void: key_command(func() -> void: room.contexts.zoom_by(0.8)))
	keys.on(&"next_squad", func() -> void: hotkey_free(cycle_squad.bind(1)))
	keys.on(&"previous_squad", func() -> void: hotkey_free(cycle_squad.bind(-1)))
	keys.on(&"inspect_squad", func() -> void: hotkey_free(toggle_inspect))
	keys.on(&"compare_squads", func() -> void: key_command(room._compare_keys))
	keys.on(&"pin_card", func() -> void: key_command(pin_shown_card))
	keys.on(&"army_window", func() -> void: key_command(open_army_window))
	for card: PinCard in [room._hex_card, room._squad_card]:
		if card != null:
			card.hold_action = keys.actions[&"hold_card"]
	show_keys()
	keys.enable(room)


## Faint reminders of the keys (sw-af41), as they are bound now.
func show_keys() -> void:
	for card: PinCard in [room._hex_card, room._squad_card]:
		if card != null:
			card.pin_key = keys.text_of(&"pin_card")
			card.hold_key = keys.text_of(&"hold_card")
	if room.layout != null and room.layout.frames != null:
		room.layout.frames.arrange_key = keys.text_of(&"arrange_panels")


## The pin key: the hover card that shows becomes a panel (as its Pin button).
func pin_shown_card() -> void:
	for card: PinCard in [room._squad_card, room._hex_card]:
		if card != null and card.is_shown() and card.pin():
			return


## A window that keeps the keys (options, dialogs) keeps them from the war room.
func keys_free() -> bool:
	if arranging_panels():
		return false  # the view is paused while the panels are arranged
	var w := room.ui.top() if room.ui != null else null
	return w == null or not w.captures_keys


## Whether the player is arranging the floating panels (GDD 08 §8.3a).
func arranging_panels() -> bool:
	return room.layout != null and room.layout.frames != null and room.layout.frames.arranging


## Starts or ends arranging the panels (F10, or the game menu).
func toggle_arranging() -> void:
	if room.layout != null and room.layout.frames != null:
		room.layout.frames.toggle_arranging()


func key_command(fn: Callable) -> void:
	if room.contexts != null and keys_free():
		fn.call()


## Hotkeys that share a key with GUI focus handling (Tab, Space): they only
## act while no button has the keyboard focus.
func hotkey_free(fn: Callable) -> void:
	if not room.get_viewport().gui_get_focus_owner() is BaseButton:
		key_command(fn)


## F6: put the keyboard focus on the first visible button, so Tab can walk
## the controls (with no focus, Tab cycles battles instead).
func focus_first_control() -> void:
	if not keys_free():
		return
	var queue: Array[Node] = [room]
	while not queue.is_empty():
		var n: Node = queue.pop_front()
		var c := n as Control
		if c is BaseButton and c.is_visible_in_tree() and c.focus_mode == Control.FOCUS_ALL and not (c as BaseButton).disabled:
			c.grab_focus()
			return
		queue.append_array(n.get_children())


## Deploying with squads selected, the arrows and the left stick move them a
## step instead of the camera (pad placement until sw-wut).
func on_nudge(dir: Vector2) -> void:
	if keys_free() and nudging():
		room._focused_planner().nudge(dir)


func nudging() -> bool:
	if room.contexts == null or room.contexts.focus == ViewContexts.OVERWORLD:
		return false
	var pl := room._focused_planner()
	return room.deploying_now(pl) and not pl.selection.filter(pl.can_place).is_empty()


## Gamepad / key squad selection (sw-dqq): steps through the focused
## battle's own squads, selects the one reached and shows its card. Selection
## works in playback too (sw-bafi.2), over the squads drawn at the moment shown.
func cycle_squad(dir: int) -> void:
	var pl := room._focused_planner()
	if pl == null:
		return
	var ids := room.battle.planning.selectable(pl)
	if ids.is_empty():
		return
	var cur: int = room._inspected if ids.has(room._inspected) else (pl.selection[0] if not pl.selection.is_empty() else -1)
	var i := ids.find(cur)
	var next: int = ids[posmod(i + dir, ids.size())] if i >= 0 else ids[0 if dir > 0 else ids.size() - 1]
	room._inspected = next
	if room.playing() or room.client.phase() in [PulseClock.Phase.PLANNING, PulseClock.Phase.REACTION]:
		pl.select([next])
	room._queue_refresh()


## The card button: shows the selected squad's card, or hides it again.
## The army window key (sw-iqz6.2): on a focused squad chip, that squad's
## window; else the army window of the selected commander or band.
func open_army_window() -> void:
	var f := room.get_viewport().gui_get_focus_owner()
	if f != null and f.has_meta(&"more") and str(f.get_meta(&"more")) == "squad_details":
		room.actions.run("squad_details", f.get_meta(&"more_args", []))
	elif room.contexts.selected >= 0:
		room.actions.open_army("commander", room.contexts.selected)
	elif room.contexts.selected_detachment >= 0:
		room.actions.open_army("band", room.contexts.selected_detachment)


func toggle_inspect() -> void:
	var pl := room._focused_planner()
	if pl == null:
		return
	if room._inspected >= 0:
		room._inspected = -1
	elif not pl.selection.is_empty():
		room._inspected = pl.selection[0]
		room.layout.reveal("battle")
	room._queue_refresh()


func on_cancel_key() -> void:
	if not room.orders.target.is_empty():
		room.orders.target = {}
		room._queue_refresh()
	elif room.playing():
		room.skip_playback()
	elif room.contexts.focus == ViewContexts.OVERWORLD:
		room.toggle_menu()  # nothing left to back out of (GDD 08 §8.5)
	else:
		room.contexts.exit()


func on_next_player_key() -> void:
	if room.replay != null:
		room.view_next_player()


func on_end_turn_key() -> void:
	if room.playing():
		room.skip_playback()
	elif dialogue_holds_turn():
		# A dialogue takes Space until it is answered (GDD 08 §8.6): a line
		# goes on, a choice waits for the player.
		room._dialogue_panel.advance()
	else:
		room.end_turn_requested.emit()


## Whether a dialogue on screen keeps the turn from ending: its line or
## choice has not been answered yet.
func dialogue_holds_turn() -> bool:
	return room._dialogue_panel != null and room._dialogue_panel.visible


## Whether the "route via" modifier (Shift by default) is held.
func route_via_held() -> bool:
	return keys != null and (keys.actions[&"route_via"] as GUIDEAction).value_bool
