class_name BattleLayers
extends RefCounted
## What the layers over a battlefield show (DebugOverlay), read from any battle's
## state as it stands (sw-tho3.6, U1 B6, GDD 05 §5.7; every host's since
## sw-ln92.15). One reading is a frame. A frame is plain data: Dictionaries, Arrays,
## numbers, Strings and Vector2s in battlefield metres. No sim object (state,
## rules, route planner) is ever put in one, so a viewer that holds frames
## holds no way to change the battle.
##
## Built from BattleProbe.snapshot plus what only a debug view wants: each
## moving squad's route legs and each squad's spacing violations. Capturing
## reads only: the state hash is unchanged.
##
## Left out, the view is omniscient (the workshop's own). Any other is
## fog-safe: the squads, units and fire pairs are exactly the ones that
## perspective's BattleProbe snapshot shows, and routes and spacing are kept to
## the squads it shows in full (an enemy's route and formation are never revealed).
## A control render of a player view therefore never draws more than the game
## render of that view.
##
## Frame Dictionary:
##   turn, tick, width, height (m)
##   squads:  [{id, player, label, x, y, range, sight (m), facing (radians,
##             +x = 0, clockwise on screen), activity (BattleActivity.Squad
##             name), target (squad ID or -1)}]
##             For the viewer's own squads also: anchor (Vector2), coherency
##             and stretch (m: the radius, and its farthest unit's distance),
##             fits (the formation has all the room it needs here)
##   units:   [{id, squad, player, x, y, hp, hp_max, victim (unit ID or -1),
##             hold (BattleActivity.Hold name; "" = NONE)}]
##             For the viewer's own living units also: facing (radians),
##             velocity (Vector2, m/s, since the last frame), goal (Vector2:
##             its firing position, else its slot), slot, slot_was (its slot a
##             frame ago), body and apart (m: how big it is, how far it
##             keeps from others); with a weapon: muzzle (Vector2: where its
##             next shot leaves), mount (Vector2), aim (radians: the way the
##             weapon looks at rest), arc (radians it covers, side to side) and
##             reach (m); under persistent aim at a target also: aims ({phase,
##             true, off, seen: Vector2 in m, where a shot that hits, its shot as
##             it stands and the one it believes would hit go; want (m, how far
##             off it accepts); shots: the same point of each shot of the last
##             seconds}) and aim_log (PackedFloat32Array, LOG_STRIDE a tick:
##             tick, off and seen in mrad, and the shot fired then or NAN);
##             under simple aim, once it has fired: offsets (source ->
##             {across (PackedFloat32Array, m at 100 m: its vectors), step
##             (the one the last shot took), at (Vector2, across and along:
##             what that came to for the shot)}, AimOffsets.last_shot)
##   fire:    [{from, to, los}]: the LoF matrix, one pair per squad against
##             each enemy it engages or can reach; los is a LOS name
##   routes:  [{squad, final (the last point is where it stops), points
##             (PackedVector2Array: the anchor, then each
##             BattleRoute.next_waypoint in turn)}] (viewer's own squads)
##   spacing: [{squad, a, b (unit IDs), gap, min (m)}] (viewer's own squads)

## LineOfFire.check codes by name, in enum order.
const LOS: PackedStringArray = ["out_of_range", "shot", "blocked", "min_range", "no_target"]
## Legs a route shows at most (a planner that never reaches stops here).
const MAX_LEGS: int = 12
## Two units of a squad closer than this share of its formation spacing
## are a spacing violation.
const SPACING_SHARE: float = 0.5
## Activities that follow a route.
const ROUTED: Array = [
	BattleActivity.Squad.MOVING, BattleActivity.Squad.CLOSING_IN,
	BattleActivity.Squad.FALLING_BACK, BattleActivity.Squad.WITHDRAWING,
]

const ONE: float = 65536.0
## Seconds of a unit's aim kept (aim_log), and the numbers each tick adds.
const LOG_S: float = 3.0
const LOG_STRIDE: int = 4


## One debug frame of `state` as it stands, as `view` sees it (a Perspective or
## a player's ID; left out: omniscient).
## `routes` is a planner of the caller's own (not state.rules.routes, so the
## battle's route cache is never touched); it may be reused across frames.
## `before` is the previous frame ({}: none), for what changed since.
static func capture(state: BattleState, routes: BattleRoute, of_view: Variant = null, before: Dictionary = {}) -> Dictionary:
	var view := Perspective.omniscient() if of_view == null else Perspective.of(of_view)
	return KnownGround.as_seen(state, view, _capture.bind(state, routes, view, before))


