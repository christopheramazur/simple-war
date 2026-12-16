class_name BattleHeight
extends RefCounted
## Height in the battle view (Creature Arena 05 §6.1, sw-l1su.31): the
## presentation of the raised ground the sim already runs (Elevation, R7.1).
## Pure data in, drawing data out, so ContextView draws it and tests pin it.
##
## Everything is read from BattleRules.elev, which is empty unless the ruleset's
## height switch is on: a flat battle (every core battle) has no height layer,
## so nothing here draws and no unit moves. Coordinates are battlefield metres
## (one cell is one metre), except `FACE_PX` and `LIFT_PX`, which are screen
## pixels and do not scale with zoom.
##
## What it gives the view:
##   shade_image     a top-face wash per cell: lighter by 8% a level above
##                   the base, the base cells darker (so the step reads)
##   contour_segments  one thin line on each edge between two levels, on the
##                   higher cell's side (pairs of points, metres)
##   cliff_faces     a vertical face on the lower side of a drop to the south,
##                   6 px deep per level (the one side a plan view shows)
##   shadow_image    a dark patch on the cells a raised cell throws its shadow
##                   onto, down and to the right; longer the deeper the drop
##   lift_px         how far a unit on level L is drawn above its cell (8 px a
##                   level); its ground disc stays at the true cell
##
## Labels ("L1".."L3", the pennant) are drawn by ContextView with the text; no
## height is shown by colour alone.

## Unit lift per level, pixels (05 §6.1).
const LIFT_PX: float = 8.0
## Cliff face depth per level of drop, pixels (05 §6.1).
const FACE_PX: float = 6.0
## Lightness step per level for the top face (05 §6.1, about 8%).
const SHADE_PER_LEVEL: float = 0.08
## The base (level 0) cells sit this much darker once the map has raised ground.
const BASE_DARKEN: float = 0.10
const SHADOW_ALPHA: float = 0.35
const CONTOUR: Color = Color(0.08, 0.08, 0.08, 0.75)
const FACE: Color = Color(0.0, 0.0, 0.0, 0.42)
const SHADOW: Color = Color(0.0, 0.0, 0.0, 1.0)


## Whether `r` has raised ground to draw (the switch on and a level above 0).
static func active(r: Variant) -> bool:
	if not r is BattleRules:
		return false
	var rules := r as BattleRules
	return not rules.elev.is_empty() and rules.el_max > 0


## Level of cell (cx, cy); 0 off the map or with no height layer.
static func level(r: BattleRules, cx: int, cy: int) -> int:
	if r.elev.is_empty() or cx < 0 or cy < 0 or cx >= r.width or cy >= r.height:
		return 0
	return r.elev[cy * r.width + cx]


## Level of the cell under a battlefield point in metres.
static func level_at_m(r: BattleRules, p: Vector2) -> int:
	return level(r, floori(p.x), floori(p.y))


## Pixels a unit on level `lvl` is drawn above its cell.
static func lift_px(lvl: int) -> float:
	return LIFT_PX * float(lvl)


## One pixel per cell: a white wash on raised cells (alpha 8% a level), a black
## wash on the base cells once the map has any raised ground, clear otherwise.
static func shade_image(r: BattleRules) -> Image:
	var img := Image.create(maxi(r.width, 1), maxi(r.height, 1), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if not active(r):
		return img
	for y in r.height:
		for x in r.width:
			var lvl := level(r, x, y)
			if lvl > 0:
				img.set_pixel(x, y, Color(1, 1, 1, minf(SHADE_PER_LEVEL * lvl, 1.0)))
			else:
				img.set_pixel(x, y, Color(0, 0, 0, BASE_DARKEN))
	return img


## Contour lines: for each cell and each side facing a lower cell, one segment
## along that side (two points in metres, pairs in the array). Both sides of a
## raised edge are the same line, so it is drawn once, on the higher cell.
static func contour_segments(r: BattleRules) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not active(r):
		return out
	for y in r.height:
		for x in r.width:
			var lvl := level(r, x, y)
			if lvl == 0:
				continue
			# East and west sides are vertical lines; north and south horizontal.
			if x + 1 < r.width and level(r, x + 1, y) < lvl:
				out.append(Vector2(x + 1, y))
				out.append(Vector2(x + 1, y + 1))
			if x - 1 >= 0 and level(r, x - 1, y) < lvl:
				out.append(Vector2(x, y))
				out.append(Vector2(x, y + 1))
			if y + 1 < r.height and level(r, x, y + 1) < lvl:
				out.append(Vector2(x, y + 1))
				out.append(Vector2(x + 1, y + 1))
			if y - 1 >= 0 and level(r, x, y - 1) < lvl:
				out.append(Vector2(x, y))
				out.append(Vector2(x + 1, y))
	return out


## Cliff faces on a drop to the south: {"x", "y", "drop"} where the edge runs
## from (x, y) to (x + 1, y) between the raised cell (x, y - 1) and the lower
## cell (x, y), and the face hangs `drop` levels deep into the lower cell.
static func cliff_faces(r: BattleRules) -> Array:
	var out: Array = []
	if not active(r):
		return out
	for y in range(1, r.height):
		for x in r.width:
			var up := level(r, x, y - 1)
			var down := level(r, x, y)
			if up > down:
				out.append({"x": x, "y": y, "drop": up - down})
	return out


## Shadows, one pixel per cell (SHADOW at SHADOW_ALPHA, clear elsewhere). The
## light comes from the up-left, so a raised cell throws its shadow down and to
## the right. A cell is shaded when a cell `t` steps up-left stands at least `t`
## levels higher, for t = 1 up to the map's levels_max: the shadow runs as far
## as the drop is deep, and a cell is never shaded by a cell that is no higher
## than it (so a raised cell is never darkened by its own shadow).
static func shadow_image(r: BattleRules) -> Image:
	var img := Image.create(maxi(r.width, 1), maxi(r.height, 1), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if not active(r):
		return img
	for y in r.height:
		for x in r.width:
			var lvl := level(r, x, y)
			for t in range(1, r.el_levels_max + 1):
				if x - t < 0 or y - t < 0:
					break
				if level(r, x - t, y - t) - lvl >= t:
					img.set_pixel(x, y, Color(SHADOW, SHADOW_ALPHA))
					break
	return img


## Cells that carry a level label ("L2" text), row by row.
static func raised_cells(r: BattleRules) -> Array:
	var out: Array = []
	if not active(r):
		return out
	for y in r.height:
		for x in r.width:
			var lvl := level(r, x, y)
			if lvl > 0:
				out.append({"x": x, "y": y, "level": lvl})
	return out
