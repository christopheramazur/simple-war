class_name BattleRoute
extends RefCounted
## Routes a squad's formation anchor over the battlefield's 1 m cells.
## GDD 02 §2.14 (O1Q8), sw-ll4.4.
##
## `next_waypoint` answers one question: from this cell, heading for that
## point, where does the anchor walk in a straight line next? The squad asks
## again when it gets there. The answer depends only on the rules, the route
## class and the two cells, so it is cached here and never saved or hashed:
## a restored or forecast battle recomputes the same answers. The cache is
## not thread-safe: a forecast plans into its own copy of the rules
## (BattleRules.forecast_copy), never into the battle's own cache. What all of
## them share is the baked navigation data (BattleNav), which is read-only.
##
## Integers only. Entering a cell costs 10 (14 diagonally) times the cell's
## cost; a cost of 0 is impassable. Equal routes are broken by cell index in
## the planning frame: a side facing 180° plans on the rotated grid, so its
## tie-breaks mirror its rival's instead of favouring one compass corner
## (sw-0nl).
##
## A route class is a set of terrain costs shared by squad templates
## (BattleRules.rt_cost): each feature costs what the slowest member pays, and
## is impassable if any member can't enter it.

const STRAIGHT: int = 10
const DIAGONAL: int = 14
## A straight line may cost this much (percent) of the cell path it replaces.
## Over 100 because 14 understates a diagonal step (14.14).
const SHORTCUT_PCT: int = 103
const CACHE_MAX: int = 8192
## Goal-side sector searches kept (sw-fop9). A squad replans from each new
## waypoint to the same destination, so its goal search repeats.
const GOAL_MAX: int = 512

const _DX: Array[int] = [1, -1, 0, 0, 1, 1, -1, -1]
const _DY: Array[int] = [0, 0, 1, -1, 1, -1, 1, -1]

## ((frame * classes + class) * n + start) * n + goal -> waypoint cell * 2
## + (1 if it is the goal). Cells are in the planning frame, so a flipped
## plan never reuses an unflipped one.
var _cache: Dictionary = {}
## (frame, class, goal cell) -> RouteGates.search from that goal: a pure
## function of the costs, so a hit answers exactly what a search would.
var _goal_trees: Dictionary = {}
## Route class -> its baked navigation data (BattleNav), shared and read-only.
var _navs: Dictionary = {}
## FormationFit's last answer per squad ID, with what it was asked.
var fits: Dictionary = {}
## Plans made (cache misses), for tests and profiling.
var plans: int = 0
## Cell-search buffers, reused by every plan (this instance is never shared
## between threads: forecasts plan into their own copy).
var _g := PackedInt32Array()
var _from := PackedInt32Array()
var _closed := PackedByteArray()


## [x, y, final] in fixed point. `final` is 1 when x, y is where the squad
## stops: the destination itself, or the nearest cell it can reach.
## `frame` is the side's facing: at ANGLE_HALF the whole plan (costs, start,
## goal, tie-breaks) runs in the 180°-rotated player-canonical frame and the
## answer rotates back, so mirrored seats take mirrored detours (sw-0nl).
## Other facings plan unrotated.
func next_waypoint(r: BattleRules, route_class: int, from_x: int, from_y: int, to_x: int, to_y: int, frame: int = 0) -> PackedInt64Array:
	var w := r.width
	var n := w * r.height
	var flip := frame == Fixed.ANGLE_HALF
	var baked := nav(r, route_class)
	var costs := baked.costs[1 if flip else 0]
	var regions := baked.regions[1 if flip else 0]
	var start := _cell(r, from_x, from_y, flip)
	var goal := _cell(r, to_x, to_y, flip)
	if costs[start] == 0:
		# Standing where it can't be (a map change, a spawn): step out first.
		var out := _nearest(r, costs, PackedInt32Array(), start, -1)
		if out < 0:
			return PackedInt64Array([to_x, to_y, 1])
		return _centre((n - 1 - out) if flip else out, w, 0)
	var exact := true
	if costs[goal] == 0 or regions[goal] != regions[start]:
		goal = _nearest(r, costs, regions, goal, regions[start])
		exact = false
	if goal == start:
		return PackedInt64Array([to_x, to_y, 1]) if exact else _centre((n - 1 - goal) if flip else goal, w, 1)
	var key := (((1 if flip else 0) * r.rt_cost.size() + route_class) * n + start) * n + goal
	var hit: int = _cache.get(key, -1)
	if hit < 0:
		if _cache.size() >= CACHE_MAX:
			_cache.clear()
		hit = _plan_hierarchical(r, route_class, flip, costs, start, goal)
		if hit < 0:
			# Unreachable (cannot happen within one region). Stop where we stand.
			return PackedInt64Array([to_x, to_y, 1])
		_cache[key] = hit
		plans += 1
	if hit & 1 == 1 and exact:
		return PackedInt64Array([to_x, to_y, 1])
	var cell := hit >> 1
	return _centre((n - 1 - cell) if flip else cell, w, hit & 1)


