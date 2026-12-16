class_name OverworldCanvas
extends RefCounted
## The map painter's model for an `overworld_map` (GDD 04 §4.9, sw-96x): the
## passes of Data Model §3.3 as something to paint. No UI.
##
## What the editor holds:
## - `fills`: the features every hex starts with (the `fill` passes).
## - `ground`: one painted feature per hex on top of that, or -1 (the `rect`
##   and `line` passes load into it, a line as the hexes it covers).
## - `paths`: a second painted layer, for features whose layer is `path`
##   (a road over forest). Painting a path on an impassable hex (a lake) is
##   refused; painting an impassable feature clears the path on its hex.
## - `objects`: the `place` passes, and any owned rect or line hex: a feature
##   on a hex, with an owner, and optionally `at`, its layout point in the hex
##   (Hex.point_in_hex; drawing only, see OverworldRules.layout_at).
## - `starts`: each player's starting commanders.
## Saved as fills, then painted ground as merged rectangles, then painted
## paths as merged rectangles, then objects, then any pass the editor can't
## edit (a `scatter`) kept as written, then starts. On a `mirror` map the
## author makes one half: `partner` is the hex the generator repeats a thing
## on, with players 1 and 2 swapped, and a layout point is turned half way
## round (`partner_point`).

const UNDO_MAX := 64
## Passed as a feature to paint, rect, line or fill: -1 clears the hex's
## ground, CLEAR_PATH its path (the painter erases the layer it paints).
const CLEAR_PATH := -2

var id: String = ""
var name: String = ""
var width: int = 0
var height: int = 0
var mirror: bool = false
var features: PackedStringArray = PackedStringArray()
var fills: PackedStringArray = PackedStringArray()
## Indices into `features`, per hex (row * width + col); -1 is nothing.
var ground: PackedInt32Array = PackedInt32Array()
## The path layer, the same indexing as `ground`.
var paths: PackedInt32Array = PackedInt32Array()
## [{"feature": String, "col", "row", "owner", "at" (Vector2i, optional)}]
## in file order.
var objects: Array[Dictionary] = []
## [{"player", "commander", "col", "row"}] in file order.
var starts: Array[Dictionary] = []
var dirty: bool = false
## Goes up with every change, so a view knows when to redraw.
var revision: int = 0
## What loading changed or could not show.
var notes: PackedStringArray = PackedStringArray()

var _t: TemplateTable
var _def: Dictionary = {}
var _extra: Array[Dictionary] = []
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []


## Opens an existing overworld map. `def` is its definition as written (so
## fields this editor doesn't know are kept on save).
static func open(t: TemplateTable, def: Dictionary) -> OverworldCanvas:
	var c := OverworldCanvas.new()
	c._t = t
	c._def = def.duplicate(true)
	c.id = str(def.get("id", ""))
	c._list_features()
	var v := t.values_of(c.id)
	c.name = str(v.get("name", c.id))
	c.width = int(v["width"])
	c.height = int(v["height"])
	c.mirror = bool(v.get("mirror", false))
	c._clear()
	var overlap := false
	for p: Dictionary in v.get("passes", []):
		var f := c.features.find(str(p.get("feature", "")))
		match str(p.get("op", "")):
			"fill":
				c.fills.append(str(p["feature"]))
			"rect":
				for row in range(int(p["row"]), mini(int(p["row"]) + int(p.get("h", 1)), c.height)):
					for col in range(int(p["col"]), mini(int(p["col"]) + int(p.get("w", 1)), c.width)):
						overlap = c._load_ground(col, row, f, p) or overlap
			"line":
				var a := Hex.plot(int(p["col"]), int(p["row"]), c.width)
				var b := Hex.plot(int(p["to_col"]), int(p["to_row"]), c.width)
				for plot in Hex.line(a, b, c.width, c.height):
					if plot >= 0:
						overlap = c._load_ground(plot % c.width, plot / c.width, f, p) or overlap
			"place":
				var o := {"feature": str(p["feature"]), "col": int(p["col"]), "row": int(p["row"]), "owner": int(p.get("owner", 0))}
				if p.has("at"):
					var pt: Variant = Hex.point_from(p["at"])
					if pt == null:
						c.notes.append("A layout point outside its hex is dropped (%s at %d, %d)." % [o["feature"], o["col"], o["row"]])
					else:
						o["at"] = pt
				c.objects.append(o)
			_:
				c._extra.append(p.duplicate(true))
	if overlap:
		c.notes.append("Some rect or line passes overlap; the editor keeps the last feature painted on a hex.")
	for i in c.ground.size():
		if c.paths[i] >= 0 and c._impassable(c.ground[i]):
			c.notes.append("A road over an impassable hex is kept as written (the editor won't paint one).")
			break
	if not c._extra.is_empty():
		c.notes.append("Scatter passes are kept as written and saved after the painted hexes.")
	for s: Dictionary in v.get("starts", []):
		c.starts.append({"player": int(s["player"]), "commander": str(s["commander"]), "col": int(s["col"]), "row": int(s["row"])})
	return c


