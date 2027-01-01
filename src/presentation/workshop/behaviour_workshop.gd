class_name BehaviourWorkshop
extends Control
## The behaviour workshop (sw-tho3.8, U1 B8, GDD 04 §4.9, GDD 05 §5.7): steps
## through one workshop scenario's variant to show why units do what they
## do. Runs standalone (F6, `hx godot run`).
##
## It plays a WorkshopRun recorded with debug frames: ContextView.show_playback
## (with BattleFx) of the whole run, the DebugOverlay (B6) over it, the
## scenario's probes (click one to seek to its tick and inspect its squad),
## and a SquadCard for the clicked squad, read by Inspection from the exact
## state at that frame (WorkshopRun.state_at: the turn's BattleCursor, B7).
## Presentation only: the run and its cursors are the API's; this keeps the
## playback position, the speed and which squad is inspected.
##
## Source, in order: the `scenario_path` export, `--scenario=<id or path>`
## (and `--variant=<name>`) after `--`, else the first file in
## data/sim/workshop. Keys (GUIDE, DefaultKeys.workshop): Space play/pause,
## +/- speed, comma/period a tick back/on, Left/Right a turn, Home the
## start, F5 reload the file; the slider scrubs, the wheel zooms.
##
## Tuning (sw-ln92.2): the side tabs edit a WorkshopDraft of the variant
## shown. Every edit makes a new run, shown at the same moment; the battle on
## screen is never changed. The draft saves as a variant of the scenario or,
## as a separate step with its diff, into the package. A second view plays
## another variant beside it on one clock.

## A frame was shown (after a seek or while playing): its index.
signal frame_shown(frame: int)

## How far out the battlefield zooms (1 fits the field to the view).
const ZOOM_OUT: float = 0.2
const SPEEDS: Array[float] = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
## Probe result marks.
const MARK: Dictionary = {"pass": "✓", "fail": "✗", "report": "·", "error": "!"}

## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return KeyBindings.fill(String(TranslationServer.translate(key)))

@export_file("*.json") var scenario_path: String = ""
@export var variant: String = WorkshopScenario.BASE
## Lists only the scenarios whose `component` is this ("" lists them all).
## The main menu's Creature Arena entry opens it on "arena".
@export var component_filter: String = ""
## When set, a Menu button goes back to this scene (opened from the menu).
@export_file("*.tscn") var menu_scene: String = ""

var playing: bool = false
var speed_index: int = 2
## Playback position in frames (presentation time; float for smooth play).
var position_frames: float = 0.0
## The squad whose card shows (-1 = none).
var inspected: int = -1
var run: WorkshopRun
## The edits to the variant shown (null when no scenario is loaded).
var draft: WorkshopDraft
## The battlefield shows the start, with squads to drag and orders to draw.
var editing: bool = false
## The run played beside `run` (null: none).
var other: WorkshopRun
## What went wrong loading ("" when the run plays).
var error: String = ""
var keys: GuideKeys

var view: ContextView
var overlay: DebugOverlay
var other_view: ContextView
var other_overlay: DebugOverlay
var _other_rec: Dictionary = {}
var _compare_pick: OptionButton
## Whose eyes the battle is watched with (all-seeing, or a player's: what the
## game would show that player). A run with fog opens on player 1's.
var seen_by: Perspective = Perspective.omniscient()
var _seen_pick: OptionButton
var _seen_scenario: String = ""
var _tune: WorkshopTunePanel
var _edit: WorkshopEditPanel
var _grid: WorkshopGridPanel
var _painter: Control
var _rec: Dictionary = {}
var _paths: PackedStringArray = PackedStringArray()
static var _arts: Dictionary = {}
var _scenario_pick: OptionButton
var _variant_pick: OptionButton
var _probes: ItemList
## What the scenario is for, and what the picked probe measures.
var _about: Label
var _probe_note: Label
## Per probe row: the frame it seeks to and the squad key it measures.
var _probe_frames: PackedInt64Array = PackedInt64Array()
var _probe_squads: PackedStringArray = PackedStringArray()
## Per probe row: its place in the scenario's probes.
var _probe_index: PackedInt64Array = PackedInt64Array()
var _slider: HSlider
var _play: Button
var _hud: Label
var _card_box: VBoxContainer
## The inspected squad's card, filled again as the moment changes (it keeps
## its folds), or why there is none.
var _card: UiPanel
var _card_note: Label
var _layer_box: VBoxContainer
var _shown_frame: int = -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.ensure(get_window())
	_build_ui()
	# A click leaves no button focused: Space plays, it does not reopen a list.
	add_child(ClickFocus.new(), false, INTERNAL_MODE_FRONT)
	var path := scenario_path
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario="):
			path = arg.substr(11)
		elif arg.begins_with("--variant="):
			variant = arg.substr(10)
	if not path.is_empty():
		path = WorkshopScenario.path_of(path)
	if path.is_empty() and not _paths.is_empty():
		path = _paths[0]
	_bind_keys()
	load_scenario(path, variant)


func _exit_tree() -> void:
	if keys != null:
		keys.disable(self)


