class_name SimplBars
extends Control
## A creature's five live SIMPL pools as five small bars (sw-l1su.61):
## Stamina, Instinct, Morale, Prowess, Legend, each coloured by its band
## (Broken, Fraying, Neutral, Primed, Surging; GDD 02 §2.8). The tooltip
## names each pool, its share and its band.

const POOLS: Array[String] = ["stamina", "instinct", "morale", "prowess", "legend"]
const LETTERS: Array[String] = ["S", "I", "M", "P", "L"]
const BANDS: Array = [[15, "Broken", Color("e5534b")], [40, "Fraying", Color("f08c3a")], [65, "Neutral", Color("c9d1d9")],
	[90, "Primed", Color("74d18a")], [101, "Surging", Color("f2c14e")]]

## Pool name -> share in percent (ArenaJudgement reading "pools").
var pools: Dictionary = {}


func _init() -> void:
	custom_minimum_size = Vector2(150, 12)
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_pools(p: Dictionary) -> void:
	pools = p
	var lines := PackedStringArray()
	for i in POOLS.size():
		if pools.has(POOLS[i]):
			var v := int(pools[POOLS[i]])
			lines.append("%s %d%% (%s)" % [POOLS[i].capitalize(), v, band_name(v)])
	tooltip_text = "\n".join(lines)
	queue_redraw()


static func band_name(pct: int) -> String:
	for b: Array in BANDS:
		if pct < int(b[0]):
			return b[1]
	return "Surging"


static func band_color(pct: int) -> Color:
	for b: Array in BANDS:
		if pct < int(b[0]):
			return b[2]
	return BANDS[-1][2]


func _draw() -> void:
	if pools.is_empty():
		return
	var font := get_theme_default_font()
	var slot := size.x / float(POOLS.size())
	var h := size.y
	for i in POOLS.size():
		var x := slot * i
		var v := clampi(int(pools.get(POOLS[i], 0)), 0, 100)
		draw_string(font, Vector2(x, h - 2.0), LETTERS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.75, 0.78, 0.82))
		var bar := Rect2(x + 9.0, h * 0.5 - 3.0, maxf(slot - 13.0, 4.0), 6.0)
		draw_rect(bar, Color(0.1, 0.11, 0.13))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * v / 100.0, bar.size.y)), band_color(v))
