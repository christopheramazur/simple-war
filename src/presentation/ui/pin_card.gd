class_name PinCard
extends UiWindow
## A hover card that can be kept (GDD 08 §8.3a last bullet, §8.4; sw-vwye.4).
##
## The caller builds the card's content (any Control) and says which target
## it describes: `show_for(key, target_rect, content)` when the pointer comes
## onto a target, `hide_for(key)` when it leaves. The card shows beside the
## target after the tooltip delay (the `tooltip_delay` setting, 150 ms when
## moving straight on from another card), to the right, else the left, else
## below, else above; clamped to the window, never over the target, and on the
## side where it covers least of what `avoid` names.
##
## It stays:
## - while the pointer is on it, or on its way to it: after leaving the
##   target the pointer has GRACE_SEC to reach the card and must stay in the
##   corridor (the triangle from where it left the target to the card's near
##   edge), so the card's buttons can be reached across other targets;
## - while the hold action is held (`hold_action`, default Alt; or
##   `set_held`), where it is, even when the pointer leaves;
## - when locked by a middle click on it (a lock mark shows). Middle click
##   again unlocks; Esc or a click outside closes it.
## While it stays, a new target does not replace it: the newest request
## waits and opens when the card closes, if the pointer is still on it.
##
## Keyboard and controller: `show_now` opens at once (focus or an inspect
## button) and keeps the card until `hide_for` and focus has left the card;
## `focus_card` moves focus into it. "Pin" in the header (`show_pin`), or
## `pin()` (the pin key), emits `pin_requested(key)`; the caller may
## `take_content()` in the handler to make a panel of it, then the card closes.
## The header reminds of the keys faintly (sw-af41): the pin key in the Pin
## button's corner, the hold key and the middle click beside it.
##
## The card owns the content it is given: replaced or dropped content is
## freed. It holds no game state; times run on its own clock (`tick`), so a
## test can drive it without waiting.

## The pointer came near enough to ask for a card and it opened.
signal card_shown(owner_key: Variant)
## The card closed (it emits UiWindow's `closed` too; the window stays for reuse).
signal dismissed(owner_key: Variant)
## "Pin" was pressed: the caller makes a panel of the card (see take_content).
signal pin_requested(owner_key: Variant)
## Locked or unlocked by middle click (or set_locked).
signal lock_changed(locked: bool)

enum Placement { RIGHT, LEFT, BELOW, ABOVE }

## Widest the card gets, in logical pixels (labels in it wrap).
const MAX_WIDTH: float = UiTooltip.MAX_WIDTH
## Space between the card and its target.
const GAP: float = 8.0
## Space kept between the card and the window's edges.
const EDGE: float = 8.0
## How long the pointer may take from the target to the card.
const GRACE_SEC: float = 0.3
## Slack around the corridor and the card, in pixels.
const SLACK: float = 6.0

## Whether the header shows a "Pin" button.
var show_pin: bool = true: set = set_show_pin
## The GUIDE action that keeps the card while held (DefaultKeys "hold_card").
var hold_action: GUIDEAction
## What else the player needs to see while the card shows: () -> Array of Rect2
## (global coordinates).
var avoid: Callable = func() -> Array: return []
## The delay in seconds; below 0 uses the `tooltip_delay` setting.
var delay_override: float = -1.0
## The pin key's name, shown faintly in the Pin button's corner ("" = none).
var pin_key: String = "": set = set_pin_key
## The hold key's name, in the faint reminder beside Pin.
var hold_key: String = "Alt": set = set_hold_key
## Whether `_process` drives `tick` with the real pointer (tests turn it off
## and call `tick` themselves).
var auto_tick: bool = true
## Where the card stands: empty, beside its target (`place`); else docked,
## {"corner": "top_right", "at": [x, y], "width": w} (see `docked`).
var dock: Dictionary = {}

var _card: PanelContainer
var _head: HBoxContainer
var _lock_mark: Label
var _pin_button: Button
var _key_hint: Label
var _holder: VBoxContainer

