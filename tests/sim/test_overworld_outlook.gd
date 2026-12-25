extends GutTest
## What a planned route will take (OverworldOutlook), from what its player
## knows; checked rule by rule, then against what games really did.

const Bed := preload("res://tests/support/overworld_bed.gd")

static var _rules: OverworldRules


func _s() -> OverworldState:
	if _rules == null:
		_rules = Bed.rules({"field_commander": {"claim": 1, "sight": 4, "survey": 4}, "hex_mine": {"landmark": true}})
	return Bed.state(_rules)


## Everyone looks around, as at the start of a turn.
func _look(s: OverworldState) -> void:
	OverworldVision.update(s)


func test_a_route_takes_what_stands_on_it_and_beside_it() -> void:
	var s := _s()
	var on := Bed.feature(s, "hex_mine", 6, 5)
	var beside := Bed.feature(s, "hex_mine", 6, 6)
	Bed.feature(s, "hex_mine", 7, 8)
	var a := Bed.commander(s, 1, 4, 5)
	_look(s)
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(5, 5), Vector2i(6, 5)])), {on: true, beside: true})
	assert_eq(OverworldOutlook.takes(s, 1, a, PackedInt64Array()), {}, "standing still: nothing next to it")


func test_an_enemys_site_only_by_entering_it() -> void:
	var s := _s()
	var theirs := Bed.feature(s, "hex_mine", 6, 5, 2)
	var mine := Bed.feature(s, "hex_mine", 5, 6, 1)
	var a := Bed.commander(s, 1, 4, 5)
	_look(s)
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(5, 5)])), {}, "beside it, and beside one's own")
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(5, 5), Vector2i(6, 5)])), {theirs: true})
	assert_false(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(5, 6)])).has(mine))


func test_a_site_made_out_from_afar_is_a_maybe_unless_entered() -> void:
	var s := _s()
	var far := Bed.feature(s, "hex_mine", 10, 5)
	var a := Bed.commander(s, 1, 4, 5)
	_look(s)
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(9, 5)])), {far: false}, "somebody may hold it")
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(9, 5), Vector2i(10, 5)])), {far: true}, "whoever holds it")


func test_what_the_player_does_not_know_is_not_told() -> void:
	var s := _s()
	Bed.feature(s, "hex_mine", 14, 5)
	var a := Bed.commander(s, 1, 4, 5)
	_look(s)
	assert_eq(OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(13, 5)])), {})


func test_hostile_squads_and_commanders_in_sight_count() -> void:
	var s := _s()
	var held := Bed.feature(s, "hex_mine", 5, 6)
	var near := Bed.feature(s, "hex_mine", 7, 4)
	var a := Bed.commander(s, 1, 4, 5)
	Bed.commander(s, 2, 8, 4)
	_look(s)
	var got := OverworldOutlook.takes(s, 1, a, Bed.route([Vector2i(5, 5), Vector2i(6, 5)]))
	assert_eq(got, {held: true, near: false}, "their commander is as close to the second")
	assert_eq(OverworldOutlook.takes(s, 2, a, Bed.route([Vector2i(5, 5)])), {}, "nobody asks about another's commander")


## Plays AI games and compares what each planned route was said to take with
## what was taken. A sure take may still fail to a force the player did not
## see, and a turn may take what it only learnt of on the way; both are rare.
func test_games_do_what_was_foretold() -> void:
	var told := 0
	var came := 0
	var took := 0
	var untold := 0
	for seed_value: int in [3, 4, 5, 6]:
		var x := MatchDriver.play_session("skirmish_seeded", seed_value)
		x.want_telegraphs = false
		var seats := MatchDriver.opponents(x, -1, "profile_utility", seed_value)
		for turn in 12:
			for p in x.players():
				HeadlessOverworld.plan_for(x, p, seats[p])
			var plan := {}  # player -> feature ID -> sure
			var known := {}  # player -> feature ID -> true
			var c := x.state.commanders
			for row in c.count():
				var cid := c.id_at(row)
				var p := c.player[row]
				(plan.get_or_add(p, {}) as Dictionary).merge(OverworldOutlook.takes(x.state, p, cid,
					x.state.routes.get(cid, PackedInt64Array())), true)
			for p in x.players():
				known[p] = _known(x.state, p)
			_resolve(x)
			var got := {}
			for e in x.last_events:
				if e.type == &"feature_captured" or e.type == &"cache_picked":
					got[int(e.data["feature"])] = int(e.data["player"])
			for p: int in plan:
				for fid: int in plan[p]:
					if plan[p][fid]:
						told += 1
						came += int(int(got.get(fid, 0)) == p)
			for fid: int in got:
				var p: int = got[fid]
				if (known.get(p, {}) as Dictionary).has(fid):
					took += 1
					untold += int(not (plan.get(p, {}) as Dictionary).has(fid))
	gut.p("foretold %d, came true %d; taken from known ground %d, not foretold %d" % [told, came, took, untold])
	assert_gt(told, 10, "the games had something to take")
	assert_gt(float(came) / told, 0.85)
	assert_lt(float(untold) / maxi(took, 1), 0.15)


func _known(s: OverworldState, player: int) -> Dictionary:
	var out := {}
	var mask := OverworldVision.sight(s, player)
	for p in s.rules.plot_count():
		var e := OverworldVision.known_entry(s, player, p, mask)
		for i in range(1, e.size(), 3):
			out[e[i]] = true
	return out


## Plays the planned turn out and opens the next one's planning.
func _resolve(x: OverworldSession) -> void:
	var n := x.turns_resolved()
	for i in 6:
		if x.turns_resolved() > n and x.clock.phase == PulseClock.Phase.PLANNING:
			return
		for p in x.players():
			x.ready(p)
