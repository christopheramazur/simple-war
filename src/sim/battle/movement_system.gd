class_name MovementSystem
extends SimSystem
## Moves squads and their units. GDD 02 §2.6, R2Q5, R4Q5, R6Q8.
##
## Each squad has a formation anchor that advances toward its order's
## destination at the pace of its slowest member (terrain-adjusted). It
## follows a route around impassable terrain, one straight leg at a time
## (BattleRoute, §2.14). Units
## then steer toward their formation slots with their own speed, acceleration
## and turn rate. Running uses the run speed, but its bonus over walking
## scales with Stamina relative to Neutral (R4Q5) and running sinks Stamina.

## A squad within this distance of its point has arrived; units: unit_arrive.
const ARRIVE: int = Fixed.ONE / 8
## A chasing squad at the end of its route plans again once its target has
## moved this far.
const CHASE_STEP: int = Fixed.ONE
## A chasing squad this close to its target walks straight when the line is
## clear, without planning a route.
const CHASE_STRAIGHT: int = 32 * Fixed.ONE
## A cluster member whose place by its lead's leg end is blocked tries this
## many points closer to the lead (sw-txnj.14).
const FOLLOW_STEPS: int = 8

## Separation between squads (sw-txnj.12); scratch only, no state.
var _separation := Separation.new()
## The momentum model (BattleRules.movement_model 1); scratch only, no state.
var _march := SquadMarch.new()
var _motion := SquadMotion.new()


func system_name() -> StringName:
	return &"movement"


## How near its goal a unit counts as there. It must stay under the step a
## slowly walking squad takes in a tick, or its units stop and start (and fire
## as standing) while it walks, so it shrinks as the tick rate grows (sw-ln92.1).
static func unit_arrive(r: BattleRules) -> int:
	return ARRIVE / r.beat_ticks


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if state.rules.squad_lanes != null:
		SquadLanes.run(state)
	FiringPositions.update(state)
	var leads := cluster_leads(state)
	if state.rules.motion != null:
		_march.plan(state, leads, self)
		_motion.run(state, _march.walk(state, leads, self), self)
		return
	_plan_routes(state, leads)
	_move_anchors(state, leads)
	_move_units(state)
	_separation.run(state)


