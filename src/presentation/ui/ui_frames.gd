class_name UiFrames
extends Control
## The floating panels over a screen's view (GDD 08 §8.3a), built from a
## layout's "frames" list (UiLayout). Each frame is pinned to the window
## corner nearest it, at an offset, so it stays put when the window
## resizes. In play the frames are locked; arrange mode (F10, or the game
## menu) lets the player move, resize and group them, snapping an edge to
## the window's or another panel's edge within 8 px (else to an 8 px grid),
## and every change is saved through `changed`.
##
## Frame spec keys: id, title + panels (one page) or pages [{title,
## panels}] (tabs), views (the screen views it belongs to; none = all),
## corner (top_left | top_right | bottom_left | bottom_right), at [x, y]
## (offset in from that corner), size [width, max height], folded, page,
## after (the id of a frame in the same corner that this one comes next to,
## further in, while that one shows, so a column of frames has no gaps),
## over (it comes and goes over the view, so the view keeps no room for it),
## small (what any of these are instead in a small window). Titles are keys of
## locales/en.csv, or the words themselves.

## The arrangement changed (moved, resized, folded, grouped): save it.
signal changed
## Arrange mode started or ended.
signal arranging_changed(on: bool)
## The frames were laid out again: what they cover may have changed.
signal placed

const CORNERS: Array[String] = ["top_left", "top_right", "bottom_left", "bottom_right"]
const SNAP := 8.0
## How close (px) an edge of an arranged frame must come to a window edge or
## another panel's edge to snap onto it (GDD 08 §8.3a, sw-vwye.7).
const EDGE_REACH := 8.0
## At most this many panels share a frame as tabs (GDD 08 §8.3a).
const MAX_PAGES := 5
const FRAME_KEYS: Array[String] = ["id", "title", "panels", "pages", "views", "corner", "at", "size", "folded", "page", "after", "small", "transient", "over"]
## What "small" may say otherwise.
const SMALL_KEYS: Array[String] = ["corner", "at", "size", "folded", "page", "after"]
## A window narrower or lower than this (in logical px) is small.
const SMALL := Vector2(1000, 600)

var arranging: bool = false
## The arrange key's name: shown faintly on every frame and on the Done
## button (sw-af41); the screen sets it from its bindings.
var arrange_key: String = "F10": set = set_arrange_key
## The frames in drawing order.
var frames: Array[UiFrame] = []
## The screen's panels (id -> Control), so frames can be rebuilt.
var panels: Dictionary = {}

## Panel id -> the word beside its title (set_note).
var _notes: Dictionary = {}
var _specs: Array = []
var _view: String = ""
var _shade: ColorRect
var _hint: PanelContainer
var _layer: Control
var _spare: Control
var _hold_from: int = -1
var _pin_seq: int = 0


func _init() -> void:
	name = "Frames"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade = ColorRect.new()
	_shade.name = "ArrangeShade"
	_shade.color = Color(0, 0, 0, 0.35)
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP  # the view is paused while arranging
	_shade.hide()
	add_child(_shade)
	_layer = Control.new()
	_layer.name = "Layer"
	_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_layer)
	_spare = Control.new()
	_spare.name = "Spare"
	_spare.hide()
	add_child(_spare)
	_hint = _make_hint()
	_hint.hide()
	add_child(_hint)
	resized.connect(_on_resized)


