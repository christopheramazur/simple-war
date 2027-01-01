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
## - Lanes inside the squad (fire.squad_lanes, SquadLanes): a unit that has a
##   position behind a squad-mate looks for a better one, under a cap of its
##   own (_clear_lanes). It keeps the one it has until it finds it, so
##   this never stops the squad or its fire.
## - Cost (sw-txnj.3 recommendations): a unit is re-evaluated every CADENCE
##   ticks, staggered by its slot and its squad's number on its side. A unit
##   holding a position re-checks only that point. At most SEARCH_CAP full
##   searches per tick per battle. The caps are dealt out one side at a time
##   (_serve), so neither side waits for the other's units, and a side's own
##   list is rotated by the tick (stateless round robin). A unit whose
##   slot is beyond range + coherency + REACH_SLACK of the target centroid
##   lacks a position without a search. The own spot and the slot are tried
##   on a unit's first evaluation uncapped (so a squad that engages standing
##   doesn't step forward first). Re-evaluations of units that lack a
##   position or can't have one are capped at EVAL_CAP per tick per battle
##   (sw-txnj.15, sw-0jm5), dealt out the same way; a deferred unit keeps
##   its code until a later tick picks it. A unit
##   losing its position is re-evaluated under the same cap.
## - Cost, exact (sw-0jm5): columns and each target squad's living positions
##   are read once per tick, engaging() runs batched (_engaging_rows), slots
##   come from one formation frame per squad, and the ring search is skipped
##   when no target unit is within range + coherency of the anchor.
##   Measured with docs/design/u1/scripts/fp/fp_cost.gd at 40 squads: 1.40
##   -> 0.77 ms/t exact, 0.60 with EVAL_CAP; fp_dps.gd is the sign-off.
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
## Of the units that look for a clear lane in one tick, one in so many is served
## even beyond SEARCH_CAP: a squad looks all at once, every `every_s`.
const LANE_SHARE: int = 3
## Re-evaluations (units that already lack a position or can't have one) per
## beat (BattleRules.beat_ticks: a tenth of a second) per battle; first
## evaluations are never capped (sw-txnj.15, sw-0jm5).
## Both caps are even, so two sides get equal shares (sw-mv0m.8).
const EVAL_CAP: int = 4
## _evaluate's code for "lacks, and its ring search is due" (never stored).
const DUE: int = 4
const STAND_OFF: int = BattleRules.BH_STAND_OFF
const REACH_SLACK: int = 10 * Fixed.ONE
const HYSTERESIS_S: int = BattleRules.BH_HYSTERESIS_S


## Index into the BattleRules.bh_* arrays of squad `row`'s behaviour under
## its current order.
static var _NO_KEEP := PackedInt64Array()


static func bh(state: BattleState, row: int) -> int:
	return state.rules.bh_at(state.squads.tmpl[row], state.squads.order[row])


## The keep_distance band of squad `row` under behaviour `i` (fixed, -1 =
## none): its order's judged band when the order carried one
## (BattleState.order_keep, sw-l1su.59), else its behaviour's.
static func keep_min(state: BattleState, row: int, i: int) -> int:
	if not state.order_keep.is_empty():
		var k: PackedInt64Array = state.order_keep.get(state.squads.id_at(row), _NO_KEEP)
		if k.size() == 2:
			return k[0]
	return state.rules.bh_keep_min[i]


static func keep_max(state: BattleState, row: int, i: int) -> int:
	if not state.order_keep.is_empty():
		var k: PackedInt64Array = state.order_keep.get(state.squads.id_at(row), _NO_KEEP)
		if k.size() == 2:
			return k[1]
	return state.rules.bh_keep_max[i]


## True when squad `row`'s order carries its own band (it stands inside it).
static func has_order_keep(state: BattleState, row: int) -> bool:
	return not state.order_keep.is_empty() and state.order_keep.has(state.squads.id_at(row))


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
	var kmin := keep_min(state, row, i)
	var kmax := keep_max(state, row, i)
	if not closing and (kmin >= 0 or kmax >= 0):
		var d := Fixed.distance(sq.ax[row], sq.ay[row], sq.cx[trow], sq.cy[trow])
		if d < kmin or (kmax >= 0 and d > kmax):
			return -1
	return trow


