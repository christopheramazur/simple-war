class_name ScenarioCanvas
extends RefCounted
## A `scenario`'s objects while the map editor works on them (GDD 04 §4.9,
## O1Q6, sw-ll4.7): its zones and its sides, each with a deployment area, a
## facing and the squads it fields, and its victory settings. No UI: MapPainter
## draws it over the map and turns the mouse and form into these edits.
## Everything else the scenario says (ruleset, triggers) is kept as written.
##
## Positions are whole cells (metres). Saving writes the definition text in
## the layout the hand-written files use, through PackageEditor, so a
## scenario that would break the package is refused there.

const UNDO_MAX: int = 64
## Facings a side can take: name -> binary angle (east is 0).
const FACINGS: Dictionary = {"East": 0, "South": 16384, "West": 32768, "North": 49152}
const ZONE_DEFAULTS: Dictionary = {"radius": 10, "decay": 10, "threshold": 10, "buffer": 10, "vp": 1}
## The victory settings the form edits (Data Model 03 'victory'), with the
## value battle_rules uses when nothing says otherwise.
const VICTORY_DEFAULTS: Dictionary = {"turn_limit": 10, "primary": "influence", "score_target": 0, "annihilation": true, "withdrawal": true}
const VICTORY_PRIMARIES: PackedStringArray = ["influence", "value"]

var id: String = ""
var name: String = ""
## The battle map it is played on.
var map_id: String = ""
## [{"id", "x", "y", "radius", "decay", "threshold", "buffer", "vp", ...}].
var zones: Array[Dictionary] = []
## [{"player", "facing", "deploy": {"x", "y", "w", "h"}, "squads": [ids]}].
var sides: Array[Dictionary] = []
## Squads placed at their own cells (sw-bafi.15, U1Q31): [{"side" (player),
## "squad", "x", "y", "facing"?, "locked"?}]. Each is its squad's automatic
## place; the player may move it in deployment unless it is locked.
var placed: Array[Dictionary] = []
## The victory keys this scenario writes itself. Keys it inherits stay in
## `flat_victory` (what the template gives once flattened) and are not written.
var victory: Dictionary = {}
var flat_victory: Dictionary = {}
var dirty: bool = false
## Counts edits, so a view knows when to redraw.
var revision: int = 0

var _def: Dictionary = {}
var _undo: Array = []
var _redo: Array = []


## Opens a scenario from its definition ({"id", "kind", "values"}). Zones,
## sides and the map it does not write itself come from its parent
## (`t.values_of`).
static func open(t: TemplateTable, def: Dictionary) -> ScenarioCanvas:
	var c := ScenarioCanvas.new()
	c._def = def.duplicate(true)
	c.id = str(def.get("id", ""))
	var own: Dictionary = def.get("values", {})
	var flat: Dictionary = t.values_of(c.id) if t != null and t.has(c.id) else own
	c.name = str(flat.get("name", c.id))
	c.map_id = str(flat.get("map", ""))
	for z: Variant in flat.get("zones", []):
		if z is Dictionary:
			c.zones.append(_ints((z as Dictionary).duplicate(true)))
	for s: Variant in flat.get("sides", []):
		if s is Dictionary:
			c.sides.append(_side((s as Dictionary).duplicate(true)))
	for p: Variant in flat.get("placed", []):
		if p is Dictionary:
			c.placed.append(_ints((p as Dictionary).duplicate(true)))
	if own.get("victory") is Dictionary:
		c.victory = _ints((own["victory"] as Dictionary).duplicate(true))
	if flat.get("victory") is Dictionary:
		c.flat_victory = _ints((flat["victory"] as Dictionary).duplicate(true))
	return c


