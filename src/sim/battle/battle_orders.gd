class_name BattleOrders
extends RefCounted
## Validates and applies one player's orders at the start of Execute.
## The Game API is the only caller; nothing here trusts the client (R3Q11).
##
## Order dict (all positions are raw fixed ints):
##   {"squad": id, "type": "hold"|"stop"|"move"|"attack_move"|"attack"|"fall_back"|"withdraw",
##    "x": fx, "y": fy, "target": squad_id, "run": bool, "cluster": int,
##    "keep": [min, max] (fixed m; attack and attack-move: the squad's judged
##    engagement band for this order, overriding its behaviour's keep_distance;
##    it stands anywhere inside it, sw-l1su.59),
##    "facing": binary angle,
##    "abilities": [{"id": ability, "on": bool} | {"id": ability, "target": squad_id}]}
## "then" (a list of orders to carry out after this one) and "queue" (true: add
## it to what the squad is doing): see OrderChain, momentum model only, as is
## "stop" (be idle here).
## An ability use may carry "approach": true: out of range now, it waits as
## the squad's pending cast and goes off the first tick it is in range
## (BattleState.pending_casts, sw-l1su.100).
## "when" (optional; sw-l1su.83): conditional triggers checked every tick,
## [{"if": trigger, "then": action, "n": int, "ability": use}], at most the
## squad's slots; see ArenaTriggers. A new order replaces the last one's.
## "type" may also be an intent kind (BattleIntents: "engage", "advance", "use",
## "high_ground", "guard"), resolved into one of the kinds above against the
## state when it is validated and applied (sw-l1su.95.1).
## "facing" (optional; hold, move and attack-move): the way the squad faces
## once it stands. A hold with a facing turns the squad where it stands. An
## order without one clears the last.
## Abilities are planning orders validated against their activation
## (E3Q7); toggles such as Detection and Concealment switch at execute
## start (R8Q2). See Abilities.validate_use.
## "cluster" (optional, move and attack-move only) marks one shared order:
## the move and attack-move orders in one list with the same cluster key form
## an order cluster (GDD 02 §2.14 Clusters, sw-txnj.14). The key means
## nothing beyond the list.

const TYPES: Dictionary = {
	"hold": BattleSquads.Order.HOLD,
	"move": BattleSquads.Order.MOVE,
	"attack_move": BattleSquads.Order.ATTACK_MOVE,
	"attack": BattleSquads.Order.ATTACK,
	"fall_back": BattleSquads.Order.FALL_BACK,
	"withdraw": BattleSquads.Order.WITHDRAW,
	"stop": BattleSquads.Order.HOLD,
}
## "pace" (optional, MF1R21): squads ordered together ("cluster") walk at the
## pace of the slowest ("same", the default) or each at its own ("own"). At
## their own pace nothing holds them together, so they form no cluster.
const PACES: Array[String] = ["same", "own"]
## Fall back retreats this far from the nearest visible enemy.
const FALL_BACK_DISTANCE: int = 20 * Fixed.ONE


## Returns the errors; valid orders in the list are still applied.
## Squads ordered to one point are then spread over its rings (see
## _spread_points), so the points stored in the orders are the ones the
## squads walk to and the forecast ghosts show.
static func apply(state: BattleState, player: int, orders: Array) -> PackedStringArray:
	return KnownGround.as_seen(state, Perspective.of(player), _apply.bind(state, player, orders))


