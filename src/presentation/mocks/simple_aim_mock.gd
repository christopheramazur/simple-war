extends RefCounted
## Mock: the four simple-aim scenarios side by side as the rifleman walks, with the
## aims and offset layers on (sw-ln92.25). Render with
## `hx godot mock res://src/presentation/mocks/simple_aim_mock.gd`.

const NAMES: Array[String] = ["1_all_magic", "2_recoil", "3_movement", "4_both"]
const FRAME: int = 124


static func build() -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.custom_minimum_size = Vector2(1804, 844)
	for n in NAMES:
		var run := WorkshopRun.execute(WorkshopScenario.find("mf1_aim_simple_" + n), WorkshopScenario.BASE, true, true)
		var v := ContextView.new()
		v.art = BehaviourWorkshop.art_for("firing_range")
		v.terrain_colors = ContextView.feature_colors(WorkshopRun.loader_for("core").templates)
		v.custom_minimum_size = Vector2(900, 420)
		v.title = n.capitalize()
		grid.add_child(v)
		v.show_playback_frame(run.playback(Perspective.omniscient()), FRAME, run.moment(Perspective.omniscient(), FRAME))
		var o := DebugOverlay.new()
		o.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.add_child(o)
		o.attach(v)
		for layer in DebugOverlay.LAYERS:
			o.set_layer(layer, layer in ["aims", "offset_speculative", "offset_recoil", "offset_movement"])
		o.show_frame(run.debug_frames[FRAME])
		# A view has its size once it is laid out.
		v.resized.connect(func() -> void: v.set_camera(2.4, Vector2(145, 70), false))
	return grid
