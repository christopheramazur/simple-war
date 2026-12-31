class_name Footprint
extends RefCounted
## The ground a unit occupies and the shape a shot hits (GDD 02 §2.16
## Footprints and bodies, MF1Q2, sw-ln92.3). Data: a unit template's
## `footprint` and `hit_shape`, else the ruleset's movement.footprint_m for its
## size class; compiled into BattleRules.ut_foot / ut_foot_shape and
## ut_hit / ut_hit_shape. Every overlap and hit test asks here.
##
## A shape is a list of parts in data; one part is built today (several,
## linked, come with body plans).
##
## SQUARE stays lined up with the map, TURNING_SQUARE turns with the unit,
## CIRCLE is round. `size` is the side or the diameter, fixed metres; `half`
## half of it. Integer math, and the same answer for a pair turned half round.

enum { CIRCLE, SQUARE, TURNING_SQUARE }

const SHAPES: Array[String] = ["circle", "square", "turning_square"]
## Half a square's diagonal over half its side, fixed (rounded up).
const DIAGONAL: int = 92683


## [shape, size] of a unit template's `field` ("footprint", "hit_shape"), or
## the fallback when it has none.
static func compile(r: BattleRules, tid: String, v: Dictionary, field: String, shape: int, size: int) -> PackedInt64Array:
	var parts: Array = (v.get(field, {}) as Dictionary).get("parts", [])
	if parts.is_empty():
		return PackedInt64Array([shape, size])
	if parts.size() > 1:
		r.errors.append("%s %s: linked parts are not built yet" % [tid, field])
	var p: Dictionary = parts[0]
	return PackedInt64Array([maxi(SHAPES.find(str(p.get("shape", SHAPES[shape]))), 0), DataSchema.to_fixed(p["size_m"])])


## The radius of the circle round a shape, for a coarse first test.
static func reach(shape: int, half: int) -> int:
	return half if shape == CIRCLE else Fixed.mul(half, DIAGONAL) + 1


## True if two shapes overlap; touching is not overlapping. (dx, dy) runs from
## the first centre to the second; facings matter to turning squares only.
static func overlap(sa: int, ha: int, fa: int, sb: int, hb: int, fb: int, dx: int, dy: int) -> bool:
	if sa == SQUARE and sb == SQUARE:
		return absi(dx) < ha + hb and absi(dy) < ha + hb
	if sa == CIRCLE and sb == CIRCLE:
		return dx * dx + dy * dy < (ha + hb) * (ha + hb)
	if sa == CIRCLE:
		return _square_circle(hb, fb if sb == TURNING_SQUARE else 0, ha, dx, dy)
	if sb == CIRCLE:
		return _square_circle(ha, fa if sa == TURNING_SQUARE else 0, hb, dx, dy)
	# Two squares: apart when some side of either separates them.
	var ga := fa if sa == TURNING_SQUARE else 0
	var gb := fb if sb == TURNING_SQUARE else 0
	var spread := absi(Fixed.fcos(gb - ga)) + absi(Fixed.fsin(gb - ga))
	return not _apart(ga, dx, dy, ha + Fixed.mul(hb, spread)) and not _apart(gb, dx, dy, hb + Fixed.mul(ha, spread))


static func _apart(facing: int, dx: int, dy: int, lim: int) -> bool:
	var c := Fixed.fcos(facing)
	var s := Fixed.fsin(facing)
	return absi(Fixed.mul(dx, c) + Fixed.mul(dy, s)) >= lim or absi(Fixed.mul(dy, c) - Fixed.mul(dx, s)) >= lim


static func _square_circle(half: int, facing: int, rad: int, dx: int, dy: int) -> bool:
	var x := dx
	var y := dy
	if facing != 0:
		var c := Fixed.fcos(facing)
		var s := Fixed.fsin(facing)
		x = Fixed.mul(dx, c) + Fixed.mul(dy, s)
		y = Fixed.mul(dy, c) - Fixed.mul(dx, s)
	var ex := maxi(absi(x) - half, 0)
	var ey := maxi(absi(y) - half, 0)
	return ex * ex + ey * ey < rad * rad


## True if the point (dx, dy) from the shape's centre lies on it.
static func covers(shape: int, half: int, facing: int, dx: int, dy: int) -> bool:
	if shape == CIRCLE:
		return Fixed.length(dx, dy) <= half
	if shape == TURNING_SQUARE:
		return not _apart(facing, dx, dy, half + 1)
	return absi(dx) <= half and absi(dy) <= half


## Where the segment from the origin along the unit vector (dx, dy), `length`
## long, enters a square centred on (cx, cy): the distance along, or -1.
static func entry_square(shape: int, half: int, facing: int, cx: int, cy: int, dx: int, dy: int, length: int) -> int:
	if shape == TURNING_SQUARE:
		var c := Fixed.fcos(facing)
		var s := Fixed.fsin(facing)
		var tx := Fixed.mul(cx, c) + Fixed.mul(cy, s)
		cy = Fixed.mul(cy, c) - Fixed.mul(cx, s)
		cx = tx
		var ux := Fixed.mul(dx, c) + Fixed.mul(dy, s)
		dy = Fixed.mul(dy, c) - Fixed.mul(dx, s)
		dx = ux
	var lo := 0
	var hi := length
	for axis in 2:
		var at := cx if axis == 0 else cy
		var step := dx if axis == 0 else dy
		if absi(step) < 4:
			if absi(at) > half:
				return -1
			continue
		var a := Fixed.div(at - half, step)
		var b := Fixed.div(at + half, step)
		lo = maxi(lo, mini(a, b))
		hi = mini(hi, maxi(a, b))
	return lo if lo <= hi else -1
