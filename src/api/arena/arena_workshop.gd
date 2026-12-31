class_name ArenaWorkshop
extends RefCounted
## A workshop scenario with autoplay seats (sw-l1su.126): an arena battle in
## which a seat's handler, a controller profile's ArenaHandler, issues its own
## commands every turn as it does in a match, so a gate can watch a handler
## trait play (arena 03 §7.1). The run is a SessionRun; an ArenaMatch built
## over it gives the handler its view. The other seats play the script.
##
## The trait's placement patch (its bundle, fire policy) goes onto the
## seat's squads as ArenaScenario.of puts it in a match. Timed script entries
## (turn@tick) are not supported here: an autoplay turn is planned whole.


## Runs variant `variant_name` of `sc` with its autoplay seats. A run with
## errors when it cannot (an unknown profile, a map that is no arena format).
static func execute(sc: WorkshopScenario, variant_name: String = WorkshopScenario.BASE,
		with_debug: bool = false, with_playback: bool = false, view: Variant = null) -> SessionRun:
	var run := SessionRun.new()
	run.record_playback = with_playback or with_debug
	run.debug = with_debug
	if view != null:
		run.debug_view = Perspective.of(view)
	run.scenario = sc
	run.variant = variant_name
	if not sc.is_valid():
		run.errors.append_array(sc.errors)
		return run
	var setup := sc.resolved(variant_name)
	if setup.is_empty():
		run.errors.append("%s: no variant '%s' (%s)" % [sc.path, variant_name, ", ".join(sc.variant_names())])
		return run
	var seats: Dictionary = setup["autoplay"]
	var why := _check(sc, setup)
	if not why.is_empty():
		run.errors.append("%s [%s]: %s" % [sc.path, variant_name, why])
		return run
	var m := match_of(sc, setup)
	# The trait's stats on its seat's squads (ArenaScenario.of).
	for s: Dictionary in setup["squads"]:
		if seats.has(int(s["player"])):
			var patch := m.handler(int(s["player"])).placement_patch()
			if not patch.is_empty():
				var before := sc.errors.size()
				(s["patch"] as Dictionary).merge(sc._read_patch(patch, "autoplay.%d" % int(s["player"])), true)
				if sc.errors.size() > before:
					run.errors.append_array(sc.errors.slice(before))
					sc.errors.resize(before)
					return run
	if not run.begin_on(sc, variant_name, setup):
		return run
	m.run = run
	var script: Dictionary = setup["script"]
	for t in range(1, sc.turns + 1):
		if run.state.is_over():
			break
		m.turn = t - 1
		var list: Array = (script.get(t, []) as Array).duplicate(true)
		for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
			if seats.has(p):
				for e: Dictionary in m._handler_commands(p):
					list.append(ArenaOrders.read_form(e))
		if not run.play_next(list):
			break
		m.turn = t
	return run


## The arena match the autoplay seats see: the format whose map the scenario
## plays, its lineups from the squads (keys p<player>_<i>), handlers and
## profiles. Not started: the scenario's run is set as its `run`.
static func match_of(sc: WorkshopScenario, setup: Dictionary) -> ArenaMatch:
	# Packed arrays are values: build each lineup, then store it.
	var teams := {}
	for p: int in [ArenaMatch.HUMAN, ArenaMatch.AI]:
		var line := PackedStringArray()
		for s: Dictionary in setup["squads"]:
			if int(s["player"]) == p:
				line.append(String(s["squad"]))
		teams[p] = line
	var m := ArenaMatch.create(format_of(sc.map), teams[ArenaMatch.HUMAN], teams[ArenaMatch.AI], sc.seed_value)
	m.playback = false
	for p: int in sc.handlers:
		m.handlers[p] = (sc.handlers[p] as Dictionary).duplicate()
	for p: int in setup["autoplay"]:
		m.profiles[p] = String(setup["autoplay"][p])
	for s: Dictionary in setup["squads"]:
		var lo: PackedStringArray = s.get("loadout", PackedStringArray())
		if not lo.is_empty():
			m.loadouts[String(s["key"])] = lo
	return m


## The arena format whose map is `map` ("" if none).
static func format_of(map: String) -> String:
	for f: String in BattleCatalog.SCENARIO_OF:
		if BattleCatalog.SCENARIO_OF[f] == map:
			return f
	return ""


## Why `setup` cannot autoplay ("" when it can).
static func _check(sc: WorkshopScenario, setup: Dictionary) -> String:
	if format_of(sc.map).is_empty():
		return "autoplay needs an arena format's map (%s), not '%s'" % [", ".join(BattleCatalog.SCENARIO_OF.values()), sc.map]
	var t := BattleCatalog.arena().loader.templates
	for p: int in setup["autoplay"]:
		var id := String(setup["autoplay"][p])
		if not t.has(id) or t.kind_of(id) != "controller_profile":
			return "autoplay.%d: '%s' is not a controller_profile" % [p, id]
	for k: Variant in setup["script"]:
		if typeof(k) == TYPE_VECTOR2I:
			return "script %d@%ss: timed entries do not run with autoplay seats" % [k.x, String.num(k.y / 1000.0)]
		for e: Dictionary in setup["script"][k]:
			var who := -1
			if e.has("handler"):
				who = int(e["handler"])
			elif not e.has("deploy") and not e.has("terrain"):
				who = int(String(e["squad"]).substr(1, 1))
			if setup["autoplay"].has(who):
				return "script turn %s: player %d is on autoplay; its handler gives its orders" % [str(k), who]
	return ""
