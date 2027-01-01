class_name WorkshopMotion
extends RefCounted
## How each squad of a workshop run moved, tick by tick, for the movement
## probes (sw-ln92.2). It reads the state after every tick and never changes
## it; radii, slots and hold reasons come from the functions the simulation
## itself runs. A run keeps one only when a probe asks (WorkshopRun).

## The probe kinds read from these samples.
const KINDS: Array[String] = ["arrival", "incoherent", "stretch", "path_ratio", "stuck", "turning", "held", "overlap", "overspeed", "blocked", "jam", "deadlock", "locked", "explored", "backs", "parted", "lanes_clear", "walked"]
## One sample per squad and frame: the anchor moves (0/1), the farthest
## unit's distance from it, the coherency radius, the mean ground covered and
## turning per living unit in this tick, units stuck, the anchor, pairs of
## footprints that overlap (any squad's; each pair once per squad in it),
## units that went faster than their own top speed, and whether the squad is
## blocked; units in a stuck group, and in one that is meant to stay locked
## (StuckGroups); how much of the field its side has explored, in thousandths
## (1000 without fog). OVERLAP to LOCKED are 0 without the momentum model.
## LANES and ARMED: of the armed units while the squad fights, those with a lane
## past their squad-mates, and all (SquadLanes.count; lane discipline only).
## Probes: `jam` is the time units spent in stuck groups of either sort, in
## unit-seconds; `deadlock` and `locked` are the units still in one when the
## window ends. A jam that comes apart is slow, a deadlock is a fault.
enum { MOVING, STRETCH, RADIUS, PATH, TURN, STUCK, AX, AY, OVERLAP, OVERSPEED, BLOCKED, DEADLOCK, LOCKED, EXPLORED, PARTED, LANES, ARMED, STRIDE }
## `backs`: how often the anchor's way over BACK_S seconds turned back on the
## one before (by over 120 degrees, each at least BACK_M long): a squad that
## goes to and fro between two guesses.
const BACK_S: int = 5
const BACK_M: int = 3 * Fixed.ONE
## A unit with somewhere to go is stuck below this pace (0.1 m/s).
const STUCK_PACE: int = Fixed.ONE / 10

## A step is measured from rounded positions.
const ROUNDING: int = 8

## Squad key -> its samples, STRIDE per frame.
var samples: Dictionary = {}
## Squad key -> per frame {BattleActivity.Hold name: units}.
var holds: Dictionary = {}
var _last: Dictionary = {}
var _movement := MovementSystem.new()
var _stuck := StuckGroups.new()


## Whether any probe of `sc` needs the samples.
static func wanted(sc: WorkshopScenario) -> bool:
	return sc.probes.any(func(p: Dictionary) -> bool: return p["kind"] in KINDS)


func sample(st: BattleState, sids: Dictionary) -> void:
	var groups := _stuck.feed(st)
	for key: String in sids:
		var s: PackedInt64Array = samples.get(key, PackedInt64Array())
		var why := {}
		var now := _squad(st, st.squads.row_of(sids[key]), why)
		for g: Dictionary in groups:
			for uid: int in g["units"]:
				if st.units.squad[st.units.row_of(uid)] == sids[key]:
					now[LOCKED if g["locked"] else DEADLOCK] += 1
		var fog := KnownGround.side(st, st.squads.player[st.squads.row_of(sids[key])]) if st.squads.row_of(sids[key]) >= 0 else null
		now[EXPLORED] = fog.share() if fog != null else 1000
		s.append_array(now)
		samples[key] = s
		if not holds.has(key):
			holds[key] = []
		(holds[key] as Array).append(why)