func _bind_keys() -> void:
	keys = DefaultKeys.workshop()
	_on_key(&"replay_toggle", toggle_play)
	_on_key(&"replay_faster", func() -> void: speed_index = mini(speed_index + 1, SPEEDS.size() - 1); _show())
	_on_key(&"replay_slower", func() -> void: speed_index = maxi(speed_index - 1, 0); _show())
	_on_key(&"replay_next_turn", func() -> void: seek_turn(current_turn() + 1))
	_on_key(&"replay_prev_turn", func() -> void: seek_turn(current_turn() - 1))
	_on_key(&"replay_restart", func() -> void: seek_frame(0))
	_on_key(&"workshop_next_tick", func() -> void: step(1))
	_on_key(&"workshop_prev_tick", func() -> void: step(-1))
	_on_key(&"workshop_reload", reload)
	keys.enable(self)


## Keys act on the run unless a number is being typed or a map painted.
func _on_key(action: StringName, fn: Callable) -> void:
	keys.on(action, func() -> void:
		var focus := get_viewport().gui_get_focus_owner()
		if _painter == null and not focus is LineEdit and not focus is TextEdit:
			fn.call())


# --- loading -----------------------------------------------------------------

## Runs `path`'s variant `variant_name` (base when it has none of that name)
## and shows its first frame, or `keep` frame when given (a reload). Unsaved
## edits are dropped.
func load_scenario(path: String, variant_name: String = WorkshopScenario.BASE, keep: int = 0) -> void:
	scenario_path = path
	draft = null
	error = ""
	var sc := WorkshopScenario.load_file(path) if not path.is_empty() else null
	_select_path(path)
	_variant_pick.clear()
	if sc == null:
		error = _tr("workshop.error.no_scenario")
	elif not sc.is_valid():
		error = "\n".join(sc.errors)
	else:
		var names := sc.variant_names()
		variant = variant_name if variant_name in names else WorkshopScenario.BASE
		for i in names.size():
			ToolUi.add_item(_variant_pick, ToolUi.humanize(names[i]), names[i], _tr("workshop.variant.id").format({"id": names[i]}))
		ToolUi.select_id(_variant_pick, variant)
		draft = WorkshopDraft.of(sc, variant)
		_edit.show_scenario(sc.turns, sc.open)
	_about.text = "" if sc == null else sc.doc if sc.revisit.is_empty() else _tr("workshop.scenario.revisit.why").format({"why": sc.revisit}) + "\n" + sc.doc
	_fill_compare(sc)
	_play_draft()
	playing = false
	seek_frame(keep)


## Runs the draft and shows it at the moment that was on screen.
func _play_draft() -> void:
	var was := run
	var at := current_frame()
	run = null
	_rec = {}
	if draft != null:
		error = ""
		var sc := draft.scenario()
		var name := draft.variant_name()
		run = WorkshopRun.execute(sc, name, true, true)
		if not run.is_ok():
			error = "\n".join(run.errors)
		if run.frame_turn.is_empty():
			run = null
		_tune.show_groups(WorkshopTuning.groups(sc, name), name, draft.is_dirty(), not draft.promotable().is_empty())
	if run != null:
		if _seen_scenario != run.scenario.id:
			_seen_scenario = run.scenario.id
			seen_by = Perspective.of_player(1) if run.state.fog != null else Perspective.omniscient()
			ToolUi.select_id(_seen_pick, "1" if seen_by.is_player() else "")
		_rec = run.playback(seen_by)
		_dress(view, run)
		_slider.max_value = maxi(run.frame_turn.size() - 1, 0)
		if was != null:
			position_frames = same_moment(was, at, run)
	_fill_probes()
	if run != null and not inspected in run.sids.values():
		inspected = -1
	_shown_frame = -1
	_show()


func _dress(v: ContextView, r: WorkshopRun) -> void:
	v.terrain_colors = ContextView.feature_colors(r.templates)
	v.art = art_for(r.scenario.package)
	v.title = _tr("workshop.title.run").format({"scenario": scenario_name(r.scenario.id, component_filter), "variant": ToolUi.humanize(r.variant)})


## The frame of `b` at the time frame `f` of `a` shows: the same turn and
## seconds into it, whatever the tick rates.
static func same_moment(a: WorkshopRun, f: int, b: WorkshopRun) -> int:
	f = mini(f, a.frame_turn.size() - 1)
	var turn := a.frame_turn[f]
	var k := a.frame_tick[f]
	var last := 0
	for g in b.frame_turn.size():
		if b.frame_turn[g] > turn:
			break
		# A turn's resolved frame (tick -1) comes after its ticks.
		if b.frame_turn[g] == turn and k >= 0 and (b.frame_tick[g] < 0 or b.frame_tick[g] * a.rules.tps > k * b.rules.tps):
			break
		last = g
	return last


# --- editing -------------------------------------------------------------------