## Gives every squad that wants to move the leg it walks this tick. A new
## leg is planned when the squad has none, when its destination has changed
## (an attack target must move route_replan first), or when it has walked
## the leg it had.
## A member of an order cluster (sw-txnj.14) walking its order point while
## its lead walks a waypoint leg takes the lead's leg instead, kept at its
## offset from the lead (_follow_leg); it re-derives it when the lead plans
## a new leg (a member that reaches its leg's end waits there for it).
func _plan_routes(state: BattleState, leads: Dictionary = {}) -> void:
	if leads.is_empty():
		leads = cluster_leads(state)
	var r := state.rules
	var sq := state.squads
	# Tie-breaks run in each side's canonical frame (sw-0nl): a side facing
	# 180° plans on the rotated grid, so mirror seats detour mirrored ways.
	var frames := {}
	for side: Dictionary in r.sides:
		frames[int(side["player"])] = Fixed.ANGLE_HALF if int(side["facing"]) == Fixed.ANGLE_HALF else 0
	var route: PackedByteArray = sq.take_column(&"route")
	var wx: PackedInt64Array = sq.take_column(&"wx")
	var wy: PackedInt64Array = sq.take_column(&"wy")
	var rx: PackedInt64Array = sq.take_column(&"rx")
	var ry: PackedInt64Array = sq.take_column(&"ry")
	# Rows that walk their order point, and rows given a new leg this tick.
	# A lead is the lowest row of its cluster, so it is planned first.
	var on_point := {}
	var planned := {}
	# Terrain changed since the last full leg check (sw-l1su.5): see below.
	var stale := state.terrain_epoch != state.legs_epoch
	var budget := BattleRoute.REPLAN_BUDGET if state.tick % state.rules.beat_ticks == 0 else 0
	var deferred := false
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var dest := _destination(state, row)
		if dest.is_empty():
			continue
		var frame: int = frames.get(sq.player[row], 0)
		var flip := frame == Fixed.ANGLE_HALF
		if dest[0] == sq.tx[row] and dest[1] == sq.ty[row]:
			on_point[row] = true
		var lead := _lead_of(state, leads, row)
		var fresh := lead >= 0 and planned.has(lead)
		if lead >= 0 and on_point.has(row) and on_point.has(lead) and route[lead] == 1:
			if route[row] == 0 or fresh or rx[row] != dest[0] or ry[row] != dest[1]:
				var follow := _follow_leg(state, row, lead, wx[lead], wy[lead])
				if not follow.is_empty():
					wx[row] = follow[0]
					wy[row] = follow[1]
					route[row] = 1
					rx[row] = dest[0]
					ry[row] = dest[1]
					planned[row] = true
					continue
				# No straight line to the lead's leg: plan its own way.
				route[row] = 0
			else:
				continue
		# Chasing a squad (Attack, or Attack-move closing on its engaged
		# squad) replans only once the target has moved route_replan.
		var chasing := sq.order[row] == BattleSquads.Order.ATTACK 			or (sq.order[row] == BattleSquads.Order.ATTACK_MOVE and sq.engaged[row] >= 0)
		var plan := route[row] == 0
		if not plan:
			var drift := Fixed.distance(dest[0], dest[1], rx[row], ry[row])
			var allowed := r.route_replan if chasing else 0
			plan = drift > allowed
			if not plan and Fixed.distance(sq.ax[row], sq.ay[row], wx[row], wy[row]) <= ARRIVE:
				# A chase that reached its last leg follows its target in 1 m
				# steps: re-planning on every jitter of the target's centroid
				# (a fresh plan each tick, uncached) cost ~1 ms/tick at 200
				# units (sw-txnj.5).
				plan = route[row] == 1 or drift > (CHASE_STEP if chasing else ARRIVE)
		# Terrain changed since the legs were last checked (sw-l1su.5, arena 05
		# R9.3): a leg the new terrain cuts is planned again, within the
		# per-beat replan budget. A row past the budget keeps its leg for now
		# and the pass is not finished, so the next tick checks it again.
		if not plan and stale and not r.routes.straight_clear(r, r.sq_route_class[sq.tmpl[row]], sq.ax[row], sq.ay[row], wx[row], wy[row], flip):
			if budget > 0:
				budget -= 1
				plan = true
			else:
				deferred = true
		# A cluster member re-plans when its lead does (onto its last leg).
		plan = plan or fresh
		if not plan:
			continue
		planned[row] = true
		if chasing and Fixed.distance(sq.ax[row], sq.ay[row], dest[0], dest[1]) <= CHASE_STRAIGHT 				and r.routes.straight_clear(r, r.sq_route_class[sq.tmpl[row]], sq.ax[row], sq.ay[row], dest[0], dest[1], flip):
			# A short chase on clear ground walks straight: a fresh plan from
			# a new cell each time is uncached (~2 ms, sw-txnj.5).
			wx[row] = dest[0]
			wy[row] = dest[1]
			route[row] = 2
			rx[row] = dest[0]
			ry[row] = dest[1]
			continue
		var leg := r.routes.next_waypoint(r, r.sq_route_class[sq.tmpl[row]], sq.ax[row], sq.ay[row], dest[0], dest[1], frame)
		wx[row] = leg[0]
		wy[row] = leg[1]
		route[row] = 2 if leg[2] == 1 else 1
		rx[row] = dest[0]
		ry[row] = dest[1]
	if stale and not deferred:
		state.legs_epoch = state.terrain_epoch
	sq.put_column(&"route", route)
	sq.put_column(&"wx", wx)
	sq.put_column(&"wy", wy)
	sq.put_column(&"rx", rx)
	sq.put_column(&"ry", ry)


