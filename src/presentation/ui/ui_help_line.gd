class_name UiHelpLine
extends Label
## A line whose words change as the pointer moves (what the pointed-at setting
## does) and whose room does not (sw-mv0m.1). It is as tall as the longest text
## it may say needs at its width, so what holds it keeps its size. Name those
## texts once with `reserve`; the room is measured again when the theme or the
## width changes. A text that needs still more (an error with a long path)
## ends in "…" and is whole in the tooltip.

## The most lines it takes room for.
const MAX_LINES: int = 4

var _texts: PackedStringArray = []


func _init() -> void:
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mouse_filter = Control.MOUSE_FILTER_PASS


## Takes room for the longest of `texts`: all it may say, as shown.
func reserve(texts: PackedStringArray) -> void:
	_texts = texts
	_fit()


func say(t: String) -> void:
	text = t
	tooltip_text = t if _lines(t) > max_lines_visible and max_lines_visible > 0 else ""


func _notification(what: int) -> void:
	if (what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED) and not _texts.is_empty():
		_fit()


func _fit() -> void:
	if size.x <= 0.0 and custom_minimum_size.x <= 0.0:
		return  # not laid out yet: it is told when it is
	var most := 1
	for t in _texts:
		most = maxi(most, _lines(t))
	most = mini(most, MAX_LINES)
	max_lines_visible = most
	var line := get_theme_font(&"font").get_height(get_theme_font_size(&"font_size"))
	custom_minimum_size.y = ceilf(most * line + (most - 1) * get_theme_constant(&"line_spacing"))


## How many lines `t` takes at the width it has (the width asked for before
## it is laid out).
func _lines(t: String) -> int:
	var p := TextParagraph.new()
	p.width = size.x if size.x > 0.0 else custom_minimum_size.x
	p.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	p.add_string(t, get_theme_font(&"font"), get_theme_font_size(&"font_size"))
	return p.get_line_count()
