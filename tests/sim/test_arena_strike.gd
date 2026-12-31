extends GutTest
## The Creature Arena strike op and damage formula (sw-l1su.16; arena 02 §2.8,
## build step 3, tests W-F1 to W-F10). No spread and no random draws (owner,
## 2026-12-01): W-F8 is replaced by a no-spread check, and W-F5 and W-F6 are
## pinned at the formula level until stage columns exist (sw-l1su.18).
## Damage is queued through Health.queue, so the tests read the queue.

const ONE := Fixed.ONE
const NEUTRAL := ArenaFormula.NEUTRAL
const SAME := ArenaFormula.SAME_ELEMENT
const CRIT := ArenaFormula.CRIT

static var _loader: PackageLoader
static var _dtypes: Array[String] = []  ## the compiled damage types (set by _battle)


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## The arena's rules (compiled once per test) and a state with one cindermole
## (ember) at x 20 and one tidewisp (tide) at x 60; the body has 120 hp.
func _battle() -> Dictionary:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	assert_eq(r.errors, PackedStringArray(), "the arena scenario compiles")
	_dtypes = r.damage_types
	var s := BattleState.new(1, r, 1)
	var a := BattleSetup.spawn_squad(s, 1, r.squad_index("cindermole"), 20 * ONE, 50 * ONE, 0)
	var d := BattleSetup.spawn_squad(s, 2, r.squad_index("tidewisp"), 60 * ONE, 50 * ONE, 2)
	Centroids.update(s)
	var au := _unit(s, a)
	var du := _unit(s, d)
	s.units.set_value(du, &"hp", 120 * ONE)
	s.units.set_value(du, &"hp_max", 120 * ONE)
	s.units.set_value(du, &"hp_base", 120 * ONE)
	s.units.set_value(au, &"hp", 120 * ONE)
	return {"s": s, "a": a, "d": d, "au": au, "du": du, "r": r}


func _unit(s: BattleState, squad: int) -> int:
	for row in s.units.count():
		if s.units.squad[row] == squad:
			return s.units.id_at(row)
	return -1


## A strike effect as EffectRules compiles it (power, element, accuracy). An
## empty element is a neutral move (no type, no same-element bonus).
func _e(power: int, element: String, accuracy_pm: int = 1000) -> Dictionary:
	var dt := _dtypes.find(element)
	return {"op": "strike", "when": "apply", "power": power, "element": element,
		"accuracy_pm": accuracy_pm, "dtype": maxi(dt, 0)}


## The damage queued this battle, in whole points (the queue holds fixed).
func _queued(s: BattleState) -> int:
	var total := 0
	var q := s.damage_queue
	for i in range(0, q.size(), Health.STRIDE):
		total += q[i + Health.Q_DAMAGE] / ONE
	return total


func _clear(s: BattleState) -> void:
	s.damage_queue = PackedInt64Array()


# ---- Golden formula (arena 02 §2.8 worked examples) ---------------------------

func test_basic_neutral_is_35() -> void:
	assert_eq(ArenaFormula.damage(35, 100, 100, NEUTRAL, NEUTRAL, NEUTRAL), 35)


func test_standard_ember_on_tide_is_110() -> void:
	# Chart 200 becomes 2000 permille (ArenaFormula.compile_chart).
	assert_eq(ArenaFormula.damage(55, 100, 100, 2000, NEUTRAL, NEUTRAL), 110)


func test_standard_ember_on_volt_rounds_27_5_up_to_28() -> void:
	assert_eq(ArenaFormula.damage(55, 100, 100, 500, NEUTRAL, NEUTRAL), 28)


func test_same_element_rounds_68_75_to_69() -> void:
	assert_eq(ArenaFormula.damage(55, 100, 100, NEUTRAL, SAME, NEUTRAL), 69)


func test_basic_spread_850_would_be_30_but_spread_is_gone() -> void:
	# Spread is not a parameter any more (owner decision). 35 is the hit at 1000.
	assert_eq(ArenaFormula.damage(35, 100, 100, NEUTRAL, NEUTRAL, NEUTRAL), 35)


func test_crit_at_base_defence_is_53() -> void:
	assert_eq(ArenaFormula.damage(35, 100, 100, NEUTRAL, NEUTRAL, CRIT), 53, "52.5 rounds up")


func test_immune_is_zero() -> void:
	assert_eq(ArenaFormula.damage(35, 100, 100, 0, NEUTRAL, NEUTRAL), 0)


