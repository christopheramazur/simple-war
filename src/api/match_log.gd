class_name MatchLog
extends RefCounted
## A record of one played game (sw-ip8.7), for reviewing a match afterwards:
## user://matches/<started>-<ms>-<map>-s<seed>/ (user://matches_headless/ for
## runs without a display: tests and scripts) holds
##   match.json  what was played (map, seed, the human's side, AI profile,
##               the data hash it was played with)
##   log.md      per turn, in order: the player's clicks and what they did
##               (UI notes, including orders the game refused), every
##               player's accepted inputs, and everything that happened (all
##               events, not just what the player saw)
##   match.sav   the replayable OverworldSession save, rewritten each turn
## Write-only: nothing in the game reads it. Kept by MatchDriver. Keeps
## the newest KEEP matches.

const ROOT := "user://matches"
## Headless runs (tests, harness scripts) log here, apart from played games.
const HEADLESS_ROOT := "user://matches_headless"
const KEEP: int = 30

var dir: String = ""
var _session: OverworldSession
## Everything's name: the log is told to no one player.
var _names: MapNames
var _inputs_seen: int = 0
var _notes: PackedStringArray = PackedStringArray()


## Starts a log for a session at turn 1. Returns null if the folder can't be
## written.
static func start(session: OverworldSession, meta: Dictionary) -> MatchLog:
	var stamp := Time.get_datetime_string_from_system(false, false).replace(":", "").replace("-", "").replace("T", "-")
	# Milliseconds make the folder names sort by when they were started: two
	# runs in one second would otherwise sort by map name (sw-q7vl).
	var ms := int(fposmod(Time.get_unix_time_from_system(), 1.0) * 1000.0)
	var name := "%s-%03d-%s-s%d" % [stamp, ms, session.map_id, session.seed_value]
	var root := root_dir()
	if DirAccess.make_dir_recursive_absolute(root + "/" + name) != OK:
		return null
	_prune(root)
	var m := MatchLog.new()
	m.dir = root + "/" + name
	m._session = session
	m._names = MapNames.new(session.rules)
	var info := meta.duplicate()
	info.merge({"map": session.map_id, "seed": session.seed_value, "started": Time.get_datetime_string_from_system(),
		"players": Array(session.players()), "content": session.data_hash})
	m._write("match.json", JSON.stringify(info, "\t"))
	m._write("log.md", "# Match %s\n\n%s\n" % [name, _meta_line(info)])
	m._inputs_seen = session.input_log.size()
	return m


## The folder as an OS path (for showing the player where it is).
func os_path() -> String:
	return ProjectSettings.globalize_path(dir)


## A UI action and its result, logged under the turn it happened in.
func note(text: String) -> void:
	_notes.append("- %s · %s: %s" % [_session.phase_name().capitalize(), _clock(), text])


## Appends the turn that just resolved: notes, inputs, events. Then saves
## the session (at a phase boundary).
func turn_resolved() -> void:
	var s := _session
	_names.learn({"names": s.state.names.all(), "battles": s.battles.values().map(func(b: OverworldBattle) -> Dictionary:
		return {"engagement": b.engagement, "plot": b.plot})})
	var lines := PackedStringArray(["", "## Turn %d" % s.turns_resolved(), ""])
	if not _notes.is_empty():
		lines.append("**Your actions**")
		lines.append_array(_notes)
		lines.append("")
		_notes = PackedStringArray()
	var inputs := s.input_log.slice(_inputs_seen)
	_inputs_seen = s.input_log.size()
	var orders := PackedStringArray()
	for i: Dictionary in inputs:
		var text := _input_text(i)
		if not text.is_empty():
			orders.append("- P%d %s" % [int(i["player"]), text])
	if not orders.is_empty():
		lines.append("**Orders accepted** (all players)")
		lines.append_array(orders)
		lines.append("")
	lines.append("**What happened**")
	var moves := {}  # commander -> [line index, first from, last to, hexes]
	var happened := PackedStringArray()
	for e in s.last_events:
		var d := e.to_dict()
		var data: Dictionary = d["data"]
		if d["type"] == &"commander_moved":  # one line per commander
			var cid := int(data.get("commander", -1))
			if moves.has(cid):
				moves[cid][2] = int(data.get("to", -1))
				moves[cid][3] += 1
			else:
				moves[cid] = [happened.size(), int(data.get("from", -1)), int(data.get("to", -1)), 1]
				happened.append("")
			continue
		var text := EventText.describe(d, _names)
		if text.is_empty():
			text = "%s %s" % [String(d["type"]), _brief(data)]
		happened.append("- %s" % text)
	for cid: int in moves:
		var m: Array = moves[cid]
		happened[m[0]] = "- %s moved %s → %s (%d hex%s)." % [_names.commander(cid), _names.place(m[1]),
			_names.place(m[2]), m[3], "" if m[3] == 1 else "es"]
	lines.append_array(happened if not happened.is_empty() else PackedStringArray(["- (nothing)"]))
	if not s.state.outcome.is_empty():
		lines.append("")
		lines.append("**Result:** %s" % JSON.stringify(s.state.outcome))
	_append("log.md", "\n".join(lines) + "\n")
	if s.clock.phase != PulseClock.Phase.EXECUTE:
		var f := FileAccess.open(dir + "/match.sav", FileAccess.WRITE)
		if f != null:
			f.store_buffer(s.save())