## engaging(state, row) for every squad row at once, from columns read once
## (sw-0jm5: the per-row version reads a dozen properties per call). Must
## agree with engaging() row for row (test_engaging_rows_matches_engaging).
static func _engaging_rows(state: BattleState) -> PackedInt64Array:
	var sq := state.squads
	var r := state.rules
	var n := sq.count()
	var out := PackedInt64Array()
	out.resize(n)
	out.fill(-1)
	var destroyed := sq.destroyed
	var withdrawn := sq.withdrawn
	var alive := sq.alive
	var engaged := sq.engaged
	var order := sq.order
	var target := sq.target
	var tmpl := sq.tmpl
	var seen_by := sq.seen_by
	var player := sq.player
	var stand_firing := r.bh_stand_firing
	var erow := sq.rows_of(engaged)
	var keep_min := r.bh_keep_min
	var keep_max := r.bh_keep_max
	var judged := not state.order_keep.is_empty()
	for row in n:
		var e := engaged[row]
		if e < 0 or alive[row] == 0 or destroyed[row] != 0 or withdrawn[row] != 0:
			continue
		var o := order[row]
		if o == BattleSquads.Order.ATTACK:
			if e != target[row]:
				continue
		elif o != BattleSquads.Order.ATTACK_MOVE:
			continue
		var i := tmpl[row] * BattleRules.BH_ORDERS + o  # r.bh_at
		if stand_firing[i] == 0:
			continue
		var trow := erow[row]
		if trow < 0 or destroyed[trow] != 0 or withdrawn[trow] != 0 or alive[trow] == 0:
			continue
		if seen_by[trow] & (1 << player[row]) == 0:
			continue
		var kmin := keep_min[i]
		var kmax := keep_max[i]
		if judged:
			kmin = FiringPositions.keep_min(state, row, i)
			kmax = FiringPositions.keep_max(state, row, i)
		if kmin >= 0 or kmax >= 0:
			var d := Fixed.distance(sq.ax[row], sq.ay[row], sq.cx[trow], sq.cy[trow])
			if d < kmin or (kmax >= 0 and d > kmax):
				continue
		out[row] = trow
	return out