## True if the anchor of this route class can walk straight from one point to
## the other: every cell on the line passable, no corner cut (sw-txnj.5: a
## short chase skips the planner). `flip`: read in the frame of a side that
## faces 180° (_cell).
func straight_clear(r: BattleRules, route_class: int, from_x: int, from_y: int, to_x: int, to_y: int, flip: bool = false) -> bool:
	var costs := _costs_of(r, route_class, flip)
	var a := _cell(r, from_x, from_y, flip)
	var b := _cell(r, to_x, to_y, flip)
	if a == b:
		return costs[a] > 0
	return _straight_ok(costs, r.width, a, b, 1 << 40)


## True if the route class can stand on the cell under (x, y), which must lie
## on the battlefield (sw-txnj.13: spread points must be enterable). `flip`
## as for straight_clear.
func passable(r: BattleRules, route_class: int, x: int, y: int, flip: bool = false) -> bool:
	if r.fog != null:
		# Terrain a fork of a battle holds may be a picture nobody has baked.
		var c := _cell(r, x, y, flip)
		return r.rt_cost[route_class][r.terrain[r.terrain.size() - 1 - c if flip else c]] > 0
	return _costs_of(r, route_class, flip)[_cell(r, x, y, flip)] > 0


## The cell under a point, with `flip` on the map turned half round (the frame
## of a side facing 180°). The point is turned, not its cell: a point on the
## line between two cells belongs to the farther one as each side sees it, so
## two sides that walk to one zone centre (a whole number, so the corner of
## four cells) aim for mirrored cells (GDD 02 §2.4, Fair sides).
static func _cell(r: BattleRules, x: int, y: int, flip: bool = false) -> int:
	if flip:
		return cell_in(r.width, r.height, Fixed.from_int(r.width) - x, Fixed.from_int(r.height) - y)
	return cell_in(r.width, r.height, x, y)


## The cell of a w x h map under a point, clamped to the map.
static func cell_in(w: int, h: int, x: int, y: int) -> int:
	return clampi(Fixed.to_int_floor(y), 0, h - 1) * w + clampi(Fixed.to_int_floor(x), 0, w - 1)


static func _centre(cell: int, w: int, final: int) -> PackedInt64Array:
	@warning_ignore("integer_division")
	return PackedInt64Array([Fixed.from_int(cell % w) + Fixed.ONE / 2, Fixed.from_int(cell / w) + Fixed.ONE / 2, final])


## Fetches every route class's navigation data, so the copies made for
## forecasts on worker threads (IntentForecast.job) already hold it. Call it
## on the caller's thread, before the job runs (sw-0nl).
func warm(r: BattleRules) -> void:
	for cls in r.rt_cost.size():
		nav(r, cls)


## A planner on the same navigation data that has made no plans yet.
func bare_copy() -> BattleRoute:
	var c := BattleRoute.new()
	c._navs = _navs.duplicate()
	c._lanes = _lanes.duplicate()
	return c


# --- lanes (GDD 02 §2.16 Narrow gaps, sw-ln92.3) -------------------------------

## (route class, width, turned) -> RouteLane, shared and read-only.
var _lanes: Dictionary = {}
## The same key -> {start * cells + goal: waypoint * 2 + final}, and {goal
## cell: its sector search}, as _cache and _goal_trees hold them.
var _lane_plans: Dictionary = {}
var _lane_goals: Dictionary = {}
## (class, width and frame, region, goal cell) -> the open cell of that region
## nearest the goal.
var _lane_near: Dictionary = {}


