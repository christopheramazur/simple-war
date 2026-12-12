class_name Pools
extends RefCounted
## The one implementation shared by every pool (R4Q4, R5Q1). Every change
## goes through `flow`, which clamps, records the source-tagged ledger entry
## (R6Q3) and, for the SIMPL pools, emits Surge / Break events on band
## crossings (R6Q2).
##
## Pool indices are the battle's registry (BattleRules.pool_ids, sw-l1su.3):
## 0-4 the SIMPL pools, in BattleSquads columns; later ones registry pools in
## BattleState.pool_store. A handler-scoped pool is one per player: reading or
## flowing it through any of the player's squad rows reaches the player's
## pool. A registry pool the ruleset does not keep has no storage: it reads 0
## and takes no flow. Registry pools have no drift, neutral or band events.

const SURGING: int = 4
const BROKEN: int = 0
static var _NONE := PackedInt64Array()


static func value(state: BattleState, row: int, pool: int) -> int:
	if pool < BattleRules.SIMPL_POOLS:
		return state.squads.get(BattleSquads.POOLS[pool])[row]
	var a: PackedInt64Array = state.pool_store.get(owner_key(state, row, pool), _NONE)
	return a[pool] if a.size() > 0 else 0


static func capacity(state: BattleState, row: int, pool: int) -> int:
	if pool < BattleRules.SIMPL_POOLS:
		return state.squads.get(BattleSquads.CAPS[pool])[row]
	var a: PackedInt64Array = state.pool_store.get(owner_key(state, row, pool), _NONE)
	return a[a.size() / 2 + pool] if a.size() > 0 else 0


## The pool_store key that holds `pool` for the squad in `row`: its player's
## for a handler pool, its own otherwise.
static func owner_key(state: BattleState, row: int, pool: int) -> String:
	if state.rules.pool_scope[pool] == BattleRules.SCOPE_HANDLER:
		return "p%d" % state.squads.player[row]
	return "s%d" % state.squads.id_at(row)


## A handler pool's value for `player` (0 if the battle does not keep it).
static func handler_value(state: BattleState, player: int, pool: int) -> int:
	var a: PackedInt64Array = state.pool_store.get("p%d" % player, _NONE)
	return a[pool] if a.size() > 0 else 0


static func handler_capacity(state: BattleState, player: int, pool: int) -> int:
	var a: PackedInt64Array = state.pool_store.get("p%d" % player, _NONE)
	return a[a.size() / 2 + pool] if a.size() > 0 else 0


## Adds `amount` (fixed) to a player's handler pool. Returns what applied.
static func handler_flow(state: BattleState, player: int, pool: int, amount: int, source: StringName) -> int:
	var applied := _store_flow(state, "p%d" % player, pool, amount)
	state.record_player_flow(player, pool, source, applied)
	return applied


## Creates every player's handler pools at their start values (BattleState
## init). Nothing when the ruleset keeps none.
static func init_handlers(state: BattleState) -> void:
	var r := state.rules
	if r.pools_handler.is_empty():
		return
	for p in state.players:
		state.pool_store["p%d" % p] = _fresh(r, r.pools_handler)


## Creates a new squad's registry pools at their start values (BattleSetup).
static func init_squad(state: BattleState, squad_id: int) -> void:
	var r := state.rules
	if r.pools_squad.is_empty():
		return
	state.pool_store["s%d" % squad_id] = _fresh(r, r.pools_squad)


static func _fresh(r: BattleRules, kept: PackedInt64Array) -> PackedInt64Array:
	var n := r.pool_ids.size()
	var a := PackedInt64Array()
	a.resize(n * 2)
	for pool in kept:
		a[pool] = r.pool_start[pool]
		a[n + pool] = r.pool_cap[pool]
	return a


## Turn-start gain (02 R-EN1): after a turn resolves, every kept registry pool
## with regen_per_turn gains it if the turn now being planned is at least its
## from_turn. Players in id order, then squads in row order (active only).
static func turn_start(state: BattleState) -> void:
	var r := state.rules
	var planning := state.turn + 1
	# Momentum's idle loss (R-MO2): a squad that landed no hit in the turn just
	# ended (state.turn) loses it. Squads in row order, active only.
	for pool in r.pools_squad:
		if r.pool_idle_loss[pool] > 0:
			for row in state.squads.count():
				if state.squads.is_active(row) and state.squads.landed_turn[row] != state.turn:
					flow(state, row, pool, -r.pool_idle_loss[pool], &"idle")
	for pool in r.pools_handler:
		if r.pool_regen[pool] > 0 and planning >= r.pool_from_turn[pool]:
			for p in state.players:
				handler_flow(state, p, pool, r.pool_regen[pool], &"regen")
	for pool in r.pools_squad:
		if r.pool_regen[pool] > 0 and planning >= r.pool_from_turn[pool]:
			for row in state.squads.count():
				if state.squads.is_active(row):
					flow(state, row, pool, r.pool_regen[pool], &"regen")


## A squad landed a hit that dealt damage on an enemy (HealthSystem; R-MO1: an
## evaded, zero or immune hit deals none, so it gains nothing): every kept
## squad pool with gain_on.hit_landed gains it, and the squad's landed_turn
## records the turn being executed.
static func hit_landed(state: BattleState, row: int) -> void:
	var r := state.rules
	var any := false
	for pool in r.pools_squad:
		if r.pool_gain_hit[pool] > 0 or r.pool_idle_loss[pool] > 0:
			any = true
			if r.pool_gain_hit[pool] > 0:
				flow(state, row, pool, r.pool_gain_hit[pool], &"hit_landed")
	if any and state.squads.landed_turn[row] != state.turn + 1:
		var col: PackedInt64Array = state.squads.take_column(&"landed_turn")
		col[row] = state.turn + 1
		state.squads.put_column(&"landed_turn", col)


