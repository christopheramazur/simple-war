class_name WarRoomOrders
extends RefCounted
## The war room's overworld orders controller (sw-4upn.10, out of war_room.gd):
## clicks on the overworld map, commander routes, convoy steering, rally
## points and supply lines, the armed "send to", battleforce, activities,
## owner actions on sites and picking up detachments.
##
## Owns: the armed "send to" (target). Reaches the game only through
## room.client; the selection is room.contexts', the HUD note room._hud_note.
## Every order is refused during playback (room._refused_in_playback).

var room: WarRoom
## Armed "send to": {"kind": "rally" | "line", "id", "what"}; the next hex
## clicked is the destination.
var target: Dictionary = {}


func _init(r: WarRoom) -> void:
	room = r


## An overworld click on hex p; `feature` is the site picked under the
## cursor (ContextView.pick_at: -1 when a mover token or open ground is
## there, so a token wins over a site, and a site over the hex).
func on_hex_clicked(p: int, button: int, shift: bool = false, feature: int = -1) -> void:
	if room.playing():
		# Playback: a left click selects to inspect (the panels show it with
		# their actions disabled); a right click would plan, so it is refused
		# with the reason (sw-bafi.9 U1 C8).
		target = {}
		if button == MOUSE_BUTTON_LEFT and p >= 0:
			select_at(p, feature)
		elif button == MOUSE_BUTTON_RIGHT:
			room._refused_in_playback()
		return
	if not target.is_empty():
		if p >= 0 and button == MOUSE_BUTTON_LEFT:
			send_to(p)
		else:
			target = {}
			room._queue_refresh()
		return
	if button == MOUSE_BUTTON_RIGHT and own_detachment() >= 0:
		steer(p, shift)
		return
	if button == MOUSE_BUTTON_RIGHT and rally_feature() >= 0:
		if p >= 0:
			set_rally_point(p)
		else:
			room.contexts.deselect_all()
		return
	if button == MOUSE_BUTTON_RIGHT:
		var cid := own_selected()
		if cid >= 0 and p >= 0:
			if p == int(room.client.own_commander(cid).get("plot", -1)) and not shift:
				clear_route()
			else:
				route_to(p, shift)
		else:
			room.contexts.deselect_all()
		return
	if p >= 0:
		select_at(p, feature)


## A left click on hex p: the site picked under the cursor (sw-63wt.7);
## else a commander; clicking its hex again selects the garrison or convoy
## there (sw-kys.8); else the hex.
func select_at(p: int, feature: int = -1) -> void:
	var obs := room._obs()
	if feature >= 0:
		room.contexts.select_feature(feature, p, obs)
		return
	var det := -1
	for d: Dictionary in obs.get("detachments", []):
		if int(d["plot"]) == p and int(d["player"]) == room.player and int(d["engagement"]) < 0 and int(d["id"]) != room.contexts.selected_detachment:
			det = int(d["id"])
			break
	for cmd: Dictionary in obs.get("commanders", []):
		if cmd["plot"] == p and cmd["player"] == room.player:
			if room.contexts.selected == cmd["id"] and det >= 0:
				room.contexts.select_detachment(det)
			else:
				room.contexts.select_commander(cmd["id"])
			return
	if det >= 0:
		room.contexts.select_detachment(det)
		return
	room.contexts.select_hex(p)


## Selects a site on plot p (its panel row, or a click on the map; U1Q23).
## Remembered and enemy sites are selectable to inspect.
func select_feature(fid: int, p: int) -> void:
	room.contexts.select_feature(fid, p, room._obs())


## The selected feature if it is one of the player's producing sites (it
## has a rally point a right click sets), else -1.
func rally_feature() -> int:
	var fid := room.contexts.selected_feature
	if fid < 0 or not (room._obs().get("production", {}) as Dictionary).has(fid):
		return -1
	return fid


## Right click with a producing own site selected (U1Q23): its output goes
## to hex p, or to the player's commander standing there. "" or why not.
func set_rally_point(p: int) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var fid := rally_feature()
	if fid < 0:
		return "no producing site selected"
	var name := String(room.client.feature(fid).get("name", "site"))
	target = {"kind": "line", "id": fid, "what": "what the %s makes" % name}
	return send_to(p)


## The selected detachment if it is the player's own and not fighting, else -1.
func own_detachment() -> int:
	var did := room.contexts.selected_detachment
	return did if not room.client.own_detachment(did).is_empty() else -1


