class_name WorkshopCrowd
extends RefCounted
## The crowd form of a workshop grid (sw-ln92.4): squads placed and sent by a
## pattern round one point, for WorkshopGrid. Nobody is armed, so only the
## movement rules decide what happens. Each cell is an ordinary scenario; the
## format is in data/sim/workshop/README.md (Grids).
##
## Patterns, all round `at`, `distance` metres out:
##   cross     two streams through each other, the second `angle` degrees round
##   through   from all round to the far side, all through the middle
##   converge  from all round to the middle
##   scatter   from one clump in the middle outwards, over each other's ways
## `door` builds a wall across the first stream with an opening that wide.

const PATTERNS: Array[String] = ["cross", "through", "converge", "scatter"]
const AXES: Array[String] = ["pattern", "squads", "sizes", "side", "distance", "angle", "door", "lead"]
const FIELDS: Array[String] = ["at", "unit", "templates", "run", "pattern", "squads", "sizes", "side", "distance", "angle", "door", "lead"]
## The templates that carry the sizes of a mixed crowd, one each.
const TEMPLATES: Array[String] = ["rifle_squad", "scout_team", "marksman_team", "rocket_team", "assault_squad", "engineer_team"]
const DEFAULTS: Dictionary = {"pattern": "cross", "squads": 2, "sizes": [1], "side": "friends", "distance": 15, "angle": 90, "door": 0, "lead": 0}
## How measures over all squads become one number; others add up.
const WORST: Array[String] = ["arrival", "stretch"]
const MEAN: Array[String] = ["path_ratio", "turning"]


