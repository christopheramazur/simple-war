class_name PackageEditor
extends RefCounted
## The data editor's model (GDD 04 §4.9, R8Q7): one content package's
## templates, browsable by kind with flattened values and provenance,
## validated as the game would load them, and edited one template at a
## time. Edits are textual: a template's own span in its JSON file is
## replaced and nothing else in the file changes, so hand formatting and
## diffs survive. Every edit is validated against the whole package first
## (schema, then each map, scenario and the glossary compiling) and refused
## if anything breaks. The future in-game campaign editor reuses this.

var dir: String = ""
## Load and parse problems (the package as it is on disk).
var errors: PackedStringArray = PackedStringArray()
var templates: TemplateTable
## The loader the templates came from (its assets are the package's art, sw-8rk).
var loader: PackageLoader
## Data files of the package (manifest "data", relative).
var files: PackedStringArray = PackedStringArray()
## Template ID -> data file (relative).
var _file_of: Dictionary = {}
## Data file -> its text.
var _text: Dictionary = {}
## The definitions of the packages this one depends on (read-only context,
## sw-4upn.12): validation and previews see them, browsing and edits do not.
var _context: Array = []
var _context_ids: Dictionary = {}


static func open(package_dir: String) -> PackageEditor:
	var e := PackageEditor.new()
	e.dir = package_dir
	e.reload()
	return e


func reload() -> void:
	errors = PackedStringArray()
	files = PackedStringArray()
	_file_of = {}
	_text = {}
	_context = []
	_context_ids = {}
	loader = null
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	if typeof(manifest) != TYPE_DICTIONARY:
		errors.append("unreadable manifest.json")
		return
	for rel: String in (manifest as Dictionary).get("data", []):
		files.append(rel)
		var text := FileAccess.get_file_as_string(dir.path_join(rel))
		_text[rel] = text
		for id: String in spans(text):
			_file_of[id] = rel
	# The loader reads the declared dependencies from the folders beside this one.
	loader = PackageLoader.load_dirs(PackedStringArray([dir]))
	templates = loader.templates
	for d: Dictionary in loader.defs:
		var cid := str(d.get("id", ""))
		if not _file_of.has(cid):
			_context.append(d)
			_context_ids[cid] = true
	errors.append_array(loader.errors)
	if templates != null and loader.errors.is_empty():
		errors.append_array(check(templates))


# --- browsing ------------------------------------------------------------------

## The kinds of this package's own templates (dependencies' are not listed).
func kinds() -> PackedStringArray:
	var out := {}
	for id in templates.ids():
		if _file_of.has(id):
			out[templates.kind_of(id)] = true
	var k := PackedStringArray(out.keys())
	k.sort()
	return k


## The IDs of this package's own templates of a kind.
func ids_of(kind: String) -> PackedStringArray:
	var out := PackedStringArray()
	for id in templates.ids():
		if _file_of.has(id) and templates.kind_of(id) == kind:
			out.append(id)
	out.sort()
	return out


func file_of(id: String) -> String:
	return _file_of.get(id, "")


## The template's definition exactly as written in its file.
func definition_text(id: String) -> String:
	var rel := file_of(id)
	if rel.is_empty():
		return ""
	var span: Array = spans(_text[rel])[id]
	return (_text[rel] as String).substr(span[0], span[1] - span[0])


## Flattened values with the template that set each top-level field:
## [{"field", "value", "from"}].
func flattened(id: String) -> Array:
	var out := []
	var v := templates.values_of(id)
	var keys := v.keys()
	keys.sort()
	for k: String in keys:
		out.append({"field": k, "value": v[k], "from": templates.provenance(id, k)})
	return out


# --- validation ----------------------------------------------------------------

## What loading would reject beyond the schema: every overworld map and
## scenario must compile, and the glossary too.
static func check(t: TemplateTable) -> PackedStringArray:
	var out := PackedStringArray()
	for id in t.ids():
		if t.is_abstract(id):
			continue
		match t.kind_of(id):
			"overworld_map":
				for e in OverworldRules.compile(t, id).errors:
					out.append("%s: %s" % [id, e])
			"scenario":
				for e in BattleRules.compile(t, id).errors:
					out.append("%s: %s" % [id, e])
	for e in Glossary.from_templates(t).errors:
		out.append("glossary: " + e)
	return out


