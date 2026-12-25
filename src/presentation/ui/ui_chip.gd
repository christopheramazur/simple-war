class_name UiChip
extends Button
## One of a row of small cards, each a thing with a picture and a strength: the
## squads of an army. Everything else about it is in its tooltip. As a toggle
## it is lit (a thick rim, and its picture bright) while it is on.

const PICTURE := 32.0
const BAR := 3.0
const EDGE := 4.0
## A picture that is not on, beside ones that are.
const RESTING := 0.42


## A chip from {"picture" (template), "name", "frac" (0..1), "tone" (its bar's),
## "mark" (a sign in its corner), "on" (a toggle's state; left out = no toggle),
## "tip"}.
static func make(d: Dictionary) -> UiChip:
	var c := UiChip.new()
	c.theme_type_variation = &"ChipButton"
	c.custom_minimum_size = Vector2(PICTURE + EDGE * 2.0, PICTURE + BAR + EDGE * 2.0 + 2.0)
	c.tooltip_text = str(d.get("tip", ""))
	var icon := UiIcon.make(str(d.get("picture", "")), PICTURE, str(d.get("name", "")))
	icon.position = Vector2(EDGE, EDGE - 1.0)
	c.add_child(icon)
	var bar := UiBars.progress(d, BAR)
	bar.position = Vector2(EDGE, EDGE + PICTURE + 1.0)
	bar.size = Vector2(PICTURE, BAR)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(bar)
	if not str(d.get("mark", "")).is_empty():
		var mark := UiTheme.label(str(d["mark"]), "CaptionAccentLabel")
		mark.position = Vector2(EDGE - 1.0, 0.0)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(mark)
	if d.has("on"):
		c.toggle_mode = true
		c.button_pressed = bool(d["on"])
		if not c.button_pressed:
			icon.modulate.a = RESTING
			bar.modulate.a = RESTING
	UiFocusTip.attach(c)  # its words are in its tooltip: the keyboard gets them too
	return c