static func update(state: BattleState) -> void:
	var sq := state.squads
	var u := state.units
	var r := state.rules
	var tick := state.tick
	# Cadences and budgets run on beats, the same pace a second at any rate.
	var beat := tick / state.rules.beat_ticks
	var on_beat := tick % state.rules.beat_ticks == 0
	var fpos: PackedByteArray = u.take_column(&"fpos")
	var fx: PackedInt64Array = u.take_column(&"fx")
	var fy: PackedInt64Array = u.take_column(&"fy")
	# Columns read once per tick (sw-0jm5): a property read per unit per tick
	# was the cost of this pass, not the rules it applies.
	var hp := u.hp
	var weapon := u.weapon
	var ux := u.x
	var uy := u.y
	var fired := u.fired_tick
	var uslot := u.slot
	var stand := _standing_modes(r)
	var shots := {}
	var due := {}  # player -> unit rows whose ring search is due
	var again := {}  # player -> unit rows due for another look
	var placed := {}  # player -> unit rows that may stand behind a squad-mate
	var number := {}  # player -> squads of that side counted so far
	var targets := {}
	var engage := _engaging_rows(state)
	# Living armed units per squad that lack a position (LACKS or NONE), kept
	# up to date through both passes, for the anchors.
	var lacking := PackedInt64Array()
	lacking.resize(sq.count())
	for row in sq.count():
		var trow := engage[row]
		var units := Centroids.units_of(state, row)
		var side := sq.player[row]
		var nth: int = number.get(side, 0)
		number[side] = nth + 1
		if trow < 0:
			for urow in units:
				fpos[urow] = NONE
			continue
		targets[row] = trow
		var tgt: PackedInt64Array = shots.get(trow, PackedInt64Array())
		if tgt.is_empty():
			tgt = living_of(state, trow)
			shots[trow] = tgt
		var bhi := bh(state, row)
		var radius := r.bh_coherency[bhi]
		var r2 := radius * radius
		var cadence := maxi(r.bh_cadence[bhi], 1)
		var stand_off := r.bh_stand_off[bhi]
		var ax := sq.ax[row]
		var ay := sq.ay[row]
		var frame := PackedInt64Array()
		# The whole squad looks at its lanes at once: one list of where all stand.
		var looks := r.squad_lanes != null and (tick + nth) % r.squad_lanes.every == 0
		for urow in units:
			var w := weapon[urow]
			if hp[urow] <= 0 or w < 0:
				fpos[urow] = NONE
				continue
			var m := stand[w]
			if m < 0:
				fpos[urow] = UNACHIEVABLE
				continue
			var p := fpos[urow]
			var on_cadence := on_beat and (beat + nth + uslot[urow]) % cadence == 0
			if p == HAS:
				var dx := fx[urow] - ax
				var dy := fy[urow] - ay
				if dx * dx + dy * dy > r2:
					p = LACKS
				elif on_cadence and fired[urow] < tick - cadence * r.beat_ticks:
					# A unit that fired within the cadence has its shot: the
					# fire pass just checked it (no trace needed).
					var sh := _shooter(r, w, m, stand_off)
					if not _shot(r, tgt, sh, fx[urow], fy[urow]):
						p = LACKS
			if p == NONE:
				# A first evaluation always runs now, so a squad that engages
				# standing doesn't step forward first.
				if frame.is_empty():
					frame = _slot_frame(state, row)
				p = _evaluate(state, urow, row, trow, tgt, _shooter(r, w, m, stand_off), _slot_at(frame, uslot[urow]), fx, fy)
				if p == DUE:
					p = LACKS
					_add(due, side, urow)
			elif p != HAS and on_cadence:
				# A re-evaluation is budgeted (EVAL_CAP per beat); a deferred
				# unit keeps its code.
				_add(again, side, urow)
			if p == LACKS:
				lacking[row] += 1
			elif p == HAS and looks and r.md_indirect[m] == 0 and r.md_lobbed[m] == 0 \
					and tick >= u.lane_again[urow]:
				_add(placed, side, urow)
			fpos[urow] = p
	for urow in _serve(again, EVAL_CAP, beat):
		var row := sq.row_of(u.squad[urow])
		var trow := engage[row]
		var w := weapon[urow]
		var sh := _shooter(r, w, stand[w], r.bh_stand_off[bh(state, row)])
		var slot := _slot_at(_slot_frame(state, row), uslot[urow])
		var p := _evaluate(state, urow, row, trow, shots[trow], sh, slot, fx, fy)
		if p == DUE:
			p = LACKS
			_add(due, sq.player[row], urow)
		lacking[row] += int(p == LACKS) - int(fpos[urow] == LACKS)
		fpos[urow] = p
	for urow in _serve(due, SEARCH_CAP, beat):
		var row := sq.row_of(u.squad[urow])
		var trow := engage[row]
		var w := weapon[urow]
		var sh := _shooter(r, w, stand[w], r.bh_stand_off[bh(state, row)])
		var p := _search(state, urow, row, trow, shots[trow], sh, fx, fy)
		if p != LACKS:
			lacking[row] -= 1
		fpos[urow] = p
	if not placed.is_empty():
		_clear_lanes(state, placed, beat, shots, engage, fpos, fx, fy)
	u.put_column(&"fpos", fpos)
	u.put_column(&"fx", fx)
	u.put_column(&"fy", fy)
	_anchors(state, targets, lacking)


## The units of `placed` (by side) that stand behind a squad-mate get a better
## spot: SEARCH_CAP of them, or one in LANE_SHARE if that is more.
static func _clear_lanes(state: BattleState, placed: Dictionary, beat: int, shots: Dictionary, engage: PackedInt64Array, fpos: PackedByteArray, fx: PackedInt64Array, fy: PackedInt64Array) -> void:
	var sq := state.squads
	var u := state.units
	var spare := state.rules.squad_lanes.spare
	var behind := {}
	var mates := {}
	for side: int in placed:
		for urow: int in placed[side]:
			var row := sq.row_of(u.squad[urow])
			if not mates.has(row):
				mates[row] = SquadLanes.mates(state, row, shots[engage[row]], fpos, fx, fy)
			var at := SquadLanes.aim_point(state, urow, fx[urow], fy[urow], shots[engage[row]])
			if SquadLanes.blocked(state, urow, fx[urow], fy[urow], at[0], at[1], mates[row], spare):
				_add(behind, side, urow)
	var waiting := 0
	for side: int in behind:
		waiting += (behind[side] as PackedInt64Array).size()
	for urow in _serve(behind, maxi(SEARCH_CAP, waiting / LANE_SHARE), beat):
		var row := sq.row_of(u.squad[urow])
		var found := _clear_spot(state, urow, row, shots[engage[row]], mates[row], fx, fy)
		u.set_value(u.id_at(urow), &"lane_again", state.tick + (state.rules.squad_lanes.settle if found else state.rules.squad_lanes.retry))
		if found:
			mates[row] = SquadLanes.mates(state, row, shots[engage[row]], fpos, fx, fy)


