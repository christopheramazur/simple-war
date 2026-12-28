class_name ProfileController
extends RefCounted
## A controller profile (GDD 05 §5.4, R7Q15, A2Q5): one genome that plays
## both layers. It composes an overworld decision process and a battle
## decision process, a mask (what the processes think they are scored on,
## A1Q3, A2Q8), deterministic fuzz (A1Q4) and a think-time limit (B1Q11).
## Works as a HeadlessDuel and a HeadlessOverworld controller.
##
## A profile is plain data, a `controller_profile` template's values or a
## factory genome:
##   {"overworld": {"process", "params"}, "battle": {"process", "params"},
##    "mask": criterion -> {"base", "gates"} (default: the default fitness
##      spec's shaping), "hold_turns" (3), "fuzz" (0-100, % of the best
##      score), "fuzz_seed", "think_ms" (2000), "attention" (0, how many of
##      its squads it gives new orders to in a battle turn; 0 = all of them)}
## Processes: overworld utility (default), expand, scripted, idle; battle
## utility (default), zone, evacuation, scripted, idle. A utility battle's
## params may set run, fall_back_pct, outcome_weight, leader_margin, and
## "squads": {template name: the same four} for per-squad overrides (sw-l1su.4);
## "deploy": {"process":
## "auto" (default, the automatic places) | "role" (UtilityDeploy), "params"}
## (or just the process name). A missing section
## gets its default, so every profile plays both layers. A scripted
## section's params may name a "then" section that takes over after its
## last step (a scripted opening handing over, R7Q15).
##
## Faults (A2Q1): a decision that takes longer than think_ms, or that
## doesn't return a list (a script error), sets `fault` and `fault_turn`;
## the profile then does nothing more. The harness scores a fault as a
## forfeit. Think time is wall-clock, so it only decides runaway profiles.
## A measurement that must repeat from its seed (the stranded soak, sw-5f5u)
## turns the limit off with `enforce_think_limit = false`: the slowest
## decision is still recorded, but no overrun forfeits.

const DEFAULT_SPEC := "res://data/sim/fitness/default.json"
const DEFAULT_THINK_MS := 2000

var player: int
var profile: Dictionary
var think_ms := DEFAULT_THINK_MS
## Whether an overrun of think_ms forfeits (A2Q1). On by default; headless
## runs that must repeat from their seed (sw-5f5u) turn it off.
var enforce_think_limit := true
var fault := ""
## Whether this profile sends reserves into its battles (reinforcements).
var reinforce := true
var fault_turn := -1
var max_think_us := 0
var _overworld: Object
var _battle_section: Dictionary = {}
var _battles: Dictionary = {}  # engagement (0 = a standalone battle) -> process
var _rules: BattleRules
var _fuzz := 0.0
## The fuzz as the whole percent the profile actually plays with (the
## skirmish profile card shows this, so it shows what is used).
var fuzz_pct := 0
## How many squads get a new order in one battle turn (0 = every one): the
## limit a difficulty puts on what it can look after at once (B1Q9). They take
## turns; the others carry on with the order they have.
var attention := 0
var _rng: SimRng
var _mask_spec: Dictionary = {}
var _hold := 3
var _leaders: Dictionary = {}  # overworld squad ID of each own commander's own squad
## Commander traits (sw-l1su.40, arena 03 §8 items 1 and 5): with the battle
## param commander_traits, overworld squad ID -> its commander's trait battle
## params (OverworldRules.trait_of), rebuilt with _leaders each plan.
var _commander_traits := false
var _traits: Dictionary = {}
var _deployer: UtilityDeploy  # null = automatic places
var _arena: ArenaHandler  # the Creature Arena battle process, made on first use

static var _default_mask: Dictionary = {}


