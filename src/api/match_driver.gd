class_name MatchDriver
extends RefCounted
## Runs one match for a human seat (GDD 04 §4.1, O1Q3, sw-ll4.8): makes the
## session, seats the AI opponents, ends turns and keeps the match log. The
## war room draws and takes input; this drives. It uses only the Game API
## (OverworldSession), so anything else that hosts a match (a test, a
## dedicated server, another UI) can use it the same way.

var session: OverworldSession
## The human's player number.
var human: int = 1
## AI opponents: player -> controller (HeadlessOverworld.plan_for/react_for).
var ai: Dictionary = {}
## Written each resolved turn if set.
var match_log: MatchLog
## "turn:phase" the AI last acted in, so it acts once per phase.
var _ai_step: String = ""
## What is being played: {"map", "seed", "profile", "difficulty", "human"}.
## Saved with the game so it can be loaded, or played again.
var meta: Dictionary = {}
## Tallies for the results screen, from every resolved turn's events:
## {"turns", "battles", "players": {player: {"squads_lost",
## "commanders_lost", "features_taken"}}}.
var stats: Dictionary = {"turns": 0, "battles": 0, "players": {}}
## Save to the "autosave" slot after every resolved turn.
var autosave: bool = false

## Where saved games are kept (tests point this elsewhere).
static var save_dir: String = "user://saves"
const SAVE_VERSION: int = 1
const AUTOSAVE := "autosave"
## Every save file starts with this, so other files are never decoded.
const MAGIC := "SIMPLEWAR-SAVE\n"
## Why the last save_game / load_game failed ("" on success).
static var last_error: String = ""


func _init(of_session: OverworldSession, human_player: int = 1) -> void:
	session = of_session
	human = human_player


## The client handle (GameClient) a UI plays `player` through: the war room
## reads and orders only through it (GDD 04 §4.5).
func client(player: int) -> GameClient:
	return GameClient.new(session, player)


## Drives the match a replay is showing (MatchReplay.seek may replace its
## session); the tallies start again.
func follow(replay: MatchReplay) -> void:
	session = replay.session
	stats = {"turns": 0, "battles": 0, "players": {}}


## Adds the last resolved turn's events to the tallies (a replay step).
func tally_last() -> void:
	tally(session.last_events)


## Starts a match log of this match (MatchLog.start), or null.
func start_log(info: Dictionary) -> MatchLog:
	match_log = MatchLog.start(session, info)
	return match_log


## A demo: test_vale with player 1 fighting the bandit camp and player 2's
## commander at once (the war room's F6 view, its mock and benchmarks).
static func demo_session(clock_config: ClockConfig = null) -> OverworldSession:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := OverworldSession.create(l.templates, l.data_hash, "test_vale", 7, clock_config)
	var w := s.rules.width
	var a := Commanders.spawn(s.state, 1, "field_commander", Hex.plot(12, 4, w))
	s.set_route(1, a, PackedInt64Array([Hex.plot(11, 3, w)]))
	var b := Commanders.spawn(s.state, 1, "field_commander", Hex.plot(5, 5, w))
	Commanders.spawn(s.state, 2, "field_commander", Hex.plot(6, 5, w))
	s.set_route(1, b, PackedInt64Array([Hex.plot(6, 5, w)]))
	for i in 2:  # planning -> intermission -> planning: the battles begin
		for p in s.players():
			s.ready(p)
	return s


## A session on a map from the core package, at turn 1, on `clock_config`
## (null: the default clock).
static func play_session(map: String, seed_value: int, clock_config: ClockConfig = null) -> OverworldSession:
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return OverworldSession.create(l.templates, l.data_hash, map, seed_value, clock_config)


## What an opponent plays by: its `controller_profile` (a style) with the
## changes of a `difficulty` laid over it (GDD 05 §5.4). An unknown profile
## plays the default utility one; an unknown difficulty ("" too) changes
## nothing.
static func opponent_values(t: TemplateTable, profile: String, difficulty: String = "") -> Dictionary:
	var values: Dictionary = {}
	if t.has(profile) and t.kind_of(profile) == "controller_profile":
		values = t.values_of(profile)
	return at_difficulty(t, values, profile, difficulty)


## `values` (the profile `profile` plays by) at `difficulty`: its `changes`,
## then its changes for that style (`styles[profile]`), laid over them.
static func at_difficulty(t: TemplateTable, values: Dictionary, profile: String, difficulty: String) -> Dictionary:
	if not (t.has(difficulty) and t.kind_of(difficulty) == "difficulty"):
		return values
	var d := t.values_of(difficulty)
	var out := ProfileController.overlaid(values, d.get("changes", {}))
	var styles: Dictionary = d.get("styles", {})
	if styles.has(profile):
		out = ProfileController.overlaid(out, styles[profile])
	return out