## Shows what an edit did: the new run, or why it was refused.
func _edited(errs: PackedStringArray) -> void:
	var text := "" if errs.is_empty() else _tr("workshop.tune.refused").format({"error": "\n".join(errs)})
	_tune.say(text, not errs.is_empty())
	_edit.say(text, not errs.is_empty())
	if errs.is_empty():
		_play_draft()
	else:
		# Puts the refused value back.
		var sc := draft.scenario()
		var name := draft.variant_name()
		_tune.show_groups.call_deferred(WorkshopTuning.groups(sc, name), name, draft.is_dirty(), not draft.promotable().is_empty())


func set_value(field: Dictionary, value: Variant) -> void:
	if draft != null:
		_edited(draft.set_value(field, value))
		if not draft.also.is_empty():
			_tune.say(_tr("workshop.tune.also").format({"field": field["path"], "others": ", ".join(draft.also)}))


func reset_value(field: Dictionary) -> void:
	if draft != null:
		_edited(draft.reset_value(field))


func undo() -> void:
	if draft != null and draft.can_undo():
		draft.undo()
		_edited(PackedStringArray())


## Saves the edits as `variant_name` in the scenario's file, then plays that.
func save_variant(variant_name: String) -> void:
	if draft == null:
		return
	var errs := draft.save_as(variant_name)
	if not errs.is_empty():
		_tune.say("\n".join(errs), true)
		return
	load_scenario(scenario_path, variant_name, current_frame())
	_tune.say(_tr("workshop.saved").format({"variant": variant_name, "id": run.scenario.id, "hash": run.final_hash.left(12)}))


func save_new(id: String) -> void:
	if draft == null:
		return
	var errs := draft.save_scenario(id)
	if not errs.is_empty():
		_edit.say("\n".join(errs), true)
		return
	var name := draft.variant_name()
	var at := current_frame()
	_fill_paths()
	load_scenario(WorkshopScenario.path_of(id), name, at)
	_edit.say(_tr("workshop.saved.scenario").format({"id": id}))


## Shows what promoting the tune would change in the package; writing it takes
## the dialog's own button.
func ask_promote() -> void:
	if draft == null:
		return
	var plan := draft.promotion()
	if not (plan["errors"] as PackedStringArray).is_empty():
		_tune.say("\n".join(plan["errors"]), true)
		return
	if (plan["items"] as Array).is_empty():
		_tune.say(_tr("workshop.promote.none"))
		return
	var text := PackedStringArray([_tr("workshop.promote.ask")])
	for item: Dictionary in plan["items"]:
		text.append("\n%s  (%s)" % [item["id"], String(item["dir"]).path_join(item["file"])])
		text.append_array(WorkshopDraft.diff(item))
	var d := ConfirmationDialog.new()
	d.name = "Promote"
	d.title = _tr("workshop.promote.title")
	d.ok_button_text = _tr("workshop.promote.ok")
	var body := TextEdit.new()
	body.name = "Diff"
	body.editable = false
	body.text = "\n".join(text)
	body.custom_minimum_size = Vector2(700, 320)
	d.add_child(body)
	d.confirmed.connect(func() -> void: _promote(plan); d.queue_free())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()


func _promote(plan: Dictionary) -> void:
	var errs := WorkshopDraft.promote(plan)
	_play_draft()
	_tune.say(_tr("workshop.promote.done") if errs.is_empty() else "\n".join(errs), not errs.is_empty())


## Editing shows the start of the battle with its squads to drag; leaving it
## goes back to the moment played before.
func set_editing(on: bool) -> void:
	editing = on and run != null
	playing = false
	_edit.set_editing(editing)
	_shown_frame = -1
	_show()


func _key_of(sid: int) -> String:
	var key: Variant = run.sids.find_key(sid) if run != null else null
	return "" if key == null else key


## Where squad `sid` starts: [x, y, degrees], as a scenario file has it.
func _spot(sid: int) -> Array:
	for s: Dictionary in run.scenario.resolved(run.variant)["squads"]:
		if run.sids.get(s["key"]) == sid:
			return [s["x"] / float(Fixed.ONE), s["y"] / float(Fixed.ONE), s["facing"] * 360.0 / Fixed.ANGLE_FULL]
	return []


func _on_dragged(ids: Array, _anchor: int, delta: Vector2) -> void:
	var spots := {}
	for sid: int in ids:
		var to := _landing(sid, delta)
		spots[_key_of(sid)] = [to.x, to.y, _spot(sid)[2]]
	_edited(draft.place_all(spots))


## Where squad `sid` comes down when dragged by `delta`: the nearest place its
## whole formation has room.
func _landing(sid: int, delta: Vector2) -> Vector2:
	var at := _spot(sid)
	return WorkshopPlacing.fit(run.state_at(0), sid, Vector2(at[0], at[1]) + delta, at[2])


## Its units' points there, which the view and its layers show while it is
## dragged.
func _landing_units(sid: int, delta: Vector2) -> Dictionary:
	return WorkshopPlacing.units_at(run.state_at(0), sid, _landing(sid, delta), _spot(sid)[2])


func _on_faced(ids: Array, toward: Vector2) -> void:
	var spots := {}
	for sid: int in ids:
		var at := _spot(sid)
		var turned := rad_to_deg((toward - Vector2(at[0], at[1])).angle())
		var to := WorkshopPlacing.fit(run.state_at(0), sid, Vector2(at[0], at[1]), turned)
		spots[_key_of(sid)] = [to.x, to.y, turned]
	_edited(draft.place_all(spots))


