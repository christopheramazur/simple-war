extends GutTest
## AI controllers send shared cluster keys (sw-txnj.19): squads that one
## controller orders to the same point walk as one order cluster (sw-txnj.14).

const ONE := Fixed.ONE

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


## Rules for an 80 x 50 open field with no zones of the scenario's own.
func _rules() -> BattleRules:
	var defs := _l().defs.duplicate(true)
	defs.append({"id": "m", "kind": "battle_map", "values": {"width": 80, "height": 50, "base": "open", "cells": []}})
	var sc: Dictionary = _l().templates.values_of("duel_crossroads").duplicate(true)
	sc["map"] = "m"
	sc["zones"] = []
	defs.append({"id": "t", "kind": "scenario", "values": sc})
	var r := BattleRules.compile(TemplateTable.build(defs), "t")
	assert_eq(r.errors, PackedStringArray())
	return r


func _spawn(s: BattleState, at: Array) -> Array:
	var ids := []
	for p: Vector2i in at:
		ids.append(BattleSetup.spawn_squad(s, 1, s.rules.squad_index("rifle_squad"), p.x * ONE, p.y * ONE, 0))
	Centroids.update(s)
	return ids


func _order(squad: int, type: String, x: int, y: int, run: bool = false) -> Dictionary:
	return {"squad": squad, "type": type, "x": x, "y": y, "run": run}


func _sq(id: int, player: int, x: int, y: int = 0, template: String = "") -> Dictionary:
	return {"id": id, "player": player, "template": template, "x": Fixed.from_int(x), "y": Fixed.from_int(y),
		"alive": 1, "destroyed": false, "withdrawn": false, "hp_max": 100, "hp_lost": 0, "order": "hold"}


func _zone(x: int, y: int, owner: int) -> Dictionary:
	return {"id": "z%d" % x, "x": Fixed.from_int(x), "y": Fixed.from_int(y), "owner": owner, "amount": 0,
		"threshold": 10, "locked": false}


func test_share_clusters_keys_each_shared_point_once() -> void:
	var orders := [_order(1, "attack_move", 5, 5), _order(2, "attack_move", 5, 5), _order(3, "attack_move", 9, 9),
		_order(4, "attack_move", 5, 5, true), _order(5, "move", 5, 5), _order(6, "hold", 0, 0)]
	BattleOrders.share_clusters(orders)
	assert_eq(orders[0]["cluster"], orders[1]["cluster"], "two squads to one point share a key")
	assert_eq(orders[0]["cluster"], 1, "keys count up from 1 in order of first appearance")
	assert_false(orders[2].has("cluster"), "a squad alone to its point gets no key")
	assert_false(orders[3].has("cluster"), "a run order to the same point is another group")
	assert_false(orders[4].has("cluster"), "a move is another group than an attack-move")
	assert_false(orders[5].has("cluster"), "holds take no key")


func test_zone_controller_groups_squads_fighting_for_one_zone() -> void:
	var z := ZoneController.new(1)
	var obs := {"player": 1, "turn": 2, "scores": {},
		"squads": [_sq(1, 1, 0), _sq(2, 1, 1), _sq(3, 1, 30)],
		"zones": [_zone(5, 0, 0), _zone(40, 0, 0)]}
	var out: Array = z.orders(obs)
	var by := {}
	for o: Dictionary in out:
		by[o["squad"]] = o
	assert_true(by[1].has("cluster"), "the two squads on the near zone share an order cluster")
	assert_eq(by[1]["cluster"], by[2]["cluster"])
	assert_false(by[3].has("cluster"), "a squad that fights for the far zone alone keeps no key")


func test_utility_controller_groups_squads_fighting_for_one_zone() -> void:
	var ub := UtilityBattle.new(1, SimCriteria.Mask.new(ProfileController.default_mask()))
	var obs := {"player": 1, "turn": 3, "scores": {},
		"squads": [_sq(1, 1, 0), _sq(2, 1, 1), _sq(10, 2, 30)],
		"zones": [_zone(5, 0, 0)]}
	var by := {}
	for o: Dictionary in ub.orders(obs):
		by[o["squad"]] = o
	assert_eq(by[1]["type"], "attack_move")
	assert_eq(by[2]["type"], "attack_move")
	assert_eq(by[1]["x"], by[2]["x"], "both squads pick the one zone")
	assert_true(by[1].has("cluster") and by[1]["cluster"] == by[2]["cluster"], "and share its cluster key")


func test_shared_keys_form_one_cluster_in_the_battle_state() -> void:
	var s := BattleState.new(1, _rules(), 1)
	var ids := _spawn(s, [Vector2i(2, 20), Vector2i(3, 20), Vector2i(4, 20)])
	var orders := [_order(ids[0], "attack_move", 60 * ONE, 10 * ONE), _order(ids[1], "attack_move", 60 * ONE, 10 * ONE),
		_order(ids[2], "attack_move", 60 * ONE, 30 * ONE)]
	BattleOrders.share_clusters(orders)
	assert_eq(BattleOrders.apply(s, 1, orders), PackedStringArray())
	var c0: int = s.squads.cluster[s.squads.row_of(ids[0])]
	assert_eq(c0, ids[0], "the pair is a cluster, led by its lowest row")
	assert_eq(s.squads.cluster[s.squads.row_of(ids[1])], c0, "the second squad is its member")
	assert_eq(s.squads.cluster[s.squads.row_of(ids[2])], -1, "the squad sent elsewhere is no member")
