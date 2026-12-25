class_name CommandPanel
extends VBoxContainer
## The war room's panel for what is selected on the overworld (split from
## war_room.gd, sw-ll4.8): a commander's army, movement, battleforce and
## supply lines, or a hex's features, garrisons and convoys. It only reads
## the match through its GameClient (observe, reach) and never orders anything itself: every
## button emits a signal the war room turns into an order.

signal battleforce_chosen(preset: String, lead: bool)
signal pick_up_requested(detachment: int)
signal route_clear_requested
## "Send to": the next hex clicked is the destination ("rally" a
## detachment, or a producing feature's "line").
signal target_armed(kind: String, id: int, what: String)
## Send a detachment to a plot or a commander (both -1 halts it).
signal rally_requested(detachment: int, plot: int, commander: int, what: String)
## Send a feature's output to a plot or a commander (both -1 clears it).
signal supply_line_requested(feature: int, plot: int, commander: int, what: String)
## Plan (or, with "", clear) the commander's activity where its route ends:
## recruit a squad, hire a commander (option = template ID), refit, ...
signal activity_requested(activity: String, option: String)
## A feature row was clicked: select that site (U1Q23), on its hex.
signal feature_selected(feature: int, plot: int)
## The pointer entered (feature ID) or left (-1) a feature row, so the map
## rings that site; set_hover_feature is the other way round.
signal feature_hovered(feature: int)
## An owner action on the selected feature (sw-63wt.10): "buy" (option = the
## recruits squad or sells item ID) or "output" (option = the output index).
signal owner_action_requested(feature: int, action: String, option: String)
## Cancel one planned buy of a feature (index into its "buys").
signal owner_buy_cancel_requested(feature: int, index: int)

## Feature rows are selection, not orders: playback's lock leaves them on.
const SELECT_ROW := &"select_row"

## Display text for a key in locales/en.csv (sw-0dz2 localisation sweep).
static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


## Defined terms for the hoverable titles.
var glossary: Glossary
## The war room's handle on the match (GameClient): read only here.
var client: GameClient
var player: int = 1
var commander: int = -1
var plot: int = -1
var detachment: int = -1
## The selected feature (ViewContexts.selected_feature; -1 = none).
var feature: int = -1
## Feature ID -> its row button, for linked hover.
var _rows: Dictionary = {}
var _hover_feature: int = -1
## While a turn plays out: the reason every action control here is disabled
## ("Available in Planning"); "" in Planning (sw-bafi.9 U1 C8). The panel
## still shows everything, so the selection can be inspected.
var locked_reason: String = ""


## Shows the selected commander (`commander_id`, -1 for none), or else the
## selected hex (`plot_id`, -1 for none), as the client's player knows them.
func show_selection(of_client: GameClient, commander_id: int, plot_id: int, detachment_id: int = -1, feature_id: int = -1) -> void:
	client = of_client
	player = of_client.player
	commander = commander_id
	plot = plot_id
	detachment = detachment_id
	feature = feature_id
	_rows = {}
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_build()
	if not locked_reason.is_empty():
		_lock(self)


## Disables every action control under `node`, its tooltip saying why.
func _lock(node: Node) -> void:
	for c in node.get_children():
		if c is BaseButton and not c.has_meta(SELECT_ROW):
			(c as BaseButton).disabled = true
			(c as Control).tooltip_text = locked_reason
		_lock(c)


