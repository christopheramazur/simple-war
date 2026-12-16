extends RefCounted
## Mock (sw-vwye.4): hover cards (PinCard) beside their targets over a
## stand-in map. Left: a site's card, locked by middle click (the lock mark)
## with Pin in its header and buttons the grace path lets the player reach.
## Right: a target near the window's right edge, so the card flips to its
## left; no Pin. Render with
## `hx godot mock res://src/presentation/mocks/pin_card_mock.gd`.

const FRAME := Vector2(960, 440)
const BG := Color("1d2a22")
const TILE := Color("2f4536")
const TARGET_LINE := Color("e8c46a")


static func build() -> Control:
	var root := Control.new()
	root.custom_minimum_size = FRAME
	root.size = FRAME
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var tiles: Array[Rect2] = []
	for row in 5:
		for col in 11:
			var r := Rect2(24 + col * 84 + (42 if row % 2 == 1 else 0), 24 + row * 80, 72, 68)
			if r.end.x > FRAME.x - 8:
				continue
			var t := ColorRect.new()
			t.color = TILE
			t.position = r.position
			t.size = r.size
			root.add_child(t)
			tiles.append(r)
	var site := tiles[11]
	var edge := tiles[41]
	for r: Rect2 in [site, edge]:
		var ring := ReferenceRect.new()
		ring.border_color = TARGET_LINE
		ring.border_width = 2.0
		ring.editor_only = false
		ring.position = r.position
		ring.size = r.size
		root.add_child(ring)
	var a := _card(root)
	var b := _card(root)
	b.show_pin = false
	root.ready.connect(func() -> void:
		a.show_now(site, _site_card(), &"site")
		a.set_locked(true)
		b.show_now(edge, UiTooltip.build({"title": "Ridge line", "value": "Cover 30%",
			"rows": [{"label": "Base", "amount": 20, "base": true}, {"label": "Forest", "amount": 10, "source": "terrain"}],
			"unit": "%", "hint": "Middle-click to lock · Alt keeps it"}), &"ridge"), CONNECT_DEFERRED)
	return root


static func _card(root: Control) -> PinCard:
	var c := PinCard.new()
	c.auto_tick = false
	c.pin_key = "P"  # the war room sets it from its bindings (sw-af41)
	root.add_child(c)
	return c


static func _site_card() -> Control:
	var col := VBoxContainer.new()
	col.theme_type_variation = &"CardGap"
	col.add_child(UiTooltip.build({"title": "Frontier town", "value": "Value +3 a turn",
		"rows": [{"label": "Base", "amount": 2, "base": true}, {"label": "Market", "amount": 2, "source": "building"},
			{"label": "Raided", "amount": -1, "source": "last turn"}],
		"text": "Makes Civilian Groups. Rally point: the ford.", "hint": "Click to select"}))
	var buttons := HBoxContainer.new()
	buttons.theme_type_variation = &"MenuGap"
	for t: String in ["Buy", "Make", "Rally"]:
		var btn := Button.new()
		btn.text = t
		btn.custom_minimum_size = Vector2(0, 36)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(btn)
	col.add_child(buttons)
	return col
