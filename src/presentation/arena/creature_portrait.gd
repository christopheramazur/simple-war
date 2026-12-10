class_name CreaturePortrait
extends Control
## One creature's animated art in a box (sw-l1su.52): its ArtSprite playing
## `anim` facing `facing` (an ArtSprite.DIRS index), scaled to fit and
## standing on a small pedestal. Without a sprite it draws a disc in the
## creature's element colour with its initial, so a creature with no art yet
## still reads. `cycle` plays idle, move and attack in turn (the recruit
## window's big portrait). Presentation only.

## Element -> colour (the arena has no element palette in data yet;
## sw-l1su.39 checks these for colour blindness). The element is always
## named in text beside it, so colour is never the only cue.
const ELEMENT_COLORS: Dictionary = {
	"ember": Color("e0663a"), "tide": Color("3f8fd8"), "bloom": Color("5cb85c"),
	"volt": Color("e8c547"), "stone": Color("9a8f80"),
	"gale": Color("9fd3c7"), "frost": Color("a8d8f0"), "shade": Color("7a5ea8"),
	"alloy": Color("8fa3b5"), "blight": Color("b04a8c"), "dream": Color("d58fd6"),
	"brawn": Color("a0462e"), "dawn": Color("f2dc8a"),
}
const CYCLE: Array[String] = [ArtSprite.IDLE, ArtSprite.MOVE, ArtSprite.ATTACK]
## Seconds each animation plays when cycling.
const CYCLE_S: float = 2.4

var sprite: ArtSprite
var element: String = ""
var initial: String = "?"
var anim: String = ArtSprite.IDLE
## ArtSprite.DIRS index: 3 = southwest, a three-quarter view toward the viewer.
var facing: int = 3
var cycle: bool = false
## Grey and still (a fainted creature).
var dimmed: bool = false
var pedestal: bool = true
var _t: float = 0.0


static func element_color(e: String) -> Color:
	return ELEMENT_COLORS.get(e, Color("8a8f98"))


## Shows `creature` (a template ID) from `art`; `templates` gives its element and name.
func show_creature(creature: String, art: ArtSet, templates: TemplateTable) -> void:
	sprite = art.sprite(creature) if art != null else null
	var v := templates.values_of(creature) if templates != null and templates.has(creature) else {}
	element = String(v.get("element", ""))
	initial = String(v.get("name", creature)).left(1).to_upper()
	tooltip_text = String(v.get("name", creature))
	queue_redraw()


## The animation shown now: `anim`, or the cycle's current one.
func current_anim() -> String:
	if not cycle:
		return anim
	return CYCLE[int(_t / CYCLE_S) % CYCLE.size()]


func _process(delta: float) -> void:
	if not is_visible_in_tree() or dimmed:
		return
	_t += delta
	queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var col := element_color(element)
	var feet := Vector2(box.size.x * 0.5, box.size.y * 0.86)
	if pedestal:
		draw_set_transform(feet, 0.0, Vector2(1.0, 0.32))
		draw_circle(Vector2.ZERO, box.size.x * 0.36, Color(col, 0.35))
		draw_arc(Vector2.ZERO, box.size.x * 0.36, 0, TAU, 48, Color(col, 0.8), 2.0)
		draw_set_transform(Vector2.ZERO)
	var mod := Color(0.45, 0.45, 0.45, 0.8) if dimmed else Color.WHITE
	if sprite == null:
		var r := minf(box.size.x, box.size.y) * 0.3
		var c := Vector2(feet.x, feet.y - r * 1.1)
		draw_circle(c, r, Color(col, 0.9) * mod)
		var font := get_theme_default_font()
		var fs := int(r * 1.1)
		draw_string(font, c + Vector2(-r, fs * 0.36), initial, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fs, Color(1, 1, 1, 0.95))
		return
	var a := current_anim()
	var angle := facing * TAU / ArtSprite.DIRS.size()
	var t := 0.0 if dimmed else _t
	# Fit the frame's width, and its height above the feet, inside the box.
	var scale := minf(box.size.x * 0.96 / float(sprite.w), (feet.y - 2.0) / maxf(float(sprite.ay), 1.0))
	draw_texture_rect_region(sprite.texture(a), sprite.rect_at(feet, scale), sprite.region(a, angle, t), mod)