func _squad(st: BattleState, row: int, why: Dictionary) -> PackedInt64Array:
	var out := PackedInt64Array()
	out.resize(STRIDE)
	var sq := st.squads
	if row < 0 or not sq.is_active(row) or sq.alive[row] == 0:
		return out
	var u := st.units
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	out[MOVING] = sq.moving[row]
	out[RADIUS] = MovementSystem.coherency_m(st, row)
	out[AX] = ax
	out[AY] = ay
	var living := 0
	for urow in Centroids.units_of(st, row):
		if u.hp[urow] <= 0:
			continue
		living += 1
		var x := u.x[urow]
		var y := u.y[urow]
		out[STRETCH] = maxi(out[STRETCH], Fixed.length(x - ax, y - ay))
		var h := BattleActivity.hold(st, urow)
		if h != BattleActivity.Hold.NONE:
			var name: String = BattleActivity.Hold.keys()[h]
			why[name] = int(why.get(name, 0)) + 1
		var uid := u.id_at(urow)
		if _last.has(uid):
			var was: PackedInt64Array = _last[uid]
			var went := Fixed.distance(was[0], was[1], x, y)
			out[PATH] += went
			if st.rules.motion != null and went > _movement._unit_max_speed(st, row, urow, st.rules.ut_movement[u.tmpl[urow]], st.rules.feature_at(was[0], was[1])) + ROUNDING:
				out[OVERSPEED] += 1
			var turn := (u.facing[urow] - was[2]) & Fixed.ANGLE_MASK
			out[TURN] += mini(turn, Fixed.ANGLE_FULL - turn)
			if sq.moving[row] == 1 and went * st.rules.tps < STUCK_PACE:
				var to := BattleLayers.goal(st, urow, row)
				if Fixed.distance(x, y, to[0], to[1]) > MovementSystem.unit_arrive(st.rules):
					out[STUCK] += 1
		_last[uid] = PackedInt64Array([x, y, u.facing[urow]])
		out[PARTED] = maxi(out[PARTED], _parted(st, urow))
	if st.rules.motion != null:
		out[BLOCKED] = sq.blocked[row]
		out[OVERLAP] = _overlaps(st, row)
	var foe := sq.row_of(sq.engaged[row]) if sq.engaged[row] >= 0 else -1
	if foe >= 0 and st.rules.lanes != null:
		var lanes := SquadLanes.count(st, row, foe)
		out[LANES] = lanes[0]
		out[ARMED] = lanes[1]
	if living > 0:
		out[PATH] = Fixed.round_div(out[PATH], living)
		out[TURN] = Fixed.round_div(out[TURN], living)
	return out


## The farthest a part of a body is from the one it hangs on (BodyPlan).
static func _parted(st: BattleState, urow: int) -> int:
	var plan := st.rules.ut_plan[st.units.tmpl[urow]]
	var far := 0
	if plan != null:
		var pts := UnitBodies.points(st, urow)
		for i in range(0, pts.size(), 2):
			var first := i == 0 or not plan.chain
			far = maxi(far, Fixed.distance(pts[i], pts[i + 1], st.units.x[urow] if first else pts[i - 2], st.units.y[urow] if first else pts[i - 1]))
	return far


static func _overlaps(st: BattleState, row: int) -> int:
	var r := st.rules
	var u := st.units
	# Every part of everyone who can be in the way: [unit row, x, y, shape,
	# half, height band, how far it reaches], this squad's first.
	var all := []
	var own := 0
	for step in 2:
		for other in st.squads.count():
			if (other == row) != (step == 0) or not st.squads.is_active(other):
				continue
			var air := Altitude.level(st, other)
			for b in Centroids.units_of(st, other):
				var t := u.tmpl[b]
				var plan := r.ut_plan[t]
				if u.hp[b] <= 0 or (plan != null and not plan.solid):
					continue
				all.append([b, u.x[b], u.y[b], r.ut_foot_shape[t], r.ut_foot[t] / 2, air, Footprint.reach(r.ut_foot_shape[t], r.ut_foot[t] / 2)])
				if plan != null:
					var pts := UnitBodies.points(st, b)
					for i in plan.count():
						all.append([b, pts[2 * i], pts[2 * i + 1], plan.shapes[i], plan.sizes[i] / 2, air, Footprint.reach(plan.shapes[i], plan.sizes[i] / 2)])
		if step == 0:
			own = all.size()
	var n := 0
	for i in own:
		var a: Array = all[i]
		for j in range(i + 1, all.size()):
			var b: Array = all[j]
			var far: int = a[6] + b[6]
			if absi(b[1] - a[1]) >= far or absi(b[2] - a[2]) >= far or a[0] == b[0] or a[5] != b[5]:
				continue
			if Footprint.overlap(a[3], a[4], u.facing[a[0]], b[3], b[4], u.facing[b[0]], b[1] - a[1], b[2] - a[2]):
				n += 1
	return n