func _build() -> void:
	var cid := commander
	var obs := client.observe()
	if cid < 0 and detachment >= 0:
		_detachment_info(obs)
		return
	if cid < 0:
		_hex_info(obs)
		return
	var me := {}
	for c: Dictionary in obs["commanders"]:
		if c["id"] == cid:
			me = c
	if me.is_empty():
		return
	_army_info(me, obs)
	if not client.is_planning():
		return
	_movement_info(me, obs)
	_activity_info(me, obs)
	add_child(_title(_tr("command.battleforce.title").format({"id": cid & 0xffff})))
	var plan: Dictionary = me.get("battleforce_plan", {})
	var pick := OptionButton.new()
	var choices: Array = [[_tr("command.battleforce.strongest"), ""], [_tr("command.battleforce.none"), OverworldBattleforce.NONE]]
	for pid in client.rules.preset_ids:
		choices.append([String(pid).trim_prefix("preset_").capitalize(), String(pid)])
	for i in choices.size():
		pick.add_item(choices[i][0])
		pick.set_item_metadata(i, choices[i][1])
		if choices[i][1] == String(plan.get("preset", "")):
			pick.select(i)
	var lead := CheckBox.new()
	lead.text = _tr("command.battleforce.lead")
	lead.button_pressed = bool(plan.get("lead", true))
	pick.item_selected.connect(func(i: int) -> void:
		var preset: String = pick.get_item_metadata(i)
		battleforce_chosen.emit(preset, false if preset == OverworldBattleforce.NONE else lead.button_pressed))
	lead.toggled.connect(func(on: bool) -> void: battleforce_chosen.emit(String(plan.get("preset", "")), on))
	add_child(pick)
	add_child(lead)
	var production: Dictionary = obs.get("production", {})
	if production.is_empty():
		return
	add_child(_title(_tr("command.supply.title")))
	var lines: Dictionary = obs.get("supply_lines", {})
	var fids: Array = production.keys()
	fids.sort()
	for fid: int in fids:
		var site := client.feature(fid)
		var b := Button.new()
		var fp := int(site["plot"])
		var name := "%s (%d,%d)" % [String(site["name"]), fp % client.rules.width, fp / client.rules.width]
		var to_me: bool = lines.has(fid) and lines[fid]["commander"] == cid
		b.text = (_tr("command.supply.to_me") if to_me else _tr("command.supply.send")).format({"name": name})
		b.disabled = to_me
		b.pressed.connect(supply_line_requested.emit.bind(fid, -1, cid, name))
		add_child(b)


## The selected commander's movement points and route, and the player's
## garrisons and convoys elsewhere that it can call to itself.
func _movement_info(me: Dictionary, obs: Dictionary) -> void:
	var cid := int(me["id"])
	var reach := client.reach(cid)
	var route: PackedInt64Array = (obs.get("routes", {}) as Dictionary).get(cid, PackedInt64Array())
	add_child(_title(_tr("command.movement.title")))
	if int(me["engagement"]) >= 0:
		add_child(_dim_label(_tr("command.movement.in_battle")))
	else:
		add_child(_dim_label(_tr("command.movement.points").format({"spent": int(reach.get("spent", 0)),
			"budget": int(reach.get("budget", 0))})))
	if not route.is_empty():
		var clear := Button.new()
		clear.text = _tr("command.route.clear").format({"n": route.size(), "es": "" if route.size() == 1 else "es"})
		clear.pressed.connect(route_clear_requested.emit)
		add_child(clear)
	for det: Dictionary in obs.get("detachments", []):
		if int(det["player"]) != player or int(det["engagement"]) >= 0 or int(det["plot"]) == int(me["plot"]):
			continue
		var n := (det.get("squads", []) as Array).size()
		if n == 0:
			continue
		var what := _tr("command.detach.what").format({"band": band_word(det), "hex": EventText.hex(int(det["plot"]), client.rules),
			"n": n, "s": "" if n == 1 else "s"})
		if int(det.get("dest_commander", -1)) == cid:
			add_child(_dim_label(_tr("command.detach.on_its_way").format({"what": what})))
			continue
		var b := Button.new()
		b.text = _tr("command.detach.call").format({"what": what})
		b.tooltip_text = _tr("command.detach.call_tip")
		b.pressed.connect(rally_requested.emit.bind(int(det["id"]), -1, cid, what))
		add_child(b)


