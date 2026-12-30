extends GutTest
## Workshop autoplay seats (sw-l1su.126, ArenaWorkshop): an arena scenario's
## seat played by a controller profile's handler, and the Aggressive trait
## gate that needs it (arena 03 §7.1).

const GATE := "res://data/sim/workshop/arena_aggressive_first_strike.json"


func _gate_dict() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(GATE))


func _errors_of(d: Dictionary) -> String:
	var sc := WorkshopScenario.from_dict(d)
	if not sc.is_valid():
		return "; ".join(sc.errors)
	return "; ".join(WorkshopRun.execute(sc).errors)


func test_aggressive_first_strike_gate_passes() -> void:
	var rep := WorkshopReport.run(WorkshopScenario.load_file(GATE))
	assert_eq(rep["result"], "pass", "\n".join(WorkshopReport.text(rep, true)))
	assert_eq((rep["compare"] as Array).size(), 1)
	assert_eq(rep["compare"][0]["result"], "pass")
	var hashes := {}
	for v: Dictionary in rep["variants"]:
		hashes[v["name"]] = v["hash"]
		assert_eq(v["turns_run"], 2, "%s plays both turns" % v["name"])
	assert_ne(hashes["base"], hashes["aggressive"], "the trait changes the battle")


func test_autoplay_runs_are_deterministic() -> void:
	var sc := WorkshopScenario.load_file(GATE)
	var a := WorkshopRun.execute(sc, "aggressive")
	var b := WorkshopRun.execute(sc, "aggressive")
	assert_true(a.is_ok(), "; ".join(a.errors))
	assert_eq(a.final_hash, b.final_hash)
	assert_eq(Array(a.turn_hashes), Array(b.turn_hashes))


func test_autoplay_seat_issues_its_own_orders() -> void:
	# Without the autoplay seat player 2 has no orders and deals no damage.
	var d := _gate_dict()
	d.erase("autoplay")
	(d["variants"] as Dictionary).erase("aggressive")
	d.erase("compare")
	d["status"] = "pending"
	var idle := WorkshopRun.execute(WorkshopScenario.from_dict(d))
	var played := WorkshopRun.execute(WorkshopScenario.load_file(GATE))
	assert_true(idle.is_ok() and played.is_ok())
	assert_ne(idle.final_hash, played.final_hash)


func test_autoplay_needs_an_arena_component() -> void:
	var d := _gate_dict()
	d["component"] = "battle"
	assert_string_contains(_errors_of(d), "only arena scenarios")


func test_autoplay_needs_the_arena_keys() -> void:
	var d := _gate_dict()
	d["squads"][1]["key"] = "tank"
	assert_string_contains(_errors_of(d), "'p1_1' here")


func test_autoplay_player_must_be_one_or_two() -> void:
	var d := _gate_dict()
	d["autoplay"] = {"3": "arena_handler"}
	assert_string_contains(_errors_of(d), "must be player 1 or 2")


func test_autoplay_profile_must_exist() -> void:
	var d := _gate_dict()
	d["autoplay"] = {"2": "no_such_profile"}
	assert_string_contains(_errors_of(d), "is not a controller_profile")


func test_script_cannot_order_an_autoplay_seat() -> void:
	var d := _gate_dict()
	d["autoplay"] = {"1": "arena_handler"}
	assert_string_contains(_errors_of(d), "is on autoplay")


func test_timed_entries_do_not_run_with_autoplay() -> void:
	var d := _gate_dict()
	d["script"] = {"1@0.5s": d["script"]["1"]}
	assert_string_contains(_errors_of(d), "timed entries")
