class_name BattleNav
extends RefCounted
## The baked navigation data of one battlefield for one route class
## (sw-pjrr, GDD 02 §2.14 Navigation data): everything the router can know
## before anybody moves. Built once, saved with the map, and shared.
##   - costs: cost per cell (0 = impassable);
##   - regions: connected region per cell (-1 = impassable);
##   - gates: the coarse graph with its in-sector path trees (RouteGates);
##   - clearance: tenths of a metre to the nearest obstacle a formation has to
##     make room for: impassable ground more than SMALL cells long or wide.
##     Units step round anything smaller by themselves.
## costs, regions and gates also exist in the 180° planning frame (`flip`),
## whose tie-breaks mirror (sw-0nl).
##
## `of` looks in memory, then in the packages' `nav` folders (baked ahead by
## src/tools/bake_nav.gd), then in the user's cache, and bakes only when none
## has it. A bake is found by a hash of exactly what it was built from (the
## terrain, the class's costs, the size and VERSION), so an edited map can
## never pick up a stale one: it simply isn't found. It is a pure function of
## that input, so loading and baking give the same routes on every machine.
##
## Read-only once built: any number of battles, forecasts and threads share
## one. Runtime terrain changes ask for another (never saved to disk).

## Raise when the bake's content or meaning changes, so old files miss.
const VERSION: int = 1
const SHIPPED: Array[String] = ["res://data/packages/core/nav", "res://data/packages/arena/nav"]
## Maps smaller than this bake in no time and are not written to the cache.
const SAVE_CELLS: int = 4096
## Bakes kept in memory.
const KEEP: int = 24
## Clearance stops counting here (tenths of a metre): farther than any
## formation is wide, and it fits a byte.
const CLEAR_MAX: int = 250
## Obstacles up to this many cells long and wide (a pillar, a boulder) are
## left out of the clearance.
const SMALL: int = 4

static var user_dir: String = "user://nav"
static var _memory: Dictionary = {}
static var _lock: Mutex = Mutex.new()
## Bakes made (not found anywhere) since the start, for tests and tools.
static var bakes: int = 0

var w: int
var h: int
var min_cost: int
var clearance: PackedByteArray
## Indexed by frame: [the map's, the 180° one].
var costs: Array[PackedInt32Array] = []
var regions: Array[PackedInt32Array] = []
var gates: Array[RouteGates] = []


## The bake for this terrain and these costs per feature. `save` = false
## keeps a new one off the disk (terrain changed during a battle).
static func of(terrain: PackedByteArray, by_feature: PackedInt32Array, width: int, height: int, save: bool = true) -> BattleNav:
	var key := key_of(terrain, by_feature, width, height)
	_lock.lock()
	var nav: BattleNav = _memory.get(key)
	if nav == null:
		for dir in SHIPPED + [user_dir]:
			nav = read(dir.path_join(key + ".nav"), width, height)
			if nav != null:
				break
		if nav == null:
			nav = bake(terrain, by_feature, width, height)
			if save and width * height >= SAVE_CELLS:
				nav.write(user_dir.path_join(key + ".nav"))
		if _memory.size() >= KEEP:
			_memory.erase(_memory.keys()[0])
		_memory[key] = nav
	_lock.unlock()
	return nav


static func key_of(terrain: PackedByteArray, by_feature: PackedInt32Array, width: int, height: int) -> String:
	var c := HashingContext.new()
	c.start(HashingContext.HASH_SHA256)
	c.update(PackedInt32Array([VERSION, RouteGates.SECTOR, width, height, by_feature.size()]).to_byte_array())
	c.update(by_feature.to_byte_array())
	if not terrain.is_empty():
		c.update(terrain)
	return c.finish().hex_encode().left(32)


## [terrain, costs per feature, width, height] of every scenario and route
## class of a package worth a file (src/tools/bake_nav.gd and its test).
static func wanted(package: String) -> Array:
	var dirs := PackedStringArray(["res://data/packages/core"])
	if not dirs.has(package):
		dirs.append(package)
	var l := PackageLoader.load_dirs(dirs)
	var of_core := {}  # another package's folder holds only its own maps
	if dirs.size() > 1:
		for id in PackageLoader.load_dirs(dirs.slice(0, 1)).templates.ids():
			of_core[id] = true
	var out := []
	for id in l.templates.ids():
		if l.templates.kind_of(id) != "scenario" or l.templates.is_abstract(id) or of_core.has(id):
			continue
		var r := BattleRules.compile(l.templates, id)
		if not r.errors.is_empty() or r.width * r.height < SAVE_CELLS:
			continue
		for cls in r.rt_cost.size():
			out.append([r.terrain, r.rt_cost[cls], r.width, r.height])
	return out


## Forgets the bakes in memory (tests).
static func forget() -> void:
	_lock.lock()
	_memory.clear()
	_lock.unlock()


