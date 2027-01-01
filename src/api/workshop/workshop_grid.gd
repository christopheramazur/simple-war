class_name WorkshopGrid
extends RefCounted
## A scenario generator (sw-ln92.2, GDD 05 §5.7): a short description of a
## shooter, a target, what stands between them and what varies, which expands
## into one scenario per combination. Every cell is an ordinary
## WorkshopScenario ("<grid>#<cell>"), so it opens, runs and saves as one.
## The file format is in data/sim/workshop/README.md.

const DIR := "res://data/sim/workshop/grids"
const FIELDS: Array[String] = ["id", "component", "doc", "package", "map", "open", "seed", "turns", "turn_s",
	"shooter", "target", "blocker", "unit", "distance", "angle", "order", "axes", "tune", "measure", "friend", "friend_distance", "crowd", "ground", "far", "pace_mps"]
## Axes with a meaning of their own; the SIMPL pools and "<template>/<field>"
## (any tuned value) are axes too.
const AXES: Array[String] = ["units", "weapon", "distance", "angle", "blockers", "pools", "target_moves", "own_moves", "friends", "friend_distance"]
## Who of the shooter's side is in its way ("friends" axis), friend_distance from
## it: nobody, one unit crossing, a rank that stands, a squad crossing, a rank
## that fights the target hand to hand, a rank the shooter can't see.
const FRIENDS: Dictionary = {"none": "", "crossing": "one", "rank": "rank", "moving": "rank", "melee": "rank", "invisible": "hidden"}
## How a side moves ("target_moves", "own_moves"): it stands, walks across the
## line of fire, walks toward the other, or zigzags across it.
const MOVES: Array[String] = ["still", "crossing", "approaching", "weaving"]
## The pools the "pools" axis sets together.
const AIM_POOLS: Array[String] = ["instinct", "prowess", "stamina"]
## Seconds one leg of a zigzag takes.
const WEAVE_S: float = 1.0
const MAX_CELLS: int = 400

var path: String = ""
var id: String = ""
var doc: String = ""
var errors: PackedStringArray = PackedStringArray()
## Cell name -> {axis: value}, the last axis turning fastest.
var cells: Dictionary = {}
var axes: Dictionary = {}
var _d: Dictionary = {}


static func load_file(file: String) -> WorkshopGrid:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(file)) if FileAccess.file_exists(file) else null
	var g := from_dict(parsed, file)
	if parsed is Dictionary and g.id != file.get_file().get_basename():
		g._err("id", "'%s' must match the file name" % g.id)
	return g


static func from_dict(d: Variant, label: String = "<grid>") -> WorkshopGrid:
	var g := WorkshopGrid.new()
	g.path = label
	if d is Dictionary:
		g._read(d)
	else:
		g._err("(root)", "no such grid, or not a JSON object")
	return g