## What the commander can do where its route ends (GDD 02 §2.9): the
## planned activity, and a button per option the hex offers (recruit a
## squad, hire a commander, refit, convert, battle). Costs are paid when
## the turn resolves.
func _activity_info(me: Dictionary, obs: Dictionary) -> void:
	if int(me["engagement"]) >= 0:
		return
	var cid := int(me["id"])
	var route: PackedInt64Array = (obs.get("routes", {}) as Dictionary).get(cid, PackedInt64Array())
	var dest := int(me["plot"]) if route.is_empty() else route[route.size() - 1]
	var planned: Dictionary = (obs.get("activities", {}) as Dictionary).get(cid, {})
	var buttons: Array[Button] = []
	for f: Dictionary in client.inspect_plot(dest).get("features", []):
		var acts: PackedStringArray = f["activities"]
		for r: Dictionary in f.get("recruits", []):
			buttons.append(_activity_button("recruit", String(r["id"]), _tr("command.activity.recruit").format({"name": r["name"], "cost": int(r["cost"])}), planned))
		for h: Dictionary in f.get("hires", []):
			var trait_name := String(h.get("trait", ""))
			buttons.append(_activity_button("hire", String(h["id"]), _tr("command.activity.hire").format({"name": String(h["name"]).to_lower(),
				"trait": "" if trait_name.is_empty() else ", " + trait_name, "cost": int(h["cost"])}), planned))
		for a in acts:
			if a != "recruit" and a != "hire":
				buttons.append(_activity_button(a, "", _tr("command.activity.button").format({"activity": a.capitalize(), "site": f["name"]}), planned))
	if buttons.is_empty() and planned.is_empty():
		return
	add_child(_title(_tr("command.activity.title").format({"hex": EventText.hex(dest, client.rules)})))
	add_child(_dim_label(_tr("command.activity.value").format({"value": int(obs.get("value", 0))})))
	for b in buttons:
		add_child(b)
	if not planned.is_empty():
		var clear := Button.new()
		clear.text = _tr("command.activity.cancel").format({"activity": String(planned["activity"])})
		clear.pressed.connect(activity_requested.emit.bind("", ""))
		add_child(clear)


func _activity_button(activity: String, option: String, text: String, planned: Dictionary) -> Button:
	var b := Button.new()
	var chosen := String(planned.get("activity", "")) == activity and String(planned.get("option", "")) == option
	b.text = ("✓ " if chosen else "") + text
	b.disabled = chosen
	b.pressed.connect(activity_requested.emit.bind(activity, option))
	return b


## The selected commander's army: every squad, whether it fights, and a
## garrison on its hex it can pick up (sw-ip8.7).
func _army_info(me: Dictionary, obs: Dictionary) -> void:
	var r := client.rules
	var army: Array = me.get("army", [])
	var fighting := {}
	for id: int in me.get("battleforce", []):
		fighting[id] = true
	var cap: int = r.cm_army_cap[int(me["tmpl"])]
	var others := army.filter(func(q: Dictionary) -> bool: return not bool(q.get("own", false)))
	add_child(_title(_tr("command.army.title").format({"id": int(me["id"]) & 0xffff, "have": others.size(), "cap": cap})))
	# Its personality (sw-l1su.40, arena 03 §8 item 1), read before battle.
	var tr := r.trait_of(int(me["tmpl"]))
	if not tr.is_empty():
		add_child(_dim_label("%s: %s" % [tr["name"], tr["text"]]))
	for q: Dictionary in army:
		add_child(UiTheme.label(_tr("command.army.squad").format({"name": EventText.squad_name(r.squad_ids[int(q["tmpl"])]),
			"own": _tr("command.army.own") if bool(q.get("own", false)) else "",
			"alive": int(q["alive"]), "size": int(q["size"]),
			"force": _tr("command.army.battleforce") if fighting.has(int(q["id"])) else ""}),
			"SmallLabel" if fighting.has(int(q["id"])) else "SmallDimLabel"))
	if int(me["engagement"]) >= 0 or not client.is_planning():
		return
	for det: Dictionary in obs.get("detachments", []):
		if int(det["player"]) != player or int(det["plot"]) != int(me["plot"]) or int(det["engagement"]) >= 0:
			continue
		var sq: Array = det.get("squads", [])
		if sq.is_empty():
			continue
		var b := Button.new()
		b.text = _tr("command.army.pick_up").format({"n": sq.size(), "s": "" if sq.size() == 1 else "s", "band": band_word(det)})
		b.disabled = others.size() >= cap
		b.pressed.connect(pick_up_requested.emit.bind(int(det["id"])))
		add_child(b)


