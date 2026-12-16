class_name Glossary
extends RefCounted
## Defined terms for hoverable tooltips (GDD 07, 01 pillar 3, R1Q3, R3Q10,
## R8Q10). Terms are package data (kind "term"), so mods add their own.
## Every string goes through a translation key: "term.<id>.name",
## "term.<id>.text" and "glossary.<key>" for value phrases, with the data's
## English lives in locales/en.csv; an untranslated key shows its own name.
##
## Context-aware values: a term's `context` says where its live value comes
## from, read from what the UI already holds for the hovered squad:
##   ctx = {"inspection": Inspection.squad(...) / BattleSession.inspect,
##          "unit": index into its units (optional), "squad": the squad's
##          battle observation (pools, own squads only)}.
##   - "stat:<id>": the stat's effective value, with its base when modified.
##   - "pool:<name>": the pool's band and value / capacity.
##   - "band": every pool's band.
##   - "bad_hit": the Bad Hit threshold, half the unit's effective base HP
##     (temporary HP never counts): "(5 HP)", or "(Any Hit)" under 2 HP.
##   - "units": living units out of the starting count.
##   - "fire": the squad's fire discipline (Inspection.fire, owner only):
##     "focus K of N, coordination c%" (sw-pd2l.8).
## `change` is 1 when the value is modified for the better (shown green with
## ▲), -1 for the worse (red, ▼): never colour alone.

## Pressure-ledger source tags resolve through "ledger.source.<tag>" in
## locales/en.csv; prefixed sources ("legend_*", "ability_*", "effect:*") fall
## back to "ledger.prefix.<kind>" with the name filled in.
const LEDGER_PREFIX_KEYS: Dictionary = {"legend_": "ledger.prefix.legend", "ability_": "ledger.prefix.ability", "effect:": "ledger.prefix.effect"}


## The display text of a ledger source tag, through the translation table
## ("ledger.source.<tag>") with a fallback for untranslated tags.
static func ledger_source_text(source: String) -> String:
	var key := "ledger.source." + source
	var s := String(TranslationServer.translate(key))
	if s != key:
		return s
	for pre: String in LEDGER_PREFIX_KEYS:
		if source.begins_with(pre):
			return _f(LEDGER_PREFIX_KEYS[pre], {"name": source.substr(pre.length()).replace("_", " ").capitalize()})
	return source.replace("_", " ").capitalize()


## Pressure-ledger sources in words (sw-1jy.6); prefixed sources
## ("legend_*", "ability_*", "effect:*") are resolved in ledger_source_text.
const LEDGER_SOURCES: Dictionary = {
	"drift": "Drift toward rest", "morale_base": "Morale upkeep", "morale_leech": "Morale leeched",
	"morale_pay": "Morale paid to other pools", "hp_lost": "Wounds", "running": "Running",
	"fire_moving": "Firing on the move", "interrupt": "Interrupting an enemy", "readying": "Readying an ability",
	"ambush": "Ambush", "intercept": "Intercept", "reacted_to": "Reacted to", "scout_reveal": "Scouting",
	"effect_capacity": "Capacity change",
}


## The display text of a ledger source tag, through the translation table
## ("ledger.source.<tag>") with English fallback.
static func ledger_source_text(source: String) -> String:
	var key := "ledger.source." + source
	var s := String(TranslationServer.translate(key))
	if s != key:
		return s
	if LEDGER_SOURCES.has(source):
		return LEDGER_SOURCES[source]
	for pre: String in ["legend_", "ability_", "effect:"]:
		if source.begins_with(pre):
			var nm := source.substr(pre.length()).replace("_", " ").capitalize()
			return {"legend_": "Legend: %s", "ability_": "Ability: %s", "effect:": "Effect: %s"}[pre] % nm
	return source.replace("_", " ").capitalize()


## The display text of a squad activity code (BattleActivity.Squad);
## `target_name` fills {target} for ENGAGED.
static func activity_text(code: int, target_name: String = "") -> String:
	return _f("activity." + String(BattleActivity.Squad.keys()[code]).to_lower(), {"target": target_name})


## The display text of a hold-fire reason (BattleActivity.Hold); `ticks_left`
## fills {n} for RELOADING and COOLDOWN.
static func hold_text(code: int, ticks_left: int = 0) -> String:
	return _f("hold." + String(BattleActivity.Hold.keys()[code]).to_lower(), {"n": ticks_left})

