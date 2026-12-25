class_name LabelQueue
extends RefCounted
## The words over a ContextView (GDD 08 §8.3): whoever draws on the view hands
## its texts in (`add`, `note`), and once every mark is drawn they are laid
## out (LabelLayout) and drawn together, so no text of one part hides that of
## another. The overworld and a battlefield speak through the same queue.

## Space inside a framed text, on each side.
const BOX := Vector2(4, 2)
## The bar a text may carry under it.
const BAR := Vector2(36, 5)

## What the last draw said: [{"text", "priority", "state" (LabelLayout.SHOWN |
## GLYPH | HIDDEN), "rect" (view pixels; Rect2() when hidden), "squad" (whose
## name plate it is, else -1), "key" (`add`'s, else null)}] in the order it was
## handed in.
var said: Array = []

var _view: ContextView
## What the draw under way has to say so far.
var _items: Array = []
## A text's "key" -> the place it had the draw before (LabelLayout "last").
var _kept: Dictionary = {}


func _init(view: ContextView) -> void:
	_view = view


## A draw begins.
func start() -> void:
	_items = []
	said = []


## Hands in a text: {"text", "rects" (candidate places), "priority"
## (LabelLayout), "fg", "fs" or "lines" ([text, font size, baseline from the
## rect top, its colour if not "fg"]), optional "glyph" (Rect2), "avoid",
## "clear", "own" (LabelLayout), "squad" (whose name plate it is), "player",
## "pad" (pixels before the text), "badge" (Texture2D), "box" (the colour of a
## frame round it), "mark" (a status mark to record where the text ends up),
## "bar" (its rects leave BAR.y for it at the bottom: {"part" (0..1), "color",
## "at" (the middle of its top edge where the text yields)}), "key" (its name
## from one draw to the next)}.
func add(item: Dictionary) -> void:
	_items.append(item)


## Hands in a short text beside a point: what a mark means or how much it
## does. `more`: "about" (a squad: beside all it draws instead of the point),
## "of" (Rect2: beside that), "first" and "gap" (LabelLayout.beside), "rows"
## ([[text, colour], ...]: several lines, `text` only names them), and
## anything of `add`'s.
func note(at: Vector2, text: String, col: Color, px: int = 12, more: Dictionary = {}) -> void:
	if _view.compact or text.is_empty():
		return
	var font := _view.get_theme_default_font()
	var it := {"text": text, "fs": px, "fg": col, "priority": LabelLayout.NOTE, "clear": true}
	it.merge(more, true)
	var sz := Vector2.ZERO
	if more.has("rows"):
		var lines := []
		for row: Array in more["rows"]:
			lines.append([row[0], px, sz.y + font.get_ascent(px), row[1]])
			sz = Vector2(maxf(sz.x, font.get_string_size(String(row[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x), sz.y + font.get_height(px))
		it["lines"] = lines
	else:
		sz = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	if more.has("box"):
		sz += BOX * 2.0
	if not more.has("rects"):
		var of: Rect2 = more.get("of", Rect2(at, Vector2.ZERO))
		if more.has("about"):
			of = _view.body_of(int(more["about"]), of)
			it["own"] = of
		it["rects"] = LabelLayout.beside(of, sz, float(more.get("gap", 6.0)), int(more.get("first", LabelLayout.RIGHT)))
	else:
		# Places given as points: where the middle of its top edge goes.
		it["rects"] = (more["rects"] as Array).map(func(q: Vector2) -> Rect2: return Rect2(q - Vector2(sz.x * 0.5, 0.0), sz))
	add(it)


## Where the text named `key` was drawn (view pixels; Rect2() if it was not).
func where(key: Variant) -> Rect2:
	for s: Dictionary in said:
		if typeof(s["key"]) == typeof(key) and s["key"] == key:
			return s["rect"]
	return Rect2()


## Lays out what was handed in (none overlaps another; they keep off `bodies`
## and out from under the panels where they can) and draws it: shown texts,
## a collapsed squad plate as a side-number disc, and nothing for those that
## yield. A squad's text is recorded in the view's `drawn`. With `steady` a
## text keeps the place it had, so none hops about while things move.
func draw(bodies: Array, steady: bool) -> void:
	var font := _view.get_theme_default_font()
	for it: Dictionary in _items:
		if _kept.has(it.get("key")):
			it["last"] = _kept[it["key"]]
	_kept = {}
	var res := LabelLayout.resolve(_items, bodies + _view.covered(), 1.0, Rect2(Vector2.ZERO, _view.size))
	for i in _items.size():
		var it: Dictionary = _items[i]
		var r: Rect2 = res[i]["rect"]
		var state: String = res[i]["state"]
		var squad := int(it.get("squad", -1))
		said.append({"text": it["text"], "priority": it["priority"], "state": state, "rect": r, "squad": squad, "key": it.get("key")})
		if steady and it.has("key"):
			_kept[it["key"]] = res[i]["place"]
		if it.has("bar"):
			_draw_bar(it["bar"], Vector2(r.get_center().x, r.end.y - BAR.y) if state == LabelLayout.SHOWN else it["bar"]["at"])
		if state == LabelLayout.HIDDEN:
			continue
		if it.has("mark"):
			_view._marks.append((it["mark"] as Dictionary).merged({"rect": r}))
		if squad >= 0:
			_view.drawn.append({"kind": "label", "squad": squad, "player": it["player"], "fg": it["fg"], "rect": r})
		if state == LabelLayout.GLYPH:
			_draw_disc(font, r, int(it["player"]))
		else:
			_draw_text(font, r, it)


func _draw_text(font: Font, r: Rect2, it: Dictionary) -> void:
	var fg: Color = it["fg"]
	if it.has("box"):
		_view.draw_rect(r, Color(ContextView.BG, 0.85 * fg.a))
		_view.draw_rect(r, it["box"], false, 1.0)
		r = r.grow_individual(-BOX.x, -BOX.y, -BOX.x, -BOX.y)
	if it.has("lines"):
		for ln: Array in it["lines"]:
			_view._say(font, r.position + Vector2(0, float(ln[2])), String(ln[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(ln[1]), ln[3] if ln.size() > 3 else fg)
		return
	var pad := float(it.get("pad", 0.0))
	var fs := int(it["fs"])
	_view._say(font, r.position + Vector2(pad, font.get_ascent(fs)), String(it["text"]), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - pad, fs, fg)
	var badge: Texture2D = it.get("badge")
	if badge != null:
		_view.draw_texture_rect(badge, Rect2(r.position + Vector2(0, (r.size.y - 16.0) * 0.5), Vector2(16, 16)), false)


## A squad's health goes with its name, so it lies over no neighbour's.
func _draw_bar(bar: Dictionary, at: Vector2) -> void:
	var back := Rect2(at - Vector2(BAR.x * 0.5, 0.0), BAR)
	_view.draw_rect(back, Color(0, 0, 0, 0.75))
	_view.draw_rect(Rect2(back.position + Vector2.ONE, Vector2((BAR.x - 2.0) * float(bar["part"]), BAR.y - 2.0)), bar["color"])


func _draw_disc(font: Font, r: Rect2, player: int) -> void:
	var c := r.get_center()
	_view.draw_circle(c, r.size.x * 0.5, TeamPalette.color(player, ContextView.TEXT))
	_view.draw_arc(c, r.size.x * 0.5, 0, TAU, 16, Color(ContextView.BG, 0.8), 1.0)
	_view._say(font, c + Vector2(-r.size.x * 0.5, 4), str(player), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, ContextView.BG)