## seed_value varies the fuzz per match (the run's seed).
func _init(player_id: int, profile_in: Dictionary = {}, seed_value: int = 0) -> void:
	player = player_id
	profile = profile_in
	think_ms = int(profile.get("think_ms", DEFAULT_THINK_MS))
	_fuzz = clampf(float(profile.get("fuzz", 0)) / 100.0, 0.0, 1.0)
	fuzz_pct = int(roundf(_fuzz * 100.0))
	_rng = SimRng.new(hash([int(profile.get("fuzz_seed", 0)), seed_value, player_id]))
	_mask_spec = profile.get("mask", default_mask())
	_hold = int(profile.get("hold_turns", 3))
	attention = maxi(int(profile.get("attention", 0)), 0)
	_overworld = _make_overworld(profile.get("overworld", {}))
	_battle_section = profile.get("battle", {})
	_commander_traits = bool((_battle_section.get("params", {}) as Dictionary).get("commander_traits", false))
	var bproc := String(_battle_section.get("process", "utility"))
	reinforce = bproc != "idle" and bproc != "evacuation" 		and float((_battle_section.get("params", {}) as Dictionary).get("reinforce", 1)) > 0.0
	if _overworld is UtilityOverworld:
		(_overworld as UtilityOverworld).reinforcing = reinforce
	var dsec: Variant = profile.get("deploy", {})
	if dsec is String:
		dsec = {"process": dsec}
	if dsec is Dictionary and String((dsec as Dictionary).get("process", "auto")) == "role":
		_deployer = UtilityDeploy.new((dsec as Dictionary).get("params", {}))


func _make_overworld(section: Dictionary) -> Object:
	var params: Dictionary = section.get("params", {})
	match String(section.get("process", "utility")):
		"expand":
			return ExpandController.new(player)
		"scripted":
			var sp := ScriptedProcess.new(player, params)
			if params.has("then"):
				sp.then = _make_overworld(params["then"])
			return sp
		"idle":
			return SimVariant.IdleController.new(player)
	return UtilityOverworld.new(player, SimCriteria.Mask.new(_mask_spec, _hold), params, _fuzz, _rng)


func _make_battle(section: Dictionary) -> Object:
	var params: Dictionary = section.get("params", {})
	match String(section.get("process", "utility")):
		"zone":
			return ZoneController.new(player, params)
		"evacuation":
			return EvacuationController.new(player)
		"scripted":
			var sp := ScriptedProcess.new(player, params)
			if params.has("then"):
				sp.then = _make_battle(params["then"])
			return sp
		"idle":
			return SimVariant.IdleController.new(player)
	return UtilityBattle.new(player, SimCriteria.Mask.new(_mask_spec, _hold), params, _fuzz, _rng)


## `values` with a difficulty's `changes` laid over them: what the changes name
## replaces what the profile says, within sections too (GDD 05 §5.4, B1Q9).
static func overlaid(values: Dictionary, changes: Dictionary) -> Dictionary:
	var out := values.duplicate(true)
	for k: String in changes:
		if out.get(k) is Dictionary and changes[k] is Dictionary:
			out[k] = overlaid(out[k], changes[k])
		else:
			out[k] = changes[k].duplicate(true) if changes[k] is Dictionary or changes[k] is Array else changes[k]
	return out


## The default fitness spec's shaping: the criteria a profile sees when its
## mask isn't set.
static func default_mask() -> Dictionary:
	if _default_mask.is_empty():
		var j := JSON.new()
		if j.parse(FileAccess.get_file_as_string(DEFAULT_SPEC)) == OK and typeof(j.data) == TYPE_DICTIONARY:
			_default_mask = j.data.get("shaping", {})
	return _default_mask


## The controller's memory, plain data for a saved game: the shared RNG,
## a fault, and how far each scripted opening has got (the overworld's and
## each engagement's battle process). Everything else is rebuilt from the
## profile, so a loaded game plays on as the saved one would have.
func save_state() -> Dictionary:
	var battles := {}
	for k: int in _battles:
		battles[k] = _script_steps(_battles[k])
	return {"rng": _rng.get_state(), "fault": fault, "fault_turn": fault_turn, "max_think_us": max_think_us,
		"overworld": _script_steps(_overworld), "battles": battles}


