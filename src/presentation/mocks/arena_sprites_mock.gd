extends RefCounted
## Mock: creature sprites in the battle view (sw-l1su.51). Cindermole has
## animated art in eight facings (`hx art port`); the creatures without a
## sprite yet keep their dot. Left: the field after two turns. Right: a
## close-up on Cindermole. Render with
## `hx godot mock res://src/presentation/mocks/arena_sprites_mock.gd`.

const SCENARIO: Dictionary = {
	"id": "arena_sprites_mock",
	"component": "arena",
	"doc": "Mock scene for creature sprites in the battle view.",
	"status": "pending",
	"package": "arena",
	"map": "arena_format_2v2",
	"seed": 1,
	"turns": 2,
	"squads": [
		{"key": "cindermole", "player": 1, "squad": "cindermole", "at": [6, 6], "facing": 0, "slot": 1},
		{"key": "tidewisp", "player": 1, "squad": "tidewisp", "at": [4, 10], "facing": 0, "slot": 2},
		{"key": "foe_cindermole", "player": 2, "squad": "cindermole", "at": [17, 6], "facing": 180, "slot": 1},
		{"key": "foe_mossbound", "player": 2, "squad": "mossbound", "at": [19, 10], "facing": 180, "slot": 2},
	],
	"script": {},
	"probes": [],
}


static func build() -> Control:
	var sc := WorkshopScenario.from_dict(SCENARIO, "arena_sprites_mock")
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
	for lay: Dictionary in [{"title": "arena field, creature sprites", "zoom": 1.0}, {"title": "close up", "zoom": 3.0}]:
		var v := ContextView.new()
		v.art = BehaviourWorkshop.art_for("arena")
		v.terrain_colors = ContextView.feature_colors(loader.templates)
		v.custom_minimum_size = Vector2(740, 640)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.title = lay["title"]
		root.add_child(v)
		v.show_battle(obs, {"terrain": run.rules})
		if lay["zoom"] > 1.0:
			var at := Vector2(6, 6)
			for s: Dictionary in obs["squads"]:
				if s["template"] == "cindermole" and int(s["player"]) == 1:
					at = Vector2(s["x"], s["y"]) / ContextView.ONE
			v.set_camera(lay["zoom"], at)
	return root
