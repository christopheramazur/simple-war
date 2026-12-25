class_name WarRoomDrafts
extends RefCounted
## What planning draws on the overworld before anything is ordered: how far
## the selected force gets this turn, the way to the hovered hex with its
## cost, and the sites the turn as planned will take. Asks the client and
## keeps nothing; the map draws the answer (ContextView.show_overworld,
## `extra`).

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


func extra() -> Dictionary:
	if not room.client.is_planning():
		return {}
	var did := room.orders.own_detachment()
	if did >= 0:
		var got := _caravan(did)
		got["takes"] = takes()
		return got
	var cid := room.orders.own_selected()
	if cid < 0:
		return {"takes": takes()}
	var out := _commander(cid)
	out["takes"] = takes(cid, out["preview"]) if out.has("preview") else takes()
	return out


## The selected commander's planned route.
func route_of(cid: int) -> PackedInt64Array:
	return (room._obs().get("routes", {}) as Dictionary).get(cid, PackedInt64Array())


## What the player's commanders will take this turn as planned, commander
## `cid` along `route` instead of its own: feature ID -> sure
## (OverworldOutlook.takes).
func takes(cid: int = -1, route: PackedInt64Array = PackedInt64Array()) -> Dictionary:
	var out := {}
	for cmd: Dictionary in room._obs().get("commanders", []):
		if int(cmd["player"]) != room.client.player:
			continue
		var id := int(cmd["id"])
		var got := room.client.route_takes(id, route if id == cid else route_of(id))
		for fid: int in got:
			out[fid] = bool(got[fid]) or bool(out.get(fid, false))
	return out


func _commander(cid: int) -> Dictionary:
	var reach := room.client.reach(cid)
	var out := {"reach": reach.get("reach", {}), "budget": reach.get("budget", 0), "spent": reach.get("spent", 0)}
	var here := int(room.client.own_commander(cid).get("plot", -1))
	if _hovering(here) and not (out["reach"] as Dictionary).is_empty():
		var via := route_of(cid) if room.input.route_via_held() else PackedInt64Array()
		_preview(out, here, room.client.path(cid, room._hover_plot, via))
		out["preview_takes"] = room.client.route_takes(cid, out["preview"]).values().count(true)
	return out


func _caravan(did: int) -> Dictionary:
	var reach := room.client.convoy_reach(did)
	var out := {"reach": reach.get("reach", {}), "budget": reach.get("budget", 0), "spent": 0}
	var here := int(room.client.own_detachment(did).get("plot", -1))
	if _hovering(here) and not reach.is_empty():
		var via := room.orders.convoy_route_of(did) if room.input.route_via_held() else PackedInt64Array()
		_preview(out, here, room.client.convoy_path(did, room._hover_plot, via))
	return out


func _hovering(here: int) -> bool:
	return room._hover_plot >= 0 and room._hover_plot != here


func _preview(out: Dictionary, from: int, path: PackedInt64Array) -> void:
	out["preview"] = path
	out["preview_to"] = room._hover_plot
	out["preview_from"] = from
	out["preview_cost"] = _cost(path)


## The movement cost of walking a path, as the player knows the map.
func _cost(path: PackedInt64Array) -> int:
	var costs := room.client.known_costs()
	var total := 0
	for p in path:
		total += maxi(costs[p], 0)
	return total