## Restores save_state's memory into a controller made from the same profile.
func load_state(data: Dictionary) -> void:
	if data.get("rng") is PackedInt64Array and (data["rng"] as PackedInt64Array).size() == 4:
		_rng.set_state(data["rng"])
	fault = String(data.get("fault", ""))
	fault_turn = int(data.get("fault_turn", -1))
	max_think_us = int(data.get("max_think_us", 0))
	_set_script_steps(_overworld, data.get("overworld", []))
	var battles: Dictionary = data.get("battles", {})
	for k: int in battles:
		_set_script_steps(_battle(k), battles[k])


## last_turn of each ScriptedProcess along proc's "then" chain.
static func _script_steps(proc: Object) -> Array:
	var out := []
	while proc is ScriptedProcess:
		out.append((proc as ScriptedProcess).last_turn)
		proc = (proc as ScriptedProcess).then
	return out


static func _set_script_steps(proc: Object, steps: Array) -> void:
	for t: Variant in steps:
		if not proc is ScriptedProcess:
			return
		(proc as ScriptedProcess).last_turn = int(t)
		proc = (proc as ScriptedProcess).then


## Battle rules are public data; utility battles value squads with them, and
## the battle process reads its side's facing for mirror-neutral tie-breaks
## (sw-0nl).
func set_battle_rules(rules: BattleRules) -> void:
	_rules = rules
	var proc := _battle(0)
	while proc is ScriptedProcess:
		proc = (proc as ScriptedProcess).then
	if proc.has_method("set_battle_rules"):
		proc.set_battle_rules(rules)


## The seat's Creature Arena battle process (sw-4upn.5): the
## "arena_handler" process, an ArenaHandler playing by the profile's battle
## params (ArenaHandler.tuning_from; a profile with another process plays the
## handler defaults with whatever of its params match). ArenaMatch asks it,
## through its seat's controller, for the handler's commands, its creatures'
## judgement and own calls, fills and switches, landing spots and preview;
## it decides from the seat's BattleView only. Arena battles do not run
## through battle_orders: an "arena_handler" profile seated in an ordinary
## battle plays the utility battle process there (_make_battle).
func arena_handler() -> ArenaHandler:
	if _arena == null:
		# The profile's handler trait and its dial (sw-l1su.33, arena 03 §3.8).
		_arena = ArenaHandler.new(_battle_section.get("params", {}), String(profile.get("id", "")),
			String(profile.get("handler_trait", "")), int(profile.get("assist", 100)))
	return _arena


## The battle process of a standalone battle (engagement 0); for tests.
func battle_process() -> Object:
	return _battle(0)


## The overworld process; for tests.
func overworld_process() -> Object:
	return _overworld


func _battle(key: int) -> Object:
	if not _battles.has(key):
		_battles[key] = _make_battle(_battle_section)
	var proc: Object = _battles[key]
	var ub := _utility(proc)
	if ub != null:
		ub.rules = _rules
	return proc


## The utility battle process inside proc (itself, or a scripted opening's
## successor), if any.
static func _utility(proc: Object) -> UtilityBattle:
	while proc is ScriptedProcess:
		proc = (proc as ScriptedProcess).then
	return proc as UtilityBattle


func plan(obs: Dictionary, session: OverworldSession) -> Array:
	_leaders = {}
	_traits = {}
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) == player:
			var tr: Dictionary = session.rules.trait_of(int(c["tmpl"])) if _commander_traits and session != null else {}
			for q: Dictionary in c.get("army", []):
				if bool(q.get("own", false)):
					_leaders[int(q["id"])] = true
				if not tr.is_empty():
					_traits[int(q["id"])] = tr["battle"]
	return _timed(func() -> Variant: return _overworld.plan(obs, session), int(obs.get("turn", 0)))


## Production outputs and supply lines (sw-884.11) when the overworld
## process decides them (HeadlessOverworld.plan_for applies them).
func economy(obs: Dictionary, session: OverworldSession) -> Array:
	if _overworld != null and _overworld.has_method("economy"):
		return _overworld.economy(obs, session)
	return []


