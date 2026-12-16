class_name BattleTerrains
extends RefCounted
## Compiles a battle's features and terrain into BattleRules (GDD 03 §3.2):
## the feature table (cover, concealment, line of sight, impassable), the
## terrain and facing grids sized from the scenario's map or its own width and
## height, and battle-map rasters (cells that paint a feature, or stamp another
## map, turned by quarter turns). Writes only the terrain fields of the rules
## it is given; BattleRules stays the facade.


## Features, one row per feature template (ids sorted by the caller).
static func compile_features(r: BattleRules, t: TemplateTable, ids: PackedStringArray) -> void:
	for tid in ids:
		var v := t.values_of(tid)
		r.feature_ids.append(tid)
		# Blocking weight per cell crossed (sw-l1su.25): an opaque feature
		# blocks on its own, however thin; others count toward LOS_DEPTH.
		r.f_blocks_los.append(BattleRules.LOS_DEPTH + 1 if v.get("opaque", false) else (1 if v.get("blocks_los", false) else 0))
		r.f_impassable.append(1 if v.get("impassable", false) else 0)
		r.f_cover_evasion.append(int(v.get("cover_evasion_pct", 0)))
		r.f_concealment.append(int(v.get("concealment_pct", 0)))
		r.f_hp.append(int(v.get("hp", 0)))
		r.f_cost_pct.append(int(v.get("cost_pct", -1)))
		r.f_hp_shared.append(1 if v.get("hp_shared", false) else 0)
		r.f_life_turns.append(int(v.get("lifetime_turns", 0)))
	for tid in ids:
		r.f_breaks_to.append(ids.find(str(t.values_of(tid).get("breaks_to", ""))))


## Sizes and fills the terrain from the scenario's `map`, or from its own
## width, height and terrain_default. False (with an error) if it has neither.
static func compile_terrain(r: BattleRules, t: TemplateTable, sc: Dictionary) -> bool:
	var base := ""
	var map_id := String(sc.get("map", ""))
	var before := r.errors.size()
	if map_id != "":
		for f: String in ["width", "height", "terrain_default"]:
			if sc.has(f):
				r.errors.append("scenario '%s': '%s' comes from its map '%s'; remove it" % [r.scenario_id, f, map_id])
		var m := t.values_of(map_id)
		r.width = int(m["width"])
		r.height = int(m["height"])
		base = m["base"]
	else:
		for f: String in ["width", "height", "terrain_default"]:
			if not sc.has(f):
				r.errors.append("scenario '%s': needs a 'map', or '%s'" % [r.scenario_id, f])
		if r.errors.size() > before:
			return false
		r.width = int(sc["width"])
		r.height = int(sc["height"])
		base = sc["terrain_default"]
	r.terrain.resize(r.width * r.height)
	r.terrain.fill(r.feature_ids.find(base))
	r.facing.resize(r.width * r.height)
	r.facing.fill(0)
	if map_id != "":
		var grid := raster_map(r, t, map_id, PackedStringArray())
		if not grid.is_empty():
			blit(r, grid, 0, 0)
		Elevation.compile_layer(r, grid)
	else:
		Elevation.compile_layer(r, {})
	return true


