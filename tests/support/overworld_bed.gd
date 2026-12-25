extends RefCounted
## A small overworld for rule tests: the rules fixture with a test's own
## changes laid over it, on an open field (plains, base cost 10) unless the
## test names another map. The numbers a rule is checked with then stand in
## the test, not in the fixture. Use it with
## `const Bed := preload("res://tests/support/overworld_bed.gd")`.

const FIXTURE := "res://tests/fixtures/rules"
const W := 16
const H := 12

static var _loader: PackageLoader


## Rules for `map` with `changes` laid over the fixture: template ID ->
## values that replace its own.
static func rules(changes: Dictionary = {}, map: String = "bed") -> OverworldRules:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray([FIXTURE]))
	var defs := _loader.defs.duplicate(true)
	defs.append({"id": "bed", "kind": "overworld_map", "values": {"width": W, "height": H, "base_move_cost": 10,
		"battle_scenario": "ow_field", "battleforce": {"squads": 3, "value": 250},
		"passes": [{"op": "fill", "feature": "hex_plains"}]}})
	defs.append({"id": "bed_officers", "kind": "name_pool", "values": {"names": ["Ada", "Bo", "Cy"]}})
	defs.append({"id": "bed_places", "kind": "name_pool", "values": {"names": ["Ash", "Elm"], "endings": ["ford", "wick"]}})
	for id: String in changes:
		for d: Dictionary in defs:
			if d["id"] == id:
				(d["values"] as Dictionary).merge(changes[id], true)
	var t := TemplateTable.build(defs)
	assert(t.is_valid(), "; ".join(t.errors))
	var r := OverworldRules.compile(t, map, _loader.data_hash)
	assert(r.is_valid(), "; ".join(r.errors))
	return r


static func state(r: OverworldRules) -> OverworldState:
	return OverworldState.create(1, r, 7)


static func plot(col: int, row: int) -> int:
	return Hex.plot(col, row, W)


static func route(cells: Array) -> PackedInt64Array:
	var out := PackedInt64Array()
	for c: Vector2i in cells:
		out.append(plot(c.x, c.y))
	return out


static func commander(s: OverworldState, player: int, col: int, row: int, kind: String = "field_commander") -> int:
	return Commanders.spawn(s, player, kind, plot(col, row))


## Adds a feature, owned by `owner` (0 = nobody). Returns its ID.
static func feature(s: OverworldState, id: String, col: int, row: int, owner: int = 0) -> int:
	var fid := s.add_feature(plot(col, row), s.rules.feature_index(id))
	if owner > 0:
		s.features.set_value(fid, &"owner", owner)
	return fid


static func owner_of(s: OverworldState, fid: int) -> int:
	return s.features.get_value(fid, &"owner")


## Events of one type, in order.
static func of(events: Array[SimEvent], type: StringName) -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	out.assign(events.filter(func(e: SimEvent) -> bool: return e.type == type))
	return out
