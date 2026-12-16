extends GutTest
## Column-writer lint (sw-l4d, review F1). Every SoaTable in src/sim names
## the files allowed to write its columns in a `## Writers:` header line.
## A write is a `take_column(` or `set_value(` call; its table is resolved
## from the receiver: `x.squads.set_value(` by the accessor name (battle/ or
## overworld/ decides which squads table), a local by its declared type or
## by the last name of the expression it was assigned from. A call whose
## table cannot be resolved fails the lint: type the receiver.

const SIM := "res://src/sim"
const TABLES := {
	"BattleAbilities": "abilities", "BattleEffects": "effects",
	"BattleSquads": "squads", "BattleUnits": "units",
	"OverworldCommanders": "commanders", "OverworldDetachments": "detachments",
	"OverworldEngagements": "engagements", "OverworldFeatures": "features",
	"OverworldItems": "items", "OverworldSquads": "squads",
}

var _files: Dictionary = {}  ## res path -> PackedStringArray of lines


func before_all() -> void:
	_collect(SIM)


func _collect(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub))
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			var path := dir.path_join(f)
			_files[path] = FileAccess.get_file_as_string(path).split("\n")


## Table class -> file path, from `class_name X` + `extends SoaTable`.
func _table_files() -> Dictionary:
	var out := {}
	for path: String in _files:
		var lines: PackedStringArray = _files[path]
		if lines.size() > 1 and lines[1].strip_edges() == "extends SoaTable":
			out[lines[0].trim_prefix("class_name ").strip_edges()] = path
	return out


## Table class -> declared writer file names (basenames).
func _declared() -> Dictionary:
	var out := {}
	var tables := _table_files()
	for cls: String in tables:
		var names := PackedStringArray()
		for line: String in _files[tables[cls]]:
			if line.begins_with("## Writers:"):
				for n in line.trim_prefix("## Writers:").split(",", false):
					names.append(n.strip_edges().trim_suffix("."))
		out[cls] = names
	return out


func _resolve(path: String, lines: PackedStringArray, i: int, recv: String) -> String:
	var segs := recv.split(".")
	var name := segs[segs.size() - 1]
	if segs.size() == 1:
		name = ""
		var decl := RegEx.create_from_string(
			"(?:var\\s+%s\\b\\s*(?::\\s*(\\w+))?\\s*(?::?=\\s*([\\w.]+))?)|(?:[(,]\\s*%s\\s*:\\s*(\\w+))" % [recv, recv])
		for j in range(i, -1, -1):
			var m := decl.search(lines[j])
			if m == null:
				continue
			var ty := m.get_string(1) if m.get_string(1) != "" else m.get_string(3)
			if TABLES.has(ty):
				return ty
			if m.get_string(2) != "":
				var rhs := m.get_string(2).split(".")
				name = rhs[rhs.size() - 1]
			break
	var hits: Array[String] = []
	for cls: String in TABLES:
		if TABLES[cls] == name:
			hits.append(cls)
	if hits.size() == 1:
		return hits[0]
	if hits.size() > 1:
		var prefix := "Battle" if path.contains("/battle/") else "Overworld"
		for cls in hits:
			if cls.begins_with(prefix):
				return cls
	return ""


## Table class -> writer file names actually found; unresolved calls listed.
func _actual(unresolved: Array[String]) -> Dictionary:
	var out := {}
	var call := RegEx.create_from_string("([A-Za-z_][A-Za-z_0-9.]*)\\.(take_column|set_value)\\(")
	for path: String in _files:
		if path.ends_with("/core/soa_table.gd"):
			continue
		var lines: PackedStringArray = _files[path]
		for i in lines.size():
			for m in call.search_all(lines[i]):
				var cls := _resolve(path, lines, i, m.get_string(1))
				if cls == "":
					unresolved.append("%s:%d: %s" % [path, i + 1, lines[i].strip_edges()])
					continue
				if not out.has(cls):
					out[cls] = {}
				out[cls][path.get_file()] = true
	return out


func test_every_table_declares_writers() -> void:
	var tables := _table_files()
	assert_eq(tables.size(), TABLES.size(), "SoaTable subclasses in src/sim match the lint's table list")
	var declared := _declared()
	for cls: String in tables:
		assert_true(declared[cls].size() > 0, "%s has a '## Writers:' header line" % cls)


func test_every_column_write_resolves_to_a_table() -> void:
	var unresolved: Array[String] = []
	_actual(unresolved)
	assert_eq(unresolved, [] as Array[String], "type the receiver so the lint knows its table")


func test_only_declared_writers_write() -> void:
	var unresolved: Array[String] = []
	var actual := _actual(unresolved)
	var declared := _declared()
	for cls: String in actual:
		for f: String in actual[cls]:
			assert_true(f in declared.get(cls, PackedStringArray()),
				"%s writes %s columns but is not in its '## Writers:' line" % [f, cls])


func test_declared_writers_still_write() -> void:
	var unresolved: Array[String] = []
	var actual := _actual(unresolved)
	var declared := _declared()
	for cls: String in declared:
		for f: String in declared[cls]:
			assert_true(actual.get(cls, {}).has(f), "%s is listed as a %s writer but no longer writes it" % [f, cls])


func test_taken_columns_are_put_back() -> void:
	for path: String in _files:
		var text := "\n".join(_files[path])
		var takes := text.count("take_column(")
		var puts := text.count("put_column(")
		assert_true(puts >= takes, "%s: %d take_column but %d put_column" % [path, takes, puts])
