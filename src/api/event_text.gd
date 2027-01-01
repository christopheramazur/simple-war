class_name EventText
extends RefCounted
## Plain-language lines for overworld events (sw-ip8.7): the war room's event
## feed (as one player saw them) and the match log (everything). The sentences
## are locales/en.csv's: `event.ow.<type>`, and with a suffix the one for a
## variant (_variant) or for the event's `reason`. This fills in who, what and
## where, in the words of a MapNames.
##
## `viewer` is the player reading (their own side reads "you"), or
## Perspective.NO_PLAYER when it is told to no one player (the match log, a
## replay of all sides): sides read "P1", "P2". It only chooses the words: what
## may be told at all is the projection's.

## Events too frequent or too internal for the feed (the match log keeps
## what it is given).
const QUIET: Array[StringName] = [&"value_changed", &"commander_moved", &"convoy_moved", &"engagement_started",
	&"engagement_ended", &"activity_performed", &"battleforce_deployed", &"commander_engaged"]
## Reasons another event tells already (a band whose squads were picked up).
const TOLD: Array[String] = ["picked_up", "seized"]


## A line for one event ({"type", "data"} as OverworldSession.observe
## returns them), or "" for events with nothing to say. `count`: how many such
## events the line stands for (identical lines of one turn merge, EventFeed).
static func describe(e: Dictionary, names: MapNames, viewer: int = Perspective.NO_PLAYER, count: int = 1) -> String:
	var d: Dictionary = e.get("data", {})
	var line := _sentence("event.ow." + String(e.get("type", "")), d, count)
	return MapNames.sentence(line.format(_fields(d, names, viewer, count))) if not line.is_empty() else ""


## The sentence for an event: its variant's, else its reason's, else the usual
## one; "" when there is none. A count of more than one takes the `.many` form
## of the usual one, where there is one.
static func _sentence(key: String, d: Dictionary, count: int = 1) -> String:
	var reason := String(d.get("reason", ""))
	if reason in TOLD:
		return ""
	var variant := _variant(key.get_slice(".", 2), d)
	if count > 1 and variant.is_empty() and _event(key + ".many") != key + ".many":
		return _event(key + ".many")
	for suffix: String in [variant] if not variant.is_empty() else ["." + reason, ""]:
		var line := _event(key + suffix)
		if line != key + suffix:
			return line
	return ""


## Why something planned was not done, in words (OverworldOwnerActions' codes;
## a text that is no code stays as it is).
static func why(reason: String) -> String:
	var line := _event("event.why." + reason)
	return reason if line.begins_with("event.why.") else line


## Which sentence of its type an event's data calls for ("" = none in particular).
static func _variant(type: String, d: Dictionary) -> String:
	match type:
		"battle_resolved":
			return ".unseen" if not d.has("winner") else (".draw" if int(d["winner"]) == 0 else "")
		"mission_ended":
			return ".draw" if int(d.get("winner", 0)) <= 0 else ""
		"commander_defeated":
			return ".scattered" if int(d.get("scattered", 0)) > 0 else ""
		"squad_produced", "squad_bought", "squad_invested":
			return "" if d.has("tmpl") else ".unseen"
		"convoy_delivered", "convoy_rallied", "squad_picked_up", "battleforce_dropped", "battleforce_deployed":
			return "" if d.has("commander") else ".unseen"
		"owner_action_cancelled":
			return ".unseen" if not d.has("option") else (".hire" if d.get("action", "") == "hire" else "")
		"feature_captured":
			return ".from" if int(d.get("from", 0)) > 0 else ""
		"value_changed":
			return ".spent" if int(d.get("amount", 0)) < 0 else ""
	return ""


## Everything a sentence may name, from the event's data.
static func _fields(d: Dictionary, names: MapNames, viewer: int, count: int = 1) -> Dictionary:
	var player := int(d.get("winner", d.get("player", 0)))
	var what: Variant = d.get("tmpl", d.get("option", ""))
	var hired := names.rules.commander_index(String(what)) if not what is int else -1
	var site := _site(d, names)
	var n := int(d.get("count", d.get("scattered", d.get("units", 0))))
	if d.has("squads") and not d.has("count"):
		n = (d["squads"] as Array).size() if d["squads"] is Array else d["squads"].size()
	if count > 1:
		n = count
	var squad: String = names.kind(what) if hired < 0 else ""
	return {
		"who": names.side(player, viewer), "whose": names.whose(player, viewer),
		"commander": names.commander(int(d.get("commander", -1))),
		"at": names.at(int(d.get("plot", -1))), "place": names.place(int(d.get("plot", -1))),
		"start": names.place(int(d.get("from", -1))), "end": names.place(int(d.get("to", -1))),
		"loser": names.side(int(d.get("from", 0)), viewer),
		"squad": squad, "squads": MapNames.within(MapNames.plural(squad)), "a_squad": MapNames.a(squad) if hired < 0 else "",
		"a_rank": MapNames.a(names.rank(hired, int(d.get("commander", -1)))), "site": MapNames.within(site), "a_site": MapNames.a(site),
		"band": names.band(d),
		"n": n, "s": "" if n == 1 else "s", "list": _lost(d, names),
		"activity": String(d.get("activity", "")), "why": why(String(d.get("reason", ""))),
		"value": absi(int(d.get("value", d.get("amount", 0)))), "source": String(d.get("source", "")).replace("_", " "),
		"result": String(d.get("key", d.get("outcome", ""))).replace("_", " "),
	}


