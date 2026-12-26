class_name EventFeed
extends RefCounted
## What the war room's Events panel tells (sw-mv0m.4): each turn's lines, the
## newest turn first, and what matters (a battle begins or ends, squads are
## lost) at the head of its turn. Such a line is new until the player looks at
## its battle or its hex, marks everything as seen, or its time runs out (the
## setting `alert_seconds`). It reads no simulation state: it is told, by
## WarRoomLogPresenter.

## Lines kept, and shown at most.
const KEEP: int = 80
const SHOWN: int = 20
## The kinds of line that matter -> the button style of a new one. Its symbol is
## in its words ("events.mark.<kind>"), so colour never says it alone.
const KINDS: Dictionary = {"start": "FeedNewButton", "end": "FeedNewButton", "alert": "FeedBadButton"}

## {"turn", "text", "n" (how often it was told that turn), "kind" ("" for a line
## that only tells), "eid" and "plot" (the battle and the hex it is about, -1 for
## none), "new", "render" (a Callable(n) -> the line for n repeats, or none: the
## repeats then read "×N")}, oldest first.
var entries: Array[Dictionary] = []


## Adds a line of turn `turn`; one told already that turn counts up instead.
## `watched`: the player is looking at that battle now, so it is not new.
## `render`: words the line for a count of repeats (a Callable(n) -> String), for
## a line that says its count in its own words.
func tell(turn: int, text: String, kind: String = "", eid: int = -1, plot: int = -1, watched: bool = false, render: Callable = Callable()) -> void:
	for e in entries:
		if e["turn"] == turn and e["text"] == text and e["eid"] == eid:
			e["n"] += 1
			return
	entries.append({"turn": turn, "text": text, "n": 1, "kind": kind, "eid": eid, "plot": plot, "new": KINDS.has(kind) and not watched, "render": render})
	while entries.size() > KEEP:
		entries.pop_front()


## The player looks at battle `eid` and hex `plot` (-1 for none): what was told
## of them is not new any more.
func seen(eid: int, plot: int = -1) -> void:
	for e in entries:
		if (eid >= 0 and e["eid"] == eid) or (plot >= 0 and e["plot"] == plot):
			e["new"] = false


## Nothing told up to turn `turn` is new any more (by default: nothing at all).
func seen_until(turn: int = -1) -> void:
	for e in entries:
		if turn < 0 or e["turn"] <= turn:
			e["new"] = false


func new_count() -> int:
	return entries.filter(func(e: Dictionary) -> bool: return e["new"]).size()


func clear() -> void:
	entries.clear()


## Every line, oldest first.
func texts() -> PackedStringArray:
	return PackedStringArray(entries.map(func(e: Dictionary) -> String: return e["text"]))


## The panel's model (data/ui/panels/events.json). `battles`: those still going
## on. `waits`: a new line stays new until the player says it is seen, so there
## is a button for that.
func model(battles: Array, waits: bool = false) -> Dictionary:
	var turns := []
	var left := SHOWN
	for i in range(entries.size() - 1, -1, -1):
		var e := entries[i]
		if turns.is_empty() or turns[-1]["turn"] != e["turn"]:
			if left <= 0:
				break
			turns.append({"turn": e["turn"], "heading": Words.say("events.turn", {"turn": e["turn"]}), "matter": [], "rest": []})
		turns[-1]["matter" if KINDS.has(e["kind"]) else "rest"].push_front(_row(e, battles.has(e["eid"])))
		left -= 1
	for t: Dictionary in turns:
		t["rows"] = t["matter"] + t["rest"]
	return {"turns": turns, "empty": entries.is_empty(), "unseen": waits and new_count() > 0}


func _row(e: Dictionary, goes_on: bool) -> Dictionary:
	var text: String = e["text"]
	# A line that words its own count (render) is told again in those words; any
	# other repeated line reads "×N".
	var worded: bool = e["n"] > 1 and e["render"].is_valid()
	if worded:
		text = String(e["render"].call(e["n"]))
	if KINDS.has(e["kind"]):
		text = Words.say("events.mark." + e["kind"], {"text": text})
	if e["n"] > 1 and not worded:
		text = Words.say("events.times", {"text": text, "n": e["n"]})
	var goes: bool = goes_on or e["plot"] >= 0
	return {"text": text, "eid": e["eid"], "plot": e["plot"], "goes": goes, "stays": not goes, "new": e["new"],
		"style": KINDS[e["kind"]] if e["new"] else "FeedButton",
		"tip": Words.say("events.tip.battle" if goes_on else "events.tip.place") if goes else ""}
