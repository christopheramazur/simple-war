class_name ArenaMatch
extends RefCounted
## A playable Creature Arena match (sw-l1su.52): the player's lineup against
## an AI handler's, turn by turn. Each turn the player gives per-creature
## orders and at most one switch; the AI answers; the battle (a SessionRun of
## a scenario built in memory: a BattleSession, the Game API any battle uses)
## plays one more turn. `commands` keeps every
## turn's commands, so scenario(n) is the whole match as one workshop
## scenario: battles are deterministic, and one run of it gives the same
## battle (the tests check this).
##
## Player 1 is the human (west), player 2 the AI (east). Lineups are in
## roster order: the first `active` creatures start on the field (slot 1 is
## the lead), the rest wait on the bench. A lineup may hold the same creature
## more than once; each copy is its own creature.

const HUMAN := 1
const AI := 2
## Order kinds the player can give a creature on the field (sw-l1su.56).
## AUTO attacks the nearest foe; ATTACK one foe ("target"); HOLD stands;
## ADVANCE attack-moves on the nearest foe (the field's centre when none is
## out); FALL_BACK retreats from the nearest foe it sees; HIGH_GROUND climbs
## to the nearest cell of the highest level; GUARD ("target": an ally) goes
## to stand by an ally and fights what comes; MOVE walks to "x", "y" (m).
## Any order may carry "ability": {"none": true} (do not use one) or
## {"target": key} (use the creature's first active ability on that creature,
## or at it for a point ability; "" for one that needs no target); with "id"
## it names which of its abilities (sw-l1su.71), and a point ability may take
## "x", "y" (m) instead of a target.
## USE (sw-l1su.100) is the ability order: "ability" names the use; out of
## its range, the creature closes in first when it can this turn (use_check)
## and the use waits as a pending cast that goes off once in range. Any use
## may carry "approach": true (the planning UI always sets it): out of range,
## it waits for the creature to come in range rather than being dropped.
## Any order may carry "maneuver" (sw-l1su.98): true uses the creature's
## archetype maneuver (dodge, dash, charge or brace: ArenaMoves.maneuver()) this turn,
## false holds it back; without it the creature judges the moment itself.
const AUTO := "auto"
const ATTACK := "attack"
const HOLD := "hold"
const ADVANCE := "advance"
const FALL_BACK := "fall_back"
const HIGH_GROUND := "high_ground"
const GUARD := "guard"
const MOVE := "move"
const USE := "use"
## An approaching creature stops this far inside its ability's range (m).
const APPROACH_MARGIN_M := OrderReach.APPROACH_MARGIN_M
var format_id: String = "format_1v1"
var seed_value: int = 1
## Creature template IDs in roster order, by player (HUMAN, AI).
var teams: Dictionary = {}
## Squad key per roster place, by player: "p1_0", "p2_3" ...
var keys: Dictionary = {}
## Field slots per side (the format's `active`).
var active: int = 1
var turn_limit: int = 20
## Turns played so far.
var turn: int = 0
## Commands so far, as a workshop script: "<turn>" -> [orders and handler commands].
var commands: Dictionary = {}
## Each handler's stats (sw-l1su.68; to be fleshed out): player ->
## {"command": 1-5}. Command sets the deploy arc's reach.
var handlers: Dictionary = {HUMAN: {"command": 3}, AI: {"command": 3}}
## The abilities each creature brings, chosen before turn 1 (sw-l1su.99):
## squad key -> PackedStringArray of up to DataSchema.LOADOUT_MAX IDs from
## its learnable() list, in priority order. Absent: its template's own
## `abilities` (the default loadout). set_loadout checks and sets one.
var loadouts: Dictionary = {}
## Where the first creatures land, chosen before turn 1 (sw-l1su.68):
## squad key -> Vector2 metres inside the side's deploy arc. Absent: the
## format's stand.
var deploy: Dictionary = {}
## The latest run (turn 0: placed, not played): the battle on its BattleSession.
var run: SessionRun
## What went wrong ("" when fine).
var error: String = ""
## Lines about the last turn: refused orders and switches, the AI's switch.
var notes: PackedStringArray = PackedStringArray()
## Each creature's judgement of its order in the last turn played
## (ArenaJudgement readings by squad key, sw-l1su.60, from each side's
## ArenaHandler; kept by _apply).
var readings: Dictionary = {}
## How many turns running each creature balked at the order its handler
## keeps giving (insistence adds nerve), and that order (ArenaHandler.remember).
var insistence: Dictionary = {}
var last_order: Dictionary = {}
## The human side plays itself (sw-l1su.72): its creatures fight freely and
## its switches and fills follow the same handler rules as the AI's
## (_handler_commands), so both sides of a tournament match play alike.
## Orders, switches and fills given to play_turn are then ignored.
var autoplay: bool = false
## Each side's AI controller profile (sw-l1su.95.2): player -> a
## controller_profile template ID in the arena package. It tunes the
## handler's switches and its creatures' own ability calls (tuning()); the
## human side's applies when it fights freely or plays itself.
var profiles: Dictionary = {HUMAN: BattleCatalog.DEFAULT_PROFILE, AI: BattleCatalog.DEFAULT_PROFILE}
## Each side's battle process (ArenaHandler, sw-4upn.4), made from its profile.
var _controllers: Dictionary = {}
## Whether the run records playback frames (the arena screen's replay);
## a tournament leaves it off to save time.
var playback: bool = true


