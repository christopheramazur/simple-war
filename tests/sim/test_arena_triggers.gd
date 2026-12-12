extends GutTest
## Conditional orders (sw-l1su.83): an order's when triggers, slots from
## training, the noticing delay from Instinct, firing once, save and hash.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## Creature A (player 1) at (20, 40) and creature B (player 2) `gap` m east,
## seen by both sides.
func _battle(gap: int, tmpl: String = "tidewisp") -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var t := st.rules.squad_index(tmpl)
	var a := BattleSetup.spawn_squad(st, 1, t, 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, t, (20 + gap) * ONE, 40 * ONE, Fixed.ANGLE_HALF)
	for sid in [a, b]:
		st.squads.set_value(sid, &"slot", 3)
		st.squads.set_value(sid, &"seen_by", 6)
	Centroids.update(st)
	return [st, a, b]


func _of(events: Array, type: StringName) -> Array:
	var out := []
	for e in events:
		if e.type == type:
			out.append(e.data)
	return out


## A creature with at least one slot (training 2+): the roster's first.
func _slotted(st: BattleState, row: int) -> int:
	return ArenaTriggers.slots(st, row)


func test_slots_come_from_training_and_bad_triggers_are_refused() -> void:
	var b3 := _battle(30)
	var st: BattleState = b3[0]
	var row := st.squads.row_of(b3[1])
	var n := _slotted(st, row)
	assert_gt(st.rules.trigger_slots.size(), 0, "arena_rules has a triggers block")
	var one := {"if": "foe_in_reach", "then": "hold"}
	var too_many := []
	for _i in n + 1:
		too_many.append(one)
	assert_ne(BattleOrders.validate(st, 1, {"squad": b3[1], "type": "hold", "when": too_many}), "", "more than its slots")
	if n > 0:
		assert_eq(BattleOrders.validate(st, 1, {"squad": b3[1], "type": "hold", "when": [one]}), "", "within its slots")
	assert_ne(BattleOrders.validate(st, 1, {"squad": b3[1], "type": "hold", "when": [{"if": "moon_rises", "then": "hold"}]}), "")
	assert_ne(BattleOrders.validate(st, 1, {"squad": b3[1], "type": "hold", "when": [{"if": "foe_lands", "then": "ability", "ability": {"id": "no_such"}}]}), "")
	st.rules.trigger_slots = PackedInt64Array()
	assert_string_contains(BattleOrders.validate(st, 1, {"squad": b3[1], "type": "hold", "when": [one]}), "not in this battle")


## foe_in_reach then hold: it fires once the foe has been in reach for the
## noticing delay, and is spent.
func test_a_trigger_fires_after_the_noticing_delay_and_is_spent() -> void:
	var b3 := _battle(5)
	var st: BattleState = b3[0]
	var row := st.squads.row_of(b3[1])
	st.rules.trigger_slots = PackedInt64Array([1, 1, 1, 1, 1])
	st.squads.set_value(b3[1], &"reach", 10 * ONE)
	var o := {"squad": b3[1], "type": "hold", "when": [{"if": "foe_in_reach", "then": "hold"}]}
	assert_eq(BattleOrders.validate(st, 1, o), "")
	BattleOrders.apply(st, 1, [o])
	assert_true(st.order_when.has(b3[1]), "the trigger rides on the order")
	var delay := ArenaTriggers.delay_ticks(st, row)
	var sys := ArenaTriggers.new()
	var fired_at := -1
	for i in delay + 3:
		sys.run(st)
		if fired_at < 0 and not _of(st.events.drain(), &"trigger").is_empty():
			fired_at = i
		st.tick += 1
	assert_eq(fired_at, delay, "noticed after its delay")
	assert_eq(st.squads.order[row], BattleSquads.Order.HOLD, "then: hold")
	assert_false(st.order_when.has(b3[1]), "spent")


func test_retarget_attacks_the_foe_that_set_it_off_and_a_new_order_clears_it() -> void:
	var b3 := _battle(5)
	var st: BattleState = b3[0]
	var row := st.squads.row_of(b3[1])
	st.rules.trigger_slots = PackedInt64Array([1, 1, 1, 1, 1])
	st.rules.trigger_delay = PackedInt64Array([0, 0, 0, 0, 0])
	st.squads.set_value(b3[1], &"reach", 10 * ONE)
	BattleOrders.apply(st, 1, [{"squad": b3[1], "type": "hold", "when": [{"if": "foe_in_reach", "then": "retarget"}]}])
	ArenaTriggers.new().run(st)
	assert_eq(st.squads.order[row], BattleSquads.Order.ATTACK)
	assert_eq(st.squads.target[row], b3[2], "on the foe in reach")
	BattleOrders.apply(st, 1, [{"squad": b3[1], "type": "hold", "when": [{"if": "foe_lands", "then": "hold"}]}])
	BattleOrders.apply(st, 1, [{"squad": b3[1], "type": "hold"}])
	assert_false(st.order_when.has(b3[1]), "a new order without when clears the last")


func test_ally_below_pct_holds_only_for_a_hurt_ally() -> void:
	var b3 := _battle(30)
	var st: BattleState = b3[0]
	var t := st.rules.squad_index("tidewisp")
	var ally := BattleSetup.spawn_squad(st, 1, t, 20 * ONE, 50 * ONE, 0)
	st.squads.set_value(ally, &"slot", 2)
	Centroids.update(st)
	var row := st.squads.row_of(b3[1])
	var trig := ArenaTriggers.pack(st, [{"if": "ally_below_pct", "then": "hold", "n": 50}])
	assert_eq(ArenaTriggers.holds(st, row, trig), -1, "the ally is whole")
	var arow := st.squads.row_of(ally)
	st.squads.set_value(ally, &"hp_lost", st.squads.hp_max[arow] * 3 / 4)
	assert_eq(ArenaTriggers.holds(st, row, trig), ally, "under half: it holds")


func test_order_when_is_saved_and_hashed() -> void:
	var b3 := _battle(30)
	var st: BattleState = b3[0]
	var h0 := st.state_hash()
	st.order_when[b3[1]] = ArenaTriggers.pack(st, [{"if": "foe_lands", "then": "dodge"}])
	assert_ne(st.state_hash(), h0, "hashed")
	var copy := BattleState.new(1, st.rules, 3)
	copy.restore(st.snapshot())
	assert_eq(copy.state_hash(), st.state_hash(), "restores to the same hash")
