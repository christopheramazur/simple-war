class_name ArenaMatch
extends RefCounted
## A playable Creature Arena match (sw-l1su.52): the player's lineup against
## an AI handler's, turn by turn. Each turn the player gives per-creature
## orders and at most one switch; the AI answers; the battle (a WorkshopRun of
## a scenario built in memory) plays one more turn. `commands` keeps every
## turn's commands, so scenario(n) is the whole match as one workshop
## scenario: battles are deterministic, and one run of it gives the same
## battle (the tests check this).
##
## Player 1 is the human (west), player 2 the AI (east). Lineups are in
## roster order: the first `active` creatures start on the field (slot 1 is
## the lead), the rest wait on the bench. A lineup may hold the same creature
## more than once; each copy is its own creature.

const PACKAGE := "arena"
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
## archetype maneuver (dodge, dash, charge or brace: maneuver()) this turn,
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
## Forecast path samples, every this many ticks (sw-l1su.66).
const SAMPLE_TICKS := 3
## The arena handler's shared energy pool, which abilities spend.
const ENERGY := "arena_energy"
## A band index in DataSchema.BANDS: a creature spends its own pools freely
## only while they stay out of Broken, and not once its Morale is Broken
## (spends_freely).
const FRAYING_BAND := 1
## The handler's defaults; a side's AI controller profile (`profiles`,
## sw-l1su.95.2) overrides them from its battle params (tuning()).
## The AI heals an ally below this share of its HP.
const AI_HEAL_BELOW_PCT := 60
## The AI buffs itself or its side when a foe is this close (m).
const AI_BUFF_WITHIN_M := 18.0
## The AI switches a creature out below this share of its HP...
const AI_SWITCH_BELOW_PCT := 35
## ... for a bench creature with at least this share.
const AI_SWITCH_INTO_PCT := 60
## A creature's own call (sw-l1su.71): an ability tagged low_hp waits until
## it is under this share of its HP; a field or a buff centred on itself goes
## up when a foe is this close (m).
const LOW_HP_PCT := 40
const FIELD_WITHIN_M := 45.0
## Features a breaker's sweep clears (traps), and the roles the "casters"
## preference picks out.
const TRAP_FEATURES: Array[String] = ["scree", "rime", "bramble", "cinder_bed", "static_ground", "dust_drift",
	"murk", "caltrops", "rot_mire", "mirage", "glass_field"]
const CASTER_ROLES: Array[String] = ["support", "controller", "disruptor"]
## The arena package's default AI handler (a controller_profile template
## whose battle process is "arena_handler").
const DEFAULT_PROFILE := "arena_handler"
## The handler params a profile may set, with their defaults (tuning()).
const TUNING: Dictionary = {"heal_below_pct": AI_HEAL_BELOW_PCT, "buff_within_m": AI_BUFF_WITHIN_M,
	"switch_below_pct": AI_SWITCH_BELOW_PCT, "switch_into_pct": AI_SWITCH_INTO_PCT, "low_hp_pct": LOW_HP_PCT,
	"field_within_m": FIELD_WITHIN_M, "repeat_max": 2}

## Arena saves (save_data, save_to): the data's version, and the bytes every
## save file starts with, so other files are never decoded.
const SAVE_VERSION := 1
const SAVE_MAGIC := "SIMPLEWAR-ARENA\n"
## Why the last from_save / save_to / load_from failed ("" on success).
static var last_error: String = ""

## format id -> the arena scenario template that plays it.
const SCENARIO_OF: Dictionary = {
	"format_1v1": "arena_format_1v1",
	"format_2v2": "arena_format_2v2",
	"format_3v3": "arena_format_3v3",
}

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
## The latest run (turn 0: placed, not played).
var run: WorkshopRun
## What went wrong ("" when fine).
var error: String = ""
## Lines about the last turn: refused orders and switches, the AI's switch.
var notes: PackedStringArray = PackedStringArray()
## Each creature's judgement of its order in the last turn played
## (ArenaJudgement.judge readings, by squad key; sw-l1su.60).
var readings: Dictionary = {}
## How many turns running each creature balked at the order its handler
## keeps giving (insistence adds nerve), and that order (ArenaJudgement).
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
var profiles: Dictionary = {HUMAN: DEFAULT_PROFILE, AI: DEFAULT_PROFILE}
var _tuning: Dictionary = {}
## Whether the battle plays through a BattleSession (SessionRun, sw-l1su.95.4:
## the Game API any battle uses; the default) rather than straight on a
## WorkshopRun. Both give the same battle.
var on_session: bool = true
## Whether the run records playback frames (the arena screen's replay);
## a tournament leaves it off to save time.
var playback: bool = true


## The arena package's loader (shared with the workshop).
static func loader() -> PackageLoader:
	return WorkshopRun.loader_for(PACKAGE)


## Creature template IDs a lineup can draw from, in file order.
static func roster() -> PackedStringArray:
	var out := PackedStringArray()
	var t := loader().templates
	for id in t.ids():
		if t.kind_of(id) == "creature" and not t.is_abstract(id) and t.values_of(id).has("unit"):
			out.append(id)
	return out


## Every ability creature template `id` can bring into a battle (sw-l1su.99):
## its own `abilities` (the default loadout), then its `learnable` list.
static func learnable(id: String) -> PackedStringArray:
	var t := loader().templates
	if not t.has(id):
		return PackedStringArray()
	var v := t.values_of(id)
	var out := PackedStringArray(v.get("abilities", []))
	for a: String in v.get("learnable", []):
		if not out.has(a):
			out.append(a)
	return out


## The formats a match can be played in: [{"id", "name", "active", "brought"}].
static func formats() -> Array:
	var out := []
	var t := loader().templates
	for id: String in SCENARIO_OF:
		if t.has(id) and t.has(SCENARIO_OF[id]):
			var v := t.values_of(id)
			out.append({"id": id, "name": String(v.get("name", id)), "active": int(v["active"]), "brought": int(v["brought"])})
	return out


## The AI handler profiles in the arena package (controller_profile
## templates whose battle process is "arena_handler"), in file order.
static func handler_profiles() -> PackedStringArray:
	var out := PackedStringArray()
	var t := loader().templates
	for id in t.ids():
		if t.kind_of(id) == "controller_profile" and String((t.values_of(id).get("battle", {}) as Dictionary).get("process", "")) == "arena_handler":
			out.append(id)
	return out


## The saved teams in the arena package (team_sheet templates, sw-l1su.95.3),
## in file order: [{"id", "name", "text", "team" (creature IDs), "format"
## ("" any), "handler" ("" none)}]. Creatures not in the roster are left out.
static func team_sheets() -> Array:
	var out := []
	var t := loader().templates
	var known := roster()
	for id in t.ids():
		if t.kind_of(id) != "team_sheet":
			continue
		var v := t.values_of(id)
		var team := PackedStringArray()
		for c: String in v.get("team", []):
			if known.has(c):
				team.append(c)
		out.append({"id": id, "name": String(v.get("name", id)), "text": String(v.get("text", "")), "team": team,
			"format": String(v.get("format", "")), "handler": String(v.get("handler", ""))})
	return out


## A battle-only skirmish side's lineup drawn at random (skirmish_lineup).
const RANDOM_TEAM := "random"


## The lineup a battle-only skirmish side starts with (sw-l1su.95.3):
## `choice` is a team_sheet ID (its creatures, cut to the format's `brought`),
## RANDOM_TEAM (drawn by `profile` from the roster, seeded) or anything else
## for none ([]: the player recruits in the arena screen).
static func skirmish_lineup(choice: String, fmt: String, profile: String, seed_number: int) -> PackedStringArray:
	var t := loader().templates
	var brought := int(t.values_of(fmt).get("brought", 6)) if t.has(fmt) else 6
	if choice == RANDOM_TEAM:
		return profile_lineup(profile, roster(), brought, seed_number)
	for s: Dictionary in team_sheets():
		if s["id"] == choice:
			return (s["team"] as PackedStringArray).slice(0, brought)
	return PackedStringArray()


