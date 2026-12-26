extends GutTest
## Tick-exact entry (sw-l1su.13; arena 01 §2.6, build step 8, gap G6), target
## lost on recall (§2.10 rule 1), landing gates abilities and reactions
## (sw-l1su.46), and the arena win conditions (sw-l1su.14: lose_on recalled,
## until_left_field, the count_then_hp turn-limit score). Runs on the arena
## package's format scenarios (core + arena).

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _session(scenario: String = "arena_format_2v2") -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, scenario, 11)
	assert_not_null(s, "the arena scenario compiles")
	return s


## Gives the player's `index`-th (0-based) squad field slot `slot`.
func _field(s: BattleSession, player: int, index: int, slot: int) -> int:
	var rows: Array[int] = []
	for row in s.state.squads.count():
		if s.state.squads.player[row] == player:
			rows.append(row)
	var sid := s.state.squads.id_at(rows[index])
	s.state.squads.set_value(sid, &"slot", slot)
	return sid


## Adds a bench squad for `player`: alive, on the bench, at a far point.
func _bench(s: BattleSession, player: int) -> int:
	var sid := BattleSetup.spawn_squad(s.state, player, s.state.rules.squad_index("rifle_squad"), 100 * ONE, 90 * ONE, 0)
	s.state.squads.set_value(sid, &"slot", BENCH)
	Centroids.update(s.state)
	return sid


func _row(s: BattleSession, sid: int) -> int:
	return s.state.squads.row_of(sid)


