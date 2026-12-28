extends GutTest
## Late joiners and reinforcements deploy (sw-bafi.13, U1 C12): a joining
## side's arrival area is fixed at Planning start and is the one used at
## Reveal. Joiners need no order between them, so joiners from one direction
## share a zone (sw-2080.2); arriving squads may be placed inside their area;
## the area is shown to that player only. test_vale: bandit camp (11,3) guarded
## by 2 rifle squads; field_commander: own rifle squad + 2 rifle squads.

const W := 16

static var _loader: PackageLoader
static var _rules_cache: OverworldRules


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


func _rules() -> OverworldRules:
	if _rules_cache == null:
		_rules_cache = OverworldRules.compile(_l().templates, "test_vale", _l().data_hash)
	return _rules_cache


func P(col: int, row: int) -> int:
	return Hex.plot(col, row, W)


## Player 1 fights the bandit camp's guards: [state, battle].
func _battle() -> Array:
	var s := OverworldState.create(1, _rules(), 7)
	var a := Commanders.spawn(s, 1, "field_commander", P(12, 4))
	OverworldOrders.set_route(s, 1, a, PackedInt64Array([P(11, 3)]))
	OverworldTurn.resolve(s)
	var eid := s.engagement_at(P(11, 3))
	var errs := PackedStringArray()
	var b := OverworldBattles.build(_l().templates, _l().data_hash, s, eid, 100, 5, errs)
	assert_eq(errs, PackedStringArray())
	return [s, b]


## Sends every squad of a new commander of `player` into b (as if it had
## walked onto the battle tile): its squad IDs.
func _send_in(s: OverworldState, b: OverworldBattle, player: int) -> Array:
	var c := Commanders.spawn(s, player, "field_commander", P(11, 3))
	var ids := []
	for id in OverworldArmies.of(s, c):
		s.squads.set_value(id, &"deployed", b.engagement)
		ids.append(id)
	return ids


func _side_area(b: OverworldBattle, player: int) -> PackedInt64Array:
	for sd in b.rules.sides:
		if sd["player"] == player:
			return sd["deploy"]
	return PackedInt64Array()


func _bid_of(b: OverworldBattle, id: int) -> int:
	for bid: int in b.links:
		if b.links[bid] == id:
			return bid
	return -1


func _inside(r: PackedInt64Array, x: int, y: int) -> bool:
	return x >= r[0] and y >= r[1] and x <= r[0] + r[2] and y <= r[1] + r[3]


func test_two_joiners_in_one_reveal_share_the_same_area() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var late3 := _send_in(s, b, 3)
	var late2 := _send_in(s, b, 2)
	assert_eq(OverworldBattles.joiners(s, b), [2, 3], "canonical order, whatever the deployment order")
	OverworldBattles.plan_arrivals(s, b)
	var a2: Dictionary = b.arrivals[2]
	var a3: Dictionary = b.arrivals[3]
	assert_eq(a2, OverworldBattles.arrival_area(b), "each joiner works out its area alone")
	assert_eq(a3, a2, "no seat order: the second joiner gets the same area as the first")
	assert_eq(OverworldBattles.arrival_area_of(s, b, 3), a3)
	OverworldBattles.reinforce(s, b)
	assert_eq(_side_area(b, 2), a2["deploy"], "Reveal uses the area planned for 2")
	assert_eq(_side_area(b, 3), a3["deploy"], "Reveal uses the area planned for 3")
	for id: int in late2 + late3:
		var row := b.state.squads.row_of(_bid_of(b, id))
		assert_gt(row, -1)
		var pl := b.state.squads.player[row]
		assert_true(_inside(_side_area(b, pl), b.state.squads.ax[row], b.state.squads.ay[row]))
	assert_eq(b.arrivals, {}, "used up")


func test_unplanned_joiners_get_the_same_area() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	_send_in(s, b, 3)
	_send_in(s, b, 2)
	var a := OverworldBattles.arrival_area(b)
	OverworldBattles.reinforce(s, b)  # no plan_arrivals (a save from before C12)
	assert_eq(_side_area(b, 2), a["deploy"])
	assert_eq(_side_area(b, 3), a["deploy"])