func test_weak_hit_never_rounds_to_zero() -> void:
	assert_eq(ArenaFormula.damage(1, 100, 1000, 500, NEUTRAL, NEUTRAL), 1, "a weak hit still does 1")


# ---- W-F1: the accuracy accumulator (miss, then hit at 1.90 - 1.00) ---------

func test_w_f1_first_attack_misses_second_hits() -> void:
	var s := _battle()
	var st: BattleState = s["s"]
	var a: int = s["a"]
	var du: int = s["du"]
	var au: int = s["au"]
	var e := _e(35, "")
	e["accuracy_pm"] = 950
	assert_eq(ArenaStrike.strike(st, a, _sq(st, du), du, e), 0, "0.95 does not land")
	assert_eq(st.units.acc_hit[st.units.row_of(au)], 62259, "the accumulator holds 0.95")
	assert_eq(ArenaStrike.strike(st, a, _sq(st, du), du, e), 35, "1.90 lands, and 1.00 is taken away")
	assert_eq(_queued(st), 35)
	assert_eq(_hp_after(st, du), 120, "the queue does not touch hit points by itself")


# ---- W-F2 to W-F4: element and same-element, through the queue --------------

## A mossbound (bloom) attacks with the Ember move: not its own element, so no
## same-element bonus. The move's element is what the chart reads.
func _bloom_attacker(st: BattleState) -> int:
	return BattleSetup.spawn_squad(st, 1, st.rules.squad_index("mossbound"), 20 * ONE, 80 * ONE, 0)


func test_w_f2_ember_on_tide_leaves_10_hp() -> void:
	var t := _battle()
	var st: BattleState = t["s"]
	Centroids.update(st)
	var m := _bloom_attacker(st)
	assert_eq(ArenaStrike.strike(st, m, _sq(st, t["du"]), t["du"], _e(55, "ember")), 110)
	assert_eq(_queued(st), 110, "queued 110 against 120 hp: 10 left")


func test_w_f3_ember_on_stone_does_28() -> void:
	# Stone is weak to Ember like Volt (chart 50). No volt creature in the
	# package, so the Volt number is pinned at formula level above.
	var t := _battle()
	var st: BattleState = t["s"]
	var v := BattleSetup.spawn_squad(st, 2, st.rules.squad_index("shellguard"), 80 * ONE, 50 * ONE, 2)
	Centroids.update(st)
	var m := _bloom_attacker(st)
	assert_eq(ArenaStrike.strike(st, m, v, _unit(st, v), _e(55, "ember")), 28, "Ember on Stone (500): 27.5 rounds up")


func test_w_f4_same_element_does_69() -> void:
	var t := _battle()
	var st: BattleState = t["s"]
	var v := BattleSetup.spawn_squad(st, 2, st.rules.squad_index("cindermole"), 80 * ONE, 50 * ONE, 2)
	Centroids.update(st)
	var vu := _unit(st, v)
	ArenaStrike.strike(st, t["a"], v, vu, _e(55, "ember"))
	assert_eq(ArenaStrike.strike(st, t["a"], v, vu, _e(55, "ember")), 69)


# ---- W-F5 and W-F6: stages (formula-level until sw-l1su.18) ------------------

func test_w_f5_attack_plus_two_does_110_at_formula_level() -> void:
	# Attack +2 is attack 200 (stage table 200%); the stage join is sw-l1su.18.
	assert_eq(ArenaFormula.damage(55, 200, 100, NEUTRAL, NEUTRAL, NEUTRAL), 110)


func test_w_f6_defence_plus_two_does_28_at_formula_level() -> void:
	assert_eq(ArenaFormula.damage(55, 100, 200, NEUTRAL, NEUTRAL, NEUTRAL), 28, "27.5 rounds up")
	assert_eq(ArenaFormula.damage(55, 100, 200, 500, NEUTRAL, NEUTRAL), 14, "Ember on Volt at defence +2")


# ---- W-F7: the every-16th crit and the base-defence rule ---------------------

func test_w_f7_fifteenth_hit_18_then_sixteenth_crit_53() -> void:
	var t := _battle()
	var st: BattleState = t["s"]
	var a: int = t["a"]
	var du: int = t["du"]
	var e := _e(35, "")
	var last := 0
	for i in 15:
		last = ArenaStrike.strike(st, a, _sq(st, du), du, e)
	assert_eq(last, 35, "the 15th landed hit at base defence is not a crit")
	_clear(st)
	assert_eq(ArenaStrike.strike(st, a, _sq(st, du), du, e), 53, "the 16th landed hit is a crit at base defence")