## Reserves into battles (sw-884.14): each engaged own commander sends the
## squads of its army that are not fighting, strongest first; the session
## takes them up to the battleforce squad cap, so casualties are replaced
## turn by turn. Off for idle and evacuation battles, and with the battle
## param `reinforce` 0.
func reinforcements(obs: Dictionary, rules: OverworldRules) -> Array:
	var out := []
	if not reinforce or not fault.is_empty():
		return out
	for c: Dictionary in obs["commanders"]:
		if int(c["player"]) != player or int(c["engagement"]) < 0:
			continue
		var fighting := {}
		for id: int in c.get("battleforce", []):
			fighting[id] = true
		var spare := []
		for q: Dictionary in c.get("army", []):
			if bool(q.get("own", false)) or fighting.has(int(q["id"])) or int(q["alive"]) <= 0:
				continue
			spare.append([-SimCriteria.squads_value(rules, [q]), int(q["id"])])
		spare.sort()
		for s: Array in spare:
			out.append({"commander": int(c["id"]), "squad": s[1]})
	return out


## Deployment placements for a deploying battle ([{squad, x, y, facing}]).
## With the profile's "deploy" section {"process": "role"} the squads are
## placed by role (UtilityDeploy, sw-bafi.16; needs the battle's rules, which
## the headless runners give first). The default, "auto", leaves deployment
## to the automatic places: an empty list, which the headless runners do not
## submit (nothing is logged), so input logs and results are unchanged
## (sw-bafi.11).
func deploy(obs: Dictionary) -> Array:
	if _deployer == null or not fault.is_empty():
		return []
	return _timed(func() -> Variant: return _deployer.place(obs, _rules, player), int(obs.get("turn", 0)))


func battle_orders(obs: Dictionary) -> Array:
	var proc := _battle(int(obs.get("engagement", 0)))
	var ub := _utility(proc)
	if ub != null:
		var links: Dictionary = obs.get("links", {})
		var leaders := {}
		var traits := {}
		for bid: int in links:
			if _leaders.has(int(links[bid])):
				leaders[bid] = true
			if _traits.has(int(links[bid])):
				traits[bid] = _traits[int(links[bid])]
		ub.leaders = leaders
		ub.trait_params = traits
	var turn := int(obs.get("turn", 0))
	return _attended(_timed(func() -> Variant: return proc.orders(obs), turn), turn)


## The orders it gets round to this turn: those of `attention` squads, which
## take turns by ID, so each is looked after every few turns.
func _attended(given: Array, turn: int) -> Array:
	if attention <= 0 or given.size() <= attention:
		return given
	var by_id := given.duplicate()
	by_id.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["squad"]) < int(b["squad"]))
	var out := []
	for i in attention:
		out.append(by_id[(turn * attention + i) % by_id.size()])
	return out


func orders(obs: Dictionary) -> Array:
	return battle_orders(obs)


func reactions(opportunities: Array) -> Array:
	if not fault.is_empty():
		return []
	var proc := _battle(0)
	return proc.reactions(opportunities) if proc.has_method("reactions") else []


func _timed(decide: Callable, turn: int) -> Array:
	if not fault.is_empty():
		return []
	var t0 := Time.get_ticks_usec()
	var out: Variant = decide.call()
	var us := Time.get_ticks_usec() - t0
	max_think_us = maxi(max_think_us, us)
	if typeof(out) != TYPE_ARRAY:
		_fail("crash", turn)
		return []
	if enforce_think_limit and us > think_ms * 1000:
		_fail("think_time", turn)
		return []
	return out


func _fail(why: String, turn: int) -> void:
	fault = why
	fault_turn = turn


## A profile that crashed or overran its think time forfeits (A2Q1).
## Returns whether any did; the report lists faults and the slowest
## decision per player (think_ms.max).
static func record_faults(controllers: Dictionary, m: SimMetrics, report: Dictionary) -> bool:
	var any := false
	var think := {}
	for p: int in controllers:
		var c: Object = controllers[p]
		if not c is ProfileController:
			continue
		var pc := c as ProfileController
		think[str(p)] = pc.max_think_us / 1000.0
		if not pc.fault.is_empty():
			any = true
			m.forfeit(p, pc.fault_turn)  # the first forfeit counts
			report["fault"] = "%d:%s" % [p, pc.fault]
	report["think_ms_max"] = think
	return any
