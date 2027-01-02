class_name DebugOverlay
extends Control
## What a battle knows, drawn over any battlefield view (sw-tho3.6, U1 B6, GDD
## 05 §5.7; the workshop shows it, any host may): draws one BattleLayers frame over a ContextView, using the view's camera
## (battle_area / to_view), so it pans and zooms with the battlefield.
##
## It reads frame Dictionaries only and holds no sim object: show_frame
## takes a deep copy of plain data. Layers switch on and off with set_layer:
##   ranges   each squad's longest weapon range (team colour)
##   fire     lines of fire: green solid = shot, amber dashed = blocked,
##            grey thin = out of range (or min range, no target)
##   victims  each unit's chosen victim
##   routes   route legs (anchor, then each waypoint; a square = it stops)
##   spacing  unit pairs closer than the squad's spacing limit
##   holds    hold-fire reason glyphs by each unit (HOLD_GLYPH)
##   labels   large labels: per squad its name, activity and hold reasons
##            spelt out and counted; spacing gaps in metres
## Movement (sw-ln92.2), for the viewer's own squads:
##   coherency  the radius round each anchor, and how far the farthest unit
##              is (amber once outside it, with the metres)
##   motion     each unit's velocity (a second of it) and facing
##   slots      each unit's place (slot or firing position) and a mark on a
##              unit that has just changed slot
##   footprints the ground it occupies (filled; momentum model), the shape a
##              shot must enter (outline) and the distance it keeps (ring)
##   clearance  show_ground's squad: red where it cannot walk, amber where
##              its formation has to fold; "folded" on squads that are
##   masks      every reason each unit has not to fire, by name
##   weapons    where each unit's next shot leaves, and the arc its weapon
##              covers where that is not all round (Muzzle)
##   aims       persistent aim at the target: where a shot goes that hits, where
##              the unit believes that is and so wants it, where its shot goes
##              now, and its last shots (each where it crossed the target's distance)
##   offset_speculative, offset_recoil, offset_movement
##              simple aim, one source of offset each: every vector of its
##              pattern, one under another, as far left or right of true as it
##              goes; a dot at the one the last shot took, where that came to
##              for the shot (on the line: it did not count)
##   lanes      where each unit looks for friends before it fires, as wide as it
##              wants the gap; coloured once one is in it, or about to be
##   pools      each squad's Stamina, Instinct, Morale and Prowess: points of
##              capacity, as a bar with a mark at the edge of Broken
## Each layer is a canvas of its own, with an opacity and a scale (of its
## lines, marks and text; distances stay true) set by set_style. Layers for
## systems that are not built yet are listed in WAITING with their bead. What
## shape and colour each mark has is data (DebugMarks, data/ui/debug_layers.json),
## which the legend in the Layers tab is painted from too.
##
## Over a view, units and squads are where the view draws them (_follow), so
## the marks stay on them between two ticks and while a squad is dragged.
##
## Put it over the view (as its child, anchored full rect, or anywhere with
## the same screen rect); it never takes input. Without a view it fits the
## field to its own rect (F6, tests).

signal layers_changed

const LAYERS: PackedStringArray = ["ranges", "fire", "victims", "routes", "spacing", "holds", "labels",
	"coherency", "motion", "slots", "footprints", "clearance", "masks", "weapons", "aims", "offset_speculative", "offset_recoil", "offset_movement", "lanes", "pools"]
## Layers that wait for the system they show -> its bead.
const WAITING: Dictionary = {"coordination": "sw-ln92.9"}
## Short hold glyphs (BattleActivity.Hold names); large labels spell them out.
const HOLD_GLYPH: Dictionary = {
	"UNARMED": "U", "FALLING_BACK": "F", "RELOADING": "R", "COOLDOWN": "C",
	"NO_MOVING_FIRE": "M", "MIN_RANGE": "m", "OUT_OF_RANGE": "O", "NO_LOS": "L",
	"NOT_SPOTTED": "S", "NO_TARGET": "T", "TARGET_LOST": "X", "OUT_OF_ARC": "A",
	"SETTLING": "a", "SWINGING": "w", "CHARGING": "c", "KILL_UNSEEN": "k",
	"FRIEND_IN_LANE": "f", "LANE_CLOSING": "l", "WAIT_CHARGING": "W",
}

