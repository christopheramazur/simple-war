extends RefCounted
## Mock: the workshop itself on mf1_aim_characters eight seconds in, with the
## aims, aim_error and pools layers on (sw-ln92.6). Render with
## `hx godot mock res://src/presentation/mocks/aim_workshop_mock.gd`.


static func build() -> Control:
	var w := (load("res://src/presentation/workshop/behaviour_workshop.tscn") as PackedScene).instantiate() as BehaviourWorkshop
	w.custom_minimum_size = Vector2(1600, 900)
	w.ready.connect(_open.bind(w))
	return w


static func _open(w: BehaviourWorkshop) -> void:
	w.load_scenario("res://data/sim/workshop/mf1_aim_characters.json", WorkshopScenario.BASE, 160)
	for layer in DebugOverlay.LAYERS:
		w.overlay.set_layer(layer, layer in ["aims", "aim_error", "pools"])
	w.view.set_camera(2.6, Vector2(76, 100), false)
