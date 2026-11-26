class_name FiringPositions
extends RefCounted
## Per-unit firing positions under attack orders (GDD 02 §2.15 Closing to
## fire, U1Q28, U1Q29, sw-txnj.5). Run by MovementSystem before the anchors
## move. Writes BattleUnits.fpos / fx / fy and BattleSquads.fp_stop / fp_lack;
## nothing else writes them.
##
## - A squad *engages for positions* under Attack-move while it has an
##   engaged squad, and under Attack while it engages its ordered target.
##   The engaged squad must be seen by the side (fog: only seen units count).
## - Each living armed unit of such a squad has a firing position (HAS), lacks
##   one (LACKS), or can't have one from inside coherency (UNACHIEVABLE: no
##   standing mode, or every target unit is inside its minimum range plus the
##   stand-off). NONE: not evaluated yet, or the order no longer engages (the
##   unit returns to its slot).
## - Search (deterministic): the unit's own spot, then its slot, then rings
##   of STEP m around the slot up to MAX_RINGS or the coherency radius, ANGLES points over
##   the forward half circle toward the target centroid (0, +30, -30, ... 90
##   degrees); candidates outside coherency of the anchor or on a cell the
##   unit can't enter are skipped. The first candidate with a shot wins.
## - Shot from a point: some living unit of the engaged squad within range and
##   outside minimum range (+ STAND_OFF when the weapon has one), by squared
##   distance; an indirect standing mode needs nothing more, else one line of
##   fire trace to the nearest such unit (sw-txnj.3: ~same find rate as tracing
##   every unit, 2.3x cheaper).
## - Cost (sw-txnj.15: the ring search is skipped when no target unit is within
##   range + coherency of the anchor; terrain lines of sight are memoized per
##   cell pair in BattleState.los_memo; a unit's slot and shooter terms are
##   computed once per evaluation; the output is unchanged; sw-txnj.15 EVAL_CAP changes it only where it bites).
## - Cost (sw-txnj.3 recommendations): a unit is re-evaluated every CADENCE
##   ticks, staggered by row. A unit holding a position re-checks only that
##   point. At most EVAL_CAP re-evaluations per tick per battle (sw-txnj.15),
##   taken from the candidate list rotated by the tick; a deferred unit keeps
##   its code. First evaluations (NONE) are never capped, so a squad that
##   engages standing doesn't step forward first. At most SEARCH_CAP full
##   searches per tick, taken from the due list rotated by the tick (stateless
##   round robin). A unit whose slot is beyond range + coherency + REACH_SLACK
##   of the target centroid lacks a position without a search. The own spot and
##   the slot are tried uncapped (_near).
## - Anchor (fp_stop): stops once no armed unit is NONE or LACKS; once stopped
##   it moves again only after some unit has lacked a position for
##   HYSTERESIS_S (fp_lack = the tick the lack began, -1 none).
## - Per squad behaviour (sw-txnj.10, GDD 02 §2.15 Squad behaviours): the
##   coherency radius, stand-off, cadence and hysteresis come from the
##   squad's behaviour for its current order (BattleRules.bh_*); the
##   constants below are the defaults those arrays compile to. A behaviour
##   with stand_while(firing = false) takes no firing positions: its units
##   keep their slots and fire on the move.

enum { NONE, HAS, LACKS, UNACHIEVABLE }

const STEP: int = 2 * Fixed.ONE
const MAX_RINGS: int = 3
const ANGLES: int = 7
const CADENCE: int = BattleRules.BH_CADENCE
const SEARCH_CAP: int = 2
## Re-evaluations (units that already hold or lack a position) per tick per
## battle; first evaluations are never capped (sw-txnj.15).
const EVAL_CAP: int = 3
const STAND_OFF: int = BattleRules.BH_STAND_OFF
const REACH_SLACK: int = 10 * Fixed.ONE
const HYSTERESIS_S: int = BattleRules.BH_HYSTERESIS_S
## Line-of-sight memo entries kept per battle before it is cleared (sw-txnj.15).
const LOS_MEMO_MAX: int = 1 << 16


