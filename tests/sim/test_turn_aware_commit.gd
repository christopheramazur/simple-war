extends GutTest
## sw-v6e2 (turn-aware commit): in a guard battle with the turns running out
## and the guard ahead on the primary score, the attacking side presses -
## every squad attacks, the hurt leader included - instead of alternating
## fall back and hold until the turn limit hands the hex to the guard.
## Earlier turns, a leading side, player-versus-player battles and a larger
## commit_turns setting keep the cautious behaviour.

func _mask() -> SimCriteria.Mask:
	return SimCriteria.Mask.new(ProfileController.default_mask())


func _sq(id: int, player: int, x: int, template: String, hp_max: int = 100, hp_lost: int = 0) -> Dictionary:
	return {"id": id, "player": player, "template": template, "x": Fixed.from_int(x), "y": Fixed.from_int(10),
		"alive": 1, "destroyed": false, "withdrawn": false, "hp_max": hp_max, "hp_lost": hp_lost, "order": "hold"}


## A guard battle near its end: player 1 (a hurt leader squad and an escort)
## against a strong guard (player 30, NEUTRAL) that leads on influence.
func _guard_obs(turn: int, my_influence: int = 0) -> Dictionary:
	return {"player": 1, "turn": turn, "turn_limit": 8,
		"scores": {1: {"influence": my_influence, "value": 10}, 30: {"influence": 5, "value": 20}},
		"squads": [_sq(1, 1, 10, "rifle_squad", 100, 90), _sq(2, 1, 12, "walker"), _sq(9, 30, 40, "guard", 500)],
		"zones": []}


func _orders(ub: UtilityBattle, obs: Dictionary) -> Dictionary:
	var by := {}
	for o: Dictionary in ub.orders(obs):
		by[int(o["squad"])] = o
	return by


func _attacking(ub: UtilityBattle) -> UtilityBattle:
	ub.leaders = {1: true}
	return ub


func test_a_trailing_attacker_presses_when_the_turns_run_out() -> void:
	var ub := _attacking(UtilityBattle.new(1, _mask()))
	var by := _orders(ub, _guard_obs(7))  # two turns left, guard ahead
	assert_eq(by[1]["type"], "attack_move", "the hurt leader squad presses instead of falling back")
	assert_eq(by[1]["x"], Fixed.from_int(40), "it presses on the guard")
	assert_eq(by[2]["type"], "attack_move", "the escort presses too")


func test_the_battle_earlier_keeps_its_cautious_orders() -> void:
	var ub := _attacking(UtilityBattle.new(1, _mask()))
	var by := _orders(ub, _guard_obs(2))  # six turns left: no press
	assert_eq(by[1]["type"], "fall_back", "the hurt leader falls back while there is time")
	assert_eq(by[2]["type"], "hold", "the escort does not throw itself at the stronger guard")


func test_a_side_in_leading_does_not_press() -> void:
	var ub := _attacking(UtilityBattle.new(1, _mask()))
	var by := _orders(ub, _guard_obs(8, 6))  # last turn, but ahead on influence
	assert_eq(by[1]["type"], "fall_back", "a leading side keeps what it has")


func test_a_player_versus_player_battle_never_presses() -> void:
	var obs := _guard_obs(8)
	obs["scores"] = {1: {"influence": 0, "value": 10}, 2: {"influence": 5, "value": 20}}
	obs["squads"][2]["player"] = 2
	var ub := _attacking(UtilityBattle.new(1, _mask()))
	var by := _orders(ub, obs)
	assert_eq(by[1]["type"], "fall_back", "with no guard side there is no turn-limit hex to press for")


func test_commit_turns_is_tunable() -> void:
	var ub := _attacking(UtilityBattle.new(1, _mask(), {"commit_turns": 1}))
	assert_eq(ub.commit_turns, 1)
	var by := _orders(ub, _guard_obs(7))  # two turns left: more than commit_turns
	assert_eq(by[1]["type"], "fall_back", "with commit_turns 1 the side still waits at seven turns")
	by = _orders(ub, _guard_obs(8))  # one turn left
	assert_eq(by[1]["type"], "attack_move", "and presses on the last one")