func test_a_placed_reinforcement_spawns_where_placed() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var a := Commanders.at(s, P(11, 3))[0]
	var spare: int = OverworldArmies.of(s, a)[2]
	var r := _side_area(b, 1)
	var place := {"x": r[0] + r[2] / 4, "y": r[1] + r[3] / 4, "facing": 1234}
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, place), "")
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, {"x": r[0] - Fixed.ONE, "y": r[1], "facing": 0}),
		"outside the arrival area")
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, {"x": r[0], "y": r[1]}), "facing must be an int")
	assert_eq(OverworldOrders.reinforce(s, 1, a, spare, 2), "")
	b.places[spare] = place
	OverworldBattles.reinforce(s, b)
	var row := b.state.squads.row_of(_bid_of(b, spare))
	var st := b.state.squads.tmpl[row]
	var want := BattleDeploy.open_point_in(b.rules, st, place["x"], place["y"], r)
	want = BattleSetup.open_point(b.rules, st, want[0], want[1])
	assert_eq([b.state.squads.ax[row], b.state.squads.ay[row]], [want[0], want[1]])
	assert_eq(b.state.squads.facing[row], 1234)


func test_an_unplaced_reinforcement_spawns_at_the_centre_as_before() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var a := Commanders.at(s, P(11, 3))[0]
	var spare: int = OverworldArmies.of(s, a)[2]
	assert_eq(OverworldOrders.reinforce(s, 1, a, spare, 2), "")
	OverworldBattles.reinforce(s, b)
	var row := b.state.squads.row_of(_bid_of(b, spare))
	var r := _side_area(b, 1)
	var want := BattleSetup.open_point(b.rules, b.state.squads.tmpl[row], r[0] + r[2] / 2, r[1] + r[3] / 2)
	assert_eq([b.state.squads.ax[row], b.state.squads.ay[row]], [want[0], want[1]])


# --- Session -----------------------------------------------------------------


func _to_planning(s: OverworldSession) -> void:
	var n := 0
	while s.clock.phase != PulseClock.Phase.PLANNING and n < 6:
		n += 1
		s.ready(1)
		s.ready(2)


## A running battle and player 2's commander whose battleforce arrives at the
## next Reveal, in Planning: [session, eid, late commander].
func _session_joiner() -> Array:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	var a := Commanders.spawn(s.state, 1, "field_commander", P(12, 4))
	assert_eq(s.set_route(1, a, PackedInt64Array([P(11, 3)])), "")
	s.ready(1)
	s.ready(2)
	_to_planning(s)
	var eid: int = s.battles.keys()[0]
	var late := Commanders.spawn(s.state, 2, "field_commander", P(12, 4))
	assert_eq(s.set_route(2, late, PackedInt64Array([P(11, 3)])), "")
	var steps := 0
	while steps < 4 and s.battles.has(eid) and s.arrival(2, eid).is_empty():
		steps += 1
		s.ready(1)
		s.ready(2)
		_to_planning(s)
	return [s, eid, late]


