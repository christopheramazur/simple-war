extends GutTest
## sw-tho3.21: a match log that reaches a battle. Both sides march their
## commanders at the nearest enemy commander (a scripted route, not the AI),
## so the recording contains battles. The match source must replay it
## hash-checked, leave the log untouched, and give the same answer twice.
## The capture of that battle (CaptureJob on a match source) finds its
## stages, gives each viewer its own fog, and is the same on every run.

const MAX_TURNS: int = 40
## Turns played on after the first battle appears: a battle is only in the
## record once it has run turns (it starts with no turn of its own).
const AFTER_BATTLE: int = 6


## Routes every commander toward the nearest hostile commander, for each player,
## and orders the squads of any battle.
func _march(s: OverworldSession) -> void:
	var st := s.state
	for p: int in s.players():
		for row in st.commanders.count():
			if st.commanders.player[row] != p:
				continue
			var cid := st.commanders.id_at(row)
			var here := st.commanders.plot[row]
			var best := -1
			var best_d := 1 << 30
			for other in st.commanders.count():
				if st.commanders.player[other] == p:
					continue
				var target := st.commanders.plot[other]
				var d := absi(target - here)
				if d < best_d:
					best_d = d
					best = target
			if best < 0:
				continue
			var route := s.path(p, cid, best)
			if not route.is_empty():
				s.set_route(p, cid, route)
	# Battles: each side gives its squads the zone controller's orders (a
	# battle with no orders holds still and never makes contact).
	for eid: int in s.battles.keys():
		for p: int in s.players():
			s.submit_battle_orders(p, eid, ZoneController.new(p).orders(s.observe_battle(p, eid)))


## Plays a scripted march until a battle starts and has run for AFTER_BATTLE
## turns (or MAX_TURNS), stopping at a turn boundary (PLANNING). Returns [log
## folder, session, first turn with a battle (0 if none), the battle state IDs
## seen (battles end and leave the session)].
## The stop matters for the session-level hash (sw-teab): REVEAL applies the
## reinforcements and orders to live battles at the start of a turn, after the
## turn's hash is recorded, so a session stopped in REACTION hashes differently
## from the replay (which ends at the boundary) although every turn hash agrees.
func _record() -> Array:
	var w := MainMenu.skirmish_room("profile_utility", "skirmish_mirror", 5)
	add_child_autofree(w)
	assert_not_null(w.match_log)
	var first := 0
	var seen := []
	for i in MAX_TURNS:
		_march(w.driver.session)
		w.end_turn_requested.emit()
		for b: OverworldBattle in w.driver.session.battles.values():
			if not seen.has(b.state.id):
				seen.append(b.state.id)
		if first == 0 and not w.driver.session.battles.is_empty():
			first = i + 1
		if first > 0 and i + 1 >= first + AFTER_BATTLE and w.driver.session.phase_name() == "PLANNING":
			break
	return [w.match_log.dir, w.driver.session, first, seen]


func test_a_scripted_march_reaches_a_battle() -> void:
	var made := _record()
	assert_gt(int(made[2]), 0, "no battle in %d turns" % MAX_TURNS)
	assert_false((made[3] as Array).is_empty(), "a battle was fought")


func test_the_battle_match_replays_hash_checked_and_log_is_untouched() -> void:
	var made := _record()
	var dir: String = made[0]
	var played: OverworldSession = made[1]
	var bytes := FileAccess.get_file_as_bytes(dir + "/match.sav")
	var r := MatchReplay.open(dir)
	assert_not_null(r, MatchReplay.last_error)
	assert_eq(r.turns(), played.turns_resolved())
	var seen_battle := false
	for i in r.turns():
		assert_true(r.step())
		assert_eq(r.session.turn_hashes[i], played.turn_hashes[i], "turn %d hash" % (i + 1))
		if not r.session.battles.is_empty():
			seen_battle = true
	assert_eq(r.diverged_turn, -1)
	assert_eq(r.session.state_hash_hex(), played.state_hash_hex(), "the session hash at the turn boundary")
	assert_true(seen_battle, "the replay shows the battle")
	assert_eq(FileAccess.get_file_as_bytes(dir + "/match.sav"), bytes, "the match log is untouched")


func test_the_same_march_gives_the_same_match() -> void:
	var a := _record()
	var b := _record()
	assert_eq(int(a[2]), int(b[2]), "first battle turn")
	var pa: OverworldSession = a[1]
	var pb: OverworldSession = b[1]
	assert_eq(pa.turn_hashes, pb.turn_hashes)
	assert_eq(pa.state.state_hash_hex(), pb.state.state_hash_hex())


func test_capture_of_the_battle_match_finds_its_stages() -> void:
	var made := _record()
	var dir: String = made[0]
	var played: OverworldSession = made[1]
	var job := CaptureJob.prepare({"kind": "match", "path": dir}, {"views": ["omniscient", 1, 2], "forms": ["still"], "kinds": ["game"]})
	assert_true(job.is_ok(), str(job.errors))
	assert_true((made[3] as Array).has(job.battle), "the capture picks a battle of the match (%d)" % job.battle)
	assert_eq(Array(job.turn_hashes), Array(played.turn_hashes), "the capture replays the recorded match")
	assert_eq(job.state_hash, played.state_hash_hex(), "the capture replays the recorded match")
	assert_true(job.stages.has("deploy") and job.stages.has("contact") and job.stages.has("end"), str(job.missing))
	assert_eq(job.stages["deploy"], {"turn": 1, "frame": 0, "tick": 0})
	for n in CaptureStages.ORDER:
		assert_true(job.stages.has(n) != job.missing.has(n), n)
	assert_false(job.shots.is_empty(), "the battle has shots")


func test_capture_fog_hides_enemy_orders_from_each_viewer() -> void:
	var made := _record()
	var job := CaptureJob.prepare({"kind": "match", "path": made[0]}, {"views": [1, 2], "forms": ["still"], "kinds": ["game"]})
	assert_true(job.is_ok(), str(job.errors))
	var checked := 0
	for shot: Dictionary in job.shots:
		var viewer := Perspective.parse(shot["view"]).player
		assert_true(viewer == 1 or viewer == 2)
		for fr: Dictionary in job.shot_truth(shot)["frames"]:
			var probe: Dictionary = fr["probe"]
			assert_eq(probe["viewer"], shot["view"])
			for sq: Dictionary in probe["squads"]:
				assert_eq(sq.has("order"), sq["player"] == viewer, "%s: squad %d order" % [shot["id"], sq["id"]])
				checked += 1
	assert_true(checked > 0, "some squads were checked")


func test_capture_of_the_battle_match_is_deterministic_and_reads_only() -> void:
	var made := _record()
	var dir: String = made[0]
	var bytes := FileAccess.get_file_as_bytes(dir + "/match.sav")
	var opts := {"views": ["omniscient", 1], "forms": ["still"], "kinds": ["game"]}
	var a := CaptureJob.prepare({"kind": "match", "path": dir}, opts)
	var b := CaptureJob.prepare({"kind": "match", "path": dir}, opts)
	assert_true(a.is_ok() and b.is_ok(), str(a.errors) + str(b.errors))
	assert_eq(CaptureJob.to_json(a.manifest()), CaptureJob.to_json(b.manifest()))
	assert_eq(a.shots.size(), b.shots.size())
	for i in a.shots.size():
		assert_eq(CaptureJob.to_json(a.shot_truth(a.shots[i])), CaptureJob.to_json(b.shot_truth(b.shots[i])), a.shots[i]["id"])
	assert_eq(FileAccess.get_file_as_bytes(dir + "/match.sav"), bytes, "the match log is untouched by the capture")
