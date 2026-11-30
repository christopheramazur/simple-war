class_name RelationTip
extends RefCounted
## The pair-relation tooltip (sw-bafi.7, U1 C6b): with a squad selected or
## inspected and a different squad hovered, the lines RelationText makes of
## what each does about the other. Planning reads the live relation
## (OverworldSession.battle_relation); playback reads the moment shown
## (playback_relation at the frame). The tooltip is the glossary's: the title
## and the "Relation" term come from Glossary (term data in glossary.json),
## the body is the lines. Presentation only: the facts come from the sim's API.


## The playback frame shown at `t` (0..1) of a battle's record, the same
## frame SquadCard.moment reads. -1 when the record has no frames.
static func frame_at(rec: Dictionary, t: float) -> int:
	var frames: Array = rec.get("frames", [])
	if frames.is_empty():
		return -1
	var last := frames.size() - 1
	return mini(int(t * last), last)


## The tooltip for the pair a (selected or inspected) and b (hovered), as a
## Glossary.tooltip dict, or {} when there is nothing to say: no selection, the
## same squad, or no facts (an unseen squad, or Execute). `playing` reads the
## playback frame `frame` (frame_at); planning reads the live relation.
static func for_pair(session: OverworldSession, player: int, eid: int, playing: bool, frame: int,
		a: int, b: int, glossary: Glossary) -> Dictionary:
	return from_facts(facts_for(session, player, eid, playing, frame, a, b), glossary)


## The raw relation facts of a pair, as for_pair and the comparison menu read
## them (sw-bafi.8): planning the live relation, playback the frame shown (none
## when `frame` is -1). [] for the same squad, a missing squad, or no facts.
static func facts_for(session: OverworldSession, player: int, eid: int, playing: bool, frame: int,
		a: int, b: int) -> Array:
	if a < 0 or b < 0 or a == b:
		return []
	if playing:
		return session.playback_relation(player, eid, frame, a, b) if frame >= 0 else []
	return session.battle_relation(player, eid, a, b)


## The glossary tooltip of a fact list (the Game API's shape): the "Relation"
## term's title, the RelationText lines as its body. {} when there are none.
static func from_facts(facts: Array, glossary: Glossary) -> Dictionary:
	var lines := RelationText.lines(facts)
	if lines.is_empty():
		return {}
	var tip: Dictionary = glossary.tooltip("term_relation") if glossary != null else {}
	if tip.is_empty():
		tip = {"title": "Relation"}
	tip["value"] = ""
	tip["change"] = 0
	tip["see"] = []
	tip["text"] = "\n".join(lines)
	return tip