## Every player but `human_player` played by a controller profile at a
## difficulty (opponent_values).
static func opponents(s: OverworldSession, human_player: int, profile: String, seed_value: int, difficulty: String = "") -> Dictionary:
	var values := opponent_values(s.templates, profile, difficulty)
	var out := {}
	for p in s.players():
		if p != human_player:
			out[p] = ProfileController.new(p, values, seed_value)
	return out


## Seats `profile` at `difficulty` (opponents) on every player but the human.
func seat_opponents(profile: String, seed_value: int, difficulty: String = "") -> Dictionary:
	ai = opponents(session, human, profile, seed_value, difficulty)
	return ai


## Seats `profile` on every player, the human's too, so the match plays
## itself (the UI tour, sw-5s7q; demos).
func seat_everyone(profile: String, seed_value: int) -> Dictionary:
	ai = opponents(session, -1, profile, seed_value)
	return ai


## A UI action for the match log.
func note(text: String) -> void:
	if match_log != null:
		match_log.note(text)


## Ends the human's turn: the AI acts, then every player is readied until
## Planning comes round again, stopping early at a reaction window that
## offers the human something. Returns whether an overworld turn resolved
## (the match log is written then).
func end_turn() -> bool:
	var before := session.turns_resolved()
	for i in 4:
		PerfRecorder.begin(&"ai_act")
		ai_act()
		PerfRecorder.end(&"ai_act")
		for p in session.players():
			session.ready(p)
		var ph := session.clock.phase
		if ph == PulseClock.Phase.PLANNING:
			break
		if ph == PulseClock.Phase.REACTION and not session.reaction_opportunities(human).is_empty():
			break
	var resolved := session.turns_resolved() != before
	if resolved:
		tally(session.last_events)
		PerfRecorder.begin(&"match_log_autosave")
		if match_log != null:
			match_log.turn_resolved()
		if autosave:
			save_game(AUTOSAVE)
		PerfRecorder.end(&"match_log_autosave")
	return resolved


## Adds a resolved turn's events to the tallies.
func tally(events: Array) -> void:
	stats["turns"] = session.turns_resolved()
	var players: Dictionary = stats["players"]
	for p in session.players():
		if not players.has(p):
			players[p] = {"squads_lost": 0, "commanders_lost": 0, "features_taken": 0}
	for e: SimEvent in events:
		var who := int(e.data.get("player", 0))
		match e.type:
			&"engagement_started":
				stats["battles"] = int(stats["battles"]) + 1
			&"squads_lost":
				if players.has(who):
					players[who]["squads_lost"] += int(e.data.get("count", 0))
			&"commander_defeated":
				if players.has(who):
					players[who]["commanders_lost"] += 1
			&"feature_captured":
				if players.has(who):
					players[who]["features_taken"] += 1


# --- save and load ---------------------------------------------------------------

## Saves the game to a slot in user://saves (a file name without
## extension; "" makes one from the map and the time). Any phase but
## Execute. Returns the file's path, or "" (see last_error).
func save_game(slot: String = "") -> String:
	last_error = ""
	if session.clock.phase == PulseClock.Phase.EXECUTE:
		last_error = "the turn is resolving"
		return ""
	if slot.is_empty():
		slot = "%s-turn%d-%s" % [session.map_id, session.turns_resolved() + 1,
			Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "-")]
	DirAccess.make_dir_recursive_absolute(save_dir)
	var info := meta.duplicate(true)
	info.merge({"map": session.map_id, "seed": session.seed_value, "human": human, "turn": session.turns_resolved() + 1,
		"saved": Time.get_datetime_string_from_system(false, true), "stats": stats.duplicate(true), "content": session.data_hash}, true)
	var path := "%s/%s.sav" % [save_dir, slot.validate_filename()]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		last_error = "could not write " + path
		return ""
	f.store_buffer(MAGIC.to_utf8_buffer())
	f.store_buffer(var_to_bytes({"version": SAVE_VERSION, "meta": info, "session": session.save(), "ai": ai_memory()}))
	f.close()
	return path


## The AI controllers' memory by player, for the save file.
func ai_memory() -> Dictionary:
	var out := {"step": _ai_step, "players": {}}
	for p: int in ai:
		if ai[p] is ProfileController:
			out["players"][p] = (ai[p] as ProfileController).save_state()
	return out


