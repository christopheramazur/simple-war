extends RefCounted
## Mock: the battle view's detail by zoom (sw-iqil). Far: a squad is one
## counter over a dot per unit. Mid: each unit is its still icon. Near:
## soldiers are animated, the rifle a layer baked over the body (`hx art
## layers`, `hx art port --layers`); a heavy weapons team's gunners keep
## their icons until the LMG is painted. Render with
## `hx godot mock res://src/presentation/mocks/battle_lod_mock.gd`.

const SCENARIO: Dictionary = {
	"id": "battle_lod_mock",
	"component": "orders",
	"doc": "Mock scene for the battle view's levels of detail.",
	"status": "pending",
	"package": "core",
	"map": "duel_crossroads",
	"seed": 1,
	"turns": 1,
	"squads": [
		{"key": "rifles", "player": 1, "squad": "rifle_squad", "at": [120, 108], "facing": 0},
		{"key": "heavy", "player": 1, "squad": "heavy_weapons_team", "at": [112, 120], "facing": 0},
		{"key": "foe", "player": 2, "squad": "rifle_squad", "at": [168, 110], "facing": 180},
	],
	"script": {"1": [{"squad": "rifles", "type": "attack", "target": "foe"}, {"squad": "foe", "type": "attack", "target": "rifles"}]},
	"probes": [],
}


static func build() -> Control:
	var sc := WorkshopScenario.from_dict(SCENARIO, "battle_lod_mock")
	var run := WorkshopRun.execute(sc, WorkshopScenario.BASE, true, true)
	var root := HBoxContainer.new()
	root.custom_minimum_size = Vector2(1560, 560)
	if not run.is_ok():
		var err := Label.new()
		err.text = "\n".join(run.errors)
		root.add_child(err)
		return root
	var obs := BattleSession.observe_state(run.state, Perspective.omniscient())
	var loader := WorkshopRun.loader_for("core")
	var at := Vector2(140, 76)
	for s: Dictionary in obs["squads"]:
		if int(s["player"]) == 1 and s["template"] == "rifle_squad":
			at = Vector2(s["x"], s["y"]) / ContextView.ONE
	for lay: Dictionary in [{"title": "far: squad counters", "zoom": 1.0}, {"title": "mid: unit icons", "zoom": 3.5},
			{"title": "near: animated soldiers", "zoom": 11.0}]:
		var v := ContextView.new()
		v.art = ArtSet.core()
		v.terrain_colors = ContextView.feature_colors(loader.templates)
		v.custom_minimum_size = Vector2(520, 560)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.title = lay["title"]
		root.add_child(v)
		v.show_battle(obs, {"terrain": run.rules})
		if lay["zoom"] > 1.0:
			v.set_camera(lay["zoom"], at)
	return root
