class_name ArenaSave
extends RefCounted
## Arena match saves (sw-l1su.95.5, out of ArenaMatch in sw-4upn.7): a match
## as save data and back, and save files.
##
## The data is the match's setup (format, seed, lineups, handlers and their
## profiles, loadouts, first places, turn length), every turn's commands and the
## creatures' judgement memory, with the content's hash and the battle's, and
## the battle's session save ("session": BattleSession.save, its snapshot and
## input log). Battles are deterministic, so restoring with playback plays
## the commands again: the save is also the match's replay; without, the
## session loads from its save.

## The data's version, and the bytes every save file starts with, so other
## files are never decoded. Version 2 carries the battle's own Game API save
## (BattleSession.save, sw-4upn.6). Version 3 is the 20 ticks per second era
## (sw-ln92.1): turns are kept in seconds, and older saves are refused.
const VERSION := 3
const MAGIC := "SIMPLEWAR-ARENA\n"
## Why the last restore / write / read failed ("" on success).
static var last_error: String = ""


## Match `m` as save data.
static func data(m: ArenaMatch) -> Dictionary:
	var d := {}
	for k: String in m.deploy:
		d[k] = [roundi((m.deploy[k] as Vector2).x), roundi((m.deploy[k] as Vector2).y)]
	var lo := {}
	for k: String in m.loadouts:
		lo[k] = Array(m.loadouts[k])
	return {"version": VERSION, "data_hash": BattleCatalog.arena().loader.data_hash, "format": m.format_id,
		"turn_s": m.turn_s,
		"seed": m.seed_value, "teams": {ArenaMatch.HUMAN: Array(m.teams[ArenaMatch.HUMAN]), ArenaMatch.AI: Array(m.teams[ArenaMatch.AI])},
		"handlers": m.handlers.duplicate(true), "profiles": m.profiles.duplicate(), "loadouts": lo, "deploy": d,
		"autoplay": m.autoplay, "turn": m.turn, "commands": m.commands.duplicate(true),
		"insistence": m.insistence.duplicate(), "last_order": m.last_order.duplicate(),
		"readings": m.readings.duplicate(true), "notes": Array(m.notes),
		"hash": m.run.state.state_hash_hex() if m.run != null else "",
		"session": m.run.session.save() if m.run != null else PackedByteArray()}


## A match from `saved` (data()), where it was saved; null (and last_error)
## when the save is unreadable, the content has changed, or the commands no
## longer give the saved battle. `with_playback` plays every turn again to
## record its replay frames; without, the battle's session loads from its
## own save (BattleSession.restore_save) and nothing is played.
static func restore(saved: Variant, with_playback: bool = true) -> ArenaMatch:
	last_error = ""
	if typeof(saved) != TYPE_DICTIONARY or typeof(saved.get("version")) != TYPE_INT:
		last_error = "not an arena save"
		return null
	if saved["version"] != VERSION:
		last_error = BattleSession.version_error(saved["version"], VERSION)
		return null
	if String(saved["data_hash"]) != BattleCatalog.arena().loader.data_hash:
		last_error = "content differs from the save's (different mods or version)"
		return null
	var teams_in: Dictionary = saved["teams"]
	var m := ArenaMatch.create(String(saved["format"]), PackedStringArray(teams_in[ArenaMatch.HUMAN]),
		PackedStringArray(teams_in[ArenaMatch.AI]), int(saved["seed"]))
	m.turn_s = float(saved["turn_s"])
	m.handlers = (saved["handlers"] as Dictionary).duplicate(true)
	m.profiles = (saved["profiles"] as Dictionary).duplicate()
	m.autoplay = bool(saved.get("autoplay", false))
	m.playback = with_playback
	for k: String in saved["loadouts"]:
		m.loadouts[k] = PackedStringArray(saved["loadouts"][k])
	for k: String in saved["deploy"]:
		m.deploy[k] = Vector2(saved["deploy"][k][0], saved["deploy"][k][1])
	if not m.start():
		last_error = m.error
		return null
	var cmds: Dictionary = saved["commands"]
	var session: PackedByteArray = saved.get("session", PackedByteArray())
	if not with_playback and not session.is_empty():
		var why := m.run.session.restore_save(session)
		if not why.is_empty():
			last_error = why
			return null
		m.turn = int(saved["turn"])
		m.run.turns_run = m.turn
		m.run.final_hash = m.run.state.state_hash_hex()
	for t in range(m.turn + 1, int(saved["turn"]) + 1):
		var read := []
		for e: Dictionary in cmds.get(str(t), []):
			read.append(ArenaOrders.read_form(e))
		if not m.run.play_next(read):
			last_error = "turn %d no longer plays: %s" % [t, "\n".join(m.run.errors)]
			return null
		m.turn = t
	m.commands = cmds.duplicate(true)
	m.insistence = (saved["insistence"] as Dictionary).duplicate()
	m.last_order = (saved["last_order"] as Dictionary).duplicate()
	m.readings = (saved["readings"] as Dictionary).duplicate(true)
	m.notes = PackedStringArray(saved.get("notes", []))
	if m.run.state.state_hash_hex() != String(saved["hash"]):
		last_error = "the saved commands no longer give the saved battle"
		return null
	return m


## Writes match `m` to `path` (a file starting with MAGIC). Returns whether
## it was written (last_error says why not).
static func write(m: ArenaMatch, path: String) -> bool:
	last_error = ""
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		last_error = "could not write " + path
		return false
	f.store_buffer(MAGIC.to_utf8_buffer())
	f.store_buffer(var_to_bytes(data(m)))
	f.close()
	return true


## The match saved at `path` (restore), or null (last_error).
static func read(path: String, with_playback: bool = true) -> ArenaMatch:
	last_error = ""
	if not FileAccess.file_exists(path):
		last_error = "no such save"
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var head := MAGIC.to_utf8_buffer()
	if bytes.size() <= head.size() or bytes.slice(0, head.size()) != head:
		last_error = "not an arena save"
		return null
	return restore(bytes_to_var(bytes.slice(head.size())), with_playback)
