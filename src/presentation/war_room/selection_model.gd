class_name SelectionModel
extends RefCounted
## What the Selection panel says about what is selected on the overworld
## (sw-mv0m.4): a commander, a band (a garrison or a caravan), or a hex with its
## sites. Each is the view model of a panel spec in data/ui/panels, which "spec"
## names. It only reads the match, through its GameClient; what a control does
## is the spec's action, and WarRoomActions carries that out.

## The preset list's entry for squads picked one by one (no preset of its own).
const HAND := "hand"

var client: GameClient
var names: MapNames
var rules: OverworldRules
var obs: Dictionary
## Why nothing can be ordered right now ("" when it can).
var lock: String = ""


## `seen`: the player's observation, if the caller has it already.
func _init(c: GameClient, seen: Dictionary = {}, locked: String = "") -> void:
	client = c
	names = c.names
	rules = c.rules
	obs = seen if not seen.is_empty() else c.observe()
	lock = locked


## The selected commander, else the selected band, else the selected hex (-1
## for none of each), as a model; {} when nothing is selected.
func of(commander_id: int, plot: int, band_id: int = -1, site: int = -1) -> Dictionary:
	if commander_id >= 0:
		return commander(commander_id)
	return band(band_id) if band_id >= 0 else hex(plot, site)


# --- a commander ------------------------------------------------------------------

## Its army (who fights), its way, what the site at the end of it offers, and
## who can come to it.
func commander(cid: int) -> Dictionary:
	var me := _find("commanders", cid)
	if me.is_empty():
		return {}
	var t := int(me["tmpl"])
	var fights := int(me["engagement"]) >= 0
	var ready := client.is_planning() and not fights
	var style := rules.trait_of(t)
	var out := {"spec": "selection_commander", "id": cid, "kind": "commander", "template": rules.commander_ids[t], "name": names.commander(cid),
		"heading": Words.say("command.army.title", {"name": names.commander(cid), "rank": MapNames.within(names.rank(t, cid))}),
		"trait": "" if style.is_empty() else "%s: %s" % [style["name"], style["text"]],
		"held": Words.say("command.movement.in_battle") if fights else ""}
	out.merge(_army(me, ready))
	if ready:
		out.merge(_way(cid))
		out["offers"] = _offers(cid)
		out["pickups"] = _pickups(me)
		var help := _bands_elsewhere(me) + _supplies(cid)
		out["help"] = help
		out["help_count"] = str(help.size())
	return out


## The squads as chips, lit when they would fight; who chooses them.
func _army(me: Dictionary, ready: bool) -> Dictionary:
	var fighting := {}
	for id: int in me.get("battleforce", []):
		fighting[id] = true
	var army: Array = me.get("army", [])
	var others := army.filter(func(q: Dictionary) -> bool: return not bool(q.get("own", false)))
	var in_battle := int(me["engagement"]) >= 0
	var chips := []
	for q: Dictionary in army:
		var on: bool = fighting.has(int(q["id"]))
		var why := ""
		if in_battle:
			why = Words.say("command.chip.in" if on else "command.chip.reserve")
		elif not ready:
			why = Words.say("command.later")
		var c := _chip(q, Words.say("command.chip.fights" if on else "command.chip.stays") if ready else "")
		c.merge({"on": on, "to": not on, "why": why})
		chips.append(c)
	var plan: Dictionary = me.get("battleforce_plan", {})
	var by_hand: bool = not (plan.get("squads", PackedInt64Array()) as PackedInt64Array).is_empty()
	var preset := String(plan.get("preset", ""))
	var alone := preset == OverworldBattleforce.NONE and bool(plan.get("lead", true))
	var presets := [{"text": Words.say("command.battleforce.strongest"), "value": ""},
		{"text": Words.say("command.battleforce.alone" if alone else "command.battleforce.none"), "value": OverworldBattleforce.NONE}]
	for pid in rules.preset_ids:
		presets.append({"text": String(pid).trim_prefix("preset_").capitalize(), "value": String(pid)})
	if by_hand:
		presets.push_front({"text": Words.say("command.battleforce.hand"), "value": HAND})
	return {"chips": chips, "army": Words.say("command.army.squads" if others.size() == army.size() else "command.army.squads.own",
			{"have": others.size(), "cap": rules.cm_army_cap[int(me["tmpl"])]}),
		"fighting": _force(army, fighting) if ready else "",
		"presets": presets if ready else [], "preset": HAND if by_hand else preset}