## Index into the BattleRules.bh_* arrays of squad `row`'s behaviour under
## its current order.
static func bh(state: BattleState, row: int) -> int:
	return state.rules.bh_at(state.squads.tmpl[row], state.squads.order[row])


## The squad row whose units squad `row` takes firing positions against, or
## -1 when its order doesn't engage (Hold, Move, no engagement, Attack on a
## squad other than its target), or when its behaviour takes no positions
## now: stand_while firing = false, or the anchor is outside its
## keep_distance band (it walks in formation until it is back inside).
## `closing` skips the behaviour tests: the squad it closes on regardless.
static func engaging(state: BattleState, row: int, closing: bool = false) -> int:
	var sq := state.squads
	if not sq.is_active(row) or sq.alive[row] == 0 or sq.engaged[row] < 0:
		return -1
	match sq.order[row]:
		BattleSquads.Order.ATTACK_MOVE:
			pass
		BattleSquads.Order.ATTACK:
			if sq.engaged[row] != sq.target[row]:
				return -1
		_:
			return -1
	var r := state.rules
	var i := bh(state, row)
	if not closing and r.bh_stand_firing[i] == 0:
		return -1
	var trow := sq.row_of(sq.engaged[row])
	if trow < 0 or not sq.is_active(trow) or sq.alive[trow] == 0:
		return -1
	if sq.seen_by[trow] & BattleSquads.bit(sq.player[row]) == 0:
		return -1
	if not closing and (r.bh_keep_min[i] >= 0 or r.bh_keep_max[i] >= 0):
		var d := Fixed.distance(sq.ax[row], sq.ay[row], sq.cx[trow], sq.cy[trow])
		if d < r.bh_keep_min[i] or (r.bh_keep_max[i] >= 0 and d > r.bh_keep_max[i]):
			return -1
	return trow


static func update(state: BattleState) -> void:
	var sq := state.squads
	var u := state.units
	var r := state.rules
	var fpos: PackedByteArray = u.take_column(&"fpos")
	var fx: PackedInt64Array = u.take_column(&"fx")
	var fy: PackedInt64Array = u.take_column(&"fy")
	# Pass 1: cheap tests per unit; the units that need an evaluation are listed
	# in candidate order. Pass 2 evaluates them (sw-txnj.15).
	var cand_u := PackedInt64Array()
	var cand_r := PackedInt64Array()
	var cand_t := PackedInt64Array()
	var cand_p := PackedByteArray()
	var cand_c := PackedByteArray()
	var targets := {}
	for row in sq.count():
		var trow := engaging(state, row)
		var units := Centroids.units_of(state, row)
		if trow < 0:
			for urow in units:
				fpos[urow] = NONE
			continue
		targets[row] = trow
		var radius := MovementSystem.coherency_m(state, row)
		var r2 := radius * radius
		var cadence := maxi(r.bh_cadence[bh(state, row)], 1)
		for urow in units:
			var w := u.weapon[urow]
			if u.hp[urow] <= 0 or w < 0:
				fpos[urow] = NONE
				continue
			if r.pick_mode(w, false) < 0:
				fpos[urow] = UNACHIEVABLE
				continue
			var p := fpos[urow]
			var on_cadence := (state.tick + urow) % cadence == 0
			if p == HAS:
				var dx := fx[urow] - sq.ax[row]
				var dy := fy[urow] - sq.ay[row]
				if dx * dx + dy * dy > r2:
					p = LACKS
				elif on_cadence and u.fired_tick[urow] < state.tick - cadence and not _shot_from(state, _shooter(state, urow), trow, fx[urow], fy[urow]):
					# A unit that fired within the cadence has its shot: the
					# fire pass just checked it (no trace needed).
					p = LACKS
			if p == NONE or (p != HAS and on_cadence):
				# A first evaluation (NONE) always runs; a re-evaluation is
				# budgeted (EVAL_CAP per tick) and keeps its code when deferred.
				cand_u.append(urow)
				cand_r.append(row)
				cand_t.append(trow)
				cand_p.append(p)
				cand_c.append(0 if p == NONE else 1)
			fpos[urow] = p
	var run := _budget(cand_c, state.tick)
	var due := PackedInt64Array()
	var due_t := PackedInt64Array()
	for i in cand_u.size():
		if run[i] == 0:
			continue
		var urow := cand_u[i]
		var row := cand_r[i]
		var trow := cand_t[i]
		var p := int(cand_p[i])
		var slot := MovementSystem.slot_point(state, urow, row)
		if _too_far(state, urow, row, trow, slot):
			p = LACKS
		elif _near(state, urow, row, trow, slot, _shooter(state, urow), fx, fy):
			p = HAS
		elif _min_blocked(state, urow, row, trow, slot):
			p = UNACHIEVABLE
		else:
			if p == NONE:
				p = LACKS
			due.append(urow)
			due_t.append(trow)
		fpos[urow] = p
	var n := due.size()
	if n > 0:
		var start := state.tick % n
		for i in mini(SEARCH_CAP, n):
			var k := (start + i) % n
			var urow := due[k]
			fpos[urow] = _search(state, urow, sq.row_of(u.squad[urow]), due_t[k], fx, fy)
	u.put_column(&"fpos", fpos)
	u.put_column(&"fx", fx)
	u.put_column(&"fy", fy)
	_anchors(state, targets)