## Moves unit `urow`'s position to its place in the squad's arrangement, or to a
## spot on a ring round it, that has a shot and a clear lane and where no mate
## stands: the one with the shortest walk, a lane it closes to a mate counting as
## the metres a lane is worth. Its place is worth any walk: the squad weighed that
## when it arranged itself. True if there is one worth it.
static func _clear_spot(state: BattleState, urow: int, row: int, tgt: PackedInt64Array, mates: PackedInt64Array, fx: PackedInt64Array, fy: PackedInt64Array) -> bool:
	var r := state.rules
	var l := r.squad_lanes
	var sq := state.squads
	var u := state.units
	var w := u.weapon[urow]
	var sh := _shooter(r, w, r.pick_mode(w, false), r.bh_stand_off[bh(state, row)])
	var slot := _slot_at(_slot_frame(state, row), u.slot[urow])
	var at := SquadLanes.aim_point(state, urow, fx[urow], fy[urow], tgt)
	var toward := Fixed.atan2(at[1] - slot[1], at[0] - slot[0])
	var radius := r.bh_coherency[bh(state, row)]
	var cls := r.sq_route_class[sq.tmpl[row]]
	var foot := r.ut_foot[u.tmpl[urow]]
	var half := r.ut_hit[u.tmpl[urow]] / 2 + l.spare
	var hid := SquadLanes.hides(urow, fx[urow], fy[urow], half, mates)
	var best := l.lane
	var spot := PackedInt64Array()
	for k in l.rings.size() + 1:
		for j in (ANGLES if k > 0 else 1):
			var px := slot[0]
			var py := slot[1]
			if k > 0:
				var ang := (toward + (1 if j % 2 == 1 else -1) * ((j + 1) / 2) * (Fixed.ANGLE_HALF / (ANGLES - 1))) & Fixed.ANGLE_MASK
				px += Fixed.mul(l.rings[k - 1], Fixed.fcos(ang))
				py += Fixed.mul(l.rings[k - 1], Fixed.fsin(ang))
			# The cheap tests first: all are needed, so their order changes nothing.
			var cost := Fixed.distance(u.x[urow], u.y[urow], px, py)
			if k == 0 and sq.arranged[row] != 0:
				cost = mini(cost, best - 1)
			if cost >= best or px < 0 or py < 0 or px >= Fixed.from_int(r.width) or py >= Fixed.from_int(r.height) \
					or Fixed.distance(px, py, sq.ax[row], sq.ay[row]) > radius:
				continue
			var free := true
			for o in range(0, mates.size(), SquadLanes.M):
				if mates[o] != urow and absi(mates[o + 1] - px) < foot and absi(mates[o + 2] - py) < foot:
					free = false
					break
			if not free or SquadLanes.blocked(state, urow, px, py, at[0], at[1], mates, l.spare):
				continue
			cost += maxi(SquadLanes.hides(urow, px, py, half, mates) - hid, 0) * l.lane
			if cost >= best or not r.routes.passable(r, cls, px, py) or not r.los(u.x[urow], u.y[urow], px, py) or not _shot(r, tgt, sh, px, py):
				continue
			best = cost
			spot = PackedInt64Array([px, py])
	if spot.is_empty():
		return false
	fx[urow] = spot[0]
	fy[urow] = spot[1]
	return true


static func _add(by_side: Dictionary, side: int, urow: int) -> void:
	var rows: PackedInt64Array = by_side.get(side, PackedInt64Array())
	rows.append(urow)
	by_side[side] = rows


