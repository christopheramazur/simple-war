extends GutTest
## Melee space (sw-l1su.20; arena 05 §2.8): contact, the lock, the push,
## steady holders, contact strikes and has_tag hooks. Systems are stepped
## alone on an arena format battle (core + arena; ruleset arena_rules).

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## Creature A (player 1) at (20, 40) and creature B (player 2) `gap` m east.
func _battle(gap: float) -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var t := st.rules.squad_index("tidewisp")
	var a := BattleSetup.spawn_squad(st, 1, t, 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, t, 20 * ONE + int(gap * ONE), 40 * ONE, Fixed.ANGLE_HALF)
	for sid in [a, b]:
		st.squads.set_value(sid, &"slot", 3)
	Centroids.update(st)
	return [st, a, b]


func _of(events: Array, type: StringName) -> Array:
	var out := []
	for e in events:
		if e.type == type:
			out.append(e.data)
	return out


func test_the_arena_ruleset_has_melee_and_contact_locks() -> void:
	var b3 := _battle(4.0)
	var st: BattleState = b3[0]
	assert_gt(st.rules.melee_reach, 0, "arena_rules has a melee block")
	var ra := st.squads.row_of(b3[1])
	assert_eq(MeleeContact.contact_of(st, ra), st.squads.row_of(b3[2]), "4 m apart: in contact")
	MeleeContact.new().run(st)
	var ev := st.events.drain()
	assert_eq(_of(ev, &"melee_contact").size(), 2, "both sides log the contact")
	assert_true(MeleeContact.locked(st, ra))
	assert_true(MeleeContact.slowed(st, ra, -ONE, 0), "stepping away is slowed")
	assert_false(MeleeContact.slowed(st, ra, ONE, 0), "stepping in is not")
	st.tick += st.rules.lock_release_ticks + 1
	assert_false(MeleeContact.locked(st, ra), "the lock lapses without contact")


func test_no_contact_out_of_reach_or_without_a_melee_block() -> void:
	var b3 := _battle(12.0)
	var st: BattleState = b3[0]
	assert_eq(MeleeContact.contact_of(st, st.squads.row_of(b3[1])), -1, "12 m: no contact")
	var c3 := _battle(4.0)
	var st2: BattleState = c3[0]
	st2.rules.melee_reach = -1
	MeleeContact.new().run(st2)
	assert_eq(st2.squads.lock_tick[st2.squads.row_of(c3[1])], -1, "no melee block: nothing locks")
	assert_false(MeleeContact.slowed(st2, st2.squads.row_of(c3[1]), -ONE, 0))


func test_a_push_moves_the_foe_away_cut_by_its_size() -> void:
	var b3 := _battle(4.0)
	var st: BattleState = b3[0]
	var rb := st.squads.row_of(b3[2])
	var u := ProjectileSystem.lead_unit(st, rb)
	var x0 := st.units.x[u]
	MeleeContact.push(st, b3[1], b3[2], 4 * ONE)
	var resist: int = st.rules.bodies.push_resist[st.rules.ut_band[st.units.tmpl[u]]]
	assert_eq(st.units.x[u] - x0, 4 * ONE * (100 - resist) / 100, "pushed straight away, less its size resist")
	assert_eq(_of(st.events.drain(), &"pushed").size(), 1)


func test_a_steady_holder_is_not_pushed_and_allies_never_push() -> void:
	var b3 := _battle(4.0)
	var st: BattleState = b3[0]
	var brace := st.rules.fx.index_of("brace_fx")
	assert_true(st.rules.fx.bundles[brace]["steady"], "Brace is steady")
	Effects.apply(st, brace, b3[2])
	var u := ProjectileSystem.lead_unit(st, st.squads.row_of(b3[2]))
	var x0 := st.units.x[u]
	st.events.drain()
	MeleeContact.push(st, b3[1], b3[2], 4 * ONE)
	assert_eq(st.units.x[u], x0, "braced: it stands")
	assert_eq(_of(st.events.drain(), &"push_held").size(), 1)
	MeleeContact.push(st, b3[2], b3[2], 4 * ONE)
	assert_eq(st.units.x[u], x0, "never pushes itself or an ally")


func test_crusher_pushes_and_contact_moves_strike_as_contact() -> void:
	var b3 := _battle(4.0)
	var st: BattleState = b3[0]
	var fx := st.rules.fx
	var crusher: Dictionary = fx.bundles[fx.index_of("mv_volt_crusher_fx")]
	var ops := []
	for e: Dictionary in crusher["effects"]:
		ops.append(e["op"])
		if e["op"] == "strike":
			assert_true(e["contact"], "a crusher is a contact blow")
	assert_true(ops.has("push"), "and it knocks back")
	for e: Dictionary in fx.bundles[fx.index_of("mv_volt_bolt_fx")]["effects"]:
		if e["op"] == "strike":
			assert_false(e["contact"], "a bolt is not")


## A hook with has_tag "contact" answers contact hits only.
func test_has_tag_hooks_fire_for_their_kind_of_hit() -> void:
	var b3 := _battle(4.0)
	var st: BattleState = b3[0]
	var fx := st.rules.fx
	var counter: Dictionary = fx.bundles[fx.index_of("mv_volt_counter_fx")]
	var hook: Dictionary = {}
	for e: Dictionary in counter["effects"]:
		if e["when"] == "damaged":
			hook = e
	assert_false(hook.is_empty(), "Flash Counter has a damaged hook")
	var was: Dictionary = hook["cond"]
	hook["cond"] = {"has_tag": "contact"}
	var eid := Effects.apply(st, fx.index_of("mv_volt_counter_fx"), b3[2])
	st.damage_queue = PackedInt64Array()
	Effects.on_event(st, "damaged", b3[2], -1, b3[1], -1, ONE, 0, -1, 0)
	var ranged := st.damage_queue.size()
	st.effects.set_value(eid, &"hook_ready", 0)
	Effects.on_event(st, "damaged", b3[2], -1, b3[1], -1, ONE, 0, -1, Health.F_CONTACT)
	var contact := st.damage_queue.size() - ranged
	hook["cond"] = was
	assert_eq(ranged, 0, "a ranged hit does not set it off")
	assert_gt(contact, 0, "a contact hit does")


## Through the whole tick: a locked creature walking away covers less ground
## than the same walk out of contact.
func test_a_locked_creature_walks_away_slower() -> void:
	var gone := []
	for gap in [4.0, 30.0]:
		var b3 := _battle(gap)
		var st: BattleState = b3[0]
		var ra := st.squads.row_of(b3[1])
		var x0 := st.squads.cx[ra]
		BattleOrders.set_order(st, ra, BattleSquads.Order.MOVE, 2 * ONE, 40 * ONE, -1, 0)
		var sim := BattleSim.new()
		for _i in 20:
			sim.runner.step(st)
		gone.append(x0 - st.squads.cx[ra])
	assert_gt(gone[1], 0, "it walks")
	assert_lt(gone[0], gone[1], "locked: slower away from the foe")
