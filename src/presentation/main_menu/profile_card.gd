class_name ProfileCard
extends RefCounted
## What the skirmish setup says of an opponent (sw-kif, GDD 05 R7Q15/R7Q19):
## how its style plays, what its difficulty changes, and the numbers behind
## both. Every number and limit is read from a ProfileController built from the
## same values the AI plays with, so defaults for omitted keys are the ones
## used (displayed == used). Display only: no gameplay effect.

const DEFAULT_DIFFICULTY := "Unrated"


## The card as {"feel", "difficulty", "handicap", "fuzz", "think", "fuzz_pct",
## "think_ms"}; the last two are the raw numbers the lines state.
static func describe(values: Dictionary) -> Dictionary:
	var pc := ProfileController.new(2, values)
	return {
		"feel": String(values.get("text", "")),
		"difficulty": String(values.get("difficulty", DEFAULT_DIFFICULTY)),
		"handicap": Words.say("menu.card.rules"),
		"fuzz_pct": pc.fuzz_pct,
		"think_ms": pc.think_ms,
		"fuzz": _fuzz_line(pc.fuzz_pct),
		"think": Words.say("menu.card.think", {"seconds": _seconds(pc.think_ms)}),
	}


static func _fuzz_line(pct: int) -> String:
	if pct <= 0:
		return Words.say("menu.card.fuzz.none")
	return Words.say("menu.card.fuzz.some" if pct < 25 else "menu.card.fuzz.often", {"pct": pct})


static func _seconds(ms: int) -> String:
	if ms % 1000 == 0:
		return str(ms / 1000)
	return "%.1f" % (ms / 1000.0)


## The style's line, shown at rest in the skirmish setup (GDD 08 §8.1, §8.5,
## sw-nlv4.7): "Balanced: takes ground ...", the `menu.profile.<id>` string. A
## profile without one (a mod's, a factory variant) says how hard its package
## calls it. The card's internals (the profile's own `text`, fuzz, think
## limit) are hover content: `text()`.
static func line(id: String, values: Dictionary) -> String:
	var said := _words_for("menu.profile." + id)
	return said if not said.is_empty() \
		else Words.say("menu.profile.fallback", {"difficulty": String(values.get("difficulty", DEFAULT_DIFFICULTY))})


## A difficulty's line, shown at rest: the `menu.difficulty.<id>` string, else
## its template's own `text`.
static func difficulty_line(id: String, values: Dictionary) -> String:
	var said := _words_for("menu.difficulty." + id)
	return said if not said.is_empty() else String(values.get("text", ""))


## The words of `key`, "" when there are none.
static func _words_for(key: String) -> String:
	var said := String(TranslationServer.translate(key))
	return "" if said == key else said


## What the opponent does not do, a sentence each, when it plays by `values`
## (its profile with the difficulty laid over it).
static func limits(values: Dictionary) -> PackedStringArray:
	var pc := ProfileController.new(2, values)
	var out := PackedStringArray()
	if pc.attention > 0:
		out.append(Words.count("menu.limit.attention", pc.attention))
	if not pc.reinforce:
		out.append(Words.say("menu.limit.reserves"))
	return out


## The card as one wrapped label's text.
static func text(values: Dictionary) -> String:
	var d := describe(values)
	var lines := PackedStringArray()
	if not String(d["feel"]).is_empty():
		lines.append(String(d["feel"]))
	lines.append_array(limits(values))
	lines.append(String(d["handicap"]))
	lines.append(String(d["fuzz"]))
	lines.append(String(d["think"]))
	return "\n".join(lines)
