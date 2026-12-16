extends GutTest
## The pool registry (sw-l1su.3; arena 02 §2.10, §3.2, gaps G-4 and G-5):
## the five SIMPL pools first, then "pool" templates; handler-scoped pools
## shared by a player's squads with turn-start regeneration; ability costs in
## any registry pool; the whole-plan overspend check; a configurable readying
## pool; storage, hash and save only when a ruleset keeps a registry pool.
## Covers 02 §7 W-E1, W-E2, W-M2 and W-M3 (W-M1's hit gain and idle loss
## wait for the strike op).

const ONE := Fixed.ONE
const FIX := "res://tests/fixtures/rules"

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray([FIX]))
	return _loader


## The fixture defs plus two registry pools, three abilities that use them
## and a squad that knows them. `keep`: list the pools in the scenario's
## ruleset (otherwise they are registered but not kept).
func _defs(keep: bool = true) -> Array:
	var defs := _l().defs.duplicate()
	defs.append({"id": "t_energy", "kind": "pool", "values": {
		"scope": "handler", "capacity": 10, "start": 6, "regen_per_turn": 3, "from_turn": 2}})
	defs.append({"id": "t_momentum", "kind": "pool", "values": {"scope": "squad", "capacity": 100}})
	defs.append({"id": "jab", "kind": "ability", "values": {"name": "Jab", "bundle": "dug_in",
		"activation": {"costs": {"t_energy": 2}}}})
	defs.append({"id": "lance", "kind": "ability", "values": {"name": "Lance", "bundle": "dug_in",
		"activation": {"costs": {"t_energy": 2, "t_momentum": 60}}}})
	defs.append({"id": "focus", "kind": "ability", "values": {"name": "Focus", "bundle": "dug_in",
		"activation": {"ready_s": 3, "readying_prowess_per_s": 10, "readying_pool": "t_momentum"}}})
	defs.append({"id": "pool_squad", "parent": "rifle_squad", "values": {
		"abilities": ["jab", "lance", "focus"]}})
	var rs: Dictionary = _l().templates.values_of("standard").duplicate(true)
	if keep:
		rs["pools"] = ["t_energy", "t_momentum"]
	defs.append({"id": "t_rules", "kind": "ruleset", "values": rs})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["ruleset"] = "t_rules"
	sc["zones"] = []
	for side: Dictionary in sc["sides"]:
		side["squads"] = ["pool_squad", "pool_squad", "pool_squad", "pool_squad"]
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	return defs


func _rules(keep: bool = true) -> BattleRules:
	var t := TemplateTable.build(_defs(keep))
	assert_eq(DataSchema.validate(t), PackedStringArray())
	var r := BattleRules.compile(t, "t", _l().data_hash)
	assert_eq(r.errors, PackedStringArray())
	return r


## A battle with `per_side` pool squads a side.
func _battle(r: BattleRules, per_side: int = 4) -> BattleState:
	var s := BattleState.new(1, r, 1)
	for i in per_side:
		BattleSetup.spawn_squad(s, 1, r.squad_index("pool_squad"), (20 + i * 10) * ONE, 50 * ONE, 0)
		BattleSetup.spawn_squad(s, 2, r.squad_index("pool_squad"), (160 - i * 10) * ONE, 50 * ONE, 0)
	Centroids.update(s)
	return s


func _sid(s: BattleState, player: int, k: int) -> int:
	var n := 0
	for row in s.squads.count():
		if s.squads.player[row] == player:
			if n == k:
				return s.squads.id_at(row)
			n += 1
	return -1


func _use(s: BattleState, sid: int, ability: String) -> Dictionary:
	return {"squad": sid, "type": "hold", "abilities": [{"id": ability}]}


func _ledger_sum(entries: Array) -> int:
	var total := 0
	for e: Dictionary in entries:
		total += int(e["amount"])
	return total


# --- registry --------------------------------------------------------------

