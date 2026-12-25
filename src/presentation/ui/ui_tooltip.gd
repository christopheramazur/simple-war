class_name UiTooltip
extends RefCounted
## The tooltip standard (GDD 08 §8.4, sw-nlv4.11).
##
## Every tooltip in the game, the plain ones Godot draws for `tooltip_text`
## included, follows three rules from here:
## - **Width:** at most MAX_WIDTH logical pixels; longer text wraps. Godot's
##   own tooltip label never wraps, so `install` watches the tree for it and
##   wraps it before it is measured (a tooltip never spans the window).
## - **Delay:** the `tooltip_delay` setting (about 400 ms), 150 ms when moving
##   straight on from another tooltip. Godot reads its delay project setting
##   once, when a viewport is made, so the project's own delay is 0 and the
##   wait happens here: the popup is held hidden until it is due.
## - **Shape:** `build(spec)` makes the header / value / breakdown / source /
##   hint card for a control's `_make_custom_tooltip`, and `text(spec)` the same
##   as plain text for `tooltip_text`. Modifier rows are signed and coloured
##   (never colour alone): `+15%` in the good tone, `−15%` in the bad.
##
## - **Place:** beside the object it describes, never over it (`beside`,
##   sw-o0oz): below it, else above, else right, else left, in the window.
##   The object is what the pointer is on: the control, or its list row or
##   tab; a control too big to be one object (a map, a whole panel) stands in
##   as a box around the pointer. The cursor's arrow is kept clear too.
##   Godot's own tooltips are moved there as they open (`install`).
## - **Keys:** a tooltip that says `{key.<action>}` names the key the player
##   has on it when it opens (KeyBindings.fill), so a control may be built
##   before its screen has keys, and a rebind needs no rebuild.
##
## Keyboard focus does not show a tooltip: Godot has no call to open its
## tooltip for a focused control. Screens show the focused control's help in
## a fixed line instead (the options screen does).

## Widest a tooltip gets, in logical pixels at 100% UI scale.
const MAX_WIDTH: float = 420.0
## The delay when the pointer moves straight on from one tooltip to the next.
const NEIGHBOUR_DELAY: float = 0.15
## How soon after a tooltip closes the next counts as a neighbour.
const NEIGHBOUR_MS: int = 500
## Breakdown rows shown; the rest are counted on one line.
const MAX_ROWS: int = 6
## A real minus sign, so a negative row reads as one at a glance.
const MINUS := "−"

## The sides a tooltip tries, in order (hover cards use their own order).
enum Side { BELOW, ABOVE, RIGHT, LEFT }
const ORDER: Array = [Side.BELOW, Side.ABOVE, Side.RIGHT, Side.LEFT]
## Space between a tooltip and what it describes.
const GAP: float = 6.0
## Space kept between a tooltip and the window's edges.
const EDGE: float = 4.0
## The arrow cursor's box, down and right from the pointer's hot spot.
const CURSOR := Vector2(16, 22)
## Half the side of the box that stands in for the hovered object when the
## control under the pointer is too big to be one.
const POINTER_HALF: float = 20.0
## A control wider or taller than this share of the window is not one object.
const HUGE: float = 0.4

static var _last_closed_ms: int = -1000000


## Watches `tree` for Godot's own tooltips (wrap and delay). Safe to call
## again; UiTheme.apply calls it for every themed window.
static func install(tree: SceneTree) -> void:
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)


## The wait before a tooltip shows, in seconds (the `tooltip_delay` setting).
static func delay() -> float:
	return maxf(float(GameSettings.value("tooltip_delay")), 0.0)


static func _on_node_added(n: Node) -> void:
	if n is Label and (n as Label).theme_type_variation == &"TooltipLabel":
		# Entering the tree comes before the viewport measures the popup (both
		# inside one add_child). The tooltip panel places its child itself, so
		# its full-rect anchors can go (sizing it then raises no warning).
		(n as Label).set_anchors_preset(Control.PRESET_TOP_LEFT, true)
		(n as Label).text = KeyBindings.fill((n as Label).text)
		wrap_label(n as Label)
	elif n is PopupPanel and (n as PopupPanel).theme_type_variation == &"TooltipPanel":
		_hold(n as PopupPanel)
		# Godot places it at the pointer once it is in the tree; move it
		# beside its control after that, and again if its content resizes.
		var panel := n as PopupPanel
		_place_popup.call_deferred(panel)
		panel.size_changed.connect(func() -> void: _place_popup.call_deferred(panel))


