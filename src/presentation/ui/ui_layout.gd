class_name UiLayout
extends RefCounted
## A screen's layout as data (sw-ijp.3). The screen builds its panels and
## registers them by id; a layout file says where each goes: a row of
## regions, each a column (panels in a scrolling list, then a footer) or a
## stage (layers over the map, each anchored). Moving, hiding or resizing
## a panel is a data edit. Layouts only arrange the game's own panels: no
## code, no new widgets (GDD 04, R4Q20).
##
## Shipped layouts live in `res://data/ui/layouts/<id>.json`. What the player
## changed about the floating frames (UiFrames) is in
## `user://ui_layouts/<id>.json`: {"id", "frames": [per frame its id and only
## the keys they set otherwise, or a whole frame they made]}. So a panel, a
## place or a size that changes in the game reaches everyone who did not set
## it, and a panel the game gains finds a free place among theirs. A file with
## "whole": true is a layout of its own, in place of the shipped one.
##
## Column keys: id, kind "column", style (a panel style), gap (a gap
## style), width, min_width, max_width, width_setting (a GameSettings key
## that remembers it), grip (a drag handle on its left), views (the view
## contexts it shows in; empty for all), scroll and footer (panel ids),
## feed (panel ids in a second bounded scroll between them, under a
## heading that collapses it: the event feed's own region, GDD 08 §8.3),
## feed_title and feed_height (its height at base resolution),
## collapse (a strip on the column's edge that folds it away, so the stage
## gets its width: GDD 08 §8.2), collapse_title (what the strip names) and
## collapse_below (start folded when the window is narrower than this, in
## logical px).
## Stage keys: id, kind "stage", layers (panel ids, or {id, anchor,
## offsets [left, top, right, bottom], grow "up"}). A panel registered as
## null is not on this screen and is skipped; a panel the layout leaves out
## is kept hidden, so the screen can still fill it.

const SHIPPED_DIR := "res://data/ui/layouts"
## Where the shipped layouts are read from (a test points it elsewhere).
static var shipped_dir: String = SHIPPED_DIR
static var user_dir: String = "user://ui_layouts"

const ANCHORS: Dictionary = {
	"full_rect": Control.PRESET_FULL_RECT, "top_wide": Control.PRESET_TOP_WIDE, "bottom_wide": Control.PRESET_BOTTOM_WIDE,
	"left_wide": Control.PRESET_LEFT_WIDE, "right_wide": Control.PRESET_RIGHT_WIDE, "center": Control.PRESET_CENTER,
	"center_top": Control.PRESET_CENTER_TOP, "center_bottom": Control.PRESET_CENTER_BOTTOM,
	"top_left": Control.PRESET_TOP_LEFT, "top_right": Control.PRESET_TOP_RIGHT,
	"bottom_left": Control.PRESET_BOTTOM_LEFT, "bottom_right": Control.PRESET_BOTTOM_RIGHT,
}
const COLUMN_KEYS: Array[String] = ["id", "kind", "style", "gap", "width", "min_width", "max_width", "width_setting", "grip", "views", "scroll", "footer", "feed", "feed_title", "feed_height", "collapse", "collapse_title", "collapse_below"]
const STAGE_KEYS: Array[String] = ["id", "kind", "layers"]
const LAYER_KEYS: Array[String] = ["id", "anchor", "offsets", "grow", "covers"]

## Which layout file was used, for the record.
var source: String = ""
## The layout as loaded (its "frames" follow the player's arrangement).
var data: Dictionary = {}
## The floating panels over the stage (null when the layout has no "frames").
var frames: UiFrames
## Whether arranging the frames is saved to the player's layout file.
var persist: bool = false
## Each region's Control by id.
var regions: Dictionary = {}
var _views: Dictionary = {}
## Stage layers whose strip of the view the map keeps clear of.
var _covers: Array[Control] = []
## What build added to the host (the row, the hidden spare), for take_apart.
var _own: Array[Control] = []


## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