## Gives the inspected squad the Edit tab's order, to the point or squad at `at`.
func draw_order(at: Vector2) -> void:
	if inspected < 0:
		_edit.say(_tr("workshop.edit.pick"), true)
		return
	var type := _edit.order_type()
	var o := {"squad": _key_of(inspected), "type": type}
	if type == "attack":
		var target := _key_of(view.squad_at(at))
		if target.is_empty() or target == o["squad"]:
			_edit.say(_tr("workshop.edit.target"), true)
			return
		o["target"] = target
	elif type != "hold":
		o["x"] = snappedf(at.x, 0.1)
		o["y"] = snappedf(at.y, 0.1)
	_edited(draft.order(_edit.turn(), o))


## The orders drawn in edit mode: squad ID -> its order in the Edit tab's turn.
func _drafted() -> Dictionary:
	var out := {}
	for o: Dictionary in run.scenario.resolved(run.variant)["script"].get(_edit.turn(), []):
		if run.sids.has(o.get("squad")):
			var d := o.duplicate()
			if d.has("target"):
				d["target"] = run.sids.get(d["target"], -1)
			out[run.sids[o["squad"]]] = d
	return out


## Opens the scenario's map in the map painter, as this variant has it.
## Saving there writes the package's map; "Use in this variant" does not.
func open_painter() -> void:
	if run == null or run.scenario.open or _painter != null:
		return
	var map_id: String = run.templates.values_of(run.scenario.map).get("map", "")
	var model: PackageEditor = null
	for dir in WorkshopDraft.package_dirs(run.scenario.package):
		var e := PackageEditor.open(dir)
		if not e.file_of(map_id).is_empty():
			model = e
	if model == null:
		_edit.say(_tr("workshop.edit.paint.open"), true)
		return
	_painter = UiTheme.backdrop("ScreenBackgroundPanel")
	_painter.name = "Painter"
	_painter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_painter.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_painter)
	var box := VBoxContainer.new()
	var framed := ToolUi.margin(box)
	framed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_painter.add_child(framed)
	var bar := HBoxContainer.new()
	box.add_child(bar)
	var painter := MapPainter.new()
	painter.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(painter)
	painter.set_model(model)
	painter.open_map(map_id)
	if draft.scenario().tune_of(draft.variant_name()).has(map_id):
		painter._use(MapCanvas.open(run.templates, JSON.parse_string(model.definition_text(map_id))))
	painter.saved.connect(func(_id: String) -> void: WorkshopRun.forget(); _play_draft())
	var use := Button.new()
	use.name = "Use"
	use.text = _tr("workshop.paint.use")
	use.tooltip_text = _tr("workshop.paint.use.tip")
	use.pressed.connect(func() -> void:
		var canvas := painter.canvas
		close_painter()
		_edited(draft.set_terrain(canvas.id, canvas.features[canvas.base], canvas.cells())))
	bar.add_child(use)
	var close := Button.new()
	close.text = _tr("workshop.paint.close")
	close.pressed.connect(close_painter)
	bar.add_child(close)


func close_painter() -> void:
	if _painter != null:
		_painter.queue_free()
		_painter = null


# --- side by side ----------------------------------------------------------------

## What this variant can be compared with: any variant as the file has it, so
## unsaved edits can be seen beside what they started from.
func _fill_compare(sc: WorkshopScenario) -> void:
	_compare_pick.clear()
	ToolUi.add_item(_compare_pick, _tr("workshop.compare.none"), "")
	if sc != null and sc.is_valid():
		for n in sc.variant_names():
			ToolUi.add_item(_compare_pick, _tr("workshop.compare.saved").format({"variant": ToolUi.humanize(n)}), n)
	if ToolUi.select_id(_compare_pick, other.variant if other != null else "") < 0 or sc == null or not sc.is_valid():
		ToolUi.select_id(_compare_pick, "")
	compare_with(ToolUi.selected_id(_compare_pick))


## Watches the battle as `player` ("": all-seeing).
func watch_as(player: String) -> void:
	seen_by = Perspective.of_player(int(player)) if not player.is_empty() else Perspective.omniscient()
	ToolUi.select_id(_seen_pick, player)
	if run != null:
		_rec = run.playback(seen_by)
	if other != null:
		_other_rec = other.playback(seen_by)
	_show()


## Plays the saved `variant_name` beside this one, on one clock ("" stops).
func compare_with(variant_name: String) -> void:
	other = null
	_other_rec = {}
	if not variant_name.is_empty():
		var r := WorkshopRun.execute(WorkshopScenario.load_file(scenario_path), variant_name, true, true)
		if not r.frame_turn.is_empty():
			other = r
			_other_rec = r.playback(seen_by)
			_dress(other_view, r)
	ToolUi.select_id(_compare_pick, variant_name if other != null else "")
	other_view.visible = other != null
	other_view.set_camera(view._cam_zoom, view._cam_centre, false)
	_show()


