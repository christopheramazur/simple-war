extends GutTest
## Headless replay auditor (sw-5x6.4, GDD 04 §4.6): re-simulates a recorded
## match and checks a submitted claim against it.


## Plays a short skirmish with the match log on. Returns the log folder.
func _record(turns: int = 3) -> String:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 5)
	add_child_autofree(w)
	assert_not_null(w.match_log)
	var cid := -1
	for c: Dictionary in w.driver.session.observe(1)["commanders"]:
		if c["player"] == 1:
			cid = c["id"]
	w.contexts.select_commander(cid)
	var reach: Dictionary = w.driver.session.reach(1, cid)["reach"]
	assert_eq(w.route_to(reach.keys()[reach.size() - 1]), "")
	for i in turns:
		w.end_turn_requested.emit()
	return w.match_log.dir


func test_a_clean_recording_audits_ok_and_matches_its_claim() -> void:
	var folder := _record()
	var report := ReplayAuditor.audit(folder)
	assert_true(report["ok"], report["reason"])
	assert_eq(report["turns"], 3)
	assert_eq(report["seed"], 5)
	assert_eq(report["diverged_turn"], -1)
	assert_ne(report["data_hash"], "")
	var claim := {"turns": 3, "seed": 5, "data_hash": report["data_hash"]}
	assert_eq(ReplayAuditor.check_claim(claim, report), "")


func test_a_claim_that_disagrees_with_the_replay_is_named() -> void:
	var report := ReplayAuditor.audit(_record())
	assert_string_contains(ReplayAuditor.check_claim({"turns": 4, "seed": 5, "data_hash": report["data_hash"]}, report), "turns differ")
	assert_string_contains(ReplayAuditor.check_claim({"turns": 3, "seed": 6, "data_hash": report["data_hash"]}, report), "seed differs")
	assert_string_contains(ReplayAuditor.check_claim({"turns": 3, "seed": 5, "data_hash": "x"}, report), "data_hash differs")
	var bad := report.duplicate()
	bad["ok"] = false
	bad["reason"] = "turn 2 did not reproduce its recorded hash"
	assert_string_contains(ReplayAuditor.check_claim({"turns": 3, "seed": 5}, bad), "replay failed")


func test_a_tampered_turn_hash_is_caught_at_that_turn() -> void:
	var folder := _record()
	var path := folder + "/match.sav"
	var data: Variant = OverworldSession._decode(FileAccess.get_file_as_bytes(path))
	assert_typeof(data, TYPE_DICTIONARY)
	data["hashes"][1] = "0000tampered"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(var_to_bytes(data).compress(FileAccess.COMPRESSION_GZIP))
	f.close()
	var report := ReplayAuditor.audit(folder)
	assert_false(report["ok"])
	assert_eq(report["diverged_turn"], 2)
	assert_string_contains(report["reason"], "turn 2 did not reproduce")


func test_an_unopenable_folder_is_reported_not_passed() -> void:
	var report := ReplayAuditor.audit("user://no_such_match_for_audit")
	assert_false(report["ok"])
	assert_string_contains(report["reason"], "unopenable")
	assert_string_contains(ReplayAuditor.check_claim({"turns": 1}, report), "replay failed")


func test_sampling_is_deterministic_and_respects_the_rate() -> void:
	assert_false(ReplayAuditor.sampled("m1", 0))
	assert_true(ReplayAuditor.sampled("m1", 1000))
	assert_eq(ReplayAuditor.sampled("match-42", 300), ReplayAuditor.sampled("match-42", 300))
	var picked := 0
	for i in 1000:
		if ReplayAuditor.sampled("match-%d" % i, 500):
			picked += 1
	assert_between(picked, 400, 600, "about half of 1000 ids at 500 per mille")