# --- placement --------------------------------------------------------------------

## The object a tooltip describes, for `beside`: `target` (window
## coordinates), unless it is too big to be one object (HUGE of `bounds`),
## then a box around `pointer`. Either way grown to keep the cursor's arrow
## clear when the pointer is on it.
static func hovered(target: Rect2, pointer: Vector2, bounds: Rect2) -> Rect2:
	var r := target
	if r.size == Vector2.ZERO or r.size.x > bounds.size.x * HUGE or r.size.y > bounds.size.y * HUGE:
		r = Rect2(pointer - Vector2.ONE * POINTER_HALF, Vector2.ONE * POINTER_HALF * 2.0)
	if r.grow(1.0).has_point(pointer):
		r = r.merge(Rect2(pointer, CURSOR))
	return r


## Where a `box`-sized tooltip goes beside `object` inside `bounds`: the first
## side of `order` where it fits whole, its other axis lined up with the
## pointer (kept on screen); when no side fits, the roomiest, clamped.
## Returns {position: Vector2, side: Side}. Never over `object` when a side fits.
static func beside(object: Rect2, box: Vector2, bounds: Rect2, pointer: Vector2, order: Array = ORDER) -> Dictionary:
	var inner := bounds.grow(-EDGE)
	var px := _along(pointer.x - 12.0, inner.position.x, inner.end.x, box.x)
	var py := _along(pointer.y - 12.0, inner.position.y, inner.end.y, box.y)
	var at := {
		Side.BELOW: Vector2(px, object.end.y + GAP),
		Side.ABOVE: Vector2(px, object.position.y - GAP - box.y),
		Side.RIGHT: Vector2(object.end.x + GAP, py),
		Side.LEFT: Vector2(object.position.x - GAP - box.x, py),
	}
	for s: int in order:
		if inner.encloses(Rect2(at[s], box)):
			return {"position": at[s], "side": s}
	var room := {Side.BELOW: inner.end.y - object.end.y - box.y, Side.ABOVE: object.position.y - inner.position.y - box.y,
		Side.RIGHT: inner.end.x - object.end.x - box.x, Side.LEFT: object.position.x - inner.position.x - box.x}
	var best: int = order[0]
	for s: int in order:
		if room[s] > room[best]:
			best = s
	var p: Vector2 = at[best]
	return {"position": Vector2(_along(p.x, inner.position.x, inner.end.x, box.x),
		_along(p.y, inner.position.y, inner.end.y, box.y)), "side": best}


## `v` kept so [v, v + length] lies in [lo, hi]; the start wins when it can't.
static func _along(v: float, lo: float, hi: float, length: float) -> float:
	return maxf(lo, minf(v, hi - length))


## What a control's tooltip describes under `local` (its own coordinates):
## the row of an ItemList or Tree, the tab of a TabBar, else the control.
static func item_rect(host: Control, local: Vector2) -> Rect2:
	var whole := Rect2(Vector2.ZERO, host.size)
	var r := whole
	if host is ItemList:
		var il := host as ItemList
		var i := il.get_item_at_position(local, true)
		if i >= 0:
			r = il.get_item_rect(i)
	elif host is Tree:
		var t := host as Tree
		var it := t.get_item_at_position(local)
		if it != null:
			r = t.get_item_area_rect(it, -1)
	elif host is TabBar:
		var tb := host as TabBar
		var i := tb.get_tab_idx_at_point(local)
		if i >= 0:
			r = tb.get_tab_rect(i)
	# A row the pointer is not on (scrolled away, say) falls back to the control.
	return r.intersection(whole) if r.grow(1.0).has_point(local) else whole


