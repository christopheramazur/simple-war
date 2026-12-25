class_name GroundLayer
extends Control
## The ground under a ContextView: one shaded rect drawn behind everything the
## view draws itself. It is given field textures (a texel per cell or hex) and
## where to put them; it never reads game state.

const BATTLE := preload("res://src/presentation/art/terrain.gdshader")
const HEXES := preload("res://src/presentation/art/hex_ground.gdshader")
## How far a drawn terrain edge may stray from the real one, in pixels.
const STRAY_PX := 6.0

var _battle := ShaderMaterial.new()
var _hexes := ShaderMaterial.new()


func _init() -> void:
	name = "Ground"
	show_behind_parent = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_battle.shader = BATTLE
	_hexes.shader = HEXES
	visible = false


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)


## The battlefield `field` (a texel per metre) over `area`, `k` px a metre.
func show_battle(field: Texture2D, area: Rect2, k: float) -> void:
	material = _battle
	_battle.set_shader_parameter("field", field)
	_battle.set_shader_parameter("cells", field.get_size())
	_battle.set_shader_parameter("warp", clampf(STRAY_PX / maxf(k, 0.1), 0.35, 2.5))
	_battle.set_shader_parameter("wander", clampf(k / 18.0, 0.12, 0.5))
	_battle.set_shader_parameter("crown", clampf(k / 9.0, 0.22, 0.45))
	_place(area)


## The hex map over the whole view: `ground` from HexBoard and `state` from
## HexFog, `o` the first hex's centre, `s` a hex's radius in px.
func show_hexes(ground: Texture2D, state: Texture2D, view: Vector2, o: Vector2, s: float, reach: bool, back: Color) -> void:
	material = _hexes
	for p: Array in [["ground", ground], ["state", state], ["dims", ground.get_size()], ["view", view], ["origin", o],
			["radius", s], ["reach_on", reach], ["backdrop", Vector3(back.r, back.g, back.b)]]:
		_hexes.set_shader_parameter(p[0], p[1])
	var fog := GroundLook.fog()
	for kind: String in ["memory", "survey"]:
		_hexes.set_shader_parameter(kind + "_look", Vector3(fog[kind + "_light"], fog[kind + "_tint"], fog[kind + "_haze"]))
	_place(Rect2(Vector2.ZERO, view))


func _place(r: Rect2) -> void:
	visible = true
	if position != r.position or size != r.size:
		position = r.position
		size = r.size
		queue_redraw()
