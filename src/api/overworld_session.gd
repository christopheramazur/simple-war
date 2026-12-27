class_name OverworldSession
extends RefCounted
## The Game API for the overworld (GDD 04 §4.4, R7Q14): the one interface
## the human UI, AI controllers, the network layer, tests and the AI factory
## use. Mirrors BattleSession.
##
## Inputs:   set_route, set_drop_off, set_activity, transfer_squad (also picks up
##           from a detachment), set_battleforce, set_output,
##           set_supply_line, rally, equip, unequip, give_item,
##           take_items, answer_offer, set_owner_action
##           (Planning only), save_preset, ready, advance(ms);
##           submit_reaction (Reaction only).
## Queries:  observe(player) - fog-filtered state plus last turn's visible
##           events (OverworldVision); path(player, commander, to) - the
##           cheapest affordable route as the player knows the map.
## Battles:  every engagement becomes a battle at the start of the next
##           turn (OverworldBattles) and runs one battle turn per overworld
##           turn on the same pulse: submit_battle_orders, reinforce,
##           submit_battle_deployment (while the battle is deploying),
##           submit_arrival (placing squads that arrive at the next Reveal,
##           a joining side's included; arrival shows that player its area)
##           and leave_battle in Planning; observe_battle shows one;
##           forecast_battle previews drafted orders (intent ghosts).
## Clock:    the shared PulseClock (R2Q3). Reveal sends reinforcements in
##           and applies every battle's orders. While any battle runs (and
##           the clock config allows it), a reaction window follows: each
##           battle's coming turn is forecast (Reactions), players react
##           through submit_reaction, and a player with nothing to react to
##           is ready at once (GDD 02 §2.2). Each player's battle count sets
##           its bonus time. Execute runs the battle turns, applies finished
##           battles, resolves the overworld turn, then starts new battles.
## Records:  every input is logged with its turn and phase, and the state
##           hash after every resolved turn is kept, so a replay (initial
##           state + inputs) is checked turn by turn (R8Q5, R6Q20).

const SAVE_VERSION: int = 1

## Why the last load_save / rebuild returned null (empty on success).
static var last_error: String = ""

var map_id: String
var templates: TemplateTable
var seed_value: int
var data_hash: String
var rules: OverworldRules
var state: OverworldState
var clock: PulseClock
var bus: PulseBus
## [{"turn", "phase", "player", "kind", "payload"}]
var input_log: Array = []
## State hash (hex) after each resolved turn; [i] is after turn i + 1.
var turn_hashes: PackedStringArray = PackedStringArray()
## Every event of the last resolved turn (unfiltered; observe filters).
var last_events: Array[SimEvent] = []
## Battles in progress: engagement ID -> OverworldBattle.
var battles: Dictionary = {}
## Problems building battles (bad battlefield data); such engagements end.
var errors: PackedStringArray = PackedStringArray()
var _next_context: int = 100
## One sim runs every battle (it holds no per-battle state).
var _battle_sim := BattleSim.new()