## Errors the package would have with template `id` replaced by `text`
## (or, with id "", `text` added to `file`). Empty = safe to write.
func preview(id: String, text: String, file: String = "") -> PackedStringArray:
	var j := JSON.new()
	if j.parse(text) != OK:
		return PackedStringArray(["not valid JSON (line %d): %s" % [j.get_error_line(), j.get_error_message()]])
	var parsed: Variant = j.data
	if typeof(parsed) != TYPE_DICTIONARY:
		return PackedStringArray(["not a JSON object"])
	var def: Dictionary = parsed
	if not id.is_empty() and str(def.get("id", "")) != id:
		return PackedStringArray(["the id must stay '%s' (add a new template instead)" % id])
	if id.is_empty():
		if str(def.get("id", "")).is_empty():
			return PackedStringArray(["a template needs an id"])
		if _file_of.has(str(def["id"])) or _context_ids.has(str(def["id"])):
			return PackedStringArray(["'%s' already exists" % def["id"]])
		if not files.has(file):
			return PackedStringArray(["unknown data file '%s'" % file])
	var defs: Array = _context.duplicate()
	for rel in files:
		var data: Variant = JSON.parse_string(_text[rel])
		for d: Dictionary in (data as Dictionary).get("templates", []):
			defs.append(def if not id.is_empty() and str(d.get("id", "")) == id else d)
	if id.is_empty():
		defs.append(def)
	var t := TemplateTable.build(defs)
	if not t.is_valid():
		return t.errors
	var out := DataSchema.validate(t)
	if out.is_empty():
		out = check(t)
	return out


## The package's templates with some definitions replaced or added
## (`over`: template ID -> definition). Nothing is written or validated;
## check `is_valid()` and DataSchema.validate on the result.
func table_with(over: Dictionary) -> TemplateTable:
	var defs: Array = []
	var used := {}
	for d: Dictionary in _context:
		var cid := str(d.get("id", ""))
		if over.has(cid):
			used[cid] = true
			defs.append(over[cid])
		else:
			defs.append(d)
	for rel in files:
		var data: Variant = JSON.parse_string(_text[rel])
		for d: Dictionary in (data as Dictionary).get("templates", []):
			var id := str(d.get("id", ""))
			if over.has(id):
				used[id] = true
				defs.append(over[id])
			else:
				defs.append(d)
	for id: String in over:
		if not used.has(id):
			defs.append(over[id])
	return TemplateTable.build(defs)


## Replaces one template's text in its file. Returns the errors (nothing is
## written unless there are none).
func replace(id: String, text: String) -> PackedStringArray:
	var rel := file_of(id)
	if rel.is_empty():
		return PackedStringArray(["unknown template '%s'" % id])
	var errs := preview(id, text)
	if not errs.is_empty():
		return errs
	var old: String = _text[rel]
	var span: Array = spans(old)[id]
	_write(rel, old.substr(0, span[0]) + text + old.substr(span[1]))
	return errs


## Appends a new template at the end of a data file's template list.
func add(text: String, file: String) -> PackedStringArray:
	var errs := preview("", text, file)
	if not errs.is_empty():
		return errs
	var old: String = _text[file]
	_write(file, _appended(old, text))
	return errs


## A template ID used neither in this package nor in its dependencies: `stem`,
## or `stem_2`, `stem_3`, ... when that one is taken.
func unused_id(stem: String) -> String:
	var id := stem
	var n := 2
	while templates.has(id) or _context_ids.has(id):
		id = "%s_%d" % [stem, n]
		n += 1
	return id


## Adds a trigger to a map or scenario of this package in one validated write
## (sw-r6fe): the owner's top-level "triggers" list gets the new ID, and the
## trigger is appended to the owner's data file. Nothing is written when the
## owner is not in this package, the ID is taken, or the package would break.
func add_trigger(owner_id: String, trigger_text: String) -> PackedStringArray:
	var rel := file_of(owner_id)
	if rel.is_empty():
		return PackedStringArray(["unknown template '%s'" % owner_id])
	var j := JSON.new()
	if j.parse(trigger_text) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return PackedStringArray(["not a JSON object"])
	var trigger: Dictionary = j.data
	var tid := str(trigger.get("id", ""))
	if tid.is_empty():
		return PackedStringArray(["a template needs an id"])
	if templates.has(tid) or _context_ids.has(tid):
		return PackedStringArray(["'%s' already exists" % tid])
	var old: String = _text[rel]
	var span: Array = spans(old)[owner_id]
	var owner_old: String = old.substr(span[0], span[1] - span[0])
	var owner_def: Variant = JSON.parse_string(owner_old)
	if typeof(owner_def) != TYPE_DICTIONARY:
		return PackedStringArray(["'%s' is not a template object" % owner_id])
	var values: Variant = (owner_def as Dictionary).get("values")
	if typeof(values) != TYPE_DICTIONARY:
		return PackedStringArray(["'%s' has no values to list a trigger in" % owner_id])
	if (values as Dictionary).has("triggers") and typeof(values["triggers"]) != TYPE_ARRAY:
		return PackedStringArray(["'%s' has a triggers value that is not a list" % owner_id])
	var owner_text := _listing(owner_old, tid)
	var owner: Variant = JSON.parse_string(owner_text)
	var t := table_with({owner_id: owner, tid: trigger})
	if not t.is_valid():
		return t.errors
	var errs := DataSchema.validate(t)
	if errs.is_empty():
		errs = check(t)
	if not errs.is_empty():
		return errs
	var text := old.substr(0, span[0]) + owner_text + old.substr(span[1])
	_write(rel, _appended(text, trigger_text.strip_edges().replace("\n", "\n\t\t")))
	return PackedStringArray()