## The view whose camera this overlay follows (may be null).
var view: ContextView
## Layer name -> shown.
var layers: Dictionary = {
	"ranges": true, "fire": true, "victims": true, "routes": true,
	"spacing": true, "holds": true, "labels": false,
	"coherency": false, "motion": false, "slots": false, "footprints": false, "clearance": false, "masks": false,
	"weapons": false, "aims": false, "lanes": false, "offset_speculative": false, "offset_recoil": false, "offset_movement": false, "pools": false,
}
## Layer name -> how strongly (0 to 1) and how large (1 = as designed).
var opacity: Dictionary = {}
var scales: Dictionary = {}
## How many times the overlay has drawn (tests, profiling).
var draws: int = 0

var _frame: Dictionary = {}
## `_frame` with its units and squads where the view shows them now ({}: to be
## worked out on the next draw).
var _live: Dictionary = {}
var _ground: Dictionary = {}
var _ground_image: ImageTexture
var _canvas: Dictionary = {}
## The layer being drawn, its canvas and scale.
var _layer: String = ""
var _on: Control
var _s: float = 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for layer in LAYERS:
		var c := Control.new()
		c.name = layer.capitalize()
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.visible = layers[layer]
		c.draw.connect(_draw_layer.bind(layer))
		add_child(c)
		_canvas[layer] = c
		opacity[layer] = 1.0
		scales[layer] = 1.0


## Follows `v`'s camera: redraws whenever the view does.
func attach(v: ContextView) -> void:
	if view != null and view.draw.is_connected(refresh):
		view.draw.disconnect(refresh)
	view = v
	if v != null:
		v.draw.connect(refresh)
	refresh()


## Draws everything again.
func refresh() -> void:
	_live = {}
	queue_redraw()
	for c: Control in _canvas.values():
		c.queue_redraw()


## Shows a BattleLayers frame ({} clears), `part` of the way (0..1) to `next`,
## as the view draws its units: what each makes for moves along with them.
func show_frame(frame: Dictionary, next: Dictionary = {}, part: float = 0.0) -> void:
	_frame = frame.duplicate(true)
	if part > 0.0 and not next.is_empty():
		_ease(_frame["units"], next["units"], "goal", part)
		_ease(_frame["squads"], next["squads"], "anchor", part)
	refresh()


## Between two frames, as units are drawn. One whose slot the battle changed makes
## for another place, and is not led there.
static func _ease(now: Array, then: Array, key: String, part: float) -> void:
	var to := {}
	for d: Dictionary in then:
		if d.has(key):
			to[d["id"]] = d
	for d: Dictionary in now:
		if d.has(key) and to.has(d["id"]) and d.get("slot") == (to[d["id"]] as Dictionary).get("slot"):
			d[key] = (d[key] as Vector2).lerp(to[d["id"]][key], part)


## The ground the clearance layer shows (WorkshopRun.ground_of; {} = none).
func show_ground(ground: Dictionary) -> void:
	if ground == _ground:
		return
	_ground = ground
	_ground_image = null
	if not ground.is_empty():
		var img := Image.create_empty(ground["w"], ground["h"], false, Image.FORMAT_RGBA8)
		var clear: Variant = ground["clearance"]
		var no_walk := DebugMarks.color(DebugMarks.of("clearance")["no_walk"])
		var fold := DebugMarks.color(DebugMarks.of("clearance")["fold"])
		for i: int in ground["w"] * ground["h"]:
			if clear[i] < ground["needs"]:
				@warning_ignore("integer_division")
				img.set_pixel(i % int(ground["w"]), i / int(ground["w"]), no_walk if clear[i] == 0 else fold)
		_ground_image = ImageTexture.create_from_image(img)
	refresh()


func frame() -> Dictionary:
	return _frame


func set_layer(layer: String, on: bool) -> void:
	if not layer in LAYERS or bool(layers[layer]) == on:
		return
	layers[layer] = on
	(_canvas[layer] as Control).visible = on
	layers_changed.emit()
	refresh()


## How strongly (0 to 1) and how large `layer` draws.
func set_style(layer: String, strength: float, size_factor: float) -> void:
	if not layer in LAYERS:
		return
	opacity[layer] = clampf(strength, 0.0, 1.0)
	scales[layer] = clampf(size_factor, 0.25, 4.0)
	(_canvas[layer] as Control).modulate.a = opacity[layer]
	layers_changed.emit()
	refresh()


func is_layer_on(layer: String) -> bool:
	return bool(layers.get(layer, false))


# --- camera ------------------------------------------------------------------

