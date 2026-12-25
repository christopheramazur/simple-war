extends GutTest
## sw-l1su.4 (arena 03 build steps 2-3, gaps G2 and G12): per-squad params in
## UtilityBattle, the hash-equal regression for core's utility battles, and
## the enemy HP a seen squad's observation now carries.

const ONE := Fixed.ONE
## Core's utility battles on duel_crossroads, both seats on the default
## profile, 50 turns (the duel ends at turn 6). Captured before the per-squad
## params and the enemy HP landed; they must not move. Repinned by
## sw-txnj.20 (squad-mates keep their separation; was 807cbc1a..., 5a4428a1...).
## Repinned by sw-d5za: centroid ties round away from the deployment-box centre.
## Repinned by sw-mv0m.8: fair sides (GDD 02 §2.4).
const DUEL_HASH := {1: "610cdf27578833af9af7f9ed021966de73f52556a9833e2197a1439cfc29c831",
	2: "b539512ded01cbebd6c2990e5bf43cd0c4bbfce071cb3d706c05ef8e2a04be4c"}

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _mask() -> SimCriteria.Mask:
	return SimCriteria.Mask.new(ProfileController.default_mask())


func _sq(id: int, player: int, x: int, template: String) -> Dictionary:
	return {"id": id, "player": player, "template": template, "x": Fixed.from_int(x), "y": Fixed.from_int(10),
		"alive": 1, "destroyed": false, "withdrawn": false, "hp_max": 100, "hp_lost": 0, "order": "hold"}


func _zone(x: int) -> Dictionary:
	return {"id": "z%d" % x, "x": Fixed.from_int(x), "y": Fixed.from_int(10), "owner": 0, "amount": 0,
		"threshold": 10, "locked": false}


# --- params_for -------------------------------------------------------------

func test_params_for_gives_the_defaults_to_a_squad_with_no_override() -> void:
	var ub := UtilityBattle.new(1, _mask(), {"fall_back_pct": 40, "run": true, "leader_margin": 2.0})
	var p := ub.params_for(7)
	assert_eq(p["fall_back_pct"], 40)
	assert_eq(p["run"], true)
	assert_eq(float(p["leader_margin"]), 2.0)
	assert_eq(float(p["outcome_weight"]), 1.0)


func test_params_for_applies_the_squad_override_only_to_that_squad() -> void:
	var ub := UtilityBattle.new(1, _mask(), {"squads": {"rifle_squad": {"fall_back_pct": 10, "run": true}}})
	ub.squad_params = {5: {"fall_back_pct": 10, "run": true}}
	assert_eq(ub.params_for(5)["fall_back_pct"], 10)
	assert_eq(ub.params_for(5)["run"], true)
	assert_eq(ub.params_for(6)["fall_back_pct"], 30, "another squad keeps the default")
	assert_eq(ub.params_for(6)["run"], false)


func test_orders_bind_the_profile_overrides_to_squads_by_template() -> void:
	var ub := UtilityBattle.new(1, _mask(), {"squads": {"runner": {"run": true}}})
	var obs := {"player": 1, "turn": 3, "scores": {},
		"squads": [_sq(1, 1, 10, "runner"), _sq(2, 1, 12, "walker"), _sq(9, 2, 40, "enemy")],
		"zones": [_zone(60)]}
	var by := {}
	for o: Dictionary in ub.orders(obs):
		by[o["squad"]] = o
	assert_eq(by[1]["type"], "attack_move")
	assert_true(by[1]["run"], "the runner runs, as its template says")
	assert_false(by[2]["run"], "the walker keeps the default")
	assert_eq(ub.params_for(1)["run"], true)
	assert_eq(ub.squad_params.has(9), false, "enemy squads take no own overrides")


# --- hash regression on core ------------------------------------------------

func test_core_utility_battles_keep_their_hashes() -> void:
	var t := TemplateTable.build(_l().defs.duplicate(true))
	assert_true(t.is_valid(), "\n".join(t.errors))
	for seed_value: int in [1, 2]:
		var s := BattleSession.create(t, PackageLoader._hash(t), "duel_crossroads", seed_value)
		assert_not_null(s)
		var controllers := {
			1: ProfileController.new(1, {}, seed_value),
			2: ProfileController.new(2, {}, seed_value),
		}
		HeadlessDuel.play(s, controllers, 50)
		assert_true(s.is_over(), "the duel ran to its end (seed %d)" % seed_value)
		assert_eq(s.state.state_hash().hex_encode(), DUEL_HASH[seed_value],
			"the default utility battle is hash-equal (seed %d)" % seed_value)


# --- enemy HP in the observation (G12) -------------------------------------

func _enemy_row(s: BattleSession) -> int:
	var sq := s.state.squads
	for row in sq.count():
		if sq.player[row] != 1 and sq.is_active(row):
			return row
	return -1


func test_a_seen_enemy_squad_reports_its_hp() -> void:
	var t := TemplateTable.build(_l().defs.duplicate(true))
	var s := BattleSession.create(t, PackageLoader._hash(t), "duel_crossroads", 1)
	s.state.deploying = false  # enemies are hidden while the sides deploy (BattleDeploy.hides)
	var row := _enemy_row(s)
	assert_true(row >= 0, "the duel has an enemy squad")
	var sq := s.state.squads
	var sid := sq.id_at(row)
	sq.seen_by[row] = BattleSquads.bit(1)
	sq.hp_lost[row] = ONE * 4
	var obs := BattleSession.observe_state(s.state, 1)
	var seen := {}
	for d: Dictionary in obs["squads"]:
		seen[d["id"]] = d
	assert_true(seen.has(sid), "the seen enemy is in the observation")
	assert_eq(seen[sid]["hp_lost"], ONE * 4, "its HP lost is public")
	assert_eq(seen[sid]["hp_max"], sq.hp_max[row], "and so is its HP max")


func test_an_unseen_enemy_squad_reports_no_hp() -> void:
	var t := TemplateTable.build(_l().defs.duplicate(true))
	var s := BattleSession.create(t, PackageLoader._hash(t), "duel_crossroads", 1)
	s.state.deploying = false
	var row := _enemy_row(s)
	var sq := s.state.squads
	sq.seen_by[row] = 0
	var obs := BattleSession.observe_state(s.state, 1)
	for d: Dictionary in obs["squads"]:
		if d["id"] == sq.id_at(row):
			assert_false(d.has("hp_lost") or d.has("hp_max"), "an unseen enemy's HP is hidden")
			return
	assert_true(true, "the unseen enemy is not in the observation at all")
