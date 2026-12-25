extends RefCounted
## Mock: every terrain as the ground shaders paint it (GroundLook,
## data/ui/terrain_look.json): a battlefield with a patch of each battle
## terrain and the country around it, the same close up, and the overworld's
## hexes near and far. Render with
## `hx godot mock res://src/presentation/mocks/terrain_look_mock.gd`.

const PATCHES: PackedStringArray = ["forest", "ruins", "water", "scree", "rubble", "road",
	"tall_grass", "bramble", "mud", "shallows", "wall", "open"]
const HEXES: PackedStringArray = ["hex_forest", "hex_hills", "hex_mountain", "hex_lake", "hex_wastes", "hex_cliffs"]
const CELLS := Vector2i(132, 56)
const MAP := Vector2i(20, 8)


static func build() -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(1920, 1440)
	var field := _field()
	_battle(root, Rect2(0, 0, 1200, 620), field, Vector2(72, 86), 8.0)
	_battle(root, Rect2(1210, 0, 710, 620), field, Vector2(-180, -160), 26.0)
	_hexes(root, Rect2(0, 630, 1920, 560), 64.0)
	_hexes(root, Rect2(0, 1200, 1920, 240), 20.0)
	return root


static func _layer(root: Control, r: Rect2) -> GroundLayer:
	var holder := Control.new()
	holder.position = r.position
	holder.size = r.size
	holder.clip_contents = true
	root.add_child(holder)
	var g := GroundLayer.new()
	holder.add_child(g)
	return g


static func _battle(root: Control, r: Rect2, field: Texture2D, o: Vector2, k: float) -> void:
	_layer(root, r).show_battle(field, r.size, o, k, ContextView.BG)


## A patch of each terrain, six to a row, on open ground.
static func _field() -> ImageTexture:
	var img := Image.create_empty(CELLS.x, CELLS.y, false, Image.FORMAT_RGBA8)
	img.fill(GroundLook.pack("open", Color.GRAY))
	for i in PATCHES.size():
		@warning_ignore("integer_division")
		var at := Vector2i((i % 6) * 22 + 4, (i / 6) * 28 + 5)
		var size := Vector2i(14, 18) if PATCHES[i] != "wall" else Vector2i(2, 18)
		img.fill_rect(Rect2i(at, size), GroundLook.pack(PATCHES[i], Color.GRAY))
	return ImageTexture.create_from_image(img)


## A blob of each hex terrain on plains, all in sight.
static func _hexes(root: Control, r: Rect2, s: float) -> void:
	var ground := Image.create_empty(MAP.x, MAP.y, false, Image.FORMAT_RGBA8)
	ground.fill(GroundLook.pack("hex_plains", Color.GRAY))
	for i in HEXES.size():
		var c := Hex.plot(2 + i * 3, 2 + (i % 2) * 3, MAP.x)
		for p in Hex.within(c, 1, MAP.x, MAP.y):
			if (p + i) % 5 != 0:
				@warning_ignore("integer_division")
				ground.set_pixel(p % MAP.x, p / MAP.x, GroundLook.pack(HEXES[i], Color.GRAY))
	var state := Image.create_empty(MAP.x, MAP.y, false, Image.FORMAT_RGBA8)
	state.fill(Color(1, 0, 0, 1))
	_layer(root, r).show_hexes(ImageTexture.create_from_image(ground), ImageTexture.create_from_image(state), r.size,
		Vector2(s, s), s, false, ContextView.BG)