## The layout `id` as this player has it: the shipped one with their changes.
## {} (with an error pushed) if the shipped one is not valid. "source" says
## which file had the last word, "moved" where frames gave way to theirs.
## `out_errors` gets what is wrong with each file not used, by path; `loud`
## false leaves the reporting to the caller (live UI editing shows it on screen).
static func spec(id: String, panel_ids: Array, out_errors: Dictionary = {}, loud := true) -> Dictionary:
	var ship := shipped(id)
	var path := "%s/%s.json" % [shipped_dir, id]
	var wrong := validate(ship, panel_ids)
	if wrong.is_empty():
		ship["source"] = path
	else:
		if loud:
			push_error("UiLayout: %s is not used: %s" % [path, "; ".join(wrong)])
		out_errors[path] = "; ".join(wrong)
		ship = {}
	path = "%s/%s.json" % [user_dir, id]
	if not FileAccess.file_exists(path):
		return ship
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var theirs: Dictionary = data if data is Dictionary else {}
	var out := {}
	if bool(theirs.get("whole", false)):
		out = theirs
		wrong = validate(out, panel_ids)
		if wrong.is_empty():
			wrong = _missing_panels(out, id, panel_ids)
	elif theirs.get("frames") is Array:
		out = with_changes(ship, theirs["frames"], panel_ids)
		wrong = validate(out, panel_ids)
	else:
		wrong = PackedStringArray(["it lists no frames"])
	if not wrong.is_empty():
		if loud:
			push_warning("UiLayout: %s is not used: %s" % [path, "; ".join(wrong)])
		out_errors[path] = "; ".join(wrong)
		return ship
	out["source"] = path
	return out


## The shipped layout `ship` with a player's `changes` to its frames. Panels
## this screen no longer has are left out of them.
static func with_changes(ship: Dictionary, changes_made: Array, panel_ids: Array) -> Dictionary:
	var theirs := {}
	var taken := {}  # the panels they placed
	for c: Variant in changes_made:
		if not c is Dictionary or str((c as Dictionary).get("id", "")).is_empty():
			continue
		var mine: Dictionary = (c as Dictionary).duplicate(true)
		if mine.has("pages") or mine.has("panels"):
			mine = UiFrames.normal(mine)
			mine["pages"] = _pages_with(mine["pages"], func(pid: String) -> bool:
				var free: bool = panel_ids.has(pid) and not taken.has(pid)
				taken[pid] = true
				return free)
		theirs[str(mine["id"])] = mine
	var list := []
	for s: Dictionary in ship.get("frames", []):
		var fd := UiFrames.normal(s)
		var mine: Dictionary = theirs.get(str(fd["id"]), {})
		var rest := _pages_with(fd["pages"], func(pid: String) -> bool: return not taken.has(pid))
		if (mine.get("pages", []) as Array).is_empty():
			mine.erase("pages")
			fd["pages"] = rest
		else:  # what the frame has gained since they changed it
			for page: Dictionary in rest:
				(mine["pages"][0]["panels"] as Array).append_array(page["panels"])
		fd.merge(mine, true)
		theirs.erase(str(fd["id"]))
		if not (fd["pages"] as Array).is_empty():
			list.append(fd)
	for id: String in theirs:
		if not (theirs[id].get("pages", []) as Array).is_empty():
			list.append(theirs[id])
	var out := ship.duplicate(true)
	out["frames"] = list
	out["moved"] = _give_way(list, ship.get("frames", []))
	return out


## The pages with only the panels `fits` lets through; none without any.
static func _pages_with(pages: Array, fits: Callable) -> Array:
	var out := []
	for page: Dictionary in pages:
		var ids: Array = (page.get("panels", []) as Array).filter(func(pid: Variant) -> bool: return fits.call(str(pid)))
		if not ids.is_empty():
			var kept := page.duplicate(true)
			kept["panels"] = ids
			out.append(kept)
	return out


