extends GutTest
## Fire-discipline readability (sw-pd2l.8, U1 D8): the inspection's "fire"
## entry is TargetPolicy's own values, the squad card line and the glossary
## tooltip read the same numbers, and a unit killed by the first volley that
## landed on it carries one_volley (with its event line).

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _loader


## A duel: [session, own rifle squad ID, an enemy squad ID].
func _duel() -> Array:
	var s := BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 11)
	var mine := -1
	var theirs := -1
	var sq := s.state.squads
	for row in sq.count():
		if sq.player[row] == 1 and mine < 0 and s.state.rules.squad_ids[sq.tmpl[row]] == "rifle_squad":
			mine = sq.id_at(row)
		elif sq.player[row] != 1 and theirs < 0:
			theirs = sq.id_at(row)
	return [s, mine, theirs]


func _prowess(s: BattleSession, sid: int, pct: int, target: int) -> void:
	s.state.squads.set_value(sid, &"fire_policy", TargetPolicy.PROWESS)
	s.state.squads.set_value(sid, &"p_prowess", Fixed.from_int(pct))
	s.state.squads.set_value(sid, &"engaged", target)


func test_inspection_fire_is_the_policy_values() -> void:
	var d := _duel()
	var s: BattleSession = d[0]
	assert_true(d[1] >= 0 and d[2] >= 0, "a rifle squad and an enemy")
	_prowess(s, d[1], 30, d[2])
	var row := s.state.squads.row_of(d[1])
	var fire: Dictionary = Inspection.squad(s.state, d[1], 1)["fire"]
	var q := TargetPolicy.focus_quality(s.state, row)
	var n := Centroids.units_of(s.state, s.state.squads.row_of(d[2])).size()
	assert_eq(fire["policy"], "prowess")
	assert_eq(fire["q"], q)
	assert_eq(fire["coord"], TargetPolicy.coordination(s.state, row))
	assert_eq(fire["n"], n)
	assert_eq(fire["k"], ONE + (ONE - q) * (n - 1), "the K the fire pass uses with every target in reach")
	assert_true(q < ONE and fire["k"] > ONE, "below Surging the squad spreads")
	assert_false(Inspection.squad(s.state, d[1], 2).has("fire"), "enemies don't see it")


func test_not_engaged_and_other_policies() -> void:
	var d := _duel()
	var s: BattleSession = d[0]
	_prowess(s, d[1], 30, -1)
	var fire := Inspection.fire(s.state, s.state.squads.row_of(d[1]))
	assert_eq([fire["n"], fire["k"]], [0, 0])
	s.state.squads.set_value(d[1], &"fire_policy", TargetPolicy.FOCUS)
	s.state.squads.set_value(d[1], &"engaged", d[2])
	fire = Inspection.fire(s.state, s.state.squads.row_of(d[1]))
	assert_eq([fire["q"], fire["coord"], fire["k"]], [ONE, 100 * ONE, ONE], "focus: 1 of N, fully coordinated")
	s.state.squads.set_value(d[1], &"fire_policy", TargetPolicy.NEAREST)
	assert_eq(Glossary.fire_text(Inspection.fire(s.state, s.state.squads.row_of(d[1]))), "nearest target")


func test_card_and_tooltip_show_the_sim_values() -> void:
	var d := _duel()
	var s: BattleSession = d[0]
	_prowess(s, d[1], 30, d[2])
	var insp := Inspection.squad(s.state, d[1], 1)
	var fire: Dictionary = insp["fire"]
	var expect := "focus %s of %d, coordination %s%%" % [Fixed.to_display(fire["k"]), fire["n"], Fixed.to_display(fire["coord"])]
	assert_eq(Glossary.fire_text(fire), expect)
	var g := Glossary.from_templates(_l().templates)
	var tip := g.tooltip("term_fire_discipline", {"inspection": insp})
	assert_eq(tip["value"], expect, "tooltip value = sim values")
	assert_true((tip["see"] as Array).has("Kill priority"))
	var squad := {}
	for q: Dictionary in s.observe(1)["squads"]:
		if int(q["id"]) == d[1]:
			squad = q
	var items: Array = SquadCard.model(squad, insp, 1, s.state.rules.tps, false, {"glossary": g, "rules": s.state.rules})["items"]
	var line := {}
	for it: Dictionary in items:
		if String(it.get("wrapped", "")).begins_with("Fire discipline:"):
			line = it
	assert_eq(line.get("wrapped", ""), "Fire discipline: " + expect)
	assert_string_contains(String(line.get("tip", "")), expect)
	s.state.squads.set_value(d[1], &"engaged", -1)
	insp = Inspection.squad(s.state, d[1], 1)
	assert_eq(Glossary.fire_text(insp["fire"]), "focus %s%%, coordination %s%%" % [
		Fixed.to_display(int(insp["fire"]["q"]) * 100), Fixed.to_display(insp["fire"]["coord"])])


func test_one_volley_kill_event() -> void:
	var d := _duel()
	var st: BattleState = d[0].state
	var u := st.units
	var shooter := Centroids.units_of(st, st.squads.row_of(d[1]))[0]
	var victims := Centroids.units_of(st, st.squads.row_of(d[2]))
	var fresh := victims[0]
	var hurt := victims[1]
	var hp: PackedInt64Array = u.take_column(&"hp")
	hp[hurt] -= ONE
	u.put_column(&"hp", hp)
	for v in [fresh, hurt]:
		Health.queue(st, u.id_at(shooter), d[1], u.id_at(v), d[2], u.hp_max[v] * 2, 0)
	HealthSystem.new().run(st)
	st.end_tick()
	var flags := {}
	for e in st.turn_log:
		if e.type == &"unit_killed":
			flags[e.data["unit"]] = e.data["one_volley"]
			var line := EventText.battle_line(e.to_dict(), {d[1]: "Rifle squad", d[2]: "Raiders"})
			assert_eq(line, "Rifle squad dropped a unit of Raiders in one volley." if e.data["one_volley"] else "")
	assert_eq(flags, {u.id_at(fresh): true, u.id_at(hurt): false}, "only the unit at full HP died to one volley")