var _shown: bool = false
var _key: Variant = null
var _target: Rect2 = Rect2()
var _content: Control
var _side: Placement = Placement.RIGHT
var _by_focus: bool = false
var _locked: bool = false
var _forced_held: bool = false
var _owner_released: bool = false
var _on_target_before: bool = false
var _anchor: Vector2 = Vector2.ZERO
var _grace_t: float = -1.0
var _last_p: Vector2 = Vector2(-1e9, -1e9)
## {key, rect, content, wait}: waiting for the delay (nothing shown).
var _pending: Dictionary = {}
## {key, rect, content}: asked for while the card stays.
var _queued: Dictionary = {}
var _clock: float = 0.0
var _closed_at: float = -1e9


func _init() -> void:
	super()
	name = "PinCard"
	layer = UiWindow.Layer.HUD
	captures_keys = false
	esc_closes = false
	wanted = false
	_card = PanelContainer.new()
	_card.name = "Card"
	_card.theme_type_variation = &"HoverCardPanel"
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_card)
	var col := VBoxContainer.new()
	col.theme_type_variation = &"CardGap"
	_card.add_child(col)
	_head = HBoxContainer.new()
	_head.name = "Header"
	_head.theme_type_variation = &"CardGap"
	col.add_child(_head)
	_lock_mark = UiTheme.label(Words.say("card.locked"), "SmallDimLabel")
	_lock_mark.name = "LockMark"
	_lock_mark.tooltip_text = Words.say("card.locked.tip")
	_lock_mark.mouse_filter = Control.MOUSE_FILTER_PASS
	_lock_mark.visible = false
	_head.add_child(_lock_mark)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.add_child(spacer)
	_key_hint = UiKeyHint.make("")
	_head.add_child(_key_hint)
	_pin_button = Button.new()
	_pin_button.name = "Pin"
	_pin_button.text = Words.say("card.pin")
	_pin_button.tooltip_text = Words.say("card.pin.tip")
	_pin_button.custom_minimum_size = Vector2(56, 32)
	_pin_button.pressed.connect(_on_pin)
	_head.add_child(_pin_button)
	_holder = VBoxContainer.new()
	_holder.name = "Content"
	col.add_child(_holder)
	_card.minimum_size_changed.connect(_on_card_resized)
	_update_head()


# --- the API -------------------------------------------------------------------

## The pointer is on a target: show `content` for it after the delay. The
## same key while shown refreshes the content at once. Returns false when the
## card stays for another target (held, locked, hovered or on the way): the
## request then waits for it to close.
func show_for(owner_key: Variant, target_rect: Rect2, content: Control) -> bool:
	if _shown and owner_key == _key:
		_target = target_rect
		_owner_released = false
		_set_content(content)
		return true
	if _shown and _keeps(_pointer()):
		if not _queued.is_empty() and _queued["content"] != content:
			_free_content(_queued["content"])
		_queued = {"key": owner_key, "rect": target_rect, "content": content}
		return false
	if _shown:
		dismiss()
	if not _pending.is_empty() and _pending["key"] == owner_key:
		if _pending["content"] != content:
			_free_content(_pending["content"])
		_pending["rect"] = target_rect
		_pending["content"] = content
		return true
	if not _pending.is_empty() and _pending["content"] != content:
		_free_content(_pending["content"])
	_pending = {"key": owner_key, "rect": target_rect, "content": content, "wait": _wait()}
	return true


## The pointer (or focus) left the target. A card that stays keeps showing;
## otherwise it closes, after the grace path if the pointer heads to it.
func hide_for(owner_key: Variant) -> void:
	if not _pending.is_empty() and _pending["key"] == owner_key:
		_drop(_pending)
		_pending = {}
	if not _queued.is_empty() and _queued["key"] == owner_key:
		_drop(_queued)
		_queued = {}
	if _shown and _key == owner_key:
		_owner_released = true


