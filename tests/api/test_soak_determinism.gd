extends GutTest
## The stranded soak repeats from its seed (sw-5f5u). Its AIs run with the
## think-time limit off (ProfileController.enforce_think_limit): that limit
## reads the wall clock, so with it on, a loaded machine forfeits different
## AIs at different turns and the same seed gives a different game.

const MAP := "skirmish_great_cross"
const PROFILE := "profile_utility"
const TURNS := 4


## Plays `turns` overworld turns of MAP on `seed_value` as the soak does, and
## returns the state hash and each AI's fault.
func _play(seed_value: int, turns: int) -> Dictionary:
	var s := MatchDriver.play_session(MAP, seed_value)
	var controllers := MatchDriver.opponents(s, 0, PROFILE, seed_value)
	for p: int in controllers:
		(controllers[p] as ProfileController).enforce_think_limit = false
	for turn in range(turns):
		HeadlessOverworld.play(s, controllers, turn + 1)
	var faults := {}
	for p: int in controllers:
		faults[p] = (controllers[p] as ProfileController).fault
	return {"hash": s.state_hash_hex(), "faults": faults}


func test_two_runs_of_a_seed_give_the_same_state() -> void:
	var first := _play(1, TURNS)
	var second := _play(1, TURNS)
	assert_eq(first["hash"], second["hash"], "the same seed should replay to the same state")
	assert_eq(first["faults"], second["faults"])


func test_the_hash_depends_on_the_seed() -> void:
	# Guards the comparison above against a hash that never changes.
	assert_ne(_play(1, TURNS)["hash"], _play(2, TURNS)["hash"])


func test_an_overrun_forfeits_only_while_the_limit_is_enforced() -> void:
	var c := ProfileController.new(1, {}, 1)
	c.think_ms = 0
	c.enforce_think_limit = false
	c._timed(_slow_decision, 1)
	assert_eq(c.fault, "", "with the limit off, an overrun is recorded but does not forfeit")
	assert_gt(c.max_think_us, 0, "the slowest decision is still measured")
	c.enforce_think_limit = true
	c._timed(_slow_decision, 2)
	assert_eq(c.fault, "think_time")


## A decision that takes a few milliseconds of wall-clock time.
func _slow_decision() -> Variant:
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < 3000:
		pass
	return []
