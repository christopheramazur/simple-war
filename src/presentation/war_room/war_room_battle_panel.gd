class_name WarRoomBattlePanel
extends RefCounted
## The war room's battle panel presenter (sw-4upn.10): the relation tip, the
## comparison of an anchor squad with its target and the orders it offers, all
## read through the client. Selection and hover state stay on the host.

var room: WarRoom


func _init(r: WarRoom) -> void:
	room = r


## The battle panel: the scores, the zones, and the squad card. During
## playback everything in it is the shown moment's, not the end of the
## turn's (sw-ll4.27.3, sw-45su.5).
func refresh_battle_panel() -> void:
	var eid := room.contexts.focus
	if eid == ViewContexts.OVERWORLD or not room.client.has_battle(eid):
		return
	var id := card_squad()
	var r := battle_rules(eid)
	var squad := room._squad_obs(eid, id) if id >= 0 else {}
	var insp := room._inspect(eid, id)
	var ctx := {"rules": r, "weapon_names": weapon_names(r), "glossary": room.glossary}
	var bobs := room._obs_battle(eid)
	if id >= 0 and room._play.is_empty() and int(squad.get("player", -1)) == room.player:
		for p: int in (bobs.get("scores", {}) as Dictionary):
			if p != room.player:  # what an opponent that can see this squad is shown (E2Q12)
				var theirs := room.client.inspect_own_as(p, eid, id)
				if not theirs.is_empty():
					ctx["opponent_insp"] = theirs
				break
	var tps: int = r.tps if r != null else 10
	if room._changed(&"battle_panel", [eid, room.player, r, bobs, squad, insp, ctx.get("opponent_insp", {})]):
		room._battle_box.show_battle(WarRoom.battle_name(eid), bobs, squad, insp, room.player, tps, false, ctx)
	refresh_relation_tip()


## The pair-relation tooltip (sw-bafi.7, U1 C6b): the selected (or inspected)
## squad against the one under the cursor. Planning reads the live relation;
## during playback, the moment shown. The battle view shows it beside the
## cursor (ContextView.set_relation_tip).
func refresh_relation_tip() -> void:
	var eid := room.contexts.focus
	var tip := {}
	if room._hovered >= 0 and eid != ViewContexts.OVERWORLD and room.client.has_battle(eid):
		var playing := not room._play.is_empty()
		var frame := -1
		if playing:
			frame = RelationTip.frame_at((room._play["battles"] as Dictionary).get(eid, {}), float(room._play["t"]))
		tip = RelationTip.for_pair(room.client, eid, playing, frame, relation_anchor(eid), room._hovered, room.glossary)
	room._main.set_relation_tip(tip)
	room._relation_on = not tip.is_empty()


## Weapon display names from the content packages (the rules carry only
## IDs): weapon ID -> name, for the squad card's weapon block.
func weapon_names(r: BattleRules) -> Dictionary:
	var out := {}
	if r == null:
		return out
	for wid: String in r.weapon_index:
		out[wid] = String(room.client.templates.values_of(wid).get("name", wid))
	return out


## The squad whose card is shown: the one clicked, else the first selected,
## else the one under the cursor. -1 if none of them is in sight.
func card_squad() -> int:
	var eid := room.contexts.focus
	if eid == ViewContexts.OVERWORLD:
		return -1
	var pl := room.planner(eid)
	# The hovered squad has a hover card of its own (GDD 08 §8.3a); the panel
	# keeps the clicked or selected one.
	return first_in_sight(eid, [room._inspected, pl.selection[0] if not pl.selection.is_empty() else -1])


## The squad a hovered one is compared with (sw-bafi.7): the inspected squad,
## else the first selected, if it is in sight. Never the hovered one.
func relation_anchor(eid: int) -> int:
	var pl := room.planner(eid)
	return first_in_sight(eid, [room._inspected, pl.selection[0] if not pl.selection.is_empty() else -1])


## The first of `candidates` that is a squad in sight (not destroyed or
## withdrawn) in battle `eid`; -1 if none is.
func first_in_sight(eid: int, candidates: Array) -> int:
	var known := {}
	for sq: Dictionary in room._obs_battle(eid).get("squads", []):
		if not (sq.get("destroyed", false) or sq.get("withdrawn", false)):
			known[sq["id"]] = true
	for id: int in candidates:
		if known.has(id):
			return id
	return -1


## The keyboard's compare (compare_squads, any phase, sw-bafi.8): the anchor
## (inspected, else first selected, in sight) against the squad under the
## cursor, else the nearest squad of the other side.
func compare_keys() -> void:
	var eid := room.contexts.focus
	if eid == ViewContexts.OVERWORLD or not room.client.has_battle(eid):
		return
	var anchor := relation_anchor(eid)
	if anchor < 0:
		note_compare(WarRoom._tr(WarRoom.COMPARE_NEED_KEY))
		return
	open_compare(eid, anchor, compare_target(eid, anchor))


## A right click on squad `hit` during playback (sw-bafi.8): the anchor against
## it, in the comparison menu. Empty ground does nothing; no order is given.
func compare_with(hit: int) -> void:
	var eid := room.contexts.focus
	if hit < 0 or eid == ViewContexts.OVERWORLD or not room.client.has_battle(eid):
		return
	var anchor := relation_anchor(eid)
	if anchor < 0:
		note_compare(WarRoom._tr(WarRoom.COMPARE_NEED_KEY))
		return
	open_compare(eid, anchor, hit)