func _show_other(f: int) -> void:
	if other == null or run == null:
		return
	var g := same_moment(run, f, other)
	var last := float(maxi(other.frame_turn.size() - 1, 1))
	other_view.show_playback(_other_rec, minf((g + position_frames - floorf(position_frames)) / last, 1.0),
		other.moment(seen_by, g), int(other.sids.get(_key_of(inspected), -1)))
	other_overlay.show_frame(other.debug_frames.get(g, {}))
	other_overlay.show_ground(_ground_for(other, int(other.sids.get(_key_of(inspected), -1))))


func _ground_for(r: WorkshopRun, sid: int) -> Dictionary:
	return r.ground_of(sid) if sid >= 0 and overlay.is_layer_on("clearance") else {}


## The art of a workshop package (its own and its dependencies'), loaded
## once per package: arena creatures bring their sprites (sw-l1su.51).
static func art_for(package: String) -> ArtSet:
	if package == "core" or not WorkshopScenario.PACKAGES.has(package):
		return ArtSet.core()
	if not _arts.has(package):
		_arts[package] = ArtSet.from_loader(WorkshopRun.loader_for(package))
	return _arts[package]


## Re-reads the scenario file and runs it again, at the same frame (F5).
func reload() -> void:
	WorkshopRun.forget()
	load_scenario(scenario_path, variant, current_frame())


func _select_path(path: String) -> void:
	for i in _paths.size():
		if _paths[i] == path:
			_scenario_pick.select(i)
			return
	_scenario_pick.select(-1)


# --- transport -----------------------------------------------------------------

func frame_count() -> int:
	return run.frame_turn.size() if run != null else 0


func current_frame() -> int:
	return int(position_frames)


func current_turn() -> int:
	return run.frame_turn[current_frame()] if run != null else 0


func toggle_play() -> void:
	if run == null:
		return
	if editing:
		set_editing(false)
	if not playing and current_frame() >= frame_count() - 1:
		position_frames = 0.0
	playing = not playing
	_show()


func seek_frame(frame: int) -> void:
	if editing:
		editing = false
		_edit.set_editing(false)
	position_frames = clampf(frame, 0, maxi(frame_count() - 1, 0))
	_show()


## A tick (frame) back or on; pauses.
func step(delta: int) -> void:
	playing = false
	seek_frame(current_frame() + delta)


## The first frame of `turn` (0 = the start), as the replay viewer seeks.
func seek_turn(turn: int) -> void:
	if run == null:
		return
	playing = false
	for f in frame_count():
		if run.frame_turn[f] >= turn:
			seek_frame(f)
			return
	seek_frame(frame_count() - 1)


func _process(delta: float) -> void:
	if not playing or run == null:
		return
	var last := float(frame_count() - 1)
	position_frames = minf(position_frames + delta * run.rules.tps * SPEEDS[speed_index], last)
	if position_frames >= last:
		playing = false
	_show()


# --- showing -------------------------------------------------------------------

func _show() -> void:
	_play.text = _tr("workshop.pause") if playing else _tr("workshop.play")
	_play.disabled = run == null
	_play.tooltip_text = (_tr("workshop.pause.tip") if playing else _tr("workshop.play.tip")) if run != null \
		else _tr("workshop.nothing").format({"error": error})
	if run == null:
		view.title = screen_title(component_filter)
		_hud.text = _tr("workshop.hud.error").format({"title": screen_title(component_filter), "error": error})
		_fill_card()
		return
	var f := 0 if editing else current_frame()
	var n := frame_count()
	if editing:
		view.show_battle(run.moment(Perspective.omniscient(), 0), {"terrain": run.rules, "deploy": {"own": run.sids.values(), "land": _landing_units},
			"selected": [inspected] if inspected >= 0 else [], "drafts": _drafted()})
	else:
		view.show_playback(_rec, position_frames / float(maxi(n - 1, 1)), run.moment(seen_by, f), inspected)
	overlay.show_ground(_ground_for(run, inspected))
	_show_other(f)
	overlay.show_frame(run.debug_frames.get(f, {}), run.debug_frames.get(f + 1, {}), 0.0 if editing else position_frames - f)
	_slider.set_value_no_signal(f)
	var k := run.frame_tick[f]
	var when := _tr("workshop.hud.start") if run.frame_turn[f] == 0 else (
		_tr("workshop.hud.resolved").format({"turn": run.frame_turn[f]}) if k < 0
		else _tr("workshop.hud.tick").format({"turn": run.frame_turn[f], "tick": k}))
	var lines := PackedStringArray([_tr("workshop.hud.line").format({"when": when, "frame": f, "last": n - 1,
		"speed": str(SPEEDS[speed_index]), "paused": "" if playing else _tr("workshop.hud.paused")})])
	if not error.is_empty():
		lines.append(error)
	lines.append(_tr("workshop.hud.hash").format({"hash": run.final_hash.left(12)}))
	lines.append(_tr("workshop.hud.controls"))
	_hud.text = "\n".join(lines)
	if f != _shown_frame:
		_shown_frame = f
		_fill_card()
		frame_shown.emit(f)