func test_the_joiner_sees_its_area_in_planning_and_arrives_there() -> void:
	var x := _session_joiner()
	var s: OverworldSession = x[0]
	var eid: int = x[1]
	assert_true(s.battles.has(eid), "the battle is still running")
	var arr := s.arrival(2, eid)
	assert_false(arr.is_empty(), "player 2's battleforce is on the way")
	if arr.is_empty():
		return
	assert_true(arr["joining"])
	assert_eq((arr["squads"] as Array).size(), 2)
	var b: OverworldBattle = s.battles[eid]
	assert_false(b.state.players.has(2), "not a side until Reveal")
	# Fog: nobody else is told where it lands.
	assert_eq(s.arrival(1, eid), {}, "player 1 has nothing arriving")
	for ar: Dictionary in s.observe_battle(1, eid)["areas"]:
		assert_ne(int(ar["player"]), 2, "the joiner's area is not in player 1's observation")
	var first: Dictionary = arr["squads"][0]
	var second: Dictionary = arr["squads"][1]
	var r := PackedInt64Array(arr["area"])
	var place := {"squad": first["squad"], "x": r[0] + r[2] / 3, "y": r[1] + r[3] / 3, "facing": 512}
	assert_eq(s.submit_arrival(1, eid, [place]), PackedStringArray(["nothing of yours arrives in that battle"]))
	var bad := {"squad": second["squad"], "x": r[0] + r[2] + Fixed.ONE, "y": r[1], "facing": 0}
	assert_eq(s.submit_arrival(2, eid, [place, bad]).size(), 1, "the bad placement is refused")
	assert_true(s.arrival(2, eid)["squads"][0]["placed"])
	assert_false(s.arrival(2, eid)["squads"][1]["placed"])
	var planned := s.arrival(2, eid)
	var saved := s.save()
	s.ready(1)
	s.ready(2)
	assert_true(b.state.players.has(2), "joined at Reveal")
	var side := PackedInt64Array()
	for sd in b.rules.sides:
		if sd["player"] == 2:
			side = sd["deploy"]
	assert_eq(Array(side), arr["area"], "the area shown in Planning is the one used at Reveal")
	var row := -1
	var row2 := -1
	for bid: int in b.links:
		if b.links[bid] == first["squad"]:
			row = b.state.squads.row_of(bid)
		if b.links[bid] == second["squad"]:
			row2 = b.state.squads.row_of(bid)
	assert_gt(row, -1)
	assert_gt(row2, -1)
	var st := b.state.squads.tmpl[row]
	var want := BattleDeploy.open_point_in(b.rules, st, place["x"], place["y"], side)
	want = BattleSetup.open_point(b.rules, st, want[0], want[1])
	assert_eq([b.state.squads.ax[row], b.state.squads.ay[row]], [want[0], want[1]], "spawned where placed")
	assert_eq(b.state.squads.facing[row], 512)
	var auto := BattleSetup.open_point(b.rules, b.state.squads.tmpl[row2], second["x"], second["y"])
	assert_eq([b.state.squads.ax[row2], b.state.squads.ay[row2]], [auto[0], auto[1]], "the unplaced one at its shown place")
	# A save in Planning keeps the plan and the placements.
	var loaded := OverworldSession.load_save(saved, _l().templates, _l().data_hash)
	assert_not_null(loaded, OverworldSession.last_error)
	assert_eq(loaded.arrival(2, eid), planned, "the plan and placements survive a save")
	loaded.ready(1)
	loaded.ready(2)
	assert_eq(loaded.state_hash_hex(), s.state_hash_hex())
	_to_planning(s)
	_to_planning(loaded)
	assert_eq(loaded.state_hash_hex(), s.state_hash_hex(), "a loaded save plays on the same")
	var logged := s.input_log.filter(func(i: Dictionary) -> bool: return i["kind"] == "arrival")
	assert_eq(logged.size(), 1)
	assert_eq((logged[0]["payload"]["placements"] as Array).size(), 1, "only the kept placement is logged")


