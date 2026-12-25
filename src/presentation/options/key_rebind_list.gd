class_name KeyRebindList
extends VBoxContainer
## The key rows of Options > Controls (sw-ll4.10, GDD 08 §8.6): every
## rebindable action by the screen it works on, its key, and Reset. Click a
## key (or focus it and press Enter), then press the new key; Escape or a
## click elsewhere cancels. A key another action here already uses is
## offered as a swap; a key held by a fixed binding (control groups, camera
## bookmarks, a second key) is refused. Keys are saved by KeyBindings and
## open screens rebind at once.

## Says what the pointed-at row does, or what the list is waiting for.
signal hint(text: String)
## A key was changed or reset.
signal changed

## Width of the key buttons.
const KEY_WIDTH: float = 150.0

## [title, entries] per group; each entry is a Dictionary: category, name,
## display, default (GUIDEInputKey), group (index), button, reset.
var groups: Array = []
## Every keyboard input of a group's contexts, by group index: {name,
## display, key, entry}: a fixed key, or (key null) an entry whose key moves.
var _taken: Array = []
## The entry waiting for a key press (empty when none).
var capturing: Dictionary = {}
## The swap on offer: {entry, other, key}; empty when none.
var offer: Dictionary = {}
var _status: Label
var _swap: Button
var _cancel: Button
var _reset_all: Button


func _ready() -> void:
	name = "Keys"
	add_theme_constant_override(&"separation", 4)
	set_process_input(false)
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
			for i in m.input_mappings.size():
				if m.input_mappings[i].input is GUIDEInputKey and i != at:
					taken.append({"name": a.name, "display": a.display_name, "key": m.input_mappings[i].input, "entry": null})
			if at < 0:
				continue
			var e := {"category": category, "name": a.name, "display": a.display_name, "default": a.get_meta(&"default_key"), "group": groups.size()}
			if skip.call(a.name):
				taken.append({"name": a.name, "display": a.display_name, "key": null, "entry": e})
				continue
			_add_row(e)
			entries.append(e)
			taken.append({"name": a.name, "display": a.display_name, "key": null, "entry": e})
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
	b.pressed.connect(begin_capture.bind(e))
	var tell := func() -> void: hint.emit(tr("options.keys.hint").format({"action": str(e.display)}))
	b.focus_entered.connect(tell)
	b.mouse_entered.connect(tell)
	l.mouse_entered.connect(tell)
	row.add_child(b)
	var r := Button.new()
	r.name = "Reset"
	r.text = tr("options.keys.reset")
	r.pressed.connect(reset.bind(e))
	row.add_child(r)
	e["button"] = b
	e["reset"] = r
	add_child(row)


## The key an entry fires on now.
static func key_of(e: Dictionary) -> GUIDEInputKey:
	return KeyBindings.primary(str(e.category), e.name, e.default)


## Every hint the rows may give (what shows them takes room for the longest).
func hints() -> PackedStringArray:
	var out := PackedStringArray()
	for g: Array in groups:
		for e: Dictionary in g[1]:
			for id: String in ["options.keys.hint", "options.keys.capturing"]:
				out.append(tr(id).format({"action": str(e.display)}))
	return out


## The listed entry for an action (empty when it is not listed).
func entry(category: String, action: StringName) -> Dictionary:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			if e.category == category and e.name == action:
				return e
	return {}


## Shows every row's key and whether it can be reset.
func sync() -> void:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			var b: Button = e.button
			b.text = tr("options.keys.press") if capturing == e else GuideKeys.key_text(key_of(e))
			(e.reset as Button).disabled = not KeyBindings.is_rebound(str(e.category), e.name)
	_reset_all.disabled = not _any_rebound()


func _any_rebound() -> bool:
	for g: Array in groups:
		for e: Dictionary in g[1]:
			if KeyBindings.is_rebound(str(e.category), e.name):
				return true
	return false


## Waits for the next key press to become `e`'s key.
func begin_capture(e: Dictionary) -> void:
	_show_offer("")
	capturing = e
	set_process_input(true)
	sync()
	hint.emit(tr("options.keys.capturing").format({"action": str(e.display)}))


## Stops waiting for a key and drops any swap on offer.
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


## Makes `key` `e`'s key: at once when it is free, as a swap on offer when
## another listed action has it, refused when a fixed binding has it.
func choose(e: Dictionary, key: GUIDEInputKey) -> void:
	capturing = {}
	set_process_input(false)
	if KeyBindings.same(key, key_of(e)):
		cancel()
		return
	if KeyBindings.is_reserved(key):
		_show_offer(tr("options.keys.err.reserved").format({"key": GuideKeys.key_text(key)}))
		sync()
		return
	var held := holder(e, key)
	if held.is_empty():
		_apply(e, key)
		return
	if held.entry == null:
		_show_offer(tr("options.keys.taken_fixed").format({"key": GuideKeys.key_text(key), "action": str(held.display)}))
		sync()
		return
	offer = {"entry": e, "other": held.entry, "key": key}
	_show_offer(tr("options.keys.taken").format({"key": GuideKeys.key_text(key), "action": str(held.display)}), true)
	sync()
	_swap.grab_focus()


## What in `e`'s group already uses `key` (besides `e`): {display, entry}
## with entry null for a fixed binding; empty when the key is free.
func holder(e: Dictionary, key: GUIDEInputKey) -> Dictionary:
	for t: Dictionary in _taken[int(e.group)]:
		if t.entry == e:
			continue
		var k: GUIDEInputKey = t.key if t.entry == null else key_of(t.entry)
		if KeyBindings.same(k, key):
			var listed: bool = t.entry != null and (t.entry as Dictionary).has("button")
			return {"display": t.display, "entry": t.entry if listed else null}
	return {}


## Takes the swap on offer: the key goes to the chosen action, and the action
## that had it gets the chosen one's old key.
func accept_offer() -> void:
	if offer.is_empty():
		return
	var e: Dictionary = offer.entry
	var other: Dictionary = offer.other
	var key: GUIDEInputKey = offer.key
	offer = {}
	var err := KeyBindings.set_key(str(other.category), other.name, key_of(e))
	if not err.is_empty():
		_show_offer(err)
		return
	_apply(e, key)


func _apply(e: Dictionary, key: GUIDEInputKey) -> void:
	var err := KeyBindings.set_key(str(e.category), e.name, key)
	_show_offer(err)
	sync()
	changed.emit()
	(e.button as Button).grab_focus()


func reset(e: Dictionary) -> void:
	_show_offer(KeyBindings.reset(str(e.category), e.name))
	sync()
	changed.emit()


func reset_all() -> void:
	_show_offer(KeyBindings.reset_all())
	sync()
	changed.emit()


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