## A new scenario on a map of w x h cells: the rules of `base` (ruleset,
## turn length, victory), a deployment strip inside the left and right
## edges, and one zone in the middle. Its sides field no squads of their
## own: on the overworld the commanders bring them.
static func create(t: TemplateTable, new_id: String, map: String, w: int, h: int, base: String = "ow_field") -> ScenarioCanvas:
	var v: Dictionary = t.values_of(base).duplicate(true) if t != null and t.has(base) else {}
	for k: String in ["width", "height", "terrain_default", "terrain", "triggers", "zones", "sides"]:
		v.erase(k)
	v["name"] = new_id.capitalize()
	v["map"] = map
	var c := ScenarioCanvas.new()
	c._def = {"id": new_id, "kind": "scenario", "values": v}
	c.id = new_id
	c.name = v["name"]
	c.map_id = map
	c.victory = _ints((v.get("victory", {}) as Dictionary).duplicate(true)) if v.get("victory") is Dictionary else {}
	@warning_ignore("integer_division")
	var inset := clampi(w / 24, 1, 5)
	@warning_ignore("integer_division")
	var deep := clampi(w / 6, 2, 25)
	@warning_ignore("integer_division")
	var top := h * 15 / 100
	var tall := maxi(h - 2 * top, 1)
	c.sides = [
		{"player": 1, "facing": 0, "deploy": {"x": inset, "y": top, "w": deep, "h": tall}, "squads": []},
		{"player": 2, "facing": 32768, "deploy": {"x": w - inset - deep, "y": top, "w": deep, "h": tall}, "squads": []},
	]
	@warning_ignore("integer_division")
	c.zones = [{"id": "centre", "x": w / 2, "y": h / 2, "radius": clampi(mini(w, h) / 6, 2, 12), "decay": 10, "threshold": 10, "buffer": 10, "vp": 1}]
	c.dirty = true
	return c


func mark_saved() -> void:
	dirty = false


# --- undo ------------------------------------------------------------------------

## Starts an undo step: call once before the edits of one gesture.
func begin() -> void:
	_undo.append(_snapshot())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_snapshot())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_snapshot())
	_restore(_redo.pop_back())


func _snapshot() -> Array:
	return [zones.duplicate(true), sides.duplicate(true), name, victory.duplicate(true), placed.duplicate(true)]


func _restore(snap: Array) -> void:
	zones.assign((snap[0] as Array).duplicate(true))
	sides.assign((snap[1] as Array).duplicate(true))
	name = snap[2]
	victory = (snap[3] as Dictionary).duplicate(true)
	placed.assign((snap[4] as Array).duplicate(true))
	_touch()


func _touch() -> void:
	dirty = true
	revision += 1


# --- zones -------------------------------------------------------------------------

## Adds a zone at a cell, with an id nothing else in the scenario uses.
## Returns its index.
func add_zone(x: int, y: int) -> int:
	var n := zones.size() + 1
	var zid := "zone_%d" % n
	while zones.any(func(z: Dictionary) -> bool: return z["id"] == zid):
		n += 1
		zid = "zone_%d" % n
	var z := {"id": zid, "x": x, "y": y}
	z.merge(ZONE_DEFAULTS)
	zones.append(z)
	_touch()
	return zones.size() - 1


func move_zone(i: int, x: int, y: int) -> void:
	if i < 0 or i >= zones.size() or (zones[i]["x"] == x and zones[i]["y"] == y):
		return
	zones[i]["x"] = x
	zones[i]["y"] = y
	_touch()


## Sets one of a zone's values ("id" and "name" take text, no name leaving
## the zone without one; the rest are whole numbers). Returns "" or why not.
func set_zone(i: int, key: String, value: Variant) -> String:
	if i < 0 or i >= zones.size():
		return "no such zone"
	if key == "id":
		var text := str(value).strip_edges()
		if text.is_empty():
			return "a zone needs an id"
		for j in zones.size():
			if j != i and zones[j]["id"] == text:
				return "another zone is already called '%s'" % text
		value = text
	elif key == "name":
		value = str(value).strip_edges()
		if value == "":
			if zones[i].erase("name"):
				_touch()
			return ""
	else:
		value = int(value)
	if zones[i].get(key) != value:
		zones[i][key] = value
		_touch()
	return ""


func remove_zone(i: int) -> void:
	if i >= 0 and i < zones.size():
		zones.remove_at(i)
		_touch()


# --- sides -------------------------------------------------------------------------