## Each walking squad steps toward its leg's end at its pace. An order
## cluster (sw-txnj.14) walks at the pace of its slowest walking member, and
## while a member lags the lead by more than its coherency radius (straggles)
## the rest of the cluster walks at half that pace, the way an anchor waits
## for its units (sw-txnj.4).
func _move_anchors(state: BattleState, leads: Dictionary = {}) -> void:
	if leads.is_empty():
		leads = cluster_leads(state)
	var r := state.rules
	var sq := state.squads
	# Who walks this tick and how fast, decided before the anchor columns are
	# taken (_destination reads them).
	var walks := PackedByteArray()
	walks.resize(sq.count())
	var speeds := PackedInt64Array()
	speeds.resize(sq.count())
	var pace := {}
	var lagging := {}
	var stragglers := {}
	for row in sq.count():
		if not sq.is_active(row) or sq.alive[row] == 0:
			continue
		var dest := _destination(state, row)
		if dest.is_empty():
			continue
		walks[row] = 1
		var speed := _squad_speed(state, row, sq.ax[row], sq.ay[row])
		# sw-txnj.4: the anchor waits for stragglers, at half speed, while any
		# unit is out of coherency, so squads don't string out around corners.
		if out_of_coherency(state, row, sq.ax[row], sq.ay[row]):
			speed = speed / 2
		speeds[row] = speed
		var c := _cluster_of(state, leads, row)
		if c < 0 or Fixed.distance(sq.ax[row], sq.ay[row], sq.wx[row], sq.wy[row]) <= ARRIVE:
			continue
		pace[c] = mini(pace.get(c, speed), speed)
		var lead: int = leads[c]
		if lead != row and dest[0] == sq.tx[row] and dest[1] == sq.ty[row] and straggles(state, row, lead):
			lagging[c] = true
			stragglers[row] = true
	var ax: PackedInt64Array = sq.take_column(&"ax")
	var ay: PackedInt64Array = sq.take_column(&"ay")
	var facing: PackedInt64Array = sq.take_column(&"facing")
	var moving: PackedByteArray = sq.take_column(&"moving")
	var withdrawn_rows := PackedInt64Array()
	for row in sq.count():
		moving[row] = 0
		if walks[row] == 0:
			continue
		var dx := sq.wx[row] - ax[row]
		var dy := sq.wy[row] - ay[row]
		var dist := Fixed.length(dx, dy)
		if dist <= ARRIVE:
			if sq.order[row] == BattleSquads.Order.WITHDRAW and sq.route[row] == 2:
				withdrawn_rows.append(row)
			continue
		var speed := speeds[row]
		var c := _cluster_of(state, leads, row)
		if pace.has(c):
			speed = pace[c]
			if lagging.has(c) and not stragglers.has(row):
				speed = speed / 2
		# Locked in melee (sw-l1su.20): stepping away from the foe is slower.
		if r.melee_reach >= 0 and MeleeContact.slowed(state, row, dx, dy):
			speed = speed * r.lock_speed_pct / 100
		if speed <= 0:
			continue
		var step := mini(speed, dist)
		ax[row] += Fixed.mul_ratio(dx, step, dist)
		ay[row] += Fixed.mul_ratio(dy, step, dist)
		facing[row] = Fixed.atan2(dy, dx)
		moving[row] = 1
		if sq.run[row] == 1:
			var cost := Fixed.round_div(Fixed.from_int(r.sink("stamina_run_per_s")), r.tps)
			sq.put_column(&"ax", ax)
			sq.put_column(&"ay", ay)
			sq.put_column(&"facing", facing)
			sq.put_column(&"moving", moving)
			Pools.flow(state, row, BattleSquads.STAMINA, -cost, &"running")
			ax = sq.take_column(&"ax")
			ay = sq.take_column(&"ay")
			facing = sq.take_column(&"facing")
			moving = sq.take_column(&"moving")
	# A standing squad takes the facing its order ends on; its units wheel
	# into the turned formation (the unit pass turns them at their own rate).
	var end_facing := sq.end_facing
	for row in sq.count():
		if end_facing[row] >= 0 and moving[row] == 0 and sq.is_active(row) and sq.alive[row] > 0:
			facing[row] = end_facing[row]
	sq.put_column(&"ax", ax)
	sq.put_column(&"ay", ay)
	sq.put_column(&"facing", facing)
	sq.put_column(&"moving", moving)
	for row in withdrawn_rows:
		_withdraw(state, row)


## Order clusters (sw-txnj.14, GDD 02 §2.14 Clusters): cluster value -> its
## lead row, the lowest active row of the cluster still on a move or
## attack-move order. A lead that dies or takes another order hands the lead
## to the next row, so the plan survives it.
static func cluster_leads(state: BattleState) -> Dictionary:
	var sq := state.squads
	var leads := {}
	for row in sq.count():
		var c := sq.cluster[row]
		if c >= 0 and not leads.has(c) and _clustered(state, row):
			leads[c] = row
	return leads


static func _clustered(state: BattleState, row: int) -> bool:
	var sq := state.squads
	return sq.cluster[row] >= 0 and sq.is_active(row) and sq.alive[row] > 0 \
		and (sq.order[row] == BattleSquads.Order.MOVE or sq.order[row] == BattleSquads.Order.ATTACK_MOVE)


## The cluster value of a squad in a live cluster (the lead too), or -1.
static func _cluster_of(state: BattleState, leads: Dictionary, row: int) -> int:
	if not _clustered(state, row) or not leads.has(state.squads.cluster[row]):
		return -1
	return state.squads.cluster[row]


## The lead row of a cluster member, or -1 (not in a cluster, or the lead).
static func _lead_of(state: BattleState, leads: Dictionary, row: int) -> int:
	var c := _cluster_of(state, leads, row)
	if c < 0 or leads[c] == row:
		return -1
	return leads[c]


