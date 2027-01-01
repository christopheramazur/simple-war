extends GutTest
## Combat at scale (sw-l87e): the target scan, in_reach, the fire pass's
## living-positions cache and nearest reuse must choose exactly what the
## previous code chose. Pinned by the state hash of a 300-tick battle at 40,
## 80 and 160 squads (the docs/design/u1/scripts/fp/los_scale.gd fixture:
## Crossroads tiled to keep 40 squads per 200 x 100 m, both sides
## attack-moving across the centre). Battles are deterministic, so the hash
## is the whole record of what combat did.

const ONE := Fixed.ONE
const MIX := ["rifle_squad", "rifle_squad", "heavy_weapons_team", "marksman_team", "scout_team"]
## Hashes of the battle before sw-l87e (the same at every step of it).
## Repinned by sw-iqil: sight about twice rifle range and the 300 x 150 m
## Crossroads change what the battle does (was 0e7cdabcbac6, a14cd7a9e298,
## 82211bad5798). Repinned by sw-txnj.20: squad-mates keep their separation
## (was aca91061cc28, 227a256210c9, 22d9e1cc047b). Repinned by sw-d5za: squad
## centroids round ties away from the deployment-box centre, not zero (was
## a23593b1f1ed, 985c3c0b0151 at 80 and 160 squads; 40 squads has no tie).
## Repinned by sw-mv0m.8, fair sides: each side deals from its own left, the
## per-tick budgets are shared out by side, units keep their order when one
## dies, and routes read a point between two cells from the side's own end (was
## 9e93234c9cba, db1e34be8cf1, 749c47b258ce). Kept at 10 ticks per second by
## sw-ln92.1: timings moved to seconds and the rate to 20 without repinning, so
## these still prove that the move changed nothing but the rate.
## Repinned by sw-ln92.6: a miss ends at its weapon's range plus overfly_m, no
## longer at 115% of its range (was 84166fc924ab, 04dd15762b6f, c6af19635896).
const GOLDEN := {40: "34e15cdadf43", 80: "c95c3cc313ca", 160: "41abc85f900f"}

static var _core: PackageLoader


func _loader() -> PackageLoader:
	if _core == null:
		_core = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _core


func _tiles(n: int) -> Vector2i:
	if n <= 40:
		return Vector2i(1, 1)
	if n <= 80:
		return Vector2i(1, 2)
	return Vector2i(2, 2)


func _rules(n: int) -> BattleRules:
	var defs := _loader().defs.duplicate(true)
	for d: Dictionary in defs:
		if d["id"] == "standard":
			d["values"]["ticks_per_second"] = 10
	var base := BattleRules.compile(TemplateTable.build(defs), "duel_crossroads", _loader().data_hash)
	var r: BattleRules = base
	var t := _tiles(n)
	if t != Vector2i(1, 1):
		var w := base.width
		var h := base.height
		var ter := PackedByteArray()
		ter.resize(w * t.x * h * t.y)
		for y in h * t.y:
			for x in w * t.x:
				ter[y * w * t.x + x] = base.terrain[(y % h) * w + (x % w)]
		r.width = w * t.x
		r.height = h * t.y
		r.terrain = ter
		var fac := PackedByteArray()
		fac.resize(ter.size())
		r.facing = fac
		r.routes = BattleRoute.new()
	r.clear_los_memo()
	Stats.warm(r)
	r.routes.warm(r)
	return r


func _state(n: int) -> BattleState:
	var r := _rules(n)
	var s := BattleState.new(1, r, 1)
	var per_side := n / 2
	var rows_max := (r.height - 16) / 14
	var cols := maxi(2 if per_side <= 4 else 4, ceili(float(per_side) / rows_max))
	var rows := ceili(float(per_side) / cols)
	var cx := r.width / 2
	var cy := r.height / 2
	for i in per_side:
		var c := i % cols
		var rr := i / cols
		var y := clampi(cy - (rows - 1) * 7 + rr * 14, 8, r.height - 8)
		var st := r.squad_index(MIX[i % MIX.size()])
		var a := BattleSetup.spawn_squad(s, 1, st, (cx - 30 - c * 7) * ONE, y * ONE, 0)
		var b := BattleSetup.spawn_squad(s, 2, st, (cx + 30 + c * 7) * ONE, y * ONE, Fixed.ANGLE_HALF)
		Centroids.update(s)
		var ra := s.squads.row_of(a)
		var rb := s.squads.row_of(b)
		BattleOrders.set_order(s, ra, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[rb], s.squads.cy[rb], -1, 0)
		BattleOrders.set_order(s, rb, BattleSquads.Order.ATTACK_MOVE, s.squads.cx[ra], s.squads.cy[ra], -1, 0)
	Centroids.update(s)
	return s


func _hash_after(n: int, ticks: int) -> String:
	var s := _state(n)
	var sim := BattleSim.new()
	var runner := sim.runner
	s.begin_turn()
	for t in ticks:
		if t > 0 and t % s.rules.ticks_per_turn == 0:
			s.begin_turn()
		runner.step(s)
	return s.state_hash().hex_encode().substr(0, 12)


func test_battle_at_40_80_160_squads_keeps_its_hash() -> void:
	for n in [40, 80, 160]:
		assert_eq(_hash_after(n, 300), GOLDEN[n], "%d squads, 300 ticks: same state hash" % n)