var _players: PackedInt64Array = PackedInt64Array()
var _execute_pending: bool = false
## The clock config's own reaction_enabled: the window opens only on turns
## with battles, and only if this allows it.
var _reactions_allowed: bool = true
## Reaction window: engagement ID -> Reactions.forecast opportunities.
var _opportunities: Dictionary = {}
## Reaction window: engagement ID -> Reactions.forecast_all telegraphs (sw-7o7).
var _telegraphs: Dictionary = {}
## Planning: engagement ID -> {player: the last forecast_battle result} (sw-bafi.4).
## battle_relation joins the contacts from it; cleared on a draft change in the
## battle and at Reveal.
var _forecasts: Dictionary = {}
## Set on entering the reaction window: ready the players with nothing to
## react to (done in _pump, outside the clock's call stack).
var _auto_ready: bool = false
## Tools and the harness: any perspective may be asked for while the match
## runs (may_view).
var open_view: bool = false
## A replay (MatchReplay): the session takes no orders, readies or time
## from outside; only replay_inputs moves it.
var locked: bool = false
## Presentation opt-in: keep every battle's last turn tick by tick
## (`playback`). Read-only; it never changes a result.
var keep_playback: bool = false
## Counts the changes made to the match through the session: every input
## (logged), phase change and pulse. Two equal revisions of one session
## observe the same (bar the clock's remaining time), so a client may keep
## its last observation (GameClient.observation_stamp). Code that changes
## `state` directly (tools, tests) calls touch().
var revision: int = 0
## Whether the reaction window forecasts enemy attack telegraphs (UI only).
## Off for headless runs: a battle with no reaction ability then skips the
## forecast's scratch turn (sw-kd5).
var want_telegraphs: bool = true
## Whether a battle turn the reaction forecast already ran is kept as the
## real turn when nothing changed since (sw-kd5). Off only to test that the
## kept turn matches a fresh one.
var reuse_forecast_turn: bool = true
## Reaction window: engagement ID -> {"hash" (the battle's state_hash when
## forecast), "state" (the turn's result on a copy), "record" (its playback
## or null), "playback" (keep_playback then)}. Dropped once the turn runs.
var _turn_ahead: Dictionary = {}
## Battle turns taken from the reaction forecast instead of run again
## (sw-kd5). A count for tests and profiling; not state.
var kept_turns: int = 0
## Step the battles of a turn on worker threads, one battle per task (sw-bwnd).
## Battles share no state, so the result is the serial one; the record and
## tick-hook paths stay serial. Off to compare the two in tests.
var parallel_battles: bool = true
## Battle turns run on worker threads (sw-bwnd). A count for tests and profiling.
var threaded_turns: int = 0
## Engagement ID -> {"rules", "players", "frames", "shots", "volleys",
## "hits", "start" (BattleCursor.capture)} of the last turn.
var _playback: Dictionary = {}
## Engagement ID -> player -> worst own SIMPL band index last recorded (at
## the battle's start and after each of its turns): the glance summary's
## backward-looking trend reference. Only the session records it; saved
## with the game, it never feeds back into the simulation.
var _band_history: Dictionary = {}
## Set while rebuilding: the hashes the replay must reproduce.
var _expected: PackedStringArray = PackedStringArray()
var _diverged: int = -1


## Creates a session at turn 1, Planning, with the map's starting
## commanders. Returns null (and sets last_error) if the data is invalid.
static func create(templates: TemplateTable, hash_hex: String, map: String, seed_in: int, clock_config: ClockConfig = null) -> OverworldSession:
	last_error = ""
	var r := OverworldRules.compile(templates, map, hash_hex)
	if not r.is_valid():
		last_error = "; ".join(r.errors)
		return null
	if r.players().is_empty():
		last_error = "map '%s' has no players" % map
		return null
	var s := OverworldSession.new()
	s._setup(templates, r, map, seed_in, hash_hex, clock_config)
	s.clock.start()
	return s


func _setup(t: TemplateTable, r: OverworldRules, map: String, seed_in: int, hash_hex: String, clock_config: ClockConfig) -> void:
	templates = t
	rules = r
	map_id = map
	seed_value = seed_in
	data_hash = hash_hex
	state = OverworldState.create(1, rules, seed_in)
	for st in rules.starts:
		Commanders.spawn_index(state, st["player"], st["commander"], st["plot"], st["called"])
	OverworldVision.update(state)
	_players = rules.players()
	bus = PulseBus.new()
	bus.register_context(state)
	var cfg := _config_from(_config_dict(clock_config if clock_config != null else ClockConfig.new()))
	_reactions_allowed = cfg.reaction_enabled
	cfg.reaction_enabled = false
	clock = PulseClock.new(cfg)
	for p in _players:
		clock.add_player(p)
		clock.set_battles(p, 0)
	clock.phase_changed.connect(_on_phase)
	clock.pulse_point.connect(_on_pulse)