static func problems(d: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var c: Variant = d["crowd"]
	if not c is Dictionary:
		return PackedStringArray(["crowd: must be an object"])
	for k: String in c:
		if not k in FIELDS:
			out.append("crowd.%s: unknown field (known: %s)" % [k, ", ".join(FIELDS)])
	if not c.get("at") is Array or (c["at"] as Array).size() != 2:
		out.append("crowd.at: must be [x, y] in metres")
	for v: Variant in [c.get("pattern", "cross")] + (d.get("axes", {}) as Dictionary).get("pattern", []):
		if not v in PATTERNS:
			out.append("pattern: '%s' is not one of %s" % [v, ", ".join(PATTERNS)])
	for v: Variant in [c.get("sizes", [1])] + (d.get("axes", {}) as Dictionary).get("sizes", []):
		if not v is Array or (v as Array).is_empty() or (v as Array).size() > TEMPLATES.size():
			out.append("sizes: must be a list of 1 to %d unit counts" % TEMPLATES.size())
	return out


## The scenario of one cell; `v` its axis values.
static func cell(d: Dictionary, name: String, v: Dictionary) -> Dictionary:
	var spec: Dictionary = DEFAULTS.merged(d["crowd"], true).merged(v, true)
	var tune: Dictionary = (d.get("tune", {}) as Dictionary).duplicate(true)
	for a: String in v:
		if a.contains("/"):
			WorkshopGrid._tune(tune, a, v[a])
	var sizes: Array = spec["sizes"]
	var names: Array = spec.get("templates", TEMPLATES)
	for i in sizes.size():
		WorkshopGrid._tune(tune, "%s/members" % names[i], [{"unit": spec.get("unit", "trooper"), "count": sizes[i]}])
		WorkshopGrid._tune(tune, "%s/formation" % names[i], {"shape": "blob"})
	var c := Vector2(spec["at"][0], spec["at"][1])
	var door := int(spec["door"])
	if door > 0:
		var top := int(c.y) - door / 2
		WorkshopGrid._tune(tune, "%s/cells" % str(d.get("ground", "crossroads_map")),
			[{"feature": "wall", "x": int(c.x) - 1, "y": 0, "w": 2, "h": top},
			{"feature": "wall", "x": int(c.x) - 1, "y": top + door, "w": 2, "h": 150 - top - door}])
	var squads := []
	var orders := []
	var probes := []
	var n := int(spec["squads"])
	var far := float(spec["distance"])
	var widest := 0.0
	for size: Variant in sizes:
		widest = maxf(widest, ceilf(sqrt(float(size))) * 3.0)
	for i in n:
		var from := c
		var to := c
		var second := i % 2 == 1
		match str(spec["pattern"]):
			"cross":
				var way := _dir(float(spec["angle"]) if second else 0.0)
				var row := i / 2
				var rows := (n + (0 if second else 1)) / 2
				var side := Vector2(-way.y, way.x) * (row - (rows - 1) / 2.0) * widest
				# `lead`: how much farther out the second stream starts.
				from = c - way * (far + (float(spec["lead"]) if second else 0.0)) + side
				to = c + way * far + side
			"through":
				var way := _dir(360.0 * i / n)
				from = c + way * far
				to = c - way * far
			"converge":
				from = c + _dir(360.0 * i / n) * far
			"scatter":
				var across := ceili(sqrt(float(n)))
				from = c + Vector2(i % across - (across - 1) / 2.0, i / across - (across - 1) / 2.0) * widest
				to = c + _dir(137.0 * i) * far
		var key := "s%d" % (i + 1)
		var foe := str(spec["side"]) == "foes" and second
		var face := rad_to_deg((to - from).angle()) if to.distance_to(from) > 0.1 else 0.0
		squads.append({"key": key, "player": 2 if foe else 1, "squad": names[i % sizes.size()], "at": _mm(from),
			"facing": fposmod(roundf(face), 360.0), "dummy": {"armed": false, "hp": 1000}})
		orders.append({"squad": key, "type": "move", "x": _mm(to)[0], "y": _mm(to)[1], "run": bool(spec.get("run", false))})
		for m: Dictionary in d.get("measure", []):
			var p := m.duplicate(true)
			p["id"] = "%s@%s" % [m["id"], key]
			p["squad"] = key
			probes.append(p)
	# Somebody has to be there for the other side, or the battle is over.
	squads.append({"key": "far", "player": 2, "squad": "mortar_team", "at": d.get("far", [292, 8]), "facing": 180,
		"dummy": {"armed": false, "stationary": true}})
	return {"id": "%s#%s" % [d["id"], name], "component": d.get("component", "movement"), "status": "gate", "squads": squads,
		"probes": probes, "tune": tune, "script": {"1": orders}}


## One number per measure from the squads' own: the worst, the mean or the sum.
static func gather(d: Dictionary, values: Dictionary) -> Dictionary:
	var out := {}
	for m: Dictionary in d.get("measure", []):
		var kind := ""
		for k in WorkshopMotion.KINDS:
			if m.has(k):
				kind = k
		var all := []
		var missing := false
		for id: String in values:
			if id.get_slice("@", 0) == m["id"]:
				missing = missing or values[id] == null
				all.append(values[id])
		if all.is_empty() or (missing and kind in WORST):
			out[m["id"]] = null
			continue
		all = all.filter(func(x: Variant) -> bool: return x != null)
		var sum := 0.0
		for x: Variant in all:
			sum += float(x)
		if kind in WORST:
			out[m["id"]] = all.max()
		else:
			out[m["id"]] = snappedf(sum / maxi(all.size(), 1) if kind in MEAN else sum, 0.001)
	return out


## True if two equal enemies on exactly opposed ways still hold each other when
## the cell ends. The rules mean that (GDD 02 §2.16), so its squads need not
## arrive; a deadlock beside it still counts.
static func held_by_lock(d: Dictionary, values: Dictionary) -> bool:
	for m: Dictionary in d.get("measure", []):
		if m.has("locked") and float(values.get(m["id"], 0) if values.get(m["id"]) != null else 0) > 0.0:
			return true
	return false


## Unit vector towards `degrees`, through the simulation's own trigonometry.
static func _dir(degrees: float) -> Vector2:
	var a := WorkshopScenario.to_angle(fposmod(degrees, 360.0))
	return Vector2(float(Fixed.fcos(a)) / Fixed.ONE, float(Fixed.fsin(a)) / Fixed.ONE)


static func _mm(p: Vector2) -> Array:
	return [snappedf(p.x, 0.001), snappedf(p.y, 0.001)]