static func bake(terrain: PackedByteArray, by_feature: PackedInt32Array, width: int, height: int) -> BattleNav:
	bakes += 1
	var nav := BattleNav.new()
	nav.w = width
	nav.h = height
	var n := width * height
	var c := PackedInt32Array()
	c.resize(n)
	for i in n:
		c[i] = by_feature[terrain[i]]
		if c[i] > 0 and (nav.min_cost == 0 or c[i] < nav.min_cost):
			nav.min_cost = c[i]
	var reg := BattleRoute._label_regions(c, width, height)
	nav.clearance = _clearance(c, width, height)
	var c2 := c.duplicate()
	c2.reverse()
	var reg2 := reg.duplicate()
	reg2.reverse()
	nav.costs.assign([c, c2])
	nav.regions.assign([reg, reg2])
	nav.gates.assign([RouteGates.build(c, width, height), RouteGates.build(c2, width, height)])
	return nav


## Tenths of a metre from each cell's centre to the centre of the nearest cell
## of a large obstacle, by two sweeps of 10 / 14 steps (a little over the true distance
## off the eight directions, by 8% at most). The map's edge is no obstacle.
static func _clearance(c: PackedInt32Array, width: int, height: int) -> PackedByteArray:
	var n := width * height
	var out := PackedByteArray()
	out.resize(n)
	var walls := _large(c, width, height)
	if not walls.has(1):
		out.fill(CLEAR_MAX)
		return out
	var d := PackedInt32Array()
	d.resize(n)
	for i in n:
		if walls[i] == 1:
			continue
		var x := i % width
		var best := CLEAR_MAX
		if x > 0:
			best = mini(best, d[i - 1] + 10)
		if i >= width:
			best = mini(best, d[i - width] + 10)
			if x > 0:
				best = mini(best, d[i - width - 1] + 14)
			if x < width - 1:
				best = mini(best, d[i - width + 1] + 14)
		d[i] = best
	for i in range(n - 1, -1, -1):
		if walls[i] == 1:
			continue
		var x := i % width
		var best := d[i]
		if x < width - 1:
			best = mini(best, d[i + 1] + 10)
		if i < n - width:
			best = mini(best, d[i + width] + 10)
			if x < width - 1:
				best = mini(best, d[i + width + 1] + 14)
			if x > 0:
				best = mini(best, d[i + width - 1] + 14)
		d[i] = best
		out[i] = best
	return out


## 1 per impassable cell of an obstacle (cells touching, corners too) more
## than SMALL cells long or wide.
static func _large(c: PackedInt32Array, width: int, height: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(c.size())
	var seen := PackedByteArray()
	seen.resize(c.size())
	for first in c.size():
		if c[first] != 0 or seen[first] == 1:
			continue
		seen[first] = 1
		var cells := PackedInt32Array([first])
		var x0 := first % width
		var x1 := x0
		var y0 := first / width
		var y1 := y0
		var k := 0
		while k < cells.size():
			var x := cells[k] % width
			var y := cells[k] / width
			k += 1
			x0 = mini(x0, x)
			x1 = maxi(x1, x)
			y1 = maxi(y1, y)
			for ny in range(maxi(y - 1, 0), mini(y + 2, height)):
				for nx in range(maxi(x - 1, 0), mini(x + 2, width)):
					var q := ny * width + nx
					if c[q] == 0 and seen[q] == 0:
						seen[q] = 1
						cells.append(q)
		if maxi(x1 - x0, y1 - y0) >= SMALL:
			for q in cells:
				out[q] = 1
	return out


# --- files -------------------------------------------------------------------

## Writes the bake, whole or not at all: another game may be reading it.
func write(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var part := "%s.%d.part" % [path, OS.get_process_id()]
	var f := FileAccess.open_compressed(part, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var([VERSION, w, h, min_cost, clearance, costs[0], regions[0], gates[0].to_data(), gates[1].to_data()])
	f.close()
	return DirAccess.rename_absolute(part, path) == OK


## The bake in a file, or null when there is none or it is not one of this
## size and version (it is then baked again).
static func read(path: String, width: int, height: int) -> BattleNav:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return null
	var v: Variant = f.get_var()
	if not v is Array or (v as Array).size() != 9 or not v[0] is int or v[0] != VERSION or v[1] != width or v[2] != height:
		return null
	var n := width * height
	if not (v[4] is PackedByteArray and v[5] is PackedInt32Array and v[6] is PackedInt32Array) \
			or v[4].size() != n or v[5].size() != n or v[6].size() != n:
		return null
	var nav := BattleNav.new()
	nav.w = width
	nav.h = height
	nav.min_cost = v[3]
	nav.clearance = v[4]
	var c: PackedInt32Array = v[5]
	var reg: PackedInt32Array = v[6]
	var c2 := c.duplicate()
	c2.reverse()
	var reg2 := reg.duplicate()
	reg2.reverse()
	nav.costs.assign([c, c2])
	nav.regions.assign([reg, reg2])
	for i in 2:
		var g := RouteGates.from_data(v[7 + i], width, height)
		if g == null:
			return null
		nav.gates.append(g)
	return nav
