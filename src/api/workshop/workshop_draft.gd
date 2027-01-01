class_name WorkshopDraft
extends RefCounted
## The edits being made to one scenario variant (sw-ln92.2, GDD 05 §5.7).
## They have the shape of a variant ({place, script, patch, tune}), so
## running, saving and promoting them are the same data used three ways, and
## an edit never touches a battle: it makes a scenario, which makes a new run.
##
## An edit that cannot run is refused with the reason and changes nothing.
## Saving writes a named variant into the scenario's file. Promoting a tune
## to the package's own data is separate: `promotion` says what would change,
## `promote` writes it.

## The name unsaved edits of the base run under.
const EDITED := "edited"

var path: String = ""
## The variant the edits start from.
var variant: String = WorkshopScenario.BASE
## The edited variant, as its file entry.
var changes: Dictionary = {}
## What the last set_value had to set along with the value (paths).
var also: PackedStringArray = PackedStringArray()
var _raw: Dictionary = {}
var _undo: Array[Dictionary] = []


static func of(sc: WorkshopScenario, variant_name: String) -> WorkshopDraft:
	var d := WorkshopDraft.new()
	d.path = sc.path
	d._raw = sc.raw
	d.variant = variant_name
	d.changes = ((sc.raw.get("variants", {}) as Dictionary).get(variant_name, {}) as Dictionary).duplicate(true)
	return d


func is_dirty() -> bool:
	return not _undo.is_empty()


func can_undo() -> bool:
	return is_dirty()


func undo() -> void:
	if not _undo.is_empty():
		changes = _undo.pop_back()


## The variant to run: the one edited, or EDITED for edits of the base.
func variant_name() -> String:
	return EDITED if variant == WorkshopScenario.BASE and is_dirty() else variant


## The scenario with the edits in it.
func scenario() -> WorkshopScenario:
	return _with(changes, variant_name())


func _with(edits: Dictionary, name: String) -> WorkshopScenario:
	var d := _raw.duplicate(true)
	if name != WorkshopScenario.BASE:
		var all: Dictionary = d.get("variants", {})
		all[name] = edits.duplicate(true)
		d["variants"] = all
	return WorkshopScenario.from_dict(d, path)


## Takes `next` as the edited variant if its battle can be built; returns why
## not otherwise.
func _take(next: Dictionary) -> PackedStringArray:
	var name := EDITED if variant == WorkshopScenario.BASE else variant
	var run := WorkshopRun.execute(_with(next, name), name, false)
	if run.is_ok():
		_undo.append(changes)
		changes = next
	return run.errors


# --- edits ---------------------------------------------------------------------

## Sets a WorkshopTuning field (null: back to the default rules), along with
## what a switch needs to run (`also`): one edit, one undo.
func set_value(field: Dictionary, value: Variant) -> PackedStringArray:
	var next := changes.duplicate(true)
	var t := _content()
	var got := WorkshopTuning.with_needs(WorkshopTuning.with_value(WorkshopTuning.plain(next.get("tune", {})), t, field["id"], field["path"], value),
		t, field["id"], field["path"], value)
	next["tune"] = got["tune"]
	var errs := _take(next)
	also = got["also"] if errs.is_empty() else PackedStringArray()
	return errs


## Drops this variant's change to a field (back to the value it started from).
func reset_value(field: Dictionary) -> PackedStringArray:
	var next := changes.duplicate(true)
	next["tune"] = WorkshopTuning.without(next.get("tune", {}), field["id"], field["path"])
	return _take(next)


## The content the edited variant runs on.
func _content() -> TemplateTable:
	var sc := scenario()
	return WorkshopTuning.content(sc.package, sc.tune_of(variant_name())).templates


## Puts squad `key` at (x, y) metres, facing `degrees`.
func place(key: String, x: float, y: float, degrees: float) -> PackedStringArray:
	return place_all({key: [x, y, degrees]})


## Puts several squads down as one edit: key -> [x, y, degrees].
func place_all(spots: Dictionary) -> PackedStringArray:
	var next := changes.duplicate(true)
	var all: Dictionary = next.get("place", {})
	for key: String in spots:
		var at: Array = spots[key]
		all[key] = [snappedf(at[0], 0.1), snappedf(at[1], 0.1), snappedf(fposmod(at[2], 360.0), 1.0)]
	next["place"] = all
	return _take(next)