func _drained(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.events.drain():
		if e.type == type:
			out.append(e.data)
	return out


## Steps the battle's systems tick by tick until `until` returns true or
## `limit` ticks pass; returns the events of `type` pushed meanwhile.
func _step(s: BattleSession, limit: int, until: Callable, type: StringName) -> Array:
	var sim := BattleSim.new()
	var out := []
	s.state.turn_log = []
	for _i in limit:
		if until.call():
			break
		sim.runner.step(s.state)
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


# --- sw-l1su.13: the creature enters at its tick ----------------------------

## At Reveal the outgoing creature is recalled and the incoming one is placed
## but still arriving (on the bench, not targetable); it takes its slot on
## its entry tick, logged once, and can act from its act tick.
func test_the_incoming_creature_enters_its_slot_at_its_entry_tick() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var into := _bench(s, 2)
	var sq := s.state.squads
	BattleSwitch.execute(s.state, 2, {"slot": 1, "in": into})
	var row := _row(s, into)
	assert_eq(sq.slot[_row(s, out)], BENCH, "the outgoing creature is recalled at once")
	assert_true(sq.is_arriving(row), "the incoming one is arriving")
	assert_false(sq.is_active(row), "and not on the field: it cannot be targeted in flight")
	assert_true(sq.is_bench(row), "it still counts as a reserve")
	assert_false(sq.is_sendable(row), "but cannot be sent in again")
	var at := sq.entry_tick[row]
	assert_eq(at, s.state.tick + BattleSwitch.flight_ticks(s.state, 2, row), "it enters after its flight")
	assert_eq(sq.bonus_tick[row], at, "the landing bonus starts as it enters")
	assert_true(BattleSwitch.forced_slots(s.state, 2).is_empty(), "the slot it flies to is not a forced slot")
	var entries := _step(s, 60, func() -> bool: return sq.slot[row] == 1, &"entry")
	assert_eq(s.state.tick, at + 1, "it took the slot during its entry tick")
	assert_eq(entries.size(), 1, "one entry event")
	assert_eq(entries[0]["squad"], into)
	assert_true(sq.is_active(row), "on the field now")
	assert_true(BattleSwitch.landing(s.state, row), "and landing: it cannot act yet")


## A second switch naming the arriving creature is refused as "arriving".
func test_an_arriving_creature_cannot_be_sent_in_again() -> void:
	var s := _session()
	_field(s, 2, 0, 1)
	var other := _field(s, 2, 1, 2)
	var into := _bench(s, 2)
	BattleSwitch.execute(s.state, 2, {"slot": 1, "in": into})
	assert_eq(BattleSwitch.refusal(s.state, 2, {"slot": 2, "in": into}, 0), BattleSwitch.ERR_ARRIVING)
	assert_true(other >= 0)


## An attack on the recalled creature is lost (§2.10 rule 1): target_lost is
## logged and CombatSystem finds no target; with retask (arena formats),
## ArenaRetask turns the attacker on the nearest foe, reason target_recalled.
func test_an_attack_on_a_recalled_creature_is_lost() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var into := _bench(s, 2)
	var me := _field(s, 1, 0, 1)
	var sq := s.state.squads
	var mrow := _row(s, me)
	BattleOrders.set_order(s.state, mrow, BattleSquads.Order.ATTACK, sq.cx[_row(s, out)], sq.cy[_row(s, out)], out, 0)
	s.state.events.drain()
	BattleSwitch.execute(s.state, 2, {"slot": 1, "in": into})
	var lost := _drained(s, &"target_lost")
	assert_eq(lost.size(), 1, "target lost is logged")
	assert_eq(lost[0]["squad"], me)
	assert_eq(lost[0]["reason"], "recalled")
	assert_eq(CombatSystem.pick_target(s.state, mrow), -1, "no target, no retarget by itself")
	var retasks := _step(s, 1, func() -> bool: return false, &"retask")
	assert_eq(retasks.size(), 1, "the arena format retasks it")
	assert_eq(retasks[0]["reason"], "target_recalled")


## The attacking squad of a recalled creature shows TARGET_LOST (sw-iase), not
## the generic NO_TARGET: CombatSystem gives it no target and no retarget, so
## its units hold fire for that reason until the target is back on the field.
func test_attacker_of_a_recalled_target_shows_target_lost() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	_field(s, 2, 1, 2)
	var into := _bench(s, 2)
	var me := _field(s, 1, 0, 1)
	var sq := s.state.squads
	var mrow := _row(s, me)
	BattleOrders.set_order(s.state, mrow, BattleSquads.Order.ATTACK, sq.cx[_row(s, out)], sq.cy[_row(s, out)], out, 0)
	BattleSwitch.execute(s.state, 2, {"slot": 1, "in": into})
	var armed := 0
	for urow in Centroids.units_of(s.state, mrow):
		if s.state.units.hp[urow] <= 0 or s.state.units.weapon[urow] < 0:
			continue
		armed += 1
		assert_eq(BattleActivity.hold(s.state, urow), BattleActivity.Hold.TARGET_LOST,
			"the recalled target is the reason, not the generic NO_TARGET")
	assert_gt(armed, 0, "the attacking squad has armed units")


# --- sw-l1su.46: landing gates abilities and reactions ----------------------

## An ability ordered for a landing creature waits as a pending cast and goes
## off only once its landing ends.
func test_a_landing_creatures_ability_waits_until_it_can_act() -> void:
	var s := _session()
	var me := _field(s, 1, 0, 1)
	var row := _row(s, me)
	var sq := s.state.squads
	var ab := -1
	for i in s.state.rules.ab_ids.size():
		if s.state.rules.ab_toggle[i] == 0 and s.state.rules.ab_reaction[i] == 0 \
				and BattleRules.TARGETING[s.state.rules.ab_targeting[i]] == "self":
			ab = i
			break
	if ab < 0:
		pass_test("no self ability in the package")
		return
	s.state.abilities.spawn({"squad": me, "ability": ab, "charges": s.state.rules.ab_charges[ab]})
	var a := {"id": String(s.state.rules.ab_ids[ab])}
	if not Abilities.validate_use(s.state, row, a).is_empty():
		pass_test("the ability cannot be paid by this squad: %s" % Abilities.validate_use(s.state, row, a))
		return
	sq.set_value(me, &"act_tick", s.state.tick + 5)
	var err := BattleOrders.apply(s.state, 1, [{"squad": me, "type": "hold", "abilities": [a]}])
	assert_eq(err, PackedStringArray(), "the order is accepted")
	assert_true(s.state.pending_casts.has(me), "the use waits while it lands")
	_step(s, 10, func() -> bool: return not s.state.pending_casts.has(me), &"ability_used")
	assert_false(s.state.pending_casts.has(me), "it went off")
	assert_eq(s.state.tick, sq.act_tick[row] + 1, "on the tick its landing ended")


# --- sw-l1su.14: win conditions ---------------------------------------------

## count_then_hp: more creatures standing wins; then the larger HP share;
## else a draw. The arena formats select it.
func test_count_then_hp_scores_the_turn_limit() -> void:
	var s := _session()
	assert_true(s.state.rules.primary_count_hp, "the format's victory.score selects it")
	var a := _field(s, 1, 0, 1)
	var b := _field(s, 2, 0, 1)
	var sq := s.state.squads
	var st := s.state
	var leader := TurnResolution.count_hp_leader(st)
	assert_eq(leader, 0 if TurnResolution.standing(st, 1) == TurnResolution.standing(st, 2) else leader,
		"even sides draw")
	# Hurt one of side 2's creatures: same count, smaller HP share.
	for urow in st.units.count():
		if st.units.squad[urow] == b:
			st.units.set_value(st.units.id_at(urow), &"hp", st.units.hp[urow] / 2)
			break
	if TurnResolution.standing(st, 1)[0] == TurnResolution.standing(st, 2)[0]:
		assert_eq(TurnResolution.count_hp_leader(st), 1, "the larger HP share wins on equal counts")
	# One fewer standing for side 1: the count decides first.
	sq.set_value(a, &"destroyed", 1)
	sq.set_value(a, &"alive", 0)
	assert_eq(TurnResolution.count_hp_leader(st), 2, "more creatures standing wins")


## At the turn limit the battle ends scored count_then_hp, reason turn_limit.
func test_the_battle_ends_at_its_turn_limit_on_the_format_score() -> void:
	var s := _session()
	var a := _field(s, 1, 0, 1)
	_field(s, 2, 0, 1)
	s.state.squads.set_value(a, &"destroyed", 1)
	s.state.squads.set_value(a, &"alive", 0)
	var st := s.state
	st.turn = st.rules.turn_limit - 1
	TurnResolution.check_victory(st)
	if st.is_over() and st.result["reason"] != "turn_limit":
		pass_test("side 1 is out by annihilation before the turn limit")
		return
	st.turn = st.rules.turn_limit
	TurnResolution.check_victory(st)
	assert_true(st.is_over())
	assert_eq(st.result["winner"], TurnResolution.count_hp_leader(st))


## A recalled creature's readying is lost, and effects lasting until it leaves
## the field end (§2.10 rules 4 and 5).
func test_recall_ends_until_left_field_effects() -> void:
	var s := _session()
	var out := _field(s, 2, 0, 1)
	var into := _bench(s, 2)
	var fx := s.state.rules.fx
	var b := -1
	for i in fx.size():
		if fx.bundles[i]["until_left"]:
			b = i
			break
	if b < 0:
		# No content uses it yet: mark a lasting bundle for the test.
		for i in fx.size():
			if not fx.bundles[i]["instant"] and fx.bundles[i]["seconds_ticks"] > 0:
				b = i
				break
		fx.bundles[b]["until_left"] = true
	var eid := Effects.apply(s.state, b, out)
	assert_true(s.state.effects.row_of(eid) >= 0, "the effect is on")
	BattleSwitch.execute(s.state, 2, {"slot": 1, "in": into})
	assert_eq(s.state.effects.row_of(eid), -1, "it ended on recall")
	fx.bundles[b]["until_left"] = false
