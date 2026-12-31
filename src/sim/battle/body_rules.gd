class_name BodyRules
extends RefCounted
## What happens when a unit's way leads into an enemy's body (GDD 02 §2.16
## Bodies meeting, MF1Q7; sw-ln92.4): the ruleset's `bodies` block, compiled.
## Movement, routes, overlays and the melee push all ask here. Read-only once
## built.
##
## A unit's weight band is its size class unless its template names a
## `weight_band`. Two enemies meet as the table `meeting` says, by which of
## them is heavier and whether the one met wants to go somewhere:
##   solid  the mover goes round, and starts to early;
##   slide  they stop each other and then slide past, unless their ways are
##          exactly opposed (within `opposed`): those two stay locked;
##   shove  the mover walks on at (100 - push_resist) percent of its pace and
##          the one met is shoved out of its way.
## Friends never meet: they give way (SquadMotion).

enum { SOLID, SLIDE, SHOVE }
const RESULTS: Array[String] = ["solid", "slide", "shove"]
const CASES: Array[String] = ["lighter", "similar_still", "similar_moving", "heavier"]

## Result by case (CASES).
var meeting := PackedInt64Array()
## Share of a push a body of each weight band withstands, percent.
var push_resist := PackedInt64Array()
## Sine of the angle within which two ways count as exactly opposed, fixed.
var opposed: int
## How many bodies in a row one push moves.
var chain: int
## What pushing costs a route on top of the slower pace, percent of the way.
var push_cost_pct: int
## How far ahead a squad looks for bodies to walk around, and how often, ticks.
var detour: int
var detour_ticks: int


static func compile(r: BattleRules, rs: Dictionary) -> BodyRules:
	var b := BodyRules.new()
	var v: Dictionary = rs.get("bodies", {})
	var blocking := bool(v.get("blocking", false))
	if blocking and r.motion == null:
		r.errors.append("ruleset: bodies.blocking needs movement.model momentum")
	if blocking or not (rs.get("melee", {}) as Dictionary).is_empty():
		var resist: Dictionary = v.get("push_resist_pct", {})
		for k: String in DataSchema.SIZE_CLASSES:
			b.push_resist.append(int(_need(r, resist, k, "push_resist_pct.")))
	if not blocking:
		return b
	var table: Dictionary = v.get("meeting", {})
	for k in CASES:
		b.meeting.append(maxi(RESULTS.find(str(_need(r, table, k, "meeting."))), 0))
	b.opposed = Fixed.fsin(BattleUnitProfiles.angle(int(_need(r, v, "opposed_deg"))))
	b.chain = int(_need(r, v, "push_chain"))
	b.push_cost_pct = int(_need(r, v, "push_cost_pct"))
	b.detour = DataSchema.to_fixed(_need(r, v, "detour_look_m"))
	b.detour_ticks = maxi(Timing.ticks(_need(r, v, "detour_every_s"), r.tps, "ruleset bodies.detour_every_s", r.errors), 1)
	return b


static func _need(r: BattleRules, v: Dictionary, key: String, of: String = "") -> Variant:
	if v.has(key):
		return v[key]
	r.errors.append("ruleset: bodies.%s%s is missing" % [of, key])
	return 0


## The result when a unit of band `mine` meets an enemy of band `theirs`.
func result(mine: int, theirs: int, theirs_moving: bool) -> int:
	if theirs < mine:
		return meeting[0]
	if theirs > mine:
		return meeting[3]
	return meeting[2 if theirs_moving else 1]


## The pace left, percent, while pushing a body of band `theirs`.
func pace_pct(theirs: int) -> int:
	return 100 - push_resist[theirs]