## Gives squad `order["squad"]` its order for the start of `turn`, in the
## file's form ({squad, type, x, y | target}), in place of the one it had.
## The variant's turn replaces the base's whole turn, so the turn's other
## orders come along.
func order(turn: int, o: Dictionary) -> PackedStringArray:
	var next := changes.duplicate(true)
	var script: Dictionary = next.get("script", {})
	var named := script.keys().any(func(k: String) -> bool: return k.get_slice("@", 0).to_int() == turn)
	if not named:
		var base: Dictionary = _raw.get("script", {})
		for k: String in base:
			if k.get_slice("@", 0).to_int() == turn:
				script[k] = (base[k] as Array).duplicate(true)
	var list: Array = script.get(str(turn), [])
	# Handler commands and placements of the squad are not its order.
	list = list.filter(func(e: Dictionary) -> bool: return e.has("handler") or e.has("deploy") or e.has("terrain") or e.get("squad") != o["squad"])
	list.append(o)
	script[str(turn)] = list
	next["script"] = script
	return _take(next)


## Paints the variant's ground: the map's shape list, for this variant only.
func set_terrain(map_id: String, base: String, cells: Array) -> PackedStringArray:
	var next := changes.duplicate(true)
	var tune: Dictionary = next.get("tune", {})
	var map: Dictionary = tune.get(map_id, {})
	map["base"] = base
	map["cells"] = cells.duplicate(true)
	tune[map_id] = map
	next["tune"] = tune
	return _take(next)


# --- saving --------------------------------------------------------------------

## Writes the edits as variant `name` of the scenario's file. Returns why not.
func save_as(name: String) -> PackedStringArray:
	if path.contains("#"):
		return PackedStringArray(["a grid cell has no file of its own: save it as a new scenario"])
	if name.strip_edges().is_empty() or name == WorkshopScenario.BASE:
		return PackedStringArray(["give the variant a name other than 'base'"])
	var sc := _with(changes, name)
	if not sc.is_valid():
		return sc.errors
	var text := FileAccess.get_file_as_string(path)
	var on_disk: Variant = JSON.parse_string(text)
	if not on_disk is Dictionary:
		return PackedStringArray(["%s is not readable" % path])
	var old: Dictionary = (on_disk.get("variants", {}) as Dictionary).get(name, {})
	if old.is_empty():
		text = JsonText.set_at(text, ["variants", name], changes)
	else:
		for k: String in changes:
			if JsonText.of(old.get(k)) != JsonText.of(changes[k]):
				text = JsonText.set_at(text, ["variants", name, k], changes[k])
	return _write(path, text)


## Writes the scenario as it stands, edits included, as a new file `id`.
func save_scenario(id: String, dir: String = WorkshopScenario.DIR) -> PackedStringArray:
	var file := dir.path_join(id + ".json")
	if id != id.validate_filename() or id.contains(" ") or id.is_empty():
		return PackedStringArray(["'%s' is not a scenario id (lower case, words joined by _)" % id])
	if FileAccess.file_exists(file):
		return PackedStringArray(["'%s' already exists" % id])
	var d := _raw.duplicate(true)
	d["id"] = id
	if not changes.is_empty():
		var all: Dictionary = d.get("variants", {})
		all[variant_name()] = changes.duplicate(true)
		d["variants"] = all
	var sc := WorkshopScenario.from_dict(d, file)
	if not sc.is_valid():
		return sc.errors
	var lines := PackedStringArray()
	for k: String in d:
		lines.append("\t%s: %s" % [JSON.stringify(k), JsonText.of(d[k])])
	return _write(file, "{\n" + ",\n".join(lines) + "\n}\n")


static func _write(file: String, text: String) -> PackedStringArray:
	if JSON.parse_string(text) == null:
		return PackedStringArray(["the edited %s would not be valid JSON; nothing was written" % file.get_file()])
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		return PackedStringArray(["cannot write %s: %s" % [file, error_string(FileAccess.get_open_error())]])
	f.store_string(text)
	f.close()
	return PackedStringArray()