## The kind of site an event is about.
static func _site(d: Dictionary, names: MapNames) -> String:
	var t := int(d.get("feature_tmpl", d.get("from_tmpl", -1)))
	return names.rules.hf_names[t] if t >= 0 and t < names.rules.hf_names.size() else _event("names.site")


## ": 1st Rifle squad, 2nd Scout team" for the squads a battle destroyed.
static func _lost(d: Dictionary, names: MapNames) -> String:
	if not d.get("squads") is PackedStringArray:
		return ""
	var ids: PackedStringArray = d["squads"]
	var nth: PackedInt64Array = d.get("nth", PackedInt64Array())
	var out := PackedStringArray()
	for i in ids.size():
		out.append(names.squad_called(names.kind(ids[i]), nth[i] if i < nth.size() else 0))
	return "" if out.is_empty() else ": " + ", ".join(out)


## Whether the feed shows this event type.
static func in_feed(type: StringName) -> bool:
	return not QUIET.has(type) and type not in [&"trigger_message", &"dialogue_started", &"mission_ended"]


## "rifle_squad" -> "Rifle squad", for a template there are no rules to ask about.
static func squad_name(id: String) -> String:
	return id.replace("_", " ").capitalize().replace(" Squad", " squad")


# --- battle glance summaries (sw-1jy.5) --------------------------------------

## Band glyphs come from BandGlyphs (word + icon together, never colour alone).
## Trend marks; "new" (no record yet) has none.
const TREND_MARKS: Dictionary = {"worsening": "↘", "improving": "↗", "steady": "→", "new": ""}


## A band's word, through the same translation key the glossary uses.
static func band_word(band: String) -> String:
	return _t("band." + band, band.capitalize())


## A SIMPL pool's word (the glossary's key).
static func pool_word(pool: String) -> String:
	return _t("pool." + pool, pool.capitalize())


## A trend's word.
static func trend_word(trend: String) -> String:
	return _t("trend." + trend, trend)


## One battle's glance line (OverworldSession.battle_summary): the worst
## band of the player's own squads as icon + word, then the backward-looking
## trend as word + mark. "" for an empty summary.
static func battle_summary(sum: Dictionary) -> String:
	if sum.is_empty():
		return ""
	var band := String(sum["band"])
	var trend := String(sum["trend"])
	var mark := String(TREND_MARKS.get(trend, ""))
	return "%s %s · %s%s" % [BandGlyphs.icon(band, "?"), band_word(band), trend_word(trend),
		"" if mark.is_empty() else " " + mark]


static func _t(key: String, fallback: String) -> String:
	var s := String(TranslationServer.translate(key))
	return fallback if s == key else s


## A battle line's sentence from the translation tables (locales/en.csv). The key is
## always there; a missing one shows as the key, never as English in code.
static func _event(key: String) -> String:
	return String(TranslationServer.translate(key))


# --- battle lines (sw-pd2l.8) -------------------------------------------------