## A selected garrison or convoy of the player's (sw-kys.8): its squads,
## where it is going, and Halt. It moves like a commander, but takes no
## hexes and does no activities.
func _detachment_info(obs: Dictionary) -> void:
	var me := {}
	for d: Dictionary in obs.get("detachments", []):
		if int(d["id"]) == detachment:
			me = d
	if me.is_empty():
		return
	var r := client.rules
	var convoy := bool(me["convoy"])
	add_child(_title(_tr("command.detach.title").format({"band": band_word(me).capitalize(), "id": detachment & 0xffff,
		"hex": EventText.hex(int(me["plot"]), r)})))
	for q: Dictionary in me.get("squads", []):
		add_child(_dim_label(_tr("command.detach.squad").format({"name": EventText.squad_name(r.squad_ids[int(q["tmpl"])]),
			"alive": int(q.get("alive", 0)), "size": int(q.get("size", 0))})))
	var route: PackedInt64Array = (obs.get("convoy_routes", {}) as Dictionary).get(detachment, PackedInt64Array())
	if int(me.get("dest_commander", -1)) >= 0:
		add_child(_dim_label(_tr("command.detach.heading_commander").format({"name": EventText.commander(int(me["dest_commander"]))})))
	elif int(me.get("dest_plot", -1)) >= 0:
		add_child(_dim_label(_tr("command.detach.heading_hex").format({"hex": EventText.hex(int(me["dest_plot"]), r),
			"rest": "" if route.is_empty() else _tr("command.detach.hexes_to_go").format({"n": route.size(), "es": "" if route.size() == 1 else "es"})})))
	else:
		add_child(_dim_label(_tr("command.detach.holding")))
	if me.has("sight"):
		add_child(_dim_label(sight_text(me["sight"])))
	add_child(_dim_label(_tr("command.detach.moves").format({"n": r.convoy_mp})))
	if convoy and int(me["engagement"]) < 0 and client.is_planning():
		var halt := Button.new()
		halt.text = _tr("command.detach.halt_here")
		halt.pressed.connect(rally_requested.emit.bind(detachment, -1, -1, "convoy %d" % (detachment & 0xffff)))
		add_child(halt)


## A selected hex: what the player knows is there, garrisons and convoys
## included.
func _hex_info(obs: Dictionary) -> void:
	var p := plot
	if p < 0:
		return
	var r := client.rules
	add_child(_title(_tr("command.hex.title").format({"hex": EventText.hex(p, r)})))
	for c: Dictionary in obs.get("contacts", []):
		if int(c["plot"]) == p:
			add_child(_dim_label(HexCard.contact_line(c, r, player, int(obs.get("turn", 0)))))
	var plot: Dictionary = (obs.get("plots", {}) as Dictionary).get(p, {})
	var from_afar := plot.is_empty() and (obs.get("surveyed", {}) as Dictionary).has(p)
	if from_afar:
		plot = obs["surveyed"][p]
	if plot.is_empty():
		add_child(_dim_label(_tr("command.hex.unexplored")))
		return
	for f: Dictionary in plot.get("features", []):
		_feature_row(f, p, obs)
	if from_afar:
		add_child(_dim_label(_tr("command.hex.surveyed")))
		return
	for det: Dictionary in obs.get("detachments", []):
		if int(det["plot"]) != p:
			continue
		var sq: Array = det.get("squads", [])
		var what := band_word(det)
		if int(det["player"]) == player:
			var names := sq.map(func(q: Dictionary) -> String: return EventText.squad_name(r.squad_ids[int(q["tmpl"])]))
			var dest := ""
			if int(det.get("dest_commander", -1)) >= 0:
				dest = _tr("command.hex.dest_to").format({"name": EventText.commander(int(det["dest_commander"]))})
			elif int(det.get("dest_plot", -1)) >= 0:
				dest = _tr("command.hex.dest_to").format({"name": EventText.hex(int(det["dest_plot"]), r)})
			add_child(_dim_label(_tr("command.hex.your_det").format({"what": what, "dest": dest,
				"names": ", ".join(names) if not names.is_empty() else _tr("command.hex.empty")})))
			if int(det["engagement"]) < 0 and client.is_planning() and not names.is_empty():
				var row := HBoxContainer.new()
				var send := Button.new()
				send.text = _tr("command.detach.send_to").format({"what": what})
				send.tooltip_text = _tr("command.detach.send_to_tip")
				send.pressed.connect(target_armed.emit.bind("rally", int(det["id"]), "the " + what))
				row.add_child(send)
				if bool(det["convoy"]):
					var halt := Button.new()
					halt.text = _tr("command.detach.halt")
					halt.pressed.connect(rally_requested.emit.bind(int(det["id"]), -1, -1, "the " + what))
					row.add_child(halt)
				add_child(row)
		else:
			add_child(_dim_label("  %s %s" % [EventText.side(int(det["player"]), player), what]))
	if not plot.get("visible", true):
		add_child(_dim_label(_tr("command.hex.last_seen")))