## Adds a side for the lowest player number not yet used, with a small
## deployment area at a cell. Returns its index.
func add_side(x: int, y: int) -> int:
	var player := 1
	while sides.any(func(s: Dictionary) -> bool: return s["player"] == player):
		player += 1
	sides.append({"player": player, "facing": 0, "deploy": {"x": x, "y": y, "w": 12, "h": 20}, "squads": []})
	_touch()
	return sides.size() - 1


## Moves a side's deployment area so its top-left corner is at a cell.
func move_area(i: int, x: int, y: int) -> void:
	if i < 0 or i >= sides.size():
		return
	var d: Dictionary = sides[i]["deploy"]
	if d["x"] == x and d["y"] == y:
		return
	d["x"] = x
	d["y"] = y
	_touch()


func resize_area(i: int, w: int, h: int) -> void:
	if i < 0 or i >= sides.size():
		return
	var d: Dictionary = sides[i]["deploy"]
	w = maxi(w, 1)
	h = maxi(h, 1)
	if d["w"] == w and d["h"] == h:
		return
	d["w"] = w
	d["h"] = h
	_touch()


## Sets a side's "player" or "facing". Returns "" or why not.
func set_side(i: int, key: String, value: int) -> String:
	if i < 0 or i >= sides.size():
		return "no such side"
	if key == "player":
		if value < 1:
			return "players are numbered from 1"
		for j in sides.size():
			if j != i and sides[j]["player"] == value:
				return "player %d already has a side" % value
	if sides[i].get(key) != value:
		if key == "player":
			for p in placed:
				if int(p["side"]) == int(sides[i]["player"]):
					p["side"] = value
		sides[i][key] = value
		_touch()
	return ""


func remove_side(i: int) -> void:
	if i >= 0 and i < sides.size():
		var player := int(sides[i]["player"])
		sides.remove_at(i)
		for j in range(placed.size() - 1, -1, -1):
			if int(placed[j]["side"]) == player:
				placed.remove_at(j)
		_touch()


func add_squad(i: int, squad: String) -> void:
	if i >= 0 and i < sides.size() and not squad.is_empty():
		(sides[i]["squads"] as Array).append(squad)
		_touch()


## Takes a squad off a side; its placement goes with it.
func remove_squad(i: int, at: int) -> void:
	if i >= 0 and i < sides.size() and at >= 0 and at < (sides[i]["squads"] as Array).size():
		var squad: String = (sides[i]["squads"] as Array)[at]
		(sides[i]["squads"] as Array).remove_at(at)
		var k := placed_index(i, squad)
		if k >= 0:
			placed.remove_at(k)
		_touch()


# --- placed squads ---------------------------------------------------------------

## The index in `placed` of side `i`'s squad `squad`, or -1.
func placed_index(i: int, squad: String) -> int:
	if i < 0 or i >= sides.size():
		return -1
	var player := int(sides[i]["player"])
	for k in placed.size():
		if int(placed[k]["side"]) == player and str(placed[k]["squad"]) == squad:
			return k
	return -1


## The index in `placed` of the squad on a cell, or -1.
func placed_at(x: int, y: int) -> int:
	for k in placed.size():
		if int(placed[k]["x"]) == x and int(placed[k]["y"]) == y:
			return k
	return -1


## Puts side `i`'s squad `squad` on a cell of its deployment area, or moves
## its placement there. Returns "" or why not.
func place_squad(i: int, squad: String, x: int, y: int) -> String:
	if i < 0 or i >= sides.size():
		return "no such side"
	if not (sides[i]["squads"] as Array).has(squad):
		return "the side does not field %s: add it to the side first" % squad
	if not area_rect(i).has_point(Vector2i(x, y)):
		return "a placed squad stands inside its side's deployment area"
	var other := placed_at(x, y)
	if other >= 0 and other != placed_index(i, squad):
		return "another squad is placed on that cell"
	var k := placed_index(i, squad)
	if k < 0:
		placed.append({"side": int(sides[i]["player"]), "squad": squad, "x": x, "y": y})
	elif placed[k]["x"] != x or placed[k]["y"] != y:
		placed[k]["x"] = x
		placed[k]["y"] = y
	else:
		return ""
	_touch()
	return ""


