extends RefCounted
## Mock: bodies of several parts in the battle view (sw-ln92.5), each from its
## workshop scenario part of the way through: the snake in its bend, the swarm
## round the pillar, the gas cloud over soldiers and the flyer over the wall.
## Render with `hx godot mock res://src/presentation/mocks/unit_bodies_mock.gd`.

const SHOTS: Array = [
	{"id": "mf1_body_snake", "turns": 2, "centre": Vector2(126, 76), "title": "snake in the L-turn"},
	{"id": "mf1_body_swarm", "turns": 1, "centre": Vector2(120, 75), "title": "swarm at the pillar"},
	{"id": "mf1_body_gas", "turns": 2, "centre": Vector2(138, 75), "title": "gas cloud over soldiers"},
	{"id": "mf1_body_flyer", "turns": 1, "from": 106, "centre": Vector2(124, 75), "title": "flyer over the wall"},
]


static func build() -> Control:
	var root := GridContainer.new()
	root.columns = 2
	root.custom_minimum_size = Vector2(1500, 900)
	for shot: Dictionary in SHOTS:
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sim/workshop/%s.json" % shot["id"]))
		data["turns"] = shot["turns"]
		if shot.has("from"):
			data["squads"][0]["at"][0] = shot["from"]
		var run := WorkshopRun.execute(WorkshopScenario.from_dict(data, shot["id"]), WorkshopScenario.BASE, true, true)
		var v := ContextView.new()
		v.art = ArtSet.core()
		v.terrain_colors = ContextView.feature_colors(WorkshopRun.loader_for("core").templates)
		v.custom_minimum_size = Vector2(740, 440)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.title = shot["title"]
		root.add_child(v)
		v.show_battle(BattleSession.observe_state(run.state, Perspective.omniscient()), {"terrain": run.rules})
		v.set_camera(6.0, shot["centre"], false)
	return root