## The battle simulator every battle runs on (harness profiling and
## SimMetrics hook into it; it holds no per-battle state).
func battle_sim() -> BattleSim:
	return _battle_sim


func players() -> PackedInt64Array:
	return _players.duplicate()


func phase_name() -> String:
	return PulseClock.Phase.keys()[clock.phase]


## Overworld turns resolved so far.
func turns_resolved() -> int:
	return state.turn


# --- inputs ----------------------------------------------------------------

## Where a dialogue stands (sw-62i): {"dialogue", "node", "speaker", "key",
## "text", "choices" [{"index", "key", "text"} of the available ones], "ended"}.
## {} for an
## unknown dialogue. A dialogue not yet begun shows its start node. Progress
## lives in the state, so it is saved and hashed.
func dialogue_view(id: String) -> Dictionary:
	return OverworldSessionInputs.dialogue_view(self, id)


## Begins a dialogue at its start node (its `do` runs). A no-op once begun.
## "" or why not.
func dialogue_begin(player: int, id: String) -> String:
	return OverworldSessionInputs.dialogue_begin(self, player, id)


## Moves a dialogue on: picks choice `choice` of its node, or (-1) follows a
## node without choices. "" or why not.
func dialogue_pick(player: int, id: String, choice: int) -> String:
	return OverworldSessionInputs.dialogue_pick(self, player, id, choice)


## Sets (or, with an empty route, clears) a commander's route. "" or why not.
func set_route(player: int, commander_id: int, plots: PackedInt64Array) -> String:
	return OverworldSessionInputs.set_route(self, player, commander_id, plots)


## Plans (or, with plot -1, clears) a commander's drop-off: after route step
## `step` (-1 = before moving), its battleforce without its own squad is
## dropped on that hex or one next to it. "" or why not.
func set_drop_off(player: int, commander_id: int, step: int, plot: int) -> String:
	return OverworldSessionInputs.set_drop_off(self, player, commander_id, step, plot)


## Selects which production option an owned feature makes. "" or why not.
func set_output(player: int, feature_id: int, option: int) -> String:
	return OverworldSessionInputs.set_output(self, player, feature_id, option)


## Sends an owned feature's output along a supply line to a plot or one of
## the player's commanders (both -1 clears it). "" or why not.
func set_supply_line(player: int, feature_id: int, plot: int, commander: int = -1) -> String:
	return OverworldSessionInputs.set_supply_line(self, player, feature_id, plot, commander)


## Steers a detachment by hand along `plots` (sw-kys.8; Convoys.set_route):
## a chain of neighbouring hexes, possibly several turns long. Empty halts
## it. "" or why not.
func set_convoy_route(player: int, detachment_id: int, plots: PackedInt64Array) -> String:
	return OverworldSessionInputs.set_convoy_route(self, player, detachment_id, plots)


## What a detachment of `player` can enter this turn: {"budget" (its
## movement points as a caravan, which sending it makes it), "reach"
## (plot -> cost)}; {} if not its own or in a battle.
func convoy_reach(player: int, detachment_id: int) -> Dictionary:
	return OverworldSessionInputs.convoy_reach(self, player, detachment_id)


