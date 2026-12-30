class_name FormationFit
extends RefCounted
## Fits a squad's formation to the ground its anchor stands on (sw-pjrr, GDD
## 02 §2.14 Formations fit the ground). Routes keep the anchor off walls, but
## a line 14 m wide laid over a doorway put most of its slots inside the
## wall: units then pressed against it, or circled it for good.
##
## With room for the whole formation nothing changes, and that is one read of
## the baked clearance (BattleNav). Otherwise each side of the formation is
## fitted to the room on its side:
##   - its slots draw in to the room, evenly;
##   - when that would crowd them (under TIGHT_PCT of their spacing) the side
##     folds back like a hinge, so in a narrow place both sides trail the
##     anchor as files;
##   - the room counts what lies a few metres along the leg too, less the
##     nearer it is (a 45 degree funnel), so a squad narrows on its way to a
##     doorway and opens up after it;
##   - a slot that still can't be walked to straight from the anchor comes
##     back towards it until it can.
## Every step is continuous and keeps the slots in order, so units never swap
## places, and slots stay apart, so they don't stack; separation does the rest.
## A pure function of the state: nothing saved or hashed. It works in the
## squad's own frame, so mirrored squads fit mirrored ways.

## Kept free between a slot and the wall.
const MARGIN: int = Fixed.ONE * 6 / 10
## Slots are never closer along their side than this share of their spacing.
const TIGHT_PCT: int = 55
## Metres between the places along the leg whose room is measured.
const STRIDE: int = 3 * Fixed.ONE