## Opens at once (keyboard or controller focus, an inspect button). Replaces
## whatever shows. The card stays until `hide_for(owner_key)` with focus
## outside it, Esc, or a click outside.
func show_now(target_rect: Rect2, content: Control, owner_key: Variant = &"focus") -> void:
	_drop(_pending)
	_pending = {}
	_drop(_queued)
	_queued = {}
	if _shown and _key == owner_key:
		_target = target_rect
		_owner_released = false
		_by_focus = true
		_set_content(content)
		return
	if _shown:
		dismiss()
		_drop(_pending)
		_pending = {}
	_open(owner_key, target_rect, content, true, _pointer())


## Moves keyboard focus to the card's first focusable control. False when
## it has none or is not shown.
func focus_card() -> bool:
	if not _shown:
		return false
	var c := _first_focusable(_holder)
	if c == null and show_pin:
		c = _pin_button
	if c == null:
		return false
	c.grab_focus()
	return true


## Closes the card now (no grace) and frees its content.
func dismiss() -> void:
	if not _shown:
		return
	var key: Variant = _key
	_shown = false
	_locked = false
	_by_focus = false
	_grace_t = -1.0
	_owner_released = false
	_key = null
	if _content != null:
		_free_content(_content)
		_content = null
	_closed_at = _clock
	wanted = false
	_update_head()
	dismissed.emit(key)
	closed.emit()
	if not _queued.is_empty():
		var q := _queued
		_queued = {}
		if (q["rect"] as Rect2).has_point(_last_p):
			_pending = {"key": q["key"], "rect": q["rect"], "content": q["content"], "wait": _wait()}
		else:
			_drop(q)


## Detaches and returns the shown content (for a panel made by Pin); the
## card no longer frees it.
func take_content() -> Control:
	var c := _content
	if c != null and c.minimum_size_changed.is_connected(_on_card_resized):
		c.minimum_size_changed.disconnect(_on_card_resized)
	if c != null and c.get_parent() == _holder:
		_holder.remove_child(c)
	_content = null
	return c


func set_locked(on: bool) -> void:
	if not _shown or on == _locked:
		return
	_locked = on
	_update_head()
	lock_changed.emit(on)


## Keeps the card as if the hold action were held (for callers without
## GUIDE, and tests).
func set_held(on: bool) -> void:
	_forced_held = on


func set_pin_key(text: String) -> void:
	pin_key = text
	if _pin_button != null:
		UiKeyHint.corner(_pin_button, text)
		_pin_button.tooltip_text = Words.say("card.pin.tip") if text.is_empty() else Words.say("card.pin.tip.key", {"key": text})


func set_hold_key(text: String) -> void:
	hold_key = text
	if _head != null:
		_update_head()


## Pins the shown card (the pin key): as the Pin button. False when none shows.
func pin() -> bool:
	if not _shown or not show_pin:
		return false
	_on_pin()
	return true


func set_show_pin(on: bool) -> void:
	show_pin = on
	if _head != null:
		_update_head()


func is_shown() -> bool:
	return _shown


func is_locked() -> bool:
	return _shown and _locked


func is_held() -> bool:
	return _forced_held or (hold_action != null and hold_action.value_bool)


## Whether the card is kept in place whatever the pointer does (locked or held).
func is_pinned() -> bool:
	return _shown and (_locked or is_held())


## The key of the target shown (null when nothing shows).
func shown_key() -> Variant:
	return _key


## The key waiting for the delay (null when none).
func pending_key() -> Variant:
	return null if _pending.is_empty() else _pending["key"]


## The key asked for while the card stays (null when none).
func queued_key() -> Variant:
	return null if _queued.is_empty() else _queued["key"]


func content() -> Control:
	return _content


## Which side of its target the card is on.
func side() -> Placement:
	return _side


## The card's rectangle in global (canvas) coordinates.
func card_rect() -> Rect2:
	return Rect2(_card.global_position, _card.size)