## A line for one battle event ({"type", "data"} as BattleSession.observe
## returns them), or "" for events with nothing to say. `names`: squad ID ->
## display name (the caller resolves them; unknown IDs read "A squad").
## Today: a unit killed by the first volley that landed on it (unit_killed
## with one_volley), fire discipline at work.
## `facts`: also the facts playback tells (BattleOngoing.FACT_TYPES, the
## numbers of each blow); the war room's feed leaves them out.
static func battle_line(e: Dictionary, names: Dictionary = {}, facts: bool = false) -> String:
	var d: Dictionary = e.get("data", {})
	match StringName(e.get("type", "")):
		&"unit_killed":
			if not bool(d.get("one_volley", false)):
				return ""
			var by := String(names.get(int(d.get("by", -1)), "A squad"))
			var of := String(names.get(int(d.get("squad", -1)), "the enemy"))
			return _event("event.one_volley_kill").format({"by": by, "of": of})
	# The arena's moves and melee (sw-l1su.108, .113, .114, .116). An
	# ability's name comes from `names` by its ID when given.
	var who := String(names.get(int(d.get("squad", -1)), "A squad"))
	var by_name := String(names.get(int(d.get("by", -1)), "a foe"))
	var ab := String(names.get(String(d.get("ability", "")), String(d.get("ability", "")).replace("_", " ").capitalize()))
	var f := {"who": who, "by": by_name, "ability": ab, "target": String(names.get(int(d.get("target", -1)), "its target")),
		"foe": String(names.get(int(d.get("foe", -1)), "a foe")), "reason": String(d.get("reason", "")).replace("_", " "),
		"if": String(d.get("if", "")).replace("_", " "), "then": String(d.get("then", "")).replace("_", " "),
		"a": String(names.get(int(d.get("a", -1)), "A shot")), "b": String(names.get(int(d.get("b", -1)), "another")),
		"hit": int(d.get("hit", 0)), "m": "%.1f" % (Vector2(float(d.get("dx", 0)), float(d.get("dy", 0))).length() / Fixed.ONE),
		"n": points(int(d.get("damage", d.get("amount", 0)))), "how": String(d.get("how", "")),
		"status": String(names.get(String(d.get("bundle", "")), String(d.get("bundle", "")).replace("_", " "))),
		"move": String(names.get(String(d.get("move", "")), String(d.get("move", "")).replace("_", " ").capitalize()))}
	# What playback tells of each blow and turn of fortune (sw-iqz6.12, the
	# facts of BattleOngoing.FACT_TYPES): who did what to whom, with the number.
	match StringName(e.get("type", "")) if facts else &"":
		&"strike":
			if bool(d.get("hit", true)):
				return ""
			return _event("event.strike.aloft" if bool(d.get("aloft", false)) else "event.strike.missed").format(f)
		&"squad_damaged":
			if bool(d.get("friendly", false)) and int(d.get("damage", 0)) > 0:
				return _event("event.squad_damaged.friendly").format(f)
			return _event("event.squad_damaged" if int(d.get("damage", 0)) > 0 else "event.squad_damaged.none").format(f)
		&"squad_healed":
			return _event("event.squad_healed").format(f) if int(d.get("amount", 0)) > 0 else ""
		&"squad_destroyed":
			return _event("event.squad_destroyed").format(f)
		&"effect_applied":
			return _event("event.effect_applied").format(f)
		&"effect_ended":
			return _event("event.effect_ended").format(f)
		&"effect_immune":
			return _event("event.effect_immune").format(f)
		&"ability_used":
			return _event("event.ability_used.at" if int(d.get("target", -1)) >= 0 else "event.ability_used").format(f)
		&"move_used":
			return _event("event.move_used").format(f)
		&"ability_fizzled":
			return _event("event.ability_fizzled").format(f)
		&"ability_interrupted":
			return _event("event.ability_interrupted").format(f)
		&"shield":
			return _event("event.shield").format(f) if int(d.get("amount", 0)) > 0 else ""
	match StringName(e.get("type", "")):
		&"entry":
			return _event("event.entry").format(f)
		&"squad_blocked":
			return _event("event.squad_blocked").format(f)
		&"target_lost":
			return _event("event.target_lost").format(f)
		&"ability_hit":
			return _event("event.ability_hit").format(f)
		&"ability_missed":
			return _event("event.ability_missed").format(f)
		&"ability_landed":
			return _event("event.ability_landed").format(f)
		&"sidestep":
			return _event("event.sidestep").format(f)
		&"shots_met":
			return _event("event.shots_met").format(f)
		&"shot_warded":
			return _event("event.shot_warded").format(f)
		&"shot_reflected":
			return _event("event.shot_reflected").format(f)
		&"ward_broken":
			return _event("event.ward_broken").format(f)
		&"shot_pierced":
			return _event("event.shot_pierced").format(f)
		&"melee_contact":
			return _event("event.melee_contact").format(f)
		&"pushed":
			return _event("event.pushed").format(f)
		&"push_held":
			return _event("event.push_held").format(f)
		&"trigger":
			return _event("event.trigger").format(f)
		&"trigger_failed":
			return _event("event.trigger_failed").format(f)
	return ""


## Fixed-point hit points as the whole number shown (at least 1 when some
## were lost or gained).
static func points(fixed: int) -> int:
	if fixed == 0:
		return 0
	return maxi(roundi(float(absi(fixed)) / Fixed.ONE), 1) * signi(fixed)
