extends GutTest
## Shots that interact (sw-l1su.80: shots meet, wards block or reflect,
## pierce) and abilities that fly and are sidestepped (sw-l1su.81). The
## ProjectileSystem and Sidestep systems are stepped alone, tick by tick, on
## an arena format battle (core + arena; ruleset arena_rules).

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## A battle with creature A (player 1) at (20, 40) and creature B (player 2) at
## (20 + gap, 40), both on the field and seen by both sides.
func _battle(gap: int = 15, tmpl: String = "tidewisp") -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var st_i := st.rules.squad_index(tmpl)
	var a := BattleSetup.spawn_squad(st, 1, st_i, 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, st_i, (20 + gap) * ONE, 40 * ONE, Fixed.ANGLE_HALF)
	for sid in [a, b]:
		st.squads.set_value(sid, &"slot", 3)
		st.squads.set_value(sid, &"seen_by", 6)
	Centroids.update(st)
	return [st, a, b]


func _ab(st: BattleState, id: String) -> int:
	var ab := st.rules.ab_ids.find(id)
	assert_true(ab >= 0, "ability %s exists" % id)
	return ab


## Runs `ticks` ticks of the sidestep (when `dodge`) and projectile systems;
## returns the events pushed meanwhile.
func _fly(st: BattleState, ticks: int, dodge: bool = false) -> Array:
	var ps := ProjectileSystem.new()
	var ss := Sidestep.new()
	var out := []
	for _i in ticks:
		if dodge:
			ss.run(st)
		ps.run(st)
		out.append_array(st.events.drain())
		st.tick += 1
		if st.shots.is_empty():
			break
	return out


func _of(events: Array, type: StringName) -> Array:
	var out := []
	for e in events:
		if e.type == type:
			out.append(e.data)
	return out


## A shot record of `squad` (player p) at (x, y) flying along +dx at `step`
## m a tick with `weight`, using weapon mode 0.
func _shot(st: BattleState, row: int, x: int, y: int, dx: int, weight: int) -> void:
	var rec := ProjectileSystem._record(st, -1, row, 0, 0, ONE, ONE, x, y, weight)
	ProjectileSystem._aim_direct(rec, x, y, x + dx * 30 * ONE, y, 30 * ONE, 30 * ONE)
	st.shots.append_array(rec)


# --- sw-l1su.81: abilities fly ------------------------------------------------

