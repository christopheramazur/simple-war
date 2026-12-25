class_name ArenaOverlays
extends RefCounted
## What a Creature Arena seat draws over the shared battle view (sw-3kdx, out
## of the old arena battle screen): the overlay items ArenaSeat.overlay_items hands to
## BattleScreen.show_battle. Read-only over the match and the seat's plan.
##
## items(m, plan, templates, playing) ->
## - "forecast": the coming turn's marks (ArenaForecast laid out as
##   ForecastMarks: paths with HP changes, shooter arrows, lobs, ability uses).
## - "deploy": the deploy arcs and landing pins (ContextView "deploy" format).
## - "intents": one JudgementLayer item per creature on the field.
## - "readings": squad key -> the reading those items were drawn from.
## - "grounds": [{squad, pos, text}] the ground under every creature the player
##   sees, where it does something (TerrainText.plain).
## - "ground": squad key -> ground tag text, for the lineup cards.
## - "chips": opponent key -> matchup chips text, for the lineup cards.
## - "terrain": the battle's rules; "telegraphs": [] (the arena has none).
## While a turn plays (or the match is over) forecast, deploy, intents and
## grounds are empty; readings are the ones the turn was fought on.

static func items(m: ArenaMatch, p: ArenaPlan, templates: TemplateTable, playing: bool) -> Dictionary:
	if m == null or m.run == null:
		return {}
	var live := not playing and not m.is_over()
	var reads := readings(m, p, playing)
	var intents := []
	if not playing:
		for key: String in reads:
			intents.append(layer_item(m, templates, key, p.is_mine(key), reads[key]))
	var ground := {}
	var grounds := []
	var chips := {}
	var seen := _seen(m)
	for pl: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in m.lineup(pl):
			var key := String(c["key"])
			if not c["on_field"]:
				continue
			if pl == ArenaMatch.HUMAN or seen.has(int(m.run.sids.get(key, -1))):
				var tag := ground_tag(m, templates, key)
				ground[key] = tag
				if live and not _on_plain_ground(m, key):
					grounds.append({"squad": int(m.run.sids.get(key, -1)), "pos": m.start_pos(key), "text": tag})
			var ch := matchup_chips(m, templates, key)
			if not ch.is_empty():
				chips[key] = ch
	return {"forecast": forecast_view(m, templates, ArenaForecast.of(m, p.plan, p.plan_switch, p.plan_fills)) if live else {},
		"deploy": deploy(m, p, templates, playing), "intents": intents, "readings": reads, "grounds": grounds,
		"ground": ground, "chips": chips, "terrain": m.state().rules, "telegraphs": []}


## How every creature on the field judges its order (sw-l1su.61): while
## planning, the order it is given now (the opponent's: fighting freely, as
## its handler orders); while a turn plays or once over, what it was fought on.
static func readings(m: ArenaMatch, p: ArenaPlan, playing: bool) -> Dictionary:
	var out := {}
	for pl: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for c: Dictionary in m.lineup(pl):
			if not c["on_field"]:
				continue
			var key: String = c["key"]
			var rd: Dictionary
			if playing or m.is_over():
				rd = m.readings.get(key, {})
			else:
				var want: Dictionary = p.plan.get(key, {"type": ArenaMatch.AUTO}) if pl == ArenaMatch.HUMAN else {"type": ArenaMatch.AUTO}
				rd = m.reading(key, want)
			if not rd.is_empty():
				out[key] = rd
	return out


## The player's sight now: squad ids of the HUMAN side's observation.
static func _seen(m: ArenaMatch) -> Dictionary:
	var seen := {}
	for sq: Dictionary in BattleSession.observe_state(m.state(), ArenaMatch.HUMAN).get("squads", []):
		seen[int(sq["id"])] = true
	return seen


