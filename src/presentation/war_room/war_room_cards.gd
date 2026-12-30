class_name WarRoomCards
extends RefCounted
## The war room's hover and squad cards (sw-4upn.10): what sits on the hovered
## hex and the pinned squad card, read through the client.

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


## The card for the hex under the cursor: what the player knows is there
## (HexCard, from inspect_plot), beside the hex, in a PinCard: it stays while
## hovered, on the way to it, while Alt is held or once middle-click locked,
## so its buttons (orders for an own site) can be reached. None over unknown
## ground or in battles; overworld playback keeps it (sw-bafi.9).
func refresh_hover_card() -> void:
	if room.ui == null or room._hex_card == null:
		return
	room._sync_ui_context()
	var over := room.ui.context == &"overworld" or (room.ui.context == &"playback" and room.contexts.focus == ViewContexts.OVERWORLD)
	var info := room.client.inspect_plot(room._hover_plot, room.playback.obs() if room.playing() else {}) if room._hover_plot >= 0 and over else {}
	var key := "hex:%d" % room._hover_plot if bool(info.get("known", false)) else ""
	if key != room._hex_key and not room._hex_key.is_empty():
		room._hex_card.hide_for(room._hex_key)
	room._hex_key = key
	if key.is_empty():
		return
	room._hex_card.show_for(key, room._main.plot_rect(room._hover_plot), hex_content(info))


## What a hover card keeps off where it can (PinCard `avoid`): a dialogue, what
## the route under the pointer costs, and the panels.
func in_the_way() -> Array:
	var out: Array = []
	if room._dialogue_panel != null and room._dialogue_panel.visible:
		out.append(room._dialogue_panel.get_global_rect())
	var cost := room._main.labels.where("route")
	if cost.has_area():
		out.append(room._main.get_global_transform() * cost)
	if room.layout.frames != null:
		for r: Rect2 in room.layout.frames.shown():
			out.append(room.layout.frames.get_global_transform() * r)
	return out


## A hex card's content: the card, then a button for each of the player's
## own sites there, which selects it (its buy, make and rally orders show in
## the Selection panel).
func hex_content(info: Dictionary) -> Control:
	var col := VBoxContainer.new()
	col.theme_type_variation = &"TightGap"
	col.add_child(HexCard.build(info, room.client.names, room.player))
	for f: Dictionary in info.get("features", []):
		if int(f.get("owner", 0)) != room.player or room.replay != null:
			continue
		var b := Button.new()
		b.text = WarRoom._tr("warroom.site.orders").format({"name": str(f["name"])})
		b.tooltip_text = WarRoom._tr("warroom.site.orders.tip")
		b.theme_type_variation = &"CompactButton"
		b.pressed.connect(room.select_feature.bind(int(f["id"]), int(info["plot"])))
		col.add_child(b)
	return col


## The card for the squad under the cursor in a battle (GDD 08 §8.3a): when
## no squad is selected to compare it with (the relation tip shows then) and
## it is not the one the Squad panel already shows.
func refresh_squad_card() -> void:
	if room._squad_card == null or room.contexts == null:
		return
	var eid := room.contexts.focus
	var id := room._hovered
	var key := ""
	if id >= 0 and eid != ViewContexts.OVERWORLD and room.client.has_battle(eid) and not room._relation_on and id != room.card_squad():
		key = "squad:%d:%d" % [eid, id]
	if key != room._squad_key and not room._squad_key.is_empty():
		room._squad_card.hide_for(room._squad_key)
	room._squad_key = key
	if key.is_empty():
		return
	var at := squad_at_moment(eid, id)
	if (at["squad"] as Dictionary).is_empty():
		return
	var r: BattleRules = at["rules"]
	var ctx := {"rules": r, "weapon_names": room.battle_panel.weapon_names(r), "glossary": room.glossary}
	# The short card: who, how strong, doing what, pools and reach. The whole
	# card (weapons, units) is a click away in the Squad panel.
	room._squad_card.show_for(key, room._main.squad_rect(id), SquadCard.build(at["squad"], {}, room.player, r.tps if r != null else Timing.BEATS_PER_S, false, ctx))


## A squad as the player sees it now: the end of the turn, or during
## playback the moment shown. {squad, insp, rules}.
func squad_at_moment(eid: int, id: int) -> Dictionary:
	var r := room._battle_rules(eid)
	return {"squad": room._squad_obs(eid, id) if id >= 0 else {}, "insp": room._inspect(eid, id), "rules": r}


## "Pin" on a hover card: what it shows becomes a small panel of its own,
## near where the card was (GDD 08 §8.3a), until its close button.
func pin_card(key: Variant, card: PinCard) -> void:
	if room.layout == null or room.layout.frames == null:
		return
	var at := card.card_rect().position
	var content := card.take_content()
	if content == null:
		return
	var k := str(key)
	var title := WarRoom._tr("warroom.card.title")
	var view := "overworld"
	if k.begins_with("hex:"):
		title = WarRoom._tr("warroom.card.hex").format({"place": room.client.names.heading(int(k.get_slice(":", 1))), "turn": room.client.turns_resolved() + 1})
	elif k.begins_with("squad:"):
		var sq := room._squad_obs(int(k.get_slice(":", 1)), int(k.get_slice(":", 2)))
		title = WarRoom._tr("warroom.card.squad").format({"name": str(sq.get("name", WarRoom._tr("warroom.card.squad.fallback"))), "turn": room.client.turns_resolved() + 1})
		view = "battle"
	room.layout.frames.add_pinned(title, content, at, view)
	if card.is_shown():
		card.dismiss()
