class_name MenuList
extends VBoxContainer
## A list of selectable rows for the saves and replays lists (GDD 08 §8.5,
## sw-nlv4.9): one button per item, readable name and a friendly date.
## Selecting a row shows that row's actions under it, and only that row's;
## a double click runs the row's first action. Long row text ends in an
## ellipsis with the whole text in the tooltip (GDD 08 §8.2).
## Presentation only: the rows show what they are given; the actions are the
## caller's callables.

signal selected_changed(row: Control)

## The selected row, or null.
var selected: Control
var _group := ButtonGroup.new()


func _init() -> void:
	name = "List"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	theme_type_variation = &"ListGap"


## Adds a row named `row_name`: its button (child 0, "Item") and a hidden
## action bar (child 1, "Actions") that `actions_of` fills. Returns the row.
func add_row(row_name: String, text: String, tip: String = "") -> VBoxContainer:
	var row := VBoxContainer.new()
	row.name = row_name
	row.theme_type_variation = &"TightGap"
	var b := Button.new()
	b.name = "Item"
	b.text = text
	b.toggle_mode = true
	b.button_group = _group
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(0, 32)
	MainMenu._fit_row_button(b)
	if not tip.is_empty():
		b.tooltip_text = tip
	b.pressed.connect(select.bind(row))
	b.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.double_click and mb.button_index == MOUSE_BUTTON_LEFT:
			select(row)
			var first := _first_action(row)
			if first != null and not first.disabled:
				first.pressed.emit())
	row.add_child(b)
	var bar := HBoxContainer.new()
	bar.name = "Actions"
	bar.theme_type_variation = &"MenuGap"
	bar.visible = false
	var indent := Control.new()
	indent.custom_minimum_size = Vector2(16, 0)
	bar.add_child(indent)
	row.add_child(bar)
	add_child(row)
	return row


## The row's button.
static func item_of(row: Control) -> Button:
	return row.get_child(0) as Button


## The row's action bar (shown while it is selected).
static func actions_of(row: Control) -> HBoxContainer:
	return row.get_child(1) as HBoxContainer


## Adds an action button to a row's bar.
static func add_action(row: Control, text: String, on_press: Callable, node_name: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(96, 36)
	b.pressed.connect(on_press)
	actions_of(row).add_child(b)
	return b


static func _first_action(row: Control) -> Button:
	for c in actions_of(row).get_children():
		if c is Button:
			return c
	return null


## The rows, in order.
func rows() -> Array[Control]:
	var out: Array[Control] = []
	for c in get_children():
		if c is VBoxContainer and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Selects `row` (null for none): its actions show, every other row's hide.
func select(row: Control) -> void:
	selected = row
	for r in rows():
		var on := r == row
		actions_of(r).visible = on
		item_of(r).set_pressed_no_signal(on)
	selected_changed.emit(row)


## Removes every row and any other content at once.
func clear() -> void:
	selected = null
	for c in get_children():
		remove_child(c)
		c.queue_free()


## "Today, 22:17", "Yesterday, 22:17", "30 Nov, 22:17" or "30 Nov 2025,
## 22:17" for a local "YYYY-MM-DD HH:MM:SS" or "YYYY-MM-DDTHH:MM:SS" stamp
## (GDD 08 §8.5). `now` is a Time datetime dict (the system's local time
## when empty). An unreadable stamp comes back as it is.
static func friendly_date(stamp: String, now: Dictionary = {}) -> String:
	var s := stamp.strip_edges().replace(" ", "T")
	if s.length() < 16 or s[4] != "-" or s[10] != "T":
		return stamp
	var at := Time.get_datetime_dict_from_datetime_string(s, false)
	if int(at.get("year", 0)) <= 0 or int(at.get("month", 0)) < 1 or int(at.get("month", 0)) > 12:
		return stamp
	if now.is_empty():
		now = Time.get_datetime_dict_from_system()
	var time := "%02d:%02d" % [int(at["hour"]), int(at["minute"])]
	var days := (_day(now) - _day(at))
	if days == 0:
		return _tr("menu.date.today").format({"time": time})
	if days == 1:
		return _tr("menu.date.yesterday").format({"time": time})
	var months := _tr("menu.date.months").split(" ")
	var month := months[int(at["month"]) - 1] if months.size() == 12 else str(at["month"])
	if int(at["year"]) == int(now["year"]):
		return _tr("menu.date.this_year").format({"day": int(at["day"]), "month": month, "time": time})
	return _tr("menu.date.other_year").format({"day": int(at["day"]), "month": month, "year": int(at["year"]), "time": time})


static func _day(d: Dictionary) -> int:
	return int(Time.get_unix_time_from_datetime_dict({"year": int(d["year"]), "month": int(d["month"]), "day": int(d["day"])}) / 86400)


static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