func lane(r: BattleRules, route_class: int, cells: int, flip: bool) -> RouteLane:
	var key := Vector3i(route_class, cells, 1 if flip else 0)
	var found: RouteLane = _lanes.get(key)
	if found == null:
		found = RouteLane.of(r.terrain, r.rt_cost[route_class], r.width, r.height, cells, flip, not r.terrain_changed)
		_lanes[key] = found
	return found


## The next leg of a body as wide as `ln` from one point to another:
## [x, y, final, short, stop x, stop y]. `final` is 1 when this leg ends where
## the walk stops. `short` is how far that is from the destination (fixed m)
## when it can't stand on it, 0 when it can.
## A body that stands where the lane is closed steps out to the nearest open
## place that one of its units, on its lane `body`, walks to straight: only
## [x, y, 0, 0]. With none near, empty.
func lane_leg(r: BattleRules, route_class: int, ln: RouteLane, body: RouteLane, from_x: int, from_y: int, to_x: int, to_y: int) -> PackedInt64Array:
	var n := ln.w * ln.h
	var key := Vector3i(route_class, ln.wide, 1 if ln.flip else 0)
	var start := ln.cell(from_x, from_y)
	if ln.costs[start] == 0:
		return _step_out(ln, body, from_x, from_y, start, 2 * ln.wide + 2)
	var goal := ln.cell(to_x, to_y)
	var region := ln.region_of(start)
	var exact := ln.costs[goal] > 0 and ln.region_of(goal) == region
	if not exact:
		var ask := Vector4i(key.x, ln.wide * 2 + key.z, region, goal)
		var near: int = _lane_near.get(ask, -1)
		if near < 0:
			near = _nearest(r, ln.costs, ln.all_regions(), goal, region)
			_lane_near[ask] = near
		goal = near
	var stop := PackedInt64Array([to_x, to_y]) if exact else ln.point(goal)
	var short := 0 if exact else maxi(Fixed.distance(stop[0], stop[1], to_x, to_y), 1)
	if goal == start:
		return PackedInt64Array([stop[0], stop[1], 1, short, stop[0], stop[1]])
	var known: Dictionary = _lane_plans.get_or_add(key, {})
	var hit: int = known.get(start * n + goal, -1)
	if hit < 0:
		if known.size() >= CACHE_MAX:
			known.clear()
		hit = _plan_lane(ln, key, start, goal)
		if hit < 0:
			return PackedInt64Array([from_x, from_y, 1, short, from_x, from_y])
		known[start * n + goal] = hit
		plans += 1
	if hit & 1 == 1:
		return PackedInt64Array([stop[0], stop[1], 1, short, stop[0], stop[1]])
	var at := ln.point(hit >> 1)
	return PackedInt64Array([at[0], at[1], 0, short, stop[0], stop[1]])


func _plan_lane(ln: RouteLane, key: Vector3i, start: int, goal: int) -> int:
	ln.ready()
	var goals: Dictionary = _lane_goals.get_or_add(key, {})
	var search: Array = goals.get(goal, [])
	if search.is_empty():
		if goals.size() >= GOAL_MAX:
			goals.clear()
		search = ln.gates.search(ln.costs, goal)
		goals[goal] = search
	var path := ln.gates.plan(ln.costs, start, goal, search)
	if not path.is_empty():
		return _waypoint(ln.costs, ln.w, start, path)
	return _plan(ln.costs, ln.w, ln.h, start, goal, ln.min_cost)


## How far it is along the lane from one point to where a walk to the other
## stops, fixed metres.
func lane_length(r: BattleRules, route_class: int, ln: RouteLane, body: RouteLane, from_x: int, from_y: int, to_x: int, to_y: int) -> int:
	var total := 0
	for _leg in 256:
		var leg := lane_leg(r, route_class, ln, body, from_x, from_y, to_x, to_y)
		if leg.is_empty():
			break
		total += Fixed.distance(from_x, from_y, leg[0], leg[1])
		from_x = leg[0]
		from_y = leg[1]
		if leg[2] == 1:
			break
	return total