## One feature of the selected hex (sw-63wt.7, U1Q23): a row that selects
## it (hover rings it on the map), with a producing own site's rally point
## buttons on the same row. The selected one lists what it does below
## (HexCard.feature_lines), and "last seen" when out of sight.
func _feature_row(f: Dictionary, p: int, obs: Dictionary) -> void:
	var r := client.rules
	var fid := int(f["id"])
	var t := int(f["tmpl"])
	var name := r.hf_names[t] if t >= 0 and t < r.hf_names.size() else "feature"
	var owner := int(f.get("owner", 0))
	var chosen := fid == feature
	var row := HBoxContainer.new()
	var pick := Button.new()
	pick.flat = not chosen
	pick.toggle_mode = true
	pick.button_pressed = chosen
	pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.text = "%s%s%s" % ["▸ " if chosen else "  ", name, "" if owner <= 0 else " · " + EventText.side(owner, player)]
	pick.tooltip_text = _tr("command.feature.select_tip") if not chosen else _tr("command.feature.selected_tip")
	pick.set_meta(SELECT_ROW, true)
	pick.pressed.connect(feature_selected.emit.bind(fid, p))
	pick.mouse_entered.connect(feature_hovered.emit.bind(fid))
	pick.mouse_exited.connect(feature_hovered.emit.bind(-1))
	row.add_child(pick)
	_rows[fid] = pick
	add_child(row)
	var producing := (obs.get("production", {}) as Dictionary).has(fid)
	# A rally point is set for a producing site, or any own site that allows one.
	var rallies := client.rules.has_owner_action(t, "rally") and int(f.get("owner", 0)) == player
	if (producing or rallies) and client.is_planning() and not client.locked():
		_line_buttons(fid, name, obs, row)
	_paint_row(fid)
	if not chosen:
		return
	var info := client.inspect_feature(fid)
	var detail := HexCard.feature_lines(info, r, player) if not info.is_empty() else []
	for l: Array in detail.slice(1):
		add_child(_dim_label("    " + String(l[0])))
	for l: Array in HexCard.selection_notes(info, player, int(obs.get("turn", -1))):
		add_child(_dim_label("    " + String(l[0])))
	if producing and client.is_planning():
		add_child(_dim_label(_tr("command.feature.rally_hint")))
	_owner_block(info)


## The selected owned feature's owner actions (U1Q24, sw-63wt.10): each
## planned buy as a pending line with its own Cancel, a button per buy
## option (its price with the remote markup, or the reason it can't be
## bought now), the output choices and the rally point. Only the owner sees
## them, and a replay shows none. During playback the buttons are disabled
## with the reason (locked_reason, through _lock).
func _owner_block(info: Dictionary) -> void:
	if info.is_empty() or int(info["owner"]) != player or client.locked():
		return
	var fid := int(info["id"])
	var actions: Array = info.get("actions", [])
	var buys: Array = info.get("buys", [])
	if actions.is_empty() and buys.is_empty():
		return
	add_child(_title(_tr("command.owner.title")))
	if not locked_reason.is_empty():
		add_child(_dim_label(_tr("command.owner.off").format({"reason": locked_reason.to_lower()})))
	for i in buys.size():
		var b: Dictionary = buys[i]
		var row := HBoxContainer.new()
		var line := _dim_label(_tr("command.owner.planned_buy").format({"name": b["name"], "price": int(b["price"])}))
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(line)
		var cancel := Button.new()
		cancel.text = _tr("command.owner.cancel")
		cancel.tooltip_text = _tr("command.owner.cancel_tip")
		cancel.pressed.connect(owner_buy_cancel_requested.emit.bind(fid, i))
		row.add_child(cancel)
		add_child(row)
	for a: Dictionary in actions:
		match String(a["action"]):
			"buy", "hire":
				var act := String(a["action"])
				var buy := Button.new()
				buy.text = _tr("command.owner." + act).format({"name": a["name"], "price": int(a["price"]),
					"cost": int(a["cost"]), "markup": int(a["markup"])})
				buy.disabled = not String(a["reason"]).is_empty()
				buy.tooltip_text = _tr("command.owner.%s_tip" % act) if not buy.disabled else String(a["reason"]).capitalize()
				buy.pressed.connect(owner_action_requested.emit.bind(fid, act, String(a["option"])))
				add_child(buy)
				if buy.disabled:
					add_child(_dim_label(_tr("command.owner.cant_buy").format({"reason": a["reason"]})))
			"output":
				var turns := int(a["turns"])
				var out := Button.new()
				out.text = _tr("command.owner.output").format({"check": "✓ " if bool(a["selected"]) else "", "name": a["name"],
					"turns": turns, "s": "" if turns == 1 else "s", "cost": int(a["cost"])})
				out.disabled = bool(a["selected"])
				out.pressed.connect(owner_action_requested.emit.bind(fid, "output", String(a["option"])))
				add_child(out)
			"rally":
				add_child(_dim_label(_tr("command.owner.rally").format({"where": _line_where(info.get("line", {}))})))