## Hysteresis per squad: fp_stop = 1 holds the anchor for firing positions.
static func _anchors(state: BattleState, targets: Dictionary) -> void:
	var sq := state.squads
	var u := state.units
	var stop: PackedByteArray = sq.take_column(&"fp_stop")
	var lack: PackedInt64Array = sq.take_column(&"fp_lack")
	for row in sq.count():
		if not targets.has(row):
			stop[row] = 0
			lack[row] = -1
			continue
		var lacking := false
		for urow in Centroids.units_of(state, row):
			if u.hp[urow] > 0 and u.weapon[urow] >= 0 and (u.fpos[urow] == NONE or u.fpos[urow] == LACKS):
				lacking = true
				break
		if not lacking:
			stop[row] = 1
			lack[row] = -1
			continue
		if lack[row] < 0:
			lack[row] = state.tick
		if stop[row] == 1 and state.tick - lack[row] < state.rules.bh_hysteresis[bh(state, row)]:
			continue
		stop[row] = 0
	sq.put_column(&"fp_stop", stop)
	sq.put_column(&"fp_lack", lack)


## True if the unit's slot is too far from the target for any ring to reach.
static func _too_far(state: BattleState, urow: int, row: int, trow: int, slot: PackedInt64Array) -> bool:
	var sq := state.squads
	var reach := state.rules.wp_range[state.units.weapon[urow]] + MovementSystem.coherency_m(state, row) + REACH_SLACK
	return not Fixed.length_within(sq.cx[trow] - slot[0], sq.cy[trow] - slot[1], reach)


## The first two candidates, cheap enough to test uncapped: the unit's own
## spot (inside coherency), then its slot. Writes fx, fy on success.
static func _near(state: BattleState, urow: int, row: int, trow: int, slot: PackedInt64Array, sh: PackedInt64Array, fx: PackedInt64Array, fy: PackedInt64Array) -> bool:
	var sq := state.squads
	var u := state.units
	var radius := MovementSystem.coherency_m(state, row)
	var odx := u.x[urow] - sq.ax[row]
	var ody := u.y[urow] - sq.ay[row]
	if odx * odx + ody * ody <= radius * radius and _shot_from(state, sh, trow, u.x[urow], u.y[urow]):
		fx[urow] = u.x[urow]
		fy[urow] = u.y[urow]
		return true
	if _shot_from(state, sh, trow, slot[0], slot[1]):
		fx[urow] = slot[0]
		fy[urow] = slot[1]
		return true
	return false


