class_name UiPanel
extends VBoxContainer
## Panel content as data (sw-ijp.4). A panel spec (`res://data/ui/panels/
## <id>.json`) lists sections; a read-only view model (a Dictionary the
## caller builds from the game's own answers) fills them. The panel never
## reads game state and never changes it: a control only emits
## `action_invoked` with the spec's action id and the arguments it bound from
## the model, and the screen decides what that does. No logic in the spec: it
## binds model keys (dotted paths) to a small set of widgets (GDD 04, R4Q20).
##
## A player's own `user://ui_panels/<id>.json` replaces a shipped spec when it
## is valid, as with themes and layouts.
##
## Sections ("kind"):
##   label   bind (a model key) or text, style or style_bind (a key holding
##           it), wrap, clip (one line, cut with …), fill (takes the room left
##           in a row), linked (defined terms show their meaning)
##   lines   bind (a list of {text, tone}), styles (tone -> style), default_style, wrap
##   button  bind or text, style or style_bind, action (an id), args (keys), on (a key: it is
##           a toggle in that state), hover (an action told when the pointer or
##           the keyboard is on it, with true or false added), wrap, clip, fill
##   check   bind or text, on (a key), action, args; its new state is added
##   pick    bind (a list of {text, value}), value (a key), action, args; the
##           value picked is added
##   chips   bind (a list of UiChip dicts), action, args (keys of a chip)
##   icon    bind (a template id), size (px)
##   list    bind (a list), each (sections, run once per item with the item as the model)
##   row     sections (laid out side by side)
##   section id, bind or text (its heading), note (a key), folded (at first),
##           sections: folds to its heading, and stays as the player left it
##   bar, meter, progress  bind (a dict UiBars draws)
##   kv      bind (a {key, values: [{text, tone}]} dict), styles (tone -> style),
##           key_style: a dim key followed by values side by side
## Every section also takes "show" (a key: drawn only when it is truthy), and
## what can be pointed at "tip" (a key) or "tip_text". What can be used takes
## "disabled" (a key: true, or the reason as text, which its tooltip then
## says) and "inspect" (it only looks at things: it still works while the
## panel is locked). A `text` may be a key of locales/en.csv.
## The top level is {"gap", "min_width", "sections"}.

signal action_invoked(action: String, args: Array)

const SHIPPED_DIR := "res://data/ui/panels"
## Where the shipped specs are read from (a test points it elsewhere).
static var shipped_dir: String = SHIPPED_DIR
const TOP_KEYS: Array[String] = ["id", "gap", "min_width", "sections"]
## What each kind may say, besides "kind" and "show".
const KEYS: Dictionary = {
	"label": ["bind", "text", "style", "style_bind", "tip", "tip_text", "wrap", "clip", "fill", "linked"],
	"lines": ["bind", "styles", "default_style", "wrap"],
	"button": ["bind", "text", "style", "style_bind", "tip", "tip_text", "disabled", "inspect", "on", "action", "args", "hover", "wrap", "clip", "fill"],
	"check": ["bind", "text", "tip", "tip_text", "disabled", "inspect", "on", "action", "args"],
	"pick": ["bind", "value", "tip", "tip_text", "disabled", "inspect", "action", "args", "fill"],
	"chips": ["bind", "disabled", "inspect", "action", "args", "more", "more_args"],
	"icon": ["bind", "size"],
	"list": ["bind", "each"],
	"row": ["sections"],
	"section": ["id", "bind", "text", "note", "folded", "sections"],
	"bar": ["bind"],
	"meter": ["bind"],
	"progress": ["bind"],
	"kv": ["bind", "styles", "key_style"],
}
## What a kind cannot do without.
const NEEDS: Dictionary = {
	"lines": ["bind"], "button": ["action"], "check": ["on", "action"], "pick": ["bind", "action"], "chips": ["bind"],
	"icon": ["bind"], "list": ["bind", "each"], "row": ["sections"], "section": ["id", "sections"], "bar": ["bind"],
	"meter": ["bind"], "progress": ["bind"], "kv": ["bind"],
}
## A control the map (or another panel) is pointing at.
const LIT := Color(1.25, 1.2, 0.9)

static var user_dir: String = "user://ui_panels"
static var _cache: Dictionary = {}