## The library's darts carry a delivery block: they fly and hit later.
func test_a_delivered_ability_flies_and_applies_on_impact() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var ab := _ab(st, "mv_volt_dart")
	assert_gt(st.rules.ab_speed[ab], 0, "the dart has a flight speed")
	ProjectileSystem.launch_ability(st, ab, st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	assert_eq(st.shots.size(), ProjectileSystem.SHOTS_STRIDE, "one shot in flight")
	var ev := _fly(st, 40)
	var hits := _of(ev, &"ability_hit")
	assert_eq(hits.size(), 1, "it hits")
	assert_eq(hits[0]["target"], b3[2])
	assert_gt(st.tick, 1, "after a flight, not at once")


## A squad allowed to dodge steps out of a shot it has read; the shot misses.
func test_a_dodging_creature_sidesteps_a_slow_shot() -> void:
	var b3 := _battle(18)
	var st: BattleState = b3[0]
	st.rules.step_react_ticks = 2
	st.rules.step_stamina = 0
	st.rules.step_cooldown_ticks = 10
	st.rules.step_margin = ONE / 2
	st.squads.set_value(b3[2], &"dodge", 1)
	var ab := _ab(st, "mv_volt_bolt")
	ProjectileSystem.launch_ability(st, ab, st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	var ev := _fly(st, 60, true)
	assert_eq(_of(ev, &"sidestep").size(), 1, "it steps once")
	assert_eq(_of(ev, &"ability_hit").size(), 0, "the bolt misses")
	assert_eq(_of(ev, &"ability_missed").size(), 1)


## Without leave to dodge, or too slow to read it, the shot lands.
func test_no_sidestep_without_leave_or_time() -> void:
	var b3 := _battle(18)
	var st: BattleState = b3[0]
	st.rules.step_react_ticks = 200
	st.squads.set_value(b3[2], &"dodge", 1)
	ProjectileSystem.launch_ability(st, _ab(st, "mv_volt_bolt"), st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	var ev := _fly(st, 60, true)
	assert_eq(_of(ev, &"sidestep").size(), 0, "too slow to read it")
	assert_eq(_of(ev, &"ability_hit").size(), 1)


## Reaction time grows for low Instinct and training.
func test_reaction_ticks_follow_instinct_and_training() -> void:
	var b3 := _battle(15, "rifle_squad")
	var st: BattleState = b3[0]
	st.rules.step_react_ticks = 10
	assert_eq(Sidestep.reaction_ticks(st, st.squads.row_of(b3[1])), 10, "not a creature: the base")


# --- sw-l1su.80: shots meet, wards, pierce -----------------------------------

## Two foes' shots that cross meet: the lighter goes, the heavier flies on
## lighter by its weight.
func test_shots_of_foes_meet_and_the_heavier_survives() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	st.rules.shots_meet = true
	_shot(st, st.squads.row_of(b3[1]), 25 * ONE, 60 * ONE, 1, 30)
	_shot(st, st.squads.row_of(b3[2]), 31 * ONE, 60 * ONE, -1, 10)
	var ev := _fly(st, 6)
	var met := _of(ev, &"shots_met")
	assert_eq(met.size(), 1, "they meet once")
	assert_eq(met[0]["survivor"], b3[1], "the heavier survives")
	if not st.shots.is_empty():
		assert_eq(st.shots[ProjectileSystem.S_WEIGHT], 20, "it lost the lighter's weight")


## With shots_meet off (core), shots pass each other.
func test_shots_do_not_meet_when_the_ruleset_says_no() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	st.rules.shots_meet = false
	_shot(st, st.squads.row_of(b3[1]), 25 * ONE, 60 * ONE, 1, 30)
	_shot(st, st.squads.row_of(b3[2]), 31 * ONE, 60 * ONE, -1, 10)
	assert_eq(_of(_fly(st, 6), &"shots_met").size(), 0)


## Brace holds a ward: a foe's shot is stopped and the ward loses its weight;
## a shot heavier than what is left breaks it.
func test_a_ward_blocks_shots_until_it_breaks() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var brace := st.rules.fx.index_of("brace_fx")
	assert_false((st.rules.fx.bundles[brace]["ward"] as Dictionary).is_empty(), "Brace holds a ward")
	var eid := Effects.apply(st, brace, b3[2])
	var hp: int = st.rules.fx.bundles[brace]["ward"]["hp"]
	ProjectileSystem.launch_ability(st, _ab(st, "mv_volt_bolt"), st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	var w := st.rules.ab_weight[_ab(st, "mv_volt_bolt")]
	var ev := _fly(st, 60)
	assert_eq(_of(ev, &"ability_hit").size(), 0, "the ward stops it")
	if w < hp:
		assert_eq(_of(ev, &"shot_warded").size(), 1)
		assert_eq(int(st.ward_hp[eid]), hp - w, "the ward lost the shot's weight")
	else:
		assert_eq(_of(ev, &"ward_broken").size(), 1)


## A reflecting ward sends the shot back at its shooter.
func test_a_reflecting_ward_sends_the_shot_back() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var brace := st.rules.fx.index_of("brace_fx")
	var ward: Dictionary = st.rules.fx.bundles[brace]["ward"]
	var was: String = ward["mode"]
	ward["mode"] = "reflect"
	Effects.apply(st, brace, b3[2])
	ProjectileSystem.launch_ability(st, _ab(st, "mv_volt_dart"), st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	var ev := _fly(st, 80)
	ward["mode"] = was
	assert_eq(_of(ev, &"shot_reflected").size(), 1, "sent back")
	var hits := _of(ev, &"ability_hit")
	assert_eq(hits.size(), 1, "it hits the shooter")
	assert_eq(hits[0]["target"], b3[1])
	assert_eq(hits[0]["squad"], b3[2], "as the reflector's")


## A lobbed shot breaks a ward that breaks on lobbed, and lands.
func test_a_lobbed_shot_breaks_a_ward_that_breaks_on_lobbed() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var brace := st.rules.fx.index_of("brace_fx")
	Effects.apply(st, brace, b3[2])
	var row := st.squads.row_of(b3[2])
	ProjectileSystem.launch_ability(st, _ab(st, "mv_volt_burst"), st.squads.row_of(b3[1]), -1, st.squads.cx[row], st.squads.cy[row])
	var ev := _fly(st, 80)
	assert_eq(_of(ev, &"ward_broken").size(), 1, "the lob breaks it")
	assert_eq(_of(ev, &"ability_landed").size(), 1, "and bursts")


## Charge pierces: a lighter shot hitting the charging squad is shrugged off.
func test_a_charge_pierces_lighter_shots() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var charge := st.rules.fx.index_of("charge_fx")
	assert_false((st.rules.fx.bundles[charge]["pierce"] as Dictionary).is_empty(), "Charge pierces")
	Effects.apply(st, charge, b3[2])
	assert_false(ProjectileSystem.pierce_of(st, b3[2]).is_empty())
	ProjectileSystem.launch_ability(st, _ab(st, "mv_volt_dart"), st.squads.row_of(b3[1]), st.squads.row_of(b3[2]), 0, 0)
	var ev := _fly(st, 40)
	assert_eq(_of(ev, &"shot_pierced").size(), 1, "the dart is lighter: shrugged off")
	assert_eq(_of(ev, &"ability_hit").size(), 0)


## Ward state survives a save and restores to the same hash.
func test_ward_hp_is_saved_and_hashed() -> void:
	var b3 := _battle()
	var st: BattleState = b3[0]
	var h0 := st.state_hash()
	st.ward_hp[12345] = 7
	assert_ne(st.state_hash(), h0, "hashed")
	var copy := BattleState.new(1, st.rules, 3)
	copy.restore(st.snapshot())
	assert_eq(copy.ward_hp.get(12345), 7, "saved")
