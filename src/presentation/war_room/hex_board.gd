class_name HexBoard
extends RefCounted
## The overworld laid out for drawing (GDD 04 §4.8): what each known hex
## holds, where its sites sit (HexLayout) and which slot of its lane each
## mover stands in. OverworldLayer draws from it and ContextView picks from
## it, so what is clicked is what is drawn.
##   - Known means in sight or remembered ("plots" of the observation) or made
##     out from afar ("surveyed": ground and landmarks, owner unknown).
##   - A hex is laid out again only when its inputs change: its features, its
##     neighbours' roads.
## Presentation only: it reads the observation it was given last.

## The look of a hex without a known ground (terrain_look.json).
const BARE := "hex_plains"
const NO_LAYOUT: Dictionary = {}
const NO_INFO: Dictionary = {"layer": "site", "draw_order": 0, "priority": 0,
	"connects": [], "color": Color("808080"), "name": "", "turns": []}

## Hex feature template ID -> its drawing values (infos_of): a hex is composed
## from these (ground by draw_order, path strips, sites by layout_priority;
## GDD 03 §3.5 drawing fields).
var feature_info: Dictionary = {}
## Map layout points (OverworldRules.layout_at): plot -> {feature template
## index: Vector2i}, from the place passes' `at`. A known site on a plot
## with one is laid out there (HexLayout's `at`), as the map editor draws it.
var layout_at: Dictionary = {}

var width: int = 0
var height: int = 0
## Feature template IDs by index (OverworldRules.feature_ids).
var names: PackedStringArray = PackedStringArray()
## Plot -> {"key", "ground" (template index or -1), "paths" ([template index,
## sides]), "sites" (indices into the plot's known features, input order),
## "lay" (HexLayout.compute), "names" (the sites' names, for the plate)}.
var layouts: Dictionary = {}
## Movers standing on each plot, and how many more than its lane holds ("+n").
var crowd: Dictionary = {}
var more: Dictionary = {}

## Detail bands by on-screen radius (data/ui/hex_layout.json "labels").
var glyph_below: float = 24.0
var rings_from: float = 48.0
var names_from: float = 96.0

var _plots: Dictionary = {}
var _surveyed: Dictionary = {}
## feature_info by template index, and what the layouts were built from.
var _info: Array = []
var _info_src: Dictionary = {}
var _at_src: Dictionary = {}
## Mover kind -> {ID -> lane slot}, and what the lanes were built from.
var _slots: Dictionary = {}
## [kind, ID] -> [plot, slot] where a mover stood last, while forces walk.
var _stood: Dictionary = {}
var _lane_src: Array = []
var _walking: Dictionary = {}
## The ground of every hex as a field texture (ground_field), and the looks
## packed so far by template index.
var _field: Image
var _field_tex: ImageTexture
var _field_dirty: bool = false
var _looks: Dictionary = {}