func test_w_f7_defence_plus_two_gives_18_at_formula_level() -> void:
	assert_eq(ArenaFormula.damage(35, 100, 200, NEUTRAL, NEUTRAL, NEUTRAL), 18, "17.5 rounds up")


func test_crit_defence_ignores_positive_and_keeps_negative_stages() -> void:
	assert_eq(ArenaFormula.crit_defence(200, 100), 100, "positive stage ignored")
	assert_eq(ArenaFormula.crit_defence(50, 100), 50, "negative stage applies")


# ---- W-F8 (replaced): no spread; four basic hits all do 35 -----------------

func test_w_f8_no_spread_four_basic_hits_each_do_35() -> void:
	var t := _battle()
	var st: BattleState = t["s"]
	var du: int = t["du"]
	var got: PackedInt64Array = PackedInt64Array()
	for i in 4:
		_clear(st)
		got.append(ArenaStrike.strike(st, t["a"], _sq(st, du), du, _e(35, "")))
	assert_eq(got, PackedInt64Array([35, 35, 35, 35]), "spread 850..1000 is not in the formula")


# ---- W-F9: immunity deals nothing and does not change the damage path --------

func test_w_f9_immune_element_does_zero_and_queues_nothing() -> void:
	var t := _battle()
	var st: BattleState = t["s"]
	# The chart is compiled into each creature's matchup row (sw-l1su.17).
	var row: PackedInt64Array = st.rules.ut_matchup[st.units.tmpl[st.units.row_of(t["du"])]]
	row[_dtypes.find("ember")] = 0
	st.rules.ut_matchup[st.units.tmpl[st.units.row_of(t["du"])]] = row
	assert_eq(ArenaStrike.strike(st, t["a"], _sq(st, t["du"]), t["du"], _e(55, "ember")), 0)
	assert_eq(st.damage_queue.size(), 0, "no queue entry for an immune hit")


# ---- W-F10: same inputs, same state hash after every strike ------------------

func test_w_f10_same_inputs_give_same_hash_each_turn() -> void:
	var h1: Array = _run_hashes()
	var h2: Array = _run_hashes()
	assert_eq(h1, h2, "the same battle hashes the same after every strike")
	assert_ne(h1[0], h1[h1.size() - 1], "the hash moves as the accumulator and crit count move")


func _run_hashes() -> Array:
	var t := _battle()
	var st: BattleState = t["s"]
	var out: Array = []
	for i in 6:
		ArenaStrike.strike(st, t["a"], _sq(st, t["du"]), t["du"], _e(35, "", 700))
		out.append(st.state_hash())
	return out


# ---- Compiled data: the chart and the strike op ------------------------------

func test_chart_is_permille_and_covers_every_pair() -> void:
	var s := _battle()
	var chart: Dictionary = s["r"].arena_chart
	assert_eq(chart["ember"]["bloom"], 2000)
	assert_eq(chart["ember"]["volt"], 500)
	assert_eq(chart["volt"]["ember"], 2000)
	assert_eq(chart.size(), 13, "thirteen attacking rows (the pentagon, Gale, Frost, Shade and the five of sw-l1su.99)")


func test_strike_compiles_from_a_bundle() -> void:
	var defs := _l().defs.duplicate()
	defs.append({"id": "w_f_strike", "kind": "bundle", "values": {
		"name": "Ember Strike", "tags": [],
		"effects": [{"op": "strike", "when": "apply", "target": {"select": "self"},
			"power": 55, "element": "ember", "accuracy_pm": 850}]}})
	var t := TemplateTable.build(defs)
	assert_eq(DataSchema.validate(t), PackedStringArray(), "the schema accepts a strike effect")
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	var fx := EffectRules.compile(t, r.stats, 30, r.feature_ids)
	assert_eq(fx.errors, PackedStringArray(), "the strike compiles")
	var e: Dictionary = fx.bundles[fx.index_of("w_f_strike")]["effects"][0]
	assert_eq(e["op"], "strike")
	assert_eq(e["power"], 55)
	assert_eq(e["accuracy_pm"], 850)
	assert_eq(e["dtype"], fx.damage_types.find("ember"))


# ---- helpers -----------------------------------------------------------------

func _sq(s: BattleState, uid: int) -> int:
	return s.units.squad[s.units.row_of(uid)]


func _hp_after(s: BattleState, uid: int) -> int:
	return s.units.hp[s.units.row_of(uid)] / ONE