## Profile `id`'s handler params over the defaults (TUNING); the defaults
## for an unknown profile.
static func profile_tuning(id: String) -> Dictionary:
	var out := TUNING.duplicate()
	var t := loader().templates
	if t.has(id) and t.kind_of(id) == "controller_profile":
		var params: Dictionary = (t.values_of(id).get("battle", {}) as Dictionary).get("params", {})
		for k: String in params:
			if out.has(k):
				out[k] = float(params[k]) if out[k] is float else int(params[k])
	return out


## Side `player`'s handler params (profile_tuning of its profile).
func tuning(player: int) -> Dictionary:
	var id := String(profiles.get(player, DEFAULT_PROFILE))
	if not _tuning.has(player) or _tuning[player][0] != id:
		_tuning[player] = [id, profile_tuning(id)]
	return _tuning[player][1]


func _tune(key: String, param: String) -> Variant:
	return tuning(HUMAN if key.begins_with("p%d_" % HUMAN) else AI)[param]


## The AI's lineup: `size` creatures drawn from `pool` by `seed_value`
## (deterministic), each species at most twice while the pool allows it
## (a profile's repeat_max: profile_lineup).
static func ai_team(pool: PackedStringArray, size: int, seed_value: int) -> PackedStringArray:
	return profile_lineup(DEFAULT_PROFILE, pool, size, seed_value)


## Profile `profile`'s lineup: `size` creatures drawn from `pool` by
## `seed_value` (deterministic), each species at most its repeat_max times
## while the pool allows it.
static func profile_lineup(profile: String, pool: PackedStringArray, size: int, seed_value: int) -> PackedStringArray:
	var repeat := maxi(int(profile_tuning(profile)["repeat_max"]), 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["arena_ai_team", seed_value])
	var out := PackedStringArray()
	var used := {}
	var guard := 0
	while out.size() < size and not pool.is_empty() and guard < 200:
		guard += 1
		var id := pool[rng.randi_range(0, pool.size() - 1)]
		if int(used.get(id, 0)) >= repeat and guard < 100:
			continue
		used[id] = int(used.get(id, 0)) + 1
		out.append(id)
	return out


## A new match; `start` places it. `mine` is the player's lineup.
static func create(fmt: String, mine: PackedStringArray, theirs: PackedStringArray, seed_number: int = 1) -> ArenaMatch:
	var m := ArenaMatch.new()
	m.format_id = fmt
	m.seed_value = seed_number
	m.teams = {HUMAN: mine, AI: theirs}
	var t := loader().templates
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
	if not SCENARIO_OF.has(format_id):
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
	run = SessionRun.begin_session(sc, playback) if on_session else WorkshopRun.begin(sc, playback)
	if not run.is_ok():
		error = "\n".join(run.errors)
		return false
	return true


# --- save, load and replay (sw-l1su.95.5) ---------------------------------------

## The match as save data: its setup (format, seed, lineups, handlers and
## their profiles, loadouts, first places), every turn's commands, and the
## creatures' judgement memory, with the content's hash and the battle's.
## Battles are deterministic, so loading plays the commands again
## (from_save): the save is also the match's replay.
func save_data() -> Dictionary:
	var d := {}
	for k: String in deploy:
		d[k] = [roundi((deploy[k] as Vector2).x), roundi((deploy[k] as Vector2).y)]
	var lo := {}
	for k: String in loadouts:
		lo[k] = Array(loadouts[k])
	return {"version": SAVE_VERSION, "data_hash": loader().data_hash, "format": format_id, "seed": seed_value,
		"teams": {HUMAN: Array(teams[HUMAN]), AI: Array(teams[AI])}, "handlers": handlers.duplicate(true),
		"profiles": profiles.duplicate(), "loadouts": lo, "deploy": d, "autoplay": autoplay,
		"turn": turn, "commands": commands.duplicate(true), "insistence": insistence.duplicate(),
		"last_order": last_order.duplicate(), "readings": readings.duplicate(true),
		"hash": run.state.state_hash_hex() if run != null else ""}


## A match from save_data, played up to where it was saved; null (and
## last_error) when the save is unreadable, the content has changed, or the
## commands no longer give the saved battle. `with_playback` records the
## replay frames of every turn played so far.
static func from_save(data: Variant, with_playback: bool = true) -> ArenaMatch:
	last_error = ""
	if typeof(data) != TYPE_DICTIONARY or data.get("version") != SAVE_VERSION:
		last_error = "not an arena save"
		return null
	if String(data["data_hash"]) != loader().data_hash:
		last_error = "content differs from the save's (different mods or version)"
		return null
	var teams_in: Dictionary = data["teams"]
	var m := create(String(data["format"]), PackedStringArray(teams_in[HUMAN]), PackedStringArray(teams_in[AI]), int(data["seed"]))
	m.handlers = (data["handlers"] as Dictionary).duplicate(true)
	m.profiles = (data["profiles"] as Dictionary).duplicate()
	m.autoplay = bool(data.get("autoplay", false))
	m.playback = with_playback
	for k: String in data["loadouts"]:
		m.loadouts[k] = PackedStringArray(data["loadouts"][k])
	for k: String in data["deploy"]:
		m.deploy[k] = Vector2(data["deploy"][k][0], data["deploy"][k][1])
	if not m.start():
		last_error = m.error
		return null
	var cmds: Dictionary = data["commands"]
	for t in range(1, int(data["turn"]) + 1):
		var read := []
		for e: Dictionary in cmds.get(str(t), []):
			read.append(_read_form(e))
		if not m.run.play_next(read):
			last_error = "turn %d no longer plays: %s" % [t, "\n".join(m.run.errors)]
			return null
		m.turn = t
	m.commands = cmds.duplicate(true)
	m.insistence = (data["insistence"] as Dictionary).duplicate()
	m.last_order = (data["last_order"] as Dictionary).duplicate()
	m.readings = (data["readings"] as Dictionary).duplicate(true)
	if m.run.state.state_hash_hex() != String(data["hash"]):
		last_error = "the saved commands no longer give the saved battle"
		return null
	return m


## Writes the match to `path` (a file starting with SAVE_MAGIC). Returns
## whether it was written (last_error says why not).
func save_to(path: String) -> bool:
	last_error = ""
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		last_error = "could not write " + path
		return false
	f.store_buffer(SAVE_MAGIC.to_utf8_buffer())
	f.store_buffer(var_to_bytes(save_data()))
	f.close()
	return true


## The match saved at `path` (from_save), or null (last_error).
static func load_from(path: String, with_playback: bool = true) -> ArenaMatch:
	last_error = ""
	if not FileAccess.file_exists(path):
		last_error = "no such save"
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var head := SAVE_MAGIC.to_utf8_buffer()
	if bytes.size() <= head.size() or bytes.slice(0, head.size()) != head:
		last_error = "not an arena save"
		return null
	return from_save(bytes_to_var(bytes.slice(head.size())), with_playback)


## The match as a workshop scenario: the format's turn limit, and every
## command so far as its script.
func scenario() -> Dictionary:
	var t := loader().templates
	var stands: Array = t.values_of(format_id)["stands"]
	var field := t.values_of(String(t.values_of(SCENARIO_OF[format_id])["map"]))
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
		"package": PACKAGE, "map": SCENARIO_OF[format_id], "seed": seed_value, "turns": maxi(turn_limit, 1),
		"squads": squads, "script": sc, "probes": [], "handlers": hs}