## How much of what may fight at once would ("2 of 3 squads fight, strength 24 of
## 30"): both caps, so a squad that no longer fits is no surprise.
func _force(army: Array, fighting: Dictionary) -> String:
	var used := 0
	for q: Dictionary in army:
		used += strength(q) if fighting.has(int(q["id"])) else 0
	return Words.say("command.fights" if rules.bf_cap_value <= 0 else "command.fights.strength",
		{"n": fighting.size(), "cap": rules.bf_cap_squads, "used": used, "most": rules.bf_cap_value})


## A squad's strength as the battleforce caps count it (OverworldBattleforce).
func strength(q: Dictionary) -> int:
	@warning_ignore("integer_division")
	return rules.sq_value[int(q["tmpl"])] * int(q["alive"]) / maxi(int(q["size"]), 1)


## How far it goes this turn, and what clears its route.
func _way(cid: int) -> Dictionary:
	var reach := client.reach(cid)
	var budget := int(reach.get("budget", 0))
	var spent := int(reach.get("spent", 0))
	var route := _route(cid)
	return {"movement": {"name": Words.say("command.movement.title"), "frac": float(spent) / maxf(budget, 1.0), "tone": "Accent",
			"text": Words.say("command.movement.points", {"spent": spent, "budget": budget})},
		"route": "" if route.is_empty() else Words.count("command.route.clear", route.size())}


## What it can do where its route ends (GDD 02 §2.9), one row each: lit when
## planned, and pressed again it is not. The rows ask for what the press does.
func _offers(cid: int) -> Dictionary:
	var planned: Dictionary = (obs.get("activities", {}) as Dictionary).get(cid, {})
	var route := _route(cid)
	var dest := int(_find("commanders", cid)["plot"]) if route.is_empty() else route[route.size() - 1]
	var rows := []
	var found := false
	for o: Dictionary in client.activity_offers(cid):
		var on := String(planned.get("activity", "")) == String(o["activity"]) and String(planned.get("option", "")) == String(o["option"])
		found = found or on
		rows.append({"text": _offer_text(o), "on": on, "do": "" if on else o["activity"], "with": "" if on else o["option"],
			"why": "" if on or String(o["why"]).is_empty() else MapNames.sentence(o["why"]) + ".",
			"tip": Words.say("command.activity.planned_tip" if on else "command.activity.tip")})
	if not planned.is_empty() and not found:  # its route was changed since
		rows.push_front({"text": Words.say("command.activity.off_route", {"what": _offer_text(planned)}), "on": true, "do": "", "with": "",
			"why": "", "tip": Words.say("command.activity.planned_tip")})
	return {} if rows.is_empty() else {"heading": MapNames.sentence(names.at(dest)), "rows": rows}


func _offer_text(o: Dictionary) -> String:
	var option := String(o.get("option", ""))
	var what := ""
	match String(o["activity"]):
		"recruit":
			what = Words.say("command.activity.recruit", {"name": MapNames.a(names.kind(option))})
		"hire":
			var cm := rules.commander_index(option)
			var style := String(rules.trait_of(cm).get("name", ""))
			what = Words.say("command.activity.hire", {"name": MapNames.a(names.rank(cm)), "trait": "" if style.is_empty() else ", " + style})
		_:
			what = Words.say("command.activity." + String(o["activity"]), {"site": MapNames.within(o.get("site", names.kind(-1)))})
	return what if int(o.get("cost", 0)) <= 0 else Words.say("command.priced", {"what": what, "cost": int(o["cost"])})


## The player's bands on its hex whose squads can join its army (sw-ip8.7).
func _pickups(me: Dictionary) -> Array:
	var out := []
	var army: Array = me.get("army", [])
	var full := army.filter(func(q: Dictionary) -> bool: return not bool(q.get("own", false))).size() >= rules.cm_army_cap[int(me["tmpl"])]
	for det in _own_bands():
		if int(det["plot"]) == int(me["plot"]):
			out.append({"text": Words.count("command.army.pick_up", (det["squads"] as Array).size(), {"band": names.band(det)}),
				"band": int(det["id"]), "why": Words.say("command.army.full") if full else ""})
	return out


