class_name SideGates
extends RouteGates
## The gate graph of one side's picture of the ground (SideLane; sw-ln92.12).
## The same graph RouteGates.build makes, kept up to date sector by sector as
## the picture changes, because building one takes a third of a second. A
## node's search tree is made when a plan first reaches it, and shared by every
## lane with the same cells in that sector.

const KEEP: int = 4096

## Sector contents -> {root cell in it: search}. The searches are read-only.
static var _memory: Dictionary = {}
static var _lock: Mutex = Mutex.new()

## Border (sector * 2, + 1 for its lower one) -> the gate pairs across it.
var _borders: Dictionary = {}
## Per sector: {root: search}, or null until asked for.
var _trees: Array = []
## Per sector: the connected part each of its cells is in (empty: all in one).
var _parts: Array = []
## Part (sector * 256 + number) -> the part it joins; missing: itself.
var _joined: Dictionary = {}


static func start(width: int, height: int) -> SideGates:
	var g := SideGates.new()
	g.w = width
	g.h = height
	g.sx = (width + SECTOR - 1) / SECTOR
	g.sy = (height + SECTOR - 1) / SECTOR
	g.lazy = true
	g._trees.resize(g.sx * g.sy)
	g._parts.resize(g.sx * g.sy)
	return g


func fork() -> SideGates:
	var c := SideGates.new()
	c.w = w
	c.h = h
	c.sx = sx
	c.sy = sy
	c.lazy = true
	c.price = price
	c.node_cell = node_cell.duplicate()
	c.node_sector = node_sector.duplicate()
	c.node_partner = node_partner.duplicate()
	c.node_cross_cost = node_cross_cost.duplicate()
	c.node_tree = node_tree.duplicate()
	c.sector_nodes = sector_nodes.duplicate()
	c.intra_to = intra_to.duplicate()
	c.intra_cost = intra_cost.duplicate()
	c._borders = _borders.duplicate()
	c._trees = _trees.duplicate()
	c._parts = _parts.duplicate()
	c._joined = _joined.duplicate()
	return c


## Brings the graph up to date with `costs`, which changed only in `dirty`.
func refresh(costs: PackedInt32Array, dirty: Array) -> void:
	var borders := {}
	for s: int in dirty:
		_trees[s] = null
		_parts[s] = _split(costs, s)
		borders[2 * s] = true
		borders[2 * s + 1] = true
		if s % sx > 0:
			borders[2 * (s - 1)] = true
		if s >= sx:
			borders[2 * (s - sx) + 1] = true
	for b: int in borders:
		_borders[b] = _pairs(costs, b)
	var pairs := PackedInt64Array()
	for b: int in _borders:
		pairs.append_array(_borders[b])
	pairs.sort()
	var n := w * h
	var nn := 2 * pairs.size()
	node_cell.resize(nn)
	node_partner.resize(nn)
	node_sector.resize(nn)
	node_cross_cost.resize(nn)
	var members := []
	for s in sx * sy:
		members.append([])
	_joined.clear()
	for k in pairs.size():
		var a := pairs[k] / n
		var b := pairs[k] % n
		var sa := sector_of(a)
		var sb := sector_of(b)
		var i := 2 * k
		node_cell[i] = a
		node_cell[i + 1] = b
		node_partner[i] = i + 1
		node_partner[i + 1] = i
		node_sector[i] = sa
		node_sector[i + 1] = sb
		node_cross_cost[i] = BattleRoute.STRAIGHT * costs[b]
		node_cross_cost[i + 1] = BattleRoute.STRAIGHT * costs[a]
		(members[sa] as Array).append(i)
		(members[sb] as Array).append(i + 1)
		var pa := part_of(a)
		var pb := part_of(b)
		if pa != pb:
			_joined[maxi(pa, pb)] = mini(pa, pb)
	sector_nodes = members
	for all: Array in [node_tree, intra_to, intra_cost]:
		all.clear()
		all.resize(nn)


## The connected region a passable cell is in: two cells are in the same one
## exactly when a body can walk between them.
func part_of(cell: int) -> int:
	var s := sector_of(cell)
	var parts: PackedByteArray = _parts[s]
	var p := s * 256 + (0 if parts.is_empty() else parts[local_of(cell)])
	while _joined.has(p):
		p = _joined[p]
	return p


func _reach(costs: PackedInt32Array, v: int) -> void:
	var s := node_sector[v]
	var found := _search_from(costs, s, node_cell[v])
	var dist: PackedInt32Array = found[0]
	var to := PackedInt32Array()
	var cost := PackedInt32Array()
	for j: int in sector_nodes[s]:
		if j != v:
			var d := dist[local_of(node_cell[j])]
			if d >= 0:
				to.append(j)
				cost.append(d)
	node_tree[v] = found[1]
	intra_to[v] = to
	intra_cost[v] = cost


func _search_from(costs: PackedInt32Array, s: int, cell: int) -> Array:
	var root := local_of(cell)
	if _trees[s] == null:
		var key := PackedInt32Array([_sw(s)])
		key.append_array(_cells(costs, s))
		_lock.lock()
		if _memory.size() >= KEEP:
			_memory.clear()
		_trees[s] = _memory.get_or_add(key, {})
		_lock.unlock()
	var trees: Dictionary = _trees[s]
	_lock.lock()
	var found: Array = trees.get(root, [])
	_lock.unlock()
	if found.is_empty():
		found = search(costs, cell)
		_lock.lock()
		trees[root] = found
		_lock.unlock()
	return found


func _cells(costs: PackedInt32Array, s: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x0 := _x0(s)
	var sw := _sw(s)
	for y in range(_y0(s), _y0(s) + _sh(s)):
		out.append_array(costs.slice(y * w + x0, y * w + x0 + sw))
	return out


## The connected parts of a sector, by its local cells (255: closed), or empty
## when nothing in it is closed.
func _split(costs: PackedInt32Array, s: int) -> PackedByteArray:
	var sw := _sw(s)
	var cells := _cells(costs, s)
	var parts := PackedByteArray()
	if not cells.has(0):
		return parts
	parts.resize(cells.size())
	parts.fill(255)
	var next := 0
	var stack := PackedInt32Array()
	for first in cells.size():
		if cells[first] == 0 or parts[first] != 255:
			continue
		parts[first] = next
		stack.append(first)
		while not stack.is_empty():
			var c := stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			var x := c % sw
			for q: int in [c - 1 if x > 0 else -1, c + 1 if x < sw - 1 else -1, c - sw, c + sw]:
				if q >= 0 and q < cells.size() and cells[q] > 0 and parts[q] == 255:
					parts[q] = next
					stack.append(q)
		next += 1
	return parts


## The gates across one border, as RouteGates.build finds them.
func _pairs(costs: PackedInt32Array, border: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	var s := border / 2
	var down := border % 2 == 1
	if (s / sx == sy - 1) if down else (s % sx == sx - 1):
		return out
	var along := 1 if down else w
	var over := w if down else 1
	var first := ((_y0(s) + SECTOR - 1) * w + _x0(s)) if down else (_y0(s) * w + _x0(s) + SECTOR - 1)
	var long := _sw(s) if down else _sh(s)
	var k := 0
	while k < long:
		var a := costs[first + k * along]
		var b := costs[first + k * along + over]
		var from := k
		k += 1
		if a == 0 or b == 0:
			continue
		while k < long and costs[first + k * along] == a and costs[first + k * along + over] == b:
			k += 1
		var at := first + (from + (k - 1 - from) / 2) * along
		out.append(at * w * h + at + over)
	return out
