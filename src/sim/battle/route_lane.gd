class_name RouteLane
extends RefCounted
## The ground a body `wide` cells across can stand on, for one route class and
## one planning frame (GDD 02 §2.16 Narrow gaps, sw-ln92.3). A cell is open
## when the block of wide x wide cells round it is: exactly where a square that
## size can slide on 1 m cells, so routes, the gap check and a unit's own steps
## read one map and cannot disagree. Unlike the baked clearance (BattleNav) it
## leaves out no obstacle, a pillar one cell across included. The map's edge
## is no obstacle.
##
## In the 180° frame (`flip`) the whole map is turned first, so mirrored sides
## see mirrored lanes, even widths too (their block has no middle cell).
## Read-only once built and shared by battles and threads; plans made on it
## belong to the planner (BattleRoute).

const VERSION: int = 1
const KEEP: int = 48

static var _memory: Dictionary = {}
static var _lock: Mutex = Mutex.new()
## Lanes built (not found in memory or on disk), for tests and tools.
static var builds: int = 0

var w: int
var h: int
var wide: int
var flip: bool
## From a cell's centre to the middle of its block, on both axes, in the
## lane's frame.
var shift: int
var costs: PackedInt32Array
## Cells to the nearest closed one, in square rings (0 = closed; 255 = far).
var room: PackedByteArray
var regions: PackedInt32Array
var gates: RouteGates
var min_cost: int


static func of(terrain: PackedByteArray, by_feature: PackedInt32Array, width: int, height: int, cells: int, turned: bool, save: bool) -> RouteLane:
	var key := "%s_%d%s" % [BattleNav.key_of(terrain, by_feature, width, height), cells, "f" if turned else ""]
	_lock.lock()
	var lane: RouteLane = _memory.get(key)
	if lane == null:
		for dir in BattleNav.SHIPPED + [BattleNav.user_dir]:
			lane = _read(dir.path_join(key + ".lane"), width, height, cells, turned)
			if lane != null:
				break
		if lane == null:
			lane = build(terrain, by_feature, width, height, cells, turned)
			if save and width * height >= BattleNav.SAVE_CELLS:
				lane.write(BattleNav.user_dir.path_join(key + ".lane"))
		if _memory.size() >= KEEP:
			_memory.erase(_memory.keys()[0])
		_memory[key] = lane
	_lock.unlock()
	return lane


static func build(terrain: PackedByteArray, by_feature: PackedInt32Array, width: int, height: int, cells: int, turned: bool) -> RouteLane:
	builds += 1
	var l := RouteLane.new()
	l._shape(width, height, cells, turned)
	var n := width * height
	var base := PackedInt32Array()
	base.resize(n)
	for i in n:
		base[n - 1 - i if turned else i] = by_feature[terrain[i]]
	# Blocked cells above and left of each corner, summed.
	var row := width + 1
	var sum := PackedInt32Array()
	sum.resize(row * (height + 1))
	for y in height:
		var run := 0
		for x in width:
			run += 1 if base[y * width + x] == 0 else 0
			sum[(y + 1) * row + x + 1] = sum[y * row + x + 1] + run
	var before := (cells - 1) / 2
	var after := cells - before
	var open := PackedInt32Array()
	open.resize(n)
	for y in height:
		var y0 := maxi(y - before, 0) * row
		var y1 := mini(y + after, height) * row
		for x in width:
			var x0 := maxi(x - before, 0)
			var x1 := mini(x + after, width)
			if sum[y1 + x1] - sum[y0 + x1] - sum[y1 + x0] + sum[y0 + x0] == 0:
				var c := base[y * width + x]
				open[y * width + x] = c
				if l.min_cost == 0 or c < l.min_cost:
					l.min_cost = c
	l.costs = open
	l.room = _rings(open, width, height)
	l.regions = BattleRoute._label_regions(open, width, height)
	l.gates = RouteGates.build(open, width, height)
	return l


func _shape(width: int, height: int, cells: int, turned: bool) -> void:
	w = width
	h = height
	wide = cells
	flip = turned
	shift = Fixed.HALF if cells % 2 == 0 else 0


static func _rings(c: PackedInt32Array, width: int, height: int) -> PackedByteArray:
	var n := c.size()
	var d := PackedByteArray()
	d.resize(n)
	for i in n:
		if c[i] == 0:
			continue
		var x := i % width
		var best := 254
		if x > 0:
			best = mini(best, d[i - 1])
		if i >= width:
			best = mini(best, d[i - width])
			if x > 0:
				best = mini(best, d[i - width - 1])
			if x < width - 1:
				best = mini(best, d[i - width + 1])
		d[i] = best + 1
	for i in range(n - 1, -1, -1):
		if d[i] <= 1:
			continue
		var x := i % width
		var best := d[i] - 1
		if x < width - 1:
			best = mini(best, d[i + 1])
		if i < n - width:
			best = mini(best, d[i + width])
			if x < width - 1:
				best = mini(best, d[i + width + 1])
			if x > 0:
				best = mini(best, d[i + width - 1])
		d[i] = best + 1
	return d


## The cell of this lane a body centred on the point stands on.
func cell(x: int, y: int) -> int:
	if flip:
		x = Fixed.from_int(w) - x
		y = Fixed.from_int(h) - y
	return clampi((y - shift) >> Fixed.FRAC_BITS, 0, h - 1) * w + clampi((x - shift) >> Fixed.FRAC_BITS, 0, w - 1)