## The player's bands elsewhere: a press calls one here, and again halts it.
func _bands_elsewhere(me: Dictionary) -> Array:
	var out := []
	for det in _own_bands():
		if int(det["plot"]) == int(me["plot"]):
			continue
		var comes := int(det.get("dest_commander", -1)) == int(me["id"])
		var what := Words.count("command.detach.what", (det["squads"] as Array).size(), {"band": names.band(det), "at": names.at(int(det["plot"]))})
		out.append({"text": Words.say("command.detach.on_its_way" if comes else "command.detach.call", {"what": what}), "on": comes,
			"tip": Words.say("command.detach.called_tip" if comes else "command.detach.call_tip"),
			"kind": "band", "id": int(det["id"]), "to": -1 if comes else int(me["id"]), "what": what})
	return out


## The player's sites that make things: a press sends their output here, and
## again lets it stay where it is made.
func _supplies(cid: int) -> Array:
	var out := []
	var lines: Dictionary = obs.get("supply_lines", {})
	var fids: Array = (obs.get("production", {}) as Dictionary).keys()
	fids.sort()
	for fid: int in fids:
		var site := client.feature(fid)
		var what := "%s %s" % [String(site["name"]), names.at(int(site["plot"]))]
		var comes: bool = lines.has(fid) and int(lines[fid]["commander"]) == cid
		out.append({"text": Words.say("command.supply.to_me" if comes else "command.supply.send", {"name": what}), "on": comes,
			"tip": Words.say("command.supply.stop_tip" if comes else "command.supply.tip"),
			"kind": "site", "id": fid, "to": -1 if comes else cid, "what": what})
	return out


# --- a band -----------------------------------------------------------------------

## A garrison or caravan of the player's (sw-kys.8): its squads, where it is
## going, and Halt. It moves like a commander, but takes no hexes.
func band(did: int) -> Dictionary:
	var me := _find("detachments", did)
	if me.is_empty():
		return {}
	var route: PackedInt64Array = (obs.get("convoy_routes", {}) as Dictionary).get(did, PackedInt64Array())
	var going := Words.say("command.detach.holding")
	if int(me.get("dest_commander", -1)) >= 0:
		going = Words.say("command.detach.heading_commander", {"name": names.commander(int(me["dest_commander"]))})
	elif int(me.get("dest_plot", -1)) >= 0:
		going = Words.say("command.detach.heading_hex", {"place": names.place(int(me["dest_plot"])),
			"rest": "" if route.is_empty() else Words.count("command.detach.hexes_to_go", route.size())})
	var ready := int(me["engagement"]) < 0 and client.is_planning()
	return {"spec": "selection_band", "id": did, "kind": "band", "heading": MapNames.sentence("%s %s" % [names.band(me), names.at(int(me["plot"]))]),
		"chips": (me.get("squads", []) as Array).map(func(q: Dictionary) -> Dictionary: return _chip(q)),
		"going": going, "sight": sight_text(me["sight"]) if me.has("sight") else "",
		"moves": Words.say("command.detach.moves", {"n": rules.convoy_mp}),
		"what": Words.say("command.detach.this", {"band": names.band(me)}),
		"ready": ready, "halts": ready and bool(me["convoy"])}


## "Sight 4 (caravan 3, scout team +1)": a band's sight with its terms
## (OverworldStats.sight); payload terms carry a sign.
static func sight_text(sight: Dictionary) -> String:
	var parts := PackedStringArray()
	for t: Dictionary in sight.get("terms", []):
		var name := String(t["name"]).to_lower()
		parts.append("%s +%d" % [name, int(t["amount"])] if bool(t.get("payload", false)) else "%s %d" % [name, int(t["amount"])])
	return Words.say("command.sight.value", {"n": int(sight["value"])}) + ("" if parts.is_empty() else Words.say("command.sight.terms", {"terms": ", ".join(parts)})) + "."


# --- an army (sw-iqz6.2) ------------------------------------------------------------