## The deploy arcs (sw-l1su.68) while there is something to place: before
## the first turn, with a switch or a fill planned, or while placing.
## The opponent's arc shows faintly; chosen landing points get a pin. {} none.
static func deploy(m: ArenaMatch, p: ArenaPlan, templates: TemplateTable, playing: bool) -> Dictionary:
	var arcs := []
	var marks := []
	if playing or m.is_over() or not (m.turn == 0 or not p.plan_switch.is_empty()
			or not m.forced_slots(ArenaMatch.HUMAN).is_empty() or not p.placing.is_empty()):
		return {}
	for pl: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		var a := m.deploy_arc(pl)
		if float(a["radius"]) <= 0.0:
			continue
		var mine := pl == ArenaMatch.HUMAN
		arcs.append({"player": pl, "arc": a, "mine": mine, "active": mine and not p.placing.is_empty(),
			"text": ("Deploy reach %d m · command %d" % [roundi(float(a["radius"])),
				int((m.handlers[pl] as Dictionary).get("command", 3))]) if mine else ""})
	# Before the first turn your creatures can be dragged to where they start
	# (sw-mv0m.3); the seat shows each on its drafted place (ArenaSeat.observe_frame).
	var own := []
	if m.turn == 0:
		for key: String in m.keys[ArenaMatch.HUMAN]:
			if m.creature(key)["on_field"]:
				own.append(int(m.run.sids[key]))
	if p.plan_switch.has("at"):
		marks.append({"at": p.plan_switch["at"], "text": "%s lands" % kind_name(m, templates, String(p.plan_switch["in"]))})
	for slot: int in m.forced_slots(ArenaMatch.HUMAN):
		if p.plan_fills.has("at_%d" % slot) and p.plan_fills.has(slot):
			marks.append({"at": p.plan_fills["at_%d" % slot], "text": "%s lands" % kind_name(m, templates, String(p.plan_fills[slot]))})
	if arcs.is_empty() and marks.is_empty():
		return {}
	return {"player": ArenaMatch.HUMAN, "own": own, "areas": arcs, "landings": marks, "turns": false,
		"snap": m.snap_squad}


## The forecast (ArenaForecast.of) laid out for the battle view (sw-l1su.66):
## paths with HP changes, one arrow a shooter and victim with hits of shots,
## where lobs land, and ability uses with their names.
static func forecast_view(m: ArenaMatch, templates: TemplateTable, fc: Dictionary) -> Dictionary:
	if fc.is_empty():
		return {}
	var out := {"paths": [], "attacks": [], "lobs": [], "abilities": []}
	var ends := {}
	# The opponent's plan is a guess (sw-l1su.82): its marks say so.
	var guess: Array = fc.get("predicted", [])
	var sids: Dictionary = m.run.sids
	var own := "p%d_" % ArenaMatch.HUMAN
	for k: String in fc["paths"]:
		var pts: PackedVector2Array = fc["paths"][k]
		ends[k] = pts[pts.size() - 1]
		var hp: Array = fc["hp"][k]
		(out["paths"] as Array).append({"squad": int(sids.get(k, -1)), "pts": pts, "mine": k.begins_with(own),
			"predicted": guess.has(k), "fainted": k in fc["fainted"], "dhp": int(hp[1]) - int(hp[0])})
	var pairs := {}
	for s: Dictionary in fc["shots"]:
		var from := String(s["from"])
		if from.is_empty() or not ends.has(from):
			continue
		if s["lobbed"]:
			(out["lobs"] as Array).append({"squad": int(sids.get(from, -1)), "at": s["to"], "radius": maxf(float(s["aoe"]), 1.0), "mine": from.begins_with(own)})
		var v := String(s["victim"])
		var pk := "%s>%s" % [from, v]
		if not pairs.has(pk):
			pairs[pk] = {"from": from, "victim": v, "shots": 0, "hits": 0, "to": s["to"]}
		pairs[pk]["shots"] += 1
		if not v.is_empty():
			pairs[pk]["hits"] += 1
	# Misses fold into the shooter's arrow at its most-hit victim.
	var by_shooter := {}
	for pk: String in pairs:
		var d: Dictionary = pairs[pk]
		if String(d["victim"]).is_empty():
			continue
		var cur: Variant = by_shooter.get(d["from"])
		if cur == null or int(d["hits"]) > int((cur as Dictionary)["hits"]):
			by_shooter[d["from"]] = d
	for pk: String in pairs:
		var d: Dictionary = pairs[pk]
		var shots: int = d["shots"]
		var hits: int = d["hits"]
		if String(d["victim"]).is_empty():
			if by_shooter.has(d["from"]):
				continue
		var misses := 0
		if pairs.has("%s>" % d["from"]) and by_shooter.get(d["from"]) == d:
			misses = int(pairs["%s>" % d["from"]]["shots"])
		var to: Vector2 = ends.get(d["victim"], d["to"])
		(out["attacks"] as Array).append({"squad": int(sids.get(d["from"], -1)), "predicted": guess.has(d["from"]), "from": ends[d["from"]], "to": to, "mine": String(d["from"]).begins_with(own),
			"text": "%d/%d hit" % [hits, shots + misses] if not String(d["victim"]).is_empty() else "%d missed" % shots})
	for u: Dictionary in fc["abilities"]:
		var k := String(u["key"])
		if not ends.has(k):
			continue
		var aid := String(u["ability"])
		var name := String(templates.values_of(aid).get("name", aid)) if templates.has(aid) else aid
		var mine := k.begins_with(own)
		var tgt := String(u["target"])
		if u["point"] != null:
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "point", "at": u["point"], "radius": u["radius"], "text": name, "mine": mine,
				"ally": String(u["affects"]) == "allies"})
		elif not tgt.is_empty() and tgt != k and ends.has(tgt):
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "target", "at": ends[k], "to": ends[tgt], "text": name, "mine": mine,
				"ally": tgt.get_slice("_", 0) == k.get_slice("_", 0)})
		else:
			(out["abilities"] as Array).append({"squad": int(sids.get(k, -1)), "kind": "self", "at": ends[k], "text": name, "mine": mine, "ally": true})
	return out