## Moves every frame that still has its shipped place, and now lies on one the
## player put there, to a free one: next to another frame, or in a corner. Two
## that share a place as shipped (they never show together) still may. Returns
## what it changed: id -> {corner, at, after}.
static func _give_way(list: Array, ship: Array) -> Dictionary:
	var room := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
		ProjectSettings.get_setting("display/window/size/viewport_height", 720))
	var shipped_specs := ship.map(UiFrames.normal)
	var was := UiFrames.boxes(shipped_specs, room)
	var moved := {}
	for fd: Dictionary in list:
		var id := str(fd["id"])
		if not was.has(id) or UiFrames.boxes([fd], room)[id] != UiFrames.boxes(shipped_specs.filter(func(s: Dictionary) -> bool: return s["id"] == fd["id"]), room)[id]:
			continue  # theirs
		if _free(fd, list, was, room):
			continue
		var home := {"corner": fd.get("corner", "top_left"), "at": fd.get("at", [0, 0]), "after": fd.get("after", "")}
		for to: Dictionary in _places(fd, list):
			fd.merge(to, true)
			if _free(fd, list, was, room):
				moved[id] = to.duplicate(true)
				break
		if not moved.has(id):
			fd.merge(home, true)
	return moved


## Where a frame could go: next to each frame it is seen with, those in its own
## corner first, else into a corner.
static func _places(fd: Dictionary, list: Array) -> Array:
	var near := []
	var far := []
	for o: Dictionary in list:
		if o != fd and _seen_together(o, fd):
			var to := {"corner": o.get("corner", "top_left"), "at": (o.get("at", [0, 0]) as Array).duplicate(), "after": o["id"]}
			(near if to["corner"] == fd.get("corner", "top_left") else far).append(to)
	for corner: String in UiFrames.CORNERS:
		far.append({"corner": corner, "at": (fd.get("at", [0, 0]) as Array).duplicate(), "after": ""})
	return near + far


static func _free(fd: Dictionary, list: Array, was: Dictionary, room: Vector2) -> bool:
	var now := UiFrames.boxes(list, room)
	var id := str(fd["id"])
	var box: Rect2 = now[id]
	if not Rect2(Vector2.ZERO, room).encloses(box) and not (was.has(id) and was[id] == box):
		return false
	for o: Dictionary in list:
		var other := str(o["id"])
		if other == id or not _seen_together(o, fd) or not box.intersects(now[other]):
			continue
		if not (was.has(id) and was.has(other) and (was[id] as Rect2).intersects(was[other])):
			return false
	return true


static func _seen_together(a: Dictionary, b: Dictionary) -> bool:
	var mine: Array = a.get("views", [])
	var its: Array = b.get("views", [])
	return mine.is_empty() or its.is_empty() or mine.any(func(v: Variant) -> bool: return its.has(v))


## What is wrong with a layout for these panel ids ([] if nothing).
static func validate(data: Variant, panel_ids: Array) -> PackedStringArray:
	var out := PackedStringArray()
	if not data is Dictionary or not (data as Dictionary).get("row") is Array:
		out.append("a layout needs a \"row\" list of regions")
		return out
	var placed := {}
	var region_ids := {}
	for k: String in data:
		if not ["id", "row", "frames", "whole", "source", "moved"].has(k):
			out.append("unknown key '%s'" % k)
	if (data as Dictionary).has("frames"):
		out.append_array(UiFrames.validate(data["frames"], panel_ids, placed))
	for r: Variant in data["row"]:
		if not r is Dictionary:
			out.append("a region must be an object")
			continue
		var reg: Dictionary = r
		var rid := str(reg.get("id", ""))
		if rid.is_empty() or region_ids.has(rid):
			out.append("region ids must be present and unique ('%s')" % rid)
		region_ids[rid] = true
		var kind := str(reg.get("kind", ""))
		var keys: Array[String] = COLUMN_KEYS if kind == "column" else STAGE_KEYS
		if kind != "column" and kind != "stage":
			out.append("region %s: kind must be \"column\" or \"stage\"" % rid)
			continue
		for k: String in reg:
			if not keys.has(k):
				out.append("region %s: unknown key '%s'" % [rid, k])
		var ids: Array = []
		if kind == "column":
			for k: String in ["scroll", "footer", "views", "feed"]:
				if reg.has(k) and not reg[k] is Array:
					out.append("region %s: %s must be a list" % [rid, k])
			for k: String in ["width", "min_width", "max_width", "feed_height", "collapse_below"]:
				if reg.has(k) and not (reg[k] is float or reg[k] is int):
					out.append("region %s: %s must be a number" % [rid, k])
			ids = Array(reg.get("scroll", [])) + Array(reg.get("feed", [])) + Array(reg.get("footer", []))
		else:
			for layer: Variant in reg.get("layers", []):
				if layer is Dictionary:
					for k: String in layer:
						if not LAYER_KEYS.has(k):
							out.append("layer %s: unknown key '%s'" % [layer.get("id", "?"), k])
					if layer.has("anchor") and not ANCHORS.has(str(layer["anchor"])):
						out.append("layer %s: unknown anchor '%s'" % [layer.get("id", "?"), layer["anchor"]])
					if layer.has("offsets") and not (layer["offsets"] is Array and (layer["offsets"] as Array).size() == 4):
						out.append("layer %s: offsets are [left, top, right, bottom]" % layer.get("id", "?"))
					ids.append(layer.get("id", ""))
				else:
					ids.append(layer)
		for pid: Variant in ids:
			var p := str(pid)
			if not panel_ids.has(p):
				out.append("region %s: no panel '%s' on this screen" % [rid, p])
			elif placed.has(p):
				out.append("panel '%s' is placed twice" % p)
			placed[p] = true
	return out