## Unit ID -> point (metres) the view shows at the current frame.
func shown_positions() -> Dictionary:
	var out := {}
	if _rec.is_empty():
		return out
	var frame: Dictionary = _rec["frames"][current_frame()]
	for sid: int in frame:
		var d: Dictionary = frame[sid]
		for j in (d["ids"] as Array).size():
			out[d["ids"][j]] = d["units"][j]
	return out


## Shows `squad`'s card (-1 hides it) and highlights it.
func inspect(squad: int) -> void:
	inspected = squad
	_shown_frame = -1
	_show()


func _fill_card() -> void:
	if _card_box == null:
		return
	if run == null or inspected < 0:
		_say_card(_tr("workshop.card.pick"))
		return
	var f := 0 if editing else current_frame()
	var st := run.state_at(f)
	if st == null:
		_say_card(_tr("workshop.card.no_state").format({"reason": run.cursor_reason(f)}), "SmallBadLabel")
		return
	var entry := {}
	for s: Dictionary in run.moment(Perspective.omniscient(), f)["squads"]:
		if int(s["id"]) == inspected and s["on_field"]:
			entry = s
	if entry.is_empty():
		_say_card(_tr("workshop.card.out"))
		return
	var insp := Inspection.squad(st, inspected)
	_card.show_model(UiPanel.spec("squad_card"), SquadCard.model(entry, insp, int(entry["player"]), st.rules.tps, true, {"rules": st.rules}))
	_card.visible = true
	_card_note.visible = false


## Shows a line in the card's place.
func _say_card(text: String, style: String = "SmallLabel") -> void:
	_card.visible = false
	_card_note.visible = true
	_card_note.text = text
	_card_note.theme_type_variation = style


func _fill_probes() -> void:
	_probes.clear()
	_probe_note.text = ""
	_probe_frames = PackedInt64Array()
	_probe_squads = PackedStringArray()
	_probe_index = PackedInt64Array()
	if run == null:
		return
	for i in run.scenario.probes.size():
		var p: Dictionary = run.scenario.probes[i]
		# A bound another variant has to meet says nothing about this one,
		# unless this is an edit of the base, which no bound names.
		if p["expect"] != null and run.variant != WorkshopDraft.EDITED \
				and not run.variant in (p["variants"] as PackedStringArray):
			continue
		var m := WorkshopProbes.measure(run, p)
		var applies: bool = run.variant in (p["variants"] as PackedStringArray) and p["expect"] != null
		var res := "report"
		if m["error"] != "":
			res = "error"
		elif applies:
			res = "pass" if WorkshopProbes.check(p["kind"], p["expect"], m["value"]) else "fail"
		var f := 0
		if p.has("at"):
			f = run.frame_at(p["at"]["turn"], p["at"]["tick"])
		else:
			var over := run.frames_over(p["over"])
			f = over[0] if not over.is_empty() else -1
		var value := JSON.stringify(WorkshopProbes.to_json(p["kind"], m["value"]))
		var text := _tr("workshop.probe.line").format({"mark": MARK[res], "id": p["id"], "kind": p["kind"],
			"when": WorkshopReport._when(p), "value": value, "pending": _tr("workshop.probe.pending") if p["pending"] else ""})
		_probes.add_item(text)
		var row := _probes.item_count - 1
		# A long row ends in an ellipsis; its tooltip has the whole of it (GDD 08 §8.2).
		var why := String(m["error"]) if m["error"] != "" else String(p.get("doc", ""))
		_probes.set_item_tooltip(row, text if why.is_empty() else "%s\n%s" % [text, why])
		_probe_frames.append(f)
		_probe_squads.append(p["squad"])
		_probe_index.append(i)


## Seeks to probe `row`'s tick (a window's first) and inspects its squad.
func pick_probe(row: int) -> void:
	if run == null or row < 0 or row >= _probe_frames.size():
		return
	playing = false
	_probe_note.text = String(run.scenario.probes[_probe_index[row]].get("doc", ""))
	inspected = int(run.sids.get(_probe_squads[row], -1))
	_shown_frame = -1
	if _probe_frames[row] >= 0:
		seek_frame(_probe_frames[row])
	else:
		_show()


func probe_count() -> int:
	return _probes.item_count


## The workshop files, all of them or only those whose `component` is
## `component` (a file that fails to load is left out of a filtered list).
static func listed(component: String = "") -> PackedStringArray:
	var all := WorkshopScenario.list()
	if component.is_empty():
		return all
	var out := PackedStringArray()
	for p in all:
		var sc := WorkshopScenario.load_file(p)
		if sc != null and sc.component == component:
			out.append(p)
	return out


func _fill_paths() -> void:
	_scenario_pick.clear()
	_paths = listed(component_filter)
	for p in _paths:
		var sc := WorkshopScenario.load_file(p)
		var id := p.get_file().get_basename()
		var doc := sc.doc if sc != null else ""
		var revisit := sc.revisit if sc != null else ""
		if not revisit.is_empty():
			doc = _tr("workshop.scenario.revisit.why").format({"why": revisit}) + "\n" + doc
		ToolUi.add_item(_scenario_pick, scenario_name(id, component_filter) + ("" if revisit.is_empty() else _tr("workshop.scenario.revisit")), id,
			_tr("workshop.scenario.id_doc").format({"id": id, "doc": "" if doc.is_empty() else "\n" + doc}))