## The value of a movement probe over `frames` (thousandths), null when the
## window has nothing to measure.
func value(run: WorkshopRun, frames: PackedInt64Array, kind: String, key: String) -> Variant:
	var s: PackedInt64Array = samples[key]
	var tps := run.rules.tps
	if kind == "held":
		var per := {}
		for f in frames:
			for name: String in holds[key][f]:
				per[name] = int(per.get(name, 0)) + int(holds[key][f][name])
		for name: String in per:
			per[name] = Fixed.round_div(int(per[name]) * 1000, tps)
		return per
	if kind == "explored":
		return s[frames[frames.size() - 1] * STRIDE + EXPLORED]
	if kind == "backs":
		return _backs(s, frames, BACK_S * tps) * 1000
	var moved := false
	var path := 0
	var turn := 0
	var count := 0
	var most := 0
	for i in frames.size():
		var o := frames[i] * STRIDE
		path += s[o + PATH]
		turn += s[o + TURN]
		match kind:
			"arrival":
				if s[o + MOVING] == 1:
					moved = true
				elif moved:
					return (i + 1) * 1000 / tps
			"incoherent":
				count += 1 if s[o + STRETCH] > s[o + RADIUS] else 0
			"parted":
				most = maxi(most, s[o + PARTED])
			"stretch":
				most = maxi(most, s[o + STRETCH])
			"stuck":
				count += s[o + STUCK]
			"overlap":
				count += s[o + OVERLAP]
			"overspeed":
				count += s[o + OVERSPEED]
			"blocked":
				count += s[o + BLOCKED]
			"lanes_clear":
				count += s[o + LANES]
				most += s[o + ARMED]
			"jam":
				count += s[o + DEADLOCK] + s[o + LOCKED]
			"deadlock":
				count = s[o + DEADLOCK]
			"locked":
				count = s[o + LOCKED]
	match kind:
		"deadlock", "locked":
			return count * 1000
		"incoherent", "stuck", "overlap", "overspeed", "blocked", "jam":
			return Fixed.round_div(count * 1000, tps)
		"lanes_clear":
			return Fixed.round_div(count * 1000, most) if most > 0 else null
		"walked":
			return WorkshopProbes.milli_of_fixed(path)
		"stretch", "parted":
			return WorkshopProbes.milli_of_fixed(most)
		"turning":
			# Degrees per metre.
			return Fixed.round_div(turn * 360 * 1000, path) if path >= Fixed.ONE else null
		"path_ratio":
			var ideal := _route_length(run, key, (frames[0] - 1) * STRIDE, frames[frames.size() - 1] * STRIDE)
			return Fixed.round_div(path * 1000, ideal) if ideal >= Fixed.ONE else null
	return null


static func _backs(s: PackedInt64Array, frames: PackedInt64Array, every: int) -> int:
	var n := 0
	var was := Vector2i.ZERO
	for i in range(every, frames.size(), every):
		var a := frames[i - every] * STRIDE
		var b := frames[i] * STRIDE
		if s[b + RADIUS] == 0:
			break  # gone
		# In centimetres: the dot products stay small.
		var way := Vector2i((s[b + AX] - s[a + AX]) * 100 / Fixed.ONE, (s[b + AY] - s[a + AY]) * 100 / Fixed.ONE)
		if way.length_squared() * Fixed.ONE / 10000 < BACK_M * (BACK_M / Fixed.ONE):
			continue
		var dot := way.x * was.x + way.y * was.y
		if dot < 0 and 4 * dot * dot > way.length_squared() * was.length_squared():
			n += 1
		was = way
	return n


## The planner's route from the anchor at sample offset `a` to the anchor at
## `b`: what the walk had to be.
func _route_length(run: WorkshopRun, key: String, a: int, b: int) -> int:
	var s: PackedInt64Array = samples[key]
	var row := run.state.squads.row_of(run.sids[key])
	var routes := BattleRoute.new()
	var cls := run.rules.sq_route_class[run.state.squads.tmpl[row]]
	var x := s[a + AX]
	var y := s[a + AY]
	var length := 0
	for leg_n in BattleLayers.MAX_LEGS * 4:
		var leg := routes.next_waypoint(run.rules, cls, x, y, s[b + AX], s[b + AY], 0)
		length += Fixed.distance(x, y, leg[0], leg[1])
		if leg[2] == 1 or (leg[0] == x and leg[1] == y):
			break
		x = leg[0]
		y = leg[1]
	return length
