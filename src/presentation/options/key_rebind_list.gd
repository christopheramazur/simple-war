class_name KeyRebindList
extends VBoxContainer
## The key rows of Options > Controls (sw-ll4.10, GDD 08 §8.6; the gamepad
## column is sw-ll4.31): every rebindable action by the screen it works on, its
## key, its gamepad button, and Reset. Click a key (or focus it and press Enter),
## then press the new key; the gamepad column works the same with a button press.
## Escape (or the East button, for a pad) or a click elsewhere cancels. A key or
## button another action here already uses is offered as a swap; one a fixed
## binding holds (control groups, camera bookmarks, a second key) is refused.
## Stick axes stay fixed. Keys and buttons are saved by KeyBindings and open
## screens rebind at once.

## Says what the pointed-at row does, or what the list is waiting for.
signal hint(text: String)
## A key or button was changed or reset.
signal changed

## Width of the key and gamepad buttons.
const KEY_WIDTH: float = 150.0

## [title, entries] per group; each entry is a Dictionary: category, name,
## display, default (GUIDEInputKey), pad_default (GUIDEInputJoyButton, or null
## when the action has no gamepad button), pad_static (the stick text of an
## action without a button), group (index), button (its key button), pad_button
## (its gamepad button, or null), reset.
var groups: Array = []
## Every key and gamepad button a group's contexts use, by group index:
## {display, input, entry, slot}. A fixed input has entry null. A listed (or
## skipped) action has an entry per slot and input null: what it holds moves
## with its choice. slot is "key" or "pad".
var _taken: Array = []
## The entry waiting for an input (empty when none), and the slot it waits on.
var capturing: Dictionary = {}
var capturing_slot: String = "key"
## The swap on offer: {entry, other, input, slot}; empty when none.
var offer: Dictionary = {}
var _status: Label
var _swap: Button
var _cancel: Button
var _reset_all: Button


func _ready() -> void:
	name = "Keys"
	add_theme_constant_override(&"separation", 4)
	set_process_input(false)
	add_child(_columns())
	for g: Array in DefaultKeys.rebind_groups():
		_add_group(str(g[0]), g[1])
	var bar := HBoxContainer.new()
	bar.name = "Offer"
	_status = _label("", "SoftLabel", true)
	_status.name = "Status"
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_status)
	_swap = Button.new()
	_swap.name = "Swap"
	_swap.text = tr("options.keys.swap")
	_swap.pressed.connect(accept_offer)
	bar.add_child(_swap)
	_cancel = Button.new()
	_cancel.name = "Cancel"
	_cancel.text = tr("options.keys.cancel")
	_cancel.pressed.connect(cancel)
	bar.add_child(_cancel)
	add_child(bar)
	_reset_all = Button.new()
	_reset_all.name = "ResetAll"
	_reset_all.text = tr("options.keys.reset_all")
	_reset_all.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_reset_all.pressed.connect(reset_all)
	add_child(_reset_all)
	_show_offer("")
	sync()


## The column titles over the rows: the keyboard key, then the gamepad button.
func _columns() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Columns"
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)
	for id: String in ["options.keys.col.key", "options.keys.col.pad"]:
		var l := _label(tr(id), "SoftLabel")
		l.custom_minimum_size.x = KEY_WIDTH
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(l)
	return row


## `contexts`: [category, GUIDEMappingContext, skip (Callable name -> bool)].
func _add_group(title: String, contexts: Array) -> void:
	add_child(_label(title, "AccentLabel"))
	var entries: Array = []
	var taken: Array = []
	for c: Array in contexts:
		var category: String = c[0]
		var context: GUIDEMappingContext = c[1]
		var skip: Callable = c[2]
		for m: GUIDEActionMapping in context.mappings:
			var a := m.action
			if a == null:
				continue
			var at := int(a.get_meta(&"primary_index", -1))
			var pat := int(a.get_meta(&"pad_index", -1))
			for i in m.input_mappings.size():
				var input: GUIDEInput = m.input_mappings[i].input
				if (input is GUIDEInputKey and i != at) or (input is GUIDEInputJoyButton and i != pat):
					taken.append({"display": a.display_name, "input": input, "entry": null, "slot": _slot_of(input)})
			if at < 0:
				continue
			var e := {"category": category, "name": a.name, "display": a.display_name, "default": a.get_meta(&"default_key"),
				"pad_default": a.get_meta(&"default_pad") if a.has_meta(&"default_pad") else null,
				"pad_static": _pad_axes_text(m), "group": groups.size(),
				"button": null, "pad_button": null}
			if not skip.call(a.name):
				_add_row(e)
				entries.append(e)
			taken.append({"display": a.display_name, "input": null, "entry": e, "slot": "key"})
			if e.pad_default != null:
				taken.append({"display": a.display_name, "input": null, "entry": e, "slot": "pad"})
	groups.append([title, entries])
	_taken.append(taken)