## The army window of a commander ("commander") or a band ("band"): who leads
## it, its War Chest, and one row per squad (chip, name, units, strength, items,
## a Details button). An army the player may not see in full (an enemy's) says
## only what the observation tells: its name and how many squads it has. {} for
## one not in sight.
func army(kind: String, id: int) -> Dictionary:
	var me := _find("commanders" if kind == "commander" else "detachments", id)
	if me.is_empty():
		return {}
	var squads: Array = me.get("army" if kind == "commander" else "squads", [])
	var known := me.has("army") or me.has("squads")
	var out := {"spec": "army_window", "kind": kind, "id": id, "known": known}
	if kind == "commander":
		var t := int(me["tmpl"])
		var style := rules.trait_of(t)
		out.merge({"template": rules.commander_ids[t],
			"heading": Words.say("army.title.commander", {"name": names.commander(id), "rank": MapNames.within(names.rank(t, id))}),
			"trait": "" if style.is_empty() else "%s: %s" % [style["name"], style["text"]]})
	else:
		out["heading"] = MapNames.sentence(Words.say("army.title.band", {"band": names.band(me)}))
	if not known:
		out["note"] = Words.say("army.unknown")
		return out
	if kind == "commander":
		out["details"] = String(_army(me, false)["army"])
		var chest := []
		for x: Dictionary in me.get("chest", []):
			chest.append({"text": Words.say("army.chest.row", {"name": x["name"], "count": int(x["count"]), "slot": x["slot"]})})
		out["chest"] = chest
		out["has_chest"] = true
		out["chest_empty"] = Words.say("army.chest.empty") if chest.is_empty() else ""
	else:
		out["details"] = Words.count("army.details.band", squads.size(), {"sight": sight_text(me["sight"]) if me.has("sight") else ""})
	var rows := []
	for q: Dictionary in squads:
		rows.append({"id": int(q["id"]), "chip": [_chip(q)], "name": names.squad(q), "line": squad_line(q)})
	out["rows"] = rows
	out["count"] = Words.count("army.count", rows.size())
	return out


## "8 of 10 units · strength 24 · carries Rifles ×2": a squad's row in the army
## window, from its observation entry.
func squad_line(q: Dictionary) -> String:
	var items := PackedStringArray()
	for x: Dictionary in q.get("items", []):
		items.append(Words.say("army.item", {"name": x["name"], "count": int(x["count"])}))
	return Words.say("army.row", {"alive": int(q.get("alive", 0)), "size": int(q.get("size", 0)), "strength": strength(q)}) + 		("" if items.is_empty() else Words.say("army.row.items", {"items": ", ".join(items)}))


## The squads of the army that holds squad `sid` (a commander's army or a
## band's), in its order, so the squad window can step through them; just
## [sid] when no army in the observation holds it.
func army_of_squad(sid: int) -> Array:
	for key: String in ["commanders", "detachments"]:
		for me: Dictionary in obs.get(key, []):
			var ids := []
			for q: Dictionary in me.get("army" if key == "commanders" else "squads", []):
				ids.append(int(q["id"]))
			if ids.has(sid):
				return ids
	return [sid]


