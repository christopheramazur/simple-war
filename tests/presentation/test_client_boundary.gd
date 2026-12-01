extends GutTest
## The client/server boundary (GDD 04 §4.5, sw-i2ug): presentation code
## (src/presentation, outside the screenshot mocks) talks to a match only
## through GameClient and MatchDriver. It never names the session's state,
## its battles, or the sim's state classes, so it cannot read fog-hidden
## state. Comments are not code and are skipped.

const ROOT := "res://src/presentation"
const SKIP := ["res://src/presentation/mocks"]
const FORBIDDEN := [
	["\\b(OverworldState|OverworldBattle|OverworldSession|BattleState)\\b", "a sim state class"],
	["\\bsession\\.(state|battles|clock|locked|keep_playback|last_events)\\b", "the session's internals"],
	["\\.session\\b", "a session held by another object"],
]


func test_presentation_names_no_server_internals() -> void:
	var res: Array[RegEx] = []
	for f: Array in FORBIDDEN:
		res.append(RegEx.create_from_string(f[0]))
	var comment := RegEx.create_from_string("^\\s*#|\\s#+\\s.*$")
	var found: PackedStringArray = []
	var files := _scripts(ROOT)
	assert_gt(files.size(), 20, "the presentation scripts are found")
	for path in files:
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			var line := lines[i]
			if comment.search(line) != null and line.strip_edges().begins_with("#"):
				continue
			line = comment.sub(line, "")
			for k in res.size():
				if res[k].search(line) != null:
					found.append("%s:%d (%s): %s" % [path, i + 1, FORBIDDEN[k][1], lines[i].strip_edges()])
	assert_eq(found, PackedStringArray(), "presentation reads the match only through GameClient:\n" + "\n".join(found))


func test_war_room_holds_no_session() -> void:
	var w: WarRoom = load("res://src/presentation/war_room/war_room.tscn").instantiate()
	var names := []
	for p: Dictionary in w.get_property_list():
		names.append(p["name"])
	w.free()
	assert_false(names.has("session"), "the war room keeps a GameClient, not the session")
	assert_true(names.has("client"))


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	if dir in SKIP:
		return out
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