## The abilities a creature spawns with for loadout `ids`: those, then its
## archetype's maneuver and evolution, which every creature keeps.
func _spawn_list(id: String, ids: PackedStringArray) -> Array:
	var out := Array(ids)
	var arch := ArenaCreatures.archetype_of(loader().templates, loader().templates.values_of(id))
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
	return PackedStringArray(loader().templates.values_of(teams[p][i]).get("abilities", []))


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
		var known := learnable(teams[p][i])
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
	# HP left from its units' own HP: the squad's hp_lost only counts damage,
	# so it would never show a heal (sw-l1su.72).
	var left := 0
	for urow in Centroids.units_of(run.state, row):
		left += maxi(int(run.state.units.hp[urow]), 0)
	d["fainted"] = sq.destroyed[row] == 1 or sq.alive[row] <= 0
	d["hp"] = 0 if d["fainted"] else mini(ceili(float(left) / Fixed.ONE), d["hp_max"])
	d["on_field"] = sq.is_active(row)
	# Switched in and still in flight (sw-l1su.13): on the bench until it enters.
	if sq.is_arriving(row):
		d["arriving"] = true
		d["arriving_slot"] = int(sq.entry_slot[row])
	# Melee (sw-l1su.114): held in contact, and with whom.
	d["locked"] = d["on_field"] and MeleeContact.locked(run.state, row)
	d["contact"] = _key_of(int(sq.lock_foe[row])) if d["locked"] else ""
	return d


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
	var entries := _entries(orders, switch, fills)
	# The run goes on from where it stands (WorkshopRun.play_next): orders in
	# its read form, metres in fixed point.
	var read := []
	for e: Dictionary in entries:
		read.append(_read_form(e))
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


## How the next turn will play if fought now with these orders, switch and
## fills (sw-l1su.66): the same judged entries play_turn would give, for both
## sides, run on a scratch copy of the battle, so it is exact. Nothing of the
## match changes. {"paths": key -> PackedVector2Array (metres: where it
## stands now, then every SAMPLE_TICKS), "hp": key -> [before, after],
## "fainted": [keys], "shots": [{"from" (key), "to" (metres: where the shot
## ended), "victim" (key or ""), "lobbed", "aoe" (m), "tick"}], "abilities":
## [{"key", "ability", "target" (key or ""), "point" (metres or null),
## "radius", "affects", "tick"}], "entries": the judged entries, "predicted":
## the opponent's keys whose orders were guessed} or {}.
##
## Fog of intent (sw-l1su.82): unless `exact`, the opponent's real plan
## (its judged orders, ability calls and switches) is not used: each of its
## creatures on the field is predicted to fight freely, unjudged, with no
## ability and no switch (`predicted_orders`), from what the player can see.
## Own creatures stay exact against that guess. `exact` (tools, tests) runs
## the turn as it will play. Under autoplay both sides are the AI's, exact.
func forecast(orders: Dictionary, switch: Dictionary = {}, fills: Dictionary = {}, exact: bool = false) -> Dictionary:
	if run == null or is_over():
		return {}
	var kept := [readings.duplicate(true), notes.duplicate(), insistence.duplicate(), last_order.duplicate()]
	var entries := _entries(orders, switch, fills)
	var guessed := PackedStringArray()
	if not exact and not autoplay:
		entries = entries.filter(func(e: Dictionary) -> bool: return not _is_side(e, AI))
		var guess := predicted_orders(AI)
		for e: Dictionary in guess:
			guessed.append(String(e["squad"]))
		entries.append_array(guess)
	readings = kept[0]
	notes = kept[1]
	insistence = kept[2]
	last_order = kept[3]
	var read := []
	for e: Dictionary in entries:
		read.append(_read_form(e))
	var f := run.fork()
	var st := f.state
	st.flight_trace = PackedInt64Array()
	st.trace_shots = true
	if not f.apply_orders(read):
		return {}
	var key_of := {}
	# Each creature's units by id, taken now: a shooter or victim that faints
	# in the turn has no unit row left to look up after.
	var unit_key := {}
	for k: String in run.sids:
		key_of[run.sids[k]] = k
		var srow := st.squads.row_of(run.sids[k])
		if srow >= 0:
			for urow in Centroids.units_of(st, srow):
				unit_key[st.units.id_at(urow)] = k
	var out := {"paths": {}, "hp": {}, "fainted": [], "shots": [], "abilities": [], "entries": entries, "predicted": Array(guessed)}
	var before := {}
	for k: String in run.sids:
		var row := st.squads.row_of(run.sids[k])
		if row >= 0 and st.squads.is_active(row):
			out["paths"][k] = PackedVector2Array([_pos_in(st, k)])
			before[k] = creature(k)["hp"]
	var start := st.tick
	var log_from := st.turn_log.size()
	var sim := BattleSim.new()
	var last := [start]
	sim.tick_hook = func(s: BattleState) -> void:
		# Once per tick (the hook runs again after the turn resolves).
		if s.tick != last[0] and (s.tick - start) % SAMPLE_TICKS == 0:
			last[0] = s.tick
			for k: String in out["paths"]:
				var p: PackedVector2Array = out["paths"][k]
				p.append(_pos_in(s, k))
				out["paths"][k] = p
	sim.execute_turn(st)
	for k: String in out["paths"]:
		var row := st.squads.row_of(run.sids[k])
		var hp := 0
		if row >= 0:
			for urow in Centroids.units_of(st, row):
				hp += maxi(Fixed.to_int_round(st.units.hp[urow]), 0)
		out["hp"][k] = [before[k], hp]
		if hp <= 0:
			(out["fainted"] as Array).append(k)
	var ft := st.flight_trace
	for o in range(0, ft.size(), BattleState.FLIGHT_STRIDE):
		(out["shots"] as Array).append({"from": String(unit_key.get(ft[o + 2], "")),
			"to": Vector2(ft[o + 5], ft[o + 6]) / float(Fixed.ONE),
			"victim": String(unit_key.get(ft[o + 7], "")) if ft[o + 7] >= 0 else "",
			"lobbed": ft[o + 8] == 1, "aoe": float(ft[o + 9]) / Fixed.ONE, "tick": ft[o + 1] - start})
	for i in range(log_from, st.turn_log.size()):
		var e: SimEvent = st.turn_log[i]
		if e.type != &"ability_used":
			continue
		var ai := st.rules.ab_ids.find(String(e.data["ability"]))
		(out["abilities"] as Array).append({"key": key_of.get(int(e.data["squad"]), ""), "ability": String(e.data["ability"]),
			"target": key_of.get(int(e.data.get("target", -1)), ""),
			"point": Vector2(int(e.data["x"]), int(e.data["y"])) / float(Fixed.ONE) if e.data.has("x") else null,
			"radius": float(st.rules.ab_radius[ai]) / Fixed.ONE if ai >= 0 else 0.0,
			"affects": st.rules.ab_affects[ai] if ai >= 0 else "all", "tick": e.tick - start})
	return out


## The guess at `player`'s next orders that a forecast shows its opponent
## (sw-l1su.82): each of its creatures on the field fights freely (its
## preferred or nearest foe), unjudged, with no ability call; no switch or
## fill. Built only from what is on the field, never from its handler's plan.
func predicted_orders(player: int) -> Array:
	var out := []
	for c: Dictionary in lineup(player):
		if not c["on_field"]:
			continue
		var o := _order(player, String(c["key"]), {"type": AUTO})
		if not o.is_empty():
			out.append(o)
	return out


## How hard creature `by`'s element hits creature `on`'s (sw-l1su.39): the
## element chart's permille (1000 neutral, 2000 a double, 500 a half, 0
## immune). Elements are public, so this reveals nothing.
func matchup(by: String, on: String) -> int:
	var t := loader().templates
	var a := String(t.values_of(String(creature(by).get("creature", ""))).get("element", "")) if not by.is_empty() else ""
	var d := String(t.values_of(String(creature(on).get("creature", ""))).get("element", "")) if not on.is_empty() else ""
	return ArenaFormula.type_multiplier(run.rules.arena_chart, a, d) if run != null else ArenaFormula.NEUTRAL


## Whether script entry `e` is `player`'s: a creature's order or a handler command.
func _is_side(e: Dictionary, player: int) -> bool:
	if e.has("handler"):
		return int(e["handler"]) == player
	return String(e.get("squad", "")).begins_with("p%d_" % player)