## Right click with a detachment selected (sw-kys.8): its own hex halts it,
## a hex with one of the player's commanders sends it to that commander,
## any other hex routes it there (Shift: as a waypoint after its route).
func steer(p: int, shift: bool) -> String:
	var did := own_detachment()
	if p < 0:
		room.contexts.deselect_all()
		return ""
	var here: int = int(room.client.own_detachment(did).get("plot", -1))
	if p == here and not shift:
		return halt_detachment()
	if not shift:
		for cmd: Dictionary in room._obs().get("commanders", []):
			if cmd["plot"] == p and cmd["player"] == room.player:
				rally(did, -1, int(cmd["id"]), "caravan %d" % (did & 0xffff))
				return ""
	return steer_to(p, shift)


## Routes the selected detachment to a hex (the whole way, over as many
## turns as it takes). With `append`, the hex is a waypoint after its
## route. "" or why not.
func steer_to(p: int, append: bool = false) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var did := own_detachment()
	if did < 0:
		return "no caravan selected"
	var via := convoy_route_of(did) if append else PackedInt64Array()
	var path := room.client.convoy_path(did, p, via)
	var err := "no way there" if path.size() <= via.size() else room.client.set_convoy_route(did, path)
	room._hud_note = err
	room._note("%s caravan %d to %s%s" % ["waypoint for" if append else "route", did & 0xffff, room.client.names.place(p),
		(" - refused: " + err) if not err.is_empty() else ""])
	room._queue_refresh()
	return err


## Halts the selected detachment where it is. "" or why not.
func halt_detachment() -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var did := own_detachment()
	if did < 0:
		return "no caravan selected"
	room._hud_note = room.client.set_convoy_route(did, PackedInt64Array())
	room._note("caravan %d halted%s" % [did & 0xffff, "" if room._hud_note.is_empty() else " - refused: " + room._hud_note])
	room._queue_refresh()
	return room._hud_note


func convoy_route_of(did: int) -> PackedInt64Array:
	return (room._obs().get("convoy_routes", {}) as Dictionary).get(did, PackedInt64Array())


## The selected commander if it is the player's own, else -1.
func own_selected() -> int:
	var cid := room.contexts.selected
	return cid if not room.client.own_commander(cid).is_empty() else -1


## Routes the selected commander toward a hex (as far as it gets this
## turn, by the cheapest way the player knows). With `append`, the hex is a
## waypoint: the way there starts where the planned route ends. "" or why
## not.
func route_to(p: int, append: bool = false) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var cid := own_selected()
	if cid < 0:
		return "no commander selected"
	var via := room.drafts.route_of(cid) if append else PackedInt64Array()
	var path := room.client.path(cid, p, via)
	var from: int = via[via.size() - 1] if not via.is_empty() else int(room.client.own_commander(cid).get("plot", -1))
	var err := ""
	if path.is_empty():
		err = "already there" if p == from else "no way there"
	elif path.size() == via.size():
		err = "no movement left this turn for another waypoint"
	else:
		err = room.client.set_route(cid, path)
	room._hud_note = err
	var reach := "" if path.is_empty() or path[path.size() - 1] == p else " (gets to %s this turn)" % room.client.names.place(path[path.size() - 1])
	room._note("%s %s to %s%s" % ["waypoint for" if append else "route", room.client.names.commander(cid), room.client.names.place(p),
		(" - refused: " + err) if not err.is_empty() else reach])
	room._queue_refresh()
	return err


## Clears the selected commander's route. "" or why not.
func clear_route() -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var cid := own_selected()
	if cid < 0:
		return "no commander selected"
	room._hud_note = room.client.set_route(cid, PackedInt64Array())
	room._note("route of %s cleared%s" % [room.client.names.commander(cid), "" if room._hud_note.is_empty() else " - refused: " + room._hud_note])
	room._queue_refresh()
	return room._hud_note


## Sends one of the player's detachments to a plot or a commander (both -1
## halts it). "" or why not.
func rally(detachment: int, to_plot: int, to_commander: int, what: String) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	room._hud_note = room.client.rally(detachment, to_plot, to_commander)
	room._note("send %s to %s%s" % [what, dest_text(to_plot, to_commander), "" if room._hud_note.is_empty() else " - refused: " + room._hud_note])
	room._queue_refresh()
	return room._hud_note


## Sends a producing feature's output to a plot or a commander (both -1
## clears the line). "" or why not.
func supply_line(feature: int, to_plot: int, to_commander: int, what: String) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	room._hud_note = room.client.set_supply_line(feature, to_plot, to_commander)
	room._note("supply line: %s sends to %s%s" % [what, dest_text(to_plot, to_commander), "" if room._hud_note.is_empty() else " - refused: " + room._hud_note])
	room._queue_refresh()
	return room._hud_note