## The ring search (own spot and slot already tried by _near); writes fx, fy
## on success. Returns the new fpos code.
static func _search(state: BattleState, urow: int, row: int, trow: int, fx: PackedInt64Array, fy: PackedInt64Array) -> int:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var radius := MovementSystem.coherency_m(state, row)
	var r2 := radius * radius
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	var slot := MovementSystem.slot_point(state, urow, row)
	var gx := slot[0]
	var gy := slot[1]
	var max_x := Fixed.from_int(r.width) - 1
	var max_y := Fixed.from_int(r.height) - 1
	var profile := r.ut_movement[u.tmpl[urow]]
	var sh := _shooter(state, urow)
	# Exact prune (sw-txnj.15): a candidate shoots only from within coherency
	# of the anchor and at a target unit within range of it, so a target unit
	# farther than range + coherency from the anchor makes every ring fail.
	var reach := radius + r.wp_range[u.weapon[urow]]
	if not _any_unit_within(state, trow, ax, ay, reach * reach):
		return LACKS
	var toward := Fixed.atan2(sq.cy[trow] - gy, sq.cx[trow] - gx)
	var spread := Fixed.ANGLE_HALF / (ANGLES - 1)
	# The angle directions are the same on every ring: take their cos and sin once.
	var dir_x := PackedInt64Array()
	var dir_y := PackedInt64Array()
	for j in ANGLES:
		# 0, +1, -1, +2, -2 ... across the forward half circle.
		var idx := (j + 1) / 2
		var sgn := 1 if j % 2 == 1 else -1
		var ang := (toward + sgn * idx * spread) & Fixed.ANGLE_MASK
		dir_x.append(Fixed.fcos(ang))
		dir_y.append(Fixed.fsin(ang))
	for k in range(1, MAX_RINGS + 1):
		var rad := k * STEP
		if rad > radius:
			break
		for j in ANGLES:
			var px := gx + Fixed.mul(rad, dir_x[j])
			var py := gy + Fixed.mul(rad, dir_y[j])
			if px < 0 or py < 0 or px > max_x or py > max_y:
				continue
			var cdx := px - ax
			var cdy := py - ay
			if cdx * cdx + cdy * cdy > r2:
				continue
			if MovementSystem._blocked(r, profile, px, py):
				continue
			if _shot_from(state, sh, trow, px, py):
				fx[urow] = px
				fy[urow] = py
				return HAS
	# No candidate: the anchor has to close.
	return LACKS


## Which candidates run this tick (sw-txnj.15): every first evaluation (flag
## 0 in `capped`), and EVAL_CAP of the re-evaluations (flag 1), taken from the
## re-evaluation list rotated by the tick (stateless round robin). A deferred
## candidate keeps its code and is evaluated on a later tick.
static func _budget(capped: PackedByteArray, tick: int) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(capped.size())
	var again := PackedInt64Array()
	for i in capped.size():
		if capped[i] == 0:
			run[i] = 1
		else:
			again.append(i)
	var n := again.size()
	if n <= EVAL_CAP:
		for i in n:
			run[again[i]] = 1
	else:
		var start := tick % n
		for k in EVAL_CAP:
			run[again[(start + k) % n]] = 1
	return run


## True if some living unit of squad `trow` is within squared distance `d2`
## of (ax, ay): the ring search's prune (sw-txnj.15).
static func _any_unit_within(state: BattleState, trow: int, ax: int, ay: int, d2: int) -> bool:
	var u := state.units
	for t in Centroids.units_of(state, trow):
		if u.hp[t] > 0:
			var dx := u.x[t] - ax
			var dy := u.y[t] - ay
			if dx * dx + dy * dy <= d2:
				return true
	return false


