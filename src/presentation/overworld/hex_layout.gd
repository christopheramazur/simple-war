class_name HexLayout
extends RefCounted
## Where a hex's sites and movers stand (GDD 02 §2.9, 04 §4.8; U1Q20-U1Q22).
##
## Presentation, static, no game state: the war room and the World maps tab
## both call it. Points are integers in thousandths of the hex circumradius
## from the hex centre, y down. The hex is pointy-top (Hex): side k faces
## -60*k degrees on screen (E, NE, NW, W, SW, SE, the order of Hex.DIRS) and
## its midpoint is APOTHEM out.
##
## Inputs are only what the viewer knows: the sites it can see (template ID,
## layout_priority, an optional map `at`), and the sides its known roads
## reach. A fog change moves sites only through these inputs, so a cache
## keyed by `cache_key` stays exact.
##
## Every size drawn on a hex comes from here (data/ui/hex_layout.json), so what
## is laid out apart is drawn apart. Steps:
## 1. Order sites by layout_priority (higher first), then template ID; give
##    them the slot table and the radius for their count (1-7). An eighth or
##    later site shares the last slot ("+n" badge: `overflow`).
## 2. Road hex: the open direction is the bisector of the widest gap between
##    road directions (ties: most downward, then lowest x). The group scales
##    by group_scale and shifts group_shift along it; its sites are pushed off
##    each other, the roads and the places tokens take, and kept inside the
##    hex. Where they do not fit they shrink, in shrink_step steps down to
##    min_scale.
## 3. Map overrides (`at`) are applied last, as given.
## 4. Movers stand side by side in one row (`lane`, `stand`): on the road of a
##    road hex, under the sites, or in the middle of a hex without any. Their
##    tokens are as large as their number and the sites allow.

const TABLE_PATH := "res://data/ui/hex_layout.json"
## Centre-to-side-midpoint distance, in thousandths of the circumradius.
const APOTHEM: int = Hex.APOTHEM
const SIDES: int = 6
## How often a road hex's sites are pushed about before giving up.
const SETTLE_PASSES: int = 60

static var _table: Dictionary = {}


## The layout table (loaded once; read-only).
static func table() -> Dictionary:
	if _table.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
		if parsed is Dictionary:
			_table = parsed
		else:
			push_error("HexLayout: cannot read %s" % TABLE_PATH)
	return _table


## Reads the table again when next asked (live UI editing, UiLive).
static func forget() -> void:
	_table = {}


## Unit vector of side k on screen (y down).
static func side_dir(k: int) -> Vector2:
	var a := deg_to_rad(-60.0 * k)
	return Vector2(cos(a), sin(a))


## Sites (each {"id": String, "priority": int, "at": Vector2i (optional)})
## in slot order: input indices, layout_priority descending, then template
## ID, then input order.
static func order(sites: Array) -> PackedInt32Array:
	var idx: Array = range(sites.size())
	idx.sort_custom(func(a: int, b: int) -> bool:
		var pa := int(sites[a].get("priority", 0))
		var pb := int(sites[b].get("priority", 0))
		if pa != pb:
			return pa > pb
		var ia := String(sites[a].get("id", ""))
		var ib := String(sites[b].get("id", ""))
		if ia != ib:
			return ia < ib
		return a < b)
	return PackedInt32Array(idx)


