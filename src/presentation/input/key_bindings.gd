class_name KeyBindings
extends RefCounted
## The player's rebound keys (sw-ll4.10, GDD 08 §8.6 "remappable controls").
## Each action keeps one rebindable keyboard key (its primary key: the first
## keyboard input it was bound with) and one rebindable gamepad button (its
## first joy button, sw-ll4.31). Alternates (Num +), other buttons and stick
## axes stay as bound. Kept in `user://keys.cfg` by context and action name,
## so a context built later (every screen builds its own) picks the key up,
## and contexts that are open hear about the change and rebind at once.
## A saved entry has `key` (the keyboard spec, see `spec`) and/or `pad` (a
## JoyButton value); each part is optional, so either can be rebound alone.
##
## GUIDE's own GUIDERemappingConfig is keyed by context instance, and our
## contexts are built in code per screen, so the overrides live here instead
## and are applied when a context is built (`primary`) or changed (`refresh`).
##
## A text names a key by what it does, `{key.end_turn}`, and `fill` puts in the
## key the player has on that action now, so no button or hint ever names a key
## that does something else.

## Keys a binding may never take: Escape backs out (and cancels a capture).
const RESERVED: Array[Key] = [KEY_ESCAPE]
## Gamepad buttons a binding may never take: the East button backs out (and
## cancels a capture), as Escape does on the keyboard (sw-ll4.31).
const PAD_RESERVED: Array[JoyButton] = [JOY_BUTTON_B]
## Keys that only modify another key; a capture waits for the real key.
const MODIFIERS: Array[Key] = [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]
## Keys whose engine names read badly on a button ("BracketRight").
const SHORT := {KEY_ESCAPE: "Esc", KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]", KEY_EQUAL: "=", KEY_MINUS: "-",
	KEY_COMMA: ",", KEY_PERIOD: ".", KEY_KP_ADD: "Num +", KEY_KP_SUBTRACT: "Num -", KEY_PAGEUP: "PgUp", KEY_PAGEDOWN: "PgDn"}

## Whether a key may never be bound.
static func is_reserved(key: GUIDEInputKey) -> bool:
	return RESERVED.has(key.key) or MODIFIERS.has(key.key)


## Whether a gamepad button may never be bound.
static func pad_reserved(button: JoyButton) -> bool:
	return PAD_RESERVED.has(button)


## Where the keys are kept (tests point this elsewhere).
static var path: String = "user://keys.cfg"
static var _values: Dictionary = {}
static var _loaded_from: String = ""
## Open key sets (WeakRefs to objects with `refresh_bindings()`).
static var _live: Array[WeakRef] = []


## The saved section name of a context's display name: "War room" -> "war_room".
static func slug(category: String) -> String:
	return category.to_snake_case().replace(" ", "_")


static func _load() -> void:
	if _loaded_from == path:
		return
	_loaded_from = path
	_values = {}
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for section in cfg.get_sections():
		for action in cfg.get_section_keys(section):
			var v: Variant = cfg.get_value(section, action)
			if v is Dictionary and (int((v as Dictionary).get("key", 0)) != 0 or (v as Dictionary).has("pad")):
				_values[section + "/" + action] = v


static func _save() -> String:
	var cfg := ConfigFile.new()
	for k: String in _values:
		var at := k.find("/")
		cfg.set_value(k.substr(0, at), k.substr(at + 1), _values[k])
	if cfg.save(path) != OK:
		return String(TranslationServer.translate("options.err.could_not_write")).format({"path": path})
	return ""


## Whether the player rebound this action.
static func is_rebound(category: String, action: StringName) -> bool:
	_load()
	return _values.has(slug(category) + "/" + String(action))


## The key an action fires on now: the saved one, else `default`. A new
## GUIDEInputKey (GUIDE shares equal inputs between contexts, so inputs are
## never changed in place).
static func primary(category: String, action: StringName, default: GUIDEInputKey) -> GUIDEInputKey:
	_load()
	var d: Variant = _values.get(slug(category) + "/" + String(action))
	if d == null or not (d as Dictionary).has("key"):
		return default
	return from_spec(d, default.allow_additional_modifiers)


