class_name OptionsScreen
extends UiWindow
## The options screen (sw-ll4.19; display part of sw-ll4.10; tabs, help line
## and the display revert prompt sw-nlv4.8, GDD 08 §8.5). An overlay any
## screen can open over itself (`open_over`; Esc closes it). Settings are
## grouped in tabs (Gameplay, Controls, Display, Sound, Interface, Accessibility;
## Language joins when there is a second language). A fixed help line under
## the tab says what the pointed-at or focused setting does.
##
## Safe settings apply at once and are saved (GameSettings). Window mode,
## window size and UI scale apply too, then ask "Keep these settings?": the
## answer defaults to Revert, which happens by itself when the countdown
## (a setting; it can be off) runs out, or when the screen closes unanswered.
## It has no scene of its own; to see it alone, run the options mock
## (src/presentation/mocks/options_mock.gd), which opens it over the menu.

signal setting_changed(key: String)

## The tabs in order, the most used first. A tab with nothing in it is left
## out (Language, while English is the only language).
const TABS: Array[String] = ["gameplay", "controls", "display", "sound", "interface", "accessibility"]
const WIDTH: float = 560.0
const LABEL_WIDTH: float = 240.0
## Every tab is at least this tall (the Controls list scrolls in it).
const MIN_PAGE_HEIGHT: float = 300.0

var _tabs: TabBar
var _pages: Array[Control] = []
var _help: UiHelpLine
## Holds the help line and the "Keep these settings?" prompt in one place.
var _foot: MarginContainer
var _ask: HBoxContainer
var _ask_text: UiHelpLine
var _keep: Button
var _revert: Button
var _tick: Timer
var _mode: OptionButton
var _size: OptionButton
var _scale: OptionButton
## The key rows on the Controls tab.
var keys: KeyRebindList
var _sizes: Array[Vector2i] = []
## What a risky change replaced, by setting key, while "Keep these
## settings?" waits for an answer (empty when nothing waits).
var _pending: Dictionary = {}
## Seconds left before the pending change reverts; 0 while untimed.
var _left: int = 0
## The help line's text for each setting control.
var _help_of: Dictionary = {}


## Opens the options over `parent` (a full-rect Control or the scene root).
static func open_over(parent: Node) -> OptionsScreen:
	var o := OptionsScreen.new()
	o.id = &"options"
	UiRoot.of(parent).open(o)
	return o


func _ready() -> void:
	UiTheme.ensure(get_window())
	var col := dialog(WIDTH)
	pin_above(UiTheme.label(tr("options.title"), "TitleLabel"))
	_tabs = TabBar.new()
	_tabs.name = "Tabs"
	_tabs.clip_tabs = false
	pin_above(_tabs)
	for tab: String in TABS:
		var page := _page(tab)
		if page.get_child_count() == 0:
			page.free()
			continue
		page.name = tab.capitalize().replace(" ", "")
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(page)
		_pages.append(page)
		_tabs.add_tab(tr("options.tab." + tab))
	_tabs.tab_changed.connect(show_tab)
	var foot := VBoxContainer.new()
	foot.name = "Footer"
	pin_below(foot)
	foot.add_child(HSeparator.new())
	_foot = MarginContainer.new()
	foot.add_child(_foot)
	_help = UiHelpLine.new()
	_help.name = "Help"
	_help.theme_type_variation = &"SoftLabel"
	_help.custom_minimum_size.x = WIDTH - 60.0
	_foot.add_child(_help)
	_build_ask(_foot)
	_help.reserve(_said())
	for c: Control in [_help, _ask]:
		c.minimum_size_changed.connect(_steady_foot)
	_steady_foot()
	add_action(tr("options.close"), close_screen, "Close")
	_tick = Timer.new()
	_tick.wait_time = 1.0
	_tick.timeout.connect(tick)
	add_child(_tick)
	# Every tab is as tall as the tallest settings tab, so the tab bar and
	# the buttons stay put while switching (the Controls list scrolls).
	var tallest := MIN_PAGE_HEIGHT
	for page in _pages:
		if page.name != "Controls":
			tallest = maxf(tallest, page.get_combined_minimum_size().y)
	for page in _pages:
		if page.name != "Controls":
			page.custom_minimum_size.y = tallest
	body_max_height = tallest
	show_tab(0)
	_sync()


