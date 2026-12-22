class_name HexSearch
extends RefCounted
## A cheapest-path search over a hex map from one plot, which goes on from
## where it stopped (sw-pjrr). Asking for a path searches only as far as that
## plot; the next one, for another place the mouse points at, reuses all of
## it. The answers don't depend on the order of the questions: distances grow
## outward, ties break by plot index, and what is settled stays settled.
##
## Battle tiles and avoided plots are entered only as the destination.

var from: int
var costs: PackedInt64Array  ## cost to enter each plot, -1 = impassable
var avoid: PackedByteArray  ## 1 = only as the destination; may be empty
var battles: PackedInt64Array  ## plots with a battle: likewise

var _w: int
var _h: int
var _dist := PackedInt64Array()
var _prev := PackedInt64Array()
## 1 = settled.
var _done := PackedByteArray()
## 1 = nothing goes on from this plot.
var _ends := PackedByteArray()
# Buckets of plots by distance. Every step costs at least 1, so a bucket is
# complete when its turn comes; sorted, it gives the (distance, plot) order a
# heap would, without the heap's work.
var _buckets: Dictionary = {}
var _d: int = 0


func _init(start: int, width: int, height: int, cost_of: PackedInt64Array, avoided: PackedByteArray, battle_plots: PackedInt64Array) -> void:
	from = start
	costs = cost_of
	avoid = avoided
	# A copy: the caller's may be a table's own column.
	battles = battle_plots.duplicate()
	_w = width
	_h = height
	var n := width * height
	_dist.resize(n)
	_dist.fill(-1)
	_prev.resize(n)
	_prev.fill(-1)
	_done.resize(n)
	if avoid.is_empty():
		_ends.resize(n)
	else:
		_ends = avoid.duplicate()
	for b in battles:
		_ends[b] = 1
	_ends[from] = 0
	_dist[from] = 0
	_buckets[0] = [from]


## Plots to enter from `from` to `to` (start excluded), empty if unreachable.
func path_to(to: int) -> PackedInt64Array:
	_reach(to)
	var path := PackedInt64Array()
	if _done[to] == 0:
		return path
	var at := to
	while at != from:
		path.append(at)
		at = _prev[at]
	path.reverse()
	return path


## Searches on until `to` is settled or nothing is left. A bucket is always
## finished, so the search can go on later.
func _reach(to: int) -> void:
	var w := _w
	var h := _h
	while _done[to] == 0 and not _buckets.is_empty():
		if not _buckets.has(_d):
			_d += 1
			continue
		var here: Array = _buckets[_d]
		_buckets.erase(_d)
		here.sort()
		for p: int in here:
			if _done[p] == 1:
				continue
			_done[p] = 1
			if _ends[p] == 1:
				continue
			var row := p / w
			var col := p % w
			var up := row & 1  # odd rows sit half a hex to the right
			for q: int in [p + 1 if col + 1 < w else -1, p - 1 if col > 0 else -1,
					p - w + up if row > 0 and col + up < w else -1, p - w + up - 1 if row > 0 and col + up > 0 else -1,
					p + w + up if row + 1 < h and col + up < w else -1, p + w + up - 1 if row + 1 < h and col + up > 0 else -1]:
				if q < 0 or _done[q] == 1 or costs[q] < 0:
					continue
				var c := _d + costs[q]
				if _dist[q] < 0 or c < _dist[q]:
					_dist[q] = c
					_prev[q] = p
					if _buckets.has(c):
						(_buckets[c] as Array).append(q)
					else:
						_buckets[c] = [q]
		_d += 1