## Builds the layout into `host` from the registered panels (id ->
## Control, or null when not on this screen). `use_settings`: remember a
## column's width in GameSettings.
static func build(data: Dictionary, panels: Dictionary, host: Control, use_settings: bool = false) -> UiLayout:
	var lay := UiLayout.new()
	lay.source = str(data.get("source", ""))
	lay.data = data
	lay.persist = use_settings
	var row := HBoxContainer.new()
	row.name = "Layout"
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.theme_type_variation = &"NoGap"
	host.add_child(row)
	lay._own.append(row)
	var placed := {}
	for reg: Dictionary in data.get("row", []):
		var region := _stage(reg, panels, placed) if reg["kind"] == "stage" else _column(reg, panels, placed, row, use_settings)
		row.add_child(region)
		lay.regions[str(reg["id"])] = region
		if not (reg.get("views", []) as Array).is_empty():
			lay._views[region] = PackedStringArray(reg["views"])
		if reg["kind"] == "column" and bool(reg.get("collapse", false)):
			lay._add_collapse(reg, region, row, host)
	if data.get("frames") is Array:
		lay._build_frames(panels, placed)
	# What the layout leaves out stays hidden but alive, so the screen can
	# still fill it.
	var spare := Control.new()
	spare.name = "Unplaced"
	spare.hide()
	host.add_child(spare)
	lay._own.append(spare)
	for pid: String in panels:
		if panels[pid] != null and not placed.has(pid):
			spare.add_child(panels[pid])
	return lay


## Removes what build made, so a new layout can be built in its place with
## the same panels (live UI editing, UiLive): the panels are taken out alive,
## and so is whatever else the screen put on the stage, which is returned (in
## order) for the new stage. Returns the index the row stood at in the host.
func take_apart(panels: Dictionary, out_extras: Array[Control]) -> int:
	var keep := {}
	for pid: String in panels:
		if panels[pid] != null:
			keep[panels[pid]] = true
	var stage: Control = regions.get("stage")
	if stage != null:
		for c: Node in stage.get_children():
			if c is Control and not keep.has(c) and c != frames:
				out_extras.append(c)
	for c: Control in _covers:
		for con: Dictionary in c.resized.get_connections():
			var cb: Callable = con["callable"]
			if cb.get_object() == self:
				c.resized.disconnect(cb)
	_covers.clear()
	for c: Control in out_extras:
		c.get_parent().remove_child(c)
	for c: Control in keep:
		if c.get_parent() != null:
			c.get_parent().remove_child(c)
	var at := -1
	for n: Control in _own:
		if not is_instance_valid(n):
			continue
		if at < 0 and n.get_parent() != null:
			at = n.get_index()
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.queue_free()
	_own.clear()
	regions = {}
	_views = {}
	_strips = {}
	frames = null
	return at