var errors: PackedStringArray = PackedStringArray()
## Term ID -> {"name", "text", "category", "aliases", "see", "context", "lower"}.
var _terms: Dictionary = {}
## [phrase (lower case), term ID], longest phrase first.
var _links: Array = []


static func from_templates(t: TemplateTable) -> Glossary:
	var g := Glossary.new()
	var ids := PackedStringArray()
	for tid in t.ids():
		if t.kind_of(tid) == "term" and not t.is_abstract(tid):
			ids.append(tid)
	ids.sort()
	for tid in ids:
		var v := t.values_of(tid)
		var ctx := String(v.get("context", ""))
		if not _valid_context(ctx):
			g.errors.append("%s: unknown context '%s'" % [tid, ctx])
		g._terms[tid] = {"name": String(v["name"]), "text": String(v["text"]), "category": String(v.get("category", "")),
			"aliases": PackedStringArray(v.get("aliases", [])), "see": PackedStringArray(v.get("see", [])),
			"context": ctx, "lower": bool(v.get("lower_is_better", false))}
	for tid in ids:
		for s: String in g._terms[tid]["see"]:
			if not g._terms.has(s):
				g.errors.append("%s: 'see' names unknown term '%s'" % [tid, s])
		var phrases := PackedStringArray([g.name_of(tid)])
		var raw := String(g._terms[tid]["name"])
		if raw.contains("("):
			phrases.append(raw.get_slice("(", 0).strip_edges())
		phrases.append_array(g._terms[tid]["aliases"])
		for p in phrases:
			for form in [p, p + "s"]:
				g._links.append([form.to_lower(), tid])
	g._links.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0].length() != b[0].length():
			return a[0].length() > b[0].length()
		return a[0] < b[0])
	return g


## The fire-discipline readout (sw-pd2l.8) of an Inspection "fire" entry:
## "nearest target", "focus K of N, coordination c%" while engaged (K to a
## tenth: the sim's fixed focus width), else "focus q%, coordination c%".
## Every number is the simulation's.
static func fire_text(fire: Dictionary) -> String:
	if String(fire.get("policy", "nearest")) == "nearest":
		return _w("glossary.value.fire_nearest")
	var c := Fixed.to_display(int(fire["coord"]))
	if int(fire.get("n", 0)) > 0:
		return _f("glossary.value.fire_focus", {"k": Fixed.to_display(int(fire["k"])), "n": int(fire["n"]), "c": c})
	return _f("glossary.value.fire_idle", {"q": Fixed.to_display(int(fire["q"]) * 100), "c": c})


static func _valid_context(ctx: String) -> bool:
	return ctx in ["", "bad_hit", "band", "units", "fire"] or ctx.begins_with("stat:") \
		or (ctx.begins_with("pool:") and DataSchema.SIMPL.has(ctx.get_slice(":", 1)))


func ids() -> PackedStringArray:
	var out := PackedStringArray(_terms.keys())
	out.sort()
	return out


func has(id: String) -> bool:
	return _terms.has(id)


func name_of(id: String) -> String:
	return _t("term.%s.name" % id, _terms[id]["name"]) if _terms.has(id) else id


func text_of(id: String) -> String:
	return _t("term.%s.text" % id, _terms[id]["text"]) if _terms.has(id) else ""


## The term a word or phrase stands for (name, alias or plural), or "".
func term_for(phrase: String) -> String:
	var p := phrase.to_lower()
	for l: Array in _links:
		if l[0] == p:
			return l[1]
	return ""


## Splits text into spans, linking every defined term (whole words,
## longest match first): [{"text", "term" (ID or "")}].
func link(text: String) -> Array:
	var out := []
	var low := text.to_lower()
	var i := 0
	var plain := ""
	while i < text.length():
		var hit := ""
		var hit_len := 0
		if i == 0 or not _word_char(text[i - 1]):
			for l: Array in _links:
				var ph: String = l[0]
				var n := ph.length()
				if low.substr(i, n) == ph and (i + n >= text.length() or not _word_char(text[i + n])):
					hit = l[1]
					hit_len = n
					break
		if hit.is_empty():
			plain += text[i]
			i += 1
			continue
		if not plain.is_empty():
			out.append({"text": plain, "term": ""})
			plain = ""
		out.append({"text": text.substr(i, hit_len), "term": hit})
		i += hit_len
	if not plain.is_empty():
		out.append({"text": plain, "term": ""})
	return out


