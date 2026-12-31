class_name LayerLegend
extends Control
## A debug layer's marks in small, between its checkbox and its sliders: each
## with its shape and colour, painted by DebugMarks as on the battlefield. A
## radius has a spoke, so it does not read as a marker ring; a mark in the
## side's own colour shows both sides. Hover names each mark.

const CELL := Vector2(21, 18)
## Every legend is as wide as the longest, so the sliders line up.
const MOST: int = 4

var layer: String = ""


static func make(layer_name: String) -> LayerLegend:
	var l := LayerLegend.new()
	l.layer = layer_name
	l.name = "Legend_" + layer_name
	l.custom_minimum_size = Vector2(CELL.x * MOST, CELL.y)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lines := PackedStringArray()
	for mark: String in DebugMarks.of(layer_name):
		lines.append(words(layer_name, mark))
	l.tooltip_text = "\n".join(lines)
	return l


## "Blue arrow" in words: what shape the mark is and what it means.
static func words(layer_name: String, mark: String) -> String:
	var m: Dictionary = DebugMarks.of(layer_name)[mark]
	return "%s: %s" % [Words.say("workshop.shape." + str(m["shape"])), Words.say("workshop.mark.%s.%s" % [layer_name, mark])]


func _get_tooltip(at: Vector2) -> String:
	var marks := DebugMarks.of(layer).keys()
	var i := int(at.x / CELL.x)
	return words(layer, marks[i]) if i >= 0 and i < marks.size() else tooltip_text


func _draw() -> void:
	var i := 0
	for mark: String in DebugMarks.of(layer):
		var m: Dictionary = DebugMarks.of(layer)[mark]
		var c := Vector2((i + 0.5) * CELL.x, CELL.y * 0.5)
		if m["color"] == "team":
			_swatch(m, c - Vector2(3, 0), 1)
			_swatch(m, c + Vector2(3, 0), 2)
		else:
			_swatch(m, c, 0)
		i += 1


func _swatch(m: Dictionary, c: Vector2, player: int) -> void:
	match str(m["shape"]):
		"line", "dashed", "arrow":
			# Dashes short enough to read as dashes at this size.
			var small := m.merged({"dash": 3.0}, true) if m.has("dash") else m
			DebugMarks.paint(self, small, c - Vector2(8, 0), c + Vector2(8, 0), player, 0.9)
		"radius":
			DebugMarks.paint(self, m, c, 6.5, player)
			draw_line(c, c + Vector2(6.5, 0), DebugMarks.color(m, player), 1.0, true)
		"ring", "disc", "box":
			DebugMarks.paint(self, m, c, 4.0, player)
		"body":
			var half := Vector2(4.5, 4.5)
			DebugMarks.paint(self, m, c, PackedVector2Array([c - half, c + Vector2(4.5, -4.5), c + half, c + Vector2(-4.5, 4.5)]), player)
		"area":
			DebugMarks.paint(self, m, c - Vector2(7, 5), Vector2(14, 10), player)
		"arc":
			DebugMarks.paint(self, m, c - Vector2(6, 0), [13.0, -0.6, 0.6], player)
		"text":
			DebugMarks.paint(self, m, c + Vector2(-5, 5), "a", player)