## Moves a placed squad to a cell, kept inside its side's area. Returns ""
## or why not (another squad is on that cell).
func move_placed(k: int, x: int, y: int) -> String:
	if k < 0 or k >= placed.size():
		return "no such placed squad"
	var r := area_rect(side_index_of(int(placed[k]["side"])))
	var at := Vector2i(clampi(x, r.position.x, r.end.x - 1), clampi(y, r.position.y, r.end.y - 1))
	var other := placed_at(at.x, at.y)
	if other >= 0 and other != k:
		return "another squad is placed on that cell"
	if placed[k]["x"] != at.x or placed[k]["y"] != at.y:
		placed[k]["x"] = at.x
		placed[k]["y"] = at.y
		_touch()
	return ""


## Takes a placed squad back to its automatic place.
func unplace(k: int) -> void:
	if k >= 0 and k < placed.size():
		placed.remove_at(k)
		_touch()


func set_placed_locked(k: int, locked: bool) -> void:
	if k >= 0 and k < placed.size() and bool(placed[k].get("locked", false)) != locked:
		placed[k]["locked"] = locked
		_touch()


## The index of the side whose player is `player`, or -1.
func side_index_of(player: int) -> int:
	for i in sides.size():
		if int(sides[i]["player"]) == player:
			return i
	return -1


## The cell of side `i`'s area nearest its middle that no placed squad is on
## (the spot "Place" uses), or (-1, -1) if the area is full.
func free_cell(i: int) -> Vector2i:
	if i < 0 or i >= sides.size():
		return Vector2i(-1, -1)
	var r := area_rect(i)
	var mid := Vector2(r.position) + Vector2(r.size) / 2.0 - Vector2(0.5, 0.5)
	var best := Vector2i(-1, -1)
	var best_d := INF
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var d := Vector2(x, y).distance_squared_to(mid)
			if d < best_d and placed_at(x, y) < 0:
				best = Vector2i(x, y)
				best_d = d
	return best


## Repeats a zone or a side on the mirrored side of a battle map (GDD 04 §4.9,
## sw-dn5a): a copy at the cell or area that `mirror` (MapCanvas.Mirror) maps
## it to, with players 1 and 2 swapped, a side's facing turned the same way,
## and a side's squads copied. The copy is written as its own object, like
## terrain painted with a mirror; moving one later does not move the other.
## Four ways and half turn both map to the half-turn partner. Returns "" or
## why not; the copy is the last zone or side.
func repeat_on_mirror(kind: String, index: int, mirror: int, w: int, h: int) -> String:
	if mirror == MapCanvas.Mirror.NONE:
		return "the map has no mirror: pick one in the map's settings first"
	var flips := mirror_flips(mirror)
	if kind == "zone":
		if index < 0 or index >= zones.size():
			return "no such zone"
		var z: Dictionary = zones[index].duplicate(true)
		var at := mirror_point(int(z["x"]), int(z["y"]), w, h, mirror)
		if zones.any(func(o: Dictionary) -> bool: return int(o["x"]) == at.x and int(o["y"]) == at.y):
			return "a zone is already there"
		z["x"] = at.x
		z["y"] = at.y
		z["id"] = _free_id(str(z["id"]) + "_mirror", zones)
		z.erase("name")  # its own to give: two of one name could not be told apart
		zones.append(z)
		_touch()
		return ""
	if kind == "side":
		if index < 0 or index >= sides.size():
			return "no such side"
		var s: Dictionary = sides[index].duplicate(true)
		var player := int(s["player"])
		if player != 1 and player != 2:
			return "only players 1 and 2 have a mirror side"
		var partner := 3 - player
		if sides.any(func(o: Dictionary) -> bool: return int(o["player"]) == partner):
			return "player %d already has a side" % partner
		var r := area_rect(index)
		var at := mirror_rect(r, w, h, mirror)
		s["player"] = partner
		s["facing"] = mirror_facing(int(s["facing"]), mirror)
		s["deploy"] = {"x": at.position.x, "y": at.position.y, "w": at.size.x, "h": at.size.y}
		sides.append(s)
		_touch()
		return ""
	return "only a zone or a side repeats on the mirror"