## Where a card of `card` size goes beside `target` inside `bounds`: right,
## else left, else below, else above (EDGE from the window's edges), never
## over the target; of the sides that fit, the first that covers least of
## `keep_off` (Rect2s); when no side fits, the roomiest side, clamped.
## Returns {position: Vector2, side: Placement}.
static func place(target: Rect2, card: Vector2, bounds: Rect2, keep_off: Array = []) -> Dictionary:
	var inner := bounds.grow(-EDGE)
	var y := _span(target.position.y, inner.position.y, inner.end.y, card.y)
	var x := _span(target.position.x, inner.position.x, inner.end.x, card.x)
	var fits: Array[Dictionary] = []
	if target.end.x + GAP + card.x <= inner.end.x:
		fits.append({"position": Vector2(target.end.x + GAP, y), "side": Placement.RIGHT})
	if target.position.x - GAP - card.x >= inner.position.x:
		fits.append({"position": Vector2(target.position.x - GAP - card.x, y), "side": Placement.LEFT})
	if target.end.y + GAP + card.y <= inner.end.y:
		fits.append({"position": Vector2(x, target.end.y + GAP), "side": Placement.BELOW})
	if target.position.y - GAP - card.y >= inner.position.y:
		fits.append({"position": Vector2(x, target.position.y - GAP - card.y), "side": Placement.ABOVE})
	var clearest := {}
	var least := INF
	for f in fits:
		var covers := 0.0
		for r: Rect2 in keep_off:
			covers += Rect2(f["position"], card).intersection(r).get_area()
		if covers < least:
			least = covers
			clearest = f
	if not clearest.is_empty():
		return clearest
	var room := {Placement.RIGHT: inner.end.x - target.end.x, Placement.LEFT: target.position.x - inner.position.x,
		Placement.BELOW: inner.end.y - target.end.y, Placement.ABOVE: target.position.y - inner.position.y}
	var best: Placement = Placement.RIGHT
	for s: Placement in room:
		if room[s] > room[best]:
			best = s
	var at := Vector2.ZERO
	match best:
		Placement.RIGHT:
			at = Vector2(_span(target.end.x + GAP, inner.position.x, inner.end.x, card.x), y)
		Placement.LEFT:
			at = Vector2(_span(target.position.x - GAP - card.x, inner.position.x, inner.end.x, card.x), y)
		Placement.BELOW:
			at = Vector2(x, _span(target.end.y + GAP, inner.position.y, inner.end.y, card.y))
		Placement.ABOVE:
			at = Vector2(x, _span(target.position.y - GAP - card.y, inner.position.y, inner.end.y, card.y))
	return {"position": at, "side": best}


## Where a docked card of `card` size goes in `bounds` (sw-iqz6.4): at
## `dock.corner` ("top_left", "top_right", "bottom_left", "bottom_right"),
## `dock.at` [x, y] in from that corner, kept inside the window; at the
## mirrored corner (left for right) when that would cover `target`. `side`
## says where it lies from the target, for the grace corridor.
## Returns {position: Vector2, side: Placement}.
static func docked(target: Rect2, card: Vector2, bounds: Rect2, spec: Dictionary) -> Dictionary:
	var corner := String(spec.get("corner", "top_right"))
	var at: Array = spec.get("at", [EDGE, EDGE])
	var off := Vector2(float(at[0]), float(at[1])) if at.size() >= 2 else Vector2(EDGE, EDGE)
	var pos := _corner_at(corner, off, card, bounds)
	if Rect2(pos, card).intersects(target):
		var mirrored := corner.replace("left", "@").replace("right", "left").replace("@", "right")
		pos = _corner_at(mirrored, off, card, bounds)
	var d := pos + card * 0.5 - target.get_center()
	var side: Placement = (Placement.RIGHT if d.x >= 0.0 else Placement.LEFT) if absf(d.x) >= absf(d.y) 		else (Placement.BELOW if d.y >= 0.0 else Placement.ABOVE)
	return {"position": pos, "side": side}


