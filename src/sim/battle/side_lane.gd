class_name SideLane
extends RouteLane
## A RouteLane over one side's picture of the ground (GDD 02 §2.16 Fog of war;
## sw-ln92.12). It starts as open ground everywhere and takes each cell the
## side learns of (`learn`), so a look costs what it uncovers and not a new
## lane. Everything in it follows from the picture alone: it is a cache,
## neither saved nor hashed.

## `room` is exact up to here and no higher, so that a wall changes it only
## nearby. More than any question asked of it (RightOfWay looks gap_look_m).
const FAR: int = 24

## Cost by cell before the body's width is taken off, in the lane's frame.
var _ground: PackedInt32Array
var _by_feature: PackedInt32Array
## Sectors whose cells changed since the gates were last brought up to date.
var _dirty: Dictionary = {}
## Per sector: 1 while its `room` is right. It is 0 until then, which every
## reader but room_at takes for "look at the cells themselves".
var _roomy: PackedByteArray
## How much of the side's log of learnt cells is in here (SideRoutes).
var upto: int = 0


static func start(by_feature: PackedInt32Array, ground: int, width: int, height: int, cells: int, turned: bool) -> SideLane:
	var l := SideLane.new()
	l._shape(width, height, cells, turned)
	l._by_feature = by_feature
	l._ground.resize(width * height)
	l._ground.fill(by_feature[ground])
	l.costs = l._ground.duplicate()
	l.room.resize(width * height)
	for c in by_feature:
		if c > 0 and (l.min_cost == 0 or c < l.min_cost):
			l.min_cost = c
	var g := SideGates.start(width, height)
	l.gates = g
	l._roomy.resize(g.sx * g.sy)
	for s in g.sx * g.sy:
		l._dirty[s] = true
	return l


func fork() -> SideLane:
	var c := SideLane.new()
	c._shape(w, h, wide, flip)
	c.min_cost = min_cost
	c._by_feature = _by_feature
	c.upto = upto
	c.costs = costs.duplicate()
	c.room = room.duplicate()
	c._ground = _ground.duplicate()
	c._roomy = _roomy.duplicate()
	c._dirty = _dirty.duplicate()
	c.gates = (gates as SideGates).fork()
	return c


## Takes in that map cell `at` holds `feature`.
func learn(at: int, feature: int) -> void:
	var c := w * h - 1 - at if flip else at
	var now := _by_feature[feature]
	var was := _ground[c]
	if now == was:
		return
	_ground[c] = now
	if now > 0 and was > 0:
		if costs[c] > 0:
			costs[c] = now
			_dirty[gates.sector_of(c)] = true
		return
	# Every place whose block of cells holds this one.
	var before := (wide - 1) / 2
	var after := wide - before
	var x := c % w
	var y := c / w
	for qy in range(maxi(y - after + 1, 0), mini(y + before + 1, h)):
		for qx in range(maxi(x - after + 1, 0), mini(x + before + 1, w)):
			var q := qy * w + qx
			var cost := 0 if now == 0 or not _stands(qx, qy, before, after) else _ground[q]
			if cost != costs[q]:
				costs[q] = cost
				_dirty[gates.sector_of(q)] = true
	var far := FAR + wide
	for sy in range(maxi(y - far, 0) / RouteGates.SECTOR, mini(y + far, h - 1) / RouteGates.SECTOR + 1):
		for sx in range(maxi(x - far, 0) / RouteGates.SECTOR, mini(x + far, w - 1) / RouteGates.SECTOR + 1):
			_forget_room(sy * gates.sx + sx)


func _stands(x: int, y: int, before: int, after: int) -> bool:
	for qy in range(maxi(y - before, 0), mini(y + after, h)):
		for qx in range(maxi(x - before, 0), mini(x + after, w)):
			if _ground[qy * w + qx] == 0:
				return false
	return true


func ready() -> void:
	if not _dirty.is_empty():
		(gates as SideGates).refresh(costs, _dirty.keys())
		_dirty.clear()


func region_of(c: int) -> int:
	if costs[c] == 0:
		return -1
	ready()
	return (gates as SideGates).part_of(c)


func all_regions() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(w * h)
	for c in w * h:
		out[c] = region_of(c)
	return out


func room_at(x: int, y: int) -> int:
	var c := cell(x, y)
	_know_room(c)
	return room[c]


func clear(ax: int, ay: int, bx: int, by: int) -> bool:
	_know_room(cell(ax, ay))
	return super.clear(ax, ay, bx, by)


func sees(ax: int, ay: int, bx: int, by: int) -> bool:
	_know_room(cell(ax, ay))
	return super.sees(ax, ay, bx, by)


func _forget_room(s: int) -> void:
	if _roomy[s] == 0:
		return
	_roomy[s] = 0
	for y in range(gates._y0(s), gates._y0(s) + gates._sh(s)):
		for x in range(gates._x0(s), gates._x0(s) + gates._sw(s)):
			room[y * w + x] = 0


## Works out `room` for the sector of cell `c`: RouteLane._rings over the cells
## that can matter to it.
func _know_room(c: int) -> void:
	var s := gates.sector_of(c)
	if _roomy[s] == 1:
		return
	_roomy[s] = 1
	var sx0 := gates._x0(s)
	var sy0 := gates._y0(s)
	var x0 := maxi(sx0 - FAR, 0)
	var y0 := maxi(sy0 - FAR, 0)
	var ww := mini(sx0 + gates._sw(s) + FAR, w) - x0
	var hh := mini(sy0 + gates._sh(s) + FAR, h) - y0
	var part := PackedInt32Array()
	for y in range(y0, y0 + hh):
		part.append_array(costs.slice(y * w + x0, y * w + x0 + ww))
	var rings := RouteLane._rings(part, ww, hh) if part.has(0) else PackedByteArray()
	for y in range(sy0, sy0 + gates._sh(s)):
		for x in range(sx0, sx0 + gates._sw(s)):
			room[y * w + x] = FAR if rings.is_empty() else mini(rings[(y - y0) * ww + x - x0], FAR)