## A switch entry `e` with its landing point `at` (Vector2 metres, inside
## the deploy arc; null or outside: the slot's stand).
func _landing(e: Dictionary, at: Variant) -> Dictionary:
	if at is Vector2 and in_deploy_arc(int(e["handler"]), at):
		e["x"] = roundi((at as Vector2).x)
		e["y"] = roundi((at as Vector2).y)
	return e


## A creature's centre in `st` (metres).
func _pos_in(st: BattleState, key: String) -> Vector2:
	var row := st.squads.row_of(run.sids[key])
	return Vector2(float(st.squads.cx[row]), float(st.squads.cy[row])) / Fixed.ONE if row >= 0 else Vector2.ZERO


## The turn's entries for both sides (play_turn and forecast): each human
## creature's judged order (and its ability use), the fills and the switch,
## then the AI's. Judging writes the readings, insistence and notes.
func _entries(orders: Dictionary, switch: Dictionary, fills: Dictionary) -> Array:
	var entries := []
	# Each creature's judgement reads its own last reading (its target), so
	# readings are replaced in place and the stale ones dropped after.
	var judged := {}
	if autoplay:
		entries.append_array(_handler_commands(HUMAN))
		entries.append_array(_handler_commands(AI))
		return entries
	var seat := view(HUMAN)
	for c: Dictionary in lineup(HUMAN):
		if c["on_field"]:
			var want: Dictionary = orders.get(c["key"], {"type": AUTO})
			# The creature judges its order (ArenaJudgement): obedience, its
			# archetype's intent and how its SIMPL pools fuzz it.
			var rd := ArenaJudgement.judge(seat, c["key"], want)
			readings[c["key"]] = rd
			judged[c["key"]] = true
			_remember(c["key"], want, rd)
			if not String(rd["say"]).is_empty():
				notes.append(String(rd["say"]))
			var o: Dictionary = rd["entry"]
			if o.is_empty():
				continue
			# The reading keeps the order alone; the ability rides on a copy.
			o = o.duplicate(true)
			# An ability chosen for it (or held back with "none"); a creature
			# fighting freely makes its own call (sw-l1su.70).
			if want.has("ability") and want["ability"] is Dictionary:
				if not (want["ability"] as Dictionary).get("none", false):
					_with_ability(HUMAN, o, want["ability"])
			elif String(want.get("type", AUTO)) == AUTO:
				_free_ability(HUMAN, o)
			entries.append(o)
	var sent := {}
	for slot: int in forced_slots(HUMAN):
		var into := String(fills.get(slot, ""))
		if not _can_send(HUMAN, into, sent):
			into = _first_bench(HUMAN, sent)
		if not into.is_empty():
			sent[into] = true
			entries.append(_landing({"handler": HUMAN, "type": "switch", "slot": slot, "in": into}, fills.get("at_%d" % slot)))
	if not switch.is_empty() and not sent.has(String(switch["in"])):
		entries.append(_landing({"handler": HUMAN, "type": "switch", "slot": int(switch["slot"]), "in": String(switch["in"])},
			switch.get("at")))
	entries.append_array(_handler_commands(AI))
	for k: String in readings.keys():
		if not judged.has(k) and not k.begins_with("p%d_" % AI):
			readings.erase(k)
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
		target = preferred_foe(key) if not prefers(key).is_empty() else _nearest_foe(player, key)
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
## ability aimed as _ability_entry aims it (approach-then-cast), "target" the
## creature it is aimed at, "hostile" from the ability's aim. With no such
## ability, one not ready, or no sensible aim, it names no aim (it holds).
func _use_intent(player: int, key: String, use: Dictionary) -> Dictionary:
	var info := ability(key, String(use.get("id", "")))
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
## (_ability_entry with "approach"; {} when it has no sensible aim).
func _use_entry(player: int, key: String, info: Dictionary, use: Dictionary) -> Dictionary:
	var with := use.duplicate()
	with["approach"] = true
	return _ability_entry(player, key, info, String(use.get("target", "")), with)


## What seat `player` may see of the battle now (sw-4upn.2): the read-only
## observation ArenaAI and ArenaJudgement decide from.
func view(player: int) -> BattleView:
	return BattleView.of(self, player)


## Keeps a creature's insistence after its judgement `rd` of order `want`: a
## creature that balked counts up while its handler repeats the order; any
## other outcome, or a new order, starts again from 0.
func _remember(key: String, want: Dictionary, rd: Dictionary) -> void:
	var k := ArenaJudgement.order_key(want)
	if String(rd.get("obey", "")) == "balks":
		insistence[key] = (int(insistence.get(key, 0)) + 1) if String(last_order.get(key, "")) == k else 1
	else:
		insistence.erase(key)
	last_order[key] = k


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
	var check := _read_form(e)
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
## aim too (keys stay keys: WorkshopRun maps them).
static func _read_form(e: Dictionary) -> Dictionary:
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


# --- active abilities (sw-l1su.55) ------------------------------------------------

## `player`'s energy left (whole points; 0 when the battle keeps none).
func energy(player: int) -> int:
	if run == null:
		return 0
	var pool := run.rules.pool_ids.find(ENERGY)
	if pool < 0 or not run.rules.pools_handler.has(pool):
		return 0
	return Pools.handler_value(run.state, player, pool) / Fixed.ONE


## The creature's active abilities as the UI shows them, in its template's
## order, which is also the priority of its own call (sw-l1su.71); [] when it
## has none. Each: {"id", "name", "text", "aim" ("foe", "ally", "self" or
## "ground"), "range" (m, -1 none), "radius" (m), "costs" ({pool: points} from
## the creature's own SIMPL pools, sw-l1su.70), "cost" (their sum), "cost_text"
## ("Stamina 1 · Prowess 6"), "cost_short" ("S1 P6", the pool bars'
## letters), "ready_s" (its wind-up), "cooldown_s", "ready" (bool), "why" (why
## not ready, ""), "tags" (the ability's tags), "field" (its bundle is a
## field), "held" (the creature holds an instance of its bundle now)}.
## "ground" abilities place terrain: they are aimed by naming a foe (a wall
## goes up halfway to it, the rest land on it, a trap on the foe's landing
## ground). An ability tagged aim_self is centred on the creature itself and
## shows as "self".
func abilities(key: String) -> Array:
	if run == null or not run.sids.has(key):
		return []
	var sid: int = run.sids[key]
	var row := run.state.squads.row_of(sid)
	if row < 0:
		return []
	var out := []
	for id: String in loadout(key):
		var ab := Abilities.index_of(run.state, id)
		var aid := Abilities.find(run.state, sid, ab) if ab >= 0 else -1
		if aid >= 0:
			out.append(_ability_info(row, aid))
	return out


## One of the creature's active abilities (abilities()): the one named `id`,
## or with no id its first; {} when it has none.
func ability(key: String, id: String = "") -> Dictionary:
	for a: Dictionary in abilities(key):
		if id.is_empty() or a["id"] == id:
			return a
	return {}


