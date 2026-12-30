extends GutTest
## The arena workshop scenarios and their probe kinds (sw-l1su.42, .44, .45,
## .48, .19): the run-wide `events` and `refusals` probes, the `pool` probe, and
## the Planning timeout default the workshop run applies at each turn's start.
## The scenarios themselves run (and must pass) in test_workshop_scenarios.gd;
## here each one is pinned to the fact it checks, so a scenario that quietly
## stops measuring anything fails.

const SCENARIOS: Array[String] = [
	"arena_bench_annihilation", "arena_switch_refusals", "arena_switch_void", "arena_switch_no_bench",
	"arena_mutual_faint", "arena_double_faint", "arena_energy_regen", "arena_loadout_jab",
]


func _run(id: String, variant: String = WorkshopScenario.BASE) -> WorkshopRun:
	var run := WorkshopRun.execute(WorkshopScenario.find(id), variant)
	assert_true(run.is_ok(), "; ".join(run.errors))
	return run


func test_every_arena_workshop_scenario_gates_and_passes() -> void:
	for id in SCENARIOS:
		var sc := WorkshopScenario.find(id)
		assert_true(sc.is_valid(), "%s: %s" % [id, "; ".join(sc.errors)])
		assert_eq(sc.component, "arena", id)
		assert_eq(sc.status, "gate", "%s is a gate" % id)
		assert_gt(sc.probes.size(), 0, "%s has probes" % id)
		var rep := WorkshopReport.run(sc)
		assert_eq(rep["result"], "pass", "%s:\n%s" % [id, "\n".join(WorkshopReport.text(rep))])


func test_bench_annihilation_keeps_the_battle_and_forces_a_default_switch() -> void:
	var run := _run("arena_bench_annihilation")
	assert_false(run.state.is_over(), "a faint with a bench is not annihilation (A3)")
	assert_eq(run.forced_defaults.size(), 1, "the timeout default filled the one forced slot")
	assert_eq(run.forced_defaults[0]["in"], "bench")
	assert_eq(run.forced_defaults[0]["turn"], 2)


func test_defaults_fill_two_slots_with_different_creatures_and_skip_refused_choices() -> void:
	var base := _run("arena_double_faint")
	assert_eq(base.forced_defaults.map(func(d: Dictionary) -> String: return d["in"]), ["bench1", "bench2"])
	assert_eq(base.refusals.size(), 0)
	var twice := _run("arena_double_faint", "same_twice")
	assert_eq(twice.refusals.size(), 1, "the second command for the same creature is refused")
	assert_string_contains(twice.refusals[0]["reason"], "already sent")
	assert_eq(twice.forced_defaults.size(), 1, "the default fills only slot 2")
	assert_eq(twice.forced_defaults[0]["slot"], 2)
	assert_eq(twice.forced_defaults[0]["in"], "bench2")


func test_refusals_carry_turn_player_and_reason() -> void:
	var run := _run("arena_switch_refusals")
	var reasons := run.refusals.map(func(r: Dictionary) -> String: return "t%d p%d %s" % [r["turn"], r["player"], r["reason"]])
	assert_eq(reasons.size(), 3, str(reasons))
	assert_true(reasons[0].begins_with("t3 p2") and "locked: switched in last turn" in reasons[0], str(reasons))
	assert_true("already on field" in reasons[1], str(reasons))
	assert_true(reasons[2].begins_with("t4 p2") and "second switch" in reasons[2], str(reasons))


func test_a_probe_that_would_fail_does_fail() -> void:
	# The scenario's own refusal count, claimed wrongly: the probe must say so.
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sim/workshop/arena_switch_no_bench.json"))
	d["probes"][0]["refusals"] = 2
	var rep := WorkshopReport.run(WorkshopScenario.from_dict(d))
	assert_eq(rep["result"], "fail")


func test_new_probe_kinds_validate_their_fields() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sim/workshop/arena_switch_no_bench.json"))
	d["probes"] = [{"id": "e", "over": "t1", "events": 0}]
	assert_false(WorkshopScenario.from_dict(d).is_valid(), "events needs the event type")
	d["probes"] = [{"id": "p", "at": "t1:0.1s", "pool": 6, "pool_id": "arena_energy"}]
	assert_false(WorkshopScenario.from_dict(d).is_valid(), "pool needs a player or a squad")
	d["probes"] = [{"id": "p", "at": "t1:0.1s", "pool": 6, "player": 1}]
	assert_false(WorkshopScenario.from_dict(d).is_valid(), "pool needs the pool's ID")


func test_the_pool_probe_reads_energy_and_names_a_missing_pool() -> void:
	var run := _run("arena_energy_regen")
	var p := {"kind": "pool", "at": {"turn": 2, "tick": 0}, "pool_id": "arena_energy", "player": 1, "squad": ""}
	assert_eq(WorkshopProbes.measure(run, p)["value"], 9000, "6 plus the turn-2 gain of 3")
	p["pool_id"] = "stamina"
	assert_null(WorkshopProbes.measure(run, p)["value"], "a SIMPL pool is not a registry pool")
	assert_ne(WorkshopProbes.measure(run, p)["error"], "")