## Side `player`'s handler params (its battle process's params).
func tuning(player: int) -> Dictionary:
	return handler(player).params


## Side `player`'s controller (sw-4upn.5): the ProfileController of its
## profile, made on first use and again when the profile changes.
func controller(player: int) -> ProfileController:
	var id := String(profiles.get(player, BattleCatalog.DEFAULT_PROFILE))
	if not _controllers.has(player) or String((_controllers[player] as ProfileController).profile.get("id", "")) != id:
		_controllers[player] = ProfileController.new(player, BattleCatalog.arena().profile_values(id), seed_value)
	return _controllers[player]


## Side `player`'s battle process (ArenaHandler), its controller's
## arena_handler: its creatures' judgement and own ability calls, its
## switches and fills, its preview, and when it plays itself its handler's
## commands.
func handler(player: int) -> ArenaHandler:
	return controller(player).arena_handler()


## A new match; `start` places it. `mine` is the player's lineup.
static func create(fmt: String, mine: PackedStringArray, theirs: PackedStringArray, seed_number: int = 1) -> ArenaMatch:
	var m := ArenaMatch.new()
	m.format_id = fmt
	m.seed_value = seed_number
	m.teams = {HUMAN: mine, AI: theirs}
	var t := BattleCatalog.arena().loader.templates
	if t.has(fmt):
		m.active = int(t.values_of(fmt)["active"])
		m.turn_limit = int((t.values_of(fmt).get("victory", {}) as Dictionary).get("turn_limit", 20))
	for p: int in [HUMAN, AI]:
		var ks := PackedStringArray()
		for i in (m.teams[p] as PackedStringArray).size():
			ks.append("p%d_%d" % [p, i])
		m.keys[p] = ks
	return m


## Places both lineups (turn 0). False (and `error`) when it cannot.
func start() -> bool:
	if not BattleCatalog.SCENARIO_OF.has(format_id):
		error = "no arena format '%s'" % format_id
		return false
	for p: int in [HUMAN, AI]:
		if (teams[p] as PackedStringArray).size() < active:
			error = "a lineup needs at least %d creatures for this format" % active
			return false
	var sc := WorkshopScenario.from_dict(scenario(), "arena_match")
	if not sc.is_valid():
		error = "\n".join(sc.errors)
		return false
	run = SessionRun.begin_session(sc, playback)
	if not run.is_ok():
		error = "\n".join(run.errors)
		return false
	return true


