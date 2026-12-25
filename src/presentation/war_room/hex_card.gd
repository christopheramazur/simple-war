class_name HexCard
extends RefCounted
## The card for one overworld hex (sw-ll4.26): what the player knows is
## there, in plain words. It only formats OverworldSession.inspect_plot, the
## one question the game answers about a hex, so the hover card, the
## selection panel and anything later (a pinned window, a tooltip in the
## editor) say the same thing. The sentences are locales/en.csv's (`hexcard.*`),
## the names a MapNames'.

## The card is data (sw-ijp.4): data/ui/panels/hex_card.json lays out the
## lines this model carries.
static func build(info: Dictionary, names: MapNames, viewer: int) -> UiPanel:
	return UiPanel.build("hex_card", model(info, names, viewer))


## The view model: {"lines": [{"text", "tone"}]}.
static func model(info: Dictionary, names: MapNames, viewer: int) -> Dictionary:
	return {"lines": lines(info, names, viewer).map(func(l: Array) -> Dictionary: return {"text": l[0], "tone": l[1]})}


## The card as [text, "head" | "text" | "dim"] lines.
static func lines(info: Dictionary, names: MapNames, viewer: int) -> Array:
	var out := []
	var cost := int(info.get("cost", -1))
	out.append([_say("hexcard.head", {"place": names.heading(int(info["plot"])),
		"cost": _say("hexcard.impassable") if cost < 0 else _say("hexcard.cost", {"n": cost})}), "dim"])
	if bool(info.get("surveyed", false)):
		out.append([_say("hexcard.surveyed"), "dim"])
	elif not bool(info.get("visible", false)):
		out.append([_say("hexcard.last_seen", {"when": ""}), "dim"])
	for c: Dictionary in info.get("contacts", []):
		out.append([contact_line(c, names, viewer), "text"])
	if bool(info.get("battle", false)):
		out.append([_say("hexcard.battle"), "text"])
	for f: Dictionary in info.get("features", []):
		out.append_array(feature_lines(f, names, viewer))
	for c: Dictionary in info.get("commanders", []):
		var n := int(c["squads"])
		out.append([MapNames.sentence(_say("hexcard.commander", {"whose": names.whose(int(c["player"]), viewer),
			"rank": MapNames.within(names.rank(int(c.get("tmpl", -1)), int(c["id"]))), "name": names.commander(int(c["id"])),
			"army": "" if n < 0 else _say("hexcard.army", _count(n)), "fight": _say("hexcard.in_battle") if int(c["engagement"]) >= 0 else ""})), "text"])
	for d: Dictionary in info.get("detachments", []):
		var squads: PackedStringArray = d["squads"]
		out.append([MapNames.sentence(_say("hexcard.band", {"whose": names.whose(int(d["player"]), viewer), "band": names.band(d),
			"squads": "" if squads.is_empty() else ": " + ", ".join(squads)})), "text"])
	if out.size() == 1 + (0 if bool(info.get("visible", false)) else 1):
		out.append([_say("hexcard.nothing" if not bool(info.get("surveyed", false)) else "hexcard.surveyed.nothing"), "dim"])
	return out


## Where a hostile force out of sight was last seen (OverworldContacts.view).
## `now` is the observation's turn, -1 to leave out how long ago.
static func contact_line(c: Dictionary, names: MapNames, viewer: int, now: int = -1) -> String:
	var known: bool = c["kind"] == "commander"
	var what := names.rank(int(c["tmpl"]), int(c["id"])) if known else names.rules.bd_names[int(c["tmpl"])]
	return MapNames.sentence(_say("hexcard.contact.commander" if known else "hexcard.contact", {"whose": names.whose(int(c["player"]), viewer),
		"what": MapNames.within(what), "name": names.commander(int(c["id"])) if known else "",
		"when": "" if now < 0 else _ago(now - int(c["turn"]))}))


