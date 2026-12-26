class_name WarRoomActions
extends RefCounted
## What the war room's panels can do (sw-mv0m.4): every action the specs in
## SPECS name, and the order or selection it is. A panel only says what was
## pressed (UiPanel.action_invoked); a new control needs a row here and nothing
## else in code. The orders themselves check whether they are allowed now.

## The panel specs that act through this table.
const SPECS: Array[String] = ["selection_commander", "selection_band", "selection_hex", "commanders", "battles", "events", "army_window"]

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


## Action -> what it calls, with the arguments its spec lists (and what the
## control adds: the choice of a list, whether the pointer is on it). Built for
## each call: a kept lambda would hold this object, and it them.
func table() -> Dictionary:
	var o := room.orders
	return {
		# A commander.
		"clear_route": o.clear_route,
		"activity": o.set_activity,
		"fights": o.set_fights,
		"battleforce": o.choose_preset,
		"pick_up": o.pick_up,
		"summon": func(kind: String, id: int, to: int, what: String) -> void:
			if kind == "band":
				o.rally(id, -1, to, what)
			else:
				o.supply_line(id, -1, to, what),
		# An army (sw-iqz6.2): look only.
		"army": open_army,
		"squad_details": open_squad,
		# A band.
		"select_band": room.contexts.select_detachment,
		"send_band": func(id: int, what: String) -> void: o.arm_target("rally", id, what),
		"halt_band": func(id: int, what: String) -> void: o.rally(id, -1, -1, what),
		# A hex and its sites.
		"site": o.select_feature,
		"point_site": func(id: int, _plot: int, on: bool) -> void: room._main.set_hover_feature(id if on else -1),
		"rally_site": func(id: int, what: String) -> void: o.arm_target("line", id, what),
		"clear_rally": func(id: int, what: String) -> void: o.supply_line(id, -1, -1, what),
		"owner": o.owner_action,
		"make": func(id: int, option: String) -> void: o.owner_action(id, "output", option),
		"cancel_buy": o.cancel_owner_buy,
		# The lists.
		"commander": room.camera.show_commander,
		"battle": room.contexts.focus_battle,
		"exit_battle": room.contexts.exit,
		"pin_battle": room.contexts.toggle_pin,
		"go_to": room.camera.go_to,
		"events_seen": func() -> void:
			room.feed.seen_until()
			room.log_panel.draw_log(),
	}


func run(action: String, args: Array) -> void:
	var does: Callable = table().get(action, Callable())
	if does.is_valid():
		does.callv(args)
	else:
		push_error("WarRoomActions: nothing does '%s'" % action)


## Opens the army window of a commander ("commander") or a band ("band"), or
## closes it if it is open (sw-iqz6.2).
func open_army(kind: String, id: int) -> ArmyWindow:
	return room.ui.toggle(&"army", func() -> UiWindow: return ArmyWindow.new().setup(room, kind, id)) as ArmyWindow


## Opens the squad window on squad `id`, stepping through the army that holds
## it; over the army window if that is open (Esc goes back to it).
func open_squad(id: int) -> SquadWindow:
	var old := room.ui.find(&"squad_details")
	if old != null:
		old.close()
	var army := room.ui.find(&"army") as ArmyWindow
	var ids: Array = army.squad_ids() if army != null and army.squad_ids().has(id) else 		SelectionModel.new(room.client, room._obs()).army_of_squad(id)
	return room.ui.open(SquadWindow.new().setup(room, ids, id)) as SquadWindow
