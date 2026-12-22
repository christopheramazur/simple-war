extends GutTest
## Move points, loadouts and the fire-time fizzle at the engine level
## (sw-l1su.19; arena 02 §2.5, §3.7, R-P2, G-6, G-7, G-11). Points are the
## ability charges: zero refuses an order, and rows spawn per battle, so they
## reset at every battle start. A loadout spawns only the named abilities; an
## empty loadout keeps the template's whole list. A readied point burst fizzles
## when its user is out of reach at fire time (costs stay spent, R-W1).

const ONE := Fixed.ONE


## Core rules where rifle squads also know "flare_shell" (a point burst with
## charges 2, range 40, radius 10). Compiled fresh so tests may edit it.
func _flare_rules() -> BattleRules:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	var r := BattleRules.compile(l.templates, "duel_crossroads", l.data_hash)
	var st := r.squad_index("rifle_squad")
	var list := r.sq_abilities[st].duplicate()
	list.append(Array(r.ab_ids).find("flare_shell"))
	r.sq_abilities[st] = list
	return r


func _place(s: BattleState, player: int, squad: String, x: int, y: int = 50, loadout: PackedStringArray = PackedStringArray()) -> int:
	var sid := BattleSetup.spawn_squad(s, player, s.rules.squad_index(squad), x * ONE, y * ONE, 0, -1, [], loadout)
	Centroids.update(s)
	return sid


func _aid(s: BattleState, sid: int, ability: String) -> int:
	return Abilities.find(s, sid, Abilities.index_of(s, ability))


func _tick(s: BattleState) -> void:
	AbilitySystem.new().run(s)
	EffectSystem.new().run(s)
	HealthSystem.new().run(s)
	s.commands.apply(s)
	Centroids.update(s)
	s.end_tick()


func _events(s: BattleState, type: StringName) -> Array:
	return s.turn_log.filter(func(e: SimEvent) -> bool: return e.type == type)


func test_zero_points_refuse_the_order() -> void:
	var r := _flare_rules()
	r.ab_charges[Array(r.ab_ids).find("flare_shell")] = 0
	var s := BattleState.new(1, r, 1)
	var me := _place(s, 1, "rifle_squad", 20)
	var row := s.squads.row_of(me)
	assert_true(s.rules.is_valid(), str(s.rules.errors))
	assert_eq(s.abilities.get_value(_aid(s, me, "flare_shell"), &"charges"), 0)
	assert_string_contains(Abilities.validate_use(s, row, {"id": "flare_shell", "x": 52 * ONE, "y": 50 * ONE}), "no charges left")


func test_points_reset_at_each_battle_start() -> void:
	var r := _flare_rules()
	var a := BattleState.new(1, r, 1)
	var me := _place(a, 1, "rifle_squad", 20)
	a.abilities.set_value(_aid(a, me, "flare_shell"), &"charges", 0)
	var b := BattleState.new(1, r, 1)
	var me2 := _place(b, 1, "rifle_squad", 20)
	assert_eq(b.abilities.get_value(_aid(b, me2, "flare_shell"), &"charges"), 2, "a new battle starts with the full stock")


func test_loadout_spawns_only_the_named_abilities() -> void:
	var r := _flare_rules()
	var st := r.squad_index("rifle_squad")
	var s := BattleState.new(1, r, 1)
	var chosen := _place(s, 1, "rifle_squad", 20, 50, PackedStringArray(["flare_shell"]))
	var ids := Abilities.of_squad(s, chosen)
	assert_eq(ids.size(), 1, "one ability in the loadout")
	assert_eq(s.abilities.get_value(ids[0], &"ability"), Array(r.ab_ids).find("flare_shell"))
	var whole := _place(s, 2, "rifle_squad", 60)
	assert_eq(Abilities.of_squad(s, whole).size(), r.sq_abilities[st].size(), "default keeps the whole list")


func test_loadout_names_are_checked() -> void:
	var r := _flare_rules()
	var st := r.squad_index("rifle_squad")
	assert_eq(Abilities.loadout_error(r, st, PackedStringArray()), "", "empty is the default")
	assert_eq(Abilities.loadout_error(r, st, PackedStringArray(["flare_shell"])), "")
	assert_string_contains(Abilities.loadout_error(r, st, PackedStringArray(["no_such"])), "not an ability")
	assert_string_contains(Abilities.loadout_error(r, st, PackedStringArray(["flare_shell", "flare_shell"])), "twice")


func test_readied_point_burst_fizzles_when_user_leaves_reach() -> void:
	var r := _flare_rules()
	r.ab_ready_s[Array(r.ab_ids).find("flare_shell")] = 3 * ONE
	var s := BattleState.new(1, r, 1)
	var me := _place(s, 1, "rifle_squad", 20)
	_place(s, 2, "rifle_squad", 50, 50)
	var row := s.squads.row_of(me)
	var order := {"squad": me, "type": "hold", "abilities": [{"id": "flare_shell", "x": 52 * ONE, "y": 50 * ONE}]}
	assert_eq(BattleOrders.apply(s, 1, [order]).size(), 0)
	assert_eq(s.abilities.get_value(_aid(s, me, "flare_shell"), &"charges"), 1, "the point is spent at order")
	for urow in Centroids.units_of(s, row):
		var uid := s.units.id_at(urow)
		s.units.set_value(uid, &"x", 0)
		s.units.set_value(uid, &"y", 50 * ONE)
	for _i in 32:
		_tick(s)
	assert_eq(_events(s, &"ability_fizzled").size(), 1)
	assert_string_contains(str(_events(s, &"ability_fizzled")[0].data["reason"]), "out of range")
	assert_eq(_events(s, &"ability_used").size(), 0, "nothing fired")
	assert_eq(s.abilities.get_value(_aid(s, me, "flare_shell"), &"on"), 0)
	assert_eq(s.abilities.get_value(_aid(s, me, "flare_shell"), &"charges"), 1, "a fizzled move keeps its cost")
	assert_eq(s.effects.count(), 0, "the enemy inside the radius was not hit")


func test_readied_point_burst_fires_when_still_in_reach() -> void:
	var r := _flare_rules()
	r.ab_ready_s[Array(r.ab_ids).find("flare_shell")] = 3 * ONE
	var s := BattleState.new(1, r, 1)
	var me := _place(s, 1, "rifle_squad", 20)
	_place(s, 2, "rifle_squad", 50, 50)
	var order := {"squad": me, "type": "hold", "abilities": [{"id": "flare_shell", "x": 52 * ONE, "y": 50 * ONE}]}
	assert_eq(BattleOrders.apply(s, 1, [order]).size(), 0)
	for _i in 32:
		_tick(s)
	assert_eq(_events(s, &"ability_fizzled").size(), 0)
	assert_eq(_events(s, &"ability_used")[0].data["hit"], 1)