static func _apply(state: BattleState, player: int, orders: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	var moved := PackedInt64Array()
	var clusters := {}
	for i in orders.size():
		# An intent order (BattleIntents) becomes its basic order here.
		var o: Variant = BattleIntents.resolve(state, player, orders[i])
		var err := _validate(state, player, o)
		if not err.is_empty():
			errors.append("order %d: %s" % [i, err])
			continue
		if o.get("queue", false):
			OrderChain.add(state, o["squad"], [o] + (o.get("then", []) as Array))
			continue
		_apply_one(state, o)
		OrderChain.add(state, o["squad"], o.get("then", []))
		if o.get("type", "hold") in ["move", "attack_move"]:
			var row := state.squads.row_of(o["squad"])
			moved.append(row)
			if o.has("cluster") and o.get("pace", "same") == "same":
				if not clusters.has(o["cluster"]):
					clusters[o["cluster"]] = PackedInt64Array()
				clusters[o["cluster"]].append(row)
	for rows: PackedInt64Array in clusters.values():
		_form_cluster(state, rows)
	_spread_points(state, moved)
	return errors


## Order clusters (sw-txnj.14): the rows given one shared order share one
## cluster value, the squad ID of the lowest row. Squads still holding that
## value from an earlier order leave it. A cluster of one is no cluster.
static func _form_cluster(state: BattleState, rows: PackedInt64Array) -> void:
	if rows.size() < 2:
		return
	var sq := state.squads
	rows.sort()
	var id := sq.id_at(rows[0])
	var col: PackedInt64Array = sq.take_column(&"cluster")
	for r in col.size():
		if col[r] == id:
			col[r] = -1
	for r in rows:
		col[r] = id
	sq.put_column(&"cluster", col)


## AI controllers (sw-txnj.19): every group of two or more move or attack-move
## orders in one list that send their squads to the same point with the same
## type and run flag gets one shared "cluster" key (1, 2, ... in order of first
## appearance), so the group walks as an order cluster (sw-txnj.14) instead of
## racing. Orders are changed in place; singletons get no key. Returns `orders`.
static func share_clusters(orders: Array) -> Array:
	var groups := {}
	for o: Dictionary in orders:
		if o.get("type", "") in ["move", "attack_move"]:
			var k := "%s|%s|%s|%s" % [o["type"], o["x"], o["y"], bool(o.get("run", false))]
			groups[k] = groups.get(k, []) + [o]
	var key := 0
	for k: String in groups:
		var members: Array = groups[k]
		if members.size() < 2:
			continue
		key += 1
		for o: Dictionary in members:
			o["cluster"] = key
	return orders


## Squad footprints (GDD 02 §2.14, sw-txnj.13). The squads in `moved` have
## just been given their points. A point that another friendly squad is
## already walking to (within half a footprint) moves to the nearest free
## ring position one footprint away, then the lowest cell index in that
## ring. Squads earlier in `moved` keep their points; a later one takes a
## free ring around them. Squads whose points are unchanged keep them. No
## free position in reach: the squad keeps its point.
static func _spread_points(state: BattleState, moved: PackedInt64Array) -> void:
	var sq := state.squads
	# Rows still to be resolved in this batch: they don't yet hold their
	# final points, so they don't block anyone.
	var pending := {}
	for row in moved:
		pending[row] = true
	for row in moved:
		if not pending.has(row):
			continue
		pending.erase(row)
		var fp: int = state.rules.sq_footprint[sq.tmpl[row]]
		var x := sq.tx[row]
		var y := sq.ty[row]
		if fp <= 0 or not _point_taken(state, row, x, y, fp, pending):
			continue
		var q := _free_ring_point(state, row, x, y, fp, pending)
		if not q.is_empty():
			_write_order(state, row, sq.order[row], q[0], q[1], sq.target[row], sq.run[row])


## True if another friendly squad that is walking to a point (move or
## attack-move) has its point within half a footprint of (x, y).
static func _point_taken(state: BattleState, row: int, x: int, y: int, fp: int, pending: Dictionary) -> bool:
	var sq := state.squads
	var me := sq.player[row]
	for r in sq.count():
		if r == row or sq.player[r] != me or not sq.is_active(r) or pending.has(r):
			continue
		if not (sq.order[r] in [BattleSquads.Order.MOVE, BattleSquads.Order.ATTACK_MOVE]):
			continue
		if Fixed.distance(x, y, sq.tx[r], sq.ty[r]) < fp / 2:
			return true
	return false


## The free point nearest to (x, y) on the rings one footprint apart around
## it: ring k holds the points k footprints away on the square grid, the
## lowest ring with a free, enterable point wins. Within a ring the point
## nearest to (x, y) wins, then the one nearest the squad's anchor (its
## approach side, so a follower doesn't walk round the point), then the
## lowest cell index in the side's own frame (counted from the other corner
## for a side facing 180°, so mirror seats spread mirrored ways). Empty if
## none lies on the battlefield.
static func _free_ring_point(state: BattleState, row: int, x: int, y: int, fp: int, pending: Dictionary) -> PackedInt64Array:
	var r := state.rules
	var sq := state.squads
	var cls: int = r.sq_route_class[sq.tmpl[row]]
	var w := Fixed.from_int(r.width)
	var h := Fixed.from_int(r.height)
	var reach := maxi(r.width, r.height) * Fixed.ONE / fp + 1
	var flip := r.turned(sq.player[row])
	for k in range(1, reach + 1):
		var best := PackedInt64Array()
		var best_key := PackedInt64Array()
		for dy in range(-k, k + 1):
			for dx in range(-k, k + 1):
				if maxi(absi(dx), absi(dy)) != k:
					continue
				var qx := x + dx * fp
				var qy := y + dy * fp
				if qx < 0 or qy < 0 or qx >= w or qy >= h:
					continue
				var cell := Fixed.to_int_floor(qy) * r.width + Fixed.to_int_floor(qx)
				var key := PackedInt64Array([dx * dx + dy * dy, Fixed.distance(qx, qy, sq.ax[row], sq.ay[row]), -cell if flip else cell])
				if not best_key.is_empty() and not _key_less(key, best_key):
					continue
				if not KnownGround.passable(state, sq.player[row], cls, qx, qy, flip):
					continue
				if _point_taken(state, row, qx, qy, fp, pending):
					continue
				best_key = key
				best = PackedInt64Array([qx, qy])
		if not best.is_empty():
			return best
	return PackedInt64Array()


static func _key_less(a: PackedInt64Array, b: PackedInt64Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return a[i] < b[i]
	return false


static func validate(state: BattleState, player: int, o: Variant) -> String:
	return KnownGround.as_seen(state, Perspective.of(player), _validate.bind(state, player, o))


static func _validate(state: BattleState, player: int, o: Variant) -> String:
	if typeof(o) != TYPE_DICTIONARY:
		return "not an object"
	var sid: Variant = o.get("squad")
	if typeof(sid) != TYPE_INT or not state.squads.is_alive(sid):
		return "unknown squad"
	var row := state.squads.row_of(sid)
	if state.squads.player[row] != player:
		return "not your squad"
	if not state.squads.is_active(row):
		return "squad is out of action"
	# An intent order is checked as the basic order it resolves to now.
	o = BattleIntents.resolve(state, player, o)
	var t: Variant = o.get("type", "hold")
	if typeof(t) != TYPE_STRING or not TYPES.has(t):
		return "unknown order type"
	if t in ["move", "attack_move"]:
		for k in ["x", "y"]:
			if typeof(o.get(k)) != TYPE_INT:
				return "missing %s" % k
		var w := Fixed.from_int(state.rules.width)
		var h := Fixed.from_int(state.rules.height)
		if o["x"] < 0 or o["x"] > w or o["y"] < 0 or o["y"] > h:
			return "target point off the battlefield"
	if t == "attack":
		var tid: Variant = o.get("target")
		if typeof(tid) != TYPE_INT or not state.squads.is_alive(tid):
			return "unknown target"
		var trow := state.squads.row_of(tid)
		if state.squads.player[trow] == player or not state.squads.is_active(trow):
			return "invalid target"
		if state.squads.seen_by[trow] & BattleSquads.bit(player) == 0 or BattleDeploy.hides(state, player, trow):
			return "target not visible"
	if o.has("cluster") and typeof(o["cluster"]) != TYPE_INT:
		return "cluster must be an integer"
	if o.has("pace") and not o["pace"] in PACES:
		return "pace must be one of %s" % ", ".join(PACES)
	if o.has("keep"):
		var k: Variant = o["keep"]
		if typeof(k) != TYPE_ARRAY or (k as Array).size() != 2 or typeof(k[0]) != TYPE_INT or typeof(k[1]) != TYPE_INT:
			return "keep is [min, max] (fixed metres)"
		if not t in ["attack", "attack_move"]:
			return "keep is for attack and attack-move orders"
		if k[1] < 0 or k[0] > k[1]:
			return "keep needs a max and min <= max"
	if o.has("run") and typeof(o["run"]) != TYPE_BOOL:
		return "run must be true or false"
	if o.has("dodge") and typeof(o["dodge"]) != TYPE_BOOL:
		return "dodge must be true or false"
	if o.has("when"):
		var werr := ArenaTriggers.validate(state, row, o["when"])
		if not werr.is_empty():
			return werr
	if o.has("facing"):
		if typeof(o["facing"]) != TYPE_INT or o["facing"] < 0 or o["facing"] >= Fixed.ANGLE_FULL:
			return "facing must be an angle (0 to %d)" % (Fixed.ANGLE_FULL - 1)
		if not t in ["hold", "move", "attack_move"]:
			return "only hold, move and attack-move take a facing"
	var chain := OrderChain.validate(state, player, o)
	if not chain.is_empty():
		return chain
	var abl: Variant = o.get("abilities", [])
	if typeof(abl) != TYPE_ARRAY:
		return "abilities must be a list"
	for a: Variant in abl:
		var err := Abilities.validate_use(state, row, a)
		if not err.is_empty():
			return err
	return ""


## Order `o` as the battle would take it now, for any planning UI or
## controller that turns a player's wish into an order (sw-4upn.3):
## {"order": the basic order it stands for now ({} when refused), "why": the
## refusal ("" when taken)}. An intent is resolved first (BattleIntents); one
## that cannot resolve holds. A refused fall-back holds instead (nothing to
## fall back from); the hold's refusal is the one reported.
static func checked(state: BattleState, player: int, o: Variant) -> Dictionary:
	return KnownGround.as_seen(state, Perspective.of(player), _checked.bind(state, player, o))


static func _checked(state: BattleState, player: int, o: Variant) -> Dictionary:
	var basic: Variant = BattleIntents.resolve(state, player, o)
	if BattleIntents.is_intent(basic):
		basic = {"squad": (o as Dictionary).get("squad"), "type": "hold"}
	var why := _validate(state, player, basic)
	if not why.is_empty() and typeof(basic) == TYPE_DICTIONARY and (basic as Dictionary).get("type") == "fall_back":
		basic = {"squad": (basic as Dictionary).get("squad"), "type": "hold"}
		why = _validate(state, player, basic)
	return {"order": basic if why.is_empty() else {}, "why": why}


## Whole-plan check of a player's handler pools (arena 02 R-EN2, sw-l1su.3):
## the costs every ability use in `orders` would pay from a pool shared by the
## player's squads, summed; a plan that would overspend one is refused as a
## whole. "" when it fits (and always when the battle keeps no handler pool).
## Orders are assumed valid one by one (validate).
static func validate_plan(state: BattleState, player: int, orders: Array) -> String:
	var r := state.rules
	if r.pools_handler.is_empty():
		return ""
	var need := {}
	for o: Variant in orders:
		if typeof(o) != TYPE_DICTIONARY or typeof((o as Dictionary).get("squad")) != TYPE_INT:
			continue
		var row := state.squads.row_of(o["squad"])
		if row < 0:
			continue
		for a: Variant in o.get("abilities", []):
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var ab := Abilities.index_of(state, str((a as Dictionary).get("id", "")))
			if ab < 0 or (r.ab_toggle[ab] == 1 and not a.get("on", false)):
				continue
			for pool in r.pools_handler:
				need[pool] = int(need.get(pool, 0)) + Abilities.cost(state, row, ab, pool)
	for pool in r.pools_handler:
		var have := Pools.handler_value(state, player, pool)
		if int(need.get(pool, 0)) > have:
			return "not enough %s: %s left, the plan needs %s" % [r.pool_ids[pool], Fixed.to_display(have), Fixed.to_display(int(need[pool]))]
	return ""


static func _apply_one(state: BattleState, o: Dictionary) -> void:
	var sq := state.squads
	var row := sq.row_of(o["squad"])
	var t: int = TYPES[o.get("type", "hold")]
	var tx := sq.cx[row]
	var ty := sq.cy[row]
	var target := -1
	var run := 1 if o.get("run", false) else 0
	match t:
		BattleSquads.Order.MOVE, BattleSquads.Order.ATTACK_MOVE:
			tx = o["x"]
			ty = o["y"]
		BattleSquads.Order.ATTACK:
			target = o["target"]
		BattleSquads.Order.FALL_BACK:
			var away := fall_back_point(state, row)
			tx = away[0]
			ty = away[1]
			run = 1
		BattleSquads.Order.WITHDRAW:
			tx = 0 if _own_edge_is_west(state, sq.player[row]) else Fixed.from_int(state.rules.width)
			ty = sq.cy[row]
	set_order(state, row, t, tx, ty, target, run)
	if state.rules.motion != null and o.get("type", "hold") == "hold":
		sq.set_value(o["squad"], &"held", 1)
	# A judged band rides on this order only (sw-l1su.59).
	var sid: int = o["squad"]
	# So does leave to sidestep shots (sw-l1su.81).
	if o.get("dodge", false) or sq.dodge[row] != 0:
		sq.set_value(sid, &"dodge", 1 if o.get("dodge", false) else 0)
	# So do its conditional triggers (sw-l1su.83).
	if o.has("when") and not (o["when"] as Array).is_empty():
		state.order_when[sid] = ArenaTriggers.pack(state, o["when"])
	elif state.order_when.has(sid):
		state.order_when.erase(sid)
	if o.has("keep"):
		state.order_keep[sid] = PackedInt64Array([int(o["keep"][0]), int(o["keep"][1])])
	elif state.order_keep.has(sid):
		state.order_keep.erase(sid)
	var ef: PackedInt64Array = sq.take_column(&"end_facing")
	ef[row] = int(o.get("facing", -1))
	sq.put_column(&"end_facing", ef)
	# A new order leaves any cluster; apply forms this order's clusters.
	var cl: PackedInt64Array = sq.take_column(&"cluster")
	cl[row] = -1
	sq.put_column(&"cluster", cl)
	# A new order replaces any cast still waiting to come in range.
	state.pending_casts.erase(sid)
	for a: Dictionary in o.get("abilities", []):
		# Re-checked: an earlier entry may have spent the cost or charge.
		if Abilities.validate_use(state, row, a).is_empty():
			if BattleSwitch.landing(state, row) or (a.get("approach", false) and Abilities.out_of_range(state, row, a)):
				# Approach-then-cast (sw-l1su.100): it goes off once in range.
				# A landing creature cannot act (sw-l1su.46): its use waits too.
				Abilities.set_pending(state, row, a)
			else:
				Abilities.apply_use(state, row, a)


## Gives a squad the next order of its chain (OrderChain), already validated.
static func start(state: BattleState, o: Dictionary) -> void:
	_apply_one(state, o)
	if o["type"] in ["move", "attack_move"]:
		_spread_points(state, PackedInt64Array([state.squads.row_of(o["squad"])]))


## The type of the order squad `row` carries out; "idle" for none (momentum
## model; in the anchor model a squad without orders holds).
static func order_name(state: BattleState, row: int) -> String:
	var sq := state.squads
	if state.rules.motion != null and sq.order[row] == BattleSquads.Order.HOLD and sq.held[row] == 0:
		return "idle"
	return TYPES.find_key(sq.order[row])


## A new order: what was left of the old one goes with it.
static func set_order(state: BattleState, row: int, t: int, tx: int, ty: int, target: int, run: int) -> void:
	var sq := state.squads
	var sid := sq.id_at(row)
	state.order_queue.erase(sid)
	if sq.held[row] != 0:
		sq.set_value(sid, &"held", 0)
	if sq.blocked[row] != 0:
		sq.set_value(sid, &"blocked", 0)
		sq.set_value(sid, &"need", 0)  # so SquadMarch checks the way again
	_write_order(state, row, t, tx, ty, target, run)


static func _write_order(state: BattleState, row: int, t: int, tx: int, ty: int, target: int, run: int) -> void:
	var sq := state.squads
	for pair: Array in [[&"order", t], [&"tx", tx], [&"ty", ty], [&"target", target]]:
		var col: PackedInt64Array = sq.take_column(pair[0])
		col[row] = pair[1]
		sq.put_column(pair[0], col)
	_set_byte(sq, &"run", row, run)


## A point FALL_BACK_DISTANCE directly away from the nearest enemy the
## squad's player can see (or straight back toward its own edge if none).
static func fall_back_point(state: BattleState, row: int) -> PackedInt64Array:
	var sq := state.squads
	var me := sq.player[row]
	var best := nearest_visible_enemy(state, row)
	var best_d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[best], sq.cy[best]) if best >= 0 else 0
	var dir_x := -Fixed.ONE if _own_edge_is_west(state, me) else Fixed.ONE
	var dir_y := 0
	if best >= 0 and best_d > 0:
		dir_x = Fixed.div(sq.cx[row] - sq.cx[best], best_d)
		dir_y = Fixed.div(sq.cy[row] - sq.cy[best], best_d)
	var w := Fixed.from_int(state.rules.width)
	var h := Fixed.from_int(state.rules.height)
	return PackedInt64Array([
		Fixed.clamp_fixed(sq.cx[row] + Fixed.mul(dir_x, FALL_BACK_DISTANCE), 0, w),
		Fixed.clamp_fixed(sq.cy[row] + Fixed.mul(dir_y, FALL_BACK_DISTANCE), 0, h),
	])


## The row of the nearest active enemy squad the squad's player sees (centre
## to centre), or -1: the threat a fall back runs from. Pure; the relation
## read model (SquadRelation) asks the same question.
static func nearest_visible_enemy(state: BattleState, row: int) -> int:
	var sq := state.squads
	var me := sq.player[row]
	var best := -1
	var best_d := 1 << 62
	for r in sq.count():
		if sq.player[r] == me or not sq.is_active(r) or sq.seen_by[r] & BattleSquads.bit(me) == 0:
			continue
		var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[r], sq.cy[r])
		if d < best_d:
			best_d = d
			best = r
	return best


static func _own_edge_is_west(state: BattleState, player: int) -> bool:
	for side in state.rules.sides:
		if side["player"] == player:
			var d: PackedInt64Array = side["deploy"]
			return d[0] + d[2] / 2 < Fixed.from_int(state.rules.width) / 2
	return true


static func _set_byte(t: BattleSquads, column: StringName, row: int, v: int) -> void:
	var col: PackedByteArray = t.take_column(column)
	col[row] = v
	t.put_column(column, col)
