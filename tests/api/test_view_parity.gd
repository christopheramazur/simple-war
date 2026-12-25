extends GutTest
## The parity guard (GDD 04 §4.4, sw-45su.1): what a perspective is shown of a
## battle at a tick is the same live and in playback, field by field, for
## every perspective. A tick hook takes BattleProjection.observe of the real
## battle after every tick; the playback of the same turn gives the frame
## (BattleProjection.entry) and the moment (the observation on the state that
## frame shows). Divergences are reported by field.
##
## KNOWN names fields allowed to differ, each with the task that will fix it.
## It is empty: a difference is a bug in whoever filters on its own.

const KNOWN: Array[String] = []
const W := 16

static var _loader: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://tests/fixtures/rules"]))
	return _loader


static func _views(players: Variant) -> Array[Perspective]:
	var out: Array[Perspective] = []
	for p: int in players:
		out.append(Perspective.of_player(p))
	out.append(Perspective.all_players())
	out.append(Perspective.omniscient())
	return out


# --- the comparison -----------------------------------------------------------

## A live observation in the playback frame's terms: the squads on the field,
## squad ID -> the frame's keys.
static func _as_frame(obs: Dictionary) -> Dictionary:
	var out := {}
	for sq: Dictionary in obs["squads"]:
		if sq["on_field"]:
			out[sq["id"]] = {"player": sq["player"], "facing": sq["facing"], "activity": sq["activity"],
				"ids": [], "units": [], "tmpls": [], "body": [], "hp": [], "acts": []}
			if sq["full"]:
				out[sq["id"]].merge({"holds": [], "reload": [], "cooldown": [], "ammo": []})
	for u: Dictionary in obs["units"]:
		if not out.has(u["squad"]):
			continue
		var d: Dictionary = out[u["squad"]]
		d["ids"].append(u["id"])
		d["units"].append(Vector2(u["x"], u["y"]) / float(Fixed.ONE))
		d["tmpls"].append(u["tmpl"])
		d["body"].append(float(u["body"]) / Fixed.ONE)
		d["hp"].append(clampf(float(u["hp"]) / maxf(float(u["hp_max"]), 1.0), 0.0, 1.0))
		d["acts"].append(u["acts"])
		if d.has("holds"):
			d["holds"].append(u["hold"])
			d["reload"].append(u["reload"])
			d["cooldown"].append(u["cooldown"])
			d["ammo"].append(u["ammo"])
	for id: int in out.keys():
		if (out[id]["ids"] as Array).is_empty():
			out.erase(id)  # no unit left to draw: the frame lists units
	return out


## The fields in which two dictionaries of squads (or anything keyed) differ.
static func _differ(what: String, a: Variant, b: Variant, into: Dictionary) -> void:
	if typeof(a) == typeof(b) and a == b:
		return
	if a is Dictionary and b is Dictionary:
		for k: Variant in (a as Dictionary).keys() + (b as Dictionary).keys():
			if not (a as Dictionary).has(k) or not (b as Dictionary).has(k):
				into["%s.%s missing" % [what, "*" if k is int else str(k)]] = true
			else:
				_differ("%s.%s" % [what, "*" if k is int else str(k)], a[k], b[k], into)
	elif a is Array and b is Array and (a as Array).size() == (b as Array).size():
		for i in (a as Array).size():
			_differ(what, a[i], b[i], into)
	elif typeof(a) != typeof(b) or a != b:
		into[what] = true


## Compares the live observations of one turn (frame -> view key -> observe)
## with its playback. `entry_of` (view) and `moment_of` (view, frame) read the
## playback; `at` maps the hook's count to the record's frame.
func _agree(label: String, live: Dictionary, views: Array[Perspective], entry_of: Callable, moment_of: Callable) -> Dictionary:
	var found := {}
	var compared := 0
	for v in views:
		var rec: Dictionary = entry_of.call(v)
		if rec.is_empty():
			continue
		for f: int in live:
			var now: Dictionary = live[f][v.key()]
			var diff := {}
			_differ("frame", _as_frame(now), rec["frames"][f], diff)
			for key: String in BattleOngoing.FRAME_KEYS:
				_differ(key, now[key], rec[key][f], diff)
			_differ("moment", now, moment_of.call(v, f), diff)
			compared += 1
			for field: String in diff:
				if not KNOWN.has(field):
					found["%s as %s: %s" % [label, v.key(), field]] = f
	assert_gt(compared, 0, "%s: moments were compared" % label)
	assert_eq(found, {}, "%s: live and playback agree (field -> last frame that differs)" % label)
	return found


## Observes `st` as every view.
static func _take(st: BattleState, views: Array[Perspective]) -> Dictionary:
	var out := {}
	for v in views:
		out[v.key()] = BattleProjection.observe(st, v, PackedInt64Array(), false)
	return out


# --- the arena: benches, switches, projectiles, faints --------------------------

