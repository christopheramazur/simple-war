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
## Seconds of battle between orders (sw-iqz6.11): one of the format's
## turn_lengths, its turn_s by default. Set before start
## (set_turn_s); it never changes during a match. Cooldowns and
## effects counted in turns last that many of these turns.
var turn_s: float = 3.0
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
		m.turn_s = default_turn_s(fmt)
	for p: int in [HUMAN, AI]:
		var ks := PackedStringArray()
		for i in (m.teams[p] as PackedStringArray).size():
			ks.append("p%d_%d" % [p, i])
		m.keys[p] = ks
	return m


## Format `fmt`'s default turn length in seconds (its turn_s; 3
## for an unknown format).
static func default_turn_s(fmt: String) -> float:
	var t := BattleCatalog.arena().loader.templates
	return float(str(t.values_of(fmt).get("turn_s", 3))) if t.has(fmt) else 3.0


## Format `fmt`'s turn lengths (sw-iqz6.11): [{id, name, turn_s}] in the
## order shown; only its default when it lists none.
static func turn_lengths(fmt: String) -> Array:
	var t := BattleCatalog.arena().loader.templates
	var out: Array = (t.values_of(fmt).get("turn_lengths", []) as Array).duplicate(true) if t.has(fmt) else []
	if out.is_empty():
		out.append({"id": "normal", "name": "Normal", "turn_s": default_turn_s(fmt)})
	for o: Dictionary in out:
		o["turn_s"] = float(str(o["turn_s"]))
	return out


## Sets the turn length to `seconds`, one of the format's turn_lengths.
## False (and `error`) once the match has started or for another length.
func set_turn_s(seconds: float) -> bool:
	if run != null:
		error = "the turn length is set before the match starts"
		return false
	for o: Dictionary in turn_lengths(format_id):
		if is_equal_approx(o["turn_s"], seconds):
			turn_s = o["turn_s"]
			return true
	error = "format '%s' has no %s s turn" % [format_id, String.num(seconds)]
	return false


## Places both lineups (turn 0). False (and `error`) when it cannot.
func start() -> bool:
	if not BattleCatalog.SCENARIO_OF.has(format_id):
		error = "no arena format '%s'" % format_id
		return false
	for p: int in [HUMAN, AI]:
		if (teams[p] as PackedStringArray).size() < active:
			error = "a lineup needs at least %d creatures for this format" % active
			return false
	var sc := WorkshopScenario.from_dict(ArenaScenario.of(self), "arena_match")
	if not sc.is_valid():
		error = "\n".join(sc.errors)
		return false
	run = SessionRun.begin_session(sc, playback)
	if not run.is_ok():
		error = "\n".join(run.errors)
		return false
	# The drafted placements go to the session as turn-1 deployments
	# (sw-4upn.18): hidden until turn 1's Reveal, which applies them.
	for p: int in [HUMAN, AI]:
		_submit_deploy(p)
	return true


## `player`'s deploy arc: {"centre": Vector2, "radius": float, "field":
## Vector2 (the field's size)} in metres (radius 0: no arc).
func deploy_arc(player: int) -> Dictionary:
	if run == null:
		return {"centre": Vector2.ZERO, "radius": 0.0, "field": Vector2.ZERO}
	var c := BattleSwitch.arc_centre(run.state, player)
	return {"centre": Vector2(c[0], c[1]) / float(Fixed.ONE),
		"radius": float(BattleSwitch.arc_radius(run.state, player)) / Fixed.ONE if run.rules.deploy_arc_m > 0 else 0.0,
		"field": Vector2(run.rules.width, run.rules.height)}


## The match's BattleSession (null before start): what a BattleSeat over the
## match plays on (ArenaSeat, sw-4upn.11).
func battle_session() -> BattleSession:
	return run.session if run != null else null


## Whether `at` (metres) is inside `player`'s deploy arc.
func in_deploy_arc(player: int, at: Vector2) -> bool:
	return run != null and BattleSwitch.in_arc(run.state, player, roundi(at.x) * Fixed.ONE, roundi(at.y) * Fixed.ONE)


## Places a first creature (on the field, before turn 1) at `at` in its
## side's deploy arc (sw-4upn.18): the side's drafts go to the battle as its
## turn-1 deployment (BattleSession.submit_deployment), applied at turn 1's
## Reveal; the match is not restarted and the foe does not see it before.
## False when the turn has begun, it is not a starter, or the battle refuses
## the point (outside the arc).
func set_deploy(key: String, at: Vector2) -> bool:
	if run == null or turn > 0 or not creature(key)["on_field"]:
		return false
	var p := HUMAN if key.begins_with("p%d_" % HUMAN) else AI
	var had: Variant = deploy.get(key)
	deploy[key] = Vector2(roundi(at.x), roundi(at.y))
	if _submit_deploy(p).is_empty():
		return true
	if had == null:
		deploy.erase(key)
	else:
		deploy[key] = had
	_submit_deploy(p)
	return false