func test_simpl_pools_come_first_then_pool_templates_by_id() -> void:
	var r := _rules()
	assert_eq(r.pool_ids.slice(0, 5), DataSchema.SIMPL)
	assert_eq(r.pool_ids.slice(5), ["t_energy", "t_momentum"] as Array[String])
	assert_eq(r.pool_scope[r.pool_index("t_energy")], BattleRules.SCOPE_HANDLER)
	assert_eq(r.pool_scope[r.pool_index("t_momentum")], BattleRules.SCOPE_SQUAD)
	assert_eq(Array(r.pools_handler), [5])
	assert_eq(Array(r.pools_squad), [6])
	for ab in r.ab_ids.size():
		assert_eq(r.ab_costs[ab].size(), r.pool_ids.size(), "one cost per registry pool")


func test_fixture_rules_have_only_simpl() -> void:
	var r := BattleRules.compile(_l().templates, "duel_crossroads", _l().data_hash)
	assert_eq(r.pool_ids, DataSchema.SIMPL)
	assert_true(r.pools_handler.is_empty() and r.pools_squad.is_empty())


func test_unkept_pools_have_no_storage_and_leave_the_hash_alone() -> void:
	var kept_not := _rules(false)
	assert_true(kept_not.pools_handler.is_empty() and kept_not.pools_squad.is_empty())
	# Same battle compiled with no pool templates at all: the same hash.
	var defs := _defs(false).filter(func(d: Dictionary) -> bool: return d.get("kind") != "pool" and not d["id"] in ["jab", "lance", "focus"])
	for d: Dictionary in defs:
		if d["id"] == "pool_squad":
			d["values"] = {"abilities": []}
	var plain := BattleRules.compile(TemplateTable.build(defs), "t", _l().data_hash)
	assert_eq(plain.errors, PackedStringArray())
	var with_pools := _defs(false)
	for d: Dictionary in with_pools:
		if d["id"] == "pool_squad":
			d["values"] = {"abilities": []}
	var unkept := BattleRules.compile(TemplateTable.build(with_pools), "t", _l().data_hash)
	var a := _battle(plain)
	var b := _battle(unkept)
	assert_true(b.pool_store.is_empty(), "no store without kept pools")
	var row := b.squads.row_of(_sid(b, 1, 0))
	assert_eq(Pools.value(b, row, unkept.pool_index("t_momentum")), 0)
	assert_eq(Pools.flow(b, row, unkept.pool_index("t_momentum"), 5 * ONE, &"test"), 0, "an unkept pool takes no flow")
	for s: BattleState in [a, b]:
		for i in 3:
			TurnResolution.resolve(s)
	assert_eq(a.state_hash_hex(), b.state_hash_hex())
	assert_false(b.snapshot()["battle"].has("pool_store"))


# --- handler energy (W-E1, W-E2) -------------------------------------------

func test_energy_cycle_w_e1() -> void:
	var r := _rules()
	var s := _battle(r)
	var e := r.pool_index("t_energy")
	assert_eq(Pools.handler_value(s, 1, e), 6 * ONE, "starts at 6")
	assert_eq(Pools.handler_capacity(s, 1, e), 10 * ONE)
	var orders := []
	for k in 3:
		orders.append(_use(s, _sid(s, 1, k), "jab"))
	for o: Dictionary in orders:
		assert_eq(BattleOrders.validate(s, 1, o), "")
	assert_eq(BattleOrders.validate_plan(s, 1, orders), "")
	BattleOrders.apply(s, 1, orders)
	assert_eq(Pools.handler_value(s, 1, e), 0, "three standard moves leave 0")
	var seen := []
	for turn in 4:
		TurnResolution.resolve(s)
		seen.append(Pools.handler_value(s, 1, e) / ONE)
	assert_eq(seen, [3, 6, 9, 10], "turns 2-5 start at 3, 6, 9, 10 (cap)")
	assert_eq(Pools.handler_value(s, 2, e), 10 * ONE, "the other handler has its own pool")