## lane_leg's answer from a closed cell of `ln`: rings of cells, then straight
## distance, then cell index, all in the lane's frame.
static func _step_out(ln: RouteLane, body: RouteLane, x: int, y: int, start: int, reach: int) -> PackedInt64Array:
	var cx := start % ln.w
	var cy := start / ln.w
	for ring in range(1, reach + 1):
		var best := PackedInt64Array()
		var best_d := 0
		for qy in range(maxi(cy - ring, 0), mini(cy + ring, ln.h - 1) + 1):
			for qx in range(maxi(cx - ring, 0), mini(cx + ring, ln.w - 1) + 1):
				if maxi(absi(qx - cx), absi(qy - cy)) != ring or ln.costs[qy * ln.w + qx] == 0:
					continue
				var d := (qx - cx) * (qx - cx) + (qy - cy) * (qy - cy)
				if not best.is_empty() and d >= best_d:
					continue
				var p := ln.point(qy * ln.w + qx)
				if ln == body or body.clear(x, y, p[0], p[1]):
					best = PackedInt64Array([p[0], p[1], 0, 0])
					best_d = d
		if not best.is_empty():
			return best
	return PackedInt64Array()




## Route replans a battle may spend per beat (BattleRules.beat_ticks) on squads whose legs a terrain
## change has cut (sw-l1su.5, arena 05 R9.5). The same budget as the firing
## position search.
const REPLAN_BUDGET: int = 2


## Drops the navigation data and plans of the route
## classes whose costs a terrain change altered (sw-l1su.5, G1). Plans and
## goal searches are keyed by class in part and are cheap to rebuild, so
## they are cleared whole when any class is dropped. A cache: answers after
## the call equal a fresh planner's on the same terrain (test T16).
func invalidate(route_classes: PackedInt64Array) -> void:
	if route_classes.is_empty():
		return
	for cls in route_classes:
		_navs.erase(cls)
	_cache.clear()
	_goal_trees.clear()
	fits.clear()
	for key: Vector3i in _lanes.keys():
		if route_classes.has(key.x):
			_lanes.erase(key)
	_lane_plans.clear()
	_lane_goals.clear()
	_lane_near.clear()


## A copy that starts from this cache's answers (they depend only on the
## rules and cells, so a copy answers the same) but writes its own: for a
## re-simulation on the caller's thread (BattleCursor).
func fork() -> BattleRoute:
	var c := bare_copy()
	c._cache = _cache.duplicate()
	c._goal_trees = _goal_trees.duplicate()
	c._lane_plans = _lane_plans.duplicate(true)
	c._lane_near = _lane_near.duplicate()
	return c


## The gate graph for a route class in a frame.
func _gates_of(r: BattleRules, route_class: int, flip: bool = false) -> RouteGates:
	return nav(r, route_class).gates[1 if flip else 0]


## Plans start -> goal over the gate graph first (RouteGates.plan): the path
## is stitched from baked in-sector trees, so no cell search runs over the
## map. Falls back to the full cell search when the gate graph has no route
## (same sector, or no gate path). Returns waypoint cell * 2 + (1 if it is
## the goal), or -1 if the goal cannot be reached.
func _plan_hierarchical(r: BattleRules, route_class: int, flip: bool, costs: PackedInt32Array, start: int, goal: int) -> int:
	var gates := _gates_of(r, route_class, flip)
	var key := ((1 if flip else 0) * r.rt_cost.size() + route_class) * r.width * r.height + goal
	var goal_search: Array = _goal_trees.get(key, [])
	if goal_search.is_empty():
		if _goal_trees.size() >= GOAL_MAX:
			_goal_trees.clear()
		goal_search = gates.search(costs, goal)
		_goal_trees[key] = goal_search
	var path := gates.plan(costs, start, goal, goal_search)
	if not path.is_empty():
		return _waypoint(costs, r.width, start, path)
	return _plan(costs, r.width, r.height, start, goal, nav(r, route_class).min_cost)