# --- layout --------------------------------------------------------------------

func _build_ui() -> void:
	var bg := UiTheme.backdrop("ScreenBackgroundPanel")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var split := HSplitContainer.new()
	split.split_offset = 410  # the squad card's widest line fits
	# An outer margin keeps every control off the window edge (GDD 08 §8.2).
	var framed := ToolUi.margin(split)
	framed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(framed)
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(360, 0)
	split.add_child(side)
	var head := HBoxContainer.new()
	side.add_child(head)
	if not menu_scene.is_empty():
		var back := Button.new()
		back.name = "Menu"
		back.text = tr("menu.back_to_menu")
		back.pressed.connect(func() -> void: get_tree().change_scene_to_file.call_deferred(menu_scene))
		head.add_child(back)
	head.add_child(UiTheme.label(screen_title(component_filter), "CardHeadLabel"))
	_scenario_pick = ToolUi.picker(_tr("workshop.picker.scenario"), _tr("workshop.picker.empty"))
	_scenario_pick.item_selected.connect(func(i: int) -> void: load_scenario(_paths[i], WorkshopScenario.BASE))
	_fill_paths()
	side.add_child(ToolUi.field(_tr("workshop.field.scenario"), _scenario_pick))
	_variant_pick = ToolUi.picker(_tr("workshop.picker.variant"))
	_variant_pick.item_selected.connect(func(i: int) -> void: load_scenario(scenario_path, ToolUi.id_at(_variant_pick, i), current_frame()))
	side.add_child(ToolUi.field(_tr("workshop.field.variant"), _variant_pick))
	_compare_pick = ToolUi.picker(_tr("workshop.compare.tip"))
	_compare_pick.item_selected.connect(func(i: int) -> void: compare_with(ToolUi.id_at(_compare_pick, i)))
	side.add_child(ToolUi.field(_tr("workshop.compare"), _compare_pick))
	_seen_pick = ToolUi.picker(_tr("workshop.seen_by.tip"))
	ToolUi.add_item(_seen_pick, _tr("workshop.seen_by.all"), "")
	for p in ["1", "2"]:
		ToolUi.add_item(_seen_pick, _tr("workshop.seen_by.player").format({"player": p}), p)
	_seen_pick.item_selected.connect(func(i: int) -> void: watch_as(ToolUi.id_at(_seen_pick, i)))
	side.add_child(ToolUi.field(_tr("workshop.seen_by"), _seen_pick))
	var tabs := TabContainer.new()
	tabs.name = "Tabs"
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(tabs)
	# As the game's own panels scroll (UiFrame): what is inside never widens
	# the column, so numbers that change do not shake the screen.
	var scroll := ScrollContainer.new()
	scroll.name = "Watch"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	tabs.add_child(scroll)
	var watch := VBoxContainer.new()
	watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(watch)
	var layer_scroll := ScrollContainer.new()
	layer_scroll.name = "Layers"
	layer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(layer_scroll)
	_layer_box = VBoxContainer.new()
	_layer_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layer_scroll.add_child(_layer_box)
	_tune = WorkshopTunePanel.new()
	_tune.value_set.connect(set_value)
	_tune.value_reset.connect(reset_value)
	_tune.undo_pressed.connect(undo)
	_tune.save_pressed.connect(save_variant)
	_tune.promote_pressed.connect(ask_promote)
	tabs.add_child(_tune)
	_edit = WorkshopEditPanel.new()
	_edit.edit_toggled.connect(set_editing)
	_edit.paint_pressed.connect(open_painter)
	_edit.save_new_pressed.connect(save_new)
	_edit.turn_changed.connect(_show)
	tabs.add_child(_edit)
	_grid = WorkshopGridPanel.new()
	_grid.cell_opened.connect(func(path: String) -> void: load_scenario(path))
	tabs.add_child(_grid)
	for i in tabs.get_tab_count():
		tabs.set_tab_title(i, _tr("workshop.tab." + String(tabs.get_tab_control(i).name).to_lower()))
	var about := UiFold.make(_tr("workshop.about"))
	watch.add_child(about)
	_about = UiTheme.label("", "SmallDimLabel", true)
	about.body.add_child(_about)
	watch.add_child(UiTheme.label(_tr("workshop.probes"), "SmallLabel"))
	watch.add_child(UiTheme.label(_tr("workshop.probes.hint"), "SmallDimLabel", true))
	_probes = ItemList.new()
	_probes.custom_minimum_size = Vector2(0, 120)
	_probes.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_probes.item_clicked.connect(func(i: int, _at: Vector2, _b: int) -> void: pick_probe(i))
	watch.add_child(_probes)
	_probe_note = UiTheme.label("", "SmallDimLabel", true)
	watch.add_child(_probe_note)
	_card_box = VBoxContainer.new()
	_card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	watch.add_child(_card_box)
	_card_note = UiTheme.label("", "SmallLabel", true)
	_card_box.add_child(_card_note)
	_card = UiPanel.new()
	_card_box.add_child(_card)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(main)
	var fields := HBoxContainer.new()
	fields.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(fields)
	view = _battlefield(fields)
	view.custom_minimum_size = Vector2(400, 300)  # fits beside the side column with the margin at 150% UI scale
	view.battle_pressed.connect(_on_pressed)
	view.deploy_dragged.connect(_on_dragged)
	view.deploy_faced.connect(_on_faced)
	overlay = view.get_child(view.get_child_count() - 1)
	other_view = _battlefield(fields)
	other_view.visible = false
	other_overlay = other_view.get_child(other_view.get_child_count() - 1)
	_layer_box.add_child(UiTheme.label(_tr("workshop.layer.columns"), "SmallLabel"))
	for layer in DebugOverlay.LAYERS:
		var row := HBoxContainer.new()
		_layer_box.add_child(row)
		var cb := CheckBox.new()
		cb.name = "Layer_" + layer
		cb.text = layer
		cb.button_pressed = overlay.is_layer_on(layer)
		cb.focus_mode = Control.FOCUS_NONE
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.toggled.connect(func(on: bool) -> void:
			overlay.set_layer(layer, on)
			other_overlay.set_layer(layer, on)
			_show())
		row.add_child(cb)
		_plain_toggle(cb)
		row.add_child(LayerLegend.make(layer))
		var strength := _layer_slider(row, 0.0, 1.0, _tr("workshop.layer.opacity").format({"layer": layer}))
		var factor := _layer_slider(row, 0.5, 3.0, _tr("workshop.layer.scale").format({"layer": layer}))
		for s: HSlider in [strength, factor]:
			s.value_changed.connect(func(_v: float) -> void:
				overlay.set_style(layer, strength.value, factor.value)
				other_overlay.set_style(layer, strength.value, factor.value))
	for layer: String in DebugOverlay.WAITING:
		var cb := CheckBox.new()
		cb.text = layer
		cb.disabled = true
		cb.tooltip_text = _tr("workshop.layer.waiting").format({"bead": DebugOverlay.WAITING[layer]})
		_layer_box.add_child(cb)
	var transport := HBoxContainer.new()
	main.add_child(transport)
	_play = Button.new()
	_play.name = "Play"
	_play.custom_minimum_size = Vector2(88, 0)
	_play.focus_mode = Control.FOCUS_NONE  # Space is the play key: a focused button would take it too
	_play.pressed.connect(toggle_play)
	transport.add_child(_play)
	_slider = HSlider.new()
	_slider.step = 1.0
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.tooltip_text = _tr("workshop.scrub_tip")
	_slider.value_changed.connect(func(v: float) -> void: playing = false; seek_frame(int(v)))
	transport.add_child(_slider)
	_hud = UiTheme.label("", "SmallLabel", true)
	main.add_child(_hud)


