extends RefCounted
## Mock: height in the battle view (Creature Arena 05 §6.1, sw-l1su.31). The
## arena field (24 by 16 m) with raised ground: a level 1 plateau and a level 2
## peak. Left: the whole field, with the top-face wash, contours, cliff faces,
## shadows and each unit on its own cell, with its level as a pennant. Right: a
## close-up on the hill with the level labels on, and a creature standing on the
## peak (its feet on the cell, its height unchanged) beside its pennant. Creatures stand still for one turn (no orders).
## Render with `hx godot mock res://src/presentation/mocks/arena_height_mock.gd`.

const SCENARIO: Dictionary = {
	"id": "arena_height_mock",
	"component": "arena",
	"doc": "Mock scene for height in the battle view.",
	"status": "pending",
	"package": "arena",
	"map": "arena_format_2v2",
	"seed": 1,
	"turns": 1,
	"squads": [
		{"key": "cindermole", "player": 1, "squad": "cindermole", "at": [12, 9], "facing": 0, "slot": 1},
		{"key": "tidewisp", "player": 1, "squad": "tidewisp", "at": [4, 10], "facing": 0, "slot": 2},
		{"key": "mossbound", "player": 1, "squad": "mossbound", "at": [2, 14], "facing": 0, "bench": true},
		{"key": "shellguard", "player": 2, "squad": "shellguard", "at": [14, 7], "facing": 180, "slot": 1},
		{"key": "foe_mossbound", "player": 2, "squad": "mossbound", "at": [19, 10], "facing": 180, "slot": 2},
		{"key": "foe_tidewisp", "player": 2, "squad": "tidewisp", "at": [21, 14], "facing": 180, "bench": true},
	],
	"script": {},
	"probes": [],
}


static func build() -> Control:
	var sc := WorkshopScenario.from_dict(SCENARIO, "arena_height_mock")
	var run := WorkshopRun.execute(sc, WorkshopScenario.BASE, true, true)
	var root := HBoxContainer.new()
	root.custom_minimum_size = Vector2(1500, 640)
	if not run.is_ok():
		var err := Label.new()
		err.text = "\n".join(run.errors)
		root.add_child(err)
		return root
	var obs := BattleSession.observe_state(run.state, Perspective.omniscient())
	var loader := WorkshopRun.loader_for("arena")
	var layouts: Array = [
		{"title": "arena field, heights on", "zoom": 1.0, "centre": Vector2(12, 8), "numbers": false},
		{"title": "the hill, close up, level labels", "zoom": 2.6, "centre": Vector2(12, 8), "numbers": true},
	]
	for lay: Dictionary in layouts:
		var v := ContextView.new()
		v.art = ArtSet.core()
		v.terrain_colors = ContextView.feature_colors(loader.templates)
		v.custom_minimum_size = Vector2(740, 640)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.title = lay["title"]
		v.show_heights = lay["numbers"]
		root.add_child(v)
		v.show_battle(obs, {"terrain": run.rules})
		if lay["zoom"] > 1.0:
			v.set_camera(lay["zoom"], lay["centre"])
	return root
