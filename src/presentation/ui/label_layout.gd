class_name LabelLayout
extends RefCounted
## Floating-label layout (GDD 08 §8.3, sw-nlv4.12): text floating in a view
## (squad name plates, what a mark means, area labels, zone names) never
## overlaps other floating text. Labels are placed by rank, selected >
## hovered > own > enemy > note > area > aside; each takes its first candidate
## rectangle that is free, else collapses to its glyph if it has one and that
## is free, else yields (hidden: the view does not draw it). Pure: rectangles
## in, states out.

const SELECTED := 6
const HOVERED := 5
const OWN := 4
const ENEMY := 3
## What a mark means or how much it does: an order's target, a forecast
## number, the name of an effect.
const NOTE := 2
const AREA := 1
## What is worth saying only where there is room: the ground under a squad.
const ASIDE := 0

const SHOWN := "shown"
const GLYPH := "glyph"
const HIDDEN := "hidden"

## Sides of a point or a box, for `beside`.
enum { RIGHT, LEFT, BELOW, ABOVE }


## `items`: [{"rects": Array of Rect2 (candidate places, preferred first),
## "priority": int (the ranks above), "glyph": Rect2 (optional; a zero-size
## Rect2 means none), "avoid": bool (optional: the label also yields to
## `obstacles`, e.g. squads under an area label), "clear": bool (optional: it
## takes a place clear of `obstacles` when it has one, else any free place in
## sight, else any free place),
## "own": Rect2 (optional: the obstacle it belongs to and may touch), "last":
## int (optional: the place it had before, tried first, so that a label over
## something that moves does not hop)}].
## Two rectangles closer than `gap` pixels count as overlapping. `bounds`
## (when it has an area) is what can be seen: an "avoid" label stays inside
## it, a "clear" one when it can.
## Returns one {"state": SHOWN | GLYPH | HIDDEN, "rect": Rect2 (where it is
## drawn; Rect2() when hidden), "place": int (which of `rects`; -1 none)} per
## item, in the order of `items`. Equal ranks keep input order, so the result
## is deterministic.
static func resolve(items: Array, obstacles: Array = [], gap: float = 1.0, bounds: Rect2 = Rect2()) -> Array:
	var order: Array = range(items.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var pa := int((items[a] as Dictionary).get("priority", AREA))
		var pb := int((items[b] as Dictionary).get("priority", AREA))
		return pa > pb if pa != pb else a < b)
	var placed: Array = []
	var out: Array = []
	out.resize(items.size())
	for i: int in order:
		var it: Dictionary = items[i]
		var strict := bool(it.get("avoid", false))
		var picky := strict or bool(it.get("clear", false))
		var blocks: Array = placed
		if picky:
			blocks = placed + obstacles
			blocks.erase(it.get("own"))
		var place := _first_free(it, blocks, gap, bounds if picky else Rect2())
		if place < 0 and picky and not strict:
			place = _first_free(it, placed, gap, bounds)
			if place < 0:
				place = _first_free(it, placed, gap, Rect2())
		var res := {"state": HIDDEN, "rect": Rect2(), "place": place}
		if place >= 0:
			res["state"] = SHOWN
			res["rect"] = it["rects"][place]
		else:
			var glyph: Rect2 = it.get("glyph", Rect2())
			if glyph.has_area() and _free(glyph, blocks if strict else placed, gap, Rect2()):
				res["state"] = GLYPH
				res["rect"] = glyph
		if res["state"] != HIDDEN:
			placed.append(res["rect"])
		out[i] = res
	return out


## The first of an item's places that is free, the one it had last before the
## others; -1 none.
static func _first_free(it: Dictionary, blocks: Array, gap: float, bounds: Rect2) -> int:
	var rects: Array = it.get("rects", [])
	var last := int(it.get("last", -1))
	if last >= 0 and last < rects.size() and _free(rects[last], blocks, gap, bounds):
		return last
	for i in rects.size():
		if i != last and _free(rects[i], blocks, gap, bounds):
			return i
	return -1


## Whether `r` keeps at least `gap` pixels from every rectangle in `blocks`,
## within `bounds` when they have an area.
static func _free(r: Rect2, blocks: Array, gap: float, bounds: Rect2) -> bool:
	if bounds.has_area() and not bounds.encloses(r):
		return false
	var g := r.grow(gap)
	for b: Rect2 in blocks:
		if g.intersects(b):
			return false
	return true


## Places for a text of `size` beside `box` (a point: a box without size),
## `gap` pixels off it: right, left, below and above, `first` before the
## others, then the four corners. The first four never overlap each other, so
## four texts find room round one point.
static func beside(box: Rect2, size: Vector2, gap: float = 6.0, first: int = RIGHT) -> Array:
	var c := box.get_center()
	var right := box.end.x + gap
	var left := box.position.x - gap - size.x
	var off := maxf(box.size.y * 0.5 + gap, size.y * 0.5 + 2.0)
	var below := c.y + off
	var above := c.y - off - size.y
	var at: Array = [Vector2(right, c.y - size.y * 0.5), Vector2(left, c.y - size.y * 0.5),
		Vector2(c.x - size.x * 0.5, below), Vector2(c.x - size.x * 0.5, above)]
	at.push_front(at.pop_at(first))
	at.append_array([Vector2(right, above), Vector2(right, below), Vector2(left, above), Vector2(left, below)])
	return at.map(func(p: Vector2) -> Rect2: return Rect2(p, size))


## Whether any two of `rects` overlap (for tests and lint).
static func any_overlap(rects: Array) -> bool:
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j] as Rect2):
				return true
	return false
