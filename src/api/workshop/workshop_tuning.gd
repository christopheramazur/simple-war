class_name WorkshopTuning
extends RefCounted
## The workshop's tuning (sw-ln92.2, GDD 05 §5.7): the content a scenario's
## `tune` block gives, and the list of numbers and method choices behind one
## scenario, read from the data schema so a new field needs no UI work.
##
## A tune is {template ID: {field: value}}, applied by SimVariant to the
## package's definitions: inheritance, validation and the data hash are the
## game's own. Without a tune the content is the package's, hash and all.

## Tuned contents kept (a grid runs many).
const KEEP: int = 24
## The kinds shown, in order.
const KINDS: Array[String] = ["ruleset", "squad", "behaviour", "creature", "unit", "movement", "weapon", "defense"]

static var _kept: Dictionary = {}


## The content of `package` with `tune` in it, as a SimVariant (templates,
## data_hash, errors). Read-only.
static func content(package: String, tune: Dictionary) -> SimVariant:
	var key := package + JSON.stringify(tune, "", true)
	if not _kept.has(key):
		if _kept.size() >= KEEP:
			_kept.erase(_kept.keys()[0])
		var v := SimVariant.new()
		v.data = {"patches": tune.duplicate(true)}
		v.apply(WorkshopRun.loader_for(package))
		_kept[key] = v
	return _kept[key]


static func forget() -> void:
	_kept.clear()