## The fitted slot points [x0, y0, x1, y1, ...] of squad `row` (fixed, by
## slot), or empty when its formation has all the room it needs. `c` and `s`
## are the cosine and sine of its facing, `members` its slots.
static func points(state: BattleState, row: int, members: int, c: int, s: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var st := sq.tmpl[row]
	var half := r.sq_footprint[st] / 2
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var routes := r.routes
	var nav := routes.nav(r, r.sq_route_class[st])
	if members < 2 or _clear(nav, ax, ay) >= room_needed(r, st):
		return PackedInt64Array()
	# How far the leg goes on, as far as it matters: a standing squad has none.
	var ahead := mini(half, Fixed.distance(ax, ay, sq.wx[row], sq.wy[row])) if sq.moving[row] == 1 else -1
	# A standing squad asks the same question every tick: keep the answer.
	var asked := PackedInt64Array([st, ax, ay, c, s, members, ahead])
	var kept: Array = routes.fits.get(sq.id_at(row), [])
	if not kept.is_empty() and kept[0] == asked:
		return kept[1]
	var costs := nav.costs[0]
	var left := half
	var right := half
	for d in range(-half if ahead >= 0 else 0, maxi(ahead, 0) + 1, STRIDE):
		if absi(d) >= left and absi(d) >= right:
			continue
		if d != 0 and _room(nav, ax, ay, c * signi(d), s * signi(d), absi(d)) < absi(d):
			continue  # round a corner: not on this leg
		var x := ax + Fixed.mul(d, c)
		var y := ay + Fixed.mul(d, s)
		left = mini(left, absi(d) + _room(nav, x, y, s, -c, half))
		right = mini(right, absi(d) + _room(nav, x, y, -s, c, half))
	var out := PackedInt64Array()
	out.resize(members * 2)
	var shape := r.sq_shape[st]
	var spacing := r.sq_spacing[st]
	var max_x := Fixed.from_int(r.width) - 1
	var max_y := Fixed.from_int(r.height) - 1
	for i in members:
		var lx := Formation.local_x(shape, i, members, spacing)
		var ly := Formation.local_y(shape, i, members, spacing)
		var side := left if ly < 0 else right
		if side < half:
			var far := absi(ly)
			var drawn := far * side / half
			var tight := far * TIGHT_PCT / 100
			if drawn < tight:
				# The hinge: the length lost sideways goes backwards. The right
				# side trails half a place more, so the files interleave.
				lx -= Fixed.isqrt(tight * tight - drawn * drawn)
				if ly > 0:
					lx -= (spacing * TIGHT_PCT / 200) * (tight - drawn) / tight
			ly = drawn if ly > 0 else -drawn
		var x := Fixed.clamp_fixed(ax + Fixed.mul(lx, c) - Fixed.mul(ly, s), 0, max_x)
		var y := Fixed.clamp_fixed(ay + Fixed.mul(lx, s) + Fixed.mul(ly, c), 0, max_y)
		var dist := Fixed.distance(ax, ay, x, y)
		if dist > 0:
			var free := _room(nav, ax, ay, Fixed.div(x - ax, dist), Fixed.div(y - ay, dist), dist)
			if free < dist:
				x = ax + Fixed.mul_ratio(x - ax, free, dist)
				y = ay + Fixed.mul_ratio(y - ay, free, dist)
			if costs[BattleRoute.cell_in(nav.w, nav.h, x, y)] == 0:
				var open := off_obstacle(nav, ax, ay, x, y)
				x = open[0]
				y = open[1]
		out[2 * i] = x
		out[2 * i + 1] = y
	routes.fits[sq.id_at(row)] = [asked, out]
	return out


## The clearance at which a squad template's whole formation has room, fixed
## metres. Clearance runs centre to centre and up to 8% long: 1.5 m covers
## both ends.
static func room_needed(r: BattleRules, tmpl: int) -> int:
	return r.sq_footprint[tmpl] / 2 * 108 / 100 + Fixed.ONE * 3 / 2


## A slot on impassable ground (a pillar or a boulder, which the clearance
## leaves out), moved off it towards the anchor. Callers look first, so a slot
## on open ground costs one read.
static func off_obstacle(nav: BattleNav, ax: int, ay: int, x: int, y: int) -> PackedInt64Array:
	var costs := nav.costs[0]
	var dist := Fixed.distance(ax, ay, x, y)
	var left := dist
	while left > 0:
		left = maxi(left - Fixed.ONE / 2, 0)
		var px := ax + Fixed.mul_ratio(x - ax, left, dist)
		var py := ay + Fixed.mul_ratio(y - ay, left, dist)
		if costs[BattleRoute.cell_in(nav.w, nav.h, px, py)] > 0:
			return PackedInt64Array([px, py])
	return PackedInt64Array([ax, ay])


## off_obstacle for a squad's slot point, wherever it is.
static func stand(state: BattleState, row: int, p: PackedInt64Array) -> PackedInt64Array:
	var nav := state.rules.routes.nav(state.rules, state.rules.sq_route_class[state.squads.tmpl[row]])
	if nav.costs[0][BattleRoute.cell_in(nav.w, nav.h, p[0], p[1])] > 0:
		return p
	return off_obstacle(nav, state.squads.ax[row], state.squads.ay[row], p[0], p[1])


## How far one can go from (x, y) along the unit vector (ux, uy), at most
## `most`, keeping MARGIN from the first wall: strides as long as the
## clearance allows.
static func _room(nav: BattleNav, x: int, y: int, ux: int, uy: int, most: int) -> int:
	var t := 0
	while t < most + MARGIN:
		var px := x + Fixed.mul(ux, t)
		var py := y + Fixed.mul(uy, t)
		if px < 0 or py < 0 or px >= Fixed.from_int(nav.w) or py >= Fixed.from_int(nav.h):
			return mini(maxi(t, 0), most)  # the map's edge: slots clamp there as ever
		var clear := _clear(nav, px, py)
		if clear == 0:
			return clampi(t - Fixed.ONE / 4 - MARGIN, 0, most)
		t += maxi(clear * 92 / 100 - Fixed.ONE * 3 / 2, Fixed.ONE / 4)
	return most


## Baked clearance of the cell under a point, fixed metres.
static func _clear(nav: BattleNav, x: int, y: int) -> int:
	return nav.clearance[BattleRoute.cell_in(nav.w, nav.h, x, y)] * Fixed.ONE / 10