# --- promoting -----------------------------------------------------------------

## The numbers promoting would write: this variant's, not those the scenario
## sets for all its variants (its staging), and never painted ground (the map
## painter's own Save writes a map).
func promotable() -> Dictionary:
	var out: Dictionary = WorkshopTuning.plain(changes.get("tune", {}))
	var t := _content()
	for id: String in out.keys():
		if t.has(id) and t.kind_of(id) == "battle_map":
			out.erase(id)
	return out


## What promoting `promotable` would change in the package's data: {items:
## [{id, file, dir, before, after}], errors}. Nothing is written.
func promotion(dirs: PackedStringArray = PackedStringArray()) -> Dictionary:
	var sc := scenario()
	var out := {"items": [], "errors": PackedStringArray()}
	var tune := promotable()
	if tune.is_empty():
		out["errors"] = PackedStringArray(["nothing is tuned"])
		return out
	if dirs.is_empty():
		dirs = package_dirs(sc.package)
	var editors: Array[PackageEditor] = []
	for dir in dirs:
		editors.append(PackageEditor.open(dir))
	var over := {}
	for id: String in tune:
		var home: PackageEditor = null
		for e in editors:
			if not e.file_of(id).is_empty():
				home = e
		if home == null:
			out["errors"].append("no package file defines '%s'" % id)
			continue
		var before := home.definition_text(id)
		var after := _with_values(before, PackedStringArray(["values"]), tune[id])
		over[id] = JSON.parse_string(after)
		if after != before:
			out["items"].append({"id": id, "file": home.file_of(id), "dir": home.dir, "before": before, "after": after})
	if (out["errors"] as PackedStringArray).is_empty():
		# All of them together: one change may only be valid beside another.
		var t := editors[0].table_with(over)
		out["errors"] = t.errors if not t.is_valid() else DataSchema.validate(t)
		if (out["errors"] as PackedStringArray).is_empty():
			out["errors"] = PackageEditor.check(t)
	return out


## Writes a promotion into the package's files. Returns why not; then nothing
## has changed.
static func promote(plan: Dictionary) -> PackedStringArray:
	if not (plan["errors"] as PackedStringArray).is_empty():
		return plan["errors"]
	var done: Array[Dictionary] = []
	for item: Dictionary in plan["items"]:
		var e := PackageEditor.open(item["dir"])
		var errs := PackedStringArray(["'%s' has changed on disk since the comparison" % item["id"]]) \
			if e.definition_text(item["id"]) != item["before"] else e.replace(item["id"], item["after"])
		if not errs.is_empty():
			for d in done:
				PackageEditor.open(d["dir"]).replace(d["id"], d["before"])
			return errs
		done.append(item)
	WorkshopRun.forget()
	return PackedStringArray()


## The lines a promotion item changes, as "- old" and "+ new".
static func diff(item: Dictionary) -> PackedStringArray:
	var a := String(item["before"]).split("\n")
	var b := String(item["after"]).split("\n")
	var top := 0
	while top < mini(a.size(), b.size()) and a[top] == b[top]:
		top += 1
	var end := 0
	while end < mini(a.size(), b.size()) - top and a[a.size() - 1 - end] == b[b.size() - 1 - end]:
		end += 1
	var out := PackedStringArray()
	for i in range(top, a.size() - end):
		out.append("- " + a[i].strip_edges())
	for i in range(top, b.size() - end):
		out.append("+ " + b[i].strip_edges())
	return out


## The folders of `package` and the packages it needs.
static func package_dirs(package: String) -> PackedStringArray:
	var out := PackedStringArray([WorkshopScenario.PACKAGES[package]])
	for need: String in WorkshopScenario.PACKAGE_NEEDS.get(package, []):
		out.append(WorkshopScenario.PACKAGES[need])
	return out


## `text` with every value of `values` set under `keys`, objects field by field.
static func _with_values(text: String, keys: PackedStringArray, values: Dictionary) -> String:
	for k: String in values:
		var at := keys + PackedStringArray([k])
		if values[k] is Dictionary and not (values[k] as Dictionary).is_empty():
			text = _with_values(text, at, values[k])
		else:
			text = JsonText.set_at(text, at, values[k])
	return text