## Pixels per metre.
func _k() -> float:
	var w := float(_frame.get("width", 0))
	if w <= 0.0:
		return 1.0
	if view != null:
		return view.battle_area().size.x / w
	return minf(size.x / w, size.y / maxf(float(_frame.get("height", 1)), 1.0))


## Battlefield metres to this overlay's local pixels.
func to_px(m: Vector2) -> Vector2:
	if view != null:
		return get_global_transform().affine_inverse() * (view.get_global_transform() * view.to_view(m))
	var k := _k()
	var field := Vector2(float(_frame.get("width", 0)), float(_frame.get("height", 0))) * k
	return (size - field) / 2.0 + m * k


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	draws += 1


func _draw_layer(layer: String) -> void:
	if _frame.is_empty() or float(_frame.get("width", 0)) <= 0.0:
		return
	if _live.is_empty():
		_live = _follow()
	_on = _canvas[layer]
	_layer = layer
	_s = scales[layer]
	var k := _k()
	var big := is_layer_on("labels")
	match layer:
		"ranges":
			_draw_ranges(k)
		"routes":
			_draw_routes()
		"fire":
			_draw_fire(_by_id("squads"))
		"victims":
			_draw_victims(_by_id("units"), k)
		"spacing":
			_draw_spacing(_by_id("units"), k, big)
		"holds":
			_draw_holds(k)
		"labels":
			_draw_labels()
		"coherency":
			_draw_coherency(k)
		"motion":
			_draw_motion(k)
		"slots":
			_draw_slots(k)
		"footprints":
			_draw_footprints(k)
		"clearance":
			_draw_clearance()
		"masks":
			_draw_masks(k)
		"lanes":
			_draw_lanes()
		"weapons":
			_draw_weapons(k)
		"aims":
			_draw_aims(k)
		"offset_speculative", "offset_recoil", "offset_movement":
			_draw_offsets(_layer.trim_prefix("offset_"))
		"pools":
			_draw_pools()


## The frame with every unit where the view draws it, and each squad's points
## moved along with its units. A squad being dragged has not fought from its
## new place yet, so what depends on the place (fire, victims, routes,
## spacing, room) is left out for it until the drop runs the battle again.
func _follow() -> Dictionary:
	var at := view.unit_points() if view != null else {}
	if at.is_empty():
		return _frame
	var carried := view.carried()
	var out := _frame.duplicate()
	var moved := {}  # squad -> [sum of its units' shifts, how many]
	var units := []
	for u: Dictionary in _frame["units"]:
		var d := u.duplicate()
		if at.has(u["id"]):
			var by: Vector2 = at[u["id"]] - Vector2(u["x"], u["y"])
			d["was"] = Vector2(u["x"], u["y"])
			d["x"] += by.x
			d["y"] += by.y
			for c: String in ["foot_corners", "hit_corners"]:
				if d.has(c):
					d[c] = _shifted(d[c], by)
			if d.has("parts"):
				d["parts"] = (d["parts"] as Array).map(func(p: Array) -> Array: return [p[0] + by, p[1], _shifted(p[2], by)])
			var m: Array = moved.get(u["squad"], [Vector2.ZERO, 0])
			moved[u["squad"]] = [m[0] + by, m[1] + 1]
			if carried.has(u["squad"]):
				d["victim"] = -1
				if d.has("goal"):
					d["goal"] += by
		units.append(d)
	out["units"] = units
	var squads := []
	for s: Dictionary in _frame["squads"]:
		var d := s.duplicate()
		if moved.has(s["id"]):
			var by: Vector2 = moved[s["id"]][0] / float(moved[s["id"]][1])
			d["x"] += by.x
			d["y"] += by.y
			if d.has("anchor"):
				d["anchor"] += by
		if carried.has(s["id"]):
			d.erase("fits")
		squads.append(d)
	out["squads"] = squads
	if not carried.is_empty():
		out["fire"] = (_frame["fire"] as Array).filter(func(f: Dictionary) -> bool: return not (carried.has(f["from"]) or carried.has(f["to"])))
		for what: String in ["routes", "spacing"]:
			out[what] = (_frame[what] as Array).filter(func(e: Dictionary) -> bool: return not carried.has(e["squad"]))
	return out