## Shows each region that belongs to view `v` ("overworld", "battle"); a
## folded column shows only its strip.
func set_view(v: String) -> void:
	_view = v
	if frames != null:
		frames.set_view(v)
	for region: Control in _views:
		_show_region(region)
	for region: Control in _strips:
		if not _views.has(region):
			_show_region(region)


## Whether each collapsible column is folded, by column id: the player's
## last choice, for this run of the game.
static var folded: Dictionary = {}
var _view: String = ""
## Collapsible column -> [its strip button, its id, its title].
var _strips: Dictionary = {}


## Folds or unfolds a collapsible column by id.
func set_folded(column_id: String, on: bool) -> void:
	folded[column_id] = on
	var region: Control = regions.get(column_id)
	if region != null and _strips.has(region):
		_show_region(region)


## Unfolds a column the layout folded for a narrow window, unless the
## player folded it themself (their choice stands).
func reveal(column_id: String) -> void:
	if is_folded(column_id) and not bool(chosen.get(column_id, false)):
		set_folded(column_id, false)


## Columns the player folded or unfolded by hand, by id.
static var chosen: Dictionary = {}


func is_folded(column_id: String) -> bool:
	return bool(folded.get(column_id, false))


func _show_region(region: Control) -> void:
	var in_view := not _views.has(region) or (_views[region] as PackedStringArray).has(_view)
	if not _strips.has(region):
		region.visible = in_view
		return
	var strip: Button = _strips[region][0]
	var fold := is_folded(String(_strips[region][1]))
	var title := String(_strips[region][2])
	region.visible = in_view and not fold
	strip.visible = in_view
	strip.set_pressed_no_signal(not fold)
	strip.text = "▸" if fold else "◂"
	strip.tooltip_text = _tr("layout.strip.show" if fold else "layout.strip.hide").format({"title": title})


func _add_collapse(reg: Dictionary, region: Control, row: HBoxContainer, host: Control) -> void:
	var cid := str(reg["id"])
	var strip := Button.new()
	strip.name = "%sFold" % region.name
	strip.toggle_mode = true
	strip.focus_mode = Control.FOCUS_NONE  # Space stays the screen's
	strip.custom_minimum_size = Vector2(18, 0)
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(strip)
	_strips[region] = [strip, cid, str(reg.get("collapse_title", "panel"))]
	if not folded.has(cid):
		var below := float(reg.get("collapse_below", 0))
		var wide := host.get_viewport_rect().size.x if host.is_inside_tree() else 1280.0
		folded[cid] = below > 0.0 and wide < below
	strip.toggled.connect(func(on: bool) -> void:
		chosen[cid] = true
		set_folded(cid, not on))
	_show_region(region)


## The shipped layout `id` (the Reset of arrange mode), or {}.
static func shipped(id: String) -> Dictionary:
	var path := "%s/%s.json" % [shipped_dir, id]
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return d if d is Dictionary else {}


## A whole layout of the player's that leaves out a panel the shipped one
## places (one added since) is not used: the panel would be lost.
static func _missing_panels(d: Dictionary, id: String, panel_ids: Array) -> PackedStringArray:
	var ship := shipped(id)
	var theirs := {}
	var mine := {}
	UiFrames.validate(d.get("frames", []), panel_ids, theirs)
	for r: Variant in d.get("row", []):
		_collect(r, theirs)
	UiFrames.validate(ship.get("frames", []), panel_ids, mine)
	for r: Variant in ship.get("row", []):
		_collect(r, mine)
	var out := PackedStringArray()
	for pid: String in mine:
		if not theirs.has(pid):
			out.append("it has no place for panel '%s'" % pid)
	return out


static func _collect(r: Variant, into: Dictionary) -> void:
	if not r is Dictionary:
		return
	for k: String in ["scroll", "footer", "feed"]:
		for pid: Variant in (r as Dictionary).get(k, []):
			into[str(pid)] = true
	for layer: Variant in (r as Dictionary).get("layers", []):
		into[str(layer.get("id", "") if layer is Dictionary else layer)] = true