## The match as a workshop scenario: the format's turn limit, and every
## command so far as its script.
func scenario() -> Dictionary:
	var t := BattleCatalog.arena().loader.templates
	var stands: Array = t.values_of(format_id)["stands"]
	var field := t.values_of(String(t.values_of(BattleCatalog.SCENARIO_OF[format_id])["map"]))
	var w := int(field["width"])
	var h := int(field["height"])
	var squads := []
	for p: int in [HUMAN, AI]:
		var team: PackedStringArray = teams[p]
		var bench_i := 0
		for i in team.size():
			var s := {"key": keys[p][i], "player": p, "squad": team[i], "facing": 0 if p == HUMAN else 180}
			if i < active:
				# On its format stand; the AI's is the stand's half-turn
				# (ArenaPreview.stand), as a switch-in lands. A point chosen in
				# the deploy arc overrides it (sw-l1su.68).
				var x := int(stands[i]["x"]) if i < stands.size() else 4
				var y := int(stands[i]["y"]) if i < stands.size() else 2 + 4 * i
				s["at"] = [x, y] if p == HUMAN else [w - 1 - x, h - 1 - y]
				if deploy.has(keys[p][i]):
					var at: Vector2 = deploy[keys[p][i]]
					s["at"] = [roundi(at.x), roundi(at.y)]
				s["slot"] = i + 1
			else:
				s["at"] = [1 if p == HUMAN else w - 2, 2 + 3 * bench_i]
				s["bench"] = true
				bench_i += 1
			if loadouts.has(keys[p][i]):
				s["loadout"] = _spawn_list(team[i], loadouts[keys[p][i]])
			squads.append(s)
	var sc := commands.duplicate(true)
	var hs := {}
	for p: int in handlers:
		hs[str(p)] = (handlers[p] as Dictionary).duplicate()
	return {"id": "arena_match", "component": "arena", "doc": "A played Creature Arena match.", "status": "explore",
		"package": BattleCatalog.PACKAGE, "map": BattleCatalog.SCENARIO_OF[format_id], "seed": seed_value, "turns": maxi(turn_limit, 1),
		"squads": squads, "script": sc, "probes": [], "handlers": hs}


## The abilities a creature spawns with for loadout `ids`: those, then its
## archetype's maneuver and evolution, which every creature keeps.
func _spawn_list(id: String, ids: PackedStringArray) -> Array:
	var out := Array(ids)
	var arch := ArenaCreatures.archetype_of(BattleCatalog.arena().loader.templates, BattleCatalog.arena().loader.templates.values_of(id))
	for k: String in ["maneuver", "evolution"]:
		if arch.has(k) and not out.has(arch[k]):
			out.append(arch[k])
	return out


## `player`'s deploy arc: {"centre": Vector2, "radius": float, "field":
## Vector2 (the field's size)} in metres (radius 0: no arc).
func deploy_arc(player: int) -> Dictionary:
	if run == null:
		return {"centre": Vector2.ZERO, "radius": 0.0, "field": Vector2.ZERO}
	var c := BattleSwitch.arc_centre(run.state, player)
	return {"centre": Vector2(c[0], c[1]) / float(Fixed.ONE),
		"radius": float(BattleSwitch.arc_radius(run.state, player)) / Fixed.ONE if run.rules.deploy_arc_m > 0 else 0.0,
		"field": Vector2(run.rules.width, run.rules.height)}


## Whether `at` (metres) is inside `player`'s deploy arc.
func in_deploy_arc(player: int, at: Vector2) -> bool:
	return run != null and BattleSwitch.in_arc(run.state, player, roundi(at.x) * Fixed.ONE, roundi(at.y) * Fixed.ONE)


## Places a first creature (on the field, before turn 1) at `at` in its
## side's deploy arc: the match restarts from the new start. False when the
## turn has begun, it is not a starter, or the point is outside the arc.
func set_deploy(key: String, at: Vector2) -> bool:
	if run == null or turn > 0 or not creature(key)["on_field"]:
		return false
	var p := HUMAN if key.begins_with("p%d_" % HUMAN) else AI
	if not in_deploy_arc(p, at):
		return false
	deploy[key] = Vector2(roundi(at.x), roundi(at.y))
	return start()


## The active abilities creature `key` brings, in priority order: its chosen
## loadout, else its template's `abilities`.
func loadout(key: String) -> PackedStringArray:
	if loadouts.has(key):
		return loadouts[key]
	var p := HUMAN if key.begins_with("p%d_" % HUMAN) else AI
	var i := int(key.get_slice("_", 1))
	if not teams.has(p) or i >= (teams[p] as PackedStringArray).size():
		return PackedStringArray()
	return PackedStringArray(BattleCatalog.arena().loader.templates.values_of(teams[p][i]).get("abilities", []))


## Chooses the abilities creature `key` brings (sw-l1su.99, arena 02 R-M1):
## one to DataSchema.LOADOUT_MAX IDs from its learnable() list, each once, in
## priority order (fighting freely tries them in this order). An empty list
## goes back to its default. Only before turn 1; a placed match restarts.
## Returns "" when set, else why not.
func set_loadout(key: String, ids: PackedStringArray) -> String:
	if turn > 0:
		return "the loadout is chosen before the first turn"
	var p := HUMAN if key.begins_with("p%d_" % HUMAN) else AI
	var i := int(key.get_slice("_", 1))
	if not keys.has(p) or not (keys[p] as PackedStringArray).has(key):
		return "no creature '%s'" % key
	if ids.is_empty():
		loadouts.erase(key)
	else:
		if ids.size() > DataSchema.LOADOUT_MAX:
			return "a creature brings at most %d abilities" % DataSchema.LOADOUT_MAX
		var known := BattleCatalog.arena().learnable(teams[p][i])
		var seen := PackedStringArray()
		for id in ids:
			if not known.has(id):
				return "%s cannot learn '%s'" % [teams[p][i], id]
			if seen.has(id):
				return "'%s' is in the loadout twice" % id
			seen.append(id)
		loadouts[key] = ids.duplicate()
	if run != null and not start():
		return error
	return ""