## An accepted input in words ("" for ready, which every turn has).
func _input_text(i: Dictionary) -> String:
	var p: Variant = i.get("payload")
	var d: Dictionary = p if p is Dictionary else {}
	var who := _names.commander(int(d.get("commander", -1)))
	match String(i["kind"]):
		"ready":
			return ""
		"route":
			var plots: Array = Array(d.get("plots", []))
			return "%s: route to %s (%d hex%s)" % [who, _names.place(int(plots[-1]) if not plots.is_empty() else -1),
				plots.size(), "" if plots.size() == 1 else "es"] if not plots.is_empty() else "%s: stop" % who
		"activity":
			return "%s: %s %s" % [who, String(d.get("activity", "")), String(d.get("option", ""))]
		"convoy_route":
			var way: Array = Array(d.get("plots", []))
			var det := "Caravan %d" % (int(d.get("detachment", -1)) & 0xffff)
			return "%s: route to %s (%d hex%s)" % [det, _names.place(int(way[-1])), way.size(), "" if way.size() == 1 else "es"] 				if not way.is_empty() else "%s: halt" % det
		"battle_orders":
			var parts := PackedStringArray()
			for o: Dictionary in d.get("orders", []):
				var t := String(o.get("type", "?"))
				if o.has("x"):
					t += " to (%.0f, %.0f)" % [float(o["x"]) / Fixed.ONE, float(o["y"]) / Fixed.ONE]
				if o.has("target"):
					t += " squad %d" % (int(o["target"]) & 0xffff)
				parts.append("squad %d %s" % [int(o["squad"]) & 0xffff, t])
			return "battle orders: %s" % (", ".join(parts) if not parts.is_empty() else "none")
		"reinforce":
			return "%s: reinforce with squad %d" % [who, int(d.get("squad", -1)) & 0xffff]
		"battle_deploy":
			var n := (d.get("placements", []) as Array).size()
			return "%s: %d deployment placement%s" % [_names.battle(int(d.get("engagement", -1))), n, "" if n == 1 else "s"]
		"transfer":
			return "squad %d to %s" % [int(d.get("squad", -1)) & 0xffff, _names.commander(int(d.get("to", -1)))]
		"battleforce":
			return "%s: battleforce %s" % [who, String(d.get("preset", "")) if not String(d.get("preset", "")).is_empty() else "strongest first"]
	return "%s: %s" % [String(i["kind"]), _brief(p)]


func _clock() -> String:
	return "turn %d" % (_session.turns_resolved() + 1)


static func _brief(v: Variant) -> String:
	var s := JSON.stringify(v)
	return s if s.length() <= 160 else s.substr(0, 157) + "..."


static func _meta_line(info: Dictionary) -> String:
	var parts := PackedStringArray()
	for k: String in ["map", "seed", "human", "opponent", "difficulty", "started"]:
		if info.has(k):
			parts.append("%s: %s" % [k, str(info[k])])
	return " · ".join(parts)


func _write(file: String, text: String) -> void:
	var f := FileAccess.open(dir + "/" + file, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


func _append(file: String, text: String) -> void:
	var path := dir + "/" + file
	var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.seek_end()
		f.store_string(text)


## Where logs go instead, for a tool that records a match of its own ("": the
## player's). KEEP would otherwise drop the player's oldest for it.
static var dir_override: String = ""


## Where logs go: ROOT for played games, HEADLESS_ROOT without a display.
static func root_dir() -> String:
	if not dir_override.is_empty():
		return dir_override
	return HEADLESS_ROOT if DisplayServer.get_name() == "headless" else ROOT


## Drops the oldest match folders beyond KEEP.
static func _prune(root: String) -> void:
	var d := DirAccess.open(root)
	if d == null:
		return
	var names := Array(d.get_directories())
	names.sort()
	while names.size() > KEEP:
		var old: String = names.pop_front()
		var sub := DirAccess.open(root + "/" + old)
		if sub != null:
			for f in sub.get_files():
				sub.remove(f)
		d.remove(old)