## Puts the frames over the stage region (or the host).
func _build_frames(panels: Dictionary, placed: Dictionary) -> void:
	var stage: Control = null
	for reg: Dictionary in data.get("row", []):
		if reg["kind"] == "stage":
			stage = regions.get(str(reg["id"]))
	if stage == null:
		return
	frames = UiFrames.new()
	stage.add_child(frames)
	var list: Array = data["frames"]
	for fd: Variant in list:
		for page: Dictionary in UiFrames.normal_pages(fd):
			for pid: Variant in page.get("panels", []):
				placed[str(pid)] = true
	frames.load_frames(list, panels)
	frames.changed.connect(save)
	frames.placed.connect(_keep_map_clear.bind(panels.get("map")))
	for reg: Dictionary in data.get("row", []):
		for layer: Variant in reg.get("layers", []):
			if layer is Dictionary and bool(layer.get("covers", false)) and panels.get(str(layer["id"])) != null:
				var c: Control = panels[str(layer["id"])]
				_covers.append(c)
				c.resized.connect(_keep_map_clear.bind(panels.get("map")))
	frames.reset_requested.connect(reset_frames)


## Tells the map view which parts of it are the frames', for it to show things
## beside them, and which parts lie under a frame now, for its texts to keep out
## from under. The strips along the top or bottom edge that belong to layers with
## "covers" (a banner, the hints) count as both, shown or not, so nothing moves
## when one comes or goes.
func _keep_map_clear(map: Variant) -> void:
	var view := map as ContextView
	if view == null or not view.is_inside_tree():
		return
	var out: Array[Rect2] = []
	for r: Rect2 in frames.covered():
		out.append(Rect2(r.position - view.position, r.size).grow(4.0))
	var under: Array[Rect2] = []
	for r: Rect2 in frames.shown():
		under.append(Rect2(r.position - view.position, r.size).grow(4.0))
	var strips: Array[Rect2] = []
	for c in _covers:
		var r := Rect2(c.position - view.position, c.size.max(c.get_combined_minimum_size()))
		if r.get_center().y < view.size.y * 0.5:
			strips.append(Rect2(0.0, 0.0, view.size.x, maxf(r.end.y, 0.0)))
		else:
			strips.append(Rect2(0.0, r.position.y, view.size.x, maxf(view.size.y - r.position.y, 0.0)))  # not laid out yet: none
	view.set_keep_clear(out + strips, under + strips)


## A word beside the title of the frame that holds panel `panel_id` ("" for
## none).
func set_note(panel_id: String, text: String) -> void:
	if frames != null:
		frames.set_note(panel_id, text)