## Which axes a mirror flips: (1, 0) left and right, (0, 1) top and bottom,
## (1, 1) for four ways and half turn, (0, 0) for none.
static func mirror_flips(mirror: int) -> Vector2i:
	match mirror:
		MapCanvas.Mirror.LEFT_RIGHT:
			return Vector2i(1, 0)
		MapCanvas.Mirror.TOP_BOTTOM:
			return Vector2i(0, 1)
		MapCanvas.Mirror.FOUR, MapCanvas.Mirror.TURN:
			return Vector2i(1, 1)
	return Vector2i.ZERO


## The cell a cell is mirrored to on a w x h map.
static func mirror_point(x: int, y: int, w: int, h: int, mirror: int) -> Vector2i:
	var f := mirror_flips(mirror)
	return Vector2i(w - 1 - x if f.x == 1 else x, h - 1 - y if f.y == 1 else y)


## The area a deployment area of the same size is mirrored to (it keeps its
## size, so its far edge lands where the mirror of its near edge is).
static func mirror_rect(r: Rect2i, w: int, h: int, mirror: int) -> Rect2i:
	var f := mirror_flips(mirror)
	var x := w - r.position.x - r.size.x if f.x == 1 else r.position.x
	var y := h - r.position.y - r.size.y if f.y == 1 else r.position.y
	return Rect2i(x, y, r.size.x, r.size.y)


## A facing (binary angle, east 0, south 16384) turned by the mirror: a left
## and right mirror turns it about the vertical axis (angle to 32768 - a), a
## top and bottom mirror negates it, and a half turn adds 32768.
static func mirror_facing(facing: int, mirror: int) -> int:
	var f := mirror_flips(mirror)
	var a := facing
	if f.x == 1:
		a = 32768 - a
	if f.y == 1:
		a = -a
	return a & 65535


## `base` with a number added if another entry already uses it.
static func _free_id(base: String, entries: Array[Dictionary]) -> String:
	var zid := base
	var n := 2
	while entries.any(func(o: Dictionary) -> bool: return o["id"] == zid):
		zid = "%s_%d" % [base, n]
		n += 1
	return zid


## What the victory setting `key` is now: the scenario's own value, else the
## one its template gives, else the default.
func victory_value(key: String) -> Variant:
	if victory.has(key):
		return victory[key]
	return flat_victory.get(key, VICTORY_DEFAULTS.get(key))


## Writes one victory setting of the scenario itself (turn limit, primary
## score, score target, annihilation, withdrawal). Returns "" or why not.
func set_victory(key: String, value: Variant) -> String:
	match key:
		"turn_limit":
			value = int(value)
			if value < 1:
				return "the turn limit is at least 1"
		"primary":
			value = str(value)
			if not VICTORY_PRIMARIES.has(value):
				return "the primary score is influence or value"
		"score_target":
			value = int(value)
			if value < 0:
				return "the score target is 0 or more (0 is none)"
		"annihilation", "withdrawal":
			value = bool(value)
		_:
			return "no victory setting '%s'" % key
	if not victory.has(key) or victory[key] != value:
		victory[key] = value
		_touch()
	return ""


func area_rect(i: int) -> Rect2i:
	var d: Dictionary = sides[i]["deploy"]
	return Rect2i(d["x"], d["y"], d["w"], d["h"])


## What is at a cell: {"kind": "zone" | "side", "index"}, or {}. A zone wins
## over an area under it; among zones, the one whose centre is nearest.
func object_at(x: int, y: int) -> Dictionary:
	var k := placed_at(x, y)
	if k >= 0:
		return {"kind": "placed", "index": k}
	var best := -1
	var best_d := 0
	for i in zones.size():
		var dx: int = x - int(zones[i]["x"])
		var dy: int = y - int(zones[i]["y"])
		var d := dx * dx + dy * dy
		var r := maxi(int(zones[i]["radius"]), 1)
		if d <= r * r and (best < 0 or d < best_d):
			best = i
			best_d = d
	if best >= 0:
		return {"kind": "zone", "index": best}
	for i in range(sides.size() - 1, -1, -1):
		if area_rect(i).has_point(Vector2i(x, y)):
			return {"kind": "side", "index": i}
	return {}


