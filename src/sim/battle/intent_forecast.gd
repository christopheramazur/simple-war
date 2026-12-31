class_name IntentForecast
extends RefCounted
## The planning forecast behind intent ghosts (GDD 02 §2.2, R4Q3, R6Q2):
## the coming turn run on a scratch copy with one player's drafted orders,
## as that player knows the battle. Enemy squads the player can't see now
## are taken out of the copy, and the ground is the player's own picture of
## it (KnownGround.rules), so the forecast never reveals either; other
## players' drafts are secret, so their squads keep their current orders.
## Read-only: the real state is never touched.
##
## Deployment (sw-bafi.17): while the battle deploys, the player's own draft
## of placements (`deploys`: BattleDeploy's kept list) is applied to the copy
## before the turn runs, so the ghosts start where the player placed the
## squads. Only the player's placements are used; the copy stays deploying,
## so orders are checked as they were at submit time.

## Ghost positions per squad over the turn (the last one is its end).
const SAMPLES: int = 5

## Shown wherever a contact forecast is, not only in a tooltip (sw-abk). The
## Game API's contact fact carries it too (RelationFacts, sw-bafi.4).
const CAVEAT := "Forecast assumes the enemy keeps its current orders."


## {"ghosts": own squad ID -> PackedInt64Array [x0, y0, x1, y1, ...] (fixed,
## SAMPLES points), "contacts": [{"squad" (own), "target", "tick",
## "reactions" (names the own squad could react with), "dealt" / "taken"
## (fixed damage the own squad deals to / takes from that target over the
## turn), "kills_dealt" / "kills_taken"}] in canonical order (tick, squad,
## target), "blocked": own squad IDs that end the turn unable to get where they
## are sent, "queues": own squad ID -> the orders of its chain still waiting then
## (OrderChain), "errors": the drafted orders' errors}. The damage numbers are the
## `squad_damaged` totals the real HealthSystem emits on the scratch run, so
## they equal what the turn executes when orders and enemy orders hold
## (sw-abk, R1Q3). They assume the enemy keeps its current orders.
static func run(state: BattleState, sim: BattleSim, player: int, orders: Array, deploys: Array = []) -> Dictionary:
	Stats.warm(state.rules)
	Fixed.warm()
	state.rules.routes.warm(state.rules)
	return _forecast(_prepared(state, player, deploys), sim, player, orders)


## The same forecast as a job for a worker thread (sw-j4u): the copy is
## taken now, on the caller's thread, and shared caches are filled; the
## returned Callable runs the turn on the copy with its own BattleSim and
## only reads what is shared (the compiled rules data), so it may run while
## the caller carries on. The caller must not run the real battle until it
## is done.
static func job(state: BattleState, player: int, orders: Array, deploys: Array = []) -> Callable:
	Stats.warm(state.rules)
	Fixed.warm()
	state.rules.routes.warm(state.rules)
	var scratch := _prepared(state, player, deploys)
	var o := orders.duplicate(true)
	return func() -> Dictionary: return _forecast(scratch, BattleSim.new(), player, o)


## A scratch copy with the player's deployment draft applied (sw-bafi.17).
static func _prepared(state: BattleState, player: int, deploys: Array) -> BattleState:
	var made := scratch(state, player)
	if not deploys.is_empty():
		BattleDeploy.apply(made, player, deploys)
	return made


## A copy of the battle on the ground as `player` knows it.
static func scratch(state: BattleState, player: int) -> BattleState:
	# Private route cache: the real battle's rules (and any other forecast
	# running at once) must never see this run's cache writes (sw-ll4.26.2).
	# In the fog the copy holds the ground as the player knows it, not the
	# true ground, so nothing the turn does there can give that away.
	var made := BattleState.new(state.id, KnownGround.rules(state, player).forecast_copy())
	var snap := state.snapshot()
	if state.fog != null:
		snap["battle"].erase("fog")
		var terrain: Dictionary = snap["battle"].get("terrain", {})
		if not terrain.is_empty():
			terrain["overlay"] = state.fog.in_sight(state, player, terrain["overlay"])
	made.restore(snap)
	if state.fog != null:
		made.fog = state.fog.as_known_to(state.rules, player)
	return made


