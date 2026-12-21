class_name OverworldPath
extends RefCounted
## Cheapest routes between plots, for drafting commander routes (GDD 02
## §2.9). Dijkstra on movement cost with ties broken by plot index, so the
## same query always gives the same path. Guards are not avoided: the player
## can see the feature but never what its forces will do (R5Q9). A battle
## tile may only be the destination (R4Q13). Costs are what `player` knows
## under fog of war (OverworldVision.known_costs); without a player, the truth.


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
	var w := r.width
	var h := r.height
	var dist := PackedInt64Array()
	dist.resize(n)
	dist.fill(-1)
	var prev := PackedInt64Array()
	prev.resize(n)
	prev.fill(-1)
	var done := PackedByteArray()
	done.resize(n)
	for row in s.engagements.count():
		var b := s.engagements.plot[row]
		if b != from and b != to:
			done[b] = 2  # a battle tile ends movement: nothing goes through it
	# Buckets of plots by distance. Every step costs at least 1, so a bucket is
	# complete when its turn comes; sorted, it gives the (distance, plot)
	# order a heap would, without the heap's work.
	var buckets := {0: [from]}
	dist[from] = 0
	var d := 0
	while not buckets.is_empty() and done[to] == 0:
		if not buckets.has(d):
			d += 1
			continue
		var here: Array = buckets[d]
		buckets.erase(d)
		here.sort()
		for p: int in here:
			if done[p] != 0:
				continue
			done[p] = 1
			if p == to:
				break
			var row := p / w
			var col := p % w
			var up := row & 1  # odd rows sit half a hex to the right
			for q: int in [p + 1 if col + 1 < w else -1, p - 1 if col > 0 else -1,
					p - w + up if row > 0 and col + up < w else -1, p - w + up - 1 if row > 0 and col + up > 0 else -1,
					p + w + up if row + 1 < h and col + up < w else -1, p + w + up - 1 if row + 1 < h and col + up > 0 else -1]:
				if q < 0 or done[q] != 0:
					continue
				var c := costs[q]
				if c < 0 or (q != to and not avoid.is_empty() and avoid[q] == 1):
					continue
				c += d
				if dist[q] < 0 or c < dist[q]:
					dist[q] = c
					prev[q] = p
					if buckets.has(c):
						(buckets[c] as Array).append(q)
					else:
						buckets[c] = [q]
		d += 1
	if dist[to] < 0:
		return PackedInt64Array()
	var path := PackedInt64Array()
	var at := to
	while at != from:
		path.append(at)
		at = prev[at]
	path.reverse()
	return path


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