static func _capture(state: BattleState, routes: BattleRoute, view: Perspective, before: Dictionary) -> Dictionary:
	var snap := BattleProbe.snapshot(state, view)
	var r := state.rules
	var sq := state.squads
	var player_of := {}
	var squads: Array = []
	for d: Dictionary in snap["squads"]:
		player_of[d["id"]] = d["player"]
		squads.append({
			"id": d["id"], "player": d["player"], "label": d["label"],
			"x": d["x"] / ONE, "y": d["y"] / ONE,
			"range": d["range"] / ONE, "sight": d["sight"] / ONE,
			"facing": d["facing"] / ONE * TAU,
			"activity": BattleActivity.Squad.find_key(d["activity"]),
			"target": d.get("target", -1),
		})
	var units: Array = []
	for d: Dictionary in snap["units"]:
		# A fogged (enemy) unit has no hold or victim in the snapshot.
		var h: int = d.get("hold", BattleActivity.Hold.NONE)
		units.append({
			"id": d["id"], "squad": d["squad"], "player": player_of.get(d["squad"], 0),
			"x": d["x"] / ONE, "y": d["y"] / ONE, "hp": d["hp"], "hp_max": d["hp_max"],
			"victim": d.get("victim", -1),
			"hold": "" if h == BattleActivity.Hold.NONE else BattleActivity.Hold.find_key(h),
		})
	var fire: Array = []
	for d: Dictionary in snap["fire"]:
		fire.append({"from": d["from"], "to": d["to"], "los": LOS[d["los"]]})
	var route_list: Array = []
	var spacing: Array = []
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] == 0:
			continue
		if not view.full(sq.player[row]):
			continue
		var sid := sq.id_at(row)
		if BattleActivity.squad(state, row) in ROUTED and sq.route[row] != 0:
			route_list.append(_legs(state, routes, row))
		spacing.append_array(_spacing(state, row, sid))
		for d: Dictionary in squads:
			if d["id"] == sid:
				d.merge(_formation(state, row))
				d["pools"] = _pools(state, row)
	_motion(state, units, view, before)
	return {
		"turn": state.turn, "tick": state.tick, "width": r.width, "height": r.height,
		"squads": squads, "units": units, "fire": fire, "routes": route_list, "spacing": spacing,
	}


## A squad's SIMPL pools: name -> [points, capacity, points under which it is
## Broken].
static func _pools(state: BattleState, row: int) -> Dictionary:
	var out := {}
	for p in DataSchema.SIMPL.size():
		var full := Pools.capacity(state, row, p) / ONE
		out[DataSchema.SIMPL[p]] = [Pools.value(state, row, p) / ONE, full, full * state.rules.band_floor_pct[1] / 100.0]
	return out


## What holds a squad together: its anchor, coherency radius, farthest unit and
## whether its formation has room (FormationFit gives no fitted slots then).
static func _formation(state: BattleState, row: int) -> Dictionary:
	var sq := state.squads
	var u := state.units
	var far := 0
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0:
			far = maxi(far, Fixed.length(u.x[urow] - sq.ax[row], u.y[urow] - sq.ay[row]))
	var whole := false
	if state.rules.motion != null:
		whole = SquadLayout.of(state, row)[SquadLayout.OPEN]
	else:
		whole = FormationFit.points(state, row, MovementSystem._slot_members(state, row), Fixed.fcos(sq.facing[row]), Fixed.fsin(sq.facing[row])).is_empty()
	return {"anchor": Vector2(sq.ax[row], sq.ay[row]) / ONE, "coherency": MovementSystem.coherency_m(state, row) / ONE,
		"stretch": far / ONE, "fits": whole}