## Whether creature `key` can make ability use `use` ({"id", "target" or
## "x", "y" m}, as an order's "ability") where it is aimed (sw-l1su.100):
## OrderReach on what its handler may know now (positions, range, its own
## speed, pools and cooldowns; never the opponent's plan). Keys: "status"
## (OrderReach: ready, approach, far, not_ready, unseen, no_target), "ok"
## (it can be ordered), "text" (short, for labels: "in range", "closes 6 m
## first", "out of reach (40 m)", or why not ready), "id", "name", "aim",
## "target" (key or ""), "at" (where it lands, m, or null for self), "stand"
## (where an approach stops, m), "dist_m", "range_m", "gap_m", "move_m",
## "why".
func use_check(key: String, use: Dictionary) -> Dictionary:
	var out := {"status": OrderReach.NO_TARGET, "ok": false, "text": "no target", "id": String(use.get("id", "")), "name": "",
		"aim": "", "target": "", "at": null, "stand": Vector2.ZERO, "dist_m": 0.0, "range_m": -1.0, "gap_m": 0.0, "move_m": 0.0, "why": ""}
	if run == null or not run.sids.has(key) or not creature(key).get("on_field", false):
		return out
	var info := ability(key, String(use.get("id", "")))
	if info.is_empty():
		out["text"] = "no such ability"
		return out
	out["id"] = info["id"]
	out["name"] = info["name"]
	out["aim"] = info["aim"]
	var player := int(creature(key)["player"])
	out["stand"] = _pos(key)
	var r: Dictionary
	if bool(info["ready"]) and _use_entry(player, key, info, use).is_empty():
		r = {"status": OrderReach.NO_TARGET, "ok": false}
	else:
		# The reach the "use" intent resolves from (BattleIntents.use_reach:
		# OrderReach.aimed, with "at" and the approach's "stand").
		var e := _use_intent(player, key, use)
		r = BattleIntents.use_reach(run.state, run.state.squads.row_of(run.sids[key]), _sim_form(e))
		out["target"] = String(e.get("target", ""))
	for k: String in r:
		out[k] = r[k]
	match String(out["status"]):
		OrderReach.READY:
			out["text"] = "in range" if out["at"] != null and out["target"] != key else "ready"
		OrderReach.APPROACH:
			out["text"] = "closes %d m first" % ceili(float(out["gap_m"]))
		OrderReach.FAR:
			out["text"] = "out of reach (%d m, moves %d)" % [roundi(float(out["dist_m"])), roundi(float(out["move_m"]))]
		OrderReach.NOT_READY:
			out["text"] = String(info["why"])
		OrderReach.UNSEEN:
			out["text"] = "target not seen"
	return out


## The creature's archetype maneuver (sw-l1su.98; dodge, dash, charge or
## brace) as abilities() shows an ability, plus "maneuver": true and
## "moves" (it speeds the creature: dash and charge); {} when it has none.
func maneuver(key: String) -> Dictionary:
	if run == null or not run.sids.has(key):
		return {}
	var st := run.state
	var row := st.squads.row_of(run.sids[key])
	if row < 0:
		return {}
	var t := loader().templates
	var arch := ArenaCreatures.archetype_of(t, {"archetype": run.rules.creature_of.get(st.squads.tmpl[row], {}).get("archetype", "")})
	var id := String(arch.get("maneuver", ""))
	var ab := Abilities.index_of(st, id) if not id.is_empty() else -1
	var aid := Abilities.find(st, run.sids[key], ab) if ab >= 0 else -1
	if aid < 0:
		return {}
	var info := _ability_info(row, aid)
	info["maneuver"] = true
	var moves := false
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		moves = moves or String(e.get("stat", "")).begins_with("movement.")
	info["moves"] = moves
	return info


func _ability_info(row: int, aid: int) -> Dictionary:
	var r := run.rules
	var st := run.state
	var ab := st.abilities.ability[st.abilities.row_of(aid)]
	var id := String(r.ab_ids[ab])
	var t := loader().templates
	var v := t.values_of(id)
	var bv := t.values_of(String(v["bundle"]))
	var act: Dictionary = v.get("activation", {})
	var tags := PackedStringArray(v.get("tags", []))
	var ops := []
	for e: Dictionary in bv.get("effects", []):
		ops.append(String(e.get("op", "")))
	var aim := "self"
	match String(act.get("targeting", "self")):
		"squad":
			aim = "foe" if "strike" in ops or "debuff" in bv.get("tags", []) else "ally"
		"point":
			if tags.has("aim_self"):
				aim = "self"
			elif "place_terrain" in ops and not "dispel" in ops:
				aim = "ground"
			else:
				aim = "ally" if String(act.get("affects", "all")) == "allies" else "foe"
	var costs := {}
	var cost := 0
	var parts := PackedStringArray()
	var short := PackedStringArray()
	for p in r.pool_ids.size():
		var c := ceili(float(Abilities.cost(st, row, ab, p)) / Fixed.ONE)
		if c > 0:
			costs[String(r.pool_ids[p])] = c
			cost += c
			parts.append("%s %d" % [String(r.pool_ids[p]).capitalize(), c])
			short.append("%s%d" % [String(r.pool_ids[p]).substr(0, 1).to_upper(), c])
	var why := Abilities.can_use(st, aid)
	var held := false
	var sid := st.squads.id_at(row)
	for f in st.effects.count():
		if st.effects.holder_squad[f] == sid and st.effects.bundle[f] == r.ab_bundle[ab]:
			held = true
	return {"id": id, "name": String(v.get("name", id)), "text": String(v.get("text", "")), "aim": aim,
		"range": float(act.get("range", -1)), "radius": float(act.get("radius", 0)), "costs": costs, "cost": cost,
		"cost_text": " · ".join(parts), "cost_short": " ".join(short), "ready_s": float(act.get("ready_s", 0)), "cooldown_s": float(act.get("cooldown_s", 0)),
		"ready": why.is_empty() and sq_ready(row), "why": why if sq_ready(row) else "still landing",
		"tags": tags, "field": "field" in bv.get("tags", []), "held": held,
		"point": String(act.get("targeting", "self")) == "point"}


## Whether creature `key` would pay for ability `info` of its own accord
## (sw-l1su.70): each pool it costs stays out of Broken (Fraying or above)
## after paying, and its Morale is not Broken. Past that only its handler's order
## spends it (and Morale pays the deficit back, draining itself).
func spends_freely(key: String, info: Dictionary) -> bool:
	if info.is_empty() or not run.sids.has(key):
		return false
	var st := run.state
	var row := st.squads.row_of(run.sids[key])
	if row < 0 or Pools.band(st, row, BattleSquads.MORALE) < FRAYING_BAND:
		return false
	var floor_pct := int(run.rules.band_floor_pct[FRAYING_BAND])
	for pool: String in info.get("costs", {}):
		var p := run.rules.pool_ids.find(pool)
		var after := Pools.value(st, row, p) - int(info["costs"][pool]) * Fixed.ONE
		if after * 100 < Pools.capacity(st, row, p) * floor_pct:
			return false
	return true


## How creature `key` would judge order `want` if the turn were fought now
## (the planning preview: the same reading play_turn will make, with no
## notes left behind).
func reading(key: String, want: Dictionary) -> Dictionary:
	if run == null or not run.sids.has(key) or is_over():
		return {}
	var kept := notes.duplicate()
	var p := HUMAN if key.begins_with("p1_") else AI
	var rd := ArenaJudgement.judge(view(p), key, want)
	notes = kept
	# Whether the ability it is told to use can go where it is aimed
	# (sw-l1su.100): use_check, for the intent line.
	var use: Variant = want.get("ability")
	if use is Dictionary and (use as Dictionary).has("id"):
		rd["ability_check"] = use_check(key, use)
	return rd


## False while the creature is landing after a switch-in (it cannot act).
func sq_ready(row: int) -> bool:
	var sq := run.state.squads
	return row >= sq.act_tick.size() or sq.act_tick[row] < 0 or sq.act_tick[row] <= run.state.tick


## Adds the creature's ability use to its order entry `o` when it can go:
## `use` is {"target": key}, with "id" naming one of its abilities (none: its
## first, the older single-ability form) and, for a point ability, "x", "y"
## (m) to aim at a spot rather than a creature; true when added. A use that
## cannot go (not ready, its pools cannot pay, out of range, no target) is
## dropped, with a note unless `quiet`.
func _with_ability(player: int, o: Dictionary, use: Dictionary, quiet: bool = false) -> bool:
	var key := String(o["squad"])
	var info := ability(key, String(use.get("id", "")))
	var who := _name(key)
	var say := func(why: String) -> void:
		if player == HUMAN and not quiet:
			notes.append("%s: %s not used (%s)" % [who, String(info.get("name", use.get("id", "ability"))), why])
	if info.is_empty():
		say.call("it has none")
		return false
	if not info["ready"]:
		say.call(String(info["why"]))
		return false
	var entry := _ability_entry(player, key, info, String(use.get("target", "")), use)
	if entry.is_empty():
		say.call("no target in range")
		return false
	var with := o.duplicate(true)
	var list: Array = (with.get("abilities", []) as Array).duplicate(true)
	list.append(entry)
	with["abilities"] = list
	var err := _refusal(player, with)
	if not err.is_empty():
		say.call(err)
		return false
	o["abilities"] = list
	var on := String(use.get("target", ""))
	var line := "%s %s uses %s%s." % ["Your" if player == HUMAN else "The opponent's", who, info["name"],
		"" if on.is_empty() or on == key or info["aim"] == "self" else " on %s" % _name(on)]
	notes.append(line)
	return true


