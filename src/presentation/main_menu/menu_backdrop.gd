class_name MenuBackdrop
extends ColorRect
## The main menu's picture (menu_backdrop.gdshader), filling the screen, and its
## sound.


func _init() -> void:
	name = "Backdrop"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://src/presentation/main_menu/menu_backdrop.gdshader")
	material = m
	resized.connect(func() -> void: m.set_shader_parameter("px", size))


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		SoundDeck.place("menu")
