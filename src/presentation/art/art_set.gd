class_name ArtSet
extends RefCounted
## Package art for the views (sw-kys.3). Templates name their art by asset ID
## (PackageLoader.ART_FIELDS): `icon` on units, squads, commanders and hex
## features, `tile` on hex features (the hex's ground), `texture` on battle
## terrain features. This keeps the lookup and a texture cache; textures load
## through PackageLoader.load_texture, never ResourceLoader, so mod packages
## can bring art without bringing code. Anything without art returns null and
## the view falls back to its colours.

const CORE := "res://data/packages/core"
## Pixels per battlefield metre (or map cell) when ground is drawn from textures.
const GROUND_PX: int = 4

static var _core: ArtSet

## How the same packages' weapons and abilities sound.
var sounds := SoundSet.new()

var _loader: PackageLoader
## "<template>|<field>" -> asset ID as written.
var _refs: Dictionary = {}
## Asset ID -> Texture2D (null cached too).
var _tex: Dictionary = {}
## Asset ID -> Image (for compositing battle terrain).
var _img: Dictionary = {}
## Template -> its `sprite` block (sw-l1su.51), and the loaded ArtSprite.
var _sprite_blocks: Dictionary = {}
var _sprites: Dictionary = {}
## Template -> the kit layers drawn over its body (sw-iqil), by slot order.
var _sprite_layers: Dictionary = {}
## Body plus kit (their sheet IDs) -> ArtSprite: units with the same look
## share one baked sheet.
var _looks: Dictionary = {}


static func from_loader(loader: PackageLoader) -> ArtSet:
	var a := ArtSet.new()
	a._loader = loader
	a.sounds = SoundSet.from_loader(loader)
	var t := loader.templates
	if t == null:
		return a
	for id in t.ids():
		if not PackageLoader.ART_KINDS.has(t.kind_of(id)):
			continue
		var v := t.values_of(id)
		for f in PackageLoader.ART_FIELDS:
			if v.has(f):
				a._refs["%s|%s" % [id, f]] = String(v[f])
		# A child inherits its parent's body (sw-iqil) unless it carries a
		# weapon with no art of its own: then a rifle would be drawn in its
		# hands, so it keeps its icon until its weapon is painted.
		if typeof(v.get("sprite")) == TYPE_DICTIONARY and draws_its_kit(t, id):
			a._sprite_blocks[id] = v["sprite"]
			a._sprite_layers[id] = kit_layers(t, id)
	return a


## Whether `id`'s inherited sprite shows what it carries: its own sprite, the
## same weapon as the template the sprite comes from, or a weapon with art.
static func draws_its_kit(t: TemplateTable, id: String) -> bool:
	var owner := t.provenance(id, "sprite/w")
	if owner == id or owner.is_empty() or not t.has(owner):
		return true
	var weapon := String(t.values_of(id).get("weapon", ""))
	if weapon == String(t.values_of(owner).get("weapon", "")):
		return true
	return t.has(weapon) and typeof(t.values_of(weapon).get("sprite_layer")) == TYPE_DICTIONARY


## The layers drawn over a unit's body (sw-iqil): its sprite's default
## `layers`, each replaced by the slot's layer of the unit's own weapon or
## defense when that template has one. So a gunner (a trooper with an LMG)
## shows the LMG over the trooper's body with no art of its own.
static func kit_layers(t: TemplateTable, id: String) -> Array:
	var v := t.values_of(id)
	var by_slot := {}
	var sprite: Variant = v.get("sprite")
	if typeof(sprite) == TYPE_DICTIONARY and typeof(sprite.get("layers")) == TYPE_ARRAY:
		for layer: Variant in sprite["layers"]:
			if typeof(layer) == TYPE_DICTIONARY:
				by_slot[String(layer.get("slot", ""))] = layer
	for field: String in ["defense", "weapon"]:
		var ref := String(v.get(field, ""))
		if ref.is_empty() or not t.has(ref):
			continue
		var layer: Variant = t.values_of(ref).get("sprite_layer")
		if typeof(layer) == TYPE_DICTIONARY:
			by_slot[String(layer.get("slot", field))] = layer
	return by_slot.values()


