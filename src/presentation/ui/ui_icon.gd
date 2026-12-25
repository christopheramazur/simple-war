class_name UiIcon
extends Control
## The picture of a template, at a size: a squad's or commander's icon from its
## package, a site's symbol as the map draws it (MapGlyphs), or the initials of
## its name when it has neither. So a thing looks the same on every panel and
## on the map, and a package's new squad gets its picture without any code.

const INK := Color("e8eae4")
const DISC := Color("33424f")

var template: String = ""
## What its initials are made of.
var called: String = ""
var art: ArtSet


static func make(of: String, px: float, name_text: String = "", from: ArtSet = null) -> UiIcon:
	var i := UiIcon.new()
	i.template = of
	i.called = name_text
	i.art = from if from != null else ArtSet.core()
	i.custom_minimum_size = Vector2(px, px)
	i.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	i.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST  # pixel art stays crisp
	return i


## "Rifle squad" -> "RS", "Outrider" -> "O".
static func initials(name_text: String) -> String:
	var out := ""
	for word in name_text.split(" ", false):
		if out.length() < 2:
			out += word.left(1).to_upper()
	return out


func _draw() -> void:
	var side := minf(size.x, size.y)
	var at := size / 2.0
	var tex := art.texture(template, "icon") if art != null else null
	if tex != null:
		# Whole multiples of the art's pixels where there is room for them.
		var native := float(maxi(tex.get_width(), tex.get_height()))
		var px := side if side < native else floorf(side / native) * native
		draw_texture_rect(tex, Rect2((at - Vector2(px, px) / 2.0).round(), Vector2(px, px)), false)
		return
	var glyph := MapGlyphs.kind(template)
	if not glyph.is_empty():
		MapGlyphs.draw(self, glyph, at, side * 0.45, art.color(template) if art != null else DISC, 1.0)
		return
	draw_circle(at, side * 0.45, DISC)
	var font := get_theme_font(&"font", &"CardHeadLabel")
	var px := roundi(side * 0.42)
	var text := initials(called if not called.is_empty() else template.replace("_", " "))
	draw_string(font, Vector2(0.0, at.y + px * 0.36), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, px, INK)
