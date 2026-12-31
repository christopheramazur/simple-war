class_name GroundLayer
extends Control
## The ground under a ContextView: one shaded rect drawn behind everything the
## view draws itself. It is given field textures (a texel per cell or hex) and
## where to put them; it never reads game state.

const BATTLE := preload("res://src/presentation/art/terrain.gdshader")
const HEXES := preload("res://src/presentation/art/hex_ground.gdshader")
## How far a drawn terrain edge may stray from the real one, in pixels.
const STRAY_PX := 6.0
## Corners along a side of the noise texture (GRAIN in ground.gdshaderinc).
const GRAIN: int = 256

static var _grain: ImageTexture

var _battle := ShaderMaterial.new()
var _hexes := ShaderMaterial.new()


func _init() -> void:
	name = "Ground"
	show_behind_parent = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_battle.shader = BATTLE
	_hexes.shader = HEXES
	for m: ShaderMaterial in [_battle, _hexes]:
		m.set_shader_parameter("grain", grain())
	visible = false


## The noise all ground is painted with: a random value per lattice corner,
## the same ones in every game.
static func grain() -> ImageTexture:
	if _grain == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1
		var bytes := PackedByteArray()
		bytes.resize(GRAIN * GRAIN)
		for i in range(0, bytes.size(), 4):
			bytes.encode_u32(i, rng.randi())
		_grain = ImageTexture.create_from_image(Image.create_from_data(GRAIN, GRAIN, false, Image.FORMAT_R8, bytes))
	return _grain


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)


## The battlefield `field` (a texel per metre) with its corner at `o` and `k`
## px a metre, and the country around it over the rest of the view, as `fog`
## lets it show.
func show_battle(field: Texture2D, view: Vector2, o: Vector2, k: float, back: Color, fog: FieldFog = null) -> void:
	material = _battle
	var known: Texture2D = fog.field() if fog != null else null
	_battle.set_shader_parameter("fog_on", known != null)
	if known != null:
		var at := fog.area()
		var look := GroundLook.fog()
		var dark := Color.html(str(look["field_unknown"]))
		_battle.set_shader_parameter("fog", known)
		_battle.set_shader_parameter("fog_area", Vector4(at.position.x, at.position.y, at.size.x, at.size.y))
		_battle.set_shader_parameter("memory_look", Vector3(look["field_light"], look["field_tint"], 0.0))
		_battle.set_shader_parameter("unknown", Vector3(dark.r, dark.g, dark.b))
	var out := GroundLook.surround()
	var woods := GroundLook.color("forest", Color("3d5a35"))
	for p: Array in [["field", field], ["cells", field.get_size()], ["view", view], ["origin", o], ["scale", k],
			["warp", clampf(STRAY_PX / maxf(k, 0.1), 0.35, 2.5)], ["wander", clampf(k / 18.0, 0.12, 0.5)],
			["crown", clampf(k / 9.0, 0.22, 0.45)], ["flow", UiMotion.flow()], ["backdrop", Vector3(back.r, back.g, back.b)],
			["woods", Vector3(woods.r, woods.g, woods.b)],
			["surround", Vector4(out["light"], out["tint"], out["woods"], out["fade"])]]:
		_battle.set_shader_parameter(p[0], p[1])
	_place(Rect2(Vector2.ZERO, view))


## The hex map over the whole view: `ground` from HexBoard and `state` from
## HexFog, `o` the first hex's centre, `s` a hex's radius in px.
func show_hexes(ground: Texture2D, state: Texture2D, view: Vector2, o: Vector2, s: float, reach: bool, back: Color) -> void:
	material = _hexes
	for p: Array in [["ground", ground], ["state", state], ["dims", ground.get_size()], ["view", view], ["origin", o],
			["radius", s], ["reach_on", reach], ["backdrop", Vector3(back.r, back.g, back.b)], ["flow", UiMotion.flow()]]:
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