## The text as BBCode with each term a [url=term:<id>] link.
func bbcode(text: String) -> String:
	var s := ""
	for span: Dictionary in link(text):
		var t: String = String(span["text"]).replace("[", "[lb]")
		s += t if span["term"] == "" else "[url=term:%s]%s[/url]" % [span["term"], t]
	return s


## A tooltip for a term, with its live value from `ctx` (see above):
## {"id", "title", "text", "value" ("" = none), "change" (-1, 0, 1),
## "see" (names)}.
func tooltip(id: String, ctx: Dictionary = {}) -> Dictionary:
	if not _terms.has(id):
		return {}
	var out := {"id": id, "title": name_of(id), "text": text_of(id), "value": "", "change": 0, "see": []}
	for s: String in _terms[id]["see"]:
		(out["see"] as Array).append(name_of(s))
	var ctx_name: String = _terms[id]["context"]
	if ctx_name.is_empty() or ctx.is_empty():
		return out
	var lower: bool = _terms[id]["lower"]
	if ctx_name.begins_with("stat:"):
		var e := _stat(ctx, ctx_name.get_slice(":", 1))
		if not e.is_empty():
			_modified(out, e["value"], e["base"], String(e.get("unit", "")), lower)
	elif ctx_name.begins_with("pool:"):
		var pools: Dictionary = (ctx.get("squad", {}) as Dictionary).get("pools", {})
		var p: Dictionary = pools.get(ctx_name.get_slice(":", 1), {})
		if not p.is_empty():
			out["value"] = _f("glossary.value.pool", {"band": _t("band." + String(p["band"]), String(p["band"]).capitalize()),
				"value": Fixed.to_display(p["value"]), "capacity": Fixed.to_display(p["capacity"])})
	elif ctx_name == "band":
		var pools: Dictionary = (ctx.get("squad", {}) as Dictionary).get("pools", {})
		var parts := PackedStringArray()
		for name: String in DataSchema.SIMPL:
			if pools.has(name):
				parts.append("%s %s" % [_t("pool." + name, name.capitalize()), _t("band." + String(pools[name]["band"]),
					String(pools[name]["band"]).capitalize())])
		out["value"] = " · ".join(parts)
	elif ctx_name == "bad_hit":
		var e := _stat(ctx, "unit.hp")
		if not e.is_empty():
			var half: int = e["value"] / 2
			out["value"] = _w("glossary.value.any_hit") if e["value"] < 2 * Fixed.ONE \
				else _f("glossary.value.bad_hit", {"hp": Fixed.to_display(half)})
			out["change"] = signi(e["value"] - e["base"])
	elif ctx_name == "units":
		var st: Dictionary = (ctx.get("inspection", {}) as Dictionary).get("strength", {})
		if not st.is_empty():
			out["value"] = _f("glossary.value.units", {"alive": st["alive"], "start": st["start"]})
			out["change"] = -1 if st["alive"] < st["start"] else 0
	elif ctx_name == "fire":
		var fire: Dictionary = (ctx.get("inspection", {}) as Dictionary).get("fire", {})
		if not fire.is_empty():
			out["value"] = fire_text(fire)
	return out


## The stat entry from the hovered unit (else the squad, else its first
## unit) of the inspection in ctx.
func _stat(ctx: Dictionary, stat: String) -> Dictionary:
	var insp: Dictionary = ctx.get("inspection", {})
	var units: Array = insp.get("units", [])
	var lists := []
	var ui: int = ctx.get("unit", -1)
	if ui >= 0 and ui < units.size():
		lists.append(units[ui]["stats"])
	lists.append(insp.get("stats", []))
	if not units.is_empty():
		lists.append(units[0]["stats"])
	for l: Array in lists:
		for e: Dictionary in l:
			if e["stat"] == stat:
				return e
	return {}


func _modified(out: Dictionary, value: int, base: int, unit: String, lower: bool) -> void:
	var v := Fixed.to_display(value) + unit
	if value == base:
		out["value"] = v
		return
	out["value"] = _f("glossary.value.modified", {"value": v, "base": Fixed.to_display(base) + unit})
	out["change"] = signi(value - base) * (-1 if lower else 1)


static func _word_char(c: String) -> bool:
	return c == "_" or (c.to_lower() != c.to_upper()) or c.is_valid_int()


static func _f(key: String, args: Dictionary) -> String:
	return _t(key, key).format(args)


static func _w(key: String) -> String:
	return _t(key, key)


static func _t(key: String, fallback: String) -> String:
	var s := String(TranslationServer.translate(key))
	return fallback if s == key else s