## A short tag for the battlefield, and what the JudgementLayer draws for
## reading `rd` of creature `key`.
static func layer_item(m: ArenaMatch, templates: TemplateTable, key: String, mine: bool, rd: Dictionary) -> Dictionary:
	var it := {"squad": int(m.run.sids.get(key, -1)), "pos": m.start_pos(key), "obey": String(rd.get("obey", "obeys")), "mine": mine}
	var bits := PackedStringArray()
	if String(rd["obey"]) != "obeys":
		bits.append(String(rd["obey"]))
	var target := String(rd.get("target", ""))
	var jd: Dictionary = rd.get("judged", {})
	var od: Dictionary = rd.get("optimal", {})
	var named := -1
	if not target.is_empty():
		named = bits.size()
		bits.append("→ %s" % kind_name(m, templates, target))
		var band: Array = jd.get("band", [])
		if band.size() == 2:
			bits.append("%d-%d m" % [roundi(float(band[0])), roundi(float(band[1]))])
		it["target_pos"] = m.start_pos(target)
		it["optimal"] = od.get("band", [])
		it["judged"] = band
		it["dist"] = float(od.get("dist", 0.0))
		it["seen"] = float(jd.get("dist", 0.0))
	else:
		bits.append(String(rd.get("act", "")).replace("_", " "))
	if bool(jd.get("run", false)):
		bits.append("run")
	if not String(rd.get("maneuver", "")).is_empty():
		var mv := String(rd["maneuver"])
		bits.append(String(templates.values_of(mv).get("name", mv)) if templates.has(mv) else mv)
	if not String(rd.get("evolution", "")).is_empty():
		bits.append("EVOLVES")
	it["text"] = " ".join(bits)
	if named >= 0:
		bits[named] = "→"
	it["short"] = " ".join(bits)
	return it