static func _motion(state: BattleState, units: Array, view: Perspective, before: Dictionary) -> void:
	var was := {}
	for d: Dictionary in before.get("units", []):
		was[d["id"]] = d
	var u := state.units
	var ticks := state.tick - int(before.get("tick", state.tick))
	for d: Dictionary in units:
		var row := state.squads.row_of(d["squad"])
		if d["hp"] <= 0 or row < 0 or not state.squads.is_active(row) or not view.full(d["player"]):
			continue
		var urow := u.row_of(d["id"])
		var old: Dictionary = was.get(d["id"], d)
		var to := goal(state, urow, row)
		d["facing"] = u.facing[urow] / ONE * TAU
		d["velocity"] = Vector2(d["x"] - old["x"], d["y"] - old["y"]) * state.rules.tps / ticks if ticks > 0 else Vector2.ZERO
		d["goal"] = Vector2(to[0], to[1]) / ONE
		d["slot"] = u.slot[urow]
		d["slot_was"] = old.get("slot", u.slot[urow])
		# The ground it occupies (momentum model) and what a shot must enter to
		# hit it (BattleRules.ut_foot, ut_hit): size and corners, none if round.
		var t := u.tmpl[urow]
		var r := state.rules
		d["foot"] = r.ut_foot[t] / ONE
		d["foot_corners"] = _corners(r.ut_foot_shape[t], d["foot"], d)
		if r.ut_plan[t] != null:
			d["parts"] = _parts(state, urow, d)
		d["hit"] = r.ut_hit[t] / ONE
		d["hit_corners"] = _corners(r.ut_hit_shape[t], d["hit"], d)
		d["apart"] = Separation.radius(state, urow, row) / ONE if r.motion == null else 0.0
		var w := u.weapon[urow]
		if w < 0:
			continue
		# The shot it would fire now: at its victim, else straight ahead.
		var rest := Muzzle.rest(state, urow)
		var v := u.row_of(d["victim"]) if int(d["victim"]) >= 0 else -1
		var ax := u.x[v] if v >= 0 else u.x[urow] + 10 * Fixed.fcos(rest)
		var ay := u.y[v] if v >= 0 else u.y[urow] + 10 * Fixed.fsin(rest)
		var at := Muzzle.point(state, urow, w, ax, ay)
		var m := Muzzle.mount(state, urow)
		d["muzzle"] = Vector2(at[0], at[1]) / ONE
		d["mount"] = Vector2(m[0], m[1]) / ONE
		d["aim"] = rest / ONE * TAU
		d["arc"] = Muzzle.arc(state.rules, u.tmpl[urow], w) / ONE * TAU
		d["reach"] = state.rules.wp_range[w] / ONE
		d["why"] = reasons(state, urow)
		_aims(state, urow, d, old)
		_offsets(state, urow, d, old)
		_lane(state, urow, d, at)


## Every reason the unit has not to fire (BattleActivity.mask), by name.
static func reasons(state: BattleState, urow: int) -> PackedStringArray:
	var out := PackedStringArray()
	var mask := BattleActivity.mask(state, urow)
	for name: String in BattleActivity.Hold:
		if mask & (1 << int(BattleActivity.Hold[name])) != 0:
			out.append(name)
	return out


## The lane unit `urow` looks along for friends (FireLanes), from `from`: its end,
## how wide it is there, either side, and why it is blocked ("": it isn't).
static func _lane(state: BattleState, urow: int, d: Dictionary, from: PackedInt64Array) -> void:
	var u := state.units
	if state.rules.lanes == null or u.aim_state[urow] == Aim.OFF or u.aim_mode[urow] < 0:
		return
	var l := FireLanes.line(state, urow, u.row_of(u.aim_t[urow]), u.aim_mode[urow], from[0], from[1])
	var a := Vector2(from[0], from[1]) / ONE
	var dir := (Vector2(l[FireLanes.L_X], l[FireLanes.L_Y]) / ONE - a).normalized()
	var far: float = l[FireLanes.L_LENGTH] / ONE
	var hold := FireLanes.hold(state, urow)
	var half: float = state.rules.wp_round[u.weapon[urow]] / ONE / 2.0
	d["lane"] = {"end": a + dir * far, "near": half, "far": half + l[FireLanes.L_ERROR] / ONE * far,
		"hold": "" if hold == BattleActivity.Hold.NONE else BattleActivity.Hold.find_key(hold)}


## Each source of offset of the unit's last shot; kept until its next.
static func _offsets(state: BattleState, urow: int, d: Dictionary, old: Dictionary) -> void:
	if state.rules.offsets == null:
		return
	if not BattleActivity.fired_last_tick(state.units.fired_tick[urow], state.tick):
		if old.has("offsets"):
			d["offsets"] = old["offsets"]
		return
	var out := {}
	var parts := AimOffsets.last_shot(state, urow)
	for source: String in parts:
		var p: Dictionary = parts[source]
		var across := PackedFloat32Array()
		for x: int in p["across"]:
			across.append(x * 100.0 / ONE)
		out[source] = {"across": across, "step": p["step"], "at": Vector2(p["at"]) * 100.0 / ONE}
	d["offsets"] = out


