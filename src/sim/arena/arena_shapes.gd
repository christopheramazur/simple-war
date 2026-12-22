class_name ArenaShapes
extends RefCounted
## Creature Arena area shapes and target sets (sw-l1su.15; arena 02 §2.3,
## build step 1, gaps G-1 and G-12). Pure integer geometry over fixed values
## (Fixed.ONE is one metre): no floats, no state, no reads of the battle.
##
## - line, cone and ring are the arena's new shapes. circle is the sim's point
##   burst test (Fixed.distance <= radius), unchanged, so Abilities._burst keeps
##   its circle path. Nothing calls this module from the battle yet: wiring the
##   shapes into _burst is build step 4.
## - A cone's table value cos2 is data (500 for a 90-degree arc, 750 for 60,
##   883 for 40, in thousandths). The caller passes it in; this module holds no table.
## - Ranges: coordinates and lengths up to about 100 metres (see cone_hit).
## - Target sets: which creatures an aim or an affects filter touches, given the
##   user and the creature (is_user, same_side). Decisions (sw-l1su.15): ally
##   excludes the user, all_allies includes it (02 §2.3 "every creature on that
##   side"), and self is the user alone.


## A vector's dot product, in fixed value (ONE-scale), with defined rounding.
static func _dot(ax: int, ay: int, bx: int, by: int) -> int:
	return Fixed.round_div(ax * bx + ay * by, Fixed.ONE)


## A vector's cross product (z component), in fixed value (ONE-scale).
static func _cross(ax: int, ay: int, bx: int, by: int) -> int:
	return Fixed.round_div(ax * by - ay * bx, Fixed.ONE)


## Squared length, in fixed value (ONE-scale).
static func _sq(x: int, y: int) -> int:
	return Fixed.round_div(x * x + y * y, Fixed.ONE)


## Line (02 §2.3): the creature's centre is ahead of the user (projection > 0),
## no further than `length` along the aim, and no further than width / 2 from
## the aim's centreline. Both limits are inclusive. The aim may be any non-zero
## vector; only its direction matters. A zero aim hits nothing.
static func line_hit(ux: int, uy: int, aim_x: int, aim_y: int, length: int, width: int, px: int, py: int) -> bool:
	var alen := Fixed.length(aim_x, aim_y)
	if alen == 0:
		return false
	var vx := px - ux
	var vy := py - uy
	var along := _dot(vx, vy, aim_x, aim_y)
	if along <= 0 or along > Fixed.mul(length, alen):
		return false
	# |cross| / |aim| <= width / 2, cleared of the division by |aim|.
	return absi(_cross(vx, vy, aim_x, aim_y)) <= Fixed.round_div(width * alen, 2 * Fixed.ONE)


## Cone (02 §2.3): the creature is within `radius` of the user, ahead of it
## (dot > 0), and within the arc around the aim. `cos2` is cos^2 of the half
## arc in thousandths: the test is dot^2 * 1000 >= cos2 * |v|^2 * |aim|^2, so
## no square root is taken. Both limits are inclusive. A zero aim hits nothing.
##
## Overflow bound: with raw values near 100 metres (6.5 * 10^6), dot^2 * 1000
## and cos2 * vsq * asq stay near 10^17, under 2^63.
static func cone_hit(ux: int, uy: int, aim_x: int, aim_y: int, radius: int, cos2: int, px: int, py: int) -> bool:
	var asq := _sq(aim_x, aim_y)
	if asq == 0:
		return false
	var vx := px - ux
	var vy := py - uy
	var dot := _dot(vx, vy, aim_x, aim_y)
	if dot <= 0:
		return false
	var vsq := _sq(vx, vy)
	if vsq > Fixed.mul(radius, radius):
		return false
	return dot * dot * 1000 >= cos2 * vsq * asq


## Ring (02 §2.3): around the aim point, beyond `inner` and within `outer`.
## The inner limit is exclusive and the outer inclusive, on squared distance.
static func ring_hit(aim_x: int, aim_y: int, inner: int, outer: int, px: int, py: int) -> bool:
	var dsq := _sq(px - aim_x, py - aim_y)
	return dsq > Fixed.mul(inner, inner) and dsq <= Fixed.mul(outer, outer)


## Circle (the sim's point burst, unchanged): within `radius` of the aim point.
static func circle_hit(cx: int, cy: int, radius: int, px: int, py: int) -> bool:
	return Fixed.distance(cx, cy, px, py) <= radius


## Range limit for all_allies and all_enemies: within `reach` of the user, or
## anywhere on the board when reach is negative.
static func in_range(ux: int, uy: int, reach: int, px: int, py: int) -> bool:
	return reach < 0 or Fixed.distance(ux, uy, px, py) <= reach


## Aim filter for a move's aim (02 §2.3). `point` names no creature (the area
## decides), so it touches every creature the area reaches.
static func aim_touches(aim: StringName, is_user: bool, same_side: bool) -> bool:
	match aim:
		&"self":
			return is_user
		&"ally":
			return same_side and not is_user
		&"enemy", &"all_enemies":
			return not same_side
		&"all_allies":
			return same_side
		&"point":
			return true
	return false


## Affects filter for an area (the `affects` field): both, allies, enemies,
## self (the user alone). Terrain is not a creature filter and touches none.
static func affects_touches(affects: StringName, is_user: bool, same_side: bool) -> bool:
	match affects:
		&"both":
			return true
		&"allies":
			return same_side
		&"enemies":
			return not same_side
		&"self":
			return is_user
	return false