static func _corner_at(corner: String, off: Vector2, card: Vector2, bounds: Rect2) -> Vector2:
	var inner := bounds.grow(-EDGE)
	var x := bounds.end.x - off.x - card.x if corner.ends_with("right") else bounds.position.x + off.x
	var y := bounds.end.y - off.y - card.y if corner.begins_with("bottom") else bounds.position.y + off.y
	return Vector2(_span(x, inner.position.x, inner.end.x, card.x), _span(y, inner.position.y, inner.end.y, card.y))


## The shipped placement of the hover card `id` (data/ui/hover_cards.json):
## its `dock`, or {} when it stands beside its target.
static func dock_for(id: String, path := "res://data/ui/hover_cards.json") -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var spec: Variant = data.get(id) if data is Dictionary else null
	if not spec is Dictionary or String(spec.get("place", "beside")) != "dock":
		return {}
	return spec


func _max_width() -> float:
	return minf(MAX_WIDTH, float(dock.get("width", MAX_WIDTH)))


## `v` kept so [v, v + length] lies in [lo, hi]; the start wins when it can't.
static func _span(v: float, lo: float, hi: float, length: float) -> float:
	return maxf(lo, minf(v, hi - length))


# --- time and the pointer --------------------------------------------------------

func _process(delta: float) -> void:
	if auto_tick:
		tick(delta, get_global_mouse_position())


## Advances the card's clock by `delta` seconds with the pointer at `p`
## (global coordinates): opens a due card, and closes one the pointer has
## left (after the grace path) unless it stays.
func tick(delta: float, p: Vector2) -> void:
	_clock += delta
	_last_p = p
	if not _shown:
		if _pending.is_empty():
			return
		_pending["wait"] = float(_pending["wait"]) - delta
		if float(_pending["wait"]) <= 0.0:
			var d := _pending
			_pending = {}
			_open(d["key"], d["rect"], d["content"], false, p)
		return
	var on_card := card_rect().grow(1.0).has_point(p)
	var on_target := not _owner_released and _target.has_point(p)
	if _sticky() or on_card:
		_grace_t = -1.0
		_on_target_before = on_target
		if on_target:
			_anchor = p
		return
	if on_target:
		_grace_t = -1.0
		_on_target_before = true
		_anchor = p
		return
	if _on_target_before:
		_on_target_before = false
		_grace_t = 0.0
	elif _grace_t >= 0.0:
		_grace_t += delta
	if _grace_t < 0.0 or _grace_t > GRACE_SEC or not _in_corridor(p):
		dismiss()


## Whether a new target must wait: the card stays, or the pointer is on it
## or on its way to it.
func _keeps(p: Vector2) -> bool:
	if _sticky() or card_rect().grow(1.0).has_point(p):
		return true
	if _grace_t > GRACE_SEC:
		return false
	return (_grace_t >= 0.0 or _on_target_before) and not _target.has_point(p) and _in_corridor(p)


func _sticky() -> bool:
	return _locked or is_held() or _focus_inside() or (_by_focus and not _owner_released)


## The pointer is on the card or inside the triangle from where it left the
## target to the card's near edge.
func _in_corridor(p: Vector2) -> bool:
	var c := card_rect().grow(SLACK)
	if c.has_point(p):
		return true
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var back := Vector2.ZERO
	match _side:
		Placement.RIGHT:
			a = c.position
			b = Vector2(c.position.x, c.end.y)
			back = Vector2.LEFT
		Placement.LEFT:
			a = Vector2(c.end.x, c.position.y)
			b = c.end
			back = Vector2.RIGHT
		Placement.BELOW:
			a = c.position
			b = Vector2(c.end.x, c.position.y)
			back = Vector2.UP
		Placement.ABOVE:
			a = Vector2(c.position.x, c.end.y)
			b = c.end
			back = Vector2.DOWN
	return Geometry2D.point_is_inside_triangle(p, _anchor + back * SLACK * 2.0, a, b)


func _pointer() -> Vector2:
	if auto_tick and is_inside_tree():
		return get_global_mouse_position()
	return _last_p


func _wait() -> float:
	var d := delay_override if delay_override >= 0.0 else UiTooltip.delay()
	if _clock - _closed_at < float(UiTooltip.NEIGHBOUR_MS) / 1000.0:
		d = minf(d, UiTooltip.NEIGHBOUR_DELAY)
	return d