## A member's place by its lead: the lead's (x, y) plus the member's offset
## from the lead, the difference of their order points; empty off the map.
static func cluster_place(state: BattleState, row: int, lead: int, x: int, y: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var px := x + sq.tx[row] - sq.tx[lead]
	var py := y + sq.ty[row] - sq.ty[lead]
	if px < 0 or py < 0 or px >= Fixed.from_int(r.width) or py >= Fixed.from_int(r.height):
		return PackedInt64Array()
	return PackedInt64Array([px, py])


## A member's leg while its lead walks to (lx, ly): its place by that point,
## else the point nearest it on the line from there to (lx, ly), in
## FOLLOW_STEPS steps, that it can stand on and walk to straight (the
## members close up on the lead to file through a doorway), else empty (it
## plans its own way).
static func _follow_leg(state: BattleState, row: int, lead: int, lx: int, ly: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var cls: int = r.sq_route_class[sq.tmpl[row]]
	var flip := r.turned(sq.player[row])
	var ox := sq.tx[row] - sq.tx[lead]
	var oy := sq.ty[row] - sq.ty[lead]
	var w := Fixed.from_int(r.width)
	var h := Fixed.from_int(r.height)
	for k in range(FOLLOW_STEPS, -1, -1):
		var px := lx + ox * k / FOLLOW_STEPS
		var py := ly + oy * k / FOLLOW_STEPS
		if px < 0 or py < 0 or px >= w or py >= h or not r.routes.passable(r, cls, px, py, flip):
			continue
		if r.routes.straight_clear(r, cls, sq.ax[row], sq.ay[row], px, py, flip):
			return PackedInt64Array([px, py])
	return PackedInt64Array()


## True if a cluster member lags its lead: it is farther from its order
## point than the lead is from its own by more than its coherency radius
## (straight lines). A member ahead of the lead, waiting at a doorway, never
## holds the cluster back.
static func straggles(state: BattleState, row: int, lead: int) -> bool:
	var sq := state.squads
	var behind := Fixed.distance(sq.ax[row], sq.ay[row], sq.tx[row], sq.ty[row]) 		- Fixed.distance(sq.ax[lead], sq.ay[lead], sq.tx[lead], sq.ty[lead])
	return behind > coherency_m(state, row)


## Coherency radius of a squad, fixed metres (sw-txnj.4, U1Q29): data per
## formation, compiled into BattleRules.sq_coherency, which the squad's
## behaviour for its current order may replace or widen (bh_coherency,
## sw-txnj.10). Firing positions (A3) search within it.
static func coherency_m(state: BattleState, row: int) -> int:
	return state.rules.bh_coherency[FiringPositions.bh(state, row)]


## True if any living unit stands farther than the squad's coherency radius
## from the anchor at (ax, ay).
static func out_of_coherency(state: BattleState, row: int, ax: int, ay: int) -> bool:
	var radius := coherency_m(state, row)
	var u := state.units
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0 and Fixed.length(u.x[urow] - ax, u.y[urow] - ay) > radius:
			return true
	return false


## Destination of the anchor this tick, or empty to stand still.
## Attack-move and Attack stand while every armed unit has a firing position
## (FiringPositions, GDD 02 §2.15 Closing to fire); weapons cycle per unit.
## Engaged and closing, Attack-move walks its route to its point, and within
## its chase leash of the point heads for the engaged squad, never more than
## the leash from the point; Attack follows its target with no leash.
## The squad's behaviour for its order (sw-txnj.10, GDD 02 §2.15 Squad
## behaviours) sets the leash (bh_leash, -1 = none: an engaged Attack-move
## heads straight for the engaged squad; only Attack-move has an order point
## to leash to), a keep_distance band to the engaged squad, and whether the
## anchor also stands while a unit reloads.
func _destination(state: BattleState, row: int) -> PackedInt64Array:
	var sq := state.squads
	match sq.order[row]:
		BattleSquads.Order.MOVE, BattleSquads.Order.FALL_BACK, BattleSquads.Order.WITHDRAW:
			return PackedInt64Array([sq.tx[row], sq.ty[row]])
		BattleSquads.Order.ATTACK_MOVE:
			var erow := engaged_row(state, row)
			if erow < 0:
				return PackedInt64Array([sq.tx[row], sq.ty[row]])
			var away := _back_off(state, row, erow)
			if not away.is_empty():
				return away
			if _holds(state, row, erow):
				return PackedInt64Array()
			# Along its route to the point; within the leash of the point it
			# closes on the engaged squad, never past the leash (U1Q29).
			var leash := state.rules.bh_leash[FiringPositions.bh(state, row)]
			if leash < 0:
				return PackedInt64Array([sq.cx[erow], sq.cy[erow]])
			if Fixed.distance(sq.ax[row], sq.ay[row], sq.tx[row], sq.ty[row]) > leash:
				return PackedInt64Array([sq.tx[row], sq.ty[row]])
			return leash_point(sq.tx[row], sq.ty[row], sq.cx[erow], sq.cy[erow], leash)
		BattleSquads.Order.ATTACK:
			var trow := sq.row_of(sq.target[row])
			if trow < 0 or not sq.is_active(trow):
				return PackedInt64Array()
			var erow := engaged_row(state, row)
			if erow >= 0:
				var away := _back_off(state, row, erow)
				if not away.is_empty():
					return away
				if _holds(state, row, erow):
					return PackedInt64Array()
			return PackedInt64Array([sq.cx[trow], sq.cy[trow]])
	return PackedInt64Array()


## The squad row that squad `row` closes on under its attack order:
## FiringPositions.engaging, also while its behaviour takes no firing
## positions (stand_while firing = false, outside its keep_distance band).
static func engaged_row(state: BattleState, row: int) -> int:
	return FiringPositions.engaging(state, row, true)


## True if the anchor of squad `row`, engaged with `erow`, stands this tick:
## its units hold firing positions (fp_stop), or its behaviour stands while a
## unit reloads and one does; never while the engaged squad is farther than
## its keep_distance max_m. A squad whose order carries its own band
## (sw-l1su.59: a judged range) stands anywhere inside it, firing position
## or not: it believes it is where it should be.
static func _holds(state: BattleState, row: int, erow: int) -> bool:
	var r := state.rules
	var sq := state.squads
	var i := FiringPositions.bh(state, row)
	var mx := FiringPositions.keep_max(state, row, i)
	if mx >= 0 and Fixed.distance(sq.ax[row], sq.ay[row], sq.cx[erow], sq.cy[erow]) > mx:
		return false
	if FiringPositions.has_order_keep(state, row):
		return true
	if sq.fp_stop[row] == 1:
		return true
	if r.bh_stand_reloading[i] == 0:
		return false
	var u := state.units
	for urow in Centroids.units_of(state, row):
		if u.hp[urow] > 0 and u.weapon[urow] >= 0 and u.reload[urow] > 0:
			return true
	return false


## keep_distance min_m (sw-txnj.10): the point straight away from the
## engaged squad's centroid at min_m, clamped to the map, while the anchor
## is closer than that; else empty.
static func _back_off(state: BattleState, row: int, erow: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var mn := FiringPositions.keep_min(state, row, FiringPositions.bh(state, row))
	if mn < 0:
		return PackedInt64Array()
	var ex := sq.cx[erow]
	var ey := sq.cy[erow]
	var d := Fixed.distance(sq.ax[row], sq.ay[row], ex, ey)
	if d >= mn or d <= 0:
		return PackedInt64Array()
	return PackedInt64Array([
		Fixed.clamp_fixed(ex + Fixed.mul_ratio(sq.ax[row] - ex, mn, d), 0, Fixed.from_int(r.width) - 1),
		Fixed.clamp_fixed(ey + Fixed.mul_ratio(sq.ay[row] - ey, mn, d), 0, Fixed.from_int(r.height) - 1)])


## (tx, ty) moved toward (ex, ey) by at most `leash`: where an engaged
## attack-move closes to (U1Q29 leash).
static func leash_point(px: int, py: int, ex: int, ey: int, leash: int) -> PackedInt64Array:
	var d := Fixed.distance(px, py, ex, ey)
	if d <= leash:
		return PackedInt64Array([ex, ey])
	return PackedInt64Array([px + Fixed.mul_ratio(ex - px, leash, d), py + Fixed.mul_ratio(ey - py, leash, d)])


## The unit's formation slot (fixed x, y), clamped to the map. Slots are laid
## out for the units the squad spawned with, not its full template strength:
## survivors hold the first slots of that line (sw-uyv). Fitted to the ground
## when there is no room for the formation (FormationFit). 0 = a state without
## the column; fall back to full strength.
static func slot_point(state: BattleState, urow: int, srow: int) -> PackedInt64Array:
	var r := state.rules
	if r.motion != null:
		return SquadLayout.point(state, urow, srow)
	var sq := state.squads
	var st := sq.tmpl[srow]
	var members := _slot_members(state, srow)
	var fit := FormationFit.points(state, srow, members, Fixed.fcos(sq.facing[srow]), Fixed.fsin(sq.facing[srow]))
	if not fit.is_empty():
		return fit.slice(2 * state.units.slot[urow], 2 * state.units.slot[urow] + 2)
	var off := Formation.offset(r.sq_shape[st], state.units.slot[urow], members, r.sq_spacing[st], sq.facing[srow])
	return FormationFit.stand(state, srow, PackedInt64Array([
		Fixed.clamp_fixed(sq.ax[srow] + off[0], 0, Fixed.from_int(r.width) - 1),
		Fixed.clamp_fixed(sq.ay[srow] + off[1], 0, Fixed.from_int(r.height) - 1)]))


## The member count a squad's slots are laid out for (sw-uyv).
static func _slot_members(state: BattleState, srow: int) -> int:
	var members := state.squads.form_size[srow]
	if members <= 0:
		members = state.rules.sq_members[state.squads.tmpl[srow]].size()
	return members


## Pace of the slowest living member at the anchor's terrain.
func _squad_speed(state: BattleState, row: int, x: int, y: int) -> int:
	var r := state.rules
	var feature := r.feature_at(x, y)
	var slowest := -1
	for urow in Centroids.units_of(state, row):
		var s := _unit_max_speed(state, row, urow, r.ut_movement[state.units.tmpl[urow]], feature)
		if slowest < 0 or s < slowest:
			slowest = s
	return maxi(slowest, 0)


func _unit_max_speed(state: BattleState, srow: int, urow: int, profile: int, feature: int) -> int:
	var r := state.rules
	var cost := r.mv_cost[profile * r.feature_count() + feature]
	if cost <= 0:
		# Routes keep anchors off impassable cells, but units have no
		# collision in v1 (§2.14), so one can cross a corner of them on the
		# way to its slot. It keeps its plain speed rather than stall forever.
		cost = 100
	# Speeds are stats in m/s; per tick only after modifiers.
	var walk := Fixed.round_div(Stats.unit(state, urow, &"movement.walk", r.mv_walk_s[profile]), r.tps)
	var base := walk
	if state.squads.run[srow] == 1:
		var eff := Pools.efficacy(state, srow, BattleSquads.STAMINA)
		var run := Fixed.round_div(Stats.unit(state, urow, &"movement.run", r.mv_run_s[profile]), r.tps)
		base = walk + Fixed.mul(run - walk, eff)
	return Fixed.round_div(base * 100, cost)


func _move_units(state: BattleState) -> void:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var x: PackedInt64Array = u.take_column(&"x")
	var y: PackedInt64Array = u.take_column(&"y")
	var facing: PackedInt64Array = u.take_column(&"facing")
	var speed: PackedInt64Array = u.take_column(&"speed")
	var moving: PackedByteArray = u.take_column(&"moving")
	var max_x := Fixed.from_int(r.width) - 1
	var max_y := Fixed.from_int(r.height) - 1
	var frames := {}
	for side: Dictionary in r.sides:
		frames[int(side["player"])] = Fixed.ANGLE_HALF if int(side["facing"]) == Fixed.ANGLE_HALF else 0
	# Each squad's slot layout (sw-1515), taken once a tick rather than once per
	# unit: formation, spacing, member count and facing's cosine and sine.
	var n_sq := sq.count()
	var shape := PackedInt64Array()
	var spacing := PackedInt64Array()
	var members := PackedInt64Array()
	var cos_f := PackedInt64Array()
	var sin_f := PackedInt64Array()
	var radius := PackedInt64Array()
	# Slot points of the squads short of room (FormationFit); empty for others.
	var fits: Array[PackedInt64Array] = []
	fits.resize(n_sq)
	var nav_costs: Array[PackedInt32Array] = []
	nav_costs.resize(n_sq)
	shape.resize(n_sq)
	spacing.resize(n_sq)
	members.resize(n_sq)
	cos_f.resize(n_sq)
	sin_f.resize(n_sq)
	radius.resize(n_sq)
	for srow in n_sq:
		if not sq.is_active(srow):
			continue
		var st := sq.tmpl[srow]
		radius[srow] = coherency_m(state, srow)
		shape[srow] = r.sq_shape[st]
		spacing[srow] = r.sq_spacing[st]
		members[srow] = _slot_members(state, srow)
		cos_f[srow] = Fixed.fcos(sq.facing[srow])
		sin_f[srow] = Fixed.fsin(sq.facing[srow])
		nav_costs[srow] = r.routes.nav(r, r.sq_route_class[st]).costs[0]
		fits[srow] = FormationFit.points(state, srow, members[srow], cos_f[srow], sin_f[srow])
	# Columns and rules read for every unit, held in locals: a property read
	# costs more than a local, and this loop runs once per unit per tick.
	var squad_of := u.squad
	var slots := u.slot
	var fpos := u.fpos
	var fx := u.fx
	var fy := u.fy
	var crowded := u.crowded
	var tmpl := u.tmpl
	var sq_ax := sq.ax
	var sq_ay := sq.ay
	var sq_facing := sq.facing
	var sq_engaged := sq.engaged
	var weapons := u.weapon
	var sq_moving := sq.moving
	var arrive := unit_arrive(r)
	var sq_tmpl := sq.tmpl
	var sq_player := sq.player
	var terrain := r.terrain
	var grid_w := r.width
	var grid_h := r.height
	var fcount := r.feature_count()
	var mv_cost := r.mv_cost
	var mv_accel := r.mv_accel
	var mv_turn := r.mv_turn
	var ut_movement := r.ut_movement
	var sq_route_class := r.sq_route_class
	var routes := r.routes
	# Raised ground (05 R7.7, R7.8; sw-l1su.30): each unit's level before it
	# moves, so a drop of 2 or more levels falls. Empty on flat ground.
	var flat := r.elev.is_empty()
	var pre_level := PackedInt64Array()
	if not flat:
		pre_level.resize(u.count())
	for row in u.count():
		moving[row] = 0
		var srow := sq.row_of(squad_of[row])
		if srow < 0 or not sq.is_active(srow):
			continue
		var px := x[row]
		var py := y[row]
		if not flat:
			pre_level[row] = Elevation.level_at(r, px, py)
		var ax := sq_ax[srow]
		var ay := sq_ay[srow]
		# Its firing position under attack orders (sw-txnj.5), else its slot.
		var has_fpos := fpos[row] == FiringPositions.HAS
		var gx: int
		var gy: int
		if has_fpos:
			gx = fx[row]
			gy = fy[row]
		elif not fits[srow].is_empty():
			gx = fits[srow][2 * slots[row]]
			gy = fits[srow][2 * slots[row] + 1]
		else:
			var slot := slots[row]
			var lx := Formation.local_x(shape[srow], slot, members[srow], spacing[srow])
			var ly := Formation.local_y(shape[srow], slot, members[srow], spacing[srow])
			var c := cos_f[srow]
			var s := sin_f[srow]
			gx = Fixed.clamp_fixed(ax + Fixed.mul(lx, c) - Fixed.mul(ly, s), 0, max_x)
			gy = Fixed.clamp_fixed(ay + Fixed.mul(lx, s) + Fixed.mul(ly, c), 0, max_y)
			if nav_costs[srow][_cell_at(grid_w, grid_h, gx, gy)] == 0:
				var free := FormationFit.off_obstacle(routes.nav(r, sq_route_class[sq_tmpl[srow]]), ax, ay, gx, gy)
				gx = free[0]
				gy = free[1]
		# sw-txnj.4: a unit more than its coherency radius from the anchor
		# heads straight for the anchor until it is back inside.
		var straggling := Fixed.length(px - ax, py - ay) > radius[srow]
		if straggling:
			gx = Fixed.clamp_fixed(ax, 0, max_x)
			gy = Fixed.clamp_fixed(ay, 0, max_y)
		var at_fpos := has_fpos and gx == fx[row] and gy == fy[row]
		var dx := gx - px
		var dy := gy - py
		var dist := Fixed.length(dx, dy)
		var profile := ut_movement[tmpl[row]]
		# The feature under the unit, read once: its top speed and whether it
		# stands on an impassable cell (§2.14) both use it.
		var f0 := _feature_at(terrain, grid_w, grid_h, px, py)
		var here_blocked := mv_cost[profile * fcount + f0] <= 0
		# sw-txnj.12: a crowded unit (another squad's unit beside it) of a
		# squad whose anchor stands this tick stands within its separation
		# radius of its goal, so it doesn't step back into that unit (and
		# fire on the move) every other tick. A walking squad's units keep
		# walking.
		var nudged := crowded[row] == 1 and sq_moving[srow] == 0 and dist <= Separation.radius(state, row, srow)
		if dist <= arrive or nudged:
			if at_fpos and not nudged:
				# sw-txnj.16: a firing position is validated at the point, so the
				# unit stands on it. Stopping up to ARRIVE short left a shotgun
				# just outside its 15 m range, holding 'o' for good.
				x[row] = gx
				y[row] = gy
			speed[row] = 0
			# Settle facing toward the way its place in the squad looks, or, for a
			# weapon that cannot swing all round, toward the squad it fights.
			var look := (sq_facing[srow] + r.sq_looks[sq_tmpl[srow]][slots[row]]) & Fixed.ANGLE_MASK
			if r.has_arcs and sq_engaged[srow] >= 0 and weapons[row] >= 0 and Muzzle.arc(r, tmpl[row], weapons[row]) < Fixed.ANGLE_FULL:
				var foe := sq.row_of(sq_engaged[srow])
				if foe >= 0 and sq.is_active(foe):
					look = Muzzle.facing_to(r, tmpl[row], x[row], y[row], sq.cx[foe], sq.cy[foe])
			facing[row] = _turn(facing[row], look, mv_turn[profile])
			continue
		var top := _unit_max_speed(state, srow, row, profile, f0)
		if not flat:
			# R7.7: heading onto higher ground (the point 1 m on toward the
			# goal stands higher) costs uphill_speed_pct_per_level per level.
			var ahead_x := Fixed.clamp_fixed(px + Fixed.mul_ratio(dx, Fixed.ONE, dist), 0, max_x)
			var ahead_y := Fixed.clamp_fixed(py + Fixed.mul_ratio(dy, Fixed.ONE, dist), 0, max_y)
			var gain := Elevation.level_at(r, ahead_x, ahead_y) - pre_level[row]
			if gain > 0:
				top = Fixed.round_div(top * Elevation.uphill_pct(r, gain, profile), 100)
		speed[row] = mini(speed[row] + mv_accel[profile], top)
		var step := mini(speed[row], dist)
		if step <= 0:
			continue
		var nx := Fixed.clamp_fixed(px + Fixed.mul_ratio(dx, step, dist), 0, max_x)
		var ny := Fixed.clamp_fixed(py + Fixed.mul_ratio(dy, step, dist), 0, max_y)
		# sw-txnj.18: terrain stands between the unit and its goal (a doorway
		# narrower than the formation, its anchor round a corner): walk the
		# squad's route toward the goal, from the shared cached planner,
		# instead of pinning against the wall. A straggler checks the whole
		# line to its anchor (corner-safe, BattleRoute.straight_clear), so it
		# doesn't flip between the route and a line that clips a corner a
		# few steps on; a unit going to its slot routes only when its step
		# is blocked.
		var blocked := mv_cost[profile * fcount + _feature_at(terrain, grid_w, grid_h, nx, ny)] <= 0 and not here_blocked
		var route_class := sq_route_class[sq_tmpl[srow]]
		var frame: int = frames.get(sq_player[srow], 0)
		if blocked or (straggling and not routes.straight_clear(r, route_class, px, py, gx, gy, frame == Fixed.ANGLE_HALF)):
			var leg := routes.next_waypoint(r, route_class, px, py, gx, gy, frame)
			var lx := leg[0] - px
			var ly := leg[1] - py
			var ld := Fixed.length(lx, ly)
			if ld > 0:
				# Step along the leg; if that clips a wall corner, the slide
				# below works along the leg too, not back along the wall.
				var ls := mini(step, ld)
				nx = Fixed.clamp_fixed(px + Fixed.mul_ratio(lx, ls, ld), 0, max_x)
				ny = Fixed.clamp_fixed(py + Fixed.mul_ratio(ly, ls, ld), 0, max_y)
				dx = lx
				dy = ly
		if not here_blocked and mv_cost[profile * fcount + _feature_at(terrain, grid_w, grid_h, nx, ny)] <= 0:
			# Terrain collision (§2.14): slide along the wall on one axis if
			# that is open (x first), else stand still. A unit already on an
			# impassable cell is free to leave it.
			if mv_cost[profile * fcount + _feature_at(terrain, grid_w, grid_h, nx, py)] > 0:
				ny = py
			elif mv_cost[profile * fcount + _feature_at(terrain, grid_w, grid_h, px, ny)] > 0:
				nx = px
			else:
				speed[row] = 0
				continue
		# sw-txnj.17 (U1Q28): a unit that reaches its firing position this
		# tick stands on it, so it fires in standing mode on the arrival
		# tick. Its moving flag stays 0: a moving volley would start a
		# cooldown the unit does not need.
		if at_fpos and Fixed.distance(nx, ny, gx, gy) <= arrive:
			x[row] = gx
			y[row] = gy
			speed[row] = 0
			facing[row] = _turn(facing[row], Fixed.atan2(dy, dx), mv_turn[profile])
			continue
		x[row] = nx
		y[row] = ny
		facing[row] = _turn(facing[row], Fixed.atan2(dy, dx), mv_turn[profile])
		moving[row] = 1
	u.put_column(&"x", x)
	u.put_column(&"y", y)
	u.put_column(&"facing", facing)
	u.put_column(&"speed", speed)
	u.put_column(&"moving", moving)
	if not flat:
		_falls(state, pre_level)


## R7.8: units that walked down 2 or more levels this tick land hard
## (Elevation.land), by unit ID (05 R9.1 step 4).
func _falls(state: BattleState, pre_level: PackedInt64Array) -> void:
	var r := state.rules
	var u := state.units
	var falls := []
	for row in u.count():
		if u.hp[row] > 0 and pre_level[row] - Elevation.level_at(r, u.x[row], u.y[row]) >= 2:
			falls.append([u.id_at(row), pre_level[row]])
	falls.sort()
	for f: Array in falls:
		var row := u.row_of(f[0])
		Elevation.land(state, f[0], f[1], u.x[row], u.y[row])


## The feature of the cell under (x, y), as BattleRules.feature_at reads it.
static func _feature_at(terrain: PackedByteArray, width: int, height: int, x: int, y: int) -> int:
	return terrain[clampi(y >> Fixed.FRAC_BITS, 0, height - 1) * width + clampi(x >> Fixed.FRAC_BITS, 0, width - 1)]


static func _cell_at(width: int, height: int, x: int, y: int) -> int:
	return clampi(y >> Fixed.FRAC_BITS, 0, height - 1) * width + clampi(x >> Fixed.FRAC_BITS, 0, width - 1)


## True if a unit with this movement profile can't enter the cell under a point.
static func _blocked(r: BattleRules, profile: int, x: int, y: int) -> bool:
	return r.mv_cost[profile * r.feature_count() + r.feature_at(x, y)] <= 0


static func _turn(current: int, desired: int, max_step: int) -> int:
	var diff := ((desired - current + Fixed.ANGLE_HALF) & Fixed.ANGLE_MASK) - Fixed.ANGLE_HALF
	return (current + clampi(diff, -max_step, max_step)) & Fixed.ANGLE_MASK


func _withdraw(state: BattleState, row: int) -> void:
	var sq := state.squads
	var col: PackedByteArray = sq.take_column(&"withdrawn")
	col[row] = 1
	sq.put_column(&"withdrawn", col)
	var sid := sq.id_at(row)
	for urow in Centroids.units_of(state, row):
		state.commands.despawn(&"unit", state.units.id_at(urow))
	state.events.push(&"squad_withdrawn", {"squad": sid, "player": sq.player[row]}, state.tick)