func test_session_reinforce_with_a_place() -> void:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	var a := Commanders.spawn(s.state, 1, "field_commander", P(12, 4))
	assert_eq(s.set_route(1, a, PackedInt64Array([P(11, 3)])), "")
	s.ready(1)
	s.ready(2)
	_to_planning(s)
	var eid: int = s.battles.keys()[0]
	var b: OverworldBattle = s.battles[eid]
	var spare: int = OverworldArmies.of(s.state, a)[2]
	var r := _side_area(b, 1)
	assert_eq(s.reinforce(1, a, spare, {"x": r[0] - Fixed.ONE, "y": r[1], "facing": 0}), "outside the arrival area")
	assert_eq(s.state.squads.get_value(spare, &"deployed"), -1, "a bad place refuses the whole order")
	var place := {"x": r[0] + r[2] / 4, "y": r[1] + r[3] / 4, "facing": 2048}
	assert_eq(s.reinforce(1, a, spare, place), "")
	var arr := s.arrival(1, eid)
	assert_false(arr["joining"])
	assert_true(arr["squads"][0]["placed"])
	s.ready(1)
	s.ready(2)
	var row := b.state.squads.row_of(_bid_of(b, spare))
	assert_gt(row, -1)
	assert_eq(b.state.squads.facing[row], 2048)
	var st := b.state.squads.tmpl[row]
	var want := BattleDeploy.open_point_in(b.rules, st, place["x"], place["y"], r)
	want = BattleSetup.open_point(b.rules, st, want[0], want[1])
	assert_eq([b.state.squads.ax[row], b.state.squads.ay[row]], [want[0], want[1]])
	var logged := s.input_log.filter(func(i: Dictionary) -> bool: return i["kind"] == "reinforce")
	assert_eq(logged.size(), 1, "the refused order is not logged")
	assert_eq(logged[0]["payload"]["place"], place)
	# The input log replays it: the same spawn, then every logged input.
	var r2 := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	Commanders.spawn(r2.state, 1, "field_commander", P(12, 4))
	r2.replay_inputs(s.input_log.duplicate(true))
	assert_eq(r2.state_hash_hex(), s.state_hash_hex(), "replayed from the log")
	var rb: OverworldBattle = r2.battles[eid]
	var rrow := rb.state.squads.row_of(_bid_of(rb, spare))
	assert_eq(rb.state.squads.facing[rrow], 2048)


func _side_facing(b: OverworldBattle, player: int) -> int:
	for sd in b.rules.sides:
		if sd["player"] == player:
			return sd["facing"]
	return -1


## The plot one step from p in Hex.DIRS direction d (battle tile P(11, 3)).
func _step(p: int, d: int) -> int:
	return Hex.plot_of(Hex.axial_of(p, W) + Hex.DIRS[d], W, _rules().height)


## A commander of `player` walks from plot `from` onto the battle tile: its
## squads join the engagement as they do in a real move (sw-2080.1). Returns
## the squad IDs it brought.
func _walk_in(s: OverworldState, player: int, from: int, tile: int) -> Array:
	var c := Commanders.spawn(s, player, "field_commander", from)
	OverworldOrders.set_route(s, player, c, PackedInt64Array([tile]))
	var ids := []
	for id in OverworldArmies.of(s, c):
		ids.append(id)
	return ids


## Battle with joiners 2 (entering from the west) and 3 (from the east),
## walked in through the movement step, planned and revealed: [state, battle].
func _joined_by_entry() -> Array:
	return _joined_in_order([2, 3])


## As _joined_by_entry, but the walk-ins happen in `order`: the Reveal still
## takes the joiners in canonical order, so only the input order changes.
func _joined_in_order(order: Array) -> Array:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var tile := P(11, 3)
	for pl: int in order:
		var from := _step(tile, 3) if pl == 2 else _step(tile, 0)  # DIRS[3] = W, DIRS[0] = E
		_walk_in(s, pl, from, tile)
	OverworldTurn.resolve(s)
	OverworldBattles.plan_arrivals(s, b)
	OverworldBattles.reinforce(s, b)
	return [s, b]


## Each player's squads' positions, sorted, without the squad IDs (which follow
## the creation order): the placement a walk-in order must not change.
func _placements(b: OverworldBattle) -> Dictionary:
	var out := {}
	for bid: int in b.links:
		var row := b.state.squads.row_of(bid)
		var pl: int = b.state.squads.player[row]
		if not out.has(pl):
			out[pl] = []
		out[pl].append("%d,%d" % [b.state.squads.ax[row], b.state.squads.ay[row]])
	for pl in out.keys():
		out[pl].sort()
	return out