## What does not fit a map of w x h cells: zones centred off it, deployment
## areas not wholly inside it, and placed squads outside their side's area or
## on a cell another one holds. Empty if all is well.
func problems(w: int, h: int) -> PackedStringArray:
	var out := PackedStringArray()
	for z in zones:
		if int(z["x"]) < 0 or int(z["y"]) < 0 or int(z["x"]) >= w or int(z["y"]) >= h:
			out.append("scenario '%s': zone '%s' is off the map (%d x %d)" % [id, z["id"], w, h])
	for i in sides.size():
		var r := area_rect(i)
		if r.position.x < 0 or r.position.y < 0 or r.size.x < 1 or r.size.y < 1 or r.end.x > w or r.end.y > h:
			out.append("scenario '%s': player %d's deployment area is not inside the map (%d x %d)" % [id, int(sides[i]["player"]), w, h])
	var cells := {}
	for p in placed:
		var at := "%d,%d" % [int(p["x"]), int(p["y"])]
		var i := side_index_of(int(p["side"]))
		if i < 0:
			out.append("scenario '%s': placed squad '%s' has no side of player %d" % [id, p["squad"], int(p["side"])])
		elif not area_rect(i).has_point(Vector2i(int(p["x"]), int(p["y"]))):
			out.append("scenario '%s': placed squad '%s' is outside its side's deployment area" % [id, p["squad"]])
		if cells.has(at):
			out.append("scenario '%s': two placed squads on cell %s" % [id, at])
		cells[at] = true
	return out


# --- writing -----------------------------------------------------------------------

## The scenario's own values with the edited objects in them.
func values() -> Dictionary:
	var v: Dictionary = (_def.get("values", {}) as Dictionary).duplicate(true)
	v["name"] = name
	v["map"] = map_id
	v["zones"] = zones.duplicate(true)
	v["sides"] = sides.duplicate(true)
	if not placed.is_empty() or v.has("placed"):
		v["placed"] = placed.duplicate(true)
	if not victory.is_empty() or v.has("victory"):
		v["victory"] = victory.duplicate(true)
	return v


## The definition as text, laid out as the hand-written files are: one
## zone and one side per line.
func definition_text() -> String:
	var head := PackedStringArray()
	for k: String in _def:
		if k != "values":
			head.append("%s: %s" % [JSON.stringify(k), MapCanvas._json(_def[k])])
	var v := values()
	var lines := PackedStringArray()
	for k: String in v:
		match k:
			"zones":
				lines.append(_block("zones", zones.map(func(z: Dictionary) -> String: return MapCanvas._json(z))))
			"sides":
				lines.append(_block("sides", sides.map(func(s: Dictionary) -> String: return MapCanvas._json(s))))
			"placed":
				lines.append(_block("placed", placed.map(func(p: Dictionary) -> String: return MapCanvas._json(p))))
			_:
				lines.append("\t\t\t%s: %s" % [JSON.stringify(k), MapCanvas._json(v[k])])
	return "{" + ", ".join(head) + ", \"values\": {\n" + ",\n".join(lines) + "}}"


static func _block(key: String, entries: Array) -> String:
	if entries.is_empty():
		return "\t\t\t\"%s\": []" % key
	var rows := PackedStringArray()
	for e: String in entries:
		rows.append("\t\t\t\t" + e)
	return "\t\t\t\"%s\": [\n%s\n\t\t\t]" % [key, ",\n".join(rows)]


## JSON numbers arrive as floats: positions and sizes are whole cells.
static func _ints(d: Dictionary) -> Dictionary:
	for k: Variant in d:
		if d[k] is float:
			d[k] = int(d[k])
	return d


static func _side(s: Dictionary) -> Dictionary:
	_ints(s)
	s["deploy"] = _ints((s.get("deploy", {"x": 0, "y": 0, "w": 1, "h": 1}) as Dictionary).duplicate())
	var squads := []
	for q: Variant in s.get("squads", []):
		squads.append(str(q))
	s["squads"] = squads
	return s