## The gamepad button an action fires on now: the saved one, else `default`
## (a new GUIDEInputJoyButton, as with `primary`).
static func primary_pad(category: String, action: StringName, default: GUIDEInputJoyButton) -> GUIDEInputJoyButton:
	_load()
	var d: Variant = _values.get(slug(category) + "/" + String(action))
	if d == null or not (d as Dictionary).has("pad"):
		return default
	var i := GUIDEInputJoyButton.new()
	i.button = int((d as Dictionary).get("pad")) as JoyButton
	return i


## Saves `key` as the action's key and rebinds the open contexts. Returns ""
## or why it was not saved. A saved gamepad button is kept.
static func set_key(category: String, action: StringName, key: GUIDEInputKey) -> String:
	_load()
	if RESERVED.has(key.key) or MODIFIERS.has(key.key):
		return String(TranslationServer.translate("options.keys.err.reserved")).format({"key": key_text(key)})
	var k := slug(category) + "/" + String(action)
	var d := spec(key)
	var old: Dictionary = _values.get(k, {})
	if old.has("pad"):
		d["pad"] = old["pad"]
	_values[k] = d
	return _changed()


## Saves `button` as the action's gamepad button and rebinds the open contexts.
## A saved keyboard key is kept. Returns "" or why it was not saved.
static func set_pad(category: String, action: StringName, button: int) -> String:
	_load()
	if PAD_RESERVED.has(button as JoyButton):
		return String(TranslationServer.translate("options.keys.err.reserved")).format({"key": "button %d" % button})
	var k := slug(category) + "/" + String(action)
	var d: Dictionary = (_values.get(k, {}) as Dictionary).duplicate()
	d["pad"] = button
	_values[k] = d
	return _changed()


## Puts one action back on its default key.
static func reset(category: String, action: StringName) -> String:
	_load()
	_values.erase(slug(category) + "/" + String(action))
	return _changed()


## Puts every action back on its default key.
static func reset_all() -> String:
	_load()
	_values.clear()
	return _changed()


static func _changed() -> String:
	var err := _save()
	for w: WeakRef in _live.duplicate():
		var o: Object = w.get_ref()
		if o == null:
			_live.erase(w)
		else:
			o.call(&"refresh_bindings")
	return err


## Registers a key set (GuideKeys, PlanningInput) so it hears about changes.
static func track(owner: Object) -> void:
	for w: WeakRef in _live.duplicate():
		if w.get_ref() == null:
			_live.erase(w)
	_live.append(weakref(owner))


## "Ctrl+Shift+W" for one key input (GuideKeys.key_text is this; it lives
## here so this script needs nothing from GuideKeys, which needs it).
static func key_text(i: GUIDEInputKey) -> String:
	var s := ""
	if i.control:
		s += "Ctrl+"
	if i.shift:
		s += "Shift+"
	if i.alt:
		s += "Alt+"
	return s + String(SHORT.get(i.key, OS.get_keycode_string(i.key)))


## The key `action` has now in an open key set, the set opened last first; ""
## when no open set has the action or it has no key.
static func key_of(action: StringName) -> String:
	for i in range(_live.size() - 1, -1, -1):
		var o: Object = _live[i].get_ref()
		if o == null:
			continue
		for m: GUIDEActionMapping in (o.get(&"context") as GUIDEMappingContext).mappings:
			if m.action.name != action:
				continue
			for im: GUIDEInputMapping in m.input_mappings:
				if im.input is GUIDEInputKey:
					return key_text(im.input)
	return ""


## `text` with each `{key.<action>}` as the name of that action's key.
static func fill(text: String) -> String:
	var at := text.find("{key.")
	while at >= 0:
		var end := text.find("}", at)
		if end < 0:
			break
		var word := key_of(StringName(text.substr(at + 5, end - at - 5)))
		if word.is_empty():
			word = String(TranslationServer.translate("options.keys.none"))
		text = text.substr(0, at) + word + text.substr(end + 1)
		at = text.find("{key.", at + word.length())
	return text


## The saved form of a key: {key, ctrl, shift, alt}.
static func spec(i: GUIDEInputKey) -> Dictionary:
	return {"key": int(i.key), "ctrl": i.control, "shift": i.shift, "alt": i.alt}


