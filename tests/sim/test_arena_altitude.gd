extends GutTest
## Altitude (sw-l1su.85; arena 11 5a, 5b): take off, land and hop through
## the altitude op; Stamina while aloft; who can hit a squad aloft.

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


## Creature A (player 1) at (20, 40) and creature B (player 2) `gap` m east.
func _battle(gap: int, a_tmpl: String = "tidewisp", b_tmpl: String = "tidewisp") -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "arena_format_2v2", 3)
	var st := s.state
	var a := BattleSetup.spawn_squad(st, 1, st.rules.squad_index(a_tmpl), 20 * ONE, 40 * ONE, 0)
	var b := BattleSetup.spawn_squad(st, 2, st.rules.squad_index(b_tmpl), (20 + gap) * ONE, 40 * ONE, Fixed.ANGLE_HALF)
	for sid in [a, b]:
		st.squads.set_value(sid, &"slot", 3)
		st.squads.set_value(sid, &"seen_by", 6)
	Centroids.update(st)
	return [st, a, b]


## A creature whose body glides (its movement profile's can_fly).
func _glider() -> String:
	var t := _l().templates
	for id: String in t.ids():
		if t.kind_of(id) == "creature" and String(t.values_of(t.values_of(id).get("unit", "")).get("movement", "")) == "creature_glide":
			return id
	return ""


func _of(events: Array, type: StringName) -> Array:
	var out := []
	for e in events:
		if e.type == type:
			out.append(e.data)
	return out


func test_only_a_flier_stays_aloft_and_a_hop_lands_on_its_own() -> void:
	var g := _glider()
	assert_ne(g, "", "the roster has a glider")
	var b3 := _battle(20, g, "cragbulk")
	var st: BattleState = b3[0]
	assert_true(st.rules.alt_on, "arena_rules has an altitude block")
	Altitude.apply(st, b3[2], 1, 0)
	assert_eq(_of(st.events.drain(), &"altitude_refused").size(), 1, "no wings: it cannot stay aloft")
	assert_eq(Altitude.level(st, st.squads.row_of(b3[2])), 0)
	Altitude.apply(st, b3[1], 1, 0)
	assert_eq(Altitude.level(st, st.squads.row_of(b3[1])), 1, "the glider takes off")
	Altitude.apply(st, b3[2], 1, 5)
	var rb := st.squads.row_of(b3[2])
	assert_eq(Altitude.level(st, rb), 1, "anyone may hop")
	var sys := Altitude.new()
	for _i in 5:
		sys.run(st)
		st.tick += 1
	sys.run(st)
	assert_eq(Altitude.level(st, rb), 0, "the hop is over after its ticks")
	assert_eq(Altitude.level(st, st.squads.row_of(b3[1])), 1, "the glider stays up")


func test_staying_aloft_costs_stamina_and_a_tired_flier_lands() -> void:
	var b3 := _battle(20, _glider())
	var st: BattleState = b3[0]
	var ra := st.squads.row_of(b3[1])
	Altitude.apply(st, b3[1], 2, 0)
	var s0 := Pools.value(st, ra, BattleSquads.STAMINA)
	Altitude.new().run(st)
	assert_lt(Pools.value(st, ra, BattleSquads.STAMINA), s0, "it pays to stay up")
	Pools.flow(st, ra, BattleSquads.STAMINA, -Pools.value(st, ra, BattleSquads.STAMINA), &"test")
	st.events.drain()
	Altitude.new().run(st)
	assert_eq(Altitude.level(st, ra), 0, "out of Stamina it lands")
	var ev := _of(st.events.drain(), &"altitude")
	assert_eq(ev[0]["reason"], "tired")


func test_a_direct_shot_passes_under_a_flier_but_a_lob_does_not() -> void:
	var b3 := _battle(15, "tidewisp", _glider())
	var st: BattleState = b3[0]
	var ra := st.squads.row_of(b3[1])
	var rb := st.squads.row_of(b3[2])
	Altitude.apply(st, b3[2], 1, 0)
	assert_false(Altitude.shot_reaches(st, ra, rb, false), "a ground shooter's direct shot passes under")
	assert_true(Altitude.shot_reaches(st, ra, rb, true), "a lob comes down on it")
	Altitude.apply(st, b3[1], 1, 4)
	assert_true(Altitude.shot_reaches(st, ra, rb, false), "aloft too: it can shoot it")
	Altitude.apply(st, b3[1], 0, 0)
	# A delivered dart from the ground flies on past it.
	ProjectileSystem.launch_ability(st, st.rules.ab_ids.find("mv_volt_dart"), ra, rb, 0, 0)
	var ps := ProjectileSystem.new()
	var hit := 0
	for _i in 40:
		ps.run(st)
		hit += _of(st.events.drain(), &"ability_hit").size()
		st.tick += 1
	assert_eq(hit, 0, "the dart misses a flier")


func test_bursts_and_contact_spare_another_band() -> void:
	var b3 := _battle(4, "tidewisp", _glider())
	var st: BattleState = b3[0]
	var ra := st.squads.row_of(b3[1])
	var rb := st.squads.row_of(b3[2])
	assert_eq(MeleeContact.contact_of(st, ra), rb, "on the ground: in contact")
	Altitude.apply(st, b3[2], 1, 0)
	assert_eq(MeleeContact.contact_of(st, ra), -1, "aloft: no contact")
	var burst := st.rules.ab_ids.find("mv_volt_burst")
	var n := Abilities.burst_at(st, burst, b3[1], st.squads.cx[rb], st.squads.cy[rb])
	assert_eq(n, 0, "a burst on the ground spares it")
	assert_true(Effects.condition_holds(st, rb, {"aloft": true}))
	assert_false(Effects.condition_holds(st, ra, {"aloft": true}))