## The waypoint on a cell path (`path` runs start -> goal, start excluded):
## the farthest cell the anchor can walk straight to within the path's cost.
## Same rule as the cell search's answer.
static func _waypoint(costs: PackedInt32Array, w: int, start: int, path: PackedInt32Array) -> int:
	var last := path.size() - 1
	var cum := PackedInt32Array()
	cum.resize(path.size())
	var acc := 0
	var prev := start
	for i in path.size():
		var c := path[i]
		var dx := absi(c % w - prev % w)
		@warning_ignore("integer_division")
		var dy := absi(c / w - prev / w)
		acc += (DIAGONAL if dx == 1 and dy == 1 else STRAIGHT) * costs[c]
		cum[i] = acc
		prev = c
	for i in range(last, -1, -1):
		if _straight_ok(costs, w, start, path[i], cum[i]):
			return path[i] * 2 + (1 if i == last else 0)
	return path[0] * 2 + (1 if last == 0 else 0)


## The baked navigation data of a route class on this terrain (BattleNav).
## This planner only remembers which one it uses: the bake itself is shared.
func nav(r: BattleRules, route_class: int) -> BattleNav:
	var found: BattleNav = _navs.get(route_class)
	if found == null:
		found = BattleNav.of(r.terrain, r.rt_cost[route_class], r.width, r.height, not r.terrain_changed)
		_navs[route_class] = found
	return found


func _costs_of(r: BattleRules, route_class: int, flip: bool = false) -> PackedInt32Array:
	return nav(r, route_class).costs[1 if flip else 0]


## Numbers each connected passable region (4-neighbour, which is what the
## no-corner-cutting rule for diagonal steps allows). Impassable cells get -1.
static func _label_regions(costs: PackedInt32Array, w: int, h: int) -> PackedInt32Array:
	var n := w * h
	var regions := PackedInt32Array()
	regions.resize(n)
	regions.fill(-1)
	var stack := PackedInt32Array()
	var next_region := 0
	for seed_cell in n:
		if costs[seed_cell] == 0 or regions[seed_cell] >= 0:
			continue
		regions[seed_cell] = next_region
		stack.append(seed_cell)
		while not stack.is_empty():
			var c := stack[stack.size() - 1]
			stack.remove_at(stack.size() - 1)
			var x := c % w
			if x > 0 and costs[c - 1] > 0 and regions[c - 1] < 0:
				regions[c - 1] = next_region
				stack.append(c - 1)
			if x < w - 1 and costs[c + 1] > 0 and regions[c + 1] < 0:
				regions[c + 1] = next_region
				stack.append(c + 1)
			if c >= w and costs[c - w] > 0 and regions[c - w] < 0:
				regions[c - w] = next_region
				stack.append(c - w)
			if c < n - w and costs[c + w] > 0 and regions[c + w] < 0:
				regions[c + w] = next_region
				stack.append(c + w)
		next_region += 1
	return regions


## The passable cell nearest to `cell` (in `region`, or any if region < 0):
## the closest ring of cells around it that has one, then the least straight
## distance, then the lowest cell index. -1 if there is none.
static func _nearest(r: BattleRules, costs: PackedInt32Array, regions: PackedInt32Array, cell: int, region: int) -> int:
	var w := r.width
	var h := r.height
	var cx := cell % w
	@warning_ignore("integer_division")
	var cy := cell / w
	for ring in range(1, maxi(w, h)):
		var best := -1
		var best_d := 0
		for y in range(maxi(cy - ring, 0), mini(cy + ring, h - 1) + 1):
			var edge_row := absi(y - cy) == ring
			var x := maxi(cx - ring, 0)
			while x <= mini(cx + ring, w - 1):
				if edge_row or absi(x - cx) == ring:
					var c := y * w + x
					if costs[c] > 0 and (region < 0 or regions[c] == region):
						var d := (x - cx) * (x - cx) + (y - cy) * (y - cy)
						if best < 0 or d < best_d:
							best = c
							best_d = d
					x += 1
				else:
					# Inside the ring on this row: jump to its right edge.
					x = cx + ring
		if best >= 0:
			return best
	return -1