## The ability entry for an order: {"id"} for self, {"id", "target": key} for
## a squad ability, {"id", "x", "y"} (m) for a point one; {} when it has no
## sensible target. A point ability tagged aim_self is centred on the user; one
## tagged aim_landing lands on the foe side's landing ground nearest the user
## (landing_point); `use` may carry "x", "y" (m) to aim a point ability at a
## spot. A point aim beyond reach is pulled back along the line from the user;
## a burst on a foe out of reach is no use and is dropped.
func _ability_entry(player: int, key: String, info: Dictionary, target: String, use: Dictionary = {}) -> Dictionary:
	var id := String(info["id"])
	var targeting := String((loader().templates.values_of(id).get("activation", {}) as Dictionary).get("targeting", "self"))
	if targeting == "self":
		return {"id": id}
	var approach: bool = use.get("approach", false) == true
	var me := _pos(key)
	var tags: PackedStringArray = info.get("tags", PackedStringArray())
	var w := float(run.rules.width)
	var h := float(run.rules.height)
	if targeting == "point" and tags.has("aim_self"):
		return {"id": id, "x": clampi(roundi(me.x), 0, int(w)), "y": clampi(roundi(me.y), 0, int(h))}
	var at := Vector2(-1, -1)
	if targeting == "point" and use.has("x") and use.has("y"):
		at = Vector2(float(use["x"]), float(use["y"]))
	elif targeting == "point" and tags.has("aim_landing"):
		at = landing_point(player, key)
	if at.x < 0.0:
		var c := creature(target)
		var ok_target: bool = c.get("on_field", false) and (c["player"] != player if info["aim"] in ["foe", "ground"] else c["player"] == player)
		if not ok_target:
			target = _nearest_foe(player, key) if info["aim"] in ["foe", "ground"] else key
		if target.is_empty():
			return {}
		if targeting == "squad":
			return {"id": id, "target": target, "approach": true} if approach else {"id": id, "target": target}
		at = _pos(target)
		if info["aim"] == "ground" and float(info["radius"]) <= 0.0 and _places_line(id):
			at = me.lerp(at, 0.5)
	elif targeting == "squad":
		return {}
	var reach := float(info["range"])
	if approach and reach >= 0.0 and me.distance_to(at) > reach:
		# Approach-then-cast (sw-l1su.100): aimed where asked, it waits to
		# come in range.
		return {"id": id, "x": clampi(roundi(at.x), 0, int(w)), "y": clampi(roundi(at.y), 0, int(h)), "approach": true}
	if reach >= 0.0 and me.distance_to(at) > reach - 1.0:
		if info["aim"] == "foe" and me.distance_to(at) > reach + float(info["radius"]):
			return {}
		at = me + (at - me).normalized() * maxf(reach - 1.0, 0.0)
	return {"id": id, "x": clampi(roundi(at.x), 0, int(w)), "y": clampi(roundi(at.y), 0, int(h))}


## Where `player`'s foes land from the bench, nearest `key` (m): where the
## foe handler's own landing rule puts a switch-in (landing_spot: in the
## place of a creature it recalls, pulled into its deploy arc), else the foe
## side's format stands (the first side's as written, the other's the
## half-turn). (-1, -1) when the format has none.
func landing_point(player: int, key: String) -> Vector2:
	var foe := AI if player == HUMAN else HUMAN
	var me := _pos(key)
	var best := Vector2(-1, -1)
	for c: Dictionary in lineup(foe):
		if c["on_field"]:
			var p: Variant = landing_spot(foe, String(c["key"]))
			if p is Vector2 and (best.x < 0.0 or me.distance_squared_to(p) < me.distance_squared_to(best)):
				best = p
	if best.x >= 0.0:
		return best
	var t := loader().templates
	var stands: Array = t.values_of(format_id).get("stands", []) if t.has(format_id) else []
	for s: Dictionary in stands:
		var p := Vector2(float(s["x"]), float(s["y"]))
		if player == HUMAN:
			p = Vector2(float(run.rules.width), float(run.rules.height)) - p
		if best.x < 0.0 or me.distance_squared_to(p) < me.distance_squared_to(best):
			best = p
	return best


## Whether ability `id` raises a wall (a line of terrain) rather than a patch.
func _places_line(id: String) -> bool:
	var t := loader().templates
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		if String(e.get("shape", "")) == "line":
			return true
	return false


## The centre (m) of the nearest cell on the highest level of the field, or
## (-1, -1) when the field is flat or the creature already stands there.
func high_ground(key: String) -> Vector2:
	var top := BattleIntents.high_ground(run.state, run.state.squads.row_of(run.sids[key]))
	return Vector2(-1, -1) if top.is_empty() else Vector2(top[0], top[1]) / float(Fixed.ONE)


## The ability uses of `player`'s handler for its order entries `out`
## (sw-l1su.55): each of its creatures makes its own call (_free_ability).
func _auto_abilities(player: int, out: Array) -> void:
	for o: Dictionary in out:
		if not o.has("handler"):
			_free_ability(player, o)


## A creature fighting freely uses one of its active abilities when it sees
## a use and its pools allow (spends_freely; sw-l1su.70). Its abilities are
## tried in its template's order, its priority (sw-l1su.71), and the first
## with a use goes (_free_use). One tagged low_hp waits until it is under
## LOW_HP_PCT of its HP; a field it already holds is not cast again.
func _free_ability(player: int, o: Dictionary) -> void:
	var key := String(o["squad"])
	for info: Dictionary in abilities(key):
		if not info["ready"] or not spends_freely(key, info):
			continue
		if (info["tags"] as PackedStringArray).has("low_hp") and _hp_pct(key) >= int(_tune(key, "low_hp_pct")):
			continue
		if info["field"] and info["held"]:
			continue
		var use := _free_use(player, key, info)
		if use.is_empty():
			continue
		use["id"] = info["id"]
		if _with_ability(player, o, use, true):
			return