func dest_text(to_plot: int, to_commander: int) -> String:
	if to_commander >= 0:
		return room.client.names.commander(to_commander)
	return room.client.names.place(to_plot) if to_plot >= 0 else "nowhere"


## Arms "send to" for a detachment ("rally") or a producing feature's
## output ("line"): the next hex clicked is where it goes.
func arm_target(kind: String, id: int, what: String) -> void:
	if room._refused_in_playback():
		return
	target = {"kind": kind, "id": id, "what": what}
	room._hud_note = ""
	room._queue_refresh()


## Sends the armed detachment or supply line to plot p, or to the player's
## commander standing on it. "" or why not.
func send_to(p: int) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	if target.is_empty():
		return "nothing to send"
	var cid := -1
	for cmd: Dictionary in room._obs().get("commanders", []):
		if cmd["plot"] == p and cmd["player"] == room.player:
			cid = cmd["id"]
	var err := ""
	if target["kind"] == "rally":
		err = room.client.rally(target["id"], -1 if cid >= 0 else p, cid)
	else:
		err = room.client.set_supply_line(target["id"], -1 if cid >= 0 else p, cid)
	var dest := room.client.names.commander(cid) if cid >= 0 else room.client.names.place(p)
	room._note("send %s to %s%s" % [target["what"], dest, "" if err.is_empty() else " - refused: " + err])
	room._hud_note = err if not err.is_empty() else WarRoom._tr("warroom.order.sent").format({"what": String(target["what"]).capitalize(), "dest": dest})
	target = {}
	room._queue_refresh()
	return err


## Battleforce for the selected commander: preset "" (strongest first),
## "none" (no battleforce: disperses Angels) or a named preset.
func set_battleforce(preset: String, lead: bool) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var cid := own_selected()
	if cid < 0:
		return "no commander selected"
	var err := room.client.set_battleforce(cid, preset, PackedInt64Array(), lead)
	room._hud_note = err
	room._note("battleforce of %s: %s, own squad %s%s" % [room.client.names.commander(cid), "strongest first" if preset.is_empty() else preset,
		"fights" if lead else "stays out", "" if err.is_empty() else " - refused: " + err])
	room._queue_refresh()
	return err


## Plans the selected commander's activity where its route ends (recruit,
## hire, refit, ...; "" clears it). Returns "" or why it was refused.
func set_activity(activity: String, option: String = "") -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var cid := own_selected()
	if cid < 0:
		return "no commander selected"
	var err := room.client.set_activity(cid, activity, option)
	room._hud_note = err
	room._note("%s: %s%s" % [room.client.names.commander(cid), "activity cleared" if activity.is_empty() else "%s %s" % [activity, option.replace("_", " ")],
		"" if err.is_empty() else " - refused: " + err])
	room._queue_refresh()
	return err


## An owner action on the selected feature (U1Q24, sw-63wt.10): a buy or hire
## of `option` (a squad, item or commander ID), or an output choice (its
## index). "" or why not.
func owner_action(fid: int, action: String, option: String) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var err := room.client.set_output(fid, int(option)) if action == "output" else room.client.set_owner_action(fid, action, option)
	owner_note(fid, "output %s" % option if action == "output" else "%s %s" % [action, option.replace("_", " ")], err)
	return err


## Cancels one planned buy of the selected feature (sw-63wt.10). "" or why not.
func cancel_owner_buy(fid: int, index: int) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var err := room.client.cancel_owner_buy(fid, index)
	owner_note(fid, "planned buy cancelled", err)
	return err


func owner_note(fid: int, what: String, err: String) -> void:
	room._hud_note = err
	var name := String(room.client.feature(fid).get("name", "site"))
	room._note("%s: %s%s" % [name, what, "" if err.is_empty() else " - refused: " + err])
	room._queue_refresh()


## Moves a detachment's squads on the selected commander's hex into its
## army, until the army is full. "" or the first refusal.
func pick_up(detachment_id: int) -> String:
	if room._refused_in_playback():
		return WarRoom.PLANNING_ONLY_NOTE
	var cid := own_selected()
	if cid < 0:
		return "no commander selected"
	var err := ""
	var n := 0
	for det: Dictionary in room._obs().get("detachments", []):
		if int(det["id"]) == detachment_id:
			for q: Dictionary in det.get("squads", []):
				err = room.client.transfer_squad(int(q["id"]), cid)
				if not err.is_empty():
					break
				n += 1
	room._hud_note = err
	room._note("pick up: %s took %d squad%s%s" % [room.client.names.commander(cid), n, "" if n == 1 else "s", "" if err.is_empty() else " - stopped: " + err])
	room.contexts.sync(room._obs())
	room._queue_refresh()
	return err