func state() -> BattleState:
	return run.state if run != null else null


func is_over() -> bool:
	return run != null and (run.state.is_over() or turn >= turn_limit)


## The winner (HUMAN, AI, or 0 for a draw); -1 while the match runs.
func winner() -> int:
	if run == null:
		return -1
	if run.state.is_over() and String(run.state.result.get("reason", "")) != "turn_limit":
		return int(run.state.result.get("winner", 0))
	return _score_at_cap() if is_over() else -1


## How the match ended, in words ("" while it runs).
func result_reason() -> String:
	if run == null or not is_over():
		return ""
	if run.state.is_over() and String(run.state.result.get("reason", "")) != "turn_limit":
		return String(run.state.result.get("reason", ""))
	var a := standing(HUMAN)
	var b := standing(AI)
	return "turn limit: %s" % ("more creatures standing" if a[0] != b[0] else ("more HP left" if winner() != 0 else "even"))


## One creature of the lineup as the UI shows it: {"key", "player",
## "creature", "slot" (0 = bench), "hp", "hp_max" (whole HP), "fainted", "on_field"}.
func creature(key: String) -> Dictionary:
	var p := HUMAN if key.begins_with("p1_") else AI
	var i := int(key.get_slice("_", 1))
	var d := {"key": key, "player": p, "creature": teams[p][i], "slot": 0, "hp": 0, "hp_max": 1, "fainted": false, "on_field": false}
	if run == null or not run.sids.has(key):
		return d
	var sq := run.state.squads
	var row := sq.row_of(run.sids[key])
	if row < 0:
		return d
	d["slot"] = maxi(int(sq.slot[row]), 0)
	d["hp_max"] = maxi(int(sq.hp_max[row]) / Fixed.ONE, 1)
	d["fainted"] = sq.destroyed[row] == 1 or sq.alive[row] <= 0
	d["hp"] = 0 if d["fainted"] else hp_in(run.state, row)
	d["on_field"] = sq.is_active(row)
	# Switched in and still in flight (sw-l1su.13): on the bench until it enters.
	if sq.is_arriving(row):
		d["arriving"] = true
		d["arriving_slot"] = int(sq.entry_slot[row])
	# Melee (sw-l1su.114): held in contact, and with whom.
	d["locked"] = d["on_field"] and MeleeContact.locked(run.state, row)
	d["contact"] = _key_of(int(sq.lock_foe[row])) if d["locked"] else ""
	return d


## Squad row `row`'s whole HP left in `st`, as the UI shows it (creature,
## forecast): its units' own HP (the squad's hp_lost only counts damage, so
## it would never show a heal, sw-l1su.72), rounded up, at most its max.
static func hp_in(st: BattleState, row: int) -> int:
	var left := 0
	for urow in Centroids.units_of(st, row):
		left += maxi(int(st.units.hp[urow]), 0)
	return mini(ceili(float(left) / Fixed.ONE), maxi(int(st.squads.hp_max[row]) / Fixed.ONE, 1))


## Conditional orders (sw-l1su.83, .116): how many triggers creature `key`
## can keep in mind this battle (its training; 0 none).
func trigger_slots(key: String) -> int:
	if run == null or not run.sids.has(key):
		return 0
	var row := run.state.squads.row_of(run.sids[key])
	return ArenaTriggers.slots(run.state, row) if row >= 0 else 0


## The seconds creature `key` takes to notice a trigger (its Instinct).
func trigger_delay_s(key: String) -> float:
	if run == null or not run.sids.has(key):
		return 0.0
	var row := run.state.squads.row_of(run.sids[key])
	return float(ArenaTriggers.delay_ticks(run.state, row)) / run.rules.tps if row >= 0 else 0.0


## The triggers and actions a when row may name, with each trigger's default
## n: {"if": [...], "then": [...], "n": [...]}.
static func trigger_menu() -> Dictionary:
	return {"if": ArenaTriggers.TRIGGERS.duplicate(), "then": ArenaTriggers.ACTIONS.duplicate(), "n": ArenaTriggers.DEFAULT_N.duplicate()}


