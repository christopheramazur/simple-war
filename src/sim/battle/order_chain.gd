class_name OrderChain
extends SimSystem
## Chained orders, Idle and Stop (GDD 02 §2.16 Idle, Hold and Stop; sw-ln92.3).
## Momentum model only.
##
## An order may carry "then": the orders to carry out after it, in turn. They
## wait in BattleState.order_queue and stay there across the end of a turn, so
## a chain is given once; any new order drops what is left of it. An order
## with "queue": true joins the end of the chain instead of replacing it.
##
## When a squad finishes an order it starts the next, or is idle: Order.HOLD
## with `held` 0. "hold" sets `held` 1 and lasts until another order comes, as
## a withdrawal does, so nothing may follow either. "stop" makes a squad idle
## where it is; in a chain it is done once the units stand in their places,
## so it closes the squad up before what follows.
##
## A blocked squad has not finished its move: its chain waits. An order that
## can no longer be given when its turn comes (its target is gone) is skipped.

## What an order in a chain may carry.
const KEYS: Array[String] = ["type", "x", "y", "target", "run", "facing", "keep"]
const LASTING: Array[String] = ["hold", "withdraw"]
const MOST: int = 16


func system_name() -> StringName:
	return &"order_chain"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if state.rules.motion == null:
		return
	var sq := state.squads
	for row in sq.count():
		if sq.is_active(row) and sq.alive[row] > 0 and not BattleSwitch.landing(state, row):
			if finished(state, row):
				_next(state, row)


## What is wrong with the chain parts of order `o`, or "".
static func validate(state: BattleState, player: int, o: Dictionary) -> String:
	var chained := o.has("then") or o.has("queue")
	if not chained and str(o.get("type", "hold")) != "stop":
		return ""
	if state.rules.motion == null:
		return "stop and chained orders need the momentum movement model"
	if o.has("queue") and typeof(o["queue"]) != TYPE_BOOL:
		return "queue must be true or false"
	if typeof(o.get("then", [])) != TYPE_ARRAY:
		return "then must be a list of orders"
	var links: Array = o.get("then", [])
	var last := str(o.get("type", "hold"))
	var waiting := 0
	if o.get("queue", false):
		for k: String in ["abilities", "when", "cluster", "dodge"]:
			if o.has(k):
				return "a queued order takes no %s" % k
		var before := _last_given(state, state.squads.row_of(o["squad"]))
		if before in LASTING:
			return "nothing can follow %s" % before
		waiting = (state.order_queue.get(o["squad"], []) as Array).size() + 1
	if waiting + links.size() > MOST:
		return "a chain holds at most %d orders" % MOST
	for i in links.size():
		if last in LASTING:
			return "nothing can follow %s" % last
		if typeof(links[i]) != TYPE_DICTIONARY:
			return "then %d: not an object" % i
		var link: Dictionary = links[i]
		for k: Variant in link:
			if not k in KEYS:
				return "then %d: a chained order takes no %s" % [i, k]
		if not BattleOrders.TYPES.has(link.get("type", "hold")):
			return "then %d: unknown order type" % i
		var full := link.duplicate()
		full["squad"] = o["squad"]
		var err := BattleOrders.validate(state, player, full)
		if not err.is_empty():
			return "then %d: %s" % [i, err]
		last = str(link.get("type", "hold"))
	return ""


## The type of the last order squad `row` has been given: its chain's last,
## else the one it carries out.
static func _last_given(state: BattleState, row: int) -> String:
	var queue: Array = state.order_queue.get(state.squads.id_at(row), [])
	if not queue.is_empty():
		return str(queue[-1]["type"])
	return BattleOrders.order_name(state, row)


## Puts `links` at the end of squad `sid`'s chain, each with only what a
## chained order carries.
static func add(state: BattleState, sid: int, links: Array) -> void:
	if links.is_empty():
		return
	var queue: Array = state.order_queue.get(sid, [])
	for o: Dictionary in links:
		var link := {"type": str(o.get("type", "hold"))}
		for k in KEYS:
			if k != "type" and o.has(k):
				link[k] = (o[k] as Array).duplicate() if typeof(o[k]) == TYPE_ARRAY else o[k]
		queue.append(link)
	state.order_queue[sid] = queue


## True if squad `row` has done what it was ordered to do.
static func finished(state: BattleState, row: int) -> bool:
	var sq := state.squads
	match sq.order[row]:
		BattleSquads.Order.HOLD:
			return sq.held[row] == 0 and state.order_queue.has(sq.id_at(row)) and _stands(state, row)
		BattleSquads.Order.MOVE:
			# What follows starts when the front is there: the rest catch up on
			# the way, as they do round any corner.
			return arrived(state, row) and (state.order_queue.has(sq.id_at(row)) or _stands(state, row))
		BattleSquads.Order.FALL_BACK:
			return arrived(state, row)
		BattleSquads.Order.ATTACK_MOVE:
			return MovementSystem.engaged_row(state, row) < 0 and arrived(state, row)
		BattleSquads.Order.ATTACK:
			var trow := sq.row_of(sq.target[row])
			if trow >= 0 and sq.is_active(trow) and sq.alive[trow] > 0:
				return false
			# A format with `retask` turns it on the nearest foe (ArenaRetask).
			return not state.rules.switch_retask or state.order_queue.has(sq.id_at(row))
	return false


## True if the front of squad `row` is where its order sends it, or as near as
## there is room to stand (SquadMarch).
static func arrived(state: BattleState, row: int) -> bool:
	var sq := state.squads
	return sq.route[row] == 2 and sq.blocked[row] == 0 and sq.moving[row] == 0 \
			and sq.rx[row] == sq.tx[row] and sq.ry[row] == sq.ty[row] \
			and Fixed.distance(sq.ax[row], sq.ay[row], sq.wx[row], sq.wy[row]) <= MovementSystem.ARRIVE


## True if nobody in squad `row` is on the way to a place any more.
static func _stands(state: BattleState, row: int) -> bool:
	var u := state.units
	var all := SquadLayout.of(state, row)
	var rows: PackedInt64Array = all[SquadLayout.ROWS]
	var pts: PackedInt64Array = all[SquadLayout.POINTS]
	for i in rows.size():
		var urow := rows[i]
		if (u.vx[urow] != 0 or u.vy[urow] != 0) and u.fpos[urow] != FiringPositions.HAS \
				and Fixed.distance(u.x[urow], u.y[urow], pts[2 * i], pts[2 * i + 1]) > state.rules.motion.lag_slack:
			return false
	return true


## Starts the next order of squad `row`'s chain that can still be given, or
## leaves it idle.
static func _next(state: BattleState, row: int) -> void:
	var sq := state.squads
	var sid := sq.id_at(row)
	var queue: Array = state.order_queue.get(sid, [])
	while not queue.is_empty():
		var o: Dictionary = (queue.pop_front() as Dictionary).duplicate()
		o["squad"] = sid
		if BattleOrders.validate(state, sq.player[row], o).is_empty():
			BattleOrders.start(state, o)
			if not queue.is_empty():
				state.order_queue[sid] = queue
			return
	BattleOrders.start(state, {"squad": sid, "type": "stop"})