## A battle map's own entries drawn on a grid of its size: {w, h, feature
## (-1 = not painted, so a stamp leaves what is under it), facing, elev (the
## level an `elevation` entry set, -1 = not set; 05 §3.2)}. Its `base` is not
## drawn. `chain` is the maps being stamped, outermost first.
static func raster_map(r: BattleRules, t: TemplateTable, map_id: String, chain: PackedStringArray) -> Dictionary:
	if chain.has(map_id):
		r.errors.append("battle map '%s' stamps itself (%s)" % [map_id, " > ".join(chain)])
		return {}
	if chain.size() > BattleRules.MAX_STAMP_DEPTH:
		r.errors.append("battle map stamps nest deeper than %d (%s > %s)" % [BattleRules.MAX_STAMP_DEPTH, " > ".join(chain), map_id])
		return {}
	var m := t.values_of(map_id)
	var w := int(m["width"])
	var h := int(m["height"])
	var feat := PackedInt32Array()
	feat.resize(w * h)
	feat.fill(-1)
	var face := PackedByteArray()
	face.resize(w * h)
	var elev := PackedInt32Array()
	elev.resize(w * h)
	elev.fill(-1)
	var inner := chain.duplicate()
	inner.append(map_id)
	var cells: Array = m.get("cells", [])
	for i in cells.size():
		var c: Dictionary = cells[i]
		# An elevation entry (05 §3.2) sets the level of its rectangle and
		# paints no feature (Elevation.compile_layer reads it, sw-l1su.30).
		if c.has("elevation") and not c.has("feature") and not c.has("stamp"):
			var level := int(c["elevation"])
			for y in range(int(c["y"]), mini(int(c["y"]) + int(c.get("h", 1)), h)):
				for x in range(int(c["x"]), mini(int(c["x"]) + int(c.get("w", 1)), w)):
					elev[y * w + x] = level
			continue
		if c.has("feature") == c.has("stamp"):
			r.errors.append("battle map '%s': cells/%d needs exactly one of 'feature' and 'stamp'" % [map_id, i])
			continue
		if c.has("feature"):
			fill(feat, face, w, h, c, r.feature_ids.find(c["feature"]), DataSchema.FACINGS.find(c.get("facing", "")) + 1)
			continue
		var degrees := int(c.get("rotate", 0))
		if degrees % 90 != 0:
			r.errors.append("battle map '%s': cells/%d 'rotate' must be 0, 90, 180 or 270" % [map_id, i])
			continue
		var stamp := raster_map(r, t, c["stamp"], inner)
		if stamp.is_empty():
			continue
		stamp = turned(stamp, degrees / 90)
		var sw: int = stamp["w"]
		var sfeat: PackedInt32Array = stamp["feature"]
		var sface: PackedByteArray = stamp["facing"]
		var selev: PackedInt32Array = stamp["elev"]
		for sy in int(stamp["h"]):
			var y := int(c["y"]) + sy
			if y >= h:
				break
			for sx in sw:
				var x := int(c["x"]) + sx
				if x < w and sfeat[sy * sw + sx] >= 0:
					feat[y * w + x] = sfeat[sy * sw + sx]
					face[y * w + x] = sface[sy * sw + sx]
				if x < w and selev[sy * sw + sx] >= 0:
					elev[y * w + x] = selev[sy * sw + sx]
	return {"w": w, "h": h, "feature": feat, "facing": face, "elev": elev}


## Paints one rectangle entry (x, y, optional w and h) onto a grid, clipped
## to it. `feat` is a PackedByteArray or PackedInt32Array.
static func fill(feat: Variant, face: PackedByteArray, w: int, h: int, c: Dictionary, feature: int, facing_value: int) -> void:
	for y in range(int(c["y"]), mini(int(c["y"]) + int(c.get("h", 1)), h)):
		for x in range(int(c["x"]), mini(int(c["x"]) + int(c.get("w", 1)), w)):
			feat[y * w + x] = feature
			face[y * w + x] = facing_value


## A raster turned clockwise by quarter turns (y runs down). Facings turn too.
static func turned(grid: Dictionary, quarter_turns: int) -> Dictionary:
	var out := grid
	for _i in quarter_turns % 4:
		var w: int = out["w"]
		var h: int = out["h"]
		var feat: PackedInt32Array = out["feature"]
		var face: PackedByteArray = out["facing"]
		var nfeat := PackedInt32Array()
		nfeat.resize(w * h)
		var nface := PackedByteArray()
		nface.resize(w * h)
		var elev: PackedInt32Array = out.get("elev", PackedInt32Array())
		var nelev := PackedInt32Array()
		nelev.resize(elev.size())
		for y in h:
			for x in w:
				# (x, y) goes to (h - 1 - y, x) on a grid h wide and w tall.
				var to := x * h + (h - 1 - y)
				nfeat[to] = feat[y * w + x]
				var f := face[y * w + x]
				nface[to] = 0 if f == 0 else f % 4 + 1
				if not elev.is_empty():
					nelev[to] = elev[y * w + x]
		out = {"w": h, "h": w, "feature": nfeat, "facing": nface}
		if not elev.is_empty():
			out["elev"] = nelev
	return out


## Copies a raster's painted cells onto the battlefield at x, y.
static func blit(r: BattleRules, grid: Dictionary, at_x: int, at_y: int) -> void:
	var w: int = grid["w"]
	var feat: PackedInt32Array = grid["feature"]
	var face: PackedByteArray = grid["facing"]
	for gy in int(grid["h"]):
		for gx in w:
			if feat[gy * w + gx] >= 0 and at_x + gx < r.width and at_y + gy < r.height:
				r.terrain[(at_y + gy) * r.width + at_x + gx] = feat[gy * w + gx]
				r.facing[(at_y + gy) * r.width + at_x + gx] = face[gy * w + gx]
