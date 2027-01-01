extends RefCounted
## Mock: the workshop on mf1_lanes three seconds in, with the lanes, holds and
## masks layers on (sw-ln92.7): the poor, the ordinary and the skilled team.
## Render with `hx godot mock res://src/presentation/mocks/lanes_workshop_mock.gd`.


static func build() -> Control:
	var w := (load("res://src/presentation/workshop/behaviour_workshop.tscn") as PackedScene).instantiate() as BehaviourWorkshop
	w.custom_minimum_size = Vector2(1600, 900)
	w.ready.connect(_open.bind(w))
	return w


static func _open(w: BehaviourWorkshop) -> void:
	w.load_scenario("res://data/sim/workshop/mf1_lanes.json", WorkshopScenario.BASE, 62)
	for layer in DebugOverlay.LAYERS:
		w.overlay.set_layer(layer, layer in ["lanes", "footprints", "masks"])
	w.view.set_camera(3.7, Vector2(77, 85), false)