## Opens the comparison menu for the pair (sw-bafi.8, U1 C7): the facts read as
## the tooltip reads them (planning live, playback at the frame shown), the two
## cards, and the order actions when the pair allows them in Planning. One
## menu at a time: a new one replaces the open one.
func open_compare(eid: int, anchor: int, target: int) -> void:
	if target < 0 or target == anchor:
		note_compare(WarRoom._tr(WarRoom.COMPARE_NONE_KEY))
		return
	var playing := not room._play.is_empty()
	var frame := -1
	if playing:
		frame = RelationTip.frame_at((room._play["battles"] as Dictionary).get(eid, {}), float(room._play["t"]))
	var facts := RelationTip.facts_for(room.client, eid, playing, frame, anchor, target)
	var a_own := squad_player(eid, anchor) == room.player
	var t_own := squad_player(eid, target) == room.player
	# The order goes from the player's squad to the other one.
	var attacker := anchor if a_own else target
	var enemy := target if a_own else anchor
	var orders_ok := false
	var note := ""
	if playing or not room.client.is_planning():
		note = WarRoom.ORDERS_LOCKED_NOTE
	elif a_own == t_own:
		note = WarRoom._tr(WarRoom.COMPARE_SIDE_KEY)
	else:
		orders_ok = true
	var model := RelationMenu.model(squad_title(eid, anchor), squad_title(eid, target), facts, orders_ok, note, anchor)
	var menu := RelationMenu.new()
	menu.setup(model, room.glossary, [card_for(eid, anchor), card_for(eid, target)])
	menu.order_pressed.connect(on_relation_order.bind(eid, attacker, enemy))
	menu.centre_pressed.connect(centre_on_pair.bind(eid, anchor, target))
	var old := room.ui.find(&"relation")
	if old != null:
		old.close()
	room.ui.open(menu)


## An order from the comparison menu: the attacker's order as a right click
## gives it, through the planner (sw-bafi.8). Planning only; the attacker joins
## the selection first if it is not in it.
func on_relation_order(order: StringName, eid: int, attacker: int, enemy: int) -> void:
	if not room._play.is_empty() or not room.client.is_planning():
		room._refuse_orders()
		return
	var pl := room.planner(eid)
	if enemy < 0 or not pl.own_squads().has(attacker):
		return
	if not pl.selection.has(attacker):
		pl.select([attacker])
	if order == RelationMenu.ORDER_ATTACK:
		pl.attack(enemy)
	else:
		pl.move_to(pl.position_of(enemy), false, true)
	room._queue_refresh()


## The camera centres on the pair, keeping its zoom but at least COMPARE_ZOOM
## so the centre means something (sw-bafi.8).
func centre_on_pair(eid: int, a: int, b: int) -> void:
	var centre := (view_pos(eid, a) + view_pos(eid, b)) / 2.0
	room.contexts.set_battle_camera(maxf(room.contexts.zoom, WarRoom.COMPARE_ZOOM), centre)
	room._queue_refresh()


## The squad the keyboard compares an anchor with: the squad under the cursor
## if it is another in sight, else the nearest squad of the other side (-1 if
## there is none).
func compare_target(eid: int, anchor: int) -> int:
	if room._hovered >= 0 and room._hovered != anchor and first_in_sight(eid, [room._hovered]) >= 0:
		return room._hovered
	var side := squad_player(eid, anchor)
	var at := view_pos(eid, anchor)
	var best := -1
	var best_d := INF
	for sq: Dictionary in room._obs_battle(eid).get("squads", []):
		var id: int = sq["id"]
		if int(sq.get("player", -1)) == side or first_in_sight(eid, [id]) < 0:
			continue
		var d := at.distance_squared_to(view_pos(eid, id))
		if d < best_d:
			best_d = d
			best = id
	return best


## A squad and its inspection as the view shows them: at the moment shown during
## playback, else as observed. [squad, insp].
func shown(eid: int, id: int) -> Array:
	return [room._squad_obs(eid, id), room._inspect(eid, id)]


## A squad's card as the battle panel builds it (the comparison menu shows two).
func card_for(eid: int, id: int) -> Control:
	var shown := shown(eid, id)
	var r := battle_rules(eid)
	var ctx := {"rules": r, "weapon_names": weapon_names(r), "glossary": room.glossary}
	return SquadCard.build(shown[0], shown[1], room.player, r.tps if r != null else 10, false, ctx)


## A squad's name for the menu's title, or a placeholder for an unseen one.
func squad_title(eid: int, id: int) -> String:
	var template := String(shown(eid, id)[0].get("template", ""))
	return EventText.squad_name(template) if template != "" else WarRoom._tr("warroom.squad.unknown").format({"id": id})


## The squad's position in metres as the view shows it (origin if unseen).
func view_pos(eid: int, id: int) -> Vector2:
	var sq: Dictionary = shown(eid, id)[0]
	return Vector2(float(sq.get("x", 0)) / Fixed.ONE, float(sq.get("y", 0)) / Fixed.ONE)


## The player the squad belongs to, as observed; -1 if unseen.
func squad_player(eid: int, id: int) -> int:
	return int(room._squad_obs(eid, id).get("player", -1))


func note_compare(text: String) -> void:
	room._hud_note = text
	room._queue_refresh()


## A battle's public rules (its battlefield and terrain), or null.
func battle_rules(eid: int) -> BattleRules:
	return room.client.battle_rules(eid)