## Every creature of `player`'s lineup, in roster order (creature()).
func lineup(player: int) -> Array:
	var out := []
	for k: String in keys[player]:
		out.append(creature(k))
	return out


## Plays the next turn. `orders`: squad key -> {"type": one of the order
## kinds above, "target": key, "x", "y", "ability": {"target": key}}; a
## creature on the field without one fights freely (AUTO). Ability uses past
## the side's energy are dropped (named in `notes`), first come first served
## in roster order. `switch`: {} or {"slot": field slot, "in": bench key}. `fills`:
## slot -> bench key for the slots a faint emptied (forced_slots); a slot
## without one gets the first creature on the bench in roster order (arena 01
## §2.8, the timeout default). Forced fills are free of the one-switch limit.
## Orders and switches the battle refuses are dropped and named in `notes`.
## False (and `error`) when the turn could not be played at all.
func play_turn(orders: Dictionary, switch: Dictionary = {}, fills: Dictionary = {}) -> bool:
	notes = PackedStringArray()
	error = ""
	if run == null or is_over():
		error = "the match is over"
		return false
	var t := turn + 1
	var entries := turn_entries(orders, switch, fills)
	# The run goes on from where it stands (SessionRun.play_next): orders in
	# its read form, metres in fixed point.
	var read := []
	for e: Dictionary in entries:
		read.append(read_form(e))
	var errs := run.errors.size()
	if not run.play_next(read):
		error = "\n".join(run.errors.slice(errs)) if run.errors.size() > errs else "the battle is over"
		run.errors.resize(errs)
		return false
	commands[str(t)] = entries
	for r: Dictionary in run.refusals:
		if int(r.get("turn", 0)) == t:
			notes.append("%s switch refused: %s" % ["Your" if int(r["player"]) == HUMAN else "The opponent's", r["reason"]])
	turn = t
	return true


## How hard creature `by`'s element hits creature `on`'s (sw-l1su.39): the
## element chart's permille (1000 neutral, 2000 a double, 500 a half, 0
## immune). Elements are public, so this reveals nothing.
func matchup(by: String, on: String) -> int:
	var t := BattleCatalog.arena().loader.templates
	var a := String(t.values_of(String(creature(by).get("creature", ""))).get("element", "")) if not by.is_empty() else ""
	var d := String(t.values_of(String(creature(on).get("creature", ""))).get("element", "")) if not on.is_empty() else ""
	return ArenaFormula.type_multiplier(run.rules.arena_chart, a, d) if run != null else ArenaFormula.NEUTRAL


## A creature's centre in `st` (metres).
func pos_in(st: BattleState, key: String) -> Vector2:
	var row := st.squads.row_of(run.sids[key])
	return Vector2(float(st.squads.cx[row]), float(st.squads.cy[row])) / Fixed.ONE if row >= 0 else Vector2.ZERO


## The turn's entries for both sides (play_turn and ArenaForecast.of): each human
## creature's judged order (and its ability use), the fills and the switch,
## then the AI's. Judging writes the readings, insistence and notes.
func turn_entries(orders: Dictionary, switch: Dictionary, fills: Dictionary) -> Array:
	var entries := []
	if autoplay:
		entries.append_array(_handler_commands(HUMAN))
		entries.append_array(_handler_commands(AI))
		return entries
	# Each creature judges its order and makes its own ability calls; the
	# fills and the switch as given (the side's battle process, ArenaHandler).
	entries.append_array(_apply(HUMAN, handler(HUMAN).orders(view(HUMAN), orders)))
	entries.append_array(ArenaHandler.fills(view(HUMAN), fills, switch))
	entries.append_array(_handler_commands(AI))
	return entries


## The first frame of turn `t` in the latest run (its playback).
func turn_start_frame(t: int) -> int:
	if run == null:
		return 0
	for f in run.frame_turn.size():
		if run.frame_turn[f] == t:
			return maxi(f - 1, 0)
	return maxi(run.frame_turn.size() - 1, 0)