## A* from start to goal (both passable, same region), then the farthest
## cell on that path the anchor can walk straight to at no more than the
## path's cost. Returns waypoint cell * 2 + (1 if it is the goal).
func _plan(costs: PackedInt32Array, w: int, h: int, start: int, goal: int, min_cost: int) -> int:
	var n := w * h
	var gx := goal % w
	@warning_ignore("integer_division")
	var gy := goal / w
	if _g.size() != n:
		_g.resize(n)
		_from.resize(n)
		_closed.resize(n)
	_g.fill(-1)
	_closed.fill(0)
	var heap := PackedInt64Array()
	_g[start] = 0
	heap.append(start)
	while not heap.is_empty():
		var c := int(_pop(heap) % n)
		if _closed[c] == 1:
			continue
		_closed[c] = 1
		if c == goal:
			break
		var x := c % w
		@warning_ignore("integer_division")
		var y := c / w
		for d in 8:
			var nx := x + _DX[d]
			var ny := y + _DY[d]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var nc := ny * w + nx
			if _closed[nc] == 1 or costs[nc] == 0:
				continue
			# No cutting corners: a diagonal step needs both sides open.
			if d >= 4 and (costs[y * w + nx] == 0 or costs[ny * w + x] == 0):
				continue
			var ng := _g[c] + (DIAGONAL if d >= 4 else STRAIGHT) * costs[nc]
			if _g[nc] >= 0 and ng >= _g[nc]:
				continue
			_g[nc] = ng
			_from[nc] = c
			var ax := absi(nx - gx)
			var ay := absi(ny - gy)
			var estimate := (STRAIGHT * maxi(ax, ay) + (DIAGONAL - STRAIGHT) * mini(ax, ay)) * min_cost
			_push(heap, (ng + estimate) * n + nc)
	if _g[goal] < 0:
		return -1
	var path := PackedInt32Array()
	var at := goal
	while at != start:
		path.append(at)
		at = _from[at]
	# path runs goal -> first step; walk it from the far end.
	for i in path.size() - 1:
		if _straight_ok(costs, w, start, path[i], _g[path[i]]):
			return path[i] * 2 + (1 if i == 0 else 0)
	return path[path.size() - 1] * 2 + (1 if path.size() == 1 else 0)


## True if the straight line between two cell centres stays on passable
## cells, cuts no corner, and costs no more than `budget` (the cell path's
## cost) allowing SHORTCUT_PCT.
static func _straight_ok(costs: PackedInt32Array, w: int, a: int, b: int, budget: int) -> bool:
	var ax := a % w
	@warning_ignore("integer_division")
	var ay := a / w
	var dx := b % w - ax
	@warning_ignore("integer_division")
	var dy := b / w - ay
	var steps := 2 * maxi(absi(dx), absi(dy))
	var total := 0
	var px := ax
	var py := ay
	for i in range(1, steps + 1):
		@warning_ignore("integer_division")
		var x := ((2 * ax + 1) * steps + 2 * dx * i) / (2 * steps)
		@warning_ignore("integer_division")
		var y := ((2 * ay + 1) * steps + 2 * dy * i) / (2 * steps)
		var cost := costs[y * w + x]
		if cost == 0:
			return false
		if x != px and y != py and (costs[py * w + x] == 0 or costs[y * w + px] == 0):
			return false
		total += cost
		px = x
		py = y
	# Length in tenths of a metre, times the average cost along the line.
	var length := Fixed.length(Fixed.from_int(dx), Fixed.from_int(dy)) * STRAIGHT / Fixed.ONE
	@warning_ignore("integer_division")
	return length * total / steps * 100 <= budget * SHORTCUT_PCT


# A binary min-heap of ints in a packed array.
static func _push(heap: PackedInt64Array, key: int) -> void:
	var i := heap.size()
	heap.append(key)
	while i > 0:
		@warning_ignore("integer_division")
		var parent := (i - 1) / 2
		if heap[parent] <= key:
			break
		heap[i] = heap[parent]
		i = parent
	heap[i] = key


static func _pop(heap: PackedInt64Array) -> int:
	var top := heap[0]
	var last := heap[heap.size() - 1]
	heap.remove_at(heap.size() - 1)
	var size := heap.size()
	if size == 0:
		return top
	var i := 0
	while true:
		var child := 2 * i + 1
		if child >= size:
			break
		if child + 1 < size and heap[child + 1] < heap[child]:
			child += 1
		if heap[child] >= last:
			break
		heap[i] = heap[child]
		i = child
	heap[i] = last
	return top