## A new, empty map filled with one feature. Not in the package until saved.
static func create(t: TemplateTable, map_id: String, w: int, h: int, base_feature: String) -> OverworldCanvas:
	var c := OverworldCanvas.new()
	c._t = t
	c._def = {"id": map_id, "kind": "overworld_map", "values": {}}
	c.id = map_id
	c.name = map_id.capitalize()
	c._list_features()
	c.width = w
	c.height = h
	c.fills.append(base_feature)
	c._clear()
	c.dirty = true
	return c


func set_templates(t: TemplateTable) -> void:
	_t = t
	revision += 1


func mark_saved() -> void:
	dirty = false
	revision += 1


## A map-wide value as it will be saved (`elimination`, `mirror`, ...), or
## `default` when the map doesn't set it.
func value(key: String, default: Variant = null) -> Variant:
	if key == "name":
		return name
	if key == "mirror":
		return mirror
	return (_def.get("values", {}) as Dictionary).get(key, _t.values_of(id).get(key, default) if _t != null and _t.has(id) else default)


## Sets a map-wide value (`name`, `mirror`, `elimination`, ...); one undo
## step is the caller's `begin`. Kept in the saved text with the rest.
func set_value(key: String, v: Variant) -> void:
	if key == "name":
		name = str(v)
	else:
		if not _def.has("values"):
			_def["values"] = {}
		_def["values"][key] = v
		if key == "mirror":
			mirror = bool(v)
	_changed()


func in_bounds(col: int, row: int) -> bool:
	return col >= 0 and row >= 0 and col < width and row < height


## The hex the generator repeats a hex on (a half turn), or the hex itself
## when the map isn't a mirror map.
func partner(col: int, row: int) -> Vector2i:
	if not mirror:
		return Vector2i(col, row)
	return Vector2i(width - 1 - col, height - 1 - row)


## The feature index painted on a hex, or -1.
func ground_at(col: int, row: int) -> int:
	return ground[row * width + col] if in_bounds(col, row) else -1


## The path feature painted on a hex, or -1.
func path_at(col: int, row: int) -> int:
	return paths[row * width + col] if in_bounds(col, row) else -1


## Whether feature f is a path (its layer is `path`), so it paints the path
## layer rather than the ground.
func is_path(f: int) -> bool:
	return f >= 0 and _t != null and str(_t.values_of(features[f]).get("layer", "ground")) == "path"


## Why feature f can't be painted on a hex, or "" if it can: a path needs
## passable ground under it.
func refusal(col: int, row: int, f: int) -> String:
	if is_path(f) and in_bounds(col, row) and _impassable(ground[row * width + col]):
		return "a %s can't cross %s" % [features[f], features[ground[row * width + col]]]
	return ""


## Every feature a hex shows, in drawing order: its fills, its painted
## feature, its path, then the objects on it.
func features_at(col: int, row: int) -> PackedStringArray:
	var out := PackedStringArray(fills)
	var g := ground_at(col, row)
	if g >= 0:
		out.append(features[g])
	var pa := path_at(col, row)
	if pa >= 0:
		out.append(features[pa])
	for o in objects:
		if o["col"] == col and o["row"] == row:
			out.append(o["feature"])
	return out


## The neighbour hexes that a hex's painted feature joins: the same feature,
## or one its `connects` lists (a road or wall piece draws toward them).
## Drawing only, like ConnectShape. Empty if the feature has no `connects`.
func joined_neighbours(col: int, row: int) -> Array[Vector2i]:
	return _joined(ground, col, row, false)


## The same for the path layer: the road hexes beside this one that it joins
## (roads always join roads, with or without `connects`).
func joined_path_neighbours(col: int, row: int) -> Array[Vector2i]:
	return _joined(paths, col, row, true)


