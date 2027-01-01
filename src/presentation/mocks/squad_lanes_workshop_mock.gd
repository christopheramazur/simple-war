extends RefCounted
## Mock: the workshop on mf1_squad_lanes (sw-ln92.8), late in the first turn, with
## the slots and lanes layers on: squads that have arranged themselves.
## Render with `hx godot mock res://src/presentation/mocks/squad_lanes_workshop_mock.gd`.


static func build() -> Control:
	var w := (load("res://src/presentation/workshop/behaviour_workshop.tscn") as PackedScene).instantiate() as BehaviourWorkshop
	w.custom_minimum_size = Vector2(1600, 900)
	w.ready.connect(_open.bind(w))
	return w


static func _open(w: BehaviourWorkshop) -> void:
	w.load_scenario("res://data/sim/workshop/mf1_squad_lanes.json", WorkshopScenario.BASE, 190)
	for layer in DebugOverlay.LAYERS:
		w.overlay.set_layer(layer, layer in ["lanes", "footprints", "slots"])
	w.view.set_camera(4.2, Vector2(90, 45), false)