## The core package's art, loaded once.
static func core() -> ArtSet:
	if _core == null:
		_core = from_loader(PackageLoader.load_dirs(PackedStringArray([CORE])))
	return _core


## The template's animated art (ArtSprite), or null.
func sprite(template: String) -> ArtSprite:
	if not _sprite_blocks.has(template):
		return null
	if not _sprites.has(template):
		var block: Dictionary = _sprite_blocks[template]
		var layers: Array = _sprite_layers.get(template, [])
		var look := JSON.stringify([block.get("anims", {}), layers.map(func(l: Dictionary) -> Variant: return [l.get("anims"), l.get("z", 0)])])
		if not _looks.has(look):
			_looks[look] = ArtSprite.from_block(block, _asset_image, layers)
		_sprites[template] = _looks[look]
	return _sprites[template]


func has_sprite(template: String) -> bool:
	return _sprite_blocks.has(template)


## An asset as an Image (RGBA8), or null; cached by asset ID.
func _asset_image(ref: String) -> Image:
	if _loader == null:
		return null
	if not _img.has(ref):
		var path: String = _loader.assets.get(_loader.resolve_asset(ref), "")
		var img: Image = Image.load_from_file(path) if not path.is_empty() else null
		if img != null:
			img.convert(Image.FORMAT_RGBA8)
		_img[ref] = img
	return _img[ref]


## The colour a hex feature is drawn in (its package's own, else one made from
## its ID).
func color(template: String) -> Color:
	var t := _loader.templates if _loader != null else null
	return GroundLook.package_color(template, t.values_of(template) if t != null and t.has(template) else {})


func has_art(template: String, field: String = "icon") -> bool:
	return _refs.has("%s|%s" % [template, field])


## The template's art for `field`, or null.
func texture(template: String, field: String = "icon") -> Texture2D:
	var ref: String = _refs.get("%s|%s" % [template, field], "")
	if ref.is_empty():
		return null
	if not _tex.has(ref):
		var img := image(template, field)
		_tex[ref] = ImageTexture.create_from_image(img) if img != null else null
	return _tex[ref]


## Whether the art is already cut to its shape (a transparent top-left
## corner, like a pre-drawn hex tile): drawn whole rather than clipped.
func shaped(template: String, field: String = "tile") -> bool:
	var img := image(template, field)
	return img != null and img.get_pixel(0, 0).a < 0.1


## Ground as pixels (sw-8rk), shared by the war room's battle view and the
## map editor. `cells[y * w + x]` indexes `ids` (feature template IDs) and
## `colors` (one colour per ID, parallel to `ids`); an index out of range is
## black. With a ground texture for any feature, each cell is GROUND_PX pixels
## cut from its feature's texture (tiled, nearest); a feature without one is
## a flat block of its colour. With no textures at all, a pixel a cell.
## `art` may be null (colours only).
static func ground_image(art: ArtSet, w: int, h: int, cells: PackedInt32Array, ids: PackedStringArray, colors: Array[Color]) -> Image:
	var srcs := {}
	if art != null:
		for i in ids.size():
			var src := art.image(ids[i], "texture")
			if src != null:
				srcs[i] = src
	var px := GROUND_PX if not srcs.is_empty() else 1
	var img := Image.create(maxi(w, 1) * px, maxi(h, 1) * px, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var i := cells[y * w + x]
			var col := colors[i] if i >= 0 and i < ids.size() else Color.BLACK
			if px == 1:
				img.set_pixel(x, y, col)
			elif srcs.has(i):
				var src: Image = srcs[i]
				var sx := (x * px) % maxi(src.get_width() - px + 1, 1)
				var sy := (y * px) % maxi(src.get_height() - px + 1, 1)
				img.blit_rect(src, Rect2i(sx, sy, px, px), Vector2i(x * px, y * px))
			else:
				img.fill_rect(Rect2i(x * px, y * px, px, px), col)
	return img


## The template's art as an Image (RGBA8), or null.
func image(template: String, field: String = "icon") -> Image:
	var ref: String = _refs.get("%s|%s" % [template, field], "")
	if ref.is_empty():
		return null
	return _asset_image(ref)