## Moves Godot's tooltip popup beside its control (window coordinates).
static func _place_popup(held: Variant) -> void:
	# Untyped: the tooltip may be freed before this deferred call runs.
	if not is_instance_valid(held):
		return
	var panel := held as PopupPanel
	var host := panel.get_parent() as Control
	if host == null or not panel.is_inside_tree() or not panel.is_embedded():
		return
	var xf := host.get_global_transform_with_canvas()
	var r := xf * item_rect(host, xf.affine_inverse() * host.get_viewport().get_mouse_position())
	# The viewport that embeds the popup is the nearest that embeds windows; a
	# control inside an embedded window adds that window's place.
	var emb := host.get_viewport()
	while not emb.gui_embed_subwindows:
		var w := emb as Window
		if w == null or not w.is_embedded() or w.get_parent() == null:
			return
		r.position += Vector2(w.position)
		emb = w.get_parent().get_viewport()
	var bounds: Rect2 = emb.get_visible_rect()
	var pointer: Vector2 = emb.get_mouse_position()
	var box := Vector2(panel.size)
	var at: Vector2 = beside(hovered(r, pointer, bounds), box, bounds, pointer)["position"]
	panel.position = Vector2i(at.round())


## Wraps a label whose text is wider than `width` and fixes it at that width;
## a shorter label keeps its own width.
static func wrap_label(l: Label, width: float = MAX_WIDTH) -> void:
	if not is_instance_valid(l):
		return
	if text_width(l.text, l.get_theme_font("font"), l.get_theme_font_size("font_size")) <= width:
		return
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	l.size = Vector2(width, l.size.y)


## The width of the widest line of `text` in `font` at `font_size`.
static func text_width(text: String, font: Font, font_size: int) -> float:
	if font == null:
		font = ThemeDB.fallback_font
	return font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


## Keeps a just-made tooltip hidden until the delay has passed since it was
## asked for (Godot's own wait, the project setting, counts towards it).
static func _hold(panel: PopupPanel) -> void:
	var wait := delay()
	if Time.get_ticks_msec() - _last_closed_ms < NEIGHBOUR_MS:
		wait = minf(wait, NEIGHBOUR_DELAY)
	wait -= float(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec", 0.0))
	panel.tree_exiting.connect(_closed.bind(panel), CONNECT_ONE_SHOT)
	if wait > 0.0:
		_hide_until.call_deferred(panel, wait)


static func _hide_until(held: Variant, wait: float) -> void:
	# Untyped: the tooltip may be freed before this deferred call runs.
	if not is_instance_valid(held):
		return
	var panel := held as PopupPanel
	if not panel.is_inside_tree():
		return
	panel.hide()
	var timer := panel.get_tree().create_timer(wait, true, false, true)
	timer.timeout.connect(_show_held.bind(panel.get_instance_id()))


## By id: the tooltip is gone if the pointer left before it was due. It
## stays hidden when something else now lies under the pointer (a dialog
## opened over the control while the pointer rested on it).
static func _show_held(id: int) -> void:
	var panel := instance_from_id(id) as PopupPanel
	if panel == null or not panel.is_inside_tree():
		return
	var host := panel.get_parent() as Control
	if host != null:
		var over := host.get_viewport().gui_get_hovered_control()
		if over == null or (over != host and not host.is_ancestor_of(over)):
			return
	panel.show()


static func _closed(panel: PopupPanel) -> void:
	if panel.visible:
		_last_closed_ms = Time.get_ticks_msec()


# --- the standard shape --------------------------------------------------------

## `amount` with its sign: "+15", "−15", "0" (and `unit` after it).
static func signed(amount: float, unit: String = "") -> String:
	var n := _num(absf(amount))
	if is_zero_approx(amount):
		return "0" + unit
	return ("+" if amount > 0.0 else MINUS) + n + unit


## Whether a row helps the player: a positive amount, unless the spec says
## more is worse (`"higher_is_worse": true`, e.g. a cost or the enemy's odds).
static func is_good(amount: float, higher_is_worse: bool = false) -> bool:
	return (amount > 0.0) != higher_is_worse


## The breakdown rows in display order: base rows first, then the largest
## change first.
static func sorted_rows(rows: Array) -> Array:
	var out := rows.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a.get("base", false)) != bool(b.get("base", false)):
			return bool(a.get("base", false))
		return absf(float(a.get("amount", 0.0))) > absf(float(b.get("amount", 0.0))))
	return out