## Where creature `key` starts the coming turn (metres): its drafted place
## before the first turn, else where it stands.
func start_pos(key: String) -> Vector2:
	return deploy[key] if turn == 0 and deploy.has(key) else pos(key)


## The point nearest to `at` (whole metres) in its side's deploy arc where
## creature `key` can stand; `at` itself, rounded, without an arc. What a drag
## lands on (sw-mv0m.3), so a drop is never refused for being a little outside.
func deploy_point(key: String, at: Vector2) -> Vector2:
	var p := side_of(key)
	var arc := deploy_arc(p)
	var rad := float(arc["radius"])
	var field: Vector2 = arc["field"]
	var c: Vector2 = arc["centre"]
	var to := at
	if rad > 0.0 and to.distance_to(c) > rad:
		to = c + (to - c).normalized() * rad
	to = to.clamp(Vector2.ZERO, field - Vector2.ONE).round()
	if rad <= 0.0 or _can_land(p, key, to):
		return to
	var best := to
	var best_d := INF
	var reach := ceili(rad)
	for y in range(maxi(int(c.y) - reach, 0), mini(int(c.y) + reach, int(field.y) - 1) + 1):
		for x in range(maxi(int(c.x) - reach, 0), mini(int(c.x) + reach, int(field.x) - 1) + 1):
			var m := Vector2(x, y)
			var d := m.distance_squared_to(to)
			if d < best_d and _can_land(p, key, m):
				best = m
				best_d = d
	return best


## deploy_point for squad `sid`: how a view snaps a creature that is dragged.
func snap_squad(sid: int, at: Vector2) -> Vector2:
	return deploy_point(key_of(sid), at)


## Whether `at` (whole metres) is in `player`'s arc on ground `key` can enter.
func _can_land(player: int, key: String, at: Vector2) -> bool:
	if not in_deploy_arc(player, at):
		return false
	var r := run.rules
	if r.terrain.size() < r.width * r.height:
		return true
	var row := run.state.squads.row_of(int(run.sids.get(key, -1)))
	if row < 0:
		return true
	var costs: PackedInt32Array = r.rt_cost[r.sq_route_class[run.state.squads.tmpl[row]]]
	return costs[r.terrain[int(at.y) * r.width + int(at.x)]] > 0


## Submits `player`'s drafted placements (deploy) as its turn-1 deployment;
## the battle's refusals ([] when it took them all). No drafts: nothing.
func _submit_deploy(player: int) -> PackedStringArray:
	if run == null or turn > 0 or not run.state.deploying:
		return PackedStringArray()
	var placements := []
	for k: String in keys[player]:
		if not deploy.has(k) or not run.sids.has(k):
			continue
		var row := run.state.squads.row_of(int(run.sids[k]))
		if row < 0:
			continue
		var at: Vector2 = deploy[k]
		placements.append({"squad": int(run.sids[k]), "x": roundi(at.x) * Fixed.ONE,
			"y": roundi(at.y) * Fixed.ONE, "facing": run.state.squads.facing[row]})
	if placements.is_empty():
		return PackedStringArray()
	return PackedStringArray(run.session.submit_deployment(player, placements))


## The active abilities creature `key` brings, in priority order: its chosen
## loadout, else its template's default (BattleCatalog.default_loadout).
func loadout(key: String) -> PackedStringArray:
	if loadouts.has(key):
		return loadouts[key]
	var p := side_of(key)
	var i := int(key.get_slice("_", 1))
	if not teams.has(p) or i >= (teams[p] as PackedStringArray).size():
		return PackedStringArray()
	return BattleCatalog.arena().default_loadout(teams[p][i])


## Chooses the abilities creature `key` brings (sw-l1su.99, arena 02 R-M1):
## one to DataSchema.LOADOUT_MAX IDs it can learn (BattleCatalog.loadout_error),
## in priority order (fighting freely tries them in this order). An empty list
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
		var why := BattleCatalog.arena().loadout_error(teams[p][i], ids)
		if not why.is_empty():
			return why
		loadouts[key] = ids.duplicate()
	if run != null and not start():
		return error
	return ""


func state() -> BattleState:
	return run.state if run != null else null


## Whether the player may watch through `view` now (GDD 04 §4.4 "Who may
## ask"): their own always, the others once the match is over.
func may_view(view: Perspective) -> bool:
	return view.equals(Perspective.of_player(HUMAN)) or (is_over() and view.kind != Perspective.Kind.NOBODY)