## Every hex feature's drawing values in a package: template ID -> info.
static func infos_of(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "hex_feature" and not t.is_abstract(id):
			out[id] = info(id, t.values_of(id))
	return out


## One hex feature's drawing values: "layer", "draw_order", "priority"
## (layout_priority), "connects", "color" (GroundLook.package_color), "name",
## "turns" (each `produces` option's turns, for the progress pip).
static func info(id: String, v: Dictionary) -> Dictionary:
	var turns: Array = []
	for opt: Variant in v.get("produces", []):
		turns.append(maxi(int((opt as Dictionary).get("turns", 1)), 1) if opt is Dictionary else 1)
	var connects: Array = []
	for c: Variant in v.get("connects", []):
		connects.append(str(c))
	return {"layer": str(v.get("layer", "site")), "draw_order": int(v.get("draw_order", 0)),
		"priority": int(v.get("layout_priority", 0)), "connects": connects,
		"color": GroundLook.package_color(id, v), "name": str(v.get("name", id)), "turns": turns}


func _init() -> void:
	var bands: Dictionary = HexLayout.table().get("labels", {})
	glyph_below = float(bands.get("glyph_below", glyph_below))
	rings_from = float(bands.get("rings_from", rings_from))
	names_from = float(bands.get("names_from", names_from))


## Brings the board up to `obs`. `walkers` (OverworldFilm.walkers) are between
## two hexes and stand on neither.
func sync(obs: Dictionary, feature_names: PackedStringArray, walkers: Array = []) -> void:
	if width != int(obs.get("width", 0)) or height != int(obs.get("height", 0)):
		width = int(obs.get("width", 0))
		height = int(obs.get("height", 0))
		_clear()
	_sync_layouts(feature_names, obs.get("plots", {}), obs.get("surveyed", {}))
	_sync_lanes(obs, walkers)


## What is known of plot p: its entry in "plots", else in "surveyed", else {}.
func known(p: int) -> Dictionary:
	return _plots.get(p, _surveyed.get(p, NO_LAYOUT))


func is_surveyed(p: int) -> bool:
	return _surveyed.has(p) and not _plots.has(p)


func layout(p: int) -> Dictionary:
	return layouts.get(p, NO_LAYOUT)


func info_of(tmpl: int) -> Dictionary:
	return _info[tmpl] if tmpl >= 0 and tmpl < _info.size() else NO_INFO


func name_of(tmpl: int) -> String:
	return names[tmpl] if tmpl >= 0 and tmpl < names.size() else ""


# --- lanes ------------------------------------------------------------------------

## The lane slot a mover ("commander" or "band") stands in; -1 when it is not
## standing on the map or its lane is full.
func slot(kind: String, id: int) -> int:
	return (_slots.get(kind, NO_LAYOUT) as Dictionary).get(id, -1)


## Where a mover on its way is, in px from the map's zero with hexes `k` px a
## thousandth: from the slot it stood in to the one free where it goes, so it
## neither sets off nor stops with a jump.
func walker_point(w: Dictionary, camera: HexCamera, k: float) -> Vector2:
	var from := int(w["from"])
	var to := int(w["to"])
	var left: Array = _stood.get([w["kind"], int(w["record"]["id"])], [])
	var at: int = left[1] if left.size() == 2 and left[0] == from else free_slot(from)
	return (camera.centre(from) + lane_point(from, at, k)).lerp(camera.centre(to) + lane_point(to, free_slot(to), k), float(w["part"]))


## Its token's radius: it grows and shrinks towards the room it will have.
func walker_radius(w: Dictionary, k: float) -> float:
	return lerpf(_radius_of(int(crowd.get(int(w["from"]), 0)) + 1, k), _radius_of(int(crowd.get(int(w["to"]), 0)) + 1, k), float(w["part"]))


## The slot the next mover to stop on plot p takes.
func free_slot(p: int) -> int:
	var cap := lane(p).size()
	return _lane_order(mini(int(crowd.get(p, 0)), cap - 1), cap)


## The slots of plot p's lane, in thousandths of the hex radius.
func lane(p: int) -> Array:
	var lay := layout(p)
	return lay["lay"]["lane"] if not lay.is_empty() else HexLayout.lane(PackedInt32Array())


## Slot `at` of plot p's lane from the hex's centre, `k` px a thousandth.
func lane_point(p: int, at: int, k: float) -> Vector2:
	var points := lane(p)
	return Vector2(points[clampi(at, 0, points.size() - 1)]) * k


## A standing mover's token radius in px on plot `p`: large when it stands
## alone, small enough to stand side by side when several share the hex.
func token_radius(p: int, k: float) -> float:
	return _radius_of(int(crowd.get(p, 1)), k)


static func _radius_of(n: int, k: float) -> float:
	return maxf((240.0 if n <= 1 else (170.0 if n == 2 else 130.0)) * k, 4.0)


## Whether a mover's token is under `at`, a point `s` px a radius from plot
## p's centre: tokens are drawn over sites.
func mover_at(p: int, at: Vector2, s: float) -> bool:
	var k := s / 1000.0
	var shown := mini(int(crowd.get(p, 0)), lane(p).size())
	for i in shown:
		if lane_point(p, _lane_order(i, lane(p).size()), k).distance_to(at) <= token_radius(p, k) + 3.0:
			return true
	return false


# --- sites ------------------------------------------------------------------------

## The feature ID of the site under `at` (px from plot p's centre, `s` px a
## radius), or -1 (GDD 04 §4.8 selection). Below the glyph band a hex shows
## one glyph: its first site. Ground and paths are not sites.
func site_at(p: int, at: Vector2, s: float) -> int:
	var lay := layout(p)
	if lay.is_empty() or (lay["sites"] as PackedInt32Array).is_empty():
		return -1
	var feats: Array = known(p)["features"]
	var sites: PackedInt32Array = lay["sites"]
	var hl: Dictionary = lay["lay"]
	var order: PackedInt32Array = hl["order"]
	if s < glyph_below:
		return int(feats[sites[order[0]]]["id"]) if at.length() <= maxf(s * 0.38, 3.0) + 2.0 else -1
	var k := s / 1000.0
	var reach := site_radius(lay, k) + 2.0
	var best := -1
	var best_d := reach * reach
	var points: Array = hl["points"]
	for i in order:  # slot order: an overlapping later site loses ties
		var d := (Vector2(points[i]) * k).distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = int(feats[sites[i]]["id"])
	return best


## A site's drawn (and clicked) radius in px: a hex's only site is drawn
## larger than the slot HexLayout gives it, as nothing is beside it.
static func site_radius(lay: Dictionary, k: float) -> float:
	var n := (lay["sites"] as PackedInt32Array).size()
	var grow := 1.4 if n == 1 else (1.2 if n == 2 else 1.0)
	return maxf(float(lay["lay"]["radius"]) * grow * k, 3.0)


# --- the ground ---------------------------------------------------------------------

## A texel per hex for the ground shader: how its known ground is painted
## (GroundLook.pack). Hexes without a known ground show as plains.
func ground_field() -> ImageTexture:
	if _field == null:
		_field = Image.create_empty(maxi(width, 1), maxi(height, 1), false, Image.FORMAT_RGBA8)
		_field.fill(_look_of(-1))
		_field_tex = null
		for p: int in layouts:
			_paint(p)
	if _field_tex == null:
		_field_tex = ImageTexture.create_from_image(_field)
	elif _field_dirty:
		_field_tex.update(_field)
	_field_dirty = false
	return _field_tex


## Plot p's colour from afar: its ground, or the road over it.
func ground_color(p: int) -> Color:
	var lay := layout(p)
	var tmpl := int(lay.get("ground", -1))
	if not (lay.get("paths", []) as Array).is_empty():
		tmpl = int(lay["paths"][0][0])
	var id := name_of(tmpl)
	return GroundLook.color(id if not id.is_empty() else BARE, info_of(tmpl)["color"])


func _paint(p: int) -> void:
	if _field == null or p < 0 or p >= width * height:
		return
	@warning_ignore("integer_division")
	_field.set_pixel(p % width, p / width, _look_of(int(layout(p).get("ground", -1))))
	_field_dirty = true


## The packed look of a ground feature by template index (-1: bare ground).
func _look_of(ground: int) -> Color:
	if not _looks.has(ground):
		var id := name_of(ground)
		_looks[ground] = GroundLook.pack(id if not id.is_empty() else BARE, info_of(ground)["color"])
	return _looks[ground]


# --- keeping up ---------------------------------------------------------------------

func _clear() -> void:
	layouts.clear()
	_plots = {}
	_surveyed = {}
	_looks = {}
	_field = null


func _sync_layouts(feature_names: PackedStringArray, plots: Dictionary, surveyed: Dictionary) -> void:
	if feature_names != names or not is_same(feature_info, _info_src) or not is_same(layout_at, _at_src):
		names = feature_names
		_info_src = feature_info
		_at_src = layout_at
		_info = []
		for id in names:
			_info.append(feature_info.get(id, NO_INFO))
		_clear()
	if is_same(plots, _plots) and is_same(surveyed, _surveyed):
		return
	# Only hexes whose features changed, and their neighbours (roads join),
	# can need another layout.
	var stale := {}
	for p: int in _plots:
		if not plots.has(p) and not surveyed.has(p):
			_forget(stale, p)
	for p: int in _surveyed:
		if not plots.has(p) and not surveyed.has(p):
			_forget(stale, p)
	for now: Dictionary in [plots, surveyed]:
		for p: int in now:
			if is_same(now, surveyed) and plots.has(p):
				continue
			var was := known(p)
			if not is_same(was, now[p]) and (was.is_empty() or was["features"] != now[p]["features"]):
				_stale_around(stale, p)
	_plots = plots
	_surveyed = surveyed
	var ids := {}  # plot -> the feature IDs on it, looked up once
	for p: int in stale:
		if not known(p).is_empty():
			_lay_out(p, ids)


func _forget(stale: Dictionary, p: int) -> void:
	layouts.erase(p)
	_paint(p)
	_stale_around(stale, p)


func _stale_around(stale: Dictionary, p: int) -> void:
	stale[p] = true
	for q in Hex.neighbours(p, width, height):
		stale[q] = true


func _lay_out(p: int, ids: Dictionary) -> void:
	var feats: Array = known(p)["features"]
	var nb: Array = []
	var axial := Hex.axial_of(p, width)
	for d in Hex.DIRS:
		nb.append(_ids_on(Hex.plot_of(axial + d, width, height), ids))
	var ground := -1
	var paths: Array = []
	var sites := PackedInt32Array()
	var site_in: Array = []
	var key := PackedStringArray()
	var at_of: Dictionary = layout_at.get(p, NO_LAYOUT)
	for i in feats.size():
		var tmpl := int(feats[i]["tmpl"])
		var info := info_of(tmpl)
		key.append(str(feats[i]["id"]))
		match String(info["layer"]):
			"ground":
				if ground < 0 or int(info["draw_order"]) > int(info_of(ground)["draw_order"]):
					ground = tmpl
			"path":
				var sides := HexLayout.road_sides(PackedStringArray([names[tmpl]]), nb, feature_info)
				paths.append([tmpl, sides])
				key.append(",".join(Array(sides).map(func(v: int) -> String: return str(v))))
			_:
				sites.append(i)
				var site := {"id": name_of(tmpl), "priority": info["priority"]}
				if at_of.has(tmpl):
					site["at"] = at_of[tmpl]
				site_in.append(site)
	var roads := HexLayout.road_sides(_ids_on(p, ids), nb, feature_info)
	var full := "%s#%d#%s" % [HexLayout.cache_key(site_in, roads), ground, "/".join(key)]
	if layouts.has(p) and layouts[p]["key"] == full:
		return
	var site_names := PackedStringArray()
	var lay := HexLayout.compute(site_in, roads)
	for i: int in lay["order"]:
		site_names.append(info_of(int(feats[sites[i]]["tmpl"]))["name"])
	layouts[p] = {"key": full, "ground": ground, "paths": paths, "sites": sites, "lay": lay,
		"names": " · ".join(site_names)}
	_paint(p)


## The known feature template IDs on plot p (-1: off the map, nothing).
func _ids_on(p: int, ids: Dictionary) -> PackedStringArray:
	if not ids.has(p):
		var out := PackedStringArray()
		for f: Dictionary in known(p).get("features", []):
			var id := name_of(int(f["tmpl"]))
			if not id.is_empty():
				out.append(id)
		ids[p] = out
	return ids[p]


## Gives each mover standing still a slot in its hex's lane: commanders first
## (in observation order), then garrisons and caravans, then the marks of
## forces last seen there.
func _sync_lanes(obs: Dictionary, walkers: Array) -> void:
	var walking := {}
	for w: Dictionary in walkers:
		walking[[w["kind"], int(w["record"]["id"])]] = true
	if _lane_src.size() == 1 and is_same(_lane_src[0], obs) and walking == _walking:
		return
	_lane_src = [obs]
	_walking = walking
	_slots = {"commander": {}, "band": {}}
	_stood = _stood if not walking.is_empty() else {}
	more = {}
	crowd = {}
	for from: Array in [["commander", obs.get("commanders", [])], ["band", obs.get("detachments", [])], ["", obs.get("contacts", [])]]:
		for m: Dictionary in from[1]:
			var kind: String = m["kind"] if from[0] == "" else from[0]
			var id := int(m["id"])
			if walking.has([kind, id]):
				continue
			var p := int(m["plot"])
			var cap := lane(p).size()
			var n: int = crowd.get(p, 0)
			crowd[p] = n + 1
			if n < cap:
				_slots[kind][id] = _lane_order(n, cap)
				_stood[[kind, id]] = [p, _slots[kind][id]]
			else:
				more[p] = n - cap + 1


## The lane slot of the n-th mover in a lane of `cap`: the middle first,
## then left and right (one mover stands centred).
static func _lane_order(n: int, cap: int) -> int:
	if cap == 3:
		return [1, 0, 2][n]
	return n