## The unit rows that get this tick's budget: `cap` in all, dealt out one per
## side in turn, so sides with as many units waiting get the same share, and
## what one side does not need goes to the other. The side that is dealt first
## changes with the tick (it matters only with three sides or more), and each
## side's own list is rotated by the tick (stateless round robin).
static func _serve(by_side: Dictionary, cap: int, tick: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	if by_side.is_empty():
		return out
	var sides := by_side.keys()
	sides.sort()
	var given := 0
	var dealt := true
	while out.size() < cap and dealt:
		dealt = false
		for i in sides.size():
			var rows: PackedInt64Array = by_side[sides[(tick + i) % sides.size()]]
			if given < rows.size() and out.size() < cap:
				out.append(rows[(tick + given) % rows.size()])
				dealt = true
		given += 1
	return out


## Hysteresis per squad: fp_stop = 1 holds the anchor for firing positions.
## `lacking[row]`: its living armed units that are NONE or LACKS (update
## keeps the count; empty: counted here from the fpos column).
static func _anchors(state: BattleState, targets: Dictionary, lacking: PackedInt64Array = PackedInt64Array()) -> void:
	var sq := state.squads
	if lacking.is_empty():
		var u := state.units
		lacking.resize(sq.count())
		for row in targets:
			for urow in Centroids.units_of(state, row):
				var p := u.fpos[urow]
				if (p == NONE or p == LACKS) and u.hp[urow] > 0 and u.weapon[urow] >= 0:
					lacking[row] += 1
	var stop: PackedByteArray = sq.take_column(&"fp_stop")
	var lack: PackedInt64Array = sq.take_column(&"fp_lack")
	for row in sq.count():
		if not targets.has(row):
			stop[row] = 0
			lack[row] = -1
			continue
		if lacking[row] == 0:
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


## Evaluates unit `urow` of squad `row` against squad `trow` (living
## positions `tgt`, shooter `sh`, formation slot point `slot`): its own spot
## inside coherency, then its slot. Writes fx, fy on success. Returns HAS,
## UNACHIEVABLE, LACKS (too far for any ring to reach: no search), or DUE
## (lacks, and its ring search is due).
static func _evaluate(state: BattleState, urow: int, row: int, trow: int, tgt: PackedInt64Array, sh: PackedInt64Array, slot: PackedInt64Array, fx: PackedInt64Array, fy: PackedInt64Array) -> int:
	var r := state.rules
	var sq := state.squads
	var u := state.units
	var radius := r.bh_coherency[bh(state, row)]
	var reach := r.wp_range[u.weapon[urow]] + radius + REACH_SLACK + Elevation.max_reach_bonus(r)
	var cdx := sq.cx[trow] - slot[0]
	var cdy := sq.cy[trow] - slot[1]
	if cdx * cdx + cdy * cdy > reach * reach + reach:
		# Too far for any ring to reach: Fixed.distance(slot, centroid) >
		# reach, without the square root (it rounds to nearest, so it exceeds
		# reach exactly when the squared length exceeds reach * reach + reach).
		return LACKS
	var x := u.x[urow]
	var y := u.y[urow]
	var odx := x - sq.ax[row]
	var ody := y - sq.ay[row]
	if odx * odx + ody * ody <= radius * radius and _shot(r, tgt, sh, x, y):
		fx[urow] = x
		fy[urow] = y
		return HAS
	if _shot(r, tgt, sh, slot[0], slot[1]):
		fx[urow] = slot[0]
		fy[urow] = slot[1]
		return HAS
	if _min_blocked(tgt, sh, slot):
		return UNACHIEVABLE
	return DUE


## What MovementSystem.slot_point needs of squad `row`, read once: [shape,
## members, spacing, cos and sin of its facing, anchor x, y, map max x, y],
## then the slot points when the formation is fitted to the ground
## (FormationFit), or under the momentum model wherever they are (SquadLayout).
static func _slot_frame(state: BattleState, row: int) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var st := sq.tmpl[row]
	var members := sq.form_size[row]
	if members <= 0:
		members = r.sq_members[st].size()
	var facing := sq.facing[row]
	var c := Fixed.fcos(facing)
	var s := Fixed.fsin(facing)
	var frame := PackedInt64Array([r.sq_shape[st], members, r.sq_spacing[st], c, s,
		sq.ax[row], sq.ay[row], Fixed.from_int(r.width) - 1, Fixed.from_int(r.height) - 1])
	if r.motion != null:
		frame.append_array(SquadLayout.by_slot(state, row, members))
	else:
		frame.append_array(FormationFit.points(state, row, members, c, s))
	return frame


## MovementSystem.slot_point for formation slot `slot` of the squad `frame`
## (see _slot_frame) describes.
static func _slot_at(frame: PackedInt64Array, slot: int) -> PackedInt64Array:
	if frame.size() > 9:
		return frame.slice(9 + 2 * slot, 11 + 2 * slot)
	var off := Formation.offset_cs(frame[0], slot, frame[1], frame[2], frame[3], frame[4])
	return PackedInt64Array([mini(maxi(frame[5] + off[0], 0), frame[7]), mini(maxi(frame[6] + off[1], 0), frame[8])])


## Moves the firing position unit `urow` holds to (x, y): a side-step out of a
## blocked lane (FireLanes), which has checked it. It is kept like any other.
static func shift(state: BattleState, urow: int, x: int, y: int) -> void:
	state.units.set_value(state.units.id_at(urow), &"fx", x)
	state.units.set_value(state.units.id_at(urow), &"fy", y)


## True if the unit's slot is too far from the target for any ring to reach.
static func _too_far(state: BattleState, urow: int, row: int, trow: int) -> bool:
	var sq := state.squads
	var slot := MovementSystem.slot_point(state, urow, row)
	var reach := state.rules.wp_range[state.units.weapon[urow]] + MovementSystem.coherency_m(state, row) + REACH_SLACK + Elevation.max_reach_bonus(state.rules)
	return Fixed.distance(slot[0], slot[1], sq.cx[trow], sq.cy[trow]) > reach


## The ring search (own spot and slot already tried); writes fx, fy on
## success. Returns the new fpos code. `tgt` and `sh` as for _shot.
static func _search(state: BattleState, urow: int, row: int, trow: int, tgt: PackedInt64Array, sh: PackedInt64Array, fx: PackedInt64Array, fy: PackedInt64Array) -> int:
	var r := state.rules
	var sq := state.squads
	var radius := MovementSystem.coherency_m(state, row)
	var r2 := radius * radius
	var ax := sq.ax[row]
	var ay := sq.ay[row]
	# Exact prune (sw-0jm5): a candidate lies within coherency of the anchor
	# and shoots only at a target unit within range of it, so when every
	# target unit is farther than range + coherency from the anchor, every
	# candidate fails.
	var reach := radius + r.wp_range[state.units.weapon[urow]] + Elevation.max_reach_bonus(r)
	var reach2 := reach * reach
	var any := false
	for i in range(0, tgt.size(), 2):
		var tdx := tgt[i] - ax
		var tdy := tgt[i + 1] - ay
		if tdx * tdx + tdy * tdy <= reach2:
			any = true
			break
	if not any:
		return LACKS
	var slot := _slot_at(_slot_frame(state, row), state.units.slot[urow])
	var gx := slot[0]
	var gy := slot[1]
	var max_x := Fixed.from_int(r.width) - 1
	var max_y := Fixed.from_int(r.height) - 1
	var profile := r.ut_movement[state.units.tmpl[urow]]
	# MovementSystem._blocked, read once: the cost row of the unit's profile.
	var cost_row := profile * r.feature_count()
	var mv_cost := r.mv_cost
	var terrain := r.terrain
	var width := r.width
	var height := r.height
	var rng2 := sh[0]
	var mn2 := sh[1]
	var flat := r.elev.is_empty()
	var toward := Fixed.atan2(sq.cy[trow] - gy, sq.cx[trow] - gx)
	var spread := Fixed.ANGLE_HALF / (ANGLES - 1)
	# The directions are the same on every ring: their cos and sin once.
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
			# _shot, its range test first (cheap; the conditions are all
			# required, so the order doesn't change the answer).
			var best := -1
			var best_d := 1 << 62
			for i in range(0, tgt.size(), 2):
				var tdx := tgt[i] - px
				var tdy := tgt[i + 1] - py
				var d := tdx * tdx + tdy * tdy
				if not flat:
					var hr := sh[3] + Elevation.reach_bonus(r, px, py, tgt[i], tgt[i + 1])
					rng2 = hr * hr
				if d > rng2 or d < mn2:
					continue
				if d < best_d:
					best_d = d
					best = i
			if best < 0:
				continue
			var cell := clampi(py >> Fixed.FRAC_BITS, 0, height - 1) * width + clampi(px >> Fixed.FRAC_BITS, 0, width - 1)
			if mv_cost[cost_row + terrain[cell]] <= 0:
				continue
			if sh[2] != 0 or r.los(px, py, tgt[best], tgt[best + 1]):
				fx[urow] = px
				fy[urow] = py
				return HAS
	# No candidate: the anchor has to close.
	return LACKS


## True if every living target unit is inside the unit's minimum range (plus
## its squad's stand-off) from its slot: advancing can't help, so it has no
## achievable position and doesn't hold the anchor.
static func _min_blocked(tgt: PackedInt64Array, sh: PackedInt64Array, slot: PackedInt64Array) -> bool:
	var mn2 := sh[1]
	if mn2 <= 0:
		return false
	var near := 1 << 62
	for i in range(0, tgt.size(), 2):
		var ddx := tgt[i] - slot[0]
		var ddy := tgt[i + 1] - slot[1]
		near = mini(near, ddx * ddx + ddy * ddy)
	return near < mn2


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
## `living` is living_of(state, trow) when the caller has it already (the fire
## pass reads it once per squad; positions and HP do not change during it).
static func point_shot(state: BattleState, urow: int, trow: int, px: int, py: int, living: PackedInt64Array = PackedInt64Array()) -> bool:
	var r := state.rules
	var w := state.units.weapon[urow]
	if w < 0:
		return false
	var m := r.pick_mode(w, false)
	if m < 0:
		return false
	var mn := _min_range(state, urow)
	var rng := r.wp_range[w]
	var sh := PackedInt64Array([rng * rng, mn * mn, r.md_indirect[m], rng])
	if living.is_empty():
		living = living_of(state, trow)
	return _shot(r, living, sh, px, py)


## Standing fire mode per weapon (BattleRules.pick_mode(w, false)), -1 none.
static func _standing_modes(r: BattleRules) -> PackedInt64Array:
	var out := PackedInt64Array()
	out.resize(r.wp_range.size())
	for w in out.size():
		out[w] = r.pick_mode(w, false)
	return out


## What a standing shot by weapon `w` (standing mode `m`) of a squad with
## `stand_off` needs: [range squared, minimum range (stand-off included)
## squared, 1 if the mode is indirect, range].
static func _shooter(r: BattleRules, w: int, m: int, stand_off: int) -> PackedInt64Array:
	var rng := r.wp_range[w]
	var mn := r.wp_min_range[w]
	if mn > 0:
		mn += stand_off
	else:
		mn = 0
	return PackedInt64Array([rng * rng, mn * mn, 1 if r.md_indirect[m] != 0 else 0, rng])


## Positions of squad `trow`'s living units, x and y interleaved, in unit
## order: read once per tick per target squad.
static func living_of(state: BattleState, trow: int) -> PackedInt64Array:
	var u := state.units
	var hp := u.hp
	var ux := u.x
	var uy := u.y
	var out := PackedInt64Array()
	for t in Centroids.units_of(state, trow):
		if hp[t] > 0:
			out.append(ux[t])
			out.append(uy[t])
	return out


## point_shot against the living target positions `tgt` (see living_of) for a
## shooter `sh` (see _shooter): by squared distance, the first nearest unit
## within range and outside minimum range; any one for an indirect mode, else
## one line of fire trace to it.
static func _shot(r: BattleRules, tgt: PackedInt64Array, sh: PackedInt64Array, px: int, py: int) -> bool:
	var rng2 := sh[0]
	var mn2 := sh[1]
	var best := -1
	var best_d := 1 << 62
	var flat := r.elev.is_empty()
	for i in range(0, tgt.size(), 2):
		var dx := tgt[i] - px
		var dy := tgt[i + 1] - py
		var d := dx * dx + dy * dy
		if not flat:
			# Reach from this spot at this target's height (05 R7.2).
			var hr := sh[3] + Elevation.reach_bonus(r, px, py, tgt[i], tgt[i + 1])
			rng2 = hr * hr
		if d > rng2 or d < mn2:
			continue
		if sh[2] != 0:
			return true
		if d < best_d:
			best_d = d
			best = i
	return best >= 0 and r.los(px, py, tgt[best], tgt[best + 1])