## What is wrong with a frames list for these panel ids ([] if nothing);
## `placed` collects the panel ids it places.
static func validate(list: Variant, panel_ids: Array, placed: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if not list is Array:
		out.append("frames must be a list")
		return out
	var ids := {}
	for f: Variant in list:
		if not f is Dictionary:
			out.append("a frame must be an object")
			continue
		var fd: Dictionary = f
		var fid := str(fd.get("id", ""))
		if fid.is_empty() or ids.has(fid):
			out.append("frame ids must be present and unique ('%s')" % fid)
		ids[fid] = true
		for k: String in fd:
			if not FRAME_KEYS.has(k):
				out.append("frame %s: unknown key '%s'" % [fid, k])
		if fd.has("corner") and not CORNERS.has(str(fd["corner"])):
			out.append("frame %s: corner is one of %s" % [fid, ", ".join(CORNERS)])
		for k: String in ["at", "size"]:
			if fd.has(k) and not (fd[k] is Array and (fd[k] as Array).size() == 2):
				out.append("frame %s: %s is [x, y]" % [fid, k])
		if fd.has("small"):
			if not fd["small"] is Dictionary:
				out.append("frame %s: small must be an object" % fid)
			else:
				for k: String in fd["small"]:
					if not SMALL_KEYS.has(k):
						out.append("frame %s: small has no key '%s'" % [fid, k])
		var pages := normal_pages(fd)
		if pages.is_empty():
			out.append("frame %s: needs panels or pages" % fid)
		if pages.size() > MAX_PAGES:
			out.append("frame %s: at most %d pages" % [fid, MAX_PAGES])
		for page: Dictionary in pages:
			for pid: Variant in page.get("panels", []):
				var p := str(pid)
				if not panel_ids.has(p):
					out.append("frame %s: no panel '%s' on this screen" % [fid, p])
				elif placed.has(p):
					out.append("panel '%s' is placed twice" % p)
				placed[p] = true
	return out


## A frame's pages, from "pages" or the one-page shorthand "title" + "panels".
static func normal_pages(fd: Dictionary) -> Array:
	if fd.get("pages") is Array:
		return (fd["pages"] as Array).filter(func(p: Variant) -> bool: return p is Dictionary)
	if fd.get("panels") is Array:
		return [{"title": str(fd.get("title", "")), "panels": fd["panels"]}]
	return []


## A copy of a frame's spec with its pages written out.
static func normal(fd: Dictionary) -> Dictionary:
	var spec := fd.duplicate(true)
	spec["pages"] = normal_pages(spec).duplicate(true)
	spec.erase("title")
	spec.erase("panels")
	return spec


## Builds (or rebuilds) the frames from `list`, taking panels from
## `screen_panels`; a panel no frame lists is left where it is.
func load_frames(list: Array, screen_panels: Dictionary) -> void:
	panels = screen_panels
	for f: UiFrame in frames:
		_release(f)
	frames.clear()
	_specs = []
	for fd: Dictionary in list:
		var spec := normal(fd)
		_specs.append(spec)
		_add_frame(spec)
	set_view(_view)


## The arrangement as a frames list (what the layout file stores).
func to_data() -> Array:
	var out: Array = []
	for f: UiFrame in frames:
		if not bool(f.spec.get("transient", false)):  # a pinned card lasts this session only
			out.append(f.spec.duplicate(true))
	return out


## Makes a pinned card a frame of its own (PinCard "Pin", GDD 08 §8.3a):
## `content` is owned by the frame from now on; it shows in view `view`,
## near `global_at`, until its close button. It is not saved.
func add_pinned(title: String, content: Control, global_at: Vector2, view: String) -> UiFrame:
	_pin_seq += 1
	var pid := "pinned_%d" % _pin_seq
	panels[pid] = content
	var want := content.get_combined_minimum_size()
	var spec := {"id": pid, "pages": [{"title": title, "panels": [pid]}], "views": [view] if not view.is_empty() else [],
		"size": [clampf(want.x + 24.0, UiFrame.MIN_SIZE.x, 420.0), 420.0], "transient": true}
	spec.merge(_settled(Rect2(global_at - get_global_rect().position, Vector2(spec["size"][0], minf(want.y + 48.0, 420.0)))), true)
	_specs.append(spec)
	_add_frame(spec)
	var f: UiFrame = frames[-1]
	_show(f)
	changed.emit()
	return f


## Closes a pinned card's frame and frees what it showed.
func close_pinned(f: UiFrame) -> void:
	if not frames.has(f):
		return
	var ids: Array = f.page_panels(0)
	_specs.erase(f.spec)
	frames.erase(f)
	_release(f)
	for pid: Variant in ids:
		var c: Control = panels.get(str(pid))
		panels.erase(str(pid))
		if c != null and is_instance_valid(c):
			c.queue_free()
	changed.emit()


func frame(frame_id: String) -> UiFrame:
	for f: UiFrame in frames:
		if f.id() == frame_id:
			return f
	return null


## The frame that holds panel `panel_id` (null if none).
func frame_of(panel_id: String) -> UiFrame:
	for f: UiFrame in frames:
		for i: int in f.pages().size():
			if f.page_panels(i).has(panel_id):
				return f
	return null


## A word beside the title of the page that holds panel `panel_id`, folded or
## not ("2 new"); "" for none. It stays through the player's regrouping.
func set_note(panel_id: String, text: String) -> void:
	if str(_notes.get(panel_id, "")) == text:
		return
	_notes[panel_id] = text
	var f := frame_of(panel_id)
	if f != null:
		_note_pages(f)


func _note_pages(f: UiFrame) -> void:
	for i: int in f.pages().size():
		var parts := PackedStringArray()
		for pid: Variant in f.page_panels(i):
			if not str(_notes.get(str(pid), "")).is_empty():
				parts.append(str(_notes[str(pid)]))
		f.set_note(i, " · ".join(parts))


## Shows the frames of view `v` ("overworld", "battle") that have something
## to show (all of that view's frames while arranging).
func set_view(v: String) -> void:
	_view = v
	for f: UiFrame in frames:
		_show(f)
	place_all()


func set_arrange_key(text: String) -> void:
	arrange_key = text
	for f: UiFrame in frames:
		f.arrange_key = text
	var done := _hint.find_child("DoneArranging", true, false) as Button if _hint != null else null
	if done != null:
		done.text = _done_text()


## Starts or ends arrange mode.
func set_arranging(on: bool) -> void:
	if on == arranging:
		return
	arranging = on
	_shade.visible = on
	_hint.visible = on
	if on:
		move_child(_hint, -1)
	for f: UiFrame in frames:
		f.arranging = on
		_show(f)
	place_all()
	arranging_changed.emit(on)


func toggle_arranging() -> void:
	set_arranging(not arranging)


## The arrange key went down: a tap toggles arrange mode; a hold arranges
## until it is let go (GDD 08 §8.3a).
func hold_key_down() -> void:
	if arranging:
		set_arranging(false)
		_hold_from = -1
	else:
		set_arranging(true)
		_hold_from = Time.get_ticks_msec()


func hold_key_up() -> void:
	if _hold_from >= 0 and Time.get_ticks_msec() - _hold_from > 350:
		set_arranging(false)
	_hold_from = -1


## Frames docked side by side need this much width; a narrower screen (a large
## interface scale) narrows them all alike instead of letting them overlap.
const FULL_WIDTH: float = 1000.0


func squeeze() -> float:
	return squeeze_in(size.x)


static func squeeze_in(width: float) -> float:
	return clampf(width / FULL_WIDTH, 0.6, 1.0) if width > 0.0 else 1.0


static func is_small(room: Vector2) -> bool:
	return room.x > 0.0 and (room.x < SMALL.x or room.y < SMALL.y)


func _on_resized() -> void:
	for f: UiFrame in frames:
		f.small = is_small(size)
	place_all()


## Places every frame from its corner and offset, inside the window: bottom
## ones first (a top one stops above them), and each one behind the frame it
## comes after.
func place_all() -> void:
	var done: Array[UiFrame] = []
	for bottom: bool in [true, false]:
		for f: UiFrame in frames:
			if str(f.value("corner", "")).begins_with("bottom") == bottom:
				_place_after(f, done)
	placed.emit()


func _place_after(f: UiFrame, done: Array[UiFrame], depth: int = 0) -> void:
	if done.has(f) or depth > frames.size():
		return
	var g := frame(str(f.value("after", "")))
	if g != null and g != f:
		_place_after(g, done, depth + 1)
	if not done.has(f):
		done.append(f)
		place(f)


## Where this view's frames lie (this control's px), for the view under them to
## keep clear of. A frame counts at the size its spec gives it, not at its
## content's size now, so the view does not jump as cards fill and empty.
func covered() -> Array[Rect2]:
	var list: Array = []
	for f: UiFrame in frames:
		var views: Array = f.spec.get("views", [])
		if not bool(f.spec.get("over", false)) and not bool(f.spec.get("transient", false)) and f.has_panels() \
				and (views.is_empty() or views.has(_view)):
			list.append(f.spec)
	var out: Array[Rect2] = []
	for r: Rect2 in boxes(list, size).values():
		out.append(r)
	return out


## Where the frames on show lie now (this control's px).
func shown() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for f: UiFrame in frames:
		if f.visible:
			out.append(Rect2(f.position, f.size))
	return out


## Where the frames of `list` (specs) lie in a window of `room`, each at the
## size its spec gives it: id -> Rect2.
static func boxes(list: Array, room: Vector2) -> Dictionary:
	var by_id := {}
	for spec: Dictionary in list:
		by_id[str(spec.get("id", ""))] = spec
	var out := {}
	for id: String in by_id:
		_box(id, by_id, room, out, 0)
	return out


static func _box(id: String, by_id: Dictionary, room: Vector2, out: Dictionary, depth: int) -> void:
	if out.has(id) or depth > by_id.size():
		return
	var spec: Dictionary = by_id[id]
	var tight := is_small(room)
	var at: Array = UiFrame.said(spec, "at", tight, [0, 0])
	var full: Array = UiFrame.said(spec, "size", tight, [UiFrame.MIN_SIZE.x, 300])
	var s := Vector2(maxf(float(full[0]) * squeeze_in(room.x), UiFrame.MIN_SIZE.x), float(full[1]))
	if bool(UiFrame.said(spec, "folded", tight, false)):
		s.y = UiFrame.MIN_SIZE.y * 0.6
	var corner := str(UiFrame.said(spec, "corner", tight, "top_left"))
	var way_in := float(at[1])
	var x := float(at[0]) * squeeze_in(room.x)
	if corner.ends_with("right"):
		x = room.x - x - s.x
	var ahead := str(UiFrame.said(spec, "after", tight, ""))
	if by_id.has(ahead) and ahead != id:
		_box(ahead, by_id, room, out, depth + 1)
		if out.has(ahead) and _in_line(corner, x, s.x, str(UiFrame.said(by_id[ahead], "corner", tight, "top_left")), out[ahead]):
			way_in = (room.y - (out[ahead] as Rect2).position.y if corner.begins_with("bottom") else (out[ahead] as Rect2).end.y) + SNAP
	out[id] = Rect2(x, room.y - way_in - s.y if corner.begins_with("bottom") else way_in, s.x, s.y)


## Whether a frame at `corner`, from `x` on, `width` wide, is in the way of the
## box `ahead` at `its_corner`: only then does it come after it.
static func _in_line(corner: String, x: float, width: float, its_corner: String, ahead: Rect2) -> bool:
	return corner == its_corner and x < ahead.end.x and ahead.position.x < x + width


func place(f: UiFrame) -> void:
	var room := size
	f.squeeze = squeeze()
	f.small = is_small(size)
	var s := f.spec_size()
	var w := minf(s.x, room.x)
	var at: Array = f.value("at", [0, 0])
	var corner := str(f.value("corner", "top_left"))
	var bottom := corner.begins_with("bottom")
	var x := float(at[0]) * f.squeeze
	var y := float(at[1])
	var pos := Vector2.ZERO
	pos.x = room.x - x - w if corner.ends_with("right") else x
	pos.x = clampf(pos.x, 0.0, maxf(room.x - w, 0.0))
	var g := frame(str(f.value("after", "")))
	if g != null and g != f and g.visible and _in_line(corner, pos.x, w, str(g.value("corner", "top_left")), Rect2(g.position, g.size)):
		y = (room.y - g.position.y if bottom else g.position.y + g.size.y) + SNAP
	# Never taller than the window; a top frame also ends above a bottom frame
	# it would run into (GDD 08 §8.3a: panels do not overlap).
	f.cap = room.y - y - SNAP
	if not bottom:
		for b: UiFrame in frames:
			if b == f or not b.visible or not str(b.value("corner", "")).begins_with("bottom"):
				continue
			if b.position.x < pos.x + w and pos.x < b.position.x + b.size.x and b.position.y > y:
				f.cap = minf(f.cap, b.position.y - SNAP - y)
	f.fit()
	var h := f.size.y
	# A bottom frame keeps its bottom edge where the player set it; a frame
	# that fits its content shorter grows from there.
	pos.y = room.y - y - h if bottom else y
	pos.y = clampf(pos.y, 0.0, maxf(room.y - h, 0.0))
	f.position = pos


## Resets every frame to the shipped arrangement `list` (and saves).
func reset_to(list: Array) -> void:
	load_frames(list, panels)
	changed.emit()


# --- settling what the player did while arranging ---------------------------

func _on_arranged(what: Dictionary, f: UiFrame) -> void:
	var pointer: Vector2 = what.get("pointer", Vector2.ZERO)
	match str(what.get("kind", "")):
		"move":
			var onto := _frame_head_at(pointer, f)
			var pinned := bool(f.spec.get("transient", false)) or (onto != null and bool(onto.spec.get("transient", false)))
			if onto != null and not pinned and onto.pages().size() + f.pages().size() <= MAX_PAGES:
				_group(f, onto)
				return
			# An edge within reach of a window or panel edge lands on it.
			var snap := snap_edges(what["rect"], size, _others(f))
			# What it shows may be cut short by a frame below it; its own size stays.
			_settle(f, snap["rect"], ["corner", "at"], snap["axes"])
			if not str(f.value("after", "")).is_empty():
				f.keep("after", "")  # it stays where the player put it
		"resize":
			var grown := snap_edges(what["rect"], size, _others(f), true)
			_settle(f, grown["rect"], ["corner", "at", "size"], grown["axes"])
		"tab":
			_tab_out(f, int(what.get("page", -1)), pointer)
			return
	place_all()
	changed.emit()


## Keeps a frame where it was dropped, or as large as it was made. `exact`
## marks the axes that snapped to an edge (see `snap_edges`).
func _settle(f: UiFrame, rect: Rect2, keys: Array = ["corner", "at", "size"], exact: Vector2 = Vector2.ZERO) -> void:
	var to := _settled(rect, exact)
	for key: String in keys:
		f.keep(key, to[key])


## The rects of the shown frames other than `f` (the edges it may snap to).
func _others(f: UiFrame) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for g: UiFrame in frames:
		if g != f and g.visible:
			out.append(Rect2(g.position, g.size))
	return out


## `rect` (host px) with each edge that lies within EDGE_REACH of a window
## edge (0 or `room`) or of an edge of one of `others` moved onto it. A move
## (`grow` false) shifts the frame by the nearer of its two edges on each
## axis. A resize (`grow` true) moves only the bottom-right edges, which is
## the only corner it is dragged from, so the frame grows or shrinks to meet
## the target. Returns {"rect": Rect2, "axes": Vector2} where an axis is 1 when
## it snapped (0 when it did not, so the grid applies there).
static func snap_edges(rect: Rect2, room: Vector2, others: Array[Rect2], grow: bool = false) -> Dictionary:
	var pos := rect.position
	var sz := rect.size
	var axes := Vector2.ZERO
	for axis: int in 2:
		var targets: Array[float] = [0.0, room[axis]]
		for o: Rect2 in others:
			targets.append(o.position[axis])
			targets.append(o.end[axis])
		var edges: Array[float] = [rect.end[axis]]
		if not grow:
			edges.append(rect.position[axis])
		var found := false
		var best := 0.0
		for t: float in targets:
			for e: float in edges:
				var d := t - e
				if absf(d) <= EDGE_REACH and (not found or absf(d) < absf(best)):
					found = true
					best = d
		if not found:
			continue
		if axis == 0:
			axes.x = 1.0
			if grow:
				sz.x += best
			else:
				pos.x += best
		else:
			axes.y = 1.0
			if grow:
				sz.y += best
			else:
				pos.y += best
	return {"rect": Rect2(pos, sz), "axes": axes}


## The corner, offset and size of a frame dropped at `rect`. An `exact` axis
## keeps the place it was dropped at; the others go to the 8 px grid.
func _settled(rect: Rect2, exact: Vector2 = Vector2.ZERO) -> Dictionary:
	var pos := rect.position.snapped(Vector2(SNAP, SNAP))
	var sz := rect.size.snapped(Vector2(SNAP, SNAP))
	if exact.x > 0.0:
		pos.x = rect.position.x
		sz.x = rect.size.x
	if exact.y > 0.0:
		pos.y = rect.position.y
		sz.y = rect.size.y
	var r := Rect2(pos, sz)
	r.size = r.size.max(UiFrame.MIN_SIZE).min(size)
	r.position = r.position.clamp(Vector2.ZERO, (size - r.size).max(Vector2.ZERO))
	var right := r.get_center().x > size.x / 2.0
	var bottom := r.get_center().y > size.y / 2.0
	return {"corner": "%s_%s" % ["bottom" if bottom else "top", "right" if right else "left"],
		"at": [(size.x - r.end.x if right else r.position.x) / squeeze(), size.y - r.end.y if bottom else r.position.y],
		"size": [r.size.x / squeeze(), r.size.y]}


## Moves all of `f`'s pages into `onto` as tabs.
func _group(f: UiFrame, onto: UiFrame) -> void:
	var pages: Array = onto.pages().duplicate(true)
	pages.append_array(f.pages().duplicate(true))
	onto.spec["pages"] = pages
	onto.keep("page", pages.size() - 1)
	_specs.erase(f.spec)
	_rebuild()


## Drags page `i` out of `f`: onto another frame's title it joins that
## frame; anywhere else it becomes a frame of its own there.
func _tab_out(f: UiFrame, i: int, pointer: Vector2) -> void:
	if i < 0 or i >= f.pages().size() or f.pages().size() < 2:
		return
	var page: Dictionary = (f.pages()[i] as Dictionary).duplicate(true)
	var onto := _frame_head_at(pointer, f)
	if onto == f:
		return
	if onto != null and onto.pages().size() >= MAX_PAGES:
		onto = null
	(f.spec["pages"] as Array).remove_at(i)
	f.keep("page", clampi(int(f.value("page", 0)), 0, (f.spec["pages"] as Array).size() - 1))
	if onto != null:
		(onto.spec["pages"] as Array).append(page)
		onto.keep("page", (onto.spec["pages"] as Array).size() - 1)
	else:
		var spec := {"id": _new_id(str(f.spec.get("id", "frame"))), "pages": [page], "views": f.spec.get("views", []).duplicate(),
			"size": (f.value("size", [240, 300]) as Array).duplicate(), "folded": false}
		var s := f.spec_size()
		var local := pointer - get_global_rect().position - Vector2(16, 12)
		spec.merge(_settled(Rect2(local, s)), true)
		_specs.append(spec)
	_rebuild()


func _rebuild() -> void:
	load_frames(_specs.duplicate(), panels)
	changed.emit()


func _new_id(base: String) -> String:
	var n := 2
	var ids := {}
	for s: Dictionary in _specs:
		ids[str(s.get("id", ""))] = true
	while ids.has("%s_%d" % [base, n]):
		n += 1
	return "%s_%d" % [base, n]


func _frame_head_at(pointer: Vector2, except: UiFrame) -> UiFrame:
	for i: int in range(frames.size() - 1, -1, -1):
		var o := frames[i]
		if o != except and o.visible and o.head_rect().has_point(pointer):
			return o
	return null


# --- building ------------------------------------------------------------------

func _add_frame(spec: Dictionary) -> void:
	var f := UiFrame.make(spec, panels)
	f.arranging = arranging
	f.arrange_key = arrange_key
	f.arranged.connect(_on_arranged.bind(f))
	f.changed.connect(func() -> void:
		place_all()
		changed.emit())
	f.refit.connect(func() -> void:
		_show(f)
		place_all())
	f.close_requested.connect(close_pinned.bind(f))
	f.small = is_small(size)
	_layer.add_child(f)
	frames.append(f)
	_note_pages(f)


## Takes a frame's panels back out before it is freed, so they live on.
func _release(f: UiFrame) -> void:
	for i: int in f.pages().size():
		for pid: Variant in f.page_panels(i):
			var c: Control = panels.get(str(pid))
			if c != null and is_instance_valid(c) and f.is_ancestor_of(c):
				for sig: Signal in UiFrame.changes_of(c):
					sig.disconnect(f.queue_refit)
				c.get_parent().remove_child(c)
				_spare.add_child(c)
	_layer.remove_child(f)
	f.queue_free()


func _show(f: UiFrame) -> void:
	var views: Array = f.spec.get("views", [])
	var in_view := views.is_empty() or views.has(_view)
	f.visible = in_view and f.has_panels() and (arranging or f.has_content())
	if f.visible:
		place(f)


func _make_hint() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.name = "ArrangeHint"
	bar.theme_type_variation = &"TopBarPanel"
	bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.offset_top = 52
	var row := HBoxContainer.new()
	row.theme_type_variation = &"MenuGap"
	bar.add_child(row)
	var say := UiTheme.label(Words.say("frames.arranging"), "SmallLabel", true)
	say.custom_minimum_size.x = 360
	say.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(say)
	var reset := Button.new()
	reset.name = "ResetPanels"
	reset.text = Words.say("frames.reset")
	reset.tooltip_text = Words.say("frames.reset_tip")
	reset.focus_mode = Control.FOCUS_NONE
	reset.custom_minimum_size = Vector2(72, 32)
	reset.pressed.connect(func() -> void: reset_requested.emit())
	row.add_child(reset)
	var done := Button.new()
	done.name = "DoneArranging"
	done.text = _done_text()
	done.theme_type_variation = &"PrimaryButton"
	done.focus_mode = Control.FOCUS_NONE
	done.custom_minimum_size = Vector2(96, 32)
	done.pressed.connect(set_arranging.bind(false))
	row.add_child(done)
	return bar


func _done_text() -> String:
	return Words.say("frames.done") if arrange_key.is_empty() else Words.say("frames.done_key", {"key": arrange_key})


## The Reset button: the layout puts the shipped frames back (reset_to).
signal reset_requested
