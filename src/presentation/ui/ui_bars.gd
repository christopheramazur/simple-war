class_name UiBars
extends RefCounted
## The bars a panel can show: a named stat's, a thin one for progress, and a
## meter with a segment per band. Each is made from a small Dictionary, so a
## panel's view model decides what they say (UiPanel).


## A tone of styles.json ("Text" for one it does not have).
static func tone(d: Dictionary, fallback: String = "Text") -> String:
	var want := str(d.get("tone", fallback))
	return want if (UiTheme.styles().get("tones", {}) as Dictionary).has(want) and not want.is_empty() else "Text"


## {name, frac (0..1), tone, text, tip}: a stat's name, its bar and its words.
## The tip (the number and its sources, for a pool) shows on hover and focus.
static func stat(d: Dictionary) -> Control:
	var row := HBoxContainer.new()
	var l := UiTheme.label(str(d.get("name", "")), "Caption%sLabel" % tone(d))
	l.custom_minimum_size = Vector2(62, 0)
	row.add_child(l)
	var c := progress(d, 6.0)
	c.custom_minimum_size.x = 70.0
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(c)
	var text := str(d.get("text", ""))
	if not text.is_empty():
		row.add_child(UiTheme.label(text, "CaptionDimLabel"))
	if not str(d.get("tip", "")).is_empty():
		row.tooltip_text = str(d["tip"])
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		row.focus_mode = Control.FOCUS_ALL  # reachable by keyboard, as the meter is (sw-1jy.6)
		UiFocusTip.attach(row)
	return row


## {frac (0..1), tone}: a thin bar as wide as there is room for.
static func progress(d: Dictionary, height: float = 5.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	c.add_child(UiTheme.backdrop("LineBar"))
	var f := UiTheme.backdrop("%sBar" % tone(d, "Accent"))
	f.anchor_right = clampf(float(d.get("frac", 0.0)), 0.0, 1.0)
	c.add_child(f)
	return c


## {pool, label, label_style, tone, pct, floors, text, tip, label_tip}: a meter
## with a segment per band, its edges and ticks at the band floors (percent),
## the words beside it, and tips on hover and focus. "reserve" (texts it may
## say) keeps room for the longest, so the bar does not change length as the
## words do.
static func meter(d: Dictionary) -> Control:
	var floors: Array = d.get("floors", [])
	var pct := float(d.get("pct", 0.0))
	var row := HBoxContainer.new()
	var l := UiTheme.label(str(d.get("label", "")), str(d.get("label_style", "")))
	l.custom_minimum_size = Vector2(80, 0)
	l.set_meta(&"pool", str(d.get("pool", "")))
	if not str(d.get("label_tip", "")).is_empty():
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.tooltip_text = str(d["label_tip"])
	row.add_child(l)
	var c := Control.new()
	# Narrow minimum, fills the room there is: the card fits its column (sw-7m6).
	c.custom_minimum_size = Vector2(60, 8)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.add_child(UiTheme.backdrop("ScreenBackgroundPanel"))
	for b in floors.size():
		var lo := 0.0 if b == 0 else float(floors[b])
		var hi := float(floors[b + 1]) if b + 1 < floors.size() else 100.0
		var seg := Panel.new()
		seg.theme_type_variation = "LineBar"
		seg.set_meta(&"band", b)
		seg.anchor_left = lo / 100.0
		seg.anchor_right = hi / 100.0
		seg.anchor_bottom = 1.0
		seg.offset_left = 1.0
		seg.offset_right = -1.0
		c.add_child(seg)
		var fill := clampf((pct - lo) / (hi - lo), 0.0, 1.0) if hi > lo else 0.0
		if fill > 0.0:
			var f := Panel.new()
			f.theme_type_variation = "%sBar" % tone(d)
			f.anchor_right = fill
			f.anchor_bottom = 1.0
			seg.add_child(f)
	# Ticks at every inner floor, a little taller than the bar.
	for b in range(1, floors.size()):
		var tick := Panel.new()
		tick.theme_type_variation = "DimBar"
		tick.set_meta(&"tick", int(floors[b]))
		tick.anchor_left = float(floors[b]) / 100.0
		tick.anchor_right = tick.anchor_left
		tick.anchor_bottom = 1.0
		tick.offset_left = -1.0
		tick.offset_top = -2.0
		tick.offset_bottom = 2.0
		c.add_child(tick)
	row.add_child(c)
	var words := UiTheme.label(str(d.get("text", "")), "CaptionDimLabel")
	row.add_child(words)
	var texts: PackedStringArray = d.get("reserve", PackedStringArray())
	if not texts.is_empty():
		words.ready.connect(func() -> void:
			var most := 0.0
			for t in texts:
				most = maxf(most, words.get_theme_font(&"font").get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, words.get_theme_font_size(&"font_size")).x)
			words.custom_minimum_size.x = ceilf(most))
	row.tooltip_text = str(d.get("tip", ""))
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.focus_mode = Control.FOCUS_ALL  # reachable by keyboard (sw-1jy.6)
	UiFocusTip.attach(row)  # and its tip pops on keyboard focus
	return row