func test_overspent_plan_is_refused_whole_w_e2() -> void:
	var r := _rules()
	var s := _battle(r)
	var orders := []
	for k in 4:
		orders.append(_use(s, _sid(s, 1, k), "jab"))
	for o: Dictionary in orders:
		assert_eq(BattleOrders.validate(s, 1, o), "", "each order alone fits")
	assert_eq(BattleOrders.validate_plan(s, 1, orders), "not enough t_energy: 6 left, the plan needs 8")


func test_session_refuses_the_whole_overspent_plan() -> void:
	var session := BattleSession.create(TemplateTable.build(_defs()), _l().data_hash, "t", 1)
	var s := session.state
	var orders := []
	for k in 4:
		orders.append(_use(s, _sid(s, 1, k), "jab"))
	var errs := session.submit_orders(1, orders)
	assert_eq(errs.size(), 1)
	assert_string_contains(errs[0], "plan: not enough t_energy")
	assert_eq(session.submit_orders(1, orders.slice(0, 3)), PackedStringArray(), "three fit")


func test_handler_pool_is_shared_and_ledgered_per_player() -> void:
	var r := _rules()
	var s := _battle(r)
	var e := r.pool_index("t_energy")
	var a := s.squads.row_of(_sid(s, 1, 0))
	var b := s.squads.row_of(_sid(s, 1, 1))
	assert_eq(Pools.flow(s, a, e, -4 * ONE, &"spend"), -4 * ONE)
	assert_eq(Pools.value(s, b, e), 2 * ONE, "a squad's spend is its handler's")
	assert_eq(Pools.flow(s, b, e, -5 * ONE, &"spend"), -2 * ONE, "clamped at 0")
	assert_eq(s.ledger_of(_sid(s, 1, 0), e), [], "never in a squad's ledger")
	assert_eq(s.ledger_of_player(1, e), [{"source": "spend", "amount": -6 * ONE}])


# --- momentum (W-M2, W-M3) -------------------------------------------------

func test_momentum_gate_w_m2() -> void:
	var r := _rules()
	var s := _battle(r)
	var m := r.pool_index("t_momentum")
	var e := r.pool_index("t_energy")
	var sid := _sid(s, 1, 0)
	var row := s.squads.row_of(sid)
	assert_eq(Pools.value(s, row, m), 0, "starts at 0")
	Pools.flow(s, row, m, 59 * ONE, &"hit")
	assert_eq(BattleOrders.validate(s, 1, _use(s, sid, "lance")), "not enough t_momentum for 'lance'")
	Pools.flow(s, row, m, ONE, &"hit")
	assert_eq(BattleOrders.validate(s, 1, _use(s, sid, "lance")), "")
	BattleOrders.apply(s, 1, [_use(s, sid, "lance")])
	assert_eq(Pools.value(s, row, m), 0, "60 spent")
	assert_eq(Pools.handler_value(s, 1, e), 4 * ONE, "and 2 energy")
	var other := s.squads.row_of(_sid(s, 1, 1))
	assert_eq(Pools.capacity(s, other, m), 100 * ONE, "each squad has its own momentum")


func test_momentum_ledger_sums_to_the_meter_w_m3() -> void:
	var r := _rules()
	var s := _battle(r)
	var m := r.pool_index("t_momentum")
	var sid := _sid(s, 1, 0)
	var row := s.squads.row_of(sid)
	for amount in [10, 10, 10, -5, 50, -60]:
		Pools.flow(s, row, m, amount * ONE, &"hit" if amount > 0 else &"spend")
	Pools.flow(s, row, m, 999 * ONE, &"cap")
	assert_eq(_ledger_sum(s.ledger_of(sid, m)), Pools.value(s, row, m))
	assert_eq(Pools.value(s, row, m), 100 * ONE)