func _add_row(e: Dictionary) -> void:
	var row := HBoxContainer.new()
	var l := UiTheme.row_label(str(e.display))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var b := Button.new()
	b.name = "Key_%s_%s" % [KeyBindings.slug(str(e.category)), e.name]
	b.custom_minimum_size.x = KEY_WIDTH
	b.pressed.connect(begin_capture.bind(e, "key"))
	var tell := func() -> void: hint.emit(tr("options.keys.hint").format({"action": str(e.display)}))
	b.focus_entered.connect(tell)
	b.mouse_entered.connect(tell)
	l.mouse_entered.connect(tell)
	row.add_child(b)
	row.add_child(_pad_slot(e))
	var r := Button.new()
	r.name = "Reset"
	r.text = tr("options.keys.reset")
	r.pressed.connect(reset.bind(e))
	row.add_child(r)
	e["button"] = b
	e["reset"] = r
	add_child(row)


## A row's gamepad column: a button to capture, or the fixed stick text (or
## "no button") of an action that has no gamepad button.
func _pad_slot(e: Dictionary) -> Control:
	if e.pad_default == null:
		var text := str(e.pad_static) if not str(e.pad_static).is_empty() else tr("options.keys.no_pad")
		var s := _label(text, "SoftLabel")
		s.custom_minimum_size.x = KEY_WIDTH
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return s
	var p := Button.new()
	p.name = "Pad_%s_%s" % [KeyBindings.slug(str(e.category)), e.name]
	p.custom_minimum_size.x = KEY_WIDTH
	p.pressed.connect(begin_capture.bind(e, "pad"))
	var tell := func() -> void: hint.emit(tr("options.keys.hint_pad").format({"action": str(e.display)}))
	p.focus_entered.connect(tell)
	p.mouse_entered.connect(tell)
	e["pad_button"] = p
	return p


## The key an entry fires on now.
static func key_of(e: Dictionary) -> GUIDEInputKey:
	return KeyBindings.primary(str(e.category), e.name, e.default)


## The gamepad button an entry fires on now.
static func pad_of(e: Dictionary) -> GUIDEInputJoyButton:
	return KeyBindings.primary_pad(str(e.category), e.name, e.pad_default)


## Every hint the rows may give (what shows them takes room for the longest).
func hints() -> PackedStringArray:
	var out := PackedStringArray()
	for g: Array in groups:
		for e: Dictionary in g[1]:
			for id: String in ["options.keys.hint", "options.keys.capturing", "options.keys.hint_pad", "options.keys.capturing_pad"]:
				out.append(tr(id).format({"action": str(e.display)}))
	return out


## The listed entry for an action (empty when it is not listed).
func entry(category: String, action: StringName) -> Dictionary:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			if e.category == category and e.name == action:
				return e
	return {}


## Shows every row's key and gamepad button, and whether each can be reset.
func sync() -> void:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			var b: Button = e.button
			b.text = tr("options.keys.press") if _awaits(e, "key") else GuideKeys.key_text(key_of(e))
			var p: Button = e.pad_button
			if p != null:
				p.text = tr("options.keys.press_pad") if _awaits(e, "pad") else GuideKeys.pad_text(pad_of(e))
			(e.reset as Button).disabled = not KeyBindings.is_rebound(str(e.category), e.name)
	_reset_all.disabled = not _any_rebound()


func _any_rebound() -> bool:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			if KeyBindings.is_rebound(str(e.category), e.name):
				return true
	return false


## Whether `e` waits for an input on `slot`.
func _awaits(e: Dictionary, slot: String) -> bool:
	return capturing == e and capturing_slot == slot


## Waits for the next press on `slot` ("key" or "pad") to become `e`'s input there.
func begin_capture(e: Dictionary, slot: String = "key") -> void:
	_show_offer("")
	capturing = e
	capturing_slot = slot
	set_process_input(true)
	sync()
	var text := "options.keys.capturing_pad" if slot == "pad" else "options.keys.capturing"
	hint.emit(tr(text).format({"action": str(e.display)}))


## Stops waiting for an input and drops any swap on offer.
func cancel() -> void:
	var was: Dictionary = capturing if not capturing.is_empty() else offer.get("entry", {})
	capturing = {}
	set_process_input(false)
	_show_offer("")
	sync()
	if not was.is_empty() and is_instance_valid(was.button):
		(was.button as Button).grab_focus()


func _input(event: InputEvent) -> void:
	if capturing.is_empty():
		set_process_input(false)
		return
	if event is InputEventMouseButton and event.pressed:
		cancel()
		return
	if capturing_slot == "pad":
		_input_pad(event)
	else:
		_input_key(event)