## A key from its saved form. A bare key keeps `extra_ok` (Shift+Space still
## ends the turn); a key with modifiers needs exactly those.
static func from_spec(d: Dictionary, extra_ok: bool = false) -> GUIDEInputKey:
	var i := GUIDEInputKey.new()
	i.key = int(d.get("key", 0)) as Key
	i.control = bool(d.get("ctrl", false))
	i.shift = bool(d.get("shift", false))
	i.alt = bool(d.get("alt", false))
	i.allow_additional_modifiers = extra_ok and not (i.control or i.shift or i.alt)
	return i


## The key a key press stands for (null for a release, an echo or a lone
## modifier), with the modifiers held.
static func from_event(e: InputEventKey) -> GUIDEInputKey:
	if e == null or not e.pressed or e.echo:
		return null
	var k := e.keycode if e.keycode != KEY_NONE else DisplayServer.keyboard_get_keycode_from_physical(e.physical_keycode)
	if k == KEY_NONE or MODIFIERS.has(k):
		return null
	return from_spec({"key": int(k), "ctrl": e.ctrl_pressed, "shift": e.shift_pressed, "alt": e.alt_pressed})


## Whether two keys are the same press.
static func same(a: GUIDEInputKey, b: GUIDEInputKey) -> bool:
	return a != null and b != null and a.key == b.key and a.control == b.control and a.shift == b.shift and a.alt == b.alt


## Rebinds a context's primary keys and gamepad buttons from the saved ones
## (each action's defaults are on its meta `default_key` and `default_pad`)
## and has GUIDE re-read the context when it is enabled. Returns name ->
## {key, pad}: the keyboard key and gamepad button now bound (each present
## only when the action has that slot).
static func refresh_context(context: GUIDEMappingContext, category: String) -> Dictionary:
	var now: Dictionary = {}
	for m: GUIDEActionMapping in context.mappings:
		var a := m.action
		if a == null:
			continue
		var got: Dictionary = {}
		var at := int(a.get_meta(&"primary_index", -1))
		if a.has_meta(&"default_key") and at >= 0 and at < m.input_mappings.size():
			var default: GUIDEInputKey = a.get_meta(&"default_key")
			var k := primary(category, a.name, default)
			m.input_mappings[at].input = k
			got["key"] = k
		var pat := int(a.get_meta(&"pad_index", -1))
		if a.has_meta(&"default_pad") and pat >= 0 and pat < m.input_mappings.size():
			var pad_default: GUIDEInputJoyButton = a.get_meta(&"default_pad")
			var p := primary_pad(category, a.name, pad_default)
			m.input_mappings[pat].input = p
			got["pad"] = p
		if not got.is_empty():
			now[a.name] = got
	var tree := Engine.get_main_loop() as SceneTree
	# Untyped: the GUIDE autoload's script has the context methods.
	var guide: Variant = tree.root.get_node_or_null(^"GUIDE") if tree != null else null
	if guide != null and guide.is_mapping_context_enabled(context):
		# Enabling again re-reads the inputs; keep the context's priority.
		var pri: int = int((guide.get(&"_active_contexts") as Dictionary).get(context, [0])[0])
		guide.enable_mapping_context(context, false, pri)
	return now


## Points a just-built action at its primary key: notes the default and its
## place in the mapping, so `refresh_context` can swap it later.
static func mark_primary(a: GUIDEAction, default: GUIDEInputKey, index: int) -> void:
	a.set_meta(&"default_key", default)
	a.set_meta(&"primary_index", index)


## Makes `input` the action's gamepad slot when it is the action's first joy
## button (sw-ll4.31; GuideKeys and PlanningInput both bind through here):
## notes the default and its place in the mapping, and returns the button the
## mapping starts with, the saved one when there is one. Other inputs (stick
## axes, further buttons) and a second joy button are returned as they are.
static func bind_pad(category: String, a: GUIDEAction, input: GUIDEInput, index: int) -> GUIDEInput:
	if not input is GUIDEInputJoyButton or a.has_meta(&"default_pad"):
		return input
	var default := input as GUIDEInputJoyButton
	a.set_meta(&"default_pad", default)
	a.set_meta(&"pad_index", index)
	return primary_pad(category, a.name, default)