## Writes what the player changed about the frames to their layout file (if
## `persist`); with nothing changed there is none.
func save() -> void:
	if not persist or frames == null:
		return
	var id := str(data.get("id", "layout"))
	var out := {}
	if bool(data.get("whole", false)):
		out = data.duplicate(true)
		out.erase("source")
		out["frames"] = frames.to_data()
	else:
		var base := {}
		for s: Dictionary in shipped(id).get("frames", []):
			base[str(s["id"])] = UiFrames.normal(s).merged((data.get("moved", {}) as Dictionary).get(str(s["id"]), {}), true)
		out = {"id": id, "frames": changes(frames.to_data(), base)}
	var path := "%s/%s.json" % [user_dir, id]
	if (out["frames"] as Array).is_empty():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		return
	DirAccess.make_dir_recursive_absolute(user_dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("UiLayout: could not save %s" % path)
		return
	f.store_string(JSON.stringify(out, "\t"))


## What a frame is that does not say.
const UNSAID: Dictionary = {"folded": false, "page": 0, "after": "", "small": {}}


## What is different about the frames `now` from `base` (id -> spec): per frame
## its id and the keys that differ, or all of a frame `base` lacks.
static func changes(now: Array, base: Dictionary) -> Array:
	var out := []
	for spec: Dictionary in now:
		var id := str(spec["id"])
		if not base.has(id):
			out.append(spec)
			continue
		var diff := {}
		for k: String in spec:
			if _plain(spec[k]) != _plain((base[id] as Dictionary).get(k, UNSAID.get(k))):
				diff[k] = spec[k]
		if not diff.is_empty():
			diff["id"] = id
			out.append(diff)
	return out


## A value as a file would give it back, to compare with one that came from it.
static func _plain(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


## Puts the frames back as shipped and forgets the player's arrangement.
func reset_frames() -> void:
	if frames == null:
		return
	var id := str(data.get("id", ""))
	data.erase("moved")
	data.erase("whole")
	frames.reset_to(shipped(id).get("frames", []))
	var path := "%s/%s.json" % [user_dir, id]
	if persist and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _node_name(reg: Dictionary) -> String:
	return str(reg["id"]).capitalize().replace(" ", "")


static func _stage(reg: Dictionary, panels: Dictionary, placed: Dictionary) -> Control:
	var stage := Control.new()
	stage.name = _node_name(reg)
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_PASS
	for layer: Variant in reg.get("layers", []):
		var d: Dictionary = layer if layer is Dictionary else {"id": layer}
		var c: Control = panels.get(str(d["id"]))
		placed[str(d["id"])] = true
		if c == null:
			continue
		if d.has("anchor"):
			c.set_anchors_preset(ANCHORS[str(d["anchor"])])
		if d.has("offsets"):
			var o: Array = d["offsets"]
			c.offset_left = o[0]
			c.offset_top = o[1]
			c.offset_right = o[2]
			c.offset_bottom = o[3]
		if str(d.get("grow", "")) == "up":
			c.grow_vertical = Control.GROW_DIRECTION_BEGIN
		# A centred layer grows both ways, so it stays centred as it widens.
		if is_equal_approx(c.anchor_left, c.anchor_right) and is_equal_approx(c.anchor_left, 0.5):
			c.grow_horizontal = Control.GROW_DIRECTION_BOTH
		stage.add_child(c)
	return stage


static func _column(reg: Dictionary, panels: Dictionary, placed: Dictionary, row: HBoxContainer, use_settings: bool) -> Control:
	var col := PanelContainer.new()
	col.name = _node_name(reg)
	col.theme_type_variation = StringName(str(reg.get("style", "")))
	var lo := float(reg.get("min_width", reg.get("width", 0)))
	var hi := float(reg.get("max_width", reg.get("width", 0)))
	var w := float(reg.get("width", 0))
	var key := str(reg.get("width_setting", ""))
	if use_settings and not key.is_empty() and GameSettings.DEFAULTS.has(key):
		w = float(GameSettings.value(key))
	col.custom_minimum_size = Vector2(clampf(w, lo, hi) if hi > 0.0 else w, 0)
	if bool(reg.get("grip", false)):
		row.add_child(_grip(col, lo, hi, key if use_settings else ""))
	var box := VBoxContainer.new()
	box.theme_type_variation = StringName(str(reg.get("gap", "")))
	col.add_child(box)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# SHOW_NEVER, not DISABLED: a DISABLED scroll takes its content's
	# minimum width, so a wide card would widen the column, shift the stage
	# under the cursor and end the hover that showed it: a flicker
	# (sw-7m6). The column keeps the layout's width; its panels fit it.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.theme_type_variation = box.theme_type_variation
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_place(reg.get("scroll", []), list, panels, placed)
	if not (reg.get("feed", []) as Array).is_empty():
		_feed(reg, col, box, panels, placed)
	_place(reg.get("footer", []), box, panels, placed)
	_fit_rows(col)
	return col


## A column never widens for a long button (GDD 08 §8.2): every button
## that enters it, now or later, ends in an ellipsis and shows its full text
## as a tooltip (a dropdown no longer sizes to its longest item). A button
## in a row keeps its width unless it expands, so short row buttons ("PiP",
## "Halt") and flowing tabs stay whole.
static func _fit_rows(col: Control) -> void:
	var fit := func(n: Node) -> void:
		var b := n as Button
		if b == null or not col.is_ancestor_of(b) or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			return
		var row := b.get_parent()
		if not (row is VBoxContainer or row is HBoxContainer and (b.size_flags_horizontal & Control.SIZE_EXPAND)):
			return  # flow rows (tabs) and fixed row buttons keep their width
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if b is OptionButton:
			(b as OptionButton).fit_to_longest_item = false
		_tip_full_text.call_deferred(b)
	col.tree_entered.connect(func() -> void:
		if not col.get_tree().node_added.is_connected(fit):
			col.get_tree().node_added.connect(fit))
	col.tree_exiting.connect(func() -> void:
		if col.get_tree().node_added.is_connected(fit):
			col.get_tree().node_added.disconnect(fit))


static func _tip_full_text(b: Variant) -> void:  # untyped: the button may be freed by then
	if not (is_instance_valid(b) and b is Button):
		return
	var btn := b as Button
	if not btn.resized.is_connected(_tip_full_text.bind(btn)):
		btn.resized.connect(_tip_full_text.bind(btn))
	# The tooltip the button's owner set, without any label we added.
	var own := String(btn.get_meta(&"own_tip", btn.tooltip_text))
	if btn.has_meta(&"own_tip") and btn.tooltip_text != String(btn.get_meta(&"shown_tip", "")):
		own = btn.tooltip_text  # the owner changed it since
	var cut := false
	if not btn.text.is_empty() and btn.size.x > 0.0:
		var font := btn.get_theme_font("font")
		var sb := btn.get_theme_stylebox("normal")
		var room := btn.size.x - (sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT) if sb != null else 0.0)
		if btn.icon != null:
			room -= btn.icon.get_width()
		cut = font != null and font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, btn.get_theme_font_size("font_size")).x > room + 1.0
	# Only a cut label adds its whole text, first (GDD 08 §8.2).
	var tip := own
	if cut and not own.contains(btn.text):
		tip = btn.text if own.is_empty() else "%s