# --- input ----------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _shown or not is_visible_in_tree():
		return
	var mb := event as InputEventMouseButton
	if mb != null:
		if not mb.pressed or mb.button_index > MOUSE_BUTTON_MIDDLE:
			return
		var p := get_global_transform() * (make_input_local(mb) as InputEventMouseButton).position
		var on_card := card_rect().has_point(p)
		if mb.button_index == MOUSE_BUTTON_MIDDLE and on_card:
			set_locked(not _locked)
			get_viewport().set_input_as_handled()
		elif not on_card and (_locked or _by_focus or _owner_released or not _target.has_point(p)):
			dismiss()
		return
	if event.is_action_pressed(&"ui_cancel"):
		var consume := _locked or _by_focus or _focus_inside()
		dismiss()
		if consume:
			get_viewport().set_input_as_handled()


# --- inside ---------------------------------------------------------------------

func _open(owner_key: Variant, target_rect: Rect2, content: Control, by_focus: bool, p: Vector2) -> void:
	_key = owner_key
	_target = target_rect
	_by_focus = by_focus
	_owner_released = false
	_locked = false
	_grace_t = -1.0
	_on_target_before = true
	_anchor = p if target_rect.has_point(p) else target_rect.get_center()
	_set_content(content)
	_shown = true
	wanted = true
	_update_head()
	_place()
	card_shown.emit(owner_key)


func _set_content(c: Control) -> void:
	if c == _content:
		return
	if _content != null:
		_free_content(_content)
	_content = c
	if c != null:
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
		_holder.add_child(c)
		_cap_width(c)
		# Wrapped labels are as tall as a column until they are laid out. The
		# card itself reports no change when new content ends as tall as the old.
		c.minimum_size_changed.connect(_on_card_resized)
	_place()


## Wraps the content's long labels so the card stays within MAX_WIDTH.
func _cap_width(n: Node) -> void:
	if n is Label and (n as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
		UiTooltip.wrap_label(n as Label, _max_width() - 24.0)
	for c in n.get_children():
		_cap_width(c)


func _place() -> void:
	if not _shown or not is_inside_tree():
		return
	_card.size = _card.get_combined_minimum_size()
	var at := place(_target, _card.size, get_global_rect(), avoid.call()) if dock.is_empty() 		else docked(_target, _card.size, get_global_rect(), dock)
	_card.global_position = at["position"]
	_side = at["side"]


func _notification(what: int) -> void:
	# Content waiting outside the tree goes with the card.
	if what == NOTIFICATION_PREDELETE:
		for request: Dictionary in [_pending, _queued]:
			if not request.is_empty() and is_instance_valid(request["content"]):
				(request["content"] as Node).free()


func _on_card_resized() -> void:
	_place.call_deferred()


func _update_head() -> void:
	_lock_mark.visible = _locked
	if _locked:
		_key_hint.text = Words.say("card.keys.locked")
	else:
		_key_hint.text = Words.say("card.keys") if hold_key.is_empty() else Words.say("card.keys.hold", {"key": hold_key})
	_pin_button.visible = show_pin
	_head.visible = show_pin or _locked


func _on_pin() -> void:
	var key: Variant = _key
	pin_requested.emit(key)
	dismiss()


func _focus_inside() -> bool:
	var vp := get_viewport()
	var f := vp.gui_get_focus_owner() if vp != null else null
	return f != null and _card.is_ancestor_of(f)


func _drop(request: Dictionary) -> void:
	if not request.is_empty():
		_free_content(request["content"])


func _free_content(c: Variant) -> void:
	# Untyped: it may already be freed.
	if not is_instance_valid(c):
		return
	var n := c as Control
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.queue_free()


static func _first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and (c as Control).focus_mode == Control.FOCUS_ALL and (c as Control).is_visible_in_tree():
			return c
		var deeper := _first_focusable(c)
		if deeper != null:
			return deeper
	return null