func restore_ai_memory(memory: Dictionary) -> void:
	_ai_step = String(memory.get("step", ""))
	var players: Dictionary = memory.get("players", {})
	for p: int in players:
		if ai.get(p) is ProfileController:
			(ai[p] as ProfileController).load_state(players[p])


## Deletes a saved game. Returns whether the file is gone.
static func delete_save(path: String) -> bool:
	last_error = ""
	if path.get_extension() != "sav" or path.get_base_dir() != save_dir or _read(path) == null:
		last_error = "not a saved game"
		return false
	if DirAccess.remove_absolute(path) != OK:
		last_error = "could not delete " + path
		return false
	return true


## Renames a saved game's slot. Returns the new path, or "" (see last_error).
static func rename_save(path: String, new_slot: String) -> String:
	last_error = ""
	var slot := new_slot.strip_edges().validate_filename()
	if slot.is_empty() or path.get_extension() != "sav" or path.get_base_dir() != save_dir or _read(path) == null:
		last_error = "not a saved game or no name"
		return ""
	var to := "%s/%s.sav" % [save_dir, slot]
	if to == path:
		return path
	if FileAccess.file_exists(to):
		last_error = "a save named %s already exists" % slot
		return ""
	if DirAccess.rename_absolute(path, to) != OK:
		last_error = "could not rename"
		return ""
	return to


## The saved games, newest first: [{"path", "slot", "map", "turn",
## "profile", "difficulty", "saved", "content"}]. `content` is the data hash it
## was saved with: with any other the orders in it would play out differently,
## so load_game refuses it. Files that can't be read are left out.
static func saves() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(save_dir)
	if d == null:
		return out
	for file in d.get_files():
		if not file.ends_with(".sav"):
			continue
		var path := save_dir + "/" + file
		var data: Variant = _read(path)
		if data == null:
			continue
		var info: Dictionary = data["meta"]
		out.append({"path": path, "slot": file.get_basename(), "map": String(info.get("map", "")), "turn": int(info.get("turn", 1)),
			"profile": String(info.get("profile", "")), "difficulty": String(info.get("difficulty", "")), "saved": String(info.get("saved", "")),
			"content": String(info.get("content", "")), "time": FileAccess.get_modified_time(path)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["time"] > b["time"] if a["time"] != b["time"] else String(a["slot"]) < String(b["slot"]))
	return out


static func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var head := MAGIC.to_utf8_buffer()
	if bytes.size() <= head.size() or bytes.slice(0, head.size()) != head:
		return null
	var data: Variant = bytes_to_var(bytes.slice(head.size()))
	if typeof(data) != TYPE_DICTIONARY or data.get("version") != SAVE_VERSION or not data.get("meta") is Dictionary or not data.get("session") is PackedByteArray:
		return null
	return data


## Loads a saved game with the core package: the session where it was
## left, the same AI in the other seats, the tallies so far. Null
## if the file is unreadable or the content has changed (see last_error).
## The AI's memory is saved too (ProfileController.save_state), so the
## loaded game goes on as the saved one would have.
static func load_game(path: String) -> MatchDriver:
	last_error = ""
	var data: Variant = _read(path)
	if data == null:
		last_error = "unreadable save"
		return null
	var l := PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	var s := OverworldSession.load_save(data["session"], l.templates, l.data_hash)
	if s == null:
		last_error = OverworldSession.last_error
		return null
	var info: Dictionary = data["meta"]
	var m := MatchDriver.new(s, int(info.get("human", 1)))
	m.meta = {"map": s.map_id, "seed": s.seed_value, "profile": String(info.get("profile", "")),
		"difficulty": String(info.get("difficulty", "")), "human": m.human}
	if info.get("stats") is Dictionary:
		m.stats = (info["stats"] as Dictionary).duplicate(true)
	if not String(m.meta["profile"]).is_empty():
		m.ai = opponents(s, m.human, m.meta["profile"], s.seed_value, m.meta["difficulty"])
		var memory: Variant = data.get("ai", {})
		if memory is Dictionary:
			m.restore_ai_memory(memory)
	return m


## The AI opponents plan or react, once per phase, from the same state the
## human saw (simultaneous turns).
func ai_act() -> void:
	if ai.is_empty() or not session.state.outcome.is_empty():
		return
	var step := "%d:%d" % [session.turns_resolved(), session.clock.phase]
	if step == _ai_step:
		return
	_ai_step = step
	for p: int in ai:
		match session.clock.phase:
			PulseClock.Phase.PLANNING:
				HeadlessOverworld.plan_for(session, p, ai[p])
			PulseClock.Phase.REACTION:
				HeadlessOverworld.react_for(session, p, ai[p])