## A battlefield with its debug overlay (its last child); the two fields share
## one camera.
func _battlefield(parent: Control) -> ContextView:
	var v := ContextView.new()
	v.art = ArtSet.core()
	v.zoom_min = ZOOM_OUT
	v.plates_above = true
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.battle_camera.connect(func(z: float, c: Vector2) -> void:
		view.set_camera(z, c)
		other_view.set_camera(z, c))
	parent.add_child(v)
	var o := DebugOverlay.new()
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.add_child(o)
	o.attach(v)
	return v


func _layer_slider(row: Control, low: float, high: float, tip: String) -> HSlider:
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = 0.1
	s.value = 1.0
	s.custom_minimum_size = Vector2(64, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	s.tooltip_text = tip
	row.add_child(s)
	return s


## Toggled-on shows as the check mark alone, so it never looks like the
## focus outline (GDD 08 §8.6, audit A1).
func _plain_toggle(cb: CheckBox) -> void:
	cb.add_theme_stylebox_override("pressed", cb.get_theme_stylebox("normal"))
	cb.add_theme_stylebox_override("hover_pressed", cb.get_theme_stylebox("hover"))


## The screen's heading: "Creature Arena" for the arena scenarios.
static func screen_title(component: String) -> String:
	if component.is_empty():
		return _tr("workshop.title.screen")
	return _tr("workshop.title.arena") if component == "arena" else _tr("workshop.title.component").format({"component": ToolUi.humanize(component)})


## A scenario's name from its id: "arena_barrier_road" -> "Barrier road"
## in the arena (the component's prefix is dropped), else the id in words.
static func scenario_name(id: String, component: String = "") -> String:
	var bare := id.trim_prefix(component + "_") if not component.is_empty() else id
	return ToolUi.humanize(bare)


func _on_pressed(at: Vector2, button: int, _shift: bool, _ctrl: bool, _alt: bool, _double: bool) -> void:
	if button == MOUSE_BUTTON_LEFT:
		inspect(view.squad_at(at))
	elif button == MOUSE_BUTTON_RIGHT and run != null:
		# An order is drawn on the battle's start, where editing stands.
		if not editing:
			if not _edit.is_visible_in_tree():
				_hud.text = _tr("workshop.edit.elsewhere")
				return
			set_editing(true)
		draw_order(at)