## The valid road sides, sorted and unique.
static func clean_sides(road_sides: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in road_sides:
		if k >= 0 and k < SIDES and not out.has(k):
			out.append(k)
	out.sort()
	return out


## The open direction of a road hex in whole degrees (screen, y down), or -1
## with no roads: the bisector of the widest gap between road directions.
## Ties go to the most downward bisector, then the lowest x.
static func open_angle(road_sides: PackedInt32Array) -> int:
	var sides := clean_sides(road_sides)
	if sides.is_empty():
		return -1
	var angles := PackedInt32Array()
	for k in sides:
		angles.append(posmod(-60 * k, 360))
	angles.sort()
	var best := -1
	var best_gap := -1
	for i in angles.size():
		var gap := 360 if angles.size() == 1 else posmod(angles[(i + 1) % angles.size()] - angles[i], 360)
		var bis := posmod(angles[i] + gap / 2, 360)
		if gap > best_gap or (gap == best_gap and _lower_first(bis, best)):
			best = bis
			best_gap = gap
	return best


## Whether bisector a beats b on a tie: more downward, then lower x.
static func _lower_first(a: int, b: int) -> bool:
	var ya := roundi(sin(deg_to_rad(a)) * 1000.0)
	var yb := roundi(sin(deg_to_rad(b)) * 1000.0)
	if ya != yb:
		return ya > yb
	return roundi(cos(deg_to_rad(a)) * 1000.0) < roundi(cos(deg_to_rad(b)) * 1000.0)


## The sides (0..5, Hex.DIRS order) this hex's paths reach. `here`: the
## known feature templates on the hex; `neighbours`: six lists of known
## feature templates across each side (empty off the map or unknown);
## `info`: template ID -> its values ("layer", "connects"). A path joins a
## neighbour holding itself or a feature in its `connects`.
static func road_sides(here: PackedStringArray, neighbours: Array, info: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in mini(neighbours.size(), SIDES):
		var across: PackedStringArray = PackedStringArray(neighbours[k])
		var joined := false
		for fid in here:
			var v: Dictionary = info.get(fid, {})
			if String(v.get("layer", "site")) != "path":
				continue
			if across.has(fid):
				joined = true
			for other in v.get("connects", []):
				if across.has(String(other)):
					joined = true
			if joined:
				break
		if joined:
			out.append(k)
	return out


## A cache key covering every input of `compute`, fog-dependent ones (the
## known sites and road sides) included. Equal keys give equal layouts.
static func cache_key(sites: Array, road_sides: PackedInt32Array) -> String:
	var parts := PackedStringArray()
	for s in sites:
		var at: Variant = s.get("at")
		parts.append("%s|%d|%s" % [String(s.get("id", "")), int(s.get("priority", 0)),
			"" if at == null else "%d,%d" % [at.x, at.y]])
	var roads := PackedStringArray()
	for k in clean_sides(road_sides):
		roads.append(str(k))
	return ";".join(parts) + "#" + ",".join(roads)


## The layout of one hex. Returns:
## - points: Array[Vector2i], one per input site, in input order.
## - order: PackedInt32Array, input indices in slot order.
## - radius: the drawn site radius (scaled on a road hex).
## - scale: the group scale in percent (100 without a road).
## - open: the open direction in degrees, or -1 without a road.
## - lane: the row its movers stand in (`lane`), its "radii" small enough to
##   keep every token off every site.
## - overflow: sites sharing the last slot beyond the table (the "+n").
static func compute(sites: Array, road_sides: PackedInt32Array, tbl: Dictionary = {}) -> Dictionary:
	if tbl.is_empty():
		tbl = table()
	var roads := clean_sides(road_sides)
	var slots: Array = tbl.get("slots", [])
	var road: Dictionary = tbl.get("road", {})
	var n := sites.size()
	var shown := mini(n, slots.size())
	var base_r := _of_count(tbl.get("site_radius", [180]), maxi(n, 1))
	var ord := order(sites)
	var row := lane(roads, n > 0, tbl)
	var scale := 100
	var placed: Array[Vector2] = []
	if shown > 0:
		for p in slots[shown - 1]:
			placed.append(Vector2(float(p[0]), float(p[1])))
		if not roads.is_empty():
			var fit := _on_road(placed, roads, base_r, road, row)
			placed = fit[0]
			scale = fit[1]
	var points: Array[Vector2i] = []
	points.resize(n)
	for i in n:
		var slot := mini(i, shown - 1)
		var at: Variant = sites[ord[i]].get("at")
		points[ord[i]] = Vector2i(int(at.x), int(at.y)) if at != null else Vector2i(roundi(placed[slot].x), roundi(placed[slot].y))
	var r := base_r * scale / 100.0
	row["radii"] = _clear_radii(row, points, r, float((tbl.get("lane", {}) as Dictionary).get("least", 90)))
	return {
		"points": points,
		"order": ord,
		"radius": roundi(r),
		"scale": scale,
		"open": open_angle(roads),
		"lane": row,
		"overflow": n - shown,
	}


# --- movers -----------------------------------------------------------------------

## The row a hex's movers stand in, side by side: {"at" (its middle; with
## "from_end" the first one's place), "along" (which way it runs), "from_end",
## "radii" (a token's, with one, two, ... movers there; as many as it shows),
## "gap" (between two tokens)}. It runs along a hex's straightest pair of
## roads, or out along a dead end; else under the hex's sites, or through the
## middle of a hex without any.
static func lane(road_sides: PackedInt32Array, with_sites: bool = true, tbl: Dictionary = {}) -> Dictionary:
	if tbl.is_empty():
		tbl = table()
	var lane_t: Dictionary = tbl.get("lane", {})
	var radii := PackedFloat32Array(lane_t.get("token_radius", [260, 205, 160]))
	var out := {"at": Vector2.ZERO, "along": Vector2.RIGHT, "from_end": false, "radii": radii, "gap": float(lane_t.get("gap", 30))}
	var roads := clean_sides(road_sides)
	if roads.size() == 1:
		out["along"] = side_dir(roads[0])
		out["from_end"] = true
	elif roads.size() > 1:
		out["along"] = _straightest(roads)
	else:
		out["at"] = Vector2(0.0, float(lane_t.get("below_sites" if with_sites else "without_sites", 0)))
	return out


## Where movers stand in `row` and how large each is drawn: `there` says how
## far each one is there, in the order they stand (1 standing; less for one on
## its way in or out, so that the others make room for it as it comes).
## Returns {"at": PackedVector2Array, "radius"}.
static func stand(row: Dictionary, there: PackedFloat32Array) -> Dictionary:
	var all := 0.0
	for part in there:
		all += part
	var radii: PackedFloat32Array = row["radii"]
	var i := clampi(floori(all) - 1, 0, radii.size() - 1)
	var r := lerpf(radii[i], radii[mini(i + 1, radii.size() - 1)], clampf(all - float(i + 1), 0.0, 1.0))
	var step := (2.0 * r + float(row["gap"])) * Vector2(row["along"])
	var start: float = minf(all, 1.0) * 0.5 if row["from_end"] else all * 0.5
	var at := PackedVector2Array()
	var before := 0.0
	for part in there:
		at.append(Vector2(row["at"]) + step * (before + part * 0.5 - start))
		before += part
	return {"at": at, "radius": r}


## The direction of the straightest pair of roads, left to right; among
## equally straight pairs the one most across the open side, where the sites
## stand.
static func _straightest(roads: PackedInt32Array) -> Vector2:
	var open := Vector2.from_angle(deg_to_rad(open_angle(roads)))
	var best := Vector2.RIGHT
	var best_sep := 0
	var best_dot := INF
	for i in roads.size():
		for j in range(i + 1, roads.size()):
			var sep := mini(roads[j] - roads[i], SIDES - roads[j] + roads[i])
			var chord := (side_dir(roads[j]) - side_dir(roads[i])).normalized()
			var dot := absf(chord.dot(open))
			if sep > best_sep or (sep == best_sep and dot < best_dot - 0.001):
				best = chord
				best_sep = sep
				best_dot = dot
	return -best if best.x < -0.001 or (absf(best.x) <= 0.001 and best.y < 0.0) else best


## The row's token radii, each cut down until its tokens keep off every site
## and inside the hex (`least` at the smallest).
static func _clear_radii(row: Dictionary, points: Array[Vector2i], r: float, least: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var wanted: PackedFloat32Array = row["radii"]
	for n in range(1, wanted.size() + 1):
		var one := row.duplicate()
		var there := PackedFloat32Array()
		there.resize(n)
		there.fill(1.0)
		var tr := wanted[n - 1]
		while tr > least:
			one["radii"] = PackedFloat32Array([tr])
			if _tokens_clear(stand(one, there)["at"], tr, points, r):
				break
			tr = maxf(tr - 5.0, least)
		out.append(tr)
	return out


static func _tokens_clear(at: PackedVector2Array, tr: float, points: Array[Vector2i], r: float) -> bool:
	for q in at:
		for k in SIDES:
			if q.dot(side_dir(k)) + tr > float(APOTHEM):
				return false
		for p in points:
			if q.distance_to(Vector2(p)) < tr + r:
				return false
	return true


# --- sites on a road hex ------------------------------------------------------------

## The group `slot_pts` moved to a road hex's open side: off the roads and
## off the tokens that may stand there. It shrinks until nothing overlaps.
## Returns [points, scale in percent].
static func _on_road(slot_pts: Array[Vector2], roads: PackedInt32Array, base_r: float, road: Dictionary, row: Dictionary) -> Array:
	var open := Vector2.from_angle(deg_to_rad(open_angle(roads)))
	var least := int(road.get("min_scale", 60))
	var step := maxi(1, int(road.get("shrink_step", 10)))
	var scale := int(road.get("group_scale", 85))
	while true:
		var r := base_r * scale / 100.0
		var keep_off := _strips(roads, r, road) + _tokens(row, r)
		var out: Array[Vector2] = []
		for p in slot_pts:
			out.append(p * (scale / 100.0) + open * float(road.get("group_shift", 300)))
		out = _settle(out, r, keep_off, open)
		if scale <= least or _is_clear(out, r, keep_off):
			return [out, scale]
		scale = maxi(scale - step, least)
	return []


## What a site of radius `r` keeps off, each as [from, to, how far from it
## the site's centre stays]: the roads...
static func _strips(roads: PackedInt32Array, r: float, road: Dictionary) -> Array:
	var keep := float(road.get("half_width", 110)) + float(road.get("clearance", 20)) + r
	var out := []
	for k in roads:
		out.append([Vector2.ZERO, side_dir(k) * float(APOTHEM), keep])
	return out


## ... and every place a token may take in the hex's row.
static func _tokens(row: Dictionary, r: float) -> Array:
	var out := []
	var there := PackedFloat32Array()
	for n in (row["radii"] as PackedFloat32Array).size():
		there.append(1.0)
		var places := stand(row, there)
		for q: Vector2 in places["at"]:
			out.append([q, q, float(places["radius"]) + r + float(row["gap"])])
	return out


## Moves the sites `pts` off each other and off everything in `keep_off`, and
## back inside the hex, until all of it holds (or SETTLE_PASSES run out).
static func _settle(pts: Array[Vector2], r: float, keep_off: Array, open: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = pts.duplicate()
	for _pass in SETTLE_PASSES:
		var moved := false
		for i in out.size():
			for j in range(i + 1, out.size()):
				var off := out[j] - out[i]
				var lack := 2.0 * r + 2.0 - off.length()
				if lack > 0.5:
					var away := off.normalized() if off.length() > 0.5 else open.orthogonal()
					out[i] -= away * lack * 0.5
					out[j] += away * lack * 0.5
					moved = true
		for i in out.size():
			var p := _pushed(out[i], r, keep_off, open)
			moved = moved or p.distance_to(out[i]) > 0.25
			out[i] = p
		if not moved:
			break
	return out


## `p` pushed once off each thing in `keep_off`, then inside the hex.
static func _pushed(p: Vector2, r: float, keep_off: Array, open: Vector2) -> Vector2:
	for it: Array in keep_off:
		var c := Geometry2D.get_closest_point_to_segment(p, it[0], it[1])
		var off := p - c
		var want: float = it[2] + 1.0
		if off.length() >= want - 0.5:
			continue
		var away := open
		if off.length() > 0.5:
			away = off.normalized()
		elif not c.is_equal_approx(it[0]):
			var side: Vector2 = (Vector2(it[1]) - Vector2(it[0])).normalized().orthogonal()
			away = side if side.dot(open) >= 0.0 else -side
		p = c + away * want
	for k in SIDES:
		p -= side_dir(k) * maxf(p.dot(side_dir(k)) + r - float(APOTHEM - 1), 0.0)
	return p


## Whether sites of radius `r` at `pts` keep off each other and off
## everything in `keep_off`.
static func _is_clear(pts: Array[Vector2], r: float, keep_off: Array) -> bool:
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			if pts[i].distance_to(pts[j]) < 2.0 * r:
				return false
		for it: Array in keep_off:
			if pts[i].distance_to(Geometry2D.get_closest_point_to_segment(pts[i], it[0], it[1])) < float(it[2]) - 1.0:
				return false
	return true


## The entry of a per-count list for `n`; its last one for more.
static func _of_count(list: Variant, n: int) -> float:
	var of: Array = list if list is Array else [list]
	return float(of[clampi(n, 1, of.size()) - 1])