## JSON values as content values: whole numbers as ints, others as decimal
## strings (the content's fixed-point form).
static func plain(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			return int(v) if v == floorf(v) else decimal(WorkshopScenario.milli(v))
		TYPE_DICTIONARY:
			var out := {}
			for k: Variant in v:
				out[str(k)] = plain(v[k])
			return out
		TYPE_ARRAY:
			return (v as Array).map(plain)
	return v


## Thousandths as a decimal string: 1250 -> "1.25".
static func decimal(m: int) -> String:
	@warning_ignore("integer_division")
	var s := "%s%d.%03d" % ["-" if m < 0 else "", absi(m) / 1000, absi(m) % 1000]
	return s.rstrip("0").trim_suffix(".")


## Every number and choice behind `sc`'s variant, by template:
## [{id, kind, name, fields: [field]}], a field being {id (template), path
## ("fire/discipline_pct"), label, type ("int", "fixed", "bool", "choice"),
## value (null: unset, the default rules), tuned (the scenario changes it),
## from (the template that sets it), unit, min, max, choices, unbuilt
## (choice -> the bead that builds it)}]. Empty when the package is broken.
static func groups(sc: WorkshopScenario, variant: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not sc.is_valid() or not WorkshopRun.loader_for(sc.package).is_valid():
		return out
	var tune := sc.tune_of(variant)
	var c := content(sc.package, tune)
	var t := c.templates if c.errors.is_empty() else WorkshopRun.loader_for(sc.package).templates
	for id in _in_play(t, sc):
		var fields: Array[Dictionary] = []
		var kind := t.kind_of(id)
		_walk(t, id, DataSchema.KINDS[kind], t.values_of(id), "", tune.get(id), fields)
		if kind == "behaviour":
			_walk_components(t, id, tune.get(id, {}), fields)
		if not fields.is_empty():
			out.append({"id": id, "kind": kind, "name": str(t.values_of(id).get("name", id)), "fields": fields})
	return out


## The templates the scenario's battle reads, in KINDS order: its ruleset, its
## squads, and everything they name.
static func _in_play(t: TemplateTable, sc: WorkshopScenario) -> PackedStringArray:
	var seen := {}
	var todo: Array[String] = []
	if t.has(sc.map):
		todo.append(str(t.values_of(sc.map).get("ruleset", "")))
	for s: Dictionary in sc.squads:
		todo.append(s["squad"])
	while not todo.is_empty():
		var id: String = todo.pop_front()
		if seen.has(id) or not t.has(id) or not t.kind_of(id) in KINDS:
			continue
		seen[id] = true
		var v := t.values_of(id)
		for m: Dictionary in v.get("members", []):
			todo.append(str(m.get("unit", "")))
		for b: Variant in (v.get("behaviours", {}) as Dictionary).values():
			todo.append(str(b))
		for k: String in ["unit", "movement", "weapon", "defense"]:
			if typeof(v.get(k)) == TYPE_STRING:
				todo.append(v[k])
	var out := PackedStringArray()
	for kind in KINDS:
		for id: String in seen:
			if t.kind_of(id) == kind:
				out.append(id)
	return out


## Adds the fields of an object: its numbers, switches and named choices, and
## those of the objects and maps inside it. Free text, art and references
## between templates are not numbers and are left out.
static func _walk(t: TemplateTable, id: String, spec: Dictionary, values: Dictionary, prefix: String, tuned: Variant, out: Array[Dictionary]) -> void:
	for f: String in spec:
		var fs: Dictionary = spec[f]
		if not fs.get("look", false):
			_add(t, id, fs, values.get(f), prefix + f, _inside(tuned, f), out)


static func _add(t: TemplateTable, id: String, fs: Dictionary, v: Variant, path: String, tuned: Variant, out: Array[Dictionary]) -> void:
	var type: String = fs["type"]
	if type.begins_with("obj:"):
		_walk(t, id, DataSchema.OBJECTS[type.substr(4)], v if v is Dictionary else {}, path + "/", tuned, out)
	elif type.begins_with("map:"):
		var inner := fs.duplicate()
		inner["type"] = type.substr(4)
		inner.erase("keys")
		var now: Dictionary = v if v is Dictionary else {}
		for k: String in (DataSchema.keys_of(fs) if fs.has("keys") else now.keys()):
			_add(t, id, inner, now.get(k), path + "/" + k, _inside(tuned, k), out)
	elif type.begins_with("list:"):
		var inner := fs.duplicate()
		inner["type"] = type.substr(5)
		if inner["type"] in ["int", "fixed"] and v is Array:
			for i in (v as Array).size():
				_add(t, id, inner, v[i], "%s/%d" % [path, i], tuned, out)
	elif type in ["int", "fixed", "bool"] or (type == "string" and fs.has("enum")):
		out.append(_field(t, id, fs, v, path, tuned != null))


static func _walk_components(t: TemplateTable, id: String, tuned: Dictionary, out: Array[Dictionary]) -> void:
	var list: Array = t.values_of(id).get("components", [])
	for i in list.size():
		var c: Dictionary = list[i]
		var spec: Dictionary = DataSchema.BEHAVIOUR_COMPONENTS.get(c.get("c"), {})
		for f: String in spec:
			var field := _field(t, id, spec[f], c.get(f), "components/%d/%s" % [i, f], tuned.has("components"))
			field["label"] = "%s/%s" % [c["c"], f]
			out.append(field)


static func _field(t: TemplateTable, id: String, fs: Dictionary, v: Variant, path: String, tuned: bool) -> Dictionary:
	var type: String = fs["type"]
	var choices := []
	if type == "bool":
		choices = ["true", "false"]
	elif type == "string":
		choices = DataSchema.enum_of(fs)
	var unbuilt := {}
	if t.kind_of(id) == "ruleset":
		for c: String in choices:
			var bead: String = Mf1Switches.UNBUILT.get("%s=%s" % [path.replace("/", "."), c], "")
			if not bead.is_empty():
				unbuilt[c] = bead
	return {"id": id, "path": path, "label": path, "type": "choice" if type == "string" else type, "value": v, "tuned": tuned,
		"from": t.provenance(id, path), "unit": fs.get("unit", ""), "min": fs.get("min"), "max": fs.get("max"),
		"choices": choices, "unbuilt": unbuilt}


static func _inside(tuned: Variant, key: String) -> Variant:
	return (tuned as Dictionary).get(key) if tuned is Dictionary else tuned


## Text typed for `field` as a content value: {"value", "error"}. "" goes back
## to the default (null).
static func parse(field: Dictionary, text: String) -> Dictionary:
	var s := text.strip_edges()
	if s.is_empty():
		return {"value": null, "error": ""}
	match String(field["type"]):
		"bool":
			return {"value": s == "true", "error": "" if s in ["true", "false"] else "must be true or false"}
		"choice":
			return {"value": s, "error": "" if s in field["choices"] else "must be one of %s" % ", ".join(field["choices"])}
		"int":
			if not s.is_valid_int():
				return {"value": null, "error": "must be a whole number"}
			return {"value": s.to_int(), "error": _bounds(field, Fixed.from_int(s.to_int()))}
	var r := Fixed.parse_decimal(s)
	if not r["ok"]:
		return {"value": null, "error": "must be a number"}
	return {"value": s.to_int() if s.is_valid_int() else s, "error": _bounds(field, r["value"])}


static func _bounds(field: Dictionary, v: int) -> String:
	if field["min"] != null and v < Fixed.from_int(field["min"]):
		return "must be at least %d" % field["min"]
	if field["max"] != null and v > Fixed.from_int(field["max"]):
		return "must be at most %d" % field["max"]
	return ""


## `tune` with the value at `path` of template `id` set. A list is replaced
## whole (that is how content merges), so a value inside one brings the rest
## of it from `t`, the content as it stands.
static func with_value(tune: Dictionary, t: TemplateTable, id: String, path: String, value: Variant) -> Dictionary:
	var out := tune.duplicate(true)
	if not out.has(id):
		out[id] = {}
	var into: Dictionary = out[id]
	var now: Variant = t.values_of(id)
	var keys := path.split("/")
	for i in keys.size():
		var k := keys[i]
		if i == keys.size() - 1:
			into[k] = value
			break
		now = (now as Dictionary).get(k) if now is Dictionary else null
		if now is Array:
			var list: Array = (now as Array).duplicate(true)
			_set_in(list, keys.slice(i + 1), value)
			into[k] = list
			break
		if not into.get(k) is Dictionary:
			into[k] = {}
		into = into[k]
	return out


## `tune` with what ruleset `id` lacks for the switch at `path` to run with
## `value` (Mf1Switches.NEEDS): the other switches it needs, and the numbers
## its package doesn't give, from core's ruleset. {tune, also: the paths set}.
static func with_needs(tune: Dictionary, t: TemplateTable, id: String, path: String, value: Variant) -> Dictionary:
	var out := {"tune": tune, "also": PackedStringArray()}
	if not t.has(id) or t.kind_of(id) != "ruleset":
		return out
	var need: Dictionary = Mf1Switches.NEEDS.get("%s=%s" % [path.replace("/", "."), value], {})
	var core: Dictionary = WorkshopRun.loader_for("core").templates.values_of("standard")
	var now: Dictionary = t.values_of(id).duplicate(true)
	_merge(now, tune.get(id, {}))
	for f: String in need.get("fill", []):
		var at := f.replace(".", "/")
		_fill(out, t, id, at, _at(core, at), _at(now, at), path)
	for f: String in need.get("set", {}):
		var at := f.replace(".", "/")
		if _at(now, at) != need["set"][f]:
			out["tune"] = with_value(out["tune"], t, id, at, need["set"][f])
			if not at in out["also"]:
				out["also"].append(at)
	return out


## Sets what `from` has and `now` lacks at `path`, field by field. The switch
## being set is left alone.
static func _fill(out: Dictionary, t: TemplateTable, id: String, path: String, from: Variant, now: Variant, switch: String) -> void:
	if from is Dictionary and now is Dictionary:
		for k: String in from:
			_fill(out, t, id, path + "/" + k, from[k], now.get(k), switch)
	elif now == null and from != null and path != switch:
		out["tune"] = with_value(out["tune"], t, id, path, from.duplicate(true) if from is Dictionary or from is Array else from)
		out["also"].append(path)


static func _at(d: Variant, path: String) -> Variant:
	for k in path.split("/"):
		d = (d as Dictionary).get(k) if d is Dictionary else null
	return d


static func _merge(into: Dictionary, over: Dictionary) -> void:
	for k: String in over:
		if into.get(k) is Dictionary and over[k] is Dictionary:
			_merge(into[k], over[k])
		else:
			into[k] = over[k]


static func _set_in(list: Array, keys: PackedStringArray, value: Variant) -> void:
	var i := keys[0].to_int()
	if keys.size() == 1:
		list[i] = value
		return
	var item: Dictionary = list[i]
	if value == null:
		item.erase(keys[1])
	else:
		item[keys[1]] = value


## `tune` without its change at `path` of `id` (back to the package's value).
static func without(tune: Dictionary, id: String, path: String) -> Dictionary:
	var out := tune.duplicate(true)
	_drop(out, PackedStringArray([id]) + path.split("/"))
	return out


static func _drop(d: Dictionary, keys: PackedStringArray) -> void:
	if not d.has(keys[0]):
		return
	if keys.size() == 1 or not d[keys[0]] is Dictionary:
		d.erase(keys[0])
		return
	_drop(d[keys[0]], keys.slice(1))
	if (d[keys[0]] as Dictionary).is_empty():
		d.erase(keys[0])