## What the squad window says of a squad on the overworld, from its army entry
## (GameClient.inspect_army_squad's "overworld"): what it carries, who leads
## it, what it adds to a band.
func overworld_lines(q: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var items := PackedStringArray()
	for x: Dictionary in q.get("items", []):
		items.append(Words.say("army.item", {"name": x["name"], "count": int(x["count"])}))
	out.append(Words.say("squad.window.items.none") if items.is_empty() else Words.say("squad.window.items", {"items": ", ".join(items)}))
	var lead := int(q.get("led_by", -1))
	if lead >= 0:
		out.append(Words.say("squad.window.led_by", {"name": names.commander(lead)}))
	var adds := adds_on_overworld(int(q.get("tmpl", -1)))
	out.append(Words.say("squad.window.adds.none") if adds.is_empty() else Words.say("squad.window.adds", {"adds": adds}))
	return out


## What a squad of template `t` adds to the band that carries it on the
## overworld ("sight +1, movement +2"), from the rules' table; "" for nothing.
func adds_on_overworld(t: int) -> String:
	var parts := PackedStringArray()
	if t < 0 or t >= rules.sq_ow.size():
		return ""
	for i in OverworldRules.BAND_STATS.size():
		var n := int(rules.sq_ow[t][i]) if i < rules.sq_ow[t].size() else 0
		if n > 0:
			parts.append("%s +%d" % [OverworldRules.BAND_STATS[i].replace("_", " "), n])
	return ", ".join(parts)


# --- a hex ------------------------------------------------------------------------

## What the player knows is on hex `p`: its ground in one line, who is there,
## and a row per site. The site that is selected is opened; so is a hex's only
## one, without being selected: a right click would set its rally point.
func hex(p: int, site: int = -1) -> Dictionary:
	if p < 0:
		return {}
	var info := client.inspect_plot(p, obs)
	var out := {"spec": "selection_hex", "heading": names.heading(p), "notes": [], "bands": [], "sites": []}
	if not bool(info["known"]):
		out["notes"] = contacts(p) + [Words.say("command.hex.unexplored")]
		return out
	var ground := PackedStringArray()
	var sites := []
	for f: Dictionary in info["features"]:
		if is_site(int(f["tmpl"])):
			sites.append(f)
		else:
			ground.append(MapNames.within(f["name"]))
	var cost := int(info["cost"])
	out["ground"] = MapNames.sentence(Words.say("command.hex.ground", {"what": ", ".join(ground),
		"cost": Words.say("hexcard.impassable") if cost < 0 else Words.say("hexcard.cost", {"n": cost})}))
	var notes: Array = out["notes"]
	if bool(info["surveyed"]):
		notes.append(Words.say("hexcard.surveyed"))
	elif not bool(info["visible"]):
		notes.append(Words.say("hexcard.last_seen", {"when": ""}))
	notes.append_array(contacts(p))
	for who: Array in HexCard.present(info, names, client.player):
		if int(who[1]) != client.player:
			notes.append(who[0])
	for det in _own_bands():
		if int(det["plot"]) == p:
			out["bands"].append({"id": int(det["id"]), "text": MapNames.sentence(Words.count("command.hex.band", (det["squads"] as Array).size(), {"band": names.band(det)}))})
	for f: Dictionary in sites:
		out["sites"].append(_site(f, p, int(f["id"]) == site, sites.size() == 1))
	return out


## The hostile forces last seen on hex `p` and out of sight now.
func contacts(p: int) -> Array:
	var out := []
	for c: Dictionary in obs.get("contacts", []):
		if int(c["plot"]) == p:
			out.append(HexCard.contact_line(c, names, client.player, int(obs.get("turn", 0))))
	return out


## Whether a hex feature is a site (a village, a mine), not the ground or a road.
func is_site(t: int) -> bool:
	return String(client.templates.values_of(rules.feature_ids[t]).get("layer", "site")) == "site"


## One site: its row, and when it is open what it does, where its output goes
## and what its owner can order there (U1Q23, U1Q24).
func _site(f: Dictionary, p: int, chosen: bool, alone: bool) -> Dictionary:
	var fid := int(f["id"])
	var owner := int(f["owner"])
	var whose := ""
	if owner > 0:
		whose = Words.say("hexcard.yours") if owner == client.player else names.label(owner, client.player)
	elif bool(f["controllable"]):
		whose = Words.say("hexcard.unclaimed" if owner == 0 else "hexcard.owner_unknown")
	var out := {"id": fid, "plot": p, "on": chosen, "template": rules.feature_ids[int(f["tmpl"])], "name": f["name"],
		"text": "%s  ·  %s" % [f["name"], whose] if not whose.is_empty() else String(f["name"]),
		"tip": Words.say("command.feature.selected_tip" if chosen else "command.feature.select_tip"), "open": chosen or alone}
	if not out["open"]:
		return out
	var info := client.inspect_feature(fid)
	if info.is_empty():
		return out
	out["lines"] = (HexCard.feature_lines(info, names, client.player).slice(1) + HexCard.selection_notes(info, client.player, int(obs.get("turn", -1)))) \
		.map(func(l: Array) -> Dictionary: return {"text": l[0], "tone": l[1]})
	if owner == client.player and not client.locked():
		out.merge(_output_goes(f, info))
		out.merge(_owner_orders(info))
	return out


## Where what an own site makes (or a rally point it has) sends it.
func _output_goes(f: Dictionary, info: Dictionary) -> Dictionary:
	var makes: bool = (obs.get("production", {}) as Dictionary).has(int(f["id"]))
	if not makes and not rules.has_owner_action(int(f["tmpl"]), "rally"):
		return {}
	var to := HexCard.output_to(info, names)
	var ready := client.is_planning()
	return {"line": Words.say("command.line.detail", {"what": Words.say("command.line.makes_label" if makes else "command.line.rally_label"),
			"where": Words.say("command.line.stays") if to.is_empty() else Words.say("command.line.goes_to", {"name": to})}),
		"what": Words.say("command.line.makes_payload", {"name": MapNames.within(f["name"])}), "sends": ready, "sent": ready and not to.is_empty()}


## The owner actions of an own site: planned buys (each with its own Cancel),
## what it sells (its price, or why not), and what it makes.
func _owner_orders(info: Dictionary) -> Dictionary:
	var fid := int(info["id"])
	var buys := []
	for b: Dictionary in info.get("buys", []):
		buys.append({"text": Words.say("command.owner.planned_buy", {"name": b["name"], "price": int(b["price"])}), "id": fid, "nth": buys.size()})
	var sells := []
	var makes := []
	var reasons := PackedStringArray()
	for a: Dictionary in info.get("actions", []):
		var act := String(a["action"])
		var why := EventText.why(String(a["reason"])) if not String(a["reason"]).is_empty() else ""
		if act == "output":
			makes.append({"id": fid, "option": a["option"], "on": bool(a["selected"]), "text": Words.count("command.owner.output", int(a["turns"]), {"name": a["name"], "cost": int(a["cost"])})})
		elif act != "rally":
			sells.append({"id": fid, "do": act, "option": a["option"], "text": Words.say("command.owner." + act, {"name": a["name"],
				"price": int(a["price"]), "cost": int(a["cost"]), "markup": int(a["markup"])}), "tip": Words.say("command.owner.%s_tip" % act),
				"why": MapNames.sentence(why) + "." if not why.is_empty() else ""})
			if not why.is_empty() and not reasons.has(why):
				reasons.append(why)
	if buys.is_empty() and sells.is_empty() and makes.is_empty():
		return {}
	return {"owner": true, "buys": buys, "sells": sells, "makes": makes,
		"cant": "" if reasons.is_empty() or not lock.is_empty() else Words.say("command.owner.cant_buy", {"reason": ", ".join(reasons)}),
		"off": "" if lock.is_empty() else Words.say("command.owner.off", {"reason": lock.to_lower()})}


# --- shared -----------------------------------------------------------------------

## A squad's chip (UiChip): its picture, how much of it is left, and its name
## with `more` in the tooltip.
func _chip(q: Dictionary, more: String = "") -> Dictionary:
	var left := float(q.get("alive", 0)) / maxf(float(q.get("size", 1)), 1.0)
	var tip := Words.say("command.chip.tip", {"name": names.squad(q), "alive": int(q.get("alive", 0)), "size": int(q.get("size", 0)), "strength": strength(q)})
	return {"id": int(q["id"]), "picture": rules.squad_ids[int(q["tmpl"])], "name": names.kind(int(q["tmpl"])), "frac": left,
		"tone": "Good" if left > 0.66 else ("Accent" if left > 0.33 else "Bad"), "mark": "★" if bool(q.get("own", false)) else "",
		"tip": tip if more.is_empty() else "%s\n%s" % [tip, more]}


## The player's bands that are free to go and have squads.
func _own_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for det: Dictionary in obs.get("detachments", []):
		if int(det["player"]) == client.player and int(det["engagement"]) < 0 and not (det.get("squads", []) as Array).is_empty():
			out.append(det)
	return out


func _route(cid: int) -> PackedInt64Array:
	return (obs.get("routes", {}) as Dictionary).get(cid, PackedInt64Array())


func _find(list: String, id: int) -> Dictionary:
	for d: Dictionary in obs.get(list, []):
		if int(d["id"]) == id:
			return d
	return {}
