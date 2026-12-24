class_name OptionsScreen
extends UiWindow
## The options screen (sw-ll4.19; display part of sw-ll4.10; tabs, help line
## and the display revert prompt sw-nlv4.8, GDD 08 §8.5). An overlay any
## screen can open over itself (`open_over`; Esc closes it). Settings are
## grouped in tabs (Gameplay, Controls, Display, Interface, Accessibility;
## Language joins when there is a second language). A fixed help line under
## the tab says what the pointed-at or focused setting does.
##
## Safe settings apply at once and are saved (GameSettings). Window mode,
## window size and UI scale apply too, then ask "Keep these settings?": the
## answer defaults to Revert, which happens by itself when the countdown
## (a setting; it can be off) runs out, or when the screen closes unanswered.
## Runs standalone (F6).

signal setting_changed(key: String)

## The tabs in order, the most used first. A tab with nothing in it is left
## out (Language, while English is the only language).
const TABS: Array[String] = ["gameplay", "controls", "display", "interface", "accessibility"]
const WIDTH: float = 560.0
const LABEL_WIDTH: float = 240.0
## Every tab is at least this tall (the Controls list scrolls in it).
const MIN_PAGE_HEIGHT: float = 300.0

var _tabs: TabBar
var _pages: Array[Control] = []
var _help: Label
var _ask: HBoxContainer
var _ask_text: Label
var _keep: Button
var _revert: Button
var _tick: Timer
var _mode: OptionButton
var _size: OptionButton
var _vsync: CheckBox
var _fps: OptionButton
var _scale: OptionButton
var _theme: OptionButton
var _palette: OptionButton
var _turn: OptionButton
var _alert: OptionButton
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
	_help = UiTheme.label("", "SoftLabel", true)
	_help.name = "Help"
	_help.custom_minimum_size = Vector2(WIDTH - 60.0, 46)
	foot.add_child(_help)
	_build_ask(foot)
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
	match tab:
		"gameplay":
			_turn = _choice("Turn", GameSettings.TURN_SECONDS.map(func(s: float) -> String:
				return tr("options.turn.instant") if s <= 0.0 else tr("options.seconds").format({"n": int(s)})),
				GameSettings.TURN_SECONDS.find(_float_in(GameSettings.TURN_SECONDS, "turn_seconds")),
				func(i: int) -> void: _change("turn_seconds", GameSettings.TURN_SECONDS[i]))
			page.add_child(_row(tr("options.row.turn"), _turn, "turn"))
			_alert = _choice("AlertSeconds", GameSettings.ALERT_SECONDS.map(func(a: float) -> String:
				return tr("options.alert.until_dismissed") if a <= 0.0 else tr("options.seconds").format({"n": int(a)})),
				GameSettings.ALERT_SECONDS.find(_float_in(GameSettings.ALERT_SECONDS, "alert_seconds")),
				func(i: int) -> void: _change("alert_seconds", GameSettings.ALERT_SECONDS[i]))
			page.add_child(_row(tr("options.row.alerts"), _alert, "alerts"))
			var detail := _choice("ForecastDetail", GameSettings.FORECAST_DETAILS.map(func(d: String) -> String:
				return tr(GameSettings.FORECAST_DETAIL_NAMES[d])),
				GameSettings.FORECAST_DETAILS.find(str(GameSettings.value("forecast_detail"))),
				func(i: int) -> void: _change("forecast_detail", GameSettings.FORECAST_DETAILS[i]))
			page.add_child(_row(tr("options.row.forecast"), detail, "forecast"))
			page.add_child(_heading(tr("options.heading.privacy")))
			var telem := CheckBox.new()
			telem.name = "Telemetry"
			telem.text = tr("options.telemetry.share")
			telem.button_pressed = bool(GameSettings.value("telemetry_opt_in"))
			telem.toggled.connect(func(on: bool) -> void: _change("telemetry_opt_in", on))
			page.add_child(_row(tr("options.row.telemetry"), telem, "telemetry"))
		"controls":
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
			page.add_child(_row(tr("options.row.window_mode"), _mode, "window_mode"))
			var screen := Vector2i(3840, 2160)
			if DisplayServer.get_name() != "headless":
				screen = DisplayServer.screen_get_size(get_window().current_screen)
			_sizes = GameSettings.sizes_for(screen)
			_size = _choice("Size", _sizes.map(func(s: Vector2i) -> String: return tr("options.size.value").format({"w": s.x, "h": s.y})),
				-1, func(i: int) -> void: _risky({"width": _sizes[i].x, "height": _sizes[i].y}))
			page.add_child(_row(tr("options.row.window_size"), _size, "window_size"))
			_vsync = CheckBox.new()
			_vsync.name = "VSync"
			_vsync.text = tr("options.on")
			_vsync.button_pressed = bool(GameSettings.value("vsync"))
			_vsync.toggled.connect(func(on: bool) -> void: _change("vsync", on))
			page.add_child(_row(tr("options.row.vsync"), _vsync, "vsync"))
			_fps = _choice("MaxFps", GameSettings.MAX_FPS.map(func(f: int) -> String:
				return tr("options.fps.unlimited") if f <= 0 else tr("options.fps.value").format({"fps": f})),
				GameSettings.MAX_FPS.find(int(GameSettings.value("max_fps"))),
				func(i: int) -> void: _change("max_fps", GameSettings.MAX_FPS[i]))
			page.add_child(_row(tr("options.row.frame_limit"), _fps, "frame_limit"))
			_scale = _choice("Scale", GameSettings.UI_SCALES.map(func(s: float) -> String:
				return tr("options.scale.value").format({"percent": int(s * 100)})), -1,
				func(i: int) -> void: _risky({"ui_scale": GameSettings.UI_SCALES[i]}))
			page.add_child(_row(tr("options.row.ui_scale"), _scale, "ui_scale"))
		"interface":
			var theme_ids := UiTheme.ids()
			_theme = _choice("Theme", Array(theme_ids).map(func(t: String) -> String: return str(UiTheme.profile(t)["name"])),
				Array(theme_ids).find(str(GameSettings.value("ui_theme"))),
				func(i: int) -> void: _change("ui_theme", theme_ids[i]))
			page.add_child(_row(tr("options.row.theme"), _theme, "theme"))
			var folder := Button.new()
			folder.name = "ThemesFolder"
			folder.text = tr("options.themes.open")
			folder.tooltip_text = ProjectSettings.globalize_path(UiTheme.USER_DIR)
			folder.pressed.connect(open_themes_folder)
			page.add_child(_row(tr("options.row.own_themes"), folder, "own_themes"))
			var delay := _choice("TooltipDelay", GameSettings.TOOLTIP_DELAYS.map(func(d: float) -> String:
				return tr("options.delay.none") if d <= 0.0 else tr("options.ms").format({"n": roundi(d * 1000.0)})),
				GameSettings.TOOLTIP_DELAYS.find(_float_in(GameSettings.TOOLTIP_DELAYS, "tooltip_delay")),
				func(i: int) -> void: _change("tooltip_delay", GameSettings.TOOLTIP_DELAYS[i]))
			page.add_child(_row(tr("options.row.tooltip_delay"), delay, "tooltip_delay"))
		"accessibility":
			var palette_ids := TeamPalette.ids()
			_palette = _choice("TeamPalette", Array(palette_ids).map(func(p: String) -> String: return str(TeamPalette.preset(p)["name"])),
				Array(palette_ids).find(str(GameSettings.value("team_palette"))),
				func(i: int) -> void: _change("team_palette", palette_ids[i]))
			page.add_child(_row(tr("options.row.team_colours"), _palette, "team_colours"))
			var revert := _choice("RevertSeconds", GameSettings.REVERT_SECONDS.map(func(s: float) -> String:
				return tr("options.revert.untimed") if s <= 0.0 else tr("options.seconds").format({"n": int(s)})),
				GameSettings.REVERT_SECONDS.find(_float_in(GameSettings.REVERT_SECONDS, "display_revert_seconds")),
				func(i: int) -> void: _change("display_revert_seconds", GameSettings.REVERT_SECONDS[i]))
			page.add_child(_row(tr("options.row.revert"), revert, "revert"))
			page.add_child(_heading(tr("options.heading.assists")))
			var untimed := CheckBox.new()
			untimed.name = "Untimed"
			untimed.text = tr("options.untimed.on")
			untimed.button_pressed = bool(GameSettings.value("untimed"))
			untimed.toggled.connect(func(on: bool) -> void: _change("untimed", on))
			page.add_child(_row(tr("options.row.untimed"), untimed, "untimed"))
	return page


## The pinned "Keep these settings?" prompt (hidden until a risky change).
func _build_ask(foot: Control) -> void:
	_ask = HBoxContainer.new()
	_ask.name = "KeepPrompt"
	_ask.theme_type_variation = &"MenuGap"
	_ask.visible = false
	_ask_text = UiTheme.label("", "AccentLabel", true)
	_ask_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ask_text.custom_minimum_size = Vector2(200, 0)
	_ask.add_child(_ask_text)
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
	GameSettings.apply(get_window())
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
	_ask_text.text = tr("options.keep.question") if _left <= 0 else tr("options.keep.countdown").format({"n": _left})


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
	_help.text = text


func _heading(text: String) -> Label:
	return UiTheme.label(text, "AccentLabel")


## A labelled row; `help` names its help line (options.help.<help>).
func _row(text: String, control: Control, help: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	var said := tr("options.help." + help)
	_help_of[control] = said
	var tell := func() -> void: _say(str(_help_of.get(control, said)))
	control.focus_entered.connect(tell)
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


## The listed value equal to a float setting (so `find` matches it).
func _float_in(values: Array[float], key: String) -> float:
	var v := float(GameSettings.value(key))
	for x in values:
		if is_equal_approx(x, v):
			return x
	return v
