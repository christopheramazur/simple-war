class_name LabelLayout
extends RefCounted
## Floating-label layout (GDD 08 §8.3, sw-nlv4.12): text floating in a view
## (squad name plates, area labels, zone names) never overlaps other floating
## text. Labels are placed by priority, selected > hovered > own > enemy >
## area; each takes its first candidate rectangle that is free, else
## collapses to its glyph if it has one and that is free, else yields
## (hidden: the view does not draw it). Pure: rectangles in, states out.

const SELECTED := 4
const HOVERED := 3
const OWN := 2
const ENEMY := 1
const AREA := 0

const SHOWN := "shown"
const GLYPH := "glyph"
const HIDDEN := "hidden"


## `items`: [{"rects": Array of Rect2 (candidate places, preferred first),
## "priority": int (the constants above), "glyph": Rect2 (optional; a
## zero-size Rect2 means none), "avoid": bool (optional: the label also
## yields to `obstacles`, e.g. squad footprints under an area label)}].
## Two rectangles closer than `gap` pixels count as overlapping.
## Returns one {"state": SHOWN | GLYPH | HIDDEN, "rect": Rect2 (where it is
## drawn; Rect2() when hidden)} per item, in the order of `items`. Equal
## priorities keep input order, so the result is deterministic.
static func resolve(items: Array, obstacles: Array = [], gap: float = 1.0) -> Array:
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
		var blocks: Array = placed + obstacles if bool(it.get("avoid", false)) else placed
		var res := {"state": HIDDEN, "rect": Rect2()}
		for r: Rect2 in it.get("rects", []):
			if _free(r, blocks, gap):
				res = {"state": SHOWN, "rect": r}
				break
		var glyph: Rect2 = it.get("glyph", Rect2())
		if res["state"] == HIDDEN and glyph.has_area() and _free(glyph, blocks, gap):
			res = {"state": GLYPH, "rect": glyph}
		if res["state"] != HIDDEN:
			placed.append(res["rect"])
		out[i] = res
	return out


## Whether `r` keeps at least `gap` pixels from every rectangle in `blocks`.
static func _free(r: Rect2, blocks: Array, gap: float) -> bool:
	var g := r.grow(gap * 0.5)
	for b: Rect2 in blocks:
		if g.intersects(b.grow(gap * 0.5)):
			return false
	return true


## Whether any two of `rects` overlap (for tests and lint).
static func any_overlap(rects: Array) -> bool:
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j] as Rect2):
				return true
	return false
