class_name ArtSprite
extends RefCounted
## Animated art in eight facings (sw-l1su.51): a template's `sprite` block
## (DataSchema "sprite_set", made by `hx art port`) with its sheets loaded.
## A sheet has a column per frame and a row per facing in DIRS order. Views
## ask for a frame by animation, screen angle and time, and draw that region
## so the anchor (ax, ay) stands on the unit's position. Presentation only.

## Rows by screen angle (y down): 0 = east, then clockwise in 45 degree steps.
const DIRS: Array[String] = ["east", "southeast", "south", "southwest", "west", "northwest", "north", "northeast"]
const IDLE := "idle"
const MOVE := "move"
const ATTACK := "attack"

var w: int = 1
var h: int = 1
var ax: int = 0
var ay: int = 0
var fps: int = 8
## Animation name -> Texture2D (its sheet).
var sheets: Dictionary = {}
## Animation name -> frames in its sheet.
var frames: Dictionary = {}


## Builds one from a `sprite` block; `load_image` maps an asset ID to an
## Image (or null). Null when no sheet loads. `layers` (DataSchema
## "sprite_layer": the unit's weapon, armour, pack) are baked into the body's
## sheets once, lowest `z` first, so a soldier with any kit is still one draw
## (sw-iqil). A layer sheet that is not the body's size is left out. Sheets
## carry mipmaps, so a far zoom shrinks them without shimmer.
static func from_block(block: Dictionary, load_image: Callable, layers: Array = []) -> ArtSprite:
	var s := ArtSprite.new()
	s.w = maxi(int(block.get("w", 1)), 1)
	s.h = maxi(int(block.get("h", 1)), 1)
	s.ax = int(block.get("ax", s.w / 2))
	s.ay = int(block.get("ay", s.h))
	s.fps = maxi(int(block.get("fps", 8)), 1)
	var anims: Dictionary = block.get("anims", {})
	var order := layers.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("z", 0)) < int(b.get("z", 0)))
	for anim: String in anims:
		var img: Image = load_image.call(String(anims[anim]))
		if img == null or img.get_height() < s.h * DIRS.size():
			continue
		img = img.duplicate()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		for layer: Dictionary in order:
			var ref: String = (layer.get("anims", {}) as Dictionary).get(anim, "")
			var top: Image = load_image.call(ref) if not ref.is_empty() else null
			if top == null or top.get_size() != img.get_size():
				continue
			if top.get_format() != Image.FORMAT_RGBA8:
				top = top.duplicate()
				top.convert(Image.FORMAT_RGBA8)
			img.blend_rect(top, Rect2i(Vector2i.ZERO, top.get_size()), Vector2i.ZERO)
		img.generate_mipmaps()
		# Its own filter: views of pixel-art ground draw NEAREST, which would
		# skip the mipmaps and shimmer a shrunken sheet.
		var tex := CanvasTexture.new()
		tex.diffuse_texture = ImageTexture.create_from_image(img)
		tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		s.sheets[anim] = tex
		s.frames[anim] = maxi(img.get_width() / s.w, 1)
	return s if not s.sheets.is_empty() else null


## The animation to show: `anim` when there is a sheet for it, else idle,
## else any.
func pick(anim: String) -> String:
	if sheets.has(anim):
		return anim
	if sheets.has(IDLE):
		return IDLE
	return String(sheets.keys()[0])


## The facing row for a screen angle in radians (0 = east, y down).
static func dir_row(angle: float) -> int:
	return posmod(roundi(angle / (TAU / DIRS.size())), DIRS.size())


func texture(anim: String) -> Texture2D:
	return sheets[pick(anim)]


## The sheet region of `anim` facing `angle` at `seconds` into its loop.
func region(anim: String, angle: float, seconds: float) -> Rect2:
	var a := pick(anim)
	var n: int = frames[a]
	var col := posmod(floori(seconds * fps), n)
	return Rect2(col * w, dir_row(angle) * h, w, h)


## Where to draw a frame so its anchor stands on `feet`, at `scale`.
func rect_at(feet: Vector2, scale: float) -> Rect2:
	return Rect2(feet - Vector2(ax, ay) * scale, Vector2(w, h) * scale)