static func _shifted(corners: Variant, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c: Vector2 in corners:
		out.append(c + by)
	return out


## The frame as it is drawn now (tests).
func live() -> Dictionary:
	return _follow()


## Draws mark `mark` of the layer being drawn (DebugMarks.paint).
func _put(mark: String, a: Vector2, b: Variant, player: int = 0) -> void:
	DebugMarks.paint(_on, DebugMarks.of(_layer)[mark], a, b, player, _s)


func _by_id(what: String) -> Dictionary:
	var out := {}
	for d: Dictionary in _live[what]:
		out[d["id"]] = d
	return out


func _p(d: Dictionary) -> Vector2:
	return to_px(Vector2(d["x"], d["y"]))


func _draw_ranges(k: float) -> void:
	for s: Dictionary in _live["squads"]:
		var r := float(s["range"]) * k
		if r > 0.0:
			_put("reach", _p(s), r, s["player"])


func _draw_routes() -> void:
	for rt: Dictionary in _live["routes"]:
		var pts := PackedVector2Array()
		for m: Vector2 in rt["points"]:
			pts.append(to_px(m))
		for i in range(1, pts.size()):
			_put("leg", pts[i - 1], pts[i])
			_put("point", pts[i], 3.0 * _s)
		if rt["final"] and pts.size() > 1:
			_put("stop", pts[pts.size() - 1], 5.0 * _s)


func _draw_fire(squads: Dictionary) -> void:
	for f: Dictionary in _live["fire"]:
		if squads.has(f["from"]) and squads.has(f["to"]):
			_put(f["los"] if f["los"] in ["shot", "blocked"] else "none", _p(squads[f["from"]]), _p(squads[f["to"]]))


func _draw_victims(units: Dictionary, k: float) -> void:
	for u: Dictionary in _live["units"]:
		var v: int = u["victim"]
		if v < 0 or not units.has(v) or u["hp"] <= 0:
			continue
		var b := _p(units[v])
		_put("aim", _p(u), b)
		_put("victim", b, maxf(k * 0.6, 3.0))


func _draw_spacing(units: Dictionary, k: float, big: bool) -> void:
	var rad := maxf(k * 0.7, 4.0)
	for v: Dictionary in _live["spacing"]:
		if not units.has(v["a"]) or not units.has(v["b"]):
			continue
		var a := _p(units[v["a"]])
		var b := _p(units[v["b"]])
		_put("pair", a, b)
		_put("unit", a, rad)
		_put("unit", b, rad)
		if big:
			_put("gap", (a + b) / 2.0 + Vector2(0, -rad - 2), "%.1f<%.1f m" % [v["gap"], v["min"]])


func _draw_holds(k: float) -> void:
	var off := Vector2(maxf(k * 0.6, 4.0), -maxf(k * 0.6, 4.0))
	for u: Dictionary in _live["units"]:
		var h: String = u["hold"]
		if not h.is_empty() and u["hp"] > 0:
			_put("glyph", _p(u) + off, HOLD_GLYPH.get(h, "?"))


## One block per squad, centred under its lowest unit: whose it is and what it
## does, then its units' hold reasons counted. Its name is on the plate above
## it (ContextView) unless there is no view. A block that would lie over
## another goes under that one.
func _draw_labels() -> void:
	var font := get_theme_default_font()
	var holds := {}
	var foot := {}
	for u: Dictionary in _live["units"]:
		if u["hp"] <= 0:
			continue
		foot[u["squad"]] = maxf(foot.get(u["squad"], -INF), _p(u).y)
		var h: String = u["hold"]
		if h.is_empty():
			continue
		var per: Dictionary = holds.get(u["squad"], {})
		per[h] = int(per.get(h, 0)) + 1
		holds[u["squad"]] = per
	var taken: Array[Rect2] = []
	for s: Dictionary in _live["squads"]:
		var head := "P%d · %s" % [s["player"], _words(s["activity"])]
		var lines: Array = [["activity", head if view != null else "%s · %s" % [s["label"], head]]]
		var per: Dictionary = holds.get(s["id"], {})
		if not per.is_empty():
			var parts := PackedStringArray()
			for h: String in per:
				parts.append("%s %d" % [_words(h), per[h]])
			lines.append(["holds", ", ".join(parts)])
		var box := Vector2.ZERO
		for line: Array in lines:
			var fs := DebugMarks.font_size(DebugMarks.of("labels")[line[0]], _s)
			var sz := font.get_string_size(line[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			line.append_array([fs, sz.x])
			box = Vector2(maxf(box.x, sz.x), box.y + fs + 3.0)
		var c := _p(s).x
		var r := Rect2(Vector2(c - box.x * 0.5, maxf(foot.get(s["id"], _p(s).y), _p(s).y) + 12.0), box)
		for t in taken:
			if t.intersects(r):
				r.position.y = t.end.y + 2.0
		taken.append(r)
		var y := r.position.y
		for line: Array in lines:
			y += line[2]
			_put(line[0], Vector2(c - line[3] * 0.5, y), line[1], s["player"])
			y += 3.0


func _draw_coherency(k: float) -> void:
	for s: Dictionary in _live["squads"]:
		if not s.has("anchor"):
			continue
		var c := to_px(s["anchor"])
		var ring := "outside" if s["stretch"] > s["coherency"] else "inside"
		_put(ring, c, float(s["coherency"]) * k, s["player"])
		_put("farthest", c, float(s["stretch"]) * k, s["player"])
		_put("anchor", c, 3.0 * _s, s["player"])
		var words: Dictionary = (DebugMarks.of("coherency")[ring] as Dictionary).merged({"shape": "text", "size": 11}, true)
		DebugMarks.paint(_on, words, c + Vector2(6, -6), "%.1f / %.1f m" % [s["stretch"], s["coherency"]], s["player"], _s)


func _draw_motion(k: float) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("velocity"):
			continue
		var c := _p(u)
		_put("facing", c, c + Vector2.from_angle(u["facing"]) * maxf(k, 6.0) * _s)
		var v: Vector2 = u["velocity"]
		if v.length() > 0.05:
			_put("velocity", c, c + v * k)


func _draw_slots(k: float) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("goal"):
			continue
		var g := to_px(u["goal"])
		_put("way", _p(u), g)
		_put("place", g, maxf(k * 0.3, 2.5) * _s)
		if u["slot"] != u["slot_was"]:
			_put("changed", _p(u), maxf(k, 6.0) * _s)


func _draw_footprints(k: float) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("hit"):
			continue
		for part: String in ["foot", "hit"]:
			if float(u[part]) <= 0.0:
				continue
			var corners := PackedVector2Array()
			for c: Vector2 in u[part + "_corners"]:
				corners.append(to_px(c))
			_put(part, _p(u), corners if not corners.is_empty() else float(u[part]) * 0.5 * k, u["player"])
		for part: Array in u.get("parts", []):
			var corners := PackedVector2Array()
			for c: Vector2 in part[2]:
				corners.append(to_px(c))
			_put("foot", to_px(part[0]), corners if not corners.is_empty() else float(part[1]) * 0.5 * k, u["player"])
		if float(u["apart"]) > 0.0:
			_put("apart", _p(u), float(u["apart"]) * k, u["player"])


func _draw_clearance() -> void:
	if _ground_image != null:
		var a := to_px(Vector2.ZERO)
		_on.draw_texture_rect(_ground_image, Rect2(a, to_px(Vector2(_ground["w"], _ground["h"])) - a), false)
	for s: Dictionary in _live["squads"]:
		if s.has("fits") and not s["fits"]:
			_put("folded", to_px(s["anchor"]) + Vector2(6, 14), "folded")


func _draw_masks(k: float) -> void:
	var off := Vector2(maxf(k * 0.6, 4.0), maxf(k * 0.6, 4.0))
	for u: Dictionary in _live["units"]:
		var why: PackedStringArray = u.get("why", PackedStringArray() if String(u["hold"]).is_empty() else PackedStringArray([u["hold"]]))
		if u["hp"] > 0 and not why.is_empty():
			_put("reason", _p(u) + off, ", ".join(PackedStringArray(Array(why).map(_words))))


func _draw_weapons(k: float) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("muzzle"):
			continue
		# The frame's own points, moved with the unit (_follow).
		var by: Vector2 = Vector2(u["x"], u["y"]) - u.get("was", Vector2(u["x"], u["y"]))
		if float(u["arc"]) < TAU - 0.001:
			_put("arc", to_px(u["mount"] + by), [float(u["reach"]) * k, u["aim"] - u["arc"] * 0.5, u["aim"] + u["arc"] * 0.5], u["player"])
		_put("barrel", _p(u), to_px(u["muzzle"] + by))
		_put("muzzle", to_px(u["muzzle"] + by), maxf(k * 0.15, 1.5) * _s)


func _draw_aims(k: float) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("aims"):
			continue
		var a: Dictionary = u["aims"]
		var by: Vector2 = Vector2(u["x"], u["y"]) - u.get("was", Vector2(u["x"], u["y"]))
		var from := to_px(u["muzzle"] + by)
		_put("true", from, to_px(a["true"]))
		if a["seen"] != null:
			_put("seen", from, to_px(a["seen"]))
		_put("off", from, to_px(a["off"]))
		for p: Vector2 in a["shots"]:
			_put("shot", to_px(p), maxf(k * 0.12, 2.0) * _s)


func _draw_lanes() -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("lane") or u["hp"] <= 0:
			continue
		var l: Dictionary = u["lane"]
		var by: Vector2 = Vector2(u["x"], u["y"]) - u.get("was", Vector2(u["x"], u["y"]))
		var from: Vector2 = u["muzzle"] + by
		var across: Vector2 = (l["end"] - u["muzzle"]).normalized().orthogonal()
		var mark: String = {"": "clear", "FRIEND_IN_LANE": "blocked", "LANE_CLOSING": "closing", "WAIT_CHARGING": "charging"}[l["hold"]]
		for side: float in [-1.0, 1.0]:
			_put(mark, to_px(from + across * l["near"] * side), to_px(l["end"] + by + across * l["far"] * side))


## Pixels an offset panel is wide, a vector's row is high and its words take.
const PANEL_W: float = 132.0
const ROW_H: float = 6.0
const PANEL_WORDS: float = 32.0
## The sources, in the order their panels stand under the unit.
const SOURCES: PackedStringArray = ["speculative", "recoil", "movement"]


func _draw_offsets(source: String) -> void:
	for u: Dictionary in _live["units"]:
		if not u.has("offsets") or u["hp"] <= 0:
			continue
		var o: Dictionary = u["offsets"][source]
		var across: PackedFloat32Array = o["across"]
		var most := 0.0
		for x in across:
			most = maxf(most, absf(x))
		var wide := PANEL_W * _s
		var row := ROW_H * _s
		var words := PANEL_WORDS * _s
		var at := _p(u) + Vector2(SOURCES.find(source) * (wide + 8.0 * _s) - wide * 0.5, 30.0)
		var mid := at.x + wide * 0.5
		var top := at.y + words
		_put("panel", at, Vector2(wide, words + row * (maxi(across.size(), 1) + 1)))
		_put("true", Vector2(mid, top), Vector2(mid, top + row * (maxi(across.size(), 1) + 0.5)))
		var px := wide * 0.44 / most if most > 0.0 else 0.0
		for i in across.size():
			var y := top + row * (i + 0.5)
			_put("vector", Vector2(mid, y), Vector2(mid + across[i] * px, y))
		var step: int = o["step"]
		var took: Vector2 = o["at"]
		var of := {"source": Words.say("workshop.offset." + source), "step": step + 1, "of": across.size(),
			"vector": "%+.2f" % (across[step] if step >= 0 else 0.0), "took": "%+.2f" % took.x}
		_put("words", at + Vector2(4, 12) * _s, Words.say("workshop.offset.step" if step >= 0 else "workshop.offset.none", of))
		if step >= 0:
			_put("words", at + Vector2(4, 25) * _s, Words.say("workshop.offset.took", of))
			_put("used", Vector2(mid + took.x * px, top + row * (step + 0.5)), 4.0 * _s)


## Pixels of one pool's bar, and the space for the words beside it.
const POOL_BAR := Vector2(64, 9)
## The pools that aiming and Morale's governing move; Legend is apart.
const POOLS_SHOWN: PackedStringArray = ["stamina", "instinct", "morale", "prowess"]


func _draw_pools() -> void:
	var bar := POOL_BAR * _s
	for q: Dictionary in _live["squads"]:
		var at := _p(q) + Vector2(-bar.x * 0.5, 26.0)
		for p in POOLS_SHOWN:
			if not (q.get("pools", {}) as Dictionary).has(p):
				continue
			var v: Array = q["pools"][p]
			_put("empty", at, bar)
			_put("level", at, Vector2(bar.x * v[0] / maxf(v[1], 1.0), bar.y))
			var edge := at + Vector2(bar.x * v[2] / maxf(v[1], 1.0), 0)
			_put("broken", edge, edge + Vector2(0, bar.y))
			_put("points", at + Vector2(bar.x + 4.0, bar.y), "%s %d/%d" % [Words.say("ui.pool." + p), roundi(v[0]), roundi(v[1])])
			at.y += bar.y + 3.0 * _s


static func _words(name: String) -> String:
	return name.to_lower().replace("_", " ")
