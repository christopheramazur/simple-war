class_name BodyPlan
extends RefCounted
## A unit's body when it is more than one solid part (GDD 02 §2.16 Footprints
## and bodies, MF1Q8; sw-ln92.5): a unit template's `footprint`, compiled.
## Read-only once built. Where the parts are is UnitBodies; how they move,
## SquadMotion. A unit of one solid part has no plan at all.
##
## The first part is the unit: orders, aim and hit points are its. The others
## hang on it:
##   chain  each stands `link` behind the one before it, along the very ground
##          the first walked, so it goes only where the first fits;
##   loose  each walks to a place of its own round the first, and the first
##          slows for the one farthest from its place, and stands at `link`.
## Parts of one unit may overlap each other. Without the momentum model a unit
## is its first part.

var chain: bool = true
var link: int = 0
## False: it stands in nobody's way.
var solid: bool = true
## Parts besides the first: shape and size of each, and where a loose one's
## place is from the first (the turned side's are turned half round).
var shapes := PackedInt64Array()
var sizes := PackedInt64Array()
var place_x := PackedInt64Array()
var place_y := PackedInt64Array()
## What a shot hits of each.
var hit_shapes := PackedInt64Array()
var hits := PackedInt64Array()
## Ground it needs to get through, and ground it takes up.
var narrow: int = 0
var span: int = 0


## The plan of a unit template whose first part is `foot` across; null for one
## solid part.
static func compile(r: BattleRules, tid: String, v: Dictionary, foot: int) -> BodyPlan:
	var d: Dictionary = v.get("footprint", {})
	var p := BodyPlan.new()
	p.solid = bool(d.get("solid", true))
	var first := true
	for part: Dictionary in d.get("parts", []):
		for _i in int(part.get("count", 1)):
			if not first:
				p.shapes.append(maxi(Footprint.SHAPES.find(str(part.get("shape", Footprint.SHAPES[r.motion.foot_shape]))), 0))
				p.sizes.append(DataSchema.to_fixed(part["size_m"]))
			first = false
	if p.solid and p.sizes.is_empty() and not d.has("narrow_m"):
		return null
	p.chain = str(d.get("link", "chain")) == "chain"
	p.link = DataSchema.to_fixed(d.get("link_m", 0))
	if not p.sizes.is_empty() and p.link <= 0:
		r.errors.append("%s footprint: several parts need link_m" % tid)
	var widest := foot
	for s in p.sizes:
		widest = maxi(widest, s)
	p.narrow = DataSchema.to_fixed(d["narrow_m"]) if d.has("narrow_m") else widest
	p.span = widest
	if p.chain:
		p.span += p.link * p.sizes.size()
	else:
		# Spread evenly over the round: each a golden angle on from the last.
		var spread := DataSchema.to_fixed(d.get("spread_m", 0))
		p.span += 2 * spread
		for i in p.sizes.size():
			var far := Fixed.mul(spread, Fixed.isqrt(Fixed.div(Fixed.from_int(i + 1), Fixed.from_int(p.sizes.size())) * Fixed.ONE))
			var turn := (i + 1) * Fixed.round_div(Fixed.ANGLE_FULL * 1375, 3600)
			p.place_x.append(Fixed.mul(Fixed.fcos(turn), far))
			p.place_y.append(Fixed.mul(Fixed.fsin(turn), far))
	# A hit shape of its own counts for every part.
	var own := not (v.get("hit_shape", {}) as Dictionary).is_empty()
	var hit := Footprint.compile(r, tid, v, "hit_shape", r.motion.foot_shape, foot)
	for i in p.sizes.size():
		p.hit_shapes.append(hit[0] if own else p.shapes[i])
		p.hits.append(hit[1] if own else p.sizes[i])
	return p


func count() -> int:
	return sizes.size()