static func _forecast(scratch: BattleState, sim: BattleSim, player: int, orders: Array) -> Dictionary:
	var sq := scratch.squads
	var me := BattleSquads.bit(player)
	var withdrawn: PackedByteArray = sq.take_column(&"withdrawn")
	for row in sq.count():
		if sq.player[row] != player and (sq.seen_by[row] & me == 0 or BattleDeploy.hides(scratch, player, row)):
			withdrawn[row] = 1
	sq.put_column(&"withdrawn", withdrawn)
	Centroids.update(scratch)
	var errors := BattleOrders.apply(scratch, player, orders)
	var ghosts := {}
	var contacts := []
	var seen := {}
	# "own,target" -> [dealt, taken, kills_dealt, kills_taken]
	var dmg := {}
	var n: int = scratch.rules.ticks_per_turn
	var every := maxi(n / SAMPLES, 1)
	scratch.begin_turn()
	for t in n:
		sim.runner.step(scratch)
		for e in scratch.turn_log:
			if e.type == &"squad_damaged":
				_tally(dmg, sq, player, e)
				continue
			if e.type != &"engagement":
				continue
			for pair in [[e.data["squad"], e.data["target"]], [e.data["target"], e.data["squad"]]]:
				var row := sq.row_of(pair[0])
				var key := "%d,%d" % pair
				if row < 0 or sq.player[row] != player or seen.has(key):
					continue
				seen[key] = true
				contacts.append({"squad": pair[0], "target": pair[1], "tick": e.tick,
					"reactions": Reactions.available(scratch, row)})
		scratch.turn_log = []
		if (t + 1) % every == 0 or t == n - 1:
			for row in sq.count():
				if sq.player[row] != player or not sq.is_active(row):
					continue
				var id := sq.id_at(row)
				var pts: PackedInt64Array = ghosts.get(id, PackedInt64Array())
				if pts.size() < SAMPLES * 2:
					pts.append_array([sq.cx[row], sq.cy[row]])
				else:
					pts[pts.size() - 2] = sq.cx[row]
					pts[pts.size() - 1] = sq.cy[row]
				ghosts[id] = pts
	for ct in contacts:
		var d: Array = dmg.get("%d,%d" % [ct["squad"], ct["target"]], [0, 0, 0, 0])
		ct["dealt"] = d[0]
		ct["taken"] = d[1]
		ct["kills_dealt"] = d[2]
		ct["kills_taken"] = d[3]
	contacts.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x["tick"] != y["tick"]:
			return x["tick"] < y["tick"]
		if x["squad"] != y["squad"]:
			return x["squad"] < y["squad"]
		return x["target"] < y["target"])
	var blocked := PackedInt64Array()
	var queues := {}
	for row in sq.count():
		if sq.player[row] == player and sq.is_active(row) and sq.alive[row] > 0:
			var id := sq.id_at(row)
			if sq.blocked[row] == 1:
				blocked.append(id)
			if scratch.order_queue.has(id):
				queues[id] = scratch.order_queue[id]
	return {"ghosts": ghosts, "contacts": contacts, "blocked": blocked, "queues": queues, "errors": errors}


## Adds one squad_damaged event to the per-contact totals, from the view of
## the player's own squad (either side of the exchange).
static func _tally(dmg: Dictionary, sq: BattleSquads, player: int, e: SimEvent) -> void:
	var a: int = e.data["squad"]
	var b: int = e.data["target"]
	var arow := sq.row_of(a)
	var brow := sq.row_of(b)
	if arow < 0 or brow < 0:
		return
	var key := ""
	var i := 0
	if sq.player[arow] == player and sq.player[brow] != player:
		key = "%d,%d" % [a, b]
	elif sq.player[brow] == player and sq.player[arow] != player:
		key = "%d,%d" % [b, a]
		i = 1
	else:
		return
	var d: Array = dmg.get(key, [0, 0, 0, 0])
	d[i] += int(e.data["damage"])
	d[2 + i] += int(e.data["kills"])
	dmg[key] = d