%s" % [btn.text, own]
	btn.set_meta(&"own_tip", own)
	btn.set_meta(&"shown_tip", tip)
	btn.tooltip_text = tip


static func _place(ids: Array, into: Control, panels: Dictionary, placed: Dictionary) -> void:
	for pid: Variant in ids:
		placed[str(pid)] = true
		var c: Control = panels.get(str(pid))
		if c != null:
			into.add_child(c)


## Whether each column's feed is open, by column id: the player's last
## choice, for this run of the game.
static var feed_open: Dictionary = {}


## A column's feed: a heading that opens and closes it, then its own
## bounded scroll, so a long log never pushes the selection off the column.
static func _feed(reg: Dictionary, col: Control, box: VBoxContainer, panels: Dictionary, placed: Dictionary) -> void:
	var cid := str(reg["id"])
	var title := str(reg.get("feed_title", "Events"))
	var head := Button.new()
	head.name = "%sFeedToggle" % col.name
	head.toggle_mode = true
	head.flat = true
	head.focus_mode = Control.FOCUS_NONE  # Space stays the screen's
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.custom_minimum_size.y = 28
	head.tooltip_text = _tr("layout.feed.tip").format({"title": title.to_lower()})
	box.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.name = "%sFeed" % col.name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.custom_minimum_size.y = float(reg.get("feed_height", 180))
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.theme_type_variation = box.theme_type_variation
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	_place(reg.get("feed", []), list, panels, placed)
	var show := func(on: bool) -> void:
		feed_open[cid] = on
		scroll.visible = on
		head.text = ("▾ " if on else "▸ ") + title
	head.toggled.connect(show)
	var open := bool(feed_open.get(cid, true))
	head.set_pressed_no_signal(open)
	show.call(open)


## A handle on the column's left edge: drag to resize, remembered in
## setting `key` ("" to not remember).
static func _grip(col: Control, lo: float, hi: float, key: String) -> Control:
	var grip := Panel.new()
	grip.name = "%sGrip" % col.name
	grip.theme_type_variation = &"GripPanel"
	grip.custom_minimum_size = Vector2(5, 0)
	grip.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	grip.tooltip_text = _tr("layout.grip.tip")
	grip.gui_input.connect(func(e: InputEvent) -> void:
		var mm := e as InputEventMouseMotion
		if mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			col.custom_minimum_size.x = clampf(col.custom_minimum_size.x - mm.relative.x, lo, hi)
		var mb := e as InputEventMouseButton
		if mb != null and mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and not key.is_empty():
			GameSettings.set_value(key, int(col.custom_minimum_size.x)))
	return grip