## The ground under creature `key` (sw-l1su.92): its feature (placed terrain
## included) and, on raised ground, its level: "Mud", "Open ground · L2".
static func ground_tag(m: ArenaMatch, templates: TemplateTable, key: String) -> String:
	if m == null or not m.creature(key)["on_field"]:
		return ""
	var st := m.state()
	var cell := _cell_under(m, key)
	if _names_of != templates:
		_names_of = templates
		_names = TerrainText.names_of(templates)
	return TerrainText.cell_tag(st.rules, st.effective_feature(cell), cell, _names)


static func _on_plain_ground(m: ArenaMatch, key: String) -> bool:
	var st := m.state()
	var cell := _cell_under(m, key)
	return TerrainText.plain(st.rules, st.effective_feature(cell), cell)


static func _cell_under(m: ArenaMatch, key: String) -> int:
	var r := m.state().rules
	var at := m.start_pos(key)
	return clampi(int(floor(at.y)), 0, r.height - 1) * r.width + clampi(int(floor(at.x)), 0, r.width - 1)


static var _names_of: TemplateTable
static var _names: Dictionary = {}


## Matchup chips for opponent creature `key` on the field (sw-l1su.39):
## each of your creatures on the field, how hard it hits this one and how
## hard this one hits it, as text ("Glintwing ×2 / ×½"), so the chart reads
## without colour. "" for your own creatures or one off the field.
static func matchup_chips(m: ArenaMatch, templates: TemplateTable, key: String) -> String:
	if m == null or key.begins_with("p%d_" % ArenaMatch.HUMAN) or not m.creature(key).get("on_field", false):
		return ""
	var parts := PackedStringArray()
	for c: Dictionary in m.lineup(ArenaMatch.HUMAN):
		if not c["on_field"]:
			continue
		var mk := String(c["key"])
		var deal := m.matchup(mk, key)
		var take := m.matchup(key, mk)
		if deal == 1000 and take == 1000:
			continue
		parts.append("%s %s / %s" % [display_name(m, templates, mk), times(deal), times(take)])
	return ("Yours hit / it hits: " + " · ".join(parts)) if not parts.is_empty() else ""


static func times(pm: int) -> String:
	match pm:
		0:
			return "×0"
		500:
			return "×½"
		1000:
			return "×1"
		2000:
			return "×2"
	return "×%s" % str(snappedf(pm / 1000.0, 0.01))


## A creature kind's name (its template's "name", else the id).
static func kind_name(m: ArenaMatch, templates: TemplateTable, key: String) -> String:
	var id := String(m.creature(key)["creature"])
	return String(templates.values_of(id).get("name", id)) if templates != null and templates.has(id) else id


## A creature's name for the screen (sw-l1su.92): its kind's name, with a
## mark when the same kind is fielded more than once: "(foe)" on the
## opponent's when both sides have it, and a number for copies on one side.
static func display_name(m: ArenaMatch, templates: TemplateTable, key: String) -> String:
	if m == null:
		return key
	var c := m.creature(key)
	var id := String(c["creature"])
	var mine := int(c["player"]) == ArenaMatch.HUMAN
	var same_side := []
	var other_side := false
	for pl: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		for o: Dictionary in m.lineup(pl):
			if String(o["creature"]) != id:
				continue
			if int(o["player"]) == int(c["player"]):
				same_side.append(String(o["key"]))
			else:
				other_side = true
	var out := kind_name(m, templates, key)
	if same_side.size() > 1:
		out += " %d" % (same_side.find(key) + 1)
	if other_side and not mine:
		out += " (foe)"
	return out


## A copy of observation `obs` with the creatures' display names (two of the
## same kind told apart).
static func named(m: ArenaMatch, templates: TemplateTable, obs: Dictionary) -> Dictionary:
	var key_of := {}
	for k: String in m.run.sids:
		key_of[int(m.run.sids[k])] = k
	var out := obs.duplicate()
	out["squads"] = (obs.get("squads", []) as Array).map(func(sq: Dictionary) -> Dictionary:
		var d := sq.duplicate()
		if key_of.has(int(sq["id"])):
			d["name"] = display_name(m, templates, String(key_of[int(sq["id"])]))
		return d)
	return out