## Where a supply line sends its output ("stays here as a garrison" if none).
func _line_where(line: Dictionary) -> String:
	if int(line.get("commander", -1)) >= 0:
		return _tr("command.line.goes_to").format({"name": EventText.commander(int(line["commander"]))})
	if int(line.get("plot", -1)) >= 0:
		return _tr("command.line.goes_to").format({"name": EventText.hex(int(line["plot"]), client.rules)})
	return _tr("command.line.stays")


## A feature's rally point: where its output is sent (a line under the
## row), and the buttons to set or clear it on its row.
func _line_buttons(fid: int, name: String, obs: Dictionary, row: HBoxContainer) -> void:
	var line: Dictionary = (obs.get("supply_lines", {}) as Dictionary).get(fid, {})
	var where := _line_where(line)
	var send := Button.new()
	send.text = _tr("command.line.set")
	send.tooltip_text = _tr("command.line.set_tip")
	send.pressed.connect(target_armed.emit.bind("line", fid, _tr("command.line.makes_payload").format({"name": name})))
	row.add_child(send)
	if not line.is_empty():
		var clear := Button.new()
		clear.text = _tr("command.line.clear")
		clear.pressed.connect(supply_line_requested.emit.bind(fid, -1, -1, name))
		row.add_child(clear)
	var makes := (obs.get("production", {}) as Dictionary).has(fid)
	add_child(_dim_label(_tr("command.line.detail").format({"what": _tr("command.line.makes_label") if makes else _tr("command.line.rally_label"), "where": where})))


## Highlights a feature's row from outside (its site hovered on the map;
## -1 clears), without rebuilding the panel.
func set_hover_feature(fid: int) -> void:
	var was := _hover_feature
	_hover_feature = fid
	_paint_row(was)
	_paint_row(fid)


func _paint_row(fid: int) -> void:
	var b: Button = _rows.get(fid)
	if b != null and is_instance_valid(b):
		b.modulate = Color(1.25, 1.2, 0.9) if fid == _hover_feature and fid != feature else Color.WHITE


## Whether a feature row is lit as hovered (tests).
func row_hovered(fid: int) -> bool:
	return _rows.has(fid) and fid == _hover_feature


func _dim_label(text: String) -> Label:
	return UiTheme.label(text, "SmallDimLabel", true)


func _title(text: String) -> GlossaryLabel:
	var l := GlossaryLabel.new()
	l.glossary = glossary
	l.theme_type_variation = &"DimLabel"
	l.set_linked(text)
	return l


## "Sight 4 (caravan 3, scout team +1)": a band's sight with its terms
## (OverworldStats.sight); payload terms carry a sign.
static func sight_text(sight: Dictionary) -> String:
	var parts := PackedStringArray()
	for t: Dictionary in sight.get("terms", []):
		var name := String(t["name"]).to_lower()
		parts.append("%s +%d" % [name, int(t["amount"])] if bool(t.get("payload", false)) else "%s %d" % [name, int(t["amount"])])
	var text := _tr("command.sight.value").format({"n": int(sight["value"])})
	if not parts.is_empty():
		text += _tr("command.sight.terms").format({"terms": ", ".join(parts)})
	return text + "."


## "convoy" for a caravan (moving or halted, U1Q27), else "garrison".
static func band_word(det: Dictionary) -> String:
	if det.has("band"):
		return "convoy" if String(det["band"]) == OverworldRules.BAND_CARAVAN else "garrison"
	return "convoy" if bool(det.get("convoy", false)) else "garrison"