## Every text the help line may say.
func _said() -> PackedStringArray:
	var out := PackedStringArray(_help_of.values())
	out.append_array([tr("options.help.default"), tr("options.controls.note"), tr("options.said.fullscreen")])
	if keys != null:
		out.append_array(keys.hints())
	return out


## The foot is as tall as the taller of what it can hold, the prompt or the
## help line, so the dialog keeps its size when one takes the other's place.
func _steady_foot() -> void:
	_foot.custom_minimum_size.y = maxf(_help.get_combined_minimum_size().y, _ask.get_combined_minimum_size().y)


## Shows tab `i` (an index into the tab bar).
func show_tab(i: int) -> void:
	for p in _pages.size():
		_pages[p].visible = p == i
	if _tabs.current_tab != i:
		_tabs.current_tab = i
	_say("")


## The page of settings for one tab; empty when the tab has nothing yet.
func _page(tab: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.theme_type_variation = &"FormGap"
	var add := func(row: String, control: Control) -> void: page.add_child(_row(tr("options.row." + row), control, row))
	match tab:
		"gameplay":
			add.call("turn", _pick("Turn", "turn_seconds", GameSettings.TURN_SECONDS, _seconds.bind("options.turn.instant")))
			add.call("arena_speed", _pick("ArenaSpeed", "arena_speed", GameSettings.ARENA_SPEEDS, _arena_speed_name))
			add.call("arena_callouts", _pick("ArenaCallouts", "arena_callouts", GameSettings.CALLOUTS,
				func(d: String) -> String: return tr(GameSettings.CALLOUT_NAMES[d])))
			add.call("follow_moves", _toggle("FollowMoves", "follow_moves"))
			add.call("alerts", _pick("AlertSeconds", "alert_seconds", GameSettings.ALERT_SECONDS, _seconds.bind("options.alert.until_dismissed")))
			add.call("forecast", _pick("ForecastDetail", "forecast_detail", GameSettings.FORECAST_DETAILS,
				func(d: String) -> String: return tr(GameSettings.FORECAST_DETAIL_NAMES[d])))
			page.add_child(_heading(tr("options.heading.privacy")))
			add.call("telemetry", _toggle("Telemetry", "telemetry_opt_in", "options.telemetry.share"))
		"controls":
			add.call("pan_speed", _pick("PanSpeed", "pan_speed", GameSettings.PAN_SPEEDS, _percent))
			keys = KeyRebindList.new()
			keys.custom_minimum_size.x = WIDTH - 90.0
			keys.hint.connect(_say)
			keys.changed.connect(_fill_help.bind(page))
			page.add_child(keys)
			_fill_help(page)
		"display":
			_mode = _choice("Mode", GameSettings.MODES.map(func(m: String) -> String: return tr(GameSettings.MODE_NAMES[m])),
				GameSettings.MODES.find(str(GameSettings.value("window_mode"))),
				func(i: int) -> void: _risky({"window_mode": GameSettings.MODES[i]}))
			add.call("window_mode", _mode)
			var screen := Vector2i(3840, 2160)
			if DisplayServer.get_name() != "headless":
				screen = DisplayServer.screen_get_size(get_window().current_screen)
			_sizes = GameSettings.sizes_for(screen)
			_size = _choice("Size", _sizes.map(func(z: Vector2i) -> String: return tr("options.size.value").format({"w": z.x, "h": z.y})),
				-1, func(i: int) -> void: _risky({"width": _sizes[i].x, "height": _sizes[i].y}))
			add.call("window_size", _size)
			add.call("vsync", _toggle("VSync", "vsync"))
			add.call("frame_limit", _pick("MaxFps", "max_fps", GameSettings.MAX_FPS, func(f: int) -> String:
				return tr("options.fps.unlimited") if f <= 0 else tr("options.fps.value").format({"fps": f})))
			_scale = _choice("Scale", GameSettings.UI_SCALES.map(_percent), -1,
				func(i: int) -> void: _risky({"ui_scale": GameSettings.UI_SCALES[i]}))
			add.call("ui_scale", _scale)
		"sound":
			add.call("volume", _level("Volume", "volume", "effects"))
			for group: String in SoundTable.groups():
				add.call("volume_" + group, _level(("volume_" + group).to_pascal_case(), String(SoundTable.groups()[group]["setting"]), group))
			add.call("background_sound", _toggle("BackgroundSound", "background_sound"))
		"interface":
			add.call("theme", _pick("Theme", "ui_theme", Array(UiTheme.ids()), func(t: String) -> String: return str(UiTheme.profile(t)["name"])))
			var folder := Button.new()
			folder.name = "ThemesFolder"
			folder.text = tr("options.themes.open")
			folder.tooltip_text = ProjectSettings.globalize_path(UiTheme.USER_DIR)
			folder.pressed.connect(open_themes_folder)
			add.call("own_themes", folder)
			add.call("tooltip_delay", _pick("TooltipDelay", "tooltip_delay", GameSettings.TOOLTIP_DELAYS, func(d: float) -> String:
				return tr("options.delay.none") if d <= 0.0 else tr("options.ms").format({"n": roundi(d * 1000.0)})))
		"accessibility":
			add.call("team_colours", _pick("TeamPalette", "team_palette", Array(TeamPalette.ids()),
				func(p: String) -> String: return str(TeamPalette.preset(p)["name"])))
			add.call("reduced_motion", _toggle("ReducedMotion", "reduced_motion"))
			add.call("revert", _pick("RevertSeconds", "display_revert_seconds", GameSettings.REVERT_SECONDS, _seconds.bind("options.revert.untimed")))
			page.add_child(_heading(tr("options.heading.assists")))
			add.call("untimed", _toggle("Untimed", "untimed"))
	return page


## "5 seconds", or what no time at all means for the setting.
func _seconds(s: float, none: String) -> String:
	return tr(none) if s <= 0.0 else tr("options.seconds").format({"n": int(s)})


func _arena_speed_name(x: float) -> String:
	return tr("options.speed.value").format({"x": str(snappedf(x, 0.01))})


func _percent(v: float) -> String:
	return tr("options.scale.value").format({"percent": roundi(v * 100.0)})


## The pinned "Keep these settings?" prompt (hidden until a risky change).
func _build_ask(foot: Control) -> void:
	_ask = HBoxContainer.new()
	_ask.name = "KeepPrompt"
	_ask.theme_type_variation = &"MenuGap"
	_ask.visible = false
	_ask_text = UiHelpLine.new()
	_ask_text.theme_type_variation = &"AccentLabel"
	_ask_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ask_text.custom_minimum_size.x = 240.0
	_ask.add_child(_ask_text)
	_ask_text.reserve([tr("options.keep.question"), tr("options.keep.countdown").format({"n": 88})])
	_keep = Button.new()
	_keep.name = "Keep"
	_keep.text = tr("options.keep.keep")
	_keep.custom_minimum_size = Vector2(0, 36)
	_keep.pressed.connect(keep)
	_ask.add_child(_keep)
	_revert = Button.new()
	_revert.name = "Revert"
	_revert.text = tr("options.keep.revert")
	_revert.custom_minimum_size = Vector2(0, 36)
	_revert.pressed.connect(revert)
	_ask.add_child(_revert)
	foot.add_child(_ask)


func _change(key: String, v: Variant) -> void:
	var err := GameSettings.set_value(key, v)
	GameSettings.apply(get_window(), key)
	_sync()
	if not err.is_empty():
		_say(err)
	setting_changed.emit(key)


## Applies a window mode, size or UI scale change, then asks to keep it.
func _risky(changes: Dictionary) -> void:
	var err := ""
	for key: String in changes:
		if not _pending.has(key):
			_pending[key] = GameSettings.value(key)
		var e := GameSettings.set_value(key, changes[key])
		if err.is_empty():
			err = e
	GameSettings.apply(get_window())
	_ask_keep()
	_sync()
	if not err.is_empty():
		_say(err)
	for key: String in changes:
		setting_changed.emit(key)


## Whether a display change waits for "Keep these settings?".
func asking() -> bool:
	return not _pending.is_empty()


## Seconds left before the waiting change reverts (0: untimed or none).
func seconds_left() -> int:
	return _left if asking() else 0


func _ask_keep() -> void:
	_left = int(GameSettings.value("display_revert_seconds"))
	_ask.visible = true
	_help.visible = false
	_show_left()
	if _left > 0:
		_tick.start()
	else:
		_tick.stop()
	if is_inside_tree():
		_revert.grab_focus()


func _show_left() -> void:
	_ask_text.say(tr("options.keep.question") if _left <= 0 else tr("options.keep.countdown").format({"n": _left}))


## One second of the countdown; reverts at zero.
func tick() -> void:
	if not asking() or _left <= 0:
		return
	_left -= 1
	if _left <= 0:
		revert()
	else:
		_show_left()


## Keeps the waiting display change.
func keep() -> void:
	_pending.clear()
	_end_ask()


## Puts the display back as it was before the waiting change.
func revert(refocus: bool = true) -> void:
	if not asking():
		return
	var keys := _pending.keys()
	for key: String in keys:
		GameSettings.set_value(key, _pending[key])
	_pending.clear()
	GameSettings.apply(get_window())
	_end_ask(refocus)
	_sync()
	for key: String in keys:
		setting_changed.emit(key)


func _end_ask(refocus: bool = true) -> void:
	_tick.stop()
	_left = 0
	_ask.visible = false
	_help.visible = true
	if refocus and is_inside_tree() and _mode != null:
		_mode.grab_focus()


## Opens the folder for the player's own themes in the system's file browser.
func open_themes_folder() -> void:
	var path := ProjectSettings.globalize_path(UiTheme.USER_DIR)
	DirAccess.make_dir_recursive_absolute(path)
	OS.shell_open(path)


## Shows every control as the saved settings stand; greys out what can't
## be used, with the reason in its tooltip and the help line.
func _sync() -> void:
	var windowed := String(GameSettings.value("window_mode")) == "windowed"
	var now := Vector2i(int(GameSettings.value("width")), int(GameSettings.value("height")))
	_mode.select(maxi(GameSettings.MODES.find(String(GameSettings.value("window_mode"))), 0))
	_size.disabled = not windowed
	_size.tooltip_text = "" if windowed else tr("options.said.fullscreen")
	_help_of[_size] = tr("options.help.window_size") if windowed else tr("options.said.fullscreen")
	var scale := float(GameSettings.value("ui_scale"))
	for i in _sizes.size():
		var fits := GameSettings.scale_fits(scale, _sizes[i])
		_size.set_item_disabled(i, not fits)
		_size.set_item_tooltip(i, "" if fits else _too_small(_sizes[i], scale))
		if _sizes[i] == now:
			_size.select(i)
	var px := _window_px()
	for i in GameSettings.UI_SCALES.size():
		var s := GameSettings.UI_SCALES[i]
		var fits := GameSettings.scale_fits(s, px)
		_scale.set_item_disabled(i, not fits)
		_scale.set_item_tooltip(i, "" if fits else _too_small(px, s))
		if is_equal_approx(s, scale):
			_scale.select(i)


## Why a scale and window size don't go together.
func _too_small(px: Vector2i, scale: float) -> String:
	return tr("options.scale.too_small").format({"percent": int(scale * 100), "w": px.x, "h": px.y,
		"min_w": int(GameSettings.MIN_VIEW.x), "min_h": int(GameSettings.MIN_VIEW.y)})


## The window's size in physical pixels as the settings make it: the chosen
## size when windowed, the screen's in fullscreen.
func _window_px() -> Vector2i:
	var chosen := Vector2i(int(GameSettings.value("width")), int(GameSettings.value("height")))
	if String(GameSettings.value("window_mode")) == "windowed" or DisplayServer.get_name() == "headless":
		return chosen
	return DisplayServer.screen_get_size(get_window().current_screen)


## The Controls tab's help under the keys, read again after a key changes
## (the help names the keys bound now).
func _fill_help(page: Control) -> void:
	for c in page.get_children():
		if c.is_in_group(&"controls_help"):
			page.remove_child(c)
			c.queue_free()
	var head := _heading(tr("options.heading.how_controls_work"))
	head.add_to_group(&"controls_help")
	page.add_child(head)
	for part: Array in ControlsHelp.help():
		var h := _heading(str(part[0]))
		h.add_to_group(&"controls_help")
		page.add_child(h)
		var body := UiTheme.label(str(part[1]), "SmallLabel", true)
		body.custom_minimum_size.x = WIDTH - 90.0
		body.add_to_group(&"controls_help")
		page.add_child(body)


## Closing with a display change unanswered reverts it (the default).
func close() -> void:
	revert(false)
	if keys != null:
		keys.cancel()
	super()


func close_screen() -> void:
	close()


## The help line's text now ("" falls back to the focused setting's help,
## then to the general hint).
func help_text() -> String:
	return _help.text


func _say(text: String) -> void:
	if text.is_empty():
		var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
		var on_controls := _tabs != null and _tabs.current_tab >= 0 and _pages[_tabs.current_tab].name == "Controls"
		text = str(_help_of.get(f, tr("options.controls.note") if on_controls else tr("options.help.default")))
	_help.say(text)


func _heading(text: String) -> Label:
	return UiTheme.label(text, "AccentLabel")


## A labelled row; `help` names its help line (options.help.<help>).
func _row(text: String, control: Control, help: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := UiTheme.row_label(text, LABEL_WIDTH)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	var said := tr("options.help." + help)
	_help_of[control] = said
	var held: Control = (control as LevelSlider).slider if control is LevelSlider else control
	_help_of[held] = said
	var tell := func() -> void: _say(str(_help_of.get(control, said)))
	held.focus_entered.connect(tell)
	control.mouse_entered.connect(tell)
	l.mouse_entered.connect(tell)
	control.mouse_exited.connect(_say.bind(""))
	l.mouse_exited.connect(_say.bind(""))
	return row


func _choice(node_name: String, items: Array, selected: int, on_pick: Callable) -> OptionButton:
	var b := OptionButton.new()
	b.name = node_name
	for t: String in items:
		b.add_item(t)
	if selected >= 0:
		b.select(selected)
	b.item_selected.connect(on_pick)
	return b


## A drop-down over the values setting `key` may take; `say` words one value.
func _pick(node_name: String, key: String, values: Array, say: Callable) -> OptionButton:
	var now: Variant = GameSettings.value(key)
	var at := -1
	for i in values.size():
		if values[i] == now or (now is float and is_equal_approx(values[i], now)):
			at = i
			break
	return _choice(node_name, values.map(say), at, func(i: int) -> void: _change(key, values[i]))


## A slider for volume `key`; what `group` sounds like is heard as it is set.
func _level(node_name: String, key: String, group: String) -> LevelSlider:
	var s := LevelSlider.new()
	s.name = node_name
	s.value = float(GameSettings.value(key))
	s.say = _percent
	s.slider.set_meta(UiSounds.CUE, "")  # the sample is its sound
	s.changed.connect(func(v: float) -> void:
		_change(key, v)
		SoundDeck.sample(group))
	return s


## A check box for on/off setting `key`.
func _toggle(node_name: String, key: String, label: String = "options.on") -> CheckBox:
	var b := CheckBox.new()
	b.name = node_name
	b.text = tr(label)
	b.button_pressed = bool(GameSettings.value(key))
	b.toggled.connect(func(on: bool) -> void: _change(key, on))
	return b