## Defined terms for "linked" labels.
var glossary: Glossary
## While this is set, everything that gives an order is disabled and says it
## ("Available in Planning"); what only looks still works. Takes effect with
## the next show_model.
var locked_reason: String = ""
## Whether what the player folds stays so in the next session (the setting
## `folded_sections`).
var remember: bool = false

var _spec: Dictionary = {}
var _model: Dictionary = {}
var _lock: String = ""
## Section -> folded, as the player left it.
var _folds: Dictionary = {}
## The [action, args] of the control the map points at ([] for none), and of
## the one the pointer is on here.
var _lit: Array = []
var _hovering: Array = []


## The spec `id`, or {} (with an error pushed) if it is missing or invalid.
static func spec(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var out := {}
	for dir: String in [user_dir, shipped_dir]:
		var path := "%s/%s.json" % [dir, id]
		if not out.is_empty() or not FileAccess.file_exists(path):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		var errors := validate(data)
		if errors.is_empty():
			out = data
			out["id"] = id
		elif dir == shipped_dir:
			push_error("UiPanel: %s is not used: %s" % [path, "; ".join(errors)])
		else:
			push_warning("UiPanel: %s is not used: %s" % [path, "; ".join(errors)])
	if out.is_empty() and not FileAccess.file_exists("%s/%s.json" % [shipped_dir, id]):
		push_error("UiPanel: no panel spec '%s'" % id)
	_cache[id] = out
	return out


## Reads the specs again when next asked (one was added or changed). Not called
## "reload": on a script class that is GDScript's own.
static func forget() -> void:
	_cache = {}


## Reads spec `id` again when next asked, the others staying as they are (live
## UI editing, UiLive: a spec that does not parse keeps its last good version).
static func forget_one(id: String) -> void:
	_cache.erase(id)


## The file spec `id` is read from: the player's own when there is one.
static func file_of(id: String) -> String:
	var mine := "%s/%s.json" % [user_dir, id]
	return mine if FileAccess.file_exists(mine) else "%s/%s.json" % [shipped_dir, id]


## The id of the spec shown ("" for none).
func spec_id() -> String:
	return str(_spec.get("id", ""))


## What is wrong with a spec ([] if nothing).
static func validate(data: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if not data is Dictionary or not (data as Dictionary).get("sections") is Array:
		out.append("a panel needs a \"sections\" list")
		return out
	for k: String in data:
		if not k in TOP_KEYS:
			out.append("a panel has no key '%s'" % k)
	_check(data["sections"], out, "sections")
	return out


static func _check(sections: Array, out: PackedStringArray, where: String) -> void:
	for i in sections.size():
		var s: Variant = sections[i]
		var at := "%s[%d]" % [where, i]
		if not s is Dictionary:
			out.append("%s must be an object" % at)
			continue
		var kind := str(s.get("kind", ""))
		if not KEYS.has(kind):
			out.append("%s: unknown kind '%s'" % [at, kind])
			continue
		for k: String in s:
			if k != "kind" and k != "show" and not k in KEYS[kind]:
				out.append("%s: '%s' has no key '%s'" % [at, kind, k])
		for k: String in NEEDS.get(kind, []):
			if k in ["each", "sections"]:
				if s.get(k) is Array:
					_check(s[k], out, "%s.%s" % [at, k])
				else:
					out.append("%s: a %s needs a list '%s'" % [at, kind, k])
			elif str(s.get(k, "")).is_empty():
				out.append("%s: a %s needs '%s'" % [at, kind, k])


## Every section of a spec, those inside others included.
static func sections_of(data: Dictionary) -> Array:
	var out := []
	for s: Dictionary in data.get("sections", []) + data.get("each", []):
		out.append(s)
		out.append_array(sections_of(s))
	return out


## A panel for the spec `id` filled from `model`.
static func build(id: String, model: Dictionary) -> UiPanel:
	var p := UiPanel.new()
	p.show_model(spec(id), model)
	return p


## Shows `model` as `spec_data` says, keeping every control that still does the
## same (_meet); nothing is done while neither
## changed. The keyboard stays on the control that does the same as before.
## A model is a new Dictionary each time: the panel keeps it to compare.
func show_model(spec_data: Dictionary, model: Dictionary) -> void:
	if is_same(spec_data, _spec) and locked_reason == _lock and model == _model:
		return
	var same_spec := is_same(spec_data, _spec)
	_spec = spec_data
	_model = model
	_lock = locked_reason
	var focus := _focused()
	_light(false)
	if spec_data.is_empty() or not same_spec:
		for c in get_children():
			_drop(c)
	if spec_data.is_empty():
		return
	if spec_data.has("gap"):
		theme_type_variation = StringName(str(spec_data["gap"]))
	if spec_data.has("min_width"):
		custom_minimum_size = Vector2(float(spec_data["min_width"]), 0)
	var made := VBoxContainer.new()
	_fill(made, spec_data["sections"], model)
	_meet(self, made)
	made.free()
	_light(true)
	if not focus.is_empty():
		var c := control_for(focus[0], focus[1])
		if c != null and not c.has_focus():
			c.grab_focus(focus[2])


# --- keeping what stays the same ------------------------------------------------

## What a kept control takes from the one made for the new model.
const TAKES: Array[StringName] = [&"theme_type_variation", &"tooltip_text", &"mouse_filter", &"size_flags_horizontal",
	&"size_flags_vertical", &"custom_minimum_size"]
const TAKES_TEXT: Array[StringName] = [&"text", &"autowrap_mode", &"clip_text", &"text_overrun_behavior"]


## Makes `have` show what `want` holds. A control that does the same as before
## stays and only takes the new words, so a panel whose numbers change many times
## a second can still be pressed, folded and pointed at. Any other is replaced.
func _meet(have: Container, want: Container) -> void:
	var fresh := want.get_children()
	for i in fresh.size():
		var now: Node = fresh[i]
		var old: Node = have.get_child(i) if i < have.get_child_count() else null
		if old != null and _stays(old, now):
			_take_from(old, now)
			continue
		want.remove_child(now)
		have.add_child(now)
		have.move_child(now, i)
		if old != null:
			_drop(old)
	while have.get_child_count() > fresh.size():
		_drop(have.get_child(have.get_child_count() - 1))


static func _stays(old: Node, now: Node) -> bool:
	if old.get_class() != now.get_class() or old.get_script() != now.get_script():
		return false
	if old is UiFold:
		return (old as UiFold).head().get_meta(&"args") == (now as UiFold).head().get_meta(&"args")
	if old.get_script() != null:
		return false
	if old is BaseButton:
		var a := old as BaseButton
		var b := now as BaseButton
		# Its connections hold these, so a control where one changed is another.
		for m: StringName in [&"action", &"args", &"hover"]:
			if a.get_meta(m, false) != b.get_meta(m, false):
				return false
		return a.disabled == b.disabled and a.toggle_mode == b.toggle_mode and a.button_pressed == b.button_pressed \
				and (not a is OptionButton or _same_choices(a as OptionButton, b as OptionButton))
	# A bar sizes itself once it is shown (UiBars): only rows made here are gone into.
	return old.get_class() == "Label" or (old.has_meta(&"row") and now.has_meta(&"row"))


static func _same_choices(a: OptionButton, b: OptionButton) -> bool:
	if a.item_count != b.item_count or a.selected != b.selected:
		return false
	for i in a.item_count:
		if a.get_item_text(i) != b.get_item_text(i) or a.get_item_metadata(i) != b.get_item_metadata(i):
			return false
	return true


func _take_from(old: Node, now: Node) -> void:
	if old is UiFold:
		(old as UiFold).take(now as UiFold)
		_meet((old as UiFold).body, (now as UiFold).body)
		return
	_copy(old, now, TAKES)
	if old is Container:
		_meet(old as Container, now as Container)
	elif not old is OptionButton:
		_copy(old, now, TAKES_TEXT)


## Only what differs: setting a size or a text lays the panel out again.
static func _copy(old: Node, now: Node, keys: Array[StringName]) -> void:
	for k in keys:
		if old.get(k) != now.get(k):
			old.set(k, now.get(k))


func _drop(c: Node) -> void:
	if not _hovering.is_empty():
		for b: Node in [c] + c.find_children("*", "BaseButton", true, false):
			if b.get_meta(&"hover", []) == _hovering:
				_hover(false, _hovering[0], _hovering[1])
				break
	c.get_parent().remove_child(c)
	c.queue_free()


## The first control that does `action` (with these args, unless none are
## given), or null.
func control_for(action: String, args: Variant = null) -> Control:
	for c: Control in controls():
		if str(c.get_meta(&"action")) == action and (args == null or c.get_meta(&"args") == args):
			return c
	return null


## Every control here that does something, in reading order.
func controls() -> Array[Control]:
	var out: Array[Control] = []
	for c: Node in find_children("*", "BaseButton", true, false):
		if c.has_meta(&"action"):
			out.append(c)
	return out


## Lights the control that does `action` with `args`: what the pointer is on
## elsewhere (a site on the map) shows here too. No action clears it.
func point_at(action: String = "", args: Array = []) -> void:
	_light(false)
	_lit = [] if action.is_empty() else [action, args]
	_light(true)


## Whether that control is lit so.
func is_lit(action: String, args: Array) -> bool:
	return _lit == [action, args] and control_for(action, args) != null


func _light(on: bool) -> void:
	if _lit.is_empty():
		return
	var c := control_for(_lit[0], _lit[1])
	if c != null:
		c.modulate = LIT if on else Color.WHITE


## [action, args, whether its ring is hidden] of the control here that has the
## keyboard; [] for none.
func _focused() -> Array:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f == null or not is_ancestor_of(f) or not f.has_meta(&"action"):
		return []
	return [f.get_meta(&"action"), f.get_meta(&"args"), not f.has_focus(true)]


func _fill(into: Container, sections: Array, model: Dictionary) -> void:
	for s: Dictionary in sections:
		if s.has("show") and not _truthy(lookup(model, str(s["show"]))):
			continue
		match str(s["kind"]):
			"list":
				for item: Variant in _list(lookup(model, str(s["bind"]))):
					_fill(into, s["each"], item if item is Dictionary else {"value": item})
			"lines":
				var styles: Dictionary = s.get("styles", {})
				for line: Variant in _list(lookup(model, str(s["bind"]))):
					var d: Dictionary = line if line is Dictionary else {"text": str(line)}
					into.add_child(UiTheme.label(str(d.get("text", "")),
						str(styles.get(str(d.get("tone", "")), s.get("default_style", ""))), bool(s.get("wrap", true))))
			_:
				var c := _control(s, model, into is HBoxContainer)
				if c != null:
					into.add_child(c)


func _control(s: Dictionary, model: Dictionary, in_row: bool) -> Control:
	var bound: Variant = lookup(model, str(s["bind"])) if s.has("bind") else null
	match str(s["kind"]):
		"label":
			return _label(s, model, in_row)
		"button":
			return _button(s, model, in_row)
		"check":
			return _check_box(s, model)
		"pick":
			return _pick(s, model, _list(bound))
		"chips":
			return _chips(s, _list(bound))
		"icon":
			return UiIcon.make(_str(bound), float(s.get("size", 20.0)), str(model.get("name", "")))
		"row":
			var row := HBoxContainer.new()
			row.set_meta(&"row", true)
			_fill(row, s["sections"], model)
			return row
		"section":
			return _section(s, model)
		"kv":
			return _kv(s, bound) if bound is Dictionary else null
		"bar":
			return UiBars.stat(bound) if bound is Dictionary else null
		"meter":
			return UiBars.meter(bound) if bound is Dictionary else null
		"progress":
			return UiBars.progress(bound) if bound is Dictionary else null
	return null


func _label(s: Dictionary, model: Dictionary, in_row: bool) -> Control:
	var words := _words(s, model)
	var style := _style(s, model)
	if bool(s.get("linked", false)):
		var g := GlossaryLabel.new()
		g.glossary = glossary
		g.theme_type_variation = style
		g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if in_row:
			g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		g.tooltip_text = _tip(s, model)
		g.set_linked(words)
		return g
	# Wrap by default so a long line never widens the column it sits
	# in (GDD 08 §8.2, sw-nlv4.2); a label in a row keeps one line.
	var clip := bool(s.get("clip", false))
	var l := UiTheme.label(words, style, bool(s.get("wrap", not in_row)) and not clip)
	var tip := _tip(s, model)
	if clip:
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tip = words if tip.is_empty() else tip
	if in_row:
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if bool(s.get("fill", false)):
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not tip.is_empty():
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.tooltip_text = tip
	return l


func _button(s: Dictionary, model: Dictionary, in_row: bool) -> Button:
	var b := UiTheme.button(_words(s, model), _style(s, model))
	if bool(s.get("clip", false)):
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = b.text
	elif bool(s.get("wrap", not in_row)):
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if bool(s.get("fill", false)):
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if s.has("on"):
		b.toggle_mode = true
		b.button_pressed = _truthy(lookup(model, str(s["on"])))
	_arm(b, s, model)
	if s.has("hover"):
		var at := [str(s["hover"]), b.get_meta(&"args")]
		b.set_meta(&"hover", at)
		b.mouse_entered.connect(func() -> void: _hover(true, at[0], at[1]))
		b.mouse_exited.connect(func() -> void: _hover(false, at[0], at[1]))
		b.focus_entered.connect(func() -> void:
			if b.has_focus(true):
				_hover(true, at[0], at[1]))
		b.focus_exited.connect(func() -> void: _hover(false, at[0], at[1]))
	return b


func _check_box(s: Dictionary, model: Dictionary) -> CheckBox:
	var c := CheckBox.new()
	c.text = _words(s, model)
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var on := _truthy(lookup(model, str(s["on"])))
	c.button_pressed = on
	_arm(c, s, model, false)
	c.toggled.connect(func(now: bool) -> void:
		c.set_pressed_no_signal.call_deferred(on)
		_invoke(c, [now]))
	return c


func _pick(s: Dictionary, model: Dictionary, choices: Array) -> OptionButton:
	var o := OptionButton.new()
	o.fit_to_longest_item = false
	o.clip_text = true
	var value: Variant = lookup(model, str(s.get("value", "")))
	var chosen := -1
	for i in choices.size():
		o.add_item(str(choices[i].get("text", "")))
		o.set_item_metadata(i, choices[i].get("value"))
		if choices[i].get("value") == value:
			chosen = i
	o.select(chosen)
	if bool(s.get("fill", false)):
		o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_arm(o, s, model, false)
	o.item_selected.connect(func(i: int) -> void:
		o.select.call_deferred(chosen)
		_invoke(o, [o.get_item_metadata(i)]))
	return o


func _chips(s: Dictionary, items: Array) -> Control:
	var flow := HFlowContainer.new()
	flow.theme_type_variation = &"CardGap"
	flow.set_meta(&"row", true)
	for d: Dictionary in items:
		var c := UiChip.make(d)
		# The right-click line goes before the action's reasons, so a refusal
		# ("Available in Planning") stays the last line of the tip.
		if s.has("more"):
			_more(c, s, d)
		if s.has("action"):
			var tip := c.tooltip_text
			_arm(c, s, d)
			if c.tooltip_text != tip and not tip.is_empty():
				c.tooltip_text = "%s\n%s" % [tip, c.tooltip_text]
		elif c.toggle_mode:
			_hold(c)
		flow.add_child(c)
	return flow


## A chip's second action (sw-iqz6.2): a right click opens what "more" names,
## with "more_args" looked up in the chip's model. It works on a disabled chip
## too (a squad that cannot be moved can still be looked at), and the panel's
## lock never stops it: it only shows.
func _more(c: BaseButton, s: Dictionary, d: Dictionary) -> void:
	var args := []
	for k: Variant in s.get("more_args", []):
		args.append(lookup(d, str(k)))
	c.set_meta(&"more", str(s["more"]))
	c.set_meta(&"more_args", args)
	var line := Words.say("panel.chip.more")
	c.tooltip_text = line if c.tooltip_text.is_empty() else "%s
%s" % [c.tooltip_text, line]
	c.gui_input.connect(func(e: InputEvent) -> void:
		var m := e as InputEventMouseButton
		if m != null and m.pressed and m.button_index == MOUSE_BUTTON_RIGHT:
			c.accept_event()
			action_invoked.emit(str(s["more"]), args))


func _section(s: Dictionary, model: Dictionary) -> UiFold:
	var key := "%s.%s" % [_spec.get("id", ""), s["id"]]
	var kept: Dictionary = GameSettings.value("folded_sections") if remember else {}
	var f := UiFold.make(_words(s, model), _str(lookup(model, str(s.get("note", "")))),
		bool(_folds.get(key, kept.get(key, s.get("folded", false)))))
	f.head().set_meta(&"action", "fold")
	f.head().set_meta(&"args", [key])
	f.folded.connect(func(on: bool) -> void:
		_folds[key] = on
		if remember:
			var all: Dictionary = (GameSettings.value("folded_sections") as Dictionary).duplicate()
			all[key] = on
			GameSettings.set_value("folded_sections", all))
	_fill(f.body, s["sections"], model)
	return f


func _kv(s: Dictionary, d: Dictionary) -> HBoxContainer:
	var styles: Dictionary = s.get("styles", {})
	var row := HBoxContainer.new()
	row.set_meta(&"row", true)
	row.add_child(UiTheme.label(str(d.get("key", "")), str(s.get("key_style", ""))))
	for v: Dictionary in d.get("values", []):
		row.add_child(UiTheme.label(str(v.get("text", "")), str(styles.get(str(v.get("tone", "")), ""))))
	return row


## Gives a control its tooltip and its action, and disables it (its tooltip
## then says why) when the model or the panel's lock says so. `press`: it
## acts when pressed (a check box and a dropdown add what was chosen).
func _arm(b: BaseButton, s: Dictionary, model: Dictionary, press: bool = true) -> void:
	var tip := _tip(s, model)
	var why: Variant = lookup(model, str(s["disabled"])) if s.has("disabled") else null
	b.disabled = _truthy(why)
	if why is String and b.disabled:
		tip = why
	if not locked_reason.is_empty() and not bool(s.get("inspect", false)):
		b.disabled = true
		tip = locked_reason
	if not tip.is_empty():
		b.tooltip_text = tip
	var args := []
	for k: Variant in s.get("args", []):
		args.append(lookup(model, str(k)))
	b.set_meta(&"action", str(s["action"]))
	b.set_meta(&"args", args)
	if b.toggle_mode and press:
		_hold(b)
	if not b.disabled and press:
		b.pressed.connect(func() -> void: _invoke(b))


## A toggle shows what the model says, not that it was pressed: a refused
## order changes nothing, so nothing would build the panel again.
static func _hold(b: BaseButton) -> void:
	var on := b.button_pressed
	b.pressed.connect(func() -> void: b.set_pressed_no_signal.call_deferred(on))


func _invoke(b: BaseButton, chosen: Array = []) -> void:
	action_invoked.emit(str(b.get_meta(&"action")), (b.get_meta(&"args") as Array) + chosen)


func _hover(on: bool, action: String, args: Array) -> void:
	if not on and _hovering != [action, args]:
		return
	_hovering = [action, args] if on else []
	action_invoked.emit(action, args + [on])


## A section's words: what its "bind" names in the model, else its "text" (a
## key of locales/en.csv, or the words themselves).
static func _words(s: Dictionary, model: Dictionary) -> String:
	return _str(lookup(model, str(s["bind"]))) if s.has("bind") else _tr(str(s.get("text", "")))


static func _style(s: Dictionary, model: Dictionary) -> String:
	return _str(lookup(model, str(s["style_bind"]))) if s.has("style_bind") else str(s.get("style", ""))


static func _tip(s: Dictionary, model: Dictionary) -> String:
	return _str(lookup(model, str(s["tip"]))) if s.has("tip") else _tr(str(s.get("tip_text", "")))


static func _tr(words: String) -> String:
	return "" if words.is_empty() else KeyBindings.fill(String(TranslationServer.translate(words)))


## The value at a dotted path in `model` (null if absent).
static func lookup(model: Dictionary, path: String) -> Variant:
	var cur: Variant = model
	for part in path.split("."):
		if cur is Dictionary and (cur as Dictionary).has(part):
			cur = cur[part]
		else:
			return null
	return cur


static func _str(v: Variant) -> String:
	return "" if v == null else str(v)


static func _list(v: Variant) -> Array:
	if v is Array:
		return v
	return Array(v) if v is PackedStringArray else []


static func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is Array or v is Dictionary or v is String:
		return not v.is_empty()
	return bool(v)