func test_joiners_from_opposite_directions_land_on_opposite_edges() -> void:
	var sj := _joined_by_entry()
	var s: OverworldState = sj[0]
	var b: OverworldBattle = sj[1]
	assert_eq(OverworldBattles.entry_dir(s, b, 2), 3, "2 entered from the west")
	assert_eq(OverworldBattles.entry_dir(s, b, 3), 0, "3 entered from the east")
	var fw := b.rules.width * Fixed.ONE
	assert_eq(b.arrivals, {}, "Reveal used the planned zones and cleared the plan")
	var a2 := _side_area(b, 2)
	var a3 := _side_area(b, 3)
	assert_true(a2[0] + a2[2] <= fw / 2, "the west joiner's zone is on the west edge")
	assert_true(a3[0] >= fw / 2, "the east joiner's zone is on the east edge")
	assert_eq(_side_facing(b, 2), 0, "the west zone faces east, into the field")
	assert_eq(_side_facing(b, 3), Fixed.ANGLE_HALF, "the east zone faces west")
	for bid: int in b.links:
		var row := b.state.squads.row_of(bid)
		var pl := b.state.squads.player[row]
		if pl == 2 or pl == 3:
			assert_true(_inside(_side_area(b, pl), b.state.squads.ax[row], b.state.squads.ay[row]),
				"a joiner's squad is placed inside its zone")


func test_a_side_with_no_entry_keeps_the_farthest_rule() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	_send_in(s, b, 4)  # on the battle tile, but it never stepped in
	assert_eq(OverworldBattles.entry_dir(s, b, 4), -1)
	OverworldBattles.plan_arrivals(s, b)
	assert_eq(b.arrivals[4], OverworldBattles.arrival_area(b, -1), "no entry: the farthest-from-squads rule")


func test_entry_zones_replay_to_the_same_hash() -> void:
	var first := _joined_by_entry()
	var second := _joined_by_entry()
	assert_eq((first[0] as OverworldState).state_hash(), (second[0] as OverworldState).state_hash(),
		"the overworld hashes the same on a replay")
	assert_eq((first[1] as OverworldBattle).state.state_hash(), (second[1] as OverworldBattle).state.state_hash(),
		"and so does the battle")


func test_joiner_order_does_not_change_placement() -> void:
	var ab := _joined_in_order([2, 3])
	var ba := _joined_in_order([3, 2])
	var b1: OverworldBattle = ab[1]
	var b2: OverworldBattle = ba[1]
	assert_eq(_side_area(b1, 2), _side_area(b2, 2))
	assert_eq(_side_area(b1, 3), _side_area(b2, 3))
	assert_eq(_placements(b1), _placements(b2), "each joiner's squads stand in the same places either way")

func test_two_joiners_from_one_direction_share_their_zone() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var tile := P(11, 3)
	var west := _step(tile, 3)  # DIRS[3] = W
	var ids2 := _walk_in(s, 2, west, tile)
	var ids3 := _walk_in(s, 3, west, tile)
	OverworldTurn.resolve(s)
	OverworldBattles.plan_arrivals(s, b)
	assert_eq(OverworldBattles.entry_dir(s, b, 2), 3, "2 entered from the west")
	assert_eq(OverworldBattles.entry_dir(s, b, 3), 3, "3 entered from the west too")
	assert_eq(b.arrivals[2], b.arrivals[3], "the same direction gives the same zone")
	OverworldBattles.reinforce(s, b)
	assert_eq(_side_area(b, 2), _side_area(b, 3), "both sides take the shared zone")
	# A commander's third squad is a spare: it joins only when placed (see
	# test_a_placed_reinforcement_spawns_where_placed), so check the first two.
	for id: int in ids2.slice(0, 2) + ids3.slice(0, 2):
		var bid := _bid_of(b, id)
		assert_gt(bid, -1, "the squad was placed")
		var row := b.state.squads.row_of(bid)
		var pl: int = b.state.squads.player[row]
		assert_true(_inside(_side_area(b, pl), b.state.squads.ax[row], b.state.squads.ay[row]),
			"a squad sits inside its own side's zone")
	assert_eq(b.arrivals, {}, "used up")


# --- Flank reserves and forward deployment (sw-2080.3) ------------------------