## One creature's order as a script entry, or {} (nothing to do, or refused:
## notes). AUTO attacks the nearest foe on the field; an attack on a foe the
## creature cannot see yet becomes an attack-move to where the foe stands, so
## it closes in. The other kinds are described with the constants.
func _order(player: int, key: String, o: Dictionary) -> Dictionary:
	if not run.sids.has(key):
		return {}
	var kind := String(o.get("type", AUTO))
	match kind:
		HOLD, FALL_BACK:
			# BattleOrders.checked: a refused fall-back holds.
			return _checked(player, {"squad": key, "type": kind})
		MOVE:
			if o.has("x") and o.has("y"):
				return _checked(player, {"squad": key, "type": "move", "x": roundi(float(o["x"])), "y": roundi(float(o["y"]))})
			return _checked(player, {"squad": key, "type": HOLD})
		HIGH_GROUND, GUARD, ADVANCE:
			# The battle's own intent orders (BattleIntents), as any battle
			# resolves them.
			return _checked(player, _intent(key, kind, String(o.get("target", ""))))
		USE:
			# The "use" intent (BattleIntents): close in when out of range
			# (attack-moving at a foe, walking otherwise); in range, fight
			# the foe it is aimed at, or hold.
			var use: Dictionary = o.get("ability", {}) if o.get("ability") is Dictionary else {}
			return _checked(player, _use_intent(player, key, use))
	var target := String(o.get("target", ""))
	if kind == AUTO or not creature(target).get("on_field", false):
		# Its own call: its preferred foe (sw-l1su.71), else the nearest.
		var seat := view(player)
		target = ArenaHandler.preferred_foe(seat, key) if not ArenaHandler.prefers(seat, key).is_empty() else _nearest_foe(player, key)
	if target.is_empty():
		return _checked(player, {"squad": key, "type": HOLD})
	# Engage (BattleIntents): an attack, or an attack-move on a foe not seen yet.
	return _checked(player, _intent(key, BattleIntents.ENGAGE, target))


## Intent `kind` (BattleIntents) for creature `key`, aimed at creature
## `target` ("" none), as a script entry in keys; _checked resolves it.
func _intent(key: String, kind: String, target: String) -> Dictionary:
	var e := {"squad": key, "type": kind}
	if run.sids.has(target):
		e["target"] = target
	return e


## The "use" intent (BattleIntents.USE) for creature `key`'s ability use
## `use` ({"id", "target" key or "x", "y" m}), in keys and metres: its
## ability aimed as ArenaMoves.ability_entry aims it (approach-then-cast), "target" the
## creature it is aimed at, "hostile" from the ability's aim. With no such
## ability, one not ready, or no sensible aim, it names no aim (it holds).
func _use_intent(player: int, key: String, use: Dictionary) -> Dictionary:
	var info := moves().ability(key, String(use.get("id", "")))
	var e := {"squad": key, "type": BattleIntents.USE, "ability": {}, "hostile": String(info.get("aim", "")) in ["foe", "ground"]}
	if info.is_empty() or not creature(key).get("on_field", false):
		return e
	e["ability"] = {"id": String(info["id"])}
	if not bool(info["ready"]):
		return e
	var entry := _use_entry(player, key, info, use)
	if entry.has("target"):
		e["ability"] = entry
		e["target"] = String(entry["target"])
	elif entry.has("x"):
		e["ability"] = entry
		var c := creature(String(use.get("target", "")))
		if c.get("on_field", false):
			e["target"] = String(c["key"])
	return e


## Ability `info`'s use entry for an order that may close in first
## (ArenaMoves.ability_entry with "approach"; {} when it has no sensible aim).
func _use_entry(player: int, key: String, info: Dictionary, use: Dictionary) -> Dictionary:
	var with := use.duplicate()
	with["approach"] = true
	return moves().ability_entry(player, key, info, String(use.get("target", "")), with)


## Its creatures' abilities as the battle has them (ArenaMoves; made on
## each call, as view() is, so it never holds the match in a cycle).
func moves() -> ArenaMoves:
	return ArenaMoves.new(self)


## What seat `player` may see of the battle now (sw-4upn.2): the read-only
## observation ArenaAI and ArenaJudgement decide from.
func view(player: int) -> BattleView:
	return BattleView.of(self, player)


## Keeps what side `player`'s battle process decided (ArenaHandler.orders or
## commands, `res`): each judged creature's reading and memory (insistence
## counts up while its handler repeats an order it balked at; anything else
## starts again), and the turn's notes; the readings of its creatures not
## judged this turn are dropped. Returns its script entries.
func _apply(player: int, res: Dictionary) -> Array:
	var judged: Dictionary = res["readings"]
	for k: String in readings.keys():
		if k.begins_with("p%d_" % player) and not judged.has(k):
			readings.erase(k)
	for k: String in judged:
		readings[k] = judged[k]
	for k: String in res["memory"]:
		var mem: Dictionary = res["memory"][k]
		if int(mem["insistence"]) > 0:
			insistence[k] = int(mem["insistence"])
		else:
			insistence.erase(k)
		last_order[k] = String(mem["last_order"])
	for line: String in res["notes"]:
		notes.append(line)
	return res["entries"]