func test_an_arena_match_with_switches_and_faints() -> void:
	var team := PackedStringArray(["glintwing", "sparkhound", "cindermole", "tidewisp"])
	var m := ArenaMatch.create("format_2v2", team, team, 11)
	assert_true(m.start(), m.error)
	var views := _views([ArenaMatch.HUMAN, ArenaMatch.AI])
	var live := {}
	var inner := m.run._sim.tick_hook
	m.run._sim.tick_hook = func(st: BattleState) -> void:
		inner.call(st)
		live[m.run.frame_turn.size() - 1] = _take(st, views)
	var hidden := 0
	var fielded := {}
	for t in 8:
		if m.is_over():
			break
		# A switch on turn 1 benches a creature and brings another in.
		assert_true(m.play_turn({}, {"slot": 2, "in": "p1_2"} if t == 0 else {}), m.error)
	assert_gt(m.turn, 3, "several turns were played")
	for f: int in live:
		for sq: Dictionary in live[f]["omniscient"]["squads"]:
			if sq["on_field"]:
				fielded[sq["id"]] = true
		hidden += int((live[f]["omniscient"]["squads"] as Array).size() > (live[f]["p1"]["squads"] as Array).size())
	assert_gt(hidden, 0, "the fog hid something at some moment")
	_agree("arena", live, views, func(v: Perspective) -> Dictionary: return m.run.playback(v),
		func(v: Perspective, f: int) -> Dictionary: return m.run.moment(v, f))
	m.run._sim.tick_hook = inner  # the hook captures m: break the cycle


# --- the overworld's battles: guards, withdrawals, more than two sides -----------

## Plays `turns` turns of `s`, comparing every battle turn. Returns how many
## battle turns were compared.
func _watch(label: String, s: OverworldSession, orders: Callable, turns: int) -> int:
	s.keep_playback = true
	s.open_view = true
	var views := _views(s.players())
	var live := {}  # battle state ID -> frame -> view key -> observation
	s.battle_sim().start_hook = func(st: BattleState) -> void: live[st.id] = {0: _take(st, views)}
	s.battle_sim().tick_hook = func(st: BattleState) -> void:
		var n: int = (live[st.id] as Dictionary).size()
		if n <= st.rules.ticks_per_turn:  # the last call is the resolved turn
			live[st.id][n] = _take(st, views)
	var turns_seen := 0
	for i in turns:
		var before := s.turns_resolved()
		var ids := {}
		for eid: int in s.battles:
			ids[eid] = (s.battles[eid] as OverworldBattle).state.id
		live.clear()
		orders.call(s)
		var guard := 0
		while s.turns_resolved() == before and guard < 4:
			guard += 1
			for p in s.players():
				s.ready(p)
		for eid: int in ids:
			if not live.has(ids[eid]) or s.playback(Perspective.omniscient()).get(eid, {}).is_empty():
				continue
			turns_seen += 1
			# The session calls a side's own squads by their names, live as in
			# playback (observe_battle, playback_moment); the battle knows none.
			for f: int in live[ids[eid]]:
				for v in views:
					OverworldSessionQueries._call_squads(s, OverworldSessionQueries._links(s, eid), live[ids[eid]][f][v.key()]["squads"], v)
			var bad := _agree("%s turn %d" % [label, i + 1], live[ids[eid]], views,
				func(v: Perspective) -> Dictionary: return s.playback(v).get(eid, {}),
				func(v: Perspective, f: int) -> Dictionary:
					var d := s.playback_moment(v, eid, f).duplicate()
					d.erase("engagement")
					return d)
			if not bad.is_empty():
				return turns_seen
	return turns_seen


func test_an_overworld_battle_against_guards_with_a_withdrawal() -> void:
	var s := OverworldSession.create(_l().templates, _l().data_hash, "test_vale", 7)
	var a := Commanders.spawn(s.state, 1, "field_commander", Hex.plot(12, 4, W))
	assert_eq(s.set_route(1, a, PackedInt64Array([Hex.plot(11, 3, W)])), "")
	var fighter := ZoneController.new(1)
	var fought := [0]
	var n := _watch("vale", s, func(x: OverworldSession) -> void:
		if x.clock.phase != PulseClock.Phase.PLANNING:
			return
		for eid: int in x.battles:
			var obs := x.observe_battle(1, eid)
			if obs.is_empty():
				continue
			fought[0] += 1
			var list: Array = fighter.orders(obs)
			if fought[0] == 3:  # one squad leaves the field
				for o: Dictionary in list.slice(0, 1):
					o["type"] = "withdraw"
					o.erase("target")
			x.submit_battle_orders(1, eid, list), 30)
	assert_gt(n, 2, "battle turns were compared")


# --- the guard itself ---------------------------------------------------------------

func test_the_guard_names_the_field_that_differs() -> void:
	var a := {1: {"player": 1, "activity": 2, "hp": [1.0, 0.5]}}
	var b := {1: {"player": 1, "activity": 0, "hp": [1.0, 0.4]}, 2: {"player": 2}}
	var found := {}
	_differ("frame", a, b, found)
	assert_eq(found.keys(), ["frame.*.activity", "frame.*.hp", "frame.* missing"])