func _input_key(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null:
		return
	get_viewport().set_input_as_handled()
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		cancel()
		return
	var key := KeyBindings.from_event(k)
	if key == null:
		return
	choose(capturing, key)


## A gamepad press becomes the new button; the East button cancels (it can
## never be bound, as Escape cannot). Sticks and other motion are ignored.
func _input_pad(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null:
		get_viewport().set_input_as_handled()
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			cancel()
		return
	var j := event as InputEventJoypadButton
	if j == null:
		return
	get_viewport().set_input_as_handled()
	if not j.pressed:
		return
	if KeyBindings.pad_reserved(j.button_index):
		cancel()
		return
	choose(capturing, GuideKeys.pad(j.button_index))


## Makes `input` (a key or a gamepad button) `e`'s input in its slot: at once
## when it is free, as a swap on offer when another listed action has it,
## refused when a fixed binding has it.
func choose(e: Dictionary, input: GUIDEInput) -> void:
	var slot := _slot_of(input)
	capturing = {}
	set_process_input(false)
	if _same(input, _current(e, slot)):
		cancel()
		return
	if _reserved(input):
		_show_offer(tr("options.keys.err.reserved").format({"key": _name_of(input)}))
		sync()
		return
	var held := holder(e, input, slot)
	if held.is_empty():
		_apply(e, input)
		return
	if held.entry == null:
		_show_offer(tr("options.keys.taken_fixed").format({"key": _name_of(input), "action": str(held.display)}))
		sync()
		return
	offer = {"entry": e, "other": held.entry, "input": input, "slot": slot}
	_show_offer(tr("options.keys.taken").format({"key": _name_of(input), "action": str(held.display)}), true)
	sync()
	_swap.grab_focus()


## What in `e`'s group already uses `input` on `slot` (besides `e`): {display,
## entry} with entry null for a fixed binding; empty when the input is free.
func holder(e: Dictionary, input: GUIDEInput, slot: String) -> Dictionary:
	for t: Dictionary in _taken[int(e.group)]:
		if t.entry == e or t.slot != slot:
			continue
		var k: GUIDEInput = t.input if t.entry == null else _current(t.entry, slot)
		if _same(k, input):
			var listed: bool = t.entry != null and (t.entry.button != null if slot == "key" else t.entry.pad_button != null)
			return {"display": t.display, "entry": t.entry if listed else null}
	return {}


## Takes the swap on offer: the input goes to the chosen action, and the action
## that had it gets the chosen one's old input in the same slot.
func accept_offer() -> void:
	if offer.is_empty():
		return
	var e: Dictionary = offer.entry
	var other: Dictionary = offer.other
	var input: GUIDEInput = offer.input
	var slot: String = offer.slot
	offer = {}
	var err := _store(other, slot, _current(e, slot))
	if not err.is_empty():
		_show_offer(err)
		return
	_apply(e, input)


func _apply(e: Dictionary, input: GUIDEInput) -> void:
	var slot := _slot_of(input)
	var err := _store(e, slot, input)
	_show_offer(err)
	sync()
	changed.emit()
	var b: Button = e.pad_button if slot == "pad" else e.button
	b.grab_focus()


func reset(e: Dictionary) -> void:
	_show_offer(KeyBindings.reset(str(e.category), e.name))
	sync()
	changed.emit()


func reset_all() -> void:
	_show_offer(KeyBindings.reset_all())
	sync()
	changed.emit()


## `e`'s input in `slot` now.
func _current(e: Dictionary, slot: String) -> GUIDEInput:
	return key_of(e) if slot == "key" else pad_of(e)


## Saves `input` as `e`'s input in `slot`; "" or why it was not saved.
static func _store(e: Dictionary, slot: String, input: GUIDEInput) -> String:
	if slot == "pad":
		return KeyBindings.set_pad(str(e.category), e.name, (input as GUIDEInputJoyButton).button)
	return KeyBindings.set_key(str(e.category), e.name, input as GUIDEInputKey)


static func _slot_of(input: GUIDEInput) -> String:
	return "pad" if input is GUIDEInputJoyButton else "key"


static func _same(a: GUIDEInput, b: GUIDEInput) -> bool:
	if a is GUIDEInputKey and b is GUIDEInputKey:
		return KeyBindings.same(a as GUIDEInputKey, b as GUIDEInputKey)
	if a is GUIDEInputJoyButton and b is GUIDEInputJoyButton:
		return (a as GUIDEInputJoyButton).button == (b as GUIDEInputJoyButton).button
	return false


static func _reserved(input: GUIDEInput) -> bool:
	if input is GUIDEInputJoyButton:
		return KeyBindings.pad_reserved((input as GUIDEInputJoyButton).button)
	return KeyBindings.is_reserved(input as GUIDEInputKey)


static func _name_of(input: GUIDEInput) -> String:
	if input is GUIDEInputJoyButton:
		return GuideKeys.pad_text(input)
	return GuideKeys.key_text(input as GUIDEInputKey)


## The stick text of an action's axes ("Left stick left"), joined; "" for none.
static func _pad_axes_text(m: GUIDEActionMapping) -> String:
	var parts: PackedStringArray = []
	for im: GUIDEInputMapping in m.input_mappings:
		if im.input is GUIDEInputJoyAxis1D:
			parts.append(GuideKeys.pad_text(im.input))
	return " / ".join(parts)


func _show_offer(text: String, swap: bool = false) -> void:
	if not swap:
		offer = {}
	_status.text = text
	_status.visible = not text.is_empty()
	_swap.visible = swap
	_cancel.visible = swap


## A label in a theme style (UiTheme.label's job, built here: this script
## stays clear of UiTheme's load cycle with GameSettings).
static func _label(text: String, style: String, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
