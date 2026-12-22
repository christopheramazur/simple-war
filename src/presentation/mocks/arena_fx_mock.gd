extends RefCounted
## Mock: Creature Arena projectiles and areas (sw-l1su.65, .67). A 2v2
## played on fight freely; three moments up close: a lob in the air with its
## landing marker, a burst ringing out where it landed, and bolts and
## strikes. Render with
## `hx godot mock res://src/presentation/mocks/arena_fx_mock.gd`.


static func build() -> Control:
	var m := ArenaMatch.create("format_2v2", PackedStringArray(["coilback", "glintwing"]),
		PackedStringArray(["sparkhound", "shellguard"]), 3)
	m.start()
	for i in 6:
		if m.is_over():
			break
		m.play_turn({})
	var rec := m.run.playback(Perspective.omniscient())
	var fx := BattleFx.from_playback(rec)
	var n := float((rec["frames"] as Array).size() - 1)
	var picks := {}
	for f in range(1, int(n)):
		if not picks.has("lob") and not fx.landings(f).is_empty():
			picks["lob"] = float(f) + 0.5
		if not picks.has("burst") and not fx.bursts(f).is_empty():
			picks["burst"] = float(f) + 1.0
		if not picks.has("bolt") and not fx.strikes(f).is_empty() and not fx.projectiles(f).is_empty():
			picks["bolt"] = float(f)
	if not picks.has("bolt"):
		for f in range(1, int(n)):
			if not fx.projectiles(f).is_empty():
				picks["bolt"] = float(f)
				break
	var root := HBoxContainer.new()
	root.custom_minimum_size = Vector2(1500, 560)
	var obs := BattleSession.observe_state(m.state(), Perspective.omniscient())
	for key: String in ["lob", "burst", "bolt"]:
		if not picks.has(key):
			continue
		var f: float = picks[key]
		var box := _box(rec, fx, f)
		var v := ContextView.new()
		v.art = BehaviourWorkshop.art_for(BattleCatalog.PACKAGE)
		v.custom_minimum_size = Vector2(500, 560)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.title = "%s, frame %d" % [key, int(f)]
		root.add_child(v)
		v.show_playback(_crop(rec.duplicate(), box), f / n, obs)
	return root


## A 40 x 32 m box around what is happening at frame `f`.
static func _box(rec: Dictionary, fx: BattleFx, f: float) -> Rect2:
	var pts: Array[Vector2] = []
	for p: Dictionary in fx.projectiles(f):
		pts.append(p["at"])
	for l: Dictionary in fx.landings(f):
		pts.append(l["at"])
	for b: Dictionary in fx.bursts(f):
		pts.append(b["at"])
	var c := Vector2(60, 40)
	if not pts.is_empty():
		c = Vector2.ZERO
		for p in pts:
			c += p
		c /= pts.size()
	return Rect2(c - Vector2(20, 16), Vector2(40, 32))


## The rec moved and cut to `box` (metres): units, flights and ability points.
static func _crop(rec: Dictionary, box: Rect2) -> Dictionary:
	var frames := []
	for fr: Dictionary in rec["frames"]:
		var out := {}
		for id: int in fr:
			var d: Dictionary = (fr[id] as Dictionary).duplicate()
			var pts := []
			for p: Vector2 in d["units"]:
				pts.append(p - box.position)
			d["units"] = pts
			out[id] = d
		frames.append(out)
	rec["frames"] = frames
	var flights := []
	for fl: Array in rec.get("flights", []):
		var c := fl.duplicate()
		c[3] = (fl[3] as Vector2) - box.position
		c[4] = (fl[4] as Vector2) - box.position
		flights.append(c)
	rec["flights"] = flights
	var uses := []
	for u: Array in rec.get("abilities", []):
		var c := u.duplicate()
		if u[4] != null:
			c[4] = (u[4] as Vector2) - box.position
		uses.append(c)
	rec["abilities"] = uses
	rec["width"] = int(box.size.x)
	rec["height"] = int(box.size.y)
	rec["rules"] = null
	return rec