func test_pool_flow_effects_resolve_registry_pools() -> void:
	var defs := _defs()
	defs.append({"id": "surge_fx", "kind": "bundle", "values": {"name": "Surge",
		"effects": [{"op": "pool_flow", "when": "apply", "pool": "t_momentum", "amount": 10}]}})
	var r := BattleRules.compile(TemplateTable.build(defs), "t", _l().data_hash)
	assert_eq(r.errors, PackedStringArray())
	var b := r.fx.index_of("surge_fx")
	assert_eq(int((r.fx.bundles[b]["effects"] as Array)[0]["pool"]), r.pool_index("t_momentum"))


# --- readying pool ---------------------------------------------------------

func test_readying_sinks_the_configured_pool() -> void:
	var r := _rules()
	var s := _battle(r)
	var m := r.pool_index("t_momentum")
	var sid := _sid(s, 1, 0)
	var row := s.squads.row_of(sid)
	Pools.flow(s, row, m, 50 * ONE, &"test")
	assert_eq(r.ab_ready_pool[Abilities.index_of(s, "focus")], m)
	assert_eq(r.ab_ready_pool[Abilities.index_of(s, "jab")], BattleSquads.PROWESS, "default Prowess")
	BattleOrders.apply(s, 1, [_use(s, sid, "focus")])
	for i in 5:
		AbilitySystem.new().run(s)
		s.end_tick()
	assert_lt(Pools.value(s, row, m), 50 * ONE, "readying drew momentum")
	var prowess_readying := 0
	for entry: Dictionary in s.ledger_of(sid, BattleSquads.PROWESS):
		if entry["source"] == "readying":
			prowess_readying += int(entry["amount"])
	assert_eq(prowess_readying, 0, "and no Prowess")


# --- hash and save ---------------------------------------------------------

func test_store_is_hashed_saved_and_old_saves_restore_empty() -> void:
	var r := _rules()
	var s := _battle(r)
	var row := s.squads.row_of(_sid(s, 1, 0))
	var h0 := s.state_hash_hex()
	Pools.flow(s, row, r.pool_index("t_momentum"), 7 * ONE, &"test")
	assert_ne(s.state_hash_hex(), h0, "registry pools are in the hash")
	var snap := s.snapshot()
	var c := BattleState.new(1, r, 1)
	c.restore(snap)
	assert_eq(c.state_hash_hex(), s.state_hash_hex())
	assert_eq(Pools.value(c, row, r.pool_index("t_momentum")), 7 * ONE)
	var old := snap.duplicate(true)
	(old["battle"] as Dictionary).erase("pool_store")
	var d := BattleState.new(1, r, 1)
	d.restore(old)
	assert_true(d.pool_store.is_empty(), "a save from before the registry restores no store")


# --- schema ----------------------------------------------------------------

func _errors_with(extra: Array) -> String:
	var defs := _defs()
	defs.append_array(extra)
	return "\n".join(DataSchema.validate(TemplateTable.build(defs)))


func test_schema_refuses_a_simpl_name_and_a_start_above_capacity() -> void:
	assert_string_contains(_errors_with([{"id": "morale", "kind": "pool", "values": {"scope": "squad", "capacity": 5}}]),
		"may not reuse a SIMPL pool's name")
	assert_string_contains(_errors_with([{"id": "t_big", "kind": "pool", "values": {"scope": "squad", "capacity": 5, "start": 6}}]),
		"'start' (6) is above 'capacity' (5)")
	assert_string_contains(_errors_with([{"id": "t_odd", "kind": "pool", "values": {"scope": "team", "capacity": 5}}]),
		"t_odd")


func test_schema_refuses_a_cost_in_an_unknown_pool() -> void:
	assert_string_contains(_errors_with([{"id": "bad_ab", "kind": "ability", "values": {"bundle": "dug_in",
		"activation": {"costs": {"mana": 1}}}}]), "unknown key 'mana'")
