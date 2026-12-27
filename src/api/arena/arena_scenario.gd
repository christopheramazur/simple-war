class_name ArenaScenario
extends RefCounted
## A match as the workshop scenario that plays it (out of ArenaMatch in
## sw-4upn.7): its format's map and turn limit, both lineups on their stands
## or deploy points (the bench at the edges), their loadouts, the handlers,
## and every command so far as its script. Battles are deterministic, so
## running it gives the match's battle.


## Match `m` as a workshop scenario: the format's turn limit, and every
## command so far as its script.
static func of(m: ArenaMatch) -> Dictionary:
	var t := BattleCatalog.arena().loader.templates
	var stands: Array = t.values_of(m.format_id)["stands"]
	var field := t.values_of(String(t.values_of(BattleCatalog.SCENARIO_OF[m.format_id])["map"]))
	var w := int(field["width"])
	var h := int(field["height"])
	var squads := []
	var deploys := []
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		var team: PackedStringArray = m.teams[p]
		# The seat's handler trait stats (sw-l1su.33): {} without a trait, so
		# a plain match's scenario is unchanged.
		var patch := m.handler(p).placement_patch()
		var bench_i := 0
		for i in team.size():
			var s := {"key": m.keys[p][i], "player": p, "squad": team[i], "facing": 0 if p == ArenaMatch.HUMAN else 180}
			if i < m.active:
				# On its format stand; the AI's is the stand's half-turn
				# (ArenaPreview.stand), as a switch-in lands. A point chosen in
				# the deploy arc moves it there at turn 1's Reveal (a turn-1
				# "deploy" entry, sw-4upn.18).
				var x := int(stands[i]["x"]) if i < stands.size() else 4
				var y := int(stands[i]["y"]) if i < stands.size() else 2 + 4 * i
				s["at"] = [x, y] if p == ArenaMatch.HUMAN else [w - 1 - x, h - 1 - y]
				if m.deploy.has(m.keys[p][i]):
					var at: Vector2 = m.deploy[m.keys[p][i]]
					deploys.append({"deploy": p, "squad": m.keys[p][i], "x": roundi(at.x), "y": roundi(at.y)})
				s["slot"] = i + 1
			else:
				s["at"] = [1 if p == ArenaMatch.HUMAN else w - 2, 2 + 3 * bench_i]
				s["bench"] = true
				bench_i += 1
			if m.loadouts.has(m.keys[p][i]):
				s["loadout"] = _spawn_list(team[i], m.loadouts[m.keys[p][i]])
			if not patch.is_empty():
				s["patch"] = patch.duplicate()
			squads.append(s)
	var sc := m.commands.duplicate(true)
	if not deploys.is_empty():
		sc["1"] = deploys + (sc.get("1", []) as Array)
	var hs := {}
	for p: int in m.handlers:
		hs[str(p)] = (m.handlers[p] as Dictionary).duplicate()
	return {"id": "arena_match", "component": "arena", "doc": "A played Creature Arena match.", "status": "explore",
		"package": BattleCatalog.PACKAGE, "map": BattleCatalog.SCENARIO_OF[m.format_id], "seed": m.seed_value, "turns": maxi(m.turn_limit, 1),
		"ticks_per_turn": m.ticks_per_turn,
		"squads": squads, "script": sc, "probes": [], "handlers": hs}


## The abilities a creature spawns with for loadout `ids`: those, then its
## archetype's maneuver and evolution, which every creature keeps.
static func _spawn_list(id: String, ids: PackedStringArray) -> Array:
	var out := Array(ids)
	var arch := ArenaCreatures.archetype_of(BattleCatalog.arena().loader.templates, BattleCatalog.arena().loader.templates.values_of(id))
	for k: String in ["maneuver", "evolution"]:
		if arch.has(k) and not out.has(arch[k]):
			out.append(arch[k])
	return out