## The sides (0..5, Hex.DIRS order) on which a hex's path joins a neighbour.
func path_sides(col: int, row: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var here := Hex.axial_of(Hex.plot(col, row, width), width)
	for n in joined_path_neighbours(col, row):
		var k := Hex.DIRS.find(Hex.axial_of(Hex.plot(n.x, n.y, width), width) - here)
		if k >= 0:
			out.append(k)
	out.sort()
	return out


# --- painting ----------------------------------------------------------------

## Call once before each stroke or edit: everything until the next `begin`
## is one undo step.
func begin() -> void:
	_undo.append(_snapshot())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()


## Paints a feature on a hex and every hex within `radius` of it (-1 clears
## the hex's ground, CLEAR_PATH its path). On a mirror map the view paints the `partner` too.
func paint(col: int, row: int, feature: int, radius: int = 0) -> void:
	if not in_bounds(col, row):
		return
	for plot in Hex.within(Hex.plot(col, row, width), radius, width, height):
		_put(plot % width, plot / width, feature)
	_changed()


func rect(col0: int, row0: int, col1: int, row1: int, feature: int) -> void:
	for row in range(maxi(mini(row0, row1), 0), mini(maxi(row0, row1), height - 1) + 1):
		for col in range(maxi(mini(col0, col1), 0), mini(maxi(col0, col1), width - 1) + 1):
			_put(col, row, feature)
	_changed()


## A hex line between two hexes.
func line(col0: int, row0: int, col1: int, row1: int, feature: int) -> void:
	if not in_bounds(col0, row0) or not in_bounds(col1, row1):
		return
	for plot in Hex.line(Hex.plot(col0, row0, width), Hex.plot(col1, row1, width), width, height):
		if plot >= 0:
			_put(plot % width, plot / width, feature)
	_changed()


## Fills the hexes joined to this one that hold the same painted feature (in
## the ground or the path layer, as the feature's layer says).
func fill(col: int, row: int, feature: int) -> void:
	if not in_bounds(col, row):
		return
	var on_path := feature == CLEAR_PATH or is_path(feature)
	var old := path_at(col, row) if on_path else ground_at(col, row)
	if old == feature:
		return
	var seen := PackedByteArray()
	seen.resize(width * height)
	var todo: Array[int] = [Hex.plot(col, row, width)]
	while not todo.is_empty():
		var p: int = todo.pop_back()
		if seen[p] != 0:
			continue
		seen[p] = 1
		var now := paths[p] if on_path else ground[p]
		if now != old or (on_path and not refusal(p % width, p / width, feature).is_empty()):
			continue
		_put(p % width, p / width, feature)
		for n in Hex.neighbours(p, width, height):
			todo.append(n)
	_changed()


## Changes the map's size, keeping the top-left corner. Objects and starts
## that fall off it are dropped.
func resize(w: int, h: int) -> void:
	var g := _resized(ground, w, h)
	paths = _resized(paths, w, h)
	width = w
	height = h
	ground = g
	objects = objects.filter(func(o: Dictionary) -> bool: return in_bounds(o["col"], o["row"]))
	starts = starts.filter(func(s: Dictionary) -> bool: return in_bounds(s["col"], s["row"]))
	_changed()


# --- objects -----------------------------------------------------------------

## Places a feature with an owner on a hex. Returns why not, or "". A hex
## holds one of each feature, so placing it again changes its owner.
func place(feature: String, col: int, row: int, owner: int = 0) -> String:
	if not in_bounds(col, row):
		return "off the map"
	if not features.has(feature):
		return "unknown feature '%s'" % feature
	var at := object_at(col, row, feature)
	if at >= 0:
		objects[at]["owner"] = owner
	else:
		objects.append({"feature": feature, "col": col, "row": row, "owner": owner})
	_changed()
	return ""


## Index of the object on a hex, of this feature if one is given, else the
## topmost (last placed). -1 for none.
func object_at(col: int, row: int, feature: String = "") -> int:
	for i in range(objects.size() - 1, -1, -1):
		var o := objects[i]
		if o["col"] == col and o["row"] == row and (feature.is_empty() or o["feature"] == feature):
			return i
	return -1


func set_owner(index: int, owner: int) -> void:
	objects[index]["owner"] = owner
	_changed()


## Moves an object to another hex. Its layout point is hex-relative, so a
## move drops it (the object takes its layout slot again).
func move_object(index: int, col: int, row: int) -> String:
	if not in_bounds(col, row):
		return "off the map"
	var dup := object_at(col, row, objects[index]["feature"])
	if dup >= 0 and dup != index:
		return "that hex already has one"
	objects[index]["col"] = col
	objects[index]["row"] = row
	objects[index].erase("at")
	_changed()
	return ""


## Sets an object's layout point in its hex. Returns why not, or "".
func set_at(index: int, pt: Vector2i) -> String:
	if not Hex.point_in_hex(pt):
		return "outside the hex"
	objects[index]["at"] = pt
	_changed()
	return ""


## Drops an object's layout point, so it stands in its layout slot again.
func clear_at(index: int) -> void:
	if objects[index].has("at"):
		objects[index].erase("at")
		_changed()


## The half turn of a layout point: where the partner hex's object stands.
## The rotation is point-symmetric, so the point is negated (test_overworld_canvas
## checks this against the skirmish mirror map's hex centres).
func partner_point(pt: Vector2i) -> Vector2i:
	return -pt


func remove_object(index: int) -> void:
	objects.remove_at(index)
	_changed()


func add_start(player: int, commander: String, col: int, row: int) -> String:
	if not in_bounds(col, row):
		return "off the map"
	starts.append({"player": player, "commander": commander, "col": col, "row": row})
	_changed()
	return ""


## Index of the first start on a hex, or -1.
func start_at(col: int, row: int) -> int:
	for i in starts.size():
		if starts[i]["col"] == col and starts[i]["row"] == row:
			return i
	return -1


func move_start(index: int, col: int, row: int) -> String:
	if not in_bounds(col, row):
		return "off the map"
	starts[index]["col"] = col
	starts[index]["row"] = row
	_changed()
	return ""


## Changes a start's player and commander.
func set_start(index: int, player: int, commander: String) -> void:
	starts[index]["player"] = player
	starts[index]["commander"] = commander
	_changed()


func remove_start(index: int) -> void:
	starts.remove_at(index)
	_changed()


## What a mirror map's generator adds from the hand-made half: the partner
## of every object and start, players 1 and 2 swapped. For drawing the other
## half as ghosts. Empty lists on a map that doesn't mirror.
func ghosts() -> Dictionary:
	var out := {"objects": [], "starts": []}
	if not mirror:
		return out
	for o in objects:
		var p := partner(o["col"], o["row"])
		var g := {"feature": o["feature"], "col": p.x, "row": p.y, "owner": OverworldRules.mirror_player(o["owner"])}
		if o.has("at"):
			g["at"] = partner_point(o["at"])
		out["objects"].append(g)
	for s in starts:
		var p := partner(s["col"], s["row"])
		out["starts"].append({"player": OverworldRules.mirror_player(s["player"]), "commander": s["commander"], "col": p.x, "row": p.y})
	return out


# --- undo --------------------------------------------------------------------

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


# --- saving ------------------------------------------------------------------

## The map's pass list: fills, painted hexes merged into rectangles in row
## order, painted paths the same way, objects, then the passes the editor
## keeps as written.
func passes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in fills:
		out.append({"op": "fill", "feature": f})
	_rect_passes(ground, out)
	_rect_passes(paths, out)
	for o in objects:
		var p := {"op": "place", "feature": o["feature"], "col": o["col"], "row": o["row"]}
		if o["owner"] != 0:
			p["owner"] = o["owner"]
		if o.has("at"):
			p["at"] = [o["at"].x, o["at"].y]
		out.append(p)
	out.append_array(_extra)
	return out


## The template's definition text, laid out like the hand-written data files
## (one pass per line), ready for PackageEditor.replace or add.
func definition_text() -> String:
	var head := PackedStringArray()
	for k: String in _def:
		if k != "values":
			head.append("%s: %s" % [JSON.stringify(k), MapCanvas._json(_def[k])])
	var v: Dictionary = _def.get("values", {})
	var text := "{" + ", ".join(head) + ", \"values\": {\n"
	text += "\t\t\t\"name\": %s,\n" % MapCanvas._json(name)
	text += "\t\t\t\"width\": %d, \"height\": %d,\n" % [width, height]
	for k: String in v:
		if not k in ["name", "width", "height", "passes", "starts"]:
			text += "\t\t\t%s: %s,\n" % [JSON.stringify(k), MapCanvas._json(v[k])]
	var entries := PackedStringArray()
	for e in passes():
		entries.append("\t\t\t\t" + MapCanvas._json(e))
	text += "\t\t\t\"passes\": [\n" + ",\n".join(entries) + "\n\t\t\t]"
	if not starts.is_empty():
		var ss := PackedStringArray()
		for s in starts:
			ss.append("\t\t\t\t" + MapCanvas._json(s))
		text += ",\n\t\t\t\"starts\": [\n" + ",\n".join(ss) + "\n\t\t\t]"
	return text + "}}"


# --- internals ---------------------------------------------------------------

func _list_features() -> void:
	features = PackedStringArray()
	for fid in _t.ids():
		if _t.kind_of(fid) == "hex_feature" and not _t.is_abstract(fid):
			features.append(fid)


func _clear() -> void:
	ground = PackedInt32Array()
	ground.resize(width * height)
	ground.fill(-1)
	paths = PackedInt32Array()
	paths.resize(width * height)
	paths.fill(-1)


## Loads one hex of a rect or line pass. An owned pass becomes an object so
## the owner survives. A path goes to the path layer and leaves the ground
## alone. Returns whether it overwrote a different ground feature.
func _load_ground(col: int, row: int, f: int, p: Dictionary) -> bool:
	if not in_bounds(col, row):
		return false
	if int(p.get("owner", 0)) != 0:
		objects.append({"feature": str(p["feature"]), "col": col, "row": row, "owner": int(p["owner"])})
		return false
	var i := row * width + col
	if is_path(f):
		paths[i] = f
		return false
	var was := ground[i] >= 0 and ground[i] != f
	ground[i] = f
	return was


## Paints one hex: a path needs passable ground (refused otherwise, see
## refusal); an impassable feature replaces the hex's path (a lake covers a
## road); -1 clears the ground and CLEAR_PATH the path.
func _put(col: int, row: int, feature: int) -> void:
	if not in_bounds(col, row):
		return
	var i := row * width + col
	if feature == CLEAR_PATH:
		paths[i] = -1
	elif feature < 0:
		ground[i] = -1
	elif is_path(feature):
		if refusal(col, row, feature).is_empty():
			paths[i] = feature
	else:
		ground[i] = feature
		if _impassable(feature):
			paths[i] = -1


func _impassable(f: int) -> bool:
	return f >= 0 and _t != null and bool(_t.values_of(features[f]).get("impassable", false))


func _joined(grid: PackedInt32Array, col: int, row: int, path: bool) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not in_bounds(col, row):
		return out
	var g := grid[row * width + col]
	if g < 0 or _t == null:
		return out
	var fid := features[g]
	var v := _t.values_of(fid)
	if not v.has("connects") and not path:
		return out
	var links: Array = v.get("connects", [])
	for n in Hex.neighbours(Hex.plot(col, row, width), width, height):
		var other := grid[n]
		if other >= 0 and (features[other] == fid or links.has(features[other])):
			out.append(Vector2i(int(n) % width, int(n) / width))
	return out


func _resized(grid: PackedInt32Array, w: int, h: int) -> PackedInt32Array:
	var g := PackedInt32Array()
	g.resize(w * h)
	g.fill(-1)
	for row in mini(h, height):
		for col in mini(w, width):
			g[row * w + col] = grid[row * width + col]
	return g


## The passes that paint one layer: its hexes merged into rectangles, row by
## row, each rectangle a run of one feature grown downward.
func _rect_passes(grid: PackedInt32Array, out: Array[Dictionary]) -> void:
	var done := PackedByteArray()
	done.resize(width * height)
	for row in height:
		var col := 0
		while col < width:
			var g := grid[row * width + col]
			if g < 0 or done[row * width + col] != 0:
				col += 1
				continue
			var run := 1
			while col + run < width and grid[row * width + col + run] == g and done[row * width + col + run] == 0:
				run += 1
			var rows := 1
			while row + rows < height and _same_run(grid, done, col, row + rows, run, g):
				rows += 1
			for r in rows:
				for k in run:
					done[(row + r) * width + col + k] = 1
			out.append({"op": "rect", "feature": features[g], "col": col, "row": row, "w": run, "h": rows})
			col += run


## Whether row `row` holds exactly this run at `col` (no wider, nothing
## already written), so a rectangle can grow down over it.
func _same_run(grid: PackedInt32Array, done: PackedByteArray, col: int, row: int, run: int, g: int) -> bool:
	for k in run:
		if grid[row * width + col + k] != g or done[row * width + col + k] != 0:
			return false
	if col + run < width and grid[row * width + col + run] == g and done[row * width + col + run] == 0:
		return false
	return true


func _changed() -> void:
	dirty = true
	revision += 1


func _snapshot() -> Dictionary:
	return {"ground": ground.duplicate(), "paths": paths.duplicate(), "objects": objects.duplicate(true), "starts": starts.duplicate(true), "w": width, "h": height,
		"name": name, "mirror": mirror, "values": (_def.get("values", {}) as Dictionary).duplicate(true)}


func _restore(s: Dictionary) -> void:
	ground = s["ground"]
	paths = s["paths"]
	objects.assign(s["objects"])
	starts.assign(s["starts"])
	width = s["w"]
	height = s["h"]
	name = s["name"]
	mirror = s["mirror"]
	_def["values"] = s["values"]
	_changed()
