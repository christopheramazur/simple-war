class_name WarRoomCamera
extends RefCounted
## What moves the war room's cameras (GDD 08 §8.3): the wheel, held keys, and
## the player's forces while a turn plays out, which the map keeps in view. It
## holds no camera: the overworld's is ContextView.hex_camera over
## ViewContexts.camera_plot, a battle's is ViewContexts.zoom and battle_centre.

## How far from the edge of the open part of the view a walking force is kept,
## in hexes.
const EDGE_HEXES: float = 1.5

var room: WarRoom
## The player moved the map while the turn plays out: it is theirs until the
## next turn.
var _let_go: bool = false


func _init(r: WarRoom) -> void:
	room = r


## Held pan keys move the camera of whatever is in focus.
func bind_keys(keys: GuideKeys) -> void:
	var pan := KeyPan.new(keys, func() -> bool: return room.input.keys_free() and not room.input.nudging())
	pan.panned.connect(func(by: Vector2) -> void: room._main.pan_camera(by))
	room.add_child(pan, false, Node.INTERNAL_MODE_FRONT)  # a helper: the windows stay the last child


## The wheel over the main view: the overworld zooms about the cursor. (A
## battle's zoom is ContextView.zoom_camera's.)
func on_zoomed(factor: float, at: Vector2) -> void:
	var before := room.contexts.zoom
	room.contexts.zoom_by(factor)
	if room.contexts.focus == ViewContexts.OVERWORLD and room.contexts.zoom != before:
		room._main.hex_camera.zoom_about(at, room.contexts.zoom)


## What the map shows moved, by the player's hand or on its own.
func on_map_moved(by_hand: bool) -> void:
	_let_go = _let_go or by_hand
	room._minimap.set_view(room._main.hex_camera.grid_rect())


## Selects a commander and brings it into view.
func show_commander(cid: int) -> void:
	var on_map := room.contexts.focus == ViewContexts.OVERWORLD
	room.contexts.select_commander(cid)
	if on_map:
		bring_in(room.contexts.commander_plot(cid))


## Goes where something happened: its battle while that lasts, else its hex,
## which it selects.
func go_to(eid: int, p: int) -> void:
	room.feed.seen(eid, p)
	if room.contexts.battles().has(eid):
		room.contexts.focus_battle(eid)
	elif p >= 0:
		if room.contexts.focus != ViewContexts.OVERWORLD:
			room.contexts.exit()
			room.contexts.look_at(p)
		room.contexts.select_hex(p)
		bring_in(p)


## Brings hex `p` into the open part of the map; the camera goes no further than
## that takes.
func bring_in(p: int) -> void:
	var cam := room._main.hex_camera
	if p >= 0 and cam.width > 0:
		cam.keep_in(Rect2(cam.world(p), Vector2.ZERO), _inside())
		on_map_moved(false)


## The open part of the map, less a margin of EDGE_HEXES.
func _inside() -> Rect2:
	var open := room._main.free_rect()
	return open.grow(-minf(EDGE_HEXES * HexCamera.HEX_SIZE * room._main.hex_camera.zoom, minf(open.size.x, open.size.y) * 0.4))


## A turn starts to play out.
func start_turn() -> void:
	_let_go = false


## Keeps the player's walking forces in the open part of the view while a turn
## plays out: all of them if they fit, else the one followed or selected, else
## the first.
func follow_walkers() -> void:
	if _let_go or (room.use_settings and not bool(GameSettings.value("follow_moves"))):
		return
	var cam := room._main.hex_camera
	var spots := {}
	var box := Rect2()
	for w: Dictionary in room.playback.walkers():
		if not room.client.view.full(int(w["record"]["player"])):
			continue
		var at := cam.world(int(w["from"])).lerp(cam.world(int(w["to"])), float(w["part"]))
		box = Rect2(at, Vector2.ZERO) if spots.is_empty() else box.expand(at)
		spots["%s%d" % [w["kind"], int(w["record"]["id"])]] = at
	if spots.is_empty():
		return
	var inside := _inside()
	if box.size.x * cam.zoom > inside.size.x or box.size.y * cam.zoom > inside.size.y:
		var one: Vector2 = spots.values()[0]
		for cid: int in [room.contexts.selected, room.contexts.followed]:
			one = spots.get("commander%d" % cid, one)
		box = Rect2(one, Vector2.ZERO)
	cam.keep_in(box, inside)
	room._minimap.set_view(cam.grid_rect())