## The match so far tick by tick as `view` saw it (BattleProjection.entry);
## {} when refused (may_view) or not recorded.
func watch(view: Perspective) -> Dictionary:
	return run.playback(view) if run != null and may_view(view) else {}


## The battle as `view` saw it at playback frame `f` (WorkshopRun.moment);
## `f` < 0: as it stands now. {} when refused.
func observe(view: Perspective, f: int = -1) -> Dictionary:
	if run == null or not may_view(view):
		return {}
	return BattleProjection.observe(run.state, view) if f < 0 else run.moment(view, f)


## Creature `key`'s inspection as `view` had it at playback frame `f` (`f` < 0:
## now); {} when `view` did not see it.
func inspect(view: Perspective, key: String, f: int = -1) -> Dictionary:
	var sid := int(run.sids.get(key, -1)) if run != null else -1
	if sid < 0 or not may_view(view):
		return {}
	var st := run.state if f < 0 else run.state_at(f)
	if st == null or not BattleSight.sees(st, view, st.squads.row_of(sid)):
		return {}
	return Inspection.squad(st, sid, view)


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
## The creature key of squad `sid` ("" when it is none of the match's).
func key_of(sid: int) -> String:
	if run != null:
		for k: String in run.sids:
			if int(run.sids[k]) == sid:
				return k
	return ""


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
	d["hp_max"] = hp_max_in(run.state, row)
	d["fainted"] = sq.destroyed[row] == 1 or sq.alive[row] <= 0
	d["hp"] = 0 if d["fainted"] else hp_in(run.state, row)
	d["on_field"] = sq.is_active(row)
	# Switched in and still in flight (sw-l1su.13): on the bench until it enters.
	if sq.is_arriving(row):
		d["arriving"] = true
		d["arriving_slot"] = int(sq.entry_slot[row])
	# Melee (sw-l1su.114): held in contact, and with whom.
	d["locked"] = d["on_field"] and MeleeContact.locked(run.state, row)
	d["contact"] = order_book().key_of(int(sq.lock_foe[row])) if d["locked"] else ""
	return d


## Squad row `row`'s whole HP left in `st`, as the UI shows it (creature,
## forecast): its units' own HP (the squad's hp_lost only counts damage, so
## it would never show a heal, sw-l1su.72), rounded up, at most its max.
static func hp_in(st: BattleState, row: int) -> int:
	var left := 0
	for urow in Centroids.units_of(st, row):
		left += maxi(int(st.units.hp[urow]), 0)
	return mini(ceili(float(left) / Fixed.ONE), hp_max_in(st, row))


## Squad row `row`'s whole max HP in `st` (at least 1): its units' own max
## HP, which effects on unit.hp change (a Glass Cannon handler's creatures,
## sw-l1su.33), where the squad's hp_max stays what it was placed with. The
## two agree while nothing modifies unit.hp.
static func hp_max_in(st: BattleState, row: int) -> int:
	var total := 0
	for urow in Centroids.units_of(st, row):
		total += int(st.units.hp_max[urow])
	if total <= 0:
		total = int(st.squads.hp_max[row])
	return maxi(total / Fixed.ONE, 1)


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
		read.append(ArenaOrders.read_form(e))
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


## Its creatures' abilities as the battle has them (ArenaMoves; made on
## each call, as view() is, so it never holds the match in a cycle).
func moves() -> ArenaMoves:
	return ArenaMoves.new(self)


## What seat `player` may see of the battle now (sw-4upn.2): the read-only
## Its creatures' orders as battle entries (ArenaOrders; made on each call).
func order_book() -> ArenaOrders:
	return ArenaOrders.new(self)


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


## The side creature `key` is on.
func side_of(key: String) -> int:
	return HUMAN if key.begins_with("p%d_" % HUMAN) else AI


## The squad's position in metres.
func pos(key: String) -> Vector2:
	var sq := run.state.squads
	var row := sq.row_of(run.sids[key])
	return Vector2(float(sq.cx[row]), float(sq.cy[row])) / Fixed.ONE


## The key of the foe on the field nearest to `key` that seat `player`
## knows of (BattleView: seen, or every foe when the format lets handlers
## watch the field), or "". Never a foe's true position it cannot see (sw-5e4v).
func nearest_foe(player: int, key: String) -> String:
	return ArenaHandler.nearest_foe(view(player), key)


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
## seed). Clears the side's drafted placements (its leads land on their
## stands) and restarts the match, since the lineup changed. Returns "" or why not.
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


func name_of(key: String) -> String:
	var c := creature(key)
	return String(BattleCatalog.arena().loader.templates.values_of(c["creature"]).get("name", c["creature"]))