## Clamped add into a pool_store entry; returns what applied (0 if the owner
## has no entry or the pool is not kept, capacity 0).
static func _store_flow(state: BattleState, key: String, pool: int, amount: int) -> int:
	if amount == 0 or not state.pool_store.has(key):
		return 0
	var a: PackedInt64Array = state.pool_store[key]
	var before := a[pool]
	var after := Fixed.clamp_fixed(before + amount, 0, a[a.size() / 2 + pool])
	if after == before:
		return 0
	a[pool] = after
	state.pool_store[key] = a
	return after - before


## Neutral scales with the squad's current capacity.
static func neutral(state: BattleState, row: int, pool: int) -> int:
	if pool >= BattleRules.SIMPL_POOLS:
		return 0
	var i := state.squads.tmpl[row] * 5 + pool
	return _scaled(state, row, pool, state.rules.sq_pool_neutral[i], state.rules.sq_pool_cap[i])


## Drift per tick, scaled with the squad's current capacity.
static func drift(state: BattleState, row: int, pool: int) -> int:
	if pool >= BattleRules.SIMPL_POOLS:
		return 0
	var i := state.squads.tmpl[row] * 5 + pool
	return _scaled(state, row, pool, state.rules.sq_pool_drift[i], state.rules.sq_pool_cap[i])


static func _scaled(state: BattleState, row: int, pool: int, v: int, template_cap: int) -> int:
	return scaled(v, capacity(state, row, pool), template_cap)


## v scaled from the template capacity to cap (the value of _scaled, given cap).
static func scaled(v: int, cap: int, template_cap: int) -> int:
	if cap == template_cap or template_cap <= 0:
		return v
	return Fixed.mul_ratio(v, cap, template_cap)


## Sets a pool's capacity. The value keeps its ratio to capacity unless
## `restores` (E3Q2). The change is a flow (ledger source `source`), so bands
## and Surge/Break events stay correct.
static func set_capacity(state: BattleState, row: int, pool: int, new_cap: int, restores: bool, source: StringName) -> void:
	var old_cap := capacity(state, row, pool)
	if new_cap == old_cap:
		return
	var before := value(state, row, pool)
	var after := MaxChange.rescale(before, old_cap, new_cap, restores)
	if pool >= BattleRules.SIMPL_POOLS:
		var key := owner_key(state, row, pool)
		if not state.pool_store.has(key):
			return
		var a: PackedInt64Array = state.pool_store[key]
		a[a.size() / 2 + pool] = new_cap
		state.pool_store[key] = a
		flow(state, row, pool, after - before, source)
		return
	var cn := BattleSquads.CAPS[pool]
	var caps: PackedInt64Array = state.squads.take_column(cn)
	caps[row] = new_cap
	state.squads.put_column(cn, caps)
	# The clamp in flow uses the new capacity.
	flow(state, row, pool, after - before, source)


static func band(state: BattleState, row: int, pool: int) -> int:
	return state.rules.band_of(value(state, row, pool), capacity(state, row, pool))


## value / neutral, clamped to [lo, hi] (fixed). The "efficacy" a pool
## grants relative to Neutral, used where the Rules Spec names one (R4Q5, R4Q6).
static func efficacy(state: BattleState, row: int, pool: int, lo: int = 0, hi: int = Fixed.ONE) -> int:
	var n := neutral(state, row, pool)
	if n <= 0:
		return hi
	return Fixed.clamp_fixed(Fixed.div(value(state, row, pool), n), lo, hi)


## capacity / neutral (fixed): the highest efficacy a pool can reach, the
## `hi` of efficacies that rise above 1 (Prowess fire discipline, sw-pd2l.5).
static func headroom(state: BattleState, row: int, pool: int) -> int:
	var n := neutral(state, row, pool)
	return Fixed.ONE if n <= 0 else Fixed.div(capacity(state, row, pool), n)


## Adds `amount` (fixed, negative = sink) to a pool. Returns what applied.
## A pinned pool (BattleSquads.pinned) takes nothing.
static func flow(state: BattleState, row: int, pool: int, amount: int, source: StringName) -> int:
	if amount == 0 or state.squads.pinned[row] & (1 << pool) != 0:
		return 0
	if pool >= BattleRules.SIMPL_POOLS:
		if state.rules.pool_scope[pool] == BattleRules.SCOPE_HANDLER:
			return handler_flow(state, state.squads.player[row], pool, amount, source)
		var sid0 := state.squads.id_at(row)
		var got := _store_flow(state, "s%d" % sid0, pool, amount)
		state.record_flow(sid0, pool, source, got)
		return got
	var col_name := BattleSquads.POOLS[pool]
	var cap := capacity(state, row, pool)
	var col: PackedInt64Array = state.squads.take_column(col_name)
	var before := col[row]
	var after := Fixed.clamp_fixed(before + amount, 0, cap)
	col[row] = after
	state.squads.put_column(col_name, col)
	var applied := after - before
	if applied == 0:
		return 0
	var sid := state.squads.id_at(row)
	state.record_flow(sid, pool, source, applied)
	var b0 := state.rules.band_of(before, cap)
	var b1 := state.rules.band_of(after, cap)
	if b0 != b1:
		var pool_name: String = DataSchema.SIMPL[pool]
		if b1 == SURGING:
			state.events.push(&"pool_surge", {"squad": sid, "pool": pool_name}, state.tick)
		elif b1 == BROKEN:
			state.events.push(&"pool_break", {"squad": sid, "pool": pool_name}, state.tick)
		state.events.push(&"pool_band", {"squad": sid, "pool": pool_name, "from": b0, "to": b1}, state.tick)
	return applied