## The text with `item` (a JSON value's text) appended to the "templates" list.
static func _appended(text: String, item: String) -> String:
	var close := _list_end(text)
	var head := text.substr(0, close).rstrip(" \t\r\n")
	var sep := "," if not head.ends_with("[") else ""
	return head + sep + "\n\t\t" + item + "\n\t" + text.substr(close)


## A template's text with `trigger_id` added to the "triggers" list of its
## "values" object (the list is made when there is none). Nothing else changes.
static func _listing(owner_text: String, trigger_id: String) -> String:
	var vk := _key_at(owner_text, "values")
	if vk < 0:
		return owner_text
	var obj := owner_text.find("{", vk)
	var end := _close_at(owner_text, obj + 1)
	var values_text := owner_text.substr(obj, end + 1 - obj)
	return owner_text.substr(0, obj) + _listed(values_text, trigger_id) + owner_text.substr(end + 1)


## An object's text (the "values" object) with `trigger_id` added to its
## "triggers" list.
static func _listed(values_text: String, trigger_id: String) -> String:
	var lit := JSON.stringify(trigger_id)
	var k := _key_at(values_text, "triggers")
	if k < 0:
		return values_text.insert(values_text.find("{") + 1, "\n\t\t\"triggers\": [%s]," % lit)
	var open := values_text.find("[", k)
	var close := _close_at(values_text, open + 1)
	var items := values_text.substr(open + 1, close - open - 1).strip_edges()
	var head := values_text.substr(0, close).rstrip(" \t\r\n")
	return head + (", " if not items.is_empty() else "") + lit + values_text.substr(close)


## Index of the "]" that closes the array whose items start at `from`
## (strings skipped), or -1.
static func _close_at(text: String, from: int) -> int:
	var depth := 0
	var in_str := false
	var i := from
	while i < text.length():
		var c := text[i]
		if in_str:
			if c == "\\":
				i += 1
			elif c == "\"":
				in_str = false
		elif c == "\"":
			in_str = true
		elif c == "{" or c == "[":
			depth += 1
		elif c == "}" or c == "]":
			if depth == 0:
				return i
			depth -= 1
		i += 1
	return -1


## Index of the top-level key `key` (a quoted name followed by ":") in an
## object's text, or -1. Keys of nested objects do not match.
static func _key_at(text: String, key: String) -> int:
	var depth := 0
	var in_str := false
	var start := -1
	var i := 0
	while i < text.length():
		var c := text[i]
		if in_str:
			if c == "\\":
				i += 1
			elif c == "\"":
				in_str = false
				var after := text.substr(i + 1).lstrip(" \t\r\n")
				if depth == 1 and text.substr(start + 1, i - start - 1) == key and after.begins_with(":"):
					return start
		elif c == "\"":
			in_str = true
			start = i
		elif c == "{" or c == "[":
			depth += 1
		elif c == "}" or c == "]":
			depth -= 1
		i += 1
	return -1


func _write(rel: String, text: String) -> void:
	var f := FileAccess.open(dir.path_join(rel), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	reload()


# --- spans -----------------------------------------------------------------------

## Template ID -> [start, end) of its object in a data file's text: the
## top-level objects of the "templates" array, found by brace matching
## that skips strings.
static func spans(text: String) -> Dictionary:
	var out := {}
	var start := _list_start(text)
	if start < 0:
		return out
	var i := start
	var depth := 0
	var obj_start := -1
	var in_str := false
	while i < text.length():
		var c := text[i]
		if in_str:
			if c == "\\":
				i += 1
			elif c == "\"":
				in_str = false
		elif c == "\"":
			in_str = true
		elif c == "{" or c == "[":
			if depth == 0 and c == "{":
				obj_start = i
			depth += 1
		elif c == "}" or c == "]":
			depth -= 1
			if depth < 0:
				break
			if depth == 0 and c == "}" and obj_start >= 0:
				var j := JSON.new()
				var d: Variant = j.data if j.parse(text.substr(obj_start, i + 1 - obj_start)) == OK else null
				if typeof(d) == TYPE_DICTIONARY and (d as Dictionary).has("id"):
					out[str(d["id"])] = [obj_start, i + 1]
				obj_start = -1
		i += 1
	return out


## Index just after the "templates" array's "[".
static func _list_start(text: String) -> int:
	var k := text.find("\"templates\"")
	if k < 0:
		return -1
	var b := text.find("[", k)
	return b + 1 if b >= 0 else -1


## Index of the "]" closing the "templates" array.
static func _list_end(text: String) -> int:
	var i := _list_start(text)
	var depth := 0
	var in_str := false
	while i < text.length():
		var c := text[i]
		if in_str:
			if c == "\\":
				i += 1
			elif c == "\"":
				in_str = false
		elif c == "\"":
			in_str = true
		elif c == "{" or c == "[":
			depth += 1
		elif c == "}" or c == "]":
			if depth == 0:
				return i
			depth -= 1
		i += 1
	return text.length()