## The squad key of squad ID `sid` ("" none).
func _key_of(sid: int) -> String:
	for k: String in run.sids:
		if run.sids[k] == sid:
			return k
	return ""


## `e` when the battle would accept it (BattleOrders.validate on the state the
## turn starts from), else {} and, when `say`, a note. One bad order never
## stops the run.
func _checked(player: int, e: Dictionary, say: bool = true) -> Dictionary:
	var c := BattleOrders.checked(run.state, player, _sim_form(e))
	var err := String(c["why"])
	if err.is_empty():
		var basic: Dictionary = c["order"]
		if not BattleIntents.is_intent(e) and String(basic["type"]) == String(e.get("type", "")):
			return e
		# An intent resolved, or a refused fall-back held.
		return _entry_of(basic)
	if say and player == HUMAN:
		notes.append("%s: order not given (%s)" % [_name(e["squad"]), err])
	return {}


## Why the battle would refuse `e` (a script entry in metres and keys), or "".
func _refusal(player: int, e: Dictionary) -> String:
	return BattleOrders.validate(run.state, player, _sim_form(e))


## A script entry as the battle reads it (sw-4upn.3): metres in fixed point
## and squad keys as squad IDs, in its abilities and a "use" intent's
## ability too.
func _sim_form(e: Dictionary) -> Dictionary:
	var check := read_form(e)
	check["squad"] = run.sids.get(e["squad"], -1)
	if check.has("target"):
		check["target"] = run.sids.get(check["target"], -1)
	var uses: Array = (check.get("abilities", []) as Array).duplicate()
	if check.get("ability") is Dictionary:
		var a: Dictionary = check["ability"]
		for k: String in ["x", "y"]:
			if a.has(k):
				a[k] = int(a[k]) * Fixed.ONE
		uses.append(a)
	for a: Dictionary in uses:
		if a.has("target"):
			a["target"] = run.sids.get(a["target"], -1)
	return check


## A basic battle order (fixed point, squad IDs) as a script entry: whole
## metres, keys.
func _entry_of(basic: Dictionary) -> Dictionary:
	var e := {"squad": _key_of(int(basic["squad"])), "type": String(basic["type"])}
	if basic.has("x"):
		e["x"] = roundi(float(basic["x"]) / Fixed.ONE)
		e["y"] = roundi(float(basic["y"]) / Fixed.ONE)
	if basic.has("target"):
		e["target"] = _key_of(int(basic["target"]))
	return e


## A script entry as the run reads it: metres in fixed point, an ability's
## aim too (keys stay keys: SessionRun maps them).
static func read_form(e: Dictionary) -> Dictionary:
	var r := e.duplicate(true)
	for k: String in ["x", "y"]:
		if r.has(k):
			r[k] = int(r[k]) * Fixed.ONE
	if r.has("keep"):
		r["keep"] = [WorkshopScenario.to_fixed(r["keep"][0]) if float(r["keep"][0]) >= 0.0 else -1, WorkshopScenario.to_fixed(r["keep"][1])]
	for a: Dictionary in r.get("abilities", []):
		for k: String in ["x", "y"]:
			if a.has(k):
				a[k] = int(a[k]) * Fixed.ONE
	return r


## How creature `key` would judge order `want` if the turn were fought now
## (the planning preview: the same reading play_turn will make, with no
## notes left behind).
func reading(key: String, want: Dictionary) -> Dictionary:
	if run == null or not run.sids.has(key) or is_over():
		return {}
	var kept := notes.duplicate()
	var p := HUMAN if key.begins_with("p1_") else AI
	var rd := handler(p).judge(view(p), key, want)
	notes = kept
	# Whether the ability it is told to use can go where it is aimed
	# (sw-l1su.100): use_check, for the intent line.
	var use: Variant = want.get("ability")
	if use is Dictionary and (use as Dictionary).has("id"):
		rd["ability_check"] = moves().use_check(key, use)
	return rd


# --- targeting preferences (sw-l1su.71) --------------------------------------------