## What a creature's own call does with ability `info` now ({} no use, else a
## _with_ability use): heal the most hurt ally under AI_HEAL_BELOW_PCT; buff
## when a foe is near (a field or a buff centred on itself when one is within
## FIELD_WITHIN_M; a taunt or howl centred on itself when one is within its
## radius); a trap on the foes' landing ground when they have a creature on
## the bench and it is in reach; a breaker on the foe holding a field (then a
## buff) in reach, or a trap near it; else strike, burst or place terrain on
## its preferred foe in reach (rank_foes), or with no preferences the foe it
## would hurt most (the element chart).
func _free_use(player: int, key: String, info: Dictionary) -> Dictionary:
	var tags: PackedStringArray = info["tags"]
	var seat := view(player)
	# A follow-up strike from a state it is in (Burrow Strike from underground,
	# sw-l1su.119) is cast on approach at the nearest foe: it goes off when the
	# creature, closing in (ArenaAI.closing_reach), comes in reach.
	if ArenaAI.closing_reach(seat, key) > 0.0 and not String((loader().templates.values_of(String(info["id"])).get("activation", {}) as Dictionary).get("requires_tag", "")).is_empty():
		var prey := _nearest_foe(player, key)
		return {} if prey.is_empty() else {"target": prey, "approach": true}
	var targeting := String((loader().templates.values_of(String(info["id"])).get("activation", {}) as Dictionary).get("targeting", "self"))
	var reach := float(info["range"]) + float(info["radius"])
	match String(info["aim"]):
		"ally":
			var target := _most_hurt_ally(player, key)
			if target.is_empty() and _nearest_foe_m(player, key) <= float(_tune(key, "buff_within_m")):
				target = key
			if target.is_empty() or _is_heal(String(info["id"])) and target == key and _hp_pct(key) >= int(_tune(key, "heal_below_pct")):
				return {}
			return {"target": target}
		"self":
			var near := _nearest_foe_m(player, key)
			if targeting == "point":
				var affects := String((loader().templates.values_of(String(info["id"])).get("activation", {}) as Dictionary).get("affects", "all"))
				if near > (float(info["radius"]) if affects == "enemies" else float(_tune(key, "field_within_m"))):
					return {}
			elif info["field"]:
				if near > float(_tune(key, "field_within_m")):
					return {}
				if not ArenaAI.field_worth(seat, key, String(info["id"])):
					return {}
			elif not tags.has("low_hp") and near > maxf(float(_tune(key, "buff_within_m")), _reach_m(key) + 4.0):
				return {}
			return {"target": key}
	if tags.has("aim_landing"):
		var p := landing_point(player, key)
		if p.x < 0.0 or _first_bench(AI if player == HUMAN else HUMAN).is_empty() or _pos(key).distance_to(p) > float(info["range"]):
			return {}
		return {"x": roundi(p.x), "y": roundi(p.y)}
	if tags.has("breaker"):
		var holder := _field_holder(player, key, reach)
		if not holder.is_empty():
			return {"target": holder}
		if targeting == "point":
			var trap := _trap_near(key, float(info["range"]))
			return {} if trap.x < 0.0 else {"x": roundi(trap.x), "y": roundi(trap.y)}
	# Terrain and walls only once the fight is close (ArenaAI.ground_now,
	# sw-l1su.79): two creatures walling a standoff never meet.
	if String(info["aim"]) == "ground" and not ArenaAI.ground_now(seat, key):
		return {}
	var target := ArenaAI.landing_target(seat, key)
	if not target.is_empty() and _pos(key).distance_to(_pos(target)) <= reach:
		return {"target": target}
	target = ""
	if not prefers(key).is_empty():
		var ranked := rank_foes(player, key, _ability_element(String(info["id"])), reach)
		target = ranked[0] if not ranked.is_empty() else ""
	else:
		target = _best_foe(player, key, String(info["id"]))
		if not target.is_empty() and _pos(key).distance_to(_pos(target)) > reach:
			target = ""
	if target.is_empty():
		return {}
	# A burst is centred to catch more than one foe, by the creature's own
	# judgement of its size (ArenaAI.burst_point, sw-l1su.117).
	if targeting == "point" and String(info["aim"]) == "foe" and float(info["radius"]) > 0.0:
		var p := ArenaAI.burst_point(seat, key, target, float(info["radius"]), float(info["range"]))
		if p != _pos(target):
			return {"target": target, "x": roundi(p.x), "y": roundi(p.y)}
	return {"target": target}


## The creature's weapon reach (m).
func _reach_m(key: String) -> float:
	var row := run.state.squads.row_of(run.sids[key])
	return float(run.state.squads.reach[row]) / Fixed.ONE if row >= 0 else 0.0


## The element of ability `id`'s strikes ("" none).
func _ability_element(id: String) -> String:
	var t := loader().templates
	var el := ""
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		el = String(e.get("element", el))
	return el


## The foe on the field within `within` m of `key` holding a field (else a
## buff), nearest first, then by key; "" none.
func _field_holder(player: int, key: String, within: float) -> String:
	var best := ""
	var best_score := 0
	var best_d := INF
	for c: Dictionary in lineup(AI if player == HUMAN else HUMAN):
		if not c["on_field"]:
			continue
		var d := _pos(key).distance_to(_pos(c["key"]))
		if d > within:
			continue
		var score := _holds(String(c["key"]), "field") * 2 + _holds(String(c["key"]), "buff")
		if score > best_score or (score == best_score and score > 0 and d < best_d):
			best = c["key"]
			best_score = score
			best_d = d
	return best


## 1 when creature `key` holds an effect whose bundle carries `tag`, else 0.
func _holds(key: String, tag: String) -> int:
	var st := run.state
	var sid: int = run.sids[key]
	for f in st.effects.count():
		if st.effects.holder_squad[f] == sid and (st.rules.fx.bundles[st.effects.bundle[f]]["tags"] as PackedStringArray).has(tag):
			return 1
	return 0


## The centre (m) of the trap cell (TRAP_FEATURES) nearest `key` within
## `within` m, lowest cell on a tie; (-1, -1) none.
func _trap_near(key: String, within: float) -> Vector2:
	var r := run.rules
	var me := _pos(key)
	var best := Vector2(-1, -1)
	var best_d := INF
	var cells := run.state.terrain_overlay.keys()
	cells.sort()
	for cell: int in cells:
		var f: int = (run.state.terrain_overlay[cell] as Array)[1]
		if not String(r.feature_ids[f]) in TRAP_FEATURES:
			continue
		var p := Vector2(cell % r.width + 0.5, cell / r.width + 0.5)
		var d := me.distance_to(p)
		if d <= within and d < best_d:
			best = p
			best_d = d
	return best


# --- targeting preferences (sw-l1su.71) --------------------------------------------

## Creature `key`'s targeting preferences, most important first ([] none).
func prefers(key: String) -> Array:
	var t := loader().templates
	return t.values_of(String(creature(key)["creature"])).get("prefers", [])


## The foes on the field (within `within` m of `key`; -1 any distance) ranked
## by `key`'s preferences, best first (DataSchema.PREFERENCES); ties go to the
## next preference, then to the squad key, so the order is deterministic.
## `element` is the element it hits with (an ability's; "" its own).
func rank_foes(player: int, key: String, element: String = "", within: float = -1.0) -> PackedStringArray:
	var t := loader().templates
	var mine := t.values_of(String(creature(key)["creature"]))
	var my_el := String(mine.get("element", ""))
	var hit_el := element if not element.is_empty() else my_el
	var chart := run.rules.arena_chart
	var me := _pos(key)
	var rows := []
	for c: Dictionary in lineup(AI if player == HUMAN else HUMAN):
		if not c["on_field"]:
			continue
		var d := me.distance_to(_pos(c["key"]))
		if within >= 0.0 and d > within:
			continue
		var fv := t.values_of(String(c["creature"]))
		var foe_el := String(fv.get("element", ""))
		var s := []
		for p: String in mine.get("prefers", []):
			match p:
				"wounded":
					s.append(-1000 * int(c["hp"]) / maxi(int(c["hp_max"]), 1))
				"element_edge":
					s.append(ArenaFormula.type_multiplier(chart, hit_el, foe_el))
				"nearest":
					s.append(-roundi(d * 10.0))
				"threat":
					s.append(int(fv.get("attack", ArenaStrike.BASE_STAT)) * ArenaFormula.type_multiplier(chart, foe_el, my_el) / 1000)
				"casters":
					s.append(_holds(String(c["key"]), "field") * 2 + (1 if String(fv.get("role", "")) in CASTER_ROLES else 0))
				_:
					s.append(0)
		rows.append([s, String(c["key"])])
	rows.sort_custom(func(a: Array, b: Array) -> bool:
		for i in (a[0] as Array).size():
			if a[0][i] != b[0][i]:
				return a[0][i] > b[0][i]
		return a[1] < b[1])
	var out := PackedStringArray()
	for row: Array in rows:
		out.append(row[1])
	return out


## The foe creature `key` would pick by its preferences (rank_foes), aiming
## ability `ability_id` (its element) or fighting ("" ), within `within` m
## (-1 any); "" none, or no preferences.
func preferred_foe(key: String, ability_id: String = "", within: float = -1.0) -> String:
	if prefers(key).is_empty():
		return ""
	var p := HUMAN if key.begins_with("p1_") else AI
	var ranked := rank_foes(p, key, _ability_element(ability_id) if not ability_id.is_empty() else "", within)
	return ranked[0] if not ranked.is_empty() else ""