static func list(dir: String = DIR) -> PackedStringArray:
	return WorkshopScenario.list(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()


func is_valid() -> bool:
	return errors.is_empty()


func _err(field: String, msg: String) -> void:
	errors.append("%s: %s: %s" % [path, field, msg])


func _read(d: Dictionary) -> void:
	_d = d
	id = str(d.get("id", ""))
	doc = str(d.get("doc", ""))
	for k: String in d:
		if not k in FIELDS:
			_err(k, "unknown field (known: %s)" % ", ".join(FIELDS))
	var crowd := d.has("crowd")
	if crowd:
		for p in WorkshopCrowd.problems(d):
			errors.append("%s: %s" % [path, p])
	for k: String in ["shooter", "target"]:
		if crowd:
			break
		if not d.get(k) is Dictionary or not (d[k] as Dictionary).get("squad") is String:
			_err(k, "must be an object with a squad template ID in 'squad'")
	if d.get("shooter") is Dictionary:
		var at: Variant = d["shooter"].get("at")
		if not at is Array or (at as Array).size() != 2:
			_err("shooter.at", "must be [x, y] in metres")
	if not d.get("axes") is Dictionary or (d["axes"] as Dictionary).is_empty():
		_err("axes", "must be an object {axis: [values]}")
		return
	axes = d["axes"]
	var count := 1
	for a: String in axes:
		if crowd:
			if not a in WorkshopCrowd.AXES and not a.contains("/"):
				_err("axes." + a, "must be %s or <template>/<field>" % ", ".join(WorkshopCrowd.AXES))
		elif not a in AXES and not a in DataSchema.SIMPL and not a.contains("/"):
			_err("axes." + a, "must be %s, a pool (%s) or <template>/<field>" % [", ".join(AXES), ", ".join(DataSchema.SIMPL)])
		if not axes[a] is Array or (axes[a] as Array).is_empty():
			_err("axes." + a, "must be a list of values")
			return
		count *= (axes[a] as Array).size()
		if a.ends_with("_moves"):
			for how: Variant in axes[a]:
				if not how in MOVES:
					_err("axes." + a, "'%s' is not one of %s" % [how, ", ".join(MOVES)])
	if axes.has("friends"):
		for who: Variant in axes["friends"]:
			if not who in FRIENDS:
				_err("axes.friends", "'%s' is not one of %s" % [who, ", ".join(FRIENDS.keys())])
			elif FRIENDS[who] != "" and not (d.get("friend", {}) as Dictionary).has(FRIENDS[who]):
				_err("friend", "needs a squad template in '%s'" % FRIENDS[who])
	if count > MAX_CELLS:
		_err("axes", "%d combinations; at most %d" % [count, MAX_CELLS])
	if axes.has("blockers") and not d.get("blocker") is Dictionary:
		_err("blocker", "the 'blockers' axis needs a blocker squad")
	if axes.has("weapon") and not d.get("unit") is String:
		_err("unit", "the 'weapon' axis needs the unit template that carries it")
	if axes.has("units"):
		if not d.get("unit") is String:
			_err("unit", "the 'units' axis needs the unit template the shooter is made of")
		for k: String in ["target", "blocker"]:
			if d.get(k) is Dictionary and d.get("shooter") is Dictionary and d[k].get("squad") == d["shooter"].get("squad"):
				_err(k + ".squad", "the 'units' axis changes the shooter's squad template: use another one here")
	if is_valid():
		_expand(axes.keys(), 0, {})


func _expand(names: Array, i: int, picked: Dictionary) -> void:
	if i == names.size():
		var parts := PackedStringArray()
		for a: String in picked:
			parts.append("%s=%s" % [a, JsonText.of(picked[a]).trim_prefix("\"").trim_suffix("\"")])
		cells[",".join(parts)] = picked.duplicate()
		return
	for v: Variant in axes[names[i]]:
		picked[names[i]] = v
		_expand(names, i + 1, picked)


## Cell `name` as a scenario; one with errors when the grid or cell is bad.
func scenario(name: String) -> WorkshopScenario:
	var label := "%s#%s" % [path, name]
	if not is_valid() or not cells.has(name):
		var bad := WorkshopScenario.new()
		bad.path = label
		bad.errors = errors if not is_valid() else PackedStringArray(["%s: no such cell (%d: %s, ...)" % [label, cells.size(), cells.keys()[0]]])
		return bad
	if not _d.has("crowd"):
		return WorkshopScenario.from_dict(_cell(name, cells[name]), label)
	var out := WorkshopCrowd.cell(_d, name, cells[name])
	for k: String in ["package", "map", "open", "seed", "turns", "turn_s"]:
		if _d.has(k):
			out[k] = _d[k]
	return WorkshopScenario.from_dict(out, label)


func _cell(name: String, v: Dictionary) -> Dictionary:
	var shooter: Dictionary = (_d["shooter"] as Dictionary).duplicate(true)
	var target: Dictionary = (_d["target"] as Dictionary).duplicate(true)
	var degrees := float(v.get("angle", _d.get("angle", 0)))
	var metres := float(v.get("distance", _d.get("distance", 30)))
	shooter.merge({"key": "shooter", "player": 1, "facing": degrees}, true)
	target.merge({"key": "target", "player": 2, "facing": fposmod(degrees + 180.0, 360.0), "at": _along(degrees, metres)}, true)
	var tune: Dictionary = (_d.get("tune", {}) as Dictionary).duplicate(true)
	var patch: Dictionary = shooter.get("patch", {})
	for a: String in v:
		if a == "units":
			_tune(tune, "%s/members" % shooter["squad"], [{"unit": _d["unit"], "count": v[a]}])
		elif a == "weapon":
			_tune(tune, "%s/weapon" % _d["unit"], v[a])
		elif a in DataSchema.SIMPL:
			patch[a] = v[a]
		elif a == "pools":
			for pool in AIM_POOLS:
				patch[pool] = v[a]
		elif a.contains("/"):
			_tune(tune, a, v[a])
	shooter["patch"] = patch
	var squads := [shooter, target]
	var who := str(v.get("friends", "none"))
	var away := float(v.get("friend_distance", _d.get("friend_distance", 10)))
	if who == "melee":
		away = metres - 1.5
	if who != "none":
		squads.append({"key": "friend", "player": 1, "squad": _d["friend"][FRIENDS[who]], "facing": degrees, "at": _along(degrees, away),
			"dummy": {"armed": false, "stationary": not who in ["crossing", "moving"]}})
	var n := int(v.get("blockers", 0))
	for i in n:
		var b: Dictionary = (_d["blocker"] as Dictionary).duplicate(true)
		b.merge({"key": "blocker_%d" % (i + 1), "player": b.get("player", 1), "facing": degrees,
			"at": _along(degrees, metres * (i + 1) / (n + 1))}, true)
		squads.append(b)
	var out := {"id": "%s#%s" % [id, name], "component": _d.get("component", "grid"), "status": "gate", "squads": squads,
		"probes": _d.get("measure", []), "tune": tune}
	for k: String in ["package", "map", "open", "seed", "turns", "turn_s"]:
		if _d.has(k):
			out[k] = _d[k]
	var order := str(_d.get("order", "attack"))
	if order != "none":
		var o := {"squad": "shooter", "type": order}
		if order == "attack":
			o["target"] = "target"
			o["unchecked"] = true  # beyond sight is a cell too
		elif order != "hold":
			o.merge({"x": target["at"][0], "y": target["at"][1]})
		out["script"] = {"1": [o]}
	for side: Array in [["target", str(v.get("target_moves", "still")), degrees + 180.0, metres], ["shooter", str(v.get("own_moves", "still")), degrees, metres]]:
		if side[1] != "still":
			_moves(out, side[0], side[1], side[2], side[3])
	if who in ["crossing", "moving"]:
		_moves(out, "friend", "crossing", degrees, away)
	return out


## Adds to cell `out` the orders that keep squad `key` moving in the way `how`
## all turn; `degrees` is the way it looks at the other, `metres` away. What
## crosses starts half its way to one side, so the distance stays about the same.
func _moves(out: Dictionary, key: String, how: String, degrees: float, metres: float) -> void:
	var script: Dictionary = out.get("script", {})
	out["script"] = script
	var seconds := float(_d.get("turn_s", 10)) * int(_d.get("turns", 1))
	var pace := float(_d.get("pace_mps", 3))
	var squad: Dictionary
	for s: Dictionary in out["squads"]:
		if s["key"] == key:
			squad = s
	var at := Vector2(squad["at"][0], squad["at"][1])
	var ahead := Vector2(_along(degrees, 1000.0)[0] - _along(0.0, 0.0)[0], _along(degrees, 1000.0)[1] - _along(0.0, 0.0)[1]) / 1000.0
	var across := Vector2(-ahead.y, ahead.x)
	var legs := PackedVector2Array()
	match how:
		"crossing":
			at -= across * pace * seconds / 2.0
			legs.append(at + across * pace * seconds)
		"approaching":
			legs.append(at + ahead * minf(pace * seconds, metres - 3.0))
		"weaving":
			for i in ceili(seconds / WEAVE_S):
				legs.append(at + across * pace * WEAVE_S * (2.0 if i % 2 == 0 else -2.0))
	squad["at"] = [snappedf(at.x, 0.001), snappedf(at.y, 0.001)]
	for i in legs.size():
		var when := "1" if i == 0 else "1@%ss" % String.num(i * WEAVE_S, 2)
		var orders: Array = (script.get(when, []) as Array).filter(func(o: Dictionary) -> bool: return o["squad"] != key)
		orders.append({"squad": key, "type": "move", "x": snappedf(legs[i].x, 0.001), "y": snappedf(legs[i].y, 0.001)})
		script[when] = orders


## The point `metres` from the shooter towards `degrees`, to the millimetre
## (through the sim's own trigonometry, so every machine agrees).
func _along(degrees: float, metres: float) -> Array:
	var a := WorkshopScenario.to_angle(degrees)
	var r := WorkshopScenario.to_fixed(metres)
	var at: Array = _d["shooter"]["at"]
	return [float(at[0]) + WorkshopProbes.milli_of_fixed(Fixed.mul(r, Fixed.fcos(a))) / 1000.0,
		float(at[1]) + WorkshopProbes.milli_of_fixed(Fixed.mul(r, Fixed.fsin(a))) / 1000.0]


static func _tune(tune: Dictionary, at: String, value: Variant) -> void:
	var keys := at.split("/")
	var into := tune
	for i in keys.size() - 1:
		if not into.get(keys[i]) is Dictionary:
			into[keys[i]] = {}
		into = into[keys[i]]
	into[keys[keys.size() - 1]] = value


## The column `timed` adds.
const COST := "move_ms"
## Time the movement system too (workshop_cli --cost).
var timed: bool = false


## Runs one cell: {cell, axes, values (measure id -> JSON value), passed
## (every expectation met), hash, error}.
func run_cell(name: String) -> Dictionary:
	var sc := scenario(name)
	var sim := BattleSim.new()
	sim.runner.profiling = timed
	var run := WorkshopRun.execute(sc, WorkshopScenario.BASE, true, false, sim)
	var row := {"cell": name, "axes": cells.get(name, {}), "values": {}, "passed": true, "hash": run.final_hash,
		"error": "; ".join(run.errors)}
	if not run.is_ok():
		row["passed"] = false
		return row
	for s: Dictionary in sc.squads:
		if s["x"] < 0 or s["y"] < 0 or s["x"] >= Fixed.from_int(run.rules.width) or s["y"] >= Fixed.from_int(run.rules.height):
			row["error"] = "'%s' stands off the map" % s["key"]
			row["passed"] = false
	var missed := []  # kinds of the probes that miss their bound
	for p: Dictionary in sc.probes:
		var m := WorkshopProbes.measure(run, p)
		row["values"][p["id"]] = WorkshopProbes.to_json(p["kind"], m["value"])
		if m["error"] != "" or not WorkshopProbes.check(p["kind"], p["expect"], m["value"]):
			missed.append(p["kind"])
	if _d.has("crowd"):
		row["values"] = WorkshopCrowd.gather(_d, row["values"])
		if WorkshopCrowd.held_by_lock(_d, row["values"]):
			missed = missed.filter(func(kind: String) -> bool: return kind != "arrival")
	row["passed"] = row["passed"] and missed.is_empty()
	if timed:
		for system: String in sim.runner.profile:
			if system.contains("Movement"):
				row["values"][COST] = snappedf(sim.runner.profile[system] / 1000.0 / maxi(run.state.tick, 1), 0.001)
	return row


## The measures' IDs, the result table's columns after the axes.
func measures() -> PackedStringArray:
	var out := PackedStringArray()
	for p: Variant in _d.get("measure", []):
		out.append(str((p as Dictionary).get("id", "")))
	if timed:
		out.append(COST)
	return out


## Rows as an aligned text table.
func table(rows: Array) -> PackedStringArray:
	var head: Array = axes.keys() + Array(measures()) + ["hash"]
	var grid := [head]
	for r: Dictionary in rows:
		var line := []
		for a: String in axes:
			line.append(JsonText.of(r["axes"][a]))
		for m in measures():
			line.append("-" if r["values"].get(m) == null else JSON.stringify(r["values"][m]))
		line.append(String(r["hash"]).left(12) + ("" if r["passed"] else "  FAIL " + String(r["error"])))
		grid.append(line)
	var out := PackedStringArray()
	for line: Array in grid:
		var text := ""
		for c in line.size():
			var w := 0
			for other: Array in grid:
				w = maxi(w, str(other[c]).length())
			text += str(line[c]).rpad(w + 2)
		out.append(text.strip_edges(false, true))
	return out