## True if every living target unit is inside the unit's minimum range (plus
## its squad's stand-off) from its slot: advancing can't help, so it has no
## achievable position and doesn't hold the anchor.
static func _min_blocked(state: BattleState, urow: int, row: int, trow: int, slot: PackedInt64Array) -> bool:
	var mn := _min_range(state, urow)
	if mn <= 0:
		return false
	var u := state.units
	var near := 1 << 62
	for t in Centroids.units_of(state, trow):
		if u.hp[t] > 0:
			var ddx := u.x[t] - slot[0]
			var ddy := u.y[t] - slot[1]
			near = mini(near, ddx * ddx + ddy * ddy)
	return near < mn * mn


static func _min_range(state: BattleState, urow: int) -> int:
	var mn := state.rules.wp_min_range[state.units.weapon[urow]]
	if mn <= 0:
		return 0
	var row := state.squads.row_of(state.units.squad[urow])
	return mn + (state.rules.bh_stand_off[bh(state, row)] if row >= 0 else STAND_OFF)


## Whether unit `urow` would have a standing shot at squad `trow` from the
## point (px, py): a living target unit within range and outside minimum range
## plus the stand-off, and an indirect standing mode or a clear line to the
## nearest such unit.
static func point_shot(state: BattleState, urow: int, trow: int, px: int, py: int) -> bool:
	return _shot_from(state, _shooter(state, urow), trow, px, py)


## What a shot by unit `urow` needs, computed once per unit per evaluation
## (sw-txnj.15): [0 if its weapon has no standing mode, else 1, range squared,
## minimum range (stand-off included) squared, 1 if the mode is indirect].
static func _shooter(state: BattleState, urow: int) -> PackedInt64Array:
	var r := state.rules
	var w := state.units.weapon[urow]
	var m := r.pick_mode(w, false)
	if w < 0 or m < 0:
		return PackedInt64Array([0, 0, 0, 0])
	var rng := r.wp_range[w]
	var mn := _min_range(state, urow)
	return PackedInt64Array([1, rng * rng, mn * mn, 1 if r.md_indirect[m] != 0 else 0])


## point_shot from a precomputed shooter (see _shooter).
static func _shot_from(state: BattleState, sh: PackedInt64Array, trow: int, px: int, py: int) -> bool:
	if sh[0] == 0:
		return false
	var u := state.units
	var rng2 := sh[1]
	var mn2 := sh[2]
	var best := -1
	var best_d := 1 << 62
	for t in Centroids.units_of(state, trow):
		if u.hp[t] <= 0:
			continue
		var dx := u.x[t] - px
		var dy := u.y[t] - py
		var d := dx * dx + dy * dy
		if d > rng2 or d < mn2:
			continue
		if sh[3] != 0:
			return true
		if d < best_d:
			best_d = d
			best = t
	return best >= 0 and _los(state, px, py, u.x[best], u.y[best])


## BattleRules.los with the terrain trace memoized per cell pair in
## state.los_memo (sw-txnj.15): the same answer, without re-tracing a line the
## units have already asked about. Clearing the memo never changes a result.
static func _los(state: BattleState, ax: int, ay: int, bx: int, by: int) -> bool:
	var r := state.rules
	if Fixed.length_within(bx - ax, by - ay, BattleRules.AWARENESS):
		return true
	var x0 := clampi(Fixed.to_int_floor(ax), 0, r.width - 1)
	var y0 := clampi(Fixed.to_int_floor(ay), 0, r.height - 1)
	var x1 := clampi(Fixed.to_int_floor(bx), 0, r.width - 1)
	var y1 := clampi(Fixed.to_int_floor(by), 0, r.height - 1)
	var cells := r.width * r.height
	var key := (y0 * r.width + x0) * cells + y1 * r.width + x1
	var memo: Dictionary = state.los_memo
	var known: int = memo.get(key, -1)
	if known >= 0:
		return known == 1
	if memo.size() >= LOS_MEMO_MAX:
		memo.clear()
	var seen := r.los_cells(x0, y0, x1, y1)
	memo[key] = 1 if seen else 0
	return seen