## The cheapest way for a detachment to plot `to`, as the player knows the
## map, whole (a convoy keeps walking on later turns). With `via` (the route
## it already has), the way continues from its end and the result is the
## whole route: waypoints. Empty if none.
func convoy_path(player: int, detachment_id: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	return OverworldSessionInputs.convoy_path(self, player, detachment_id, to, via)


## Sends a detachment as a convoy to a plot or one of the player's
## commanders (both -1 halts it). "" or why not.
func rally(player: int, detachment_id: int, plot: int, commander: int = -1) -> String:
	return OverworldSessionInputs.rally(self, player, detachment_id, plot, commander)


## Equips `count` items of a stack in a commander's War Chest to a squad
## of its army (R4Q10). "" or why not.
func equip(player: int, commander_id: int, item_id: int, squad_id: int, count: int) -> String:
	return OverworldSessionInputs.equip(self, player, commander_id, item_id, squad_id, count)


## Returns `count` equipped items to the commander's War Chest.
func unequip(player: int, commander_id: int, item_id: int, count: int) -> String:
	return OverworldSessionInputs.unequip(self, player, commander_id, item_id, count)


## Hands items between friendly commanders sharing a hex (R7Q9).
func give_item(player: int, from_commander: int, item_id: int, count: int, to_commander: int) -> String:
	return OverworldSessionInputs.give_item(self, player, from_commander, item_id, count, to_commander)


## A commander takes the War Chest of the player's detachment on its hex.
func take_items(player: int, commander_id: int, detachment_id: int) -> String:
	return OverworldSessionInputs.take_items(self, player, commander_id, detachment_id)


## Answers an offer made to the player this turn (an uncertain feature,
## R6Q14) with one of its choices; the map's triggers decide what it does.
func answer_offer(player: int, feature_id: int, choice: String) -> String:
	return OverworldSessionInputs.answer_offer(self, player, feature_id, choice)


## Plans an owner action on one of the player's features, from anywhere
## (U1Q24): "buy" adds one buy of a recruits squad or sells item named by
## `option` ("" clears them), "output" selects a produces option by index,
## "" as the action clears the feature's planned buys. "" or why not.
func set_owner_action(player: int, feature_id: int, action: String, option: String = "") -> String:
	return OverworldSessionInputs.set_owner_action(self, player, feature_id, action, option)


## Cancels one planned buy of the player's feature (index in its "buys",
## from inspect_feature); the others stay, re-planned in order. "" or why not.
func cancel_owner_buy(player: int, feature_id: int, index: int) -> String:
	return OverworldSessionInputs.cancel_owner_buy(self, player, feature_id, index)


## Plans (or, with "", clears) a commander's activity; recruit names the
## squad in `option`. "" or why not.
func set_activity(player: int, commander_id: int, activity: String, option: String = "") -> String:
	return OverworldSessionInputs.set_activity(self, player, commander_id, activity, option)


## Sets a commander's battleforce plan: a preset name ("" = strongest) or
## hand-picked squads, and whether the commander's own squad leads it.
func set_battleforce(player: int, commander_id: int, preset: String, squads: PackedInt64Array = PackedInt64Array(), lead: bool = true) -> String:
	return OverworldSessionInputs.set_battleforce(self, player, commander_id, preset, squads, lead)


## Saves one of the player's own battleforce presets (any phase).
func save_preset(player: int, name: String, prefer: PackedStringArray, avoid: PackedStringArray = PackedStringArray()) -> String:
	return OverworldSessionInputs.save_preset(self, player, name, prefer, avoid)


## Orders for the player's squads in one battle this turn (BattleOrders).
## Replaces earlier ones; returns errors, keeping the valid orders.
func submit_battle_orders(player: int, engagement_id: int, orders: Array) -> PackedStringArray:
	return OverworldSessionInputs.submit_battle_orders(self, player, engagement_id, orders)


## Deployment placements for one of the player's battles while it is
## deploying (BattleDeploy): [{squad, x, y, facing}]. Replaces the player's
## earlier draft for that battle; valid placements are kept and apply at the
## Reveal (squads not placed keep their automatic places, so an empty draft
## at the timeout is automatic deployment). Returns errors. Planning only.
func submit_battle_deployment(player: int, engagement_id: int, placements: Array) -> PackedStringArray:
	return OverworldSessionInputs.submit_battle_deployment(self, player, engagement_id, placements)


## The planning forecast for one of the player's battles (IntentForecast):
## the coming battle turn with these drafted orders, as the player knows
## it. Nothing is submitted or changed. Planning only ({} otherwise). The
## result is kept as the player's forecast for this battle (battle_relation).
func forecast_battle(player: int, engagement_id: int, orders: Array) -> Dictionary:
	return OverworldSessionInputs.forecast_battle(self, player, engagement_id, orders)


## forecast_battle as a job for a worker thread (IntentForecast.job): an
## invalid Callable when there is nothing to forecast. Callers must let it
## finish before the turn resolves.
func forecast_job(player: int, engagement_id: int, orders: Array) -> Callable:
	return OverworldSessionInputs.forecast_job(self, player, engagement_id, orders)


## Facts between two squads of one battle, as `player` sees them (sw-bafi.4,
## U1 C4): SquadRelation.facts, plus in Planning the `contact` fact from the
## player's last forecast_battle for this battle (cleared on a draft change;
## carries IntentForecast.CAVEAT), and in the reaction window the `reaction`
## fact (RelationFacts). [] in Execute, for a player not in the battle, or
## when either squad is unseen.
func battle_relation(view: Variant, engagement_id: int, a: int, other: int) -> Array:
	return OverworldSessionInputs.battle_relation(self, view, engagement_id, a, other)


## Sends a squad from a staying commander's army into its battle. `place`
## ({x, y, facing}, optional) is where it arrives, inside the player's area
## (OverworldBattles.place_error); without one it arrives at the automatic
## place. A bad place refuses the whole order.
func reinforce(player: int, commander_id: int, squad_id: int, place: Dictionary = {}) -> String:
	return OverworldSessionInputs.reinforce(self, player, commander_id, squad_id, place)


## Places the player's squads arriving in a battle at the next Reveal (a
## joining side's battleforce, reinforcements on the way):
## [{squad (overworld ID), x, y, facing}], inside the player's area
## (arrival). Replaces the player's earlier placements there; valid ones
## are kept and squads not placed arrive at their automatic places. Returns
## errors. Planning only.
func submit_arrival(player: int, engagement_id: int, placements: Array) -> PackedStringArray:
	return OverworldSessionInputs.submit_arrival(self, player, engagement_id, placements)


## Where the player's squads arrive in a battle at the next Reveal, for that
## player only ({} if nothing of theirs arrives): {"facing", "area" [x, y,
## w, h] (fixed), "joining" (the player becomes a new side), "squads":
## [{"squad" (overworld ID), "tmpl" (battle squad template), "x", "y",
## "facing", "placed"}]} with each squad's placement or automatic place.
func arrival(player: int, engagement_id: int) -> Dictionary:
	return OverworldSessionInputs.arrival(self, player, engagement_id)


## Reaction opportunities for the player during the reaction window, across
## its battles: [{"engagement", "squad", "player", "trigger", "tick",
## "reactions"}], by engagement then forecast order.
func reaction_opportunities(player: int) -> Array:
	return OverworldSessionInputs.reaction_opportunities(self, player)


## Enemy attack telegraphs in one battle during the reaction window
## (BattleSession.telegraphs): [{"attacker", "target", "damage" (fixed),
## "kills", "tick"}] on the player's squads; [] outside REACTION.
func telegraphs(player: int, engagement_id: int) -> Array:
	return OverworldSessionInputs.telegraphs(self, player, engagement_id)


## Queues a reaction for one of the player's squads in a battle (Reaction
## phase only). "" or why not.
func submit_reaction(player: int, engagement_id: int, squad: int, reaction: String, trigger: int) -> String:
	return OverworldSessionInputs.submit_reaction(self, player, engagement_id, squad, reaction, trigger)


## A commander whose own squad is not fighting leaves its battle.
func leave_battle(player: int, commander_id: int) -> String:
	return OverworldSessionInputs.leave_battle(self, player, commander_id)


## What the player can still bring into battle `eid`, per commander of its
## there (sw-dek): [{"commander", "open" (battleforce slots free), "squads":
## [{"squad", "tmpl", "alive", "size", "sent" (joins at the next Reveal),
## "why" (why it can't be sent now, "" if it can)}]}]. Commanders with nothing
## in reserve are left out.
func reserves(player: int, eid: int) -> Array:
	return OverworldSessionInputs.reserves(self, player, eid)


## Moves a squad between two of the player's commanders on one hex (R7Q9).
func transfer_squad(player: int, squad_id: int, to_commander: int) -> String:
	return OverworldSessionInputs.transfer_squad(self, player, squad_id, to_commander)


func ready(player: int) -> void:
	OverworldSessionInputs.ready(self, player)


## Feeds elapsed time (ms). Headless drivers may skip it and rely on ready.
func advance(ms: int) -> void:
	OverworldSessionInputs.advance(self, ms)


## Marks the match changed (revision) after code that changed `state`
## directly, so kept observations are dropped.
func touch() -> void:
	revision += 1


# --- clock -----------------------------------------------------------------

func _on_pulse(point: StringName, _turn: int) -> void:
	revision += 1
	bus.flush(point)


func _on_phase(phase: PulseClock.Phase, _turn: int) -> void:
	revision += 1
	OverworldSessionClock._on_phase(self, phase, _turn)
	revision += 1


## Runs one battle turn, keeping a frame per tick (and one before the
## first): BattleProjection.frame, and the turn's shot and hit traces
## (BattleState.trace_shots). Whatever hook the sim already has still runs.
func _record_turn(eid: int, b: OverworldBattle) -> void:
	OverworldSessionClock._record_turn(self, eid, b)


## Runs one turn of `state` on `sim` and returns its playback record (the
## format BattleProjection.entry reads): {"rules", "players", "owners", "frames", "shots",
## "volleys", "hits", "start" (BattleCursor.capture)}. The sim's own tick
## hook still runs, before each frame is taken. Also the capture runner's
## recorder (sw-tho3.9), for battles outside an overworld.
static func record_turn(sim: BattleSim, state: BattleState) -> Dictionary:
	return OverworldSessionClock.record_turn(sim, state)


## A BattleCursor over the last recorded turn of battle `eid` (needs
## keep_playback): the full, all-seeing state at any tick of that turn. Its
## seek(i) matches playback frame i. Unavailable (never null) when nothing
## was recorded. Tooling and the all-seeing replay only: it shows hidden
## squads, so callers filter by what a player saw. One cursor per recorded
## turn, kept with the record (so it is dropped when the playback is).
func turn_cursor(eid: int) -> BattleCursor:
	return OverworldSessionQueries.turn_cursor(self, eid)


## The battle tick a playback frame shows (sw-bafi.5). Frame i is the state
## after i ticks of the turn, before the turn resolves (frame 0 the turn's
## start, frame `ticks` the last tick): the recorder's tick hook captures.
## Frames index the playback, so any pacing of it (sw-ll4.26.6) reaches the
## same tick.
static func tick_of_frame(frame: int, ticks: int) -> int:
	return OverworldSessionQueries.tick_of_frame(frame, ticks)


## SquadRelation.facts(a, b) at playback frame `frame` of battle `eid`'s last
## turn, as `view` sees it. The state is the
## turn's BattleCursor at that frame's tick, so it is exactly the state the
## live battle had then. [] when the battle has no playback this turn, the
## player did not fight in it, the frame is out of range, or the turn has no
## usable snapshot (an old record): never an error.
func playback_relation(view: Variant, eid: int, frame: int, a: int, b: int) -> Array:
	return OverworldSessionQueries.playback_relation(self, view, eid, frame, a, b)


## The last resolved turn of every battle `view` may watch, tick by tick and
## as it saw it (needs keep_playback): engagement ID -> BattleProjection.entry.
## One player sees the battles it fought in. A battle that ended this turn is
## still here.
func playback(view: Variant) -> Dictionary:
	return OverworldSessionQueries.playback(self, view)


## The whole observation of battle `eid` at playback frame `frame`, as
## observe_battle had it at that moment (sw-45su.5): BattleProjection.observe
## on the state the frame shows, without the lines of fire, plus
## "engagement". {} when there is nothing to show (see _moment). The last one
## made is kept, so every view of a moment shares it: read-only for callers.
func playback_moment(view: Variant, eid: int, frame: int) -> Dictionary:
	return OverworldSessionQueries.playback_moment(self, view, eid, frame)


## inspect_battle at playback frame `frame` (sw-45su.5); {} for a squad the
## view did not see then.
func playback_inspect(view: Variant, eid: int, frame: int, squad_id: int) -> Dictionary:
	return OverworldSessionQueries.playback_inspect(self, view, eid, frame, squad_id)


## The overworld's hash combined with every battle's (desync checks).
func state_hash_hex() -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(state.state_hash())
	var ids: Array = battles.keys()
	ids.sort()
	for eid: int in ids:
		h.update(PackedInt64Array([eid, _next_context]).to_byte_array())
		h.update((battles[eid] as OverworldBattle).state.state_hash())
	return h.finish().hex_encode()


# --- queries ---------------------------------------------------------------

## Whether `view` may be asked for now (GDD 04 §4.4 "Who may ask"): one
## player's own always; all players and omniscient in a replay, once the match
## has ended, or for tools that set `open_view`. A client holds one player's
## seat, so GameClient also refuses another player's view.
func may_view(view: Perspective) -> bool:
	return OverworldSessionQueries.may_view(self, view)


## Whether the match's hidden state may be shown: a replay, a finished match,
## or a tool.
func may_reveal() -> bool:
	return OverworldSessionQueries.may_reveal(self)


## What `view` (a player's ID, or a Perspective) may know
## (OverworldVision.observe), plus the clock, the map size and the visible
## events of the last resolved turn. {} for a refused perspective (may_view).
func observe(view: Variant) -> Dictionary:
	return OverworldSessionQueries.observe(self, view)


## One battle as `view` sees it ({} when refused, or for a player that does
## not fight in it): the battle observation, plus "engagement" and "links"
## (battle squad ID -> overworld squad ID, squads shown in full only).
func observe_battle(view: Variant, engagement_id: int) -> Dictionary:
	return OverworldSessionQueries.observe_battle(self, view, engagement_id)


## The glance summary of one battle for `player` ({} unless it fights in
## it): the worst SIMPL band across its OWN squads still fighting, as
## {"band" (name), "pool" (its SIMPL pool), "squad" (battle squad ID),
## "trend", "prev_band" (the last recorded worst band, "" before any
## record)}. The trend is backward-looking — the current worst band against
## the one recorded after the battle's previous turn (or its start):
## "worsening", "improving", "steady", or "new" with no record yet. Never a
## forecast of pending orders (GDD 02 §2.2 Vacuum stays "Not yet").
## Read-only, any phase; enemy pools are never read (fog-safe).
func battle_summary(player: int, engagement_id: int) -> Dictionary:
	return OverworldSessionQueries.battle_summary(self, player, engagement_id)


## The inspection window's data for one squad of a battle (Inspection), as
## BattleSession.inspect: own squads always, enemy squads only while seen.
func inspect_battle(view: Variant, engagement_id: int, squad_id: int) -> Dictionary:
	return OverworldSessionQueries.inspect_battle(self, view, engagement_id, squad_id)


## Full details of an overworld squad `view` sees in full, for the army
## window (OverworldSessionQueries.inspect_army_squad); {} otherwise.
func inspect_army_squad(view: Variant, squad_id: int) -> Dictionary:
	return OverworldSessionQueries.inspect_army_squad(self, view, squad_id)


## What `player` knows about one hex, for inspecting it (hover cards, the
## selection panel): {"plot", "known" (ever seen), "visible" (in sight
## now), "cost" (movement points to enter, -1 impassable), "features":
## [{"id", "name", "owner", "controllable", "guard": squad names,
## "value_per_turn", "cache_value", "activities": names, "recruits":
## [{"id", "name", "cost"}], "hires": [{"id", "name", "cost"}], "produces": [{"name", "turns", "cost", "selected",
## "progress" (own, selected option only; else -1)}], "line" (own: where
## its output goes: {"plot", "commander"} or {})}], "commanders": [{"id",
## "player", "squads" (own: army size, else -1), "engagement"}],
## "detachments": [{"id", "player", "convoy", "squads" (own: names)}],
## "battle" (an engagement there)}. Read-only, any phase. Each feature is
## inspect_feature's facts without its plot, visible and turn keys.
func inspect_plot(view: Variant, plot: int, moment: Dictionary = {}) -> Dictionary:
	return OverworldSessionQueries.inspect_plot(self, view, plot, moment)


## One feature as `player` knows it (feature_id, from its observation `obs`):
## the facts inspect_plot lists, plus "plot", "visible" (in sight now) and
## "turn" (now if visible, else the turn it was last seen, from memory).
## Dead features (despawned), unknown IDs and features the player never saw
## give {}. Enemy features carry no progress, selected output or supply line:
## those come only from the owner's own production and lines. Own features
## also carry "actions" (_owner_actions: each owner action with its price
## and why not) and "buys" (the planned ones); enemy features carry none.
func inspect_feature(view: Variant, feature_id: int) -> Dictionary:
	return OverworldSessionQueries.inspect_feature(self, view, feature_id)


## A commander's movement this turn, as the player knows the map:
## {"budget", "spent" (by its planned route), "reach": plot -> cheapest cost
## from where it stands}. {} if it is not the player's.
func reach(player: int, commander_id: int) -> Dictionary:
	return OverworldSessionQueries.reach(self, player, commander_id)


## What the player's commander can do where its planned route ends: [{"activity",
## "option" (the squad to recruit, the commander to hire), "site" (its name),
## "cost", "why" (what stops it now, "" for nothing)}]. [] while it fights.
func activity_offers(player: int, commander_id: int) -> Array:
	return OverworldSessionQueries.activity_offers(self, player, commander_id)


## The cheapest route for a commander to plot `to`, as the player knows the
## map, cut to what it can afford this turn. Empty if none. With `via` (a
## route it already plans), the way continues from that route's end and the
## result is the whole route: waypoints.
func path(player: int, commander_id: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	return OverworldSessionQueries.path(self, player, commander_id, to, via)


## What a commander would take along `route` (empty = standing still), as far
## as the player knows: feature ID -> sure (OverworldOutlook.takes).
func route_takes(player: int, commander_id: int, route: PackedInt64Array) -> Dictionary:
	return OverworldOutlook.takes(state, player, commander_id, route)


# --- persistence and replays (R8Q5) ----------------------------------------

## A save: the input log, per-turn hashes and data identity, plus a
## snapshot at a phase boundary to resume from.
func save() -> PackedByteArray:
	return OverworldSessionPersistence.save(self)


## Loads a save from its snapshot. Null if the content differs.
static func load_save(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> OverworldSession:
	return OverworldSessionPersistence.load_save(bytes, templates, hash_hex)


## Replays a save's inputs from the start without trusting its snapshot,
## checking the state hash after every turn. Null on the first turn that
## differs (last_error names it) or if the end state differs.
static func rebuild(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> OverworldSession:
	return OverworldSessionPersistence.rebuild(bytes, templates, hash_hex)


## Re-applies logged inputs in order.
func replay_inputs(inputs: Array) -> void:
	revision += 1
	OverworldSessionPersistence.replay_inputs(self, inputs)
	revision += 1


static func _decode(bytes: PackedByteArray) -> Variant:
	return OverworldSessionPersistence._decode(bytes)


static func _config_dict(c: ClockConfig) -> Dictionary:
	return BattleSession._config_dict(c)


static func _config_from(d: Dictionary) -> ClockConfig:
	return BattleSession._config_from(d)