## The point a body's centre is at when it stands on cell `c`.
func point(c: int) -> PackedInt64Array:
	var x := Fixed.from_int(c % w) + Fixed.HALF + shift
	var y := Fixed.from_int(c / w) + Fixed.HALF + shift
	if flip:
		return PackedInt64Array([Fixed.from_int(w) - x, Fixed.from_int(h) - y])
	return PackedInt64Array([x, y])


## Brings gates and regions up to date (SideLane; any other lane always is).
func ready() -> void:
	pass


## The connected region cell `c` is in, -1 where it is closed.
func region_of(c: int) -> int:
	return regions[c]


func all_regions() -> PackedInt32Array:
	return regions


## Cells to the nearest closed one from the point (0 = it is closed itself).
func room_at(x: int, y: int) -> int:
	return room[cell(x, y)]


## True if a body with its centre exactly here fits: its block, and the next
## one over on each axis where it reaches more than `slack` past its own.
func fits(x: int, y: int, slack: int) -> bool:
	if flip:
		x = Fixed.from_int(w) - x
		y = Fixed.from_int(h) - y
	x -= shift
	y -= shift
	var cx := x >> Fixed.FRAC_BITS
	var cy := y >> Fixed.FRAC_BITS
	if cx >= 0 and cy >= 0 and cx < w and cy < h and room[cy * w + cx] >= 2:
		return true
	var ox := x - (cx << Fixed.FRAC_BITS) - Fixed.HALF
	var oy := y - (cy << Fixed.FRAC_BITS) - Fixed.HALF
	var sx := signi(ox) if absi(ox) > slack else 0
	var sy := signi(oy) if absi(oy) > slack else 0
	return _open(cx, cy) and (sx == 0 or _open(cx + sx, cy)) and (sy == 0 or _open(cx, cy + sy)) \
			and (sx == 0 or sy == 0 or _open(cx + sx, cy + sy))


func _open(cx: int, cy: int) -> bool:
	return costs[clampi(cy, 0, h - 1) * w + clampi(cx, 0, w - 1)] > 0


## True if the body can walk straight from one point to the other.
func clear(ax: int, ay: int, bx: int, by: int) -> bool:
	var a := cell(ax, ay)
	var b := cell(bx, by)
	if maxi(absi(a % w - b % w), absi(a / w - b / w)) < room[a]:
		return true
	return costs[a] > 0 and costs[b] > 0 and (a == b or BattleRoute._straight_ok(costs, w, a, b, 1 << 40))


## True if a body can go straight from one exact point to the other, give or
## take a corner it slides past: every cell the line between them crosses is
## open. Unlike clear, which goes from cell middle to cell middle, it stays
## true all along a way it was true for, so a unit that sets out for something
## it sees never loses sight of it.
func sees(ax: int, ay: int, bx: int, by: int) -> bool:
	var a := cell(ax, ay)
	var b := cell(bx, by)
	if maxi(absi(a % w - b % w), absi(a / w - b / w)) < room[a]:
		return true
	if costs[a] == 0 or costs[b] == 0:
		return false
	if flip:
		ax = Fixed.from_int(w) - ax
		ay = Fixed.from_int(h) - ay
		bx = Fixed.from_int(w) - bx
		by = Fixed.from_int(h) - by
	if ay > by:
		var tx := ax
		var ty := ay
		ax = bx
		ay = by
		bx = tx
		by = ty
	ax -= shift
	ay -= shift
	bx -= shift
	by -= shift
	var x := ax
	for cy in range(ay >> Fixed.FRAC_BITS, (by >> Fixed.FRAC_BITS) + 1):
		# Where the line leaves this row of cells.
		var edge := (cy + 1) << Fixed.FRAC_BITS
		var nx := bx if edge >= by else ax + Fixed.mul_ratio(bx - ax, edge - ay, by - ay)
		var row := clampi(cy, 0, h - 1) * w
		for cx in range(mini(x, nx) >> Fixed.FRAC_BITS, (maxi(x, nx) >> Fixed.FRAC_BITS) + 1):
			if costs[row + clampi(cx, 0, w - 1)] == 0:
				return false
		x = nx
	return true


# --- files -------------------------------------------------------------------

func write(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var part := "%s.%d.part" % [path, OS.get_process_id()]
	var f := FileAccess.open_compressed(part, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var([VERSION, w, h, wide, flip, min_cost, costs, room, regions, gates.to_data()])
	f.close()
	return DirAccess.rename_absolute(part, path) == OK


static func _read(path: String, width: int, height: int, cells: int, turned: bool) -> RouteLane:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return null
	var v: Variant = f.get_var()
	if not v is Array or (v as Array).size() != 10 or (v as Array).slice(0, 5) != [VERSION, width, height, cells, turned]:
		return null
	var n := width * height
	if not (v[6] is PackedInt32Array and v[7] is PackedByteArray and v[8] is PackedInt32Array) \
			or v[6].size() != n or v[7].size() != n or v[8].size() != n:
		return null
	var l := RouteLane.new()
	l._shape(width, height, cells, turned)
	l.min_cost = v[5]
	l.costs = v[6]
	l.room = v[7]
	l.regions = v[8]
	l.gates = RouteGates.from_data(v[9], width, height)
	return l if l.gates != null else null