func _is_heal(id: String) -> bool:
	var t := loader().templates
	for e: Dictionary in t.values_of(String(t.values_of(id)["bundle"])).get("effects", []):
		if String(e.get("op", "")) == "heal":
			return true
	return false


func _hp_pct(key: String) -> int:
	var c := creature(key)
	return 100 * int(c["hp"]) / maxi(int(c["hp_max"]), 1)


## `player`'s creature on the field with the lowest HP share under
## AI_HEAL_BELOW_PCT (a heal goes there), or "".
func _most_hurt_ally(player: int, key: String) -> String:
	var best := ""
	var low := int(tuning(player)["heal_below_pct"])
	for c: Dictionary in lineup(player):
		if c["on_field"] and _hp_pct(c["key"]) < low:
			low = _hp_pct(c["key"])
			best = c["key"]
	return best


func _nearest_foe_m(player: int, key: String) -> float:
	var foe := _nearest_foe(player, key)
	return _pos(key).distance_to(_pos(foe)) if not foe.is_empty() else INF


## The foe on the field the ability's element hurts most (the chart), nearer
## first on a tie, or "".
func _best_foe(player: int, key: String, ability_id: String) -> String:
	var t := loader().templates
	var el := ""
	for e: Dictionary in t.values_of(String(t.values_of(ability_id)["bundle"])).get("effects", []):
		el = String(e.get("element", el))
	var me := _pos(key)
	var best := ""
	var best_score := -INF
	for c: Dictionary in lineup(AI if player == HUMAN else HUMAN):
		if not c["on_field"]:
			continue
		var mult := 1000
		if not el.is_empty():
			var foe_el := String(t.values_of(c["creature"]).get("element", ""))
			mult = int((run.rules.arena_chart.get(el, {}) as Dictionary).get(foe_el, 1000))
		var score := float(mult) - me.distance_to(_pos(c["key"]))
		if score > best_score:
			best_score = score
			best = c["key"]
	return best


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
## human's under autoplay): each creature on the field fights freely (its
## judged AUTO order and its own ability call); forced slots take the
## healthiest bench creature; and it makes at most one voluntary switch by
## its doctrine (ArenaAI.plan_switch: badly hurt, or losing its matchup).
func _handler_commands(player: int) -> Array:
	var out := []
	var whose := "The opponent's " if player == AI else "Your "
	var seat := view(player)
	for c: Dictionary in lineup(player):
		if not c["on_field"]:
			readings.erase(c["key"])
		else:
			# Its order by its temperament (ArenaAI.order_for, sw-l1su.64):
			# fight freely, or guard an ally after a balk.
			var want := ArenaAI.order_for(seat, c["key"])
			var rd := ArenaJudgement.judge(seat, c["key"], want)
			readings[c["key"]] = rd
			_remember(c["key"], want, rd)
			if not String(rd["say"]).is_empty():
				notes.append(whose + String(rd["say"]))
			var o: Dictionary = rd["entry"]
			if not o.is_empty():
				out.append(o)
	_auto_abilities(player, out)
	var who := "The opponent" if player == AI else "You"
	var sent := {}
	for slot: int in forced_slots(player):
		var into := _healthiest_bench(player, sent)
		if not into.is_empty():
			sent[into] = true
			out.append(_landing({"handler": player, "type": "switch", "slot": slot, "in": into}, landing_spot(player)))
			notes.append("%s send%s in %s." % [who, "s" if player == AI else "", _name(into)])
	if not sent.is_empty():
		return out
	# A voluntary switch by the handler's doctrine (ArenaAI.plan_switch,
	# sw-l1su.35): a badly hurt creature, or one losing its matchup.
	var sw := ArenaAI.plan_switch(seat)
	if sw.is_empty():
		return out
	var leaving := String(sw["out"])
	notes.append("%s recall%s %s for %s." % [who, "s" if player == AI else "", _name(leaving), _name(sw["in"])])
	out.append(_landing({"handler": player, "type": "switch", "slot": int(creature(leaving)["slot"]), "in": String(sw["in"])},
		landing_spot(player, leaving)))
	return out


## Readies `player`'s side as an AI handler would at preview (sw-l1su.78,
## .104), before the first turn: its leads chosen against the foe's public
## sheet (ArenaAI.pick_leads; `leads` false keeps roster order) and each
## creature's loadout by `loadout_mode` (ArenaAI.DEFAULT: its own abilities;
## PICK: ArenaAI.pick_loadout against the foe sheet; RANDOM: drawn by the
## seed). Restarts a placed match. Returns "" or why not.
func prepare_ai(player: int, loadout_mode: String = ArenaAI.PICK, leads: bool = true) -> String:
	if turn > 0:
		return "the AI prepares before the first turn"
	var foe_sheet: PackedStringArray = (teams[AI if player == HUMAN else HUMAN] as PackedStringArray).duplicate()
	foe_sheet.sort()
	if leads:
		teams[player] = ArenaAI.pick_leads(teams[player], foe_sheet, active, format_id)
	for i in (teams[player] as PackedStringArray).size():
		var k: String = keys[player][i]
		deploy.erase(k)
		match loadout_mode:
			ArenaAI.PICK:
				loadouts[k] = ArenaAI.pick_loadout(teams[player][i], foe_sheet, active, format_id)
			ArenaAI.RANDOM:
				loadouts[k] = ArenaAI.random_loadout(teams[player][i], seed_value, k)
			_:
				loadouts.erase(k)
	if run != null and not start():
		return error
	return ""


## Where `player`'s handler lands a switch-in (sw-l1su.72): in the place of
## the creature it recalls (`out`), or for a fill beside its creatures still
## on the field, pulled into its deploy arc; null (the slot's stand) when it
## has none on the field. The newcomer takes up the fight where it is, as a
## switch-in takes its slot's place in a turn-based battle.
func landing_spot(player: int, out: String = "") -> Variant:
	var at := Vector2(-1, -1)
	if not out.is_empty() and creature(out)["on_field"]:
		at = _pos(out)
	else:
		var n := 0
		var sum := Vector2.ZERO
		for c: Dictionary in lineup(player):
			if c["on_field"]:
				sum += _pos(c["key"])
				n += 1
		if n == 0:
			return null
		at = sum / n
	var arc := deploy_arc(player)
	var r: float = arc["radius"]
	if r <= 0.0:
		return null
	var c: Vector2 = arc["centre"]
	if at.distance_to(c) > r - 1.0:
		at = c + (at - c).normalized() * (r - 1.0)
	at = Vector2(clampf(roundf(at.x), 0.0, float(run.rules.width - 1)), clampf(roundf(at.y), 0.0, float(run.rules.height - 1)))
	return at if in_deploy_arc(player, at) else null


## `player`'s field slots that a faint emptied and the bench can fill.
func forced_slots(player: int) -> PackedInt64Array:
	return BattleSwitch.forced_slots(run.state, player) if run != null else PackedInt64Array()


## Whether `key` is one of `player`'s creatures on the bench, alive, not in `taken`.
func _can_send(player: int, key: String, taken: Dictionary) -> bool:
	if not (keys[player] as PackedStringArray).has(key) or taken.has(key):
		return false
	var c := creature(key)
	return not c["on_field"] and not c["fainted"]


## The first creature on `player`'s bench in roster order not in `taken`, or "".
func _first_bench(player: int, taken: Dictionary = {}) -> String:
	for c: Dictionary in lineup(player):
		if not c["on_field"] and not c["fainted"] and not taken.has(c["key"]):
			return c["key"]
	return ""


## The bench creature with the most HP not in `taken`, or "".
func _healthiest_bench(player: int, taken: Dictionary = {}) -> String:
	var best := ""
	var best_hp := -1
	for c: Dictionary in lineup(player):
		if not c["on_field"] and not c["fainted"] and not c.get("arriving", false) and not taken.has(c["key"]) and int(c["hp"]) > best_hp:
			best_hp = int(c["hp"])
			best = c["key"]
	return best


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
	return String(loader().templates.values_of(c["creature"]).get("name", c["creature"]))