## One feature's lines (an inspect_plot or inspect_feature entry): its name
## and owner ("head"), then what it does. The hex card lists these for every
## site; the panel shows them for the selected one (sw-63wt.7).
static func feature_lines(f: Dictionary, names: MapNames, viewer: int) -> Array:
	var out := []
	var owner := int(f["owner"])
	var whose := "" if owner <= 0 else "  ·  " + (_say("hexcard.yours") if owner == viewer else EventText.side(owner, viewer))
	if owner <= 0 and bool(f["controllable"]):
		whose = "  ·  " + _say("hexcard.unclaimed" if owner == 0 else "hexcard.owner_unknown")
	out.append([str(f["name"]) + whose, "head"])
	var guard: PackedStringArray = f["guard"]
	if not guard.is_empty():
		out.append([_say("hexcard.guarded", _count(guard.size(), {"squads": ", ".join(guard)})), "text"])
	elif bool(f["controllable"]) and owner != viewer:
		out.append([_say("hexcard.take_near" if owner <= 0 and names.rules.can_claim() else "hexcard.take"), "dim"])
	if int(f["value_per_turn"]) != 0:
		out.append([_say("hexcard.income", {"n": int(f["value_per_turn"])}), "text"])
	if int(f["cache_value"]) > 0:
		out.append([_say("hexcard.cache", {"n": int(f["cache_value"])}), "text"])
	for p: Dictionary in f.get("produces", []):
		var on := bool(p["selected"])
		out.append([_say("hexcard.makes" if on else "hexcard.can_make", _count(int(p["turns"]), {"name": p["name"], "cost": int(p["cost"]),
			"progress": "" if int(p["progress"]) < 0 else _say("hexcard.progress", {"done": int(p["progress"]), "n": int(p["turns"])})})), "text" if on else "dim"])
	var line: Dictionary = f.get("line", {})
	if int(line.get("commander", -1)) >= 0:
		out.append([_say("hexcard.output", {"to": names.commander(int(line["commander"]))}), "dim"])
	elif int(line.get("plot", -1)) >= 0:
		out.append([_say("hexcard.output", {"to": names.place(int(line["plot"]))}), "dim"])
	for r: Dictionary in f.get("recruits", []):
		out.append([_say("hexcard.recruit", {"what": MapNames.a(r["name"]), "n": int(r["cost"])}), "dim"])
	for h: Dictionary in f.get("hires", []):
		out.append([_say("hexcard.hire", {"what": MapNames.a(h["name"]), "n": int(h["cost"])}), "dim"])
	var other := Array(f["activities"]).filter(func(a: String) -> bool: return a != "recruit" and a != "hire")
	if not other.is_empty():
		out.append([_say("hexcard.activities", {"list": ", ".join(other)}), "dim"])
	return out


## A selected feature's notes (OverworldSession.inspect_feature, U1Q23):
## last seen when out of sight, and an enemy site's inspection-only note.
## `now` is the observation's turn, so "n turns ago" needs no turn base.
static func selection_notes(info: Dictionary, viewer: int, now: int = -1) -> Array:
	var out := []
	if info.is_empty():
		return out
	if not bool(info.get("visible", false)):
		var turn := int(info.get("turn", -1))
		out.append([_say("hexcard.last_seen", {"when": _ago(now - turn) if turn >= 0 and now >= turn else ""}), "dim"])
	var owner := int(info.get("owner", 0))
	if owner > 0 and owner != viewer:
		out.append([_say("hexcard.enemy_site"), "dim"])
	return out


static func _ago(turns: int) -> String:
	return _say("hexcard.this_turn") if turns == 0 else _say("hexcard.ago", _count(turns))


## {n} and the plural {s}, with the other fields of a sentence.
static func _count(n: int, fields: Dictionary = {}) -> Dictionary:
	fields["n"] = n
	fields["s"] = "" if n == 1 else "s"
	return fields


## A sentence of locales/en.csv with its fields filled in.
static func _say(key: String, fields: Dictionary = {}) -> String:
	return String(TranslationServer.translate(key)).format(fields)