## The three aims of unit `urow` (Aim.view) and how they went lately. A new
## target starts a new log.
static func _aims(state: BattleState, urow: int, d: Dictionary, old: Dictionary) -> void:
	var v := Aim.view(state, urow)
	if v.is_empty():
		return
	var from := Vector2(v["x"], v["y"]) / ONE
	var dir: float = v["true"] / ONE * TAU
	var far: float = v["distance"] / ONE
	var point := func(across: float, along: float) -> Vector2:
		return from + (Vector2.from_angle(dir) * (1.0 + along) + Vector2.from_angle(dir + PI / 2.0) * across) * far
	var target := state.units.aim_t[urow]
	var lines: PackedFloat32Array = old["aim_log"].duplicate() if old.has("aim_log") and old["aims"]["target"] == target else PackedFloat32Array()
	while not lines.is_empty() and lines[0] < state.tick - LOG_S * state.rules.tps:
		lines = lines.slice(LOG_STRIDE)
	if lines.is_empty() or lines[lines.size() - LOG_STRIDE] < state.tick:
		lines.append_array([state.tick, v["e"] / ONE * 1000.0, NAN if v["b"] == null else v["b"] / ONE * 1000.0, NAN if v["shot"] == null else v["shot"] / ONE * 1000.0])
	var shots := PackedVector2Array()
	for i in range(3, lines.size(), LOG_STRIDE):
		if not is_nan(lines[i]):
			shots.append(point.call(lines[i] / 1000.0, 0.0))
	d["aim_log"] = lines
	d["aims"] = {"phase": Aim.PHASES[v["phase"]], "target": target, "true": point.call(0.0, 0.0),
		"off": point.call(v["e"] / ONE, v["r"] / ONE), "seen": null if v["b"] == null else point.call(v["b"] / ONE, v["rb"] / ONE), "shots": shots}


## The footprints of a unit's other parts: [[x, y], size, corners].
static func _parts(state: BattleState, urow: int, d: Dictionary) -> Array:
	var out := []
	var plan := state.rules.ut_plan[state.units.tmpl[urow]]
	var at := UnitBodies.points(state, urow)
	for i in plan.count():
		var p := {"x": at[2 * i] / ONE, "y": at[2 * i + 1] / ONE, "facing": d["facing"]}
		out.append([Vector2(p["x"], p["y"]), plan.sizes[i] / ONE, _corners(plan.shapes[i], plan.sizes[i] / ONE, p)])
	return out


static func _corners(shape: int, size: float, d: Dictionary) -> PackedVector2Array:
	if shape == Footprint.CIRCLE or size <= 0.0:
		return PackedVector2Array()
	var turn: float = d["facing"] if shape == Footprint.TURNING_SQUARE else 0.0
	var out := PackedVector2Array()
	for c: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		out.append(Vector2(d["x"], d["y"]) + (c * size).rotated(turn))
	return out


## Where a unit is heading: its firing position, else its slot.
static func goal(st: BattleState, urow: int, row: int) -> PackedInt64Array:
	var u := st.units
	if u.fpos[urow] == FiringPositions.HAS:
		return PackedInt64Array([u.fx[urow], u.fy[urow]])
	return MovementSystem.slot_point(st, urow, row)


## The route a squad is on: its anchor, its current waypoint, then the
## planner's next waypoints from there to the route's destination.
static func _legs(state: BattleState, routes: BattleRoute, row: int) -> Dictionary:
	var r := state.rules
	var sq := state.squads
	var frame := 0
	for side: Dictionary in r.sides:
		if int(side["player"]) == sq.player[row] and int(side["facing"]) == Fixed.ANGLE_HALF:
			frame = Fixed.ANGLE_HALF
	var pts := PackedVector2Array([Vector2(sq.ax[row], sq.ay[row]) / ONE])
	var x := sq.wx[row]
	var y := sq.wy[row]
	var final := sq.route[row] == 2
	pts.append(Vector2(x, y) / ONE)
	var cls := r.sq_route_class[sq.tmpl[row]]
	while r.motion != null and not final and pts.size() <= MAX_LEGS:
		var way := SquadMarch.way_to(state, row, x, y, PackedInt64Array([sq.rx[row], sq.ry[row]]), KnownGround.squad_lane(state, row))
		if way[0] == x and way[1] == y:
			break
		x = way[0]
		y = way[1]
		final = way[2] == 1
		pts.append(Vector2(x, y) / ONE)
	while r.motion == null and not final and pts.size() <= MAX_LEGS:
		var leg := routes.next_waypoint(r, cls, x, y, sq.rx[row], sq.ry[row], frame)
		if leg[0] == x and leg[1] == y:
			break
		x = leg[0]
		y = leg[1]
		final = leg[2] == 1
		pts.append(Vector2(x, y) / ONE)
	return {"squad": sq.id_at(row), "final": final, "points": pts}


## Pairs of the squad's living units closer than SPACING_SHARE of its
## formation spacing.
static func _spacing(state: BattleState, row: int, sid: int) -> Array:
	var u := state.units
	var lim := int(state.rules.sq_spacing[state.squads.tmpl[row]] * SPACING_SHARE)
	var mine := PackedInt64Array()
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0:
			mine.append(urow)
	var out: Array = []
	for i in mine.size():
		for j in range(i + 1, mine.size()):
			var a := mine[i]
			var b := mine[j]
			var gap := Fixed.distance(u.x[a], u.y[a], u.x[b], u.y[b])
			if gap < lim:
				out.append({"squad": sid, "a": u.id_at(a), "b": u.id_at(b), "gap": gap / ONE, "min": lim / ONE})
	return out