## A tooltip card for `_make_custom_tooltip`. `spec`:
## `title`, `icon` (Texture2D), `value` (the number the simulation uses, one
## line), `rows` ([{label, amount, source, base}]), `unit` (after each
## amount, e.g. "%"), `higher_is_worse`, `text` (a sentence), `hint` (a dim
## last line, "Click to open"). Every part is optional.
static func build(spec: Dictionary) -> Control:
	var col := VBoxContainer.new()
	col.name = "Tooltip"
	col.theme_type_variation = &"CardGap"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := str(spec.get("title", ""))
	if not title.is_empty() or spec.get("icon") is Texture2D:
		var head := HBoxContainer.new()
		head.name = "Header"
		head.theme_type_variation = &"CardGap"
		if spec.get("icon") is Texture2D:
			var icon := TextureRect.new()
			icon.texture = spec["icon"]
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.custom_minimum_size = Vector2(20, 20)
			head.add_child(icon)
		head.add_child(_wrapped(title, "ValueLabel"))
		col.add_child(head)
	var value := str(spec.get("value", ""))
	if not value.is_empty():
		var v := UiTheme.label(value, "HeadingAccentLabel")
		v.name = "Value"
		col.add_child(v)
	var rows: Array = sorted_rows(spec.get("rows", []))
	if not rows.is_empty():
		var grid := GridContainer.new()
		grid.name = "Breakdown"
		grid.columns = 2
		grid.theme_type_variation = &"StatsGap"
		for i in mini(rows.size(), MAX_ROWS):
			var r: Dictionary = rows[i]
			var what := str(r.get("label", ""))
			if not str(r.get("source", "")).is_empty():
				what += " · " + str(r["source"])
			var name_l := UiTheme.label(what, "CardSoftLabel")
			name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(name_l)
			grid.add_child(_amount_label(r, spec))
		col.add_child(grid)
		if rows.size() > MAX_ROWS:
			col.add_child(UiTheme.label(_more(rows.size() - MAX_ROWS), "SmallDimLabel"))
	if not str(spec.get("text", "")).is_empty():
		col.add_child(_wrapped(str(spec["text"]), "CardSoftLabel"))
	if not str(spec.get("hint", "")).is_empty():
		col.add_child(_wrapped(str(spec["hint"]), "SmallDimLabel"))
	return col


## The same card as plain text (for `tooltip_text`): signs carry the meaning
## where colour can't.
static func text(spec: Dictionary) -> String:
	var lines: PackedStringArray = []
	if not str(spec.get("title", "")).is_empty():
		lines.append(str(spec["title"]))
	if not str(spec.get("value", "")).is_empty():
		lines.append(str(spec["value"]))
	var rows: Array = sorted_rows(spec.get("rows", []))
	for i in mini(rows.size(), MAX_ROWS):
		var r: Dictionary = rows[i]
		var line := "%s  %s" % [str(r.get("label", "")), _amount_text(r, spec)]
		if not str(r.get("source", "")).is_empty():
			line += "  (%s)" % str(r["source"])
		lines.append(line)
	if rows.size() > MAX_ROWS:
		lines.append(_more(rows.size() - MAX_ROWS))
	for key: String in ["text", "hint"]:
		if not str(spec.get(key, "")).is_empty():
			lines.append(str(spec[key]))
	return "\n".join(lines)


static func _amount_text(r: Dictionary, spec: Dictionary) -> String:
	var unit := str(spec.get("unit", ""))
	var amount := float(r.get("amount", 0.0))
	return _num(amount) + unit if bool(r.get("base", false)) else signed(amount, unit)


static func _amount_label(r: Dictionary, spec: Dictionary) -> Label:
	var amount := float(r.get("amount", 0.0))
	var style := "CardLabel"
	if not bool(r.get("base", false)) and not is_zero_approx(amount):
		style = "CardGoodLabel" if is_good(amount, bool(spec.get("higher_is_worse", false))) else "CardBadLabel"
	var l := UiTheme.label(_amount_text(r, spec), style)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


static func _more(n: int) -> String:
	return String(TranslationServer.translate("tooltip.more_rows")).format({"n": n})


static func _num(x: float) -> String:
	return str(int(x)) if is_equal_approx(x, roundf(x)) else String.num(x, 1)


## A label that wraps at MAX_WIDTH when its text is longer.
static func _wrapped(t: String, style: String) -> Label:
	var l := UiTheme.label(t, style)
	if text_width(t, null, ThemeDB.fallback_font_size) > MAX_WIDTH - 24.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = MAX_WIDTH - 24.0
	return l