func test_a_reserve_may_use_its_flank_only_from_the_set_turn() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	b.rules.flank_reserve_turn = 2
	var a := Commanders.at(s, P(11, 3))[0]
	var spare: int = OverworldArmies.of(s, a)[2]
	assert_eq(b.state.turn, 0, "planning turn 1")
	assert_true(OverworldBattles.flank_area(b, 1).is_empty(), "closed before the set turn")
	assert_false(OverworldBattles.arrival_area_of(s, b, 1).has("flank"))
	# Turn 1 resolves: planning turn 2 opens the flank.
	b.state.turn = 1
	var fl := OverworldBattles.flank_area(b, 1)
	assert_false(fl.is_empty(), "open from the set turn")
	assert_eq(OverworldBattles.arrival_area_of(s, b, 1)["flank"], fl)
	var r := _side_area(b, 1)
	var place := {"x": fl[0] + fl[2] / 2, "y": fl[1] + fl[3] / 2, "facing": 4096}
	assert_false(_inside(r, place["x"], place["y"]), "the flank lies outside the side's own area")
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, place), "")
	b.state.turn = 0
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, place), "outside the arrival area", "refused on turn 1")
	b.state.turn = 1
	# Sent in planning of turn 2, it lands on the flank at that turn's Reveal.
	assert_eq(OverworldOrders.reinforce(s, 1, a, spare, 2), "")
	b.places[spare] = place
	OverworldBattles.reinforce(s, b)
	var row := b.state.squads.row_of(_bid_of(b, spare))
	assert_true(_inside(fl, b.state.squads.ax[row], b.state.squads.ay[row]), "arrived on its flank")
	assert_eq(b.state.squads.facing[row], 4096)


func test_flank_is_off_when_the_ruleset_leaves_it_unset() -> void:
	var sb := _battle()
	var b: OverworldBattle = sb[1]
	b.rules.flank_reserve_turn = 0
	b.state.turn = 9
	assert_true(OverworldBattles.flank_area(b, 1).is_empty())


func test_a_forward_squad_arrives_ahead_of_the_area_and_a_normal_one_does_not() -> void:
	var sb := _battle()
	var s: OverworldState = sb[0]
	var b: OverworldBattle = sb[1]
	var a := Commanders.at(s, P(11, 3))[0]
	var spare: int = OverworldArmies.of(s, a)[2]
	var st := b.rules.squad_index(s.rules.squad_ids[s.squads.get_value(spare, &"tmpl")])
	var area := OverworldBattles.arrival_area_of(s, b, 1)
	var r: PackedInt64Array = area["deploy"]
	var wide := BattleDeploy.forward(b.rules, r, int(area["facing"]), 20 * Fixed.ONE)
	# A point 10 m into the forward reach, outside the side's own area.
	var x := r[0] + r[2] / 2
	var y := r[1] + r[3] / 2
	if wide[0] < r[0]:
		x = r[0] - 10 * Fixed.ONE
	elif wide[2] > r[2]:
		x = r[0] + r[2] + 10 * Fixed.ONE
	elif wide[1] < r[1]:
		y = r[1] - 10 * Fixed.ONE
	else:
		y = r[1] + r[3] + 10 * Fixed.ONE
	var place := {"x": x, "y": y, "facing": 0}
	assert_false(_inside(r, x, y))
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, place), "outside the arrival area", "a normal squad")
	b.rules.sq_deploy_forward[st] = 20 * Fixed.ONE
	assert_eq(OverworldBattles.place_error(s, b, 1, spare, place), "", "a forward squad")
	assert_eq(OverworldOrders.reinforce(s, 1, a, spare, 2), "")
	b.places[spare] = place
	OverworldBattles.reinforce(s, b)
	var row := b.state.squads.row_of(_bid_of(b, spare))
	assert_false(_inside(r, b.state.squads.ax[row], b.state.squads.ay[row]), "spawned ahead of the area")
	assert_true(_inside(wide, b.state.squads.ax[row], b.state.squads.ay[row]))
