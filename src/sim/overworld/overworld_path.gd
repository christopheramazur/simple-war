class_name OverworldPath
extends RefCounted
## Cheapest routes between plots, for drafting commander routes (GDD 02
## §2.9). Dijkstra on movement cost with ties broken by plot index, so the
## same query always gives the same path. Guards are not avoided: the player
## can see the feature but never what its forces will do (R5Q9). A battle
## tile may only be the destination (R4Q13). Costs are what `player` knows
## under fog of war (OverworldVision.known_costs); without a player, the truth.
## That is why overworld searches are kept only while they hold (_search_from)
## and never baked with the map, as battlefields are (BattleNav): paths over
## the true terrain would give away what the player has not explored.

## Searches kept per state.
const SEARCHES: int = 8


## Plots to enter from `from` to `to` (start excluded, `to` included), or
## empty if unreachable or `from == to`. Plots marked 1 in `avoid` are
## never entered, except `to`.
## `costs` spares working out known_costs(s, player) again when the caller has it.
static func find(s: OverworldState, from: int, to: int, player: Variant = null, avoid: PackedByteArray = PackedByteArray(),
		costs: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	var r := s.rules
	var n := r.plot_count()
	if from == to or from < 0 or to < 0 or from >= n or to >= n:
		return PackedInt64Array()
	if costs.is_empty():
		costs = OverworldVision.known_costs(s, Perspective.omniscient() if player == null else player)
	if costs[to] < 0:
		return PackedInt64Array()
	return _search_from(s, from, costs, avoid).path_to(to)


## The search from a plot over these costs: one kept from an earlier query when
## nothing it depends on has changed, else a new one. Only the state's scratch
## (OverworldState.searches), never saved or hashed. Comparing the whole input
## is what makes it safe: what a player knows changes without notice (sight,
## memory, triggers), and a comparison costs microseconds.
static func _search_from(s: OverworldState, from: int, costs: PackedInt64Array, avoid: PackedByteArray) -> HexSearch:
	var battles := s.engagements.plot
	for i in range(s.searches.size() - 1, -1, -1):
		var k: HexSearch = s.searches[i]
		if k.from == from and k.battles == battles and k.avoid == avoid and k.costs == costs:
			s.searches.append(s.searches.pop_at(i))  # most recently used last
			return k
	var made := HexSearch.new(from, s.rules.width, s.rules.height, costs, avoid, battles)
	if s.searches.size() >= SEARCHES:
		s.searches.pop_front()
	s.searches.append(made)
	return made


## Every plot that can be entered from `from` for at most `budget` movement
## points, as `player` knows the map: plot -> cheapest cost. `from` itself
## is left out. Nothing continues past a battle tile.
static func reach(s: OverworldState, from: int, budget: int, player: Variant = null) -> Dictionary:
	var r := s.rules
	var n := r.plot_count()
	var out := {}
	if from < 0 or from >= n or budget <= 0:
		return out
	var costs := OverworldVision.known_costs(s, Perspective.omniscient() if player == null else player)
	var dist := {from: 0}
	var heap := _push(PackedInt64Array(), from)
	while not heap.is_empty():
		var key := heap[0]
		heap = _pop(heap)
		var p := key % n
		var d := key / n
		if d > int(dist[p]):
			continue
		if p != from:
			out[p] = d
			if s.engagement_at(p) >= 0:
				continue
		for q in Hex.neighbours(p, r.width, r.height):
			var c := costs[q]
			if c < 0 or d + c > budget:
				continue
			if not dist.has(q) or d + c < int(dist[q]):
				dist[q] = d + c
				heap = _push(heap, (d + c) * n + q)
	return out


## Movement points to walk `plots` in order from `from`, or -1 if a step is
## not to a neighbour or enters an impassable plot.
static func cost(s: OverworldState, from: int, plots: PackedInt64Array) -> int:
	var total := 0
	var at := from
	for p in plots:
		if p < 0 or p >= s.rules.plot_count() or not Hex.adjacent(at, p, s.rules.width):
			return -1
		var c := s.move_cost(p)
		if c < 0:
			return -1
		total += c
		at = p
	return total


# Binary min-heap on a packed array (deterministic, no floats).
static func _push(h: PackedInt64Array, v: int) -> PackedInt64Array:
	h.append(v)
	var i := h.size() - 1
	while i > 0:
		var parent := (i - 1) / 2
		if h[parent] <= h[i]:
			break
		var t := h[parent]
		h[parent] = h[i]
		h[i] = t
		i = parent
	return h


static func _pop(h: PackedInt64Array) -> PackedInt64Array:
	var last := h[h.size() - 1]
	h.resize(h.size() - 1)
	if h.is_empty():
		return h
	h[0] = last
	var i := 0
	while true:
		var l := 2 * i + 1
		var m := i
		if l < h.size() and h[l] < h[m]:
			m = l
		if l + 1 < h.size() and h[l + 1] < h[m]:
			m = l + 1
		if m == i:
			break
		var t := h[m]
		h[m] = h[i]
		h[i] = t
		i = m
	return h