## Creature `key`'s targeting preferences, most important first ([] none;
## ArenaHandler.prefers).
func prefers(key: String) -> Array:
	return ArenaHandler.prefers(view(_side_of(key)), key)


## The foes on the field (within `within` m of `key`; -1 any distance) ranked
## by `key`'s preferences, best first (ArenaHandler.rank_foes on `player`'s
## view). `element` is the element it hits with (an ability's; "" its own).
func rank_foes(player: int, key: String, element: String = "", within: float = -1.0) -> PackedStringArray:
	return ArenaHandler.rank_foes(view(player), key, element, within)


## The foe creature `key` would pick by its preferences, aiming ability
## `ability_id` or fighting (""), within `within` m (-1 any); "" none, or no
## preferences (ArenaHandler.preferred_foe).
func preferred_foe(key: String, ability_id: String = "", within: float = -1.0) -> String:
	return ArenaHandler.preferred_foe(view(_side_of(key)), key, ability_id, within)


## The side creature `key` is on.
func _side_of(key: String) -> int:
	return HUMAN if key.begins_with("p%d_" % HUMAN) else AI


## The squad's position in metres.
func _pos(key: String) -> Vector2:
	var sq := run.state.squads
	var row := sq.row_of(run.sids[key])
	return Vector2(float(sq.cx[row]), float(sq.cy[row])) / Fixed.ONE


## The key of the foe on the field nearest to `key`, or "".
func _nearest_foe(player: int, key: String) -> String:
	var me := _pos(key)
	var best := ""
	var best_d := INF
	for c: Dictionary in lineup(AI if player == HUMAN else HUMAN):
		if c["on_field"]:
			var d := me.distance_squared_to(_pos(c["key"]))
			if d < best_d:
				best_d = d
				best = c["key"]
	return best


## The AI handler's commands for `player` next turn (the AI's side, or the
## human's under autoplay): its battle process's (ArenaHandler.commands:
## each creature fights freely, judged, with its own ability call; forced
## fills; at most one switch by its doctrine).
func _handler_commands(player: int) -> Array:
	return _apply(player, handler(player).commands(view(player)))


## Readies `player`'s side as an AI handler would at preview (sw-l1su.78,
## .104), before the first turn: its leads chosen against the foe's public
## sheet (ArenaAI.pick_leads; `leads` false keeps roster order) and each
## creature's loadout by `loadout_mode` (ArenaAI.DEFAULT: its own abilities;
## PICK: ArenaAI.pick_loadout against the foe sheet; RANDOM: drawn by the
## seed). Restarts a placed match. Returns "" or why not.
func prepare_ai(player: int, loadout_mode: String = ArenaAI.PICK, leads: bool = true) -> String:
	if turn > 0:
		return "the AI prepares before the first turn"
	var plan := ArenaHandler.prepare(view(player), loadout_mode, leads)
	teams[player] = plan["team"]
	for k: String in keys[player]:
		deploy.erase(k)
		if (plan["loadouts"] as Dictionary).has(k):
			loadouts[k] = plan["loadouts"][k]
		else:
			loadouts.erase(k)
	if run != null and not start():
		return error
	return ""


## Where `player`'s handler lands a switch-in for creature `out` ("": a
## fill), or null (the slot's stand): ArenaHandler.landing_spot.
func landing_spot(player: int, out: String = "") -> Variant:
	return ArenaHandler.landing_spot(view(player), out)


## `player`'s field slots that a faint emptied and the bench can fill.
func forced_slots(player: int) -> PackedInt64Array:
	return BattleSwitch.forced_slots(run.state, player) if run != null else PackedInt64Array()


## [creatures standing, HP left, HP in all] of `player`'s lineup.
func standing(player: int) -> Array:
	var n := 0
	var hp := 0
	var total := 0
	for c: Dictionary in lineup(player):
		total += int(c["hp_max"])
		if not c["fainted"]:
			n += 1
			hp += int(c["hp"])
	return [n, hp, total]


## The format's turn-limit rule, count_then_hp (arena 01 §4): more creatures
## standing wins; then the larger share of HP left; else a draw. Used when
## the battle itself has not decided at the cap: the sim's own rule
## (TurnResolution.count_hp_leader, sw-l1su.14), which a format's
## victory.score selects in the battle too.
func _score_at_cap() -> int:
	return TurnResolution.count_hp_leader(run.state)


func _name(key: String) -> String:
	var c := creature(key)
	return String(BattleCatalog.arena().loader.templates.values_of(c["creature"]).get("name", c["creature"]))
