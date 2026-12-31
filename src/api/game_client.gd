class_name GameClient
extends RefCounted
## One player's handle on a match (GDD 04 §4.5, sw-i2ug): what a client may
## know and do, with the player filled in. It reads through `view`, the
## player's own perspective; in a replay or after the match it may take any
## other (`view_as`, sw-45su.3). The war room talks to its server
## only through this; it never holds the OverworldSession. Reads are the
## fog-filtered views (observe, observe_battle, inspect_*, playback, ...) and
## a few plain facts (the clock, the outcome, the player's OWN commanders and
## convoys, a site's name, a battle's public rules); commands go to the
## player-scoped session methods. Returns plain data (Dictionaries, packed
## arrays) or static rules, never OverworldState, BattleState or
## OverworldBattle.
##
## Single machine for now: the client and its server share a process, and
## nothing is sent over a wire (multiplayer is deferred, sw-5x6). A transport
## would replace this class's body, not its callers.

## The player this client plays, or whose view it shows; Perspective.NO_PLAYER
## while it watches as no one player.
var player: int:
	get:
		return view.player
## Whose knowledge the reads below show (change it with view_as).
var view: Perspective
## The compiled map rules and content: static, public data.
var rules: OverworldRules:
	get:
		return _s.rules
var templates: TemplateTable:
	get:
		return _s.templates

var _s: OverworldSession


## What this view calls commanders, places, battles and squads: learnt from what
## it observes.
var names: MapNames


func _init(of_session: OverworldSession, as_player: int) -> void:
	_s = of_session
	names = MapNames.new(of_session.rules)
	view = Perspective.of_player(as_player)


## Watches through another perspective (a Perspective, or a player's ID).
## False, and nothing changes, while the match runs: a player gets only its
## own view until then (GDD 04 §4.4 "Who may ask").
func view_as(v: Variant) -> bool:
	var to := Perspective.of(v)
	if not may_view(to):
		return false
	if not to.equals(view):
		names = MapNames.new(_s.rules)  # another viewer's knowledge
	view = to
	return true


## Whether view_as would take `v` now.
func may_view(v: Perspective) -> bool:
	if v.is_player() and not _s.players().has(v.player):
		return false
	return v.equals(view) or _s.may_reveal() and v.kind != Perspective.Kind.NOBODY


# --- the clock and the match ---------------------------------------------------

## The phase (PulseClock.Phase): public.
func phase() -> int:
	return _s.clock.phase


func phase_name() -> String:
	return _s.phase_name()


func is_planning() -> bool:
	return _s.clock.phase == PulseClock.Phase.PLANNING


func is_reaction() -> bool:
	return _s.clock.phase == PulseClock.Phase.REACTION


## Overworld turns resolved so far.
func turns_resolved() -> int:
	return _s.turns_resolved()


## The session takes no orders (a match that ended).
func locked() -> bool:
	return _s.locked


func players() -> PackedInt64Array:
	return _s.players()


## How the match ended ({} while it runs): {"outcome", "key", "text", "turn"}.
func outcome() -> Dictionary:
	return _s.state.outcome.duplicate()


## Whether the server keeps each resolved turn's playback (the war room asks
## for it when it plays turns out).
func set_keep_playback(on: bool) -> void:
	_s.keep_playback = on


# --- views ----------------------------------------------------------------------

func observe() -> Dictionary:
	var obs := _s.observe(view)
	names.learn(obs)
	return obs


## What observe() depends on, bar the clock's remaining time: equal stamps
## observe the same, so a caller may keep its last observation and refresh
## only "remaining_ms" (remaining_ms()).
func observation_stamp() -> Array:
	return [_s, _s.revision, view]


## The viewing player's own Planning time left (ms; -1 untimed), as observe()
## gives it; 0 for a perspective that is no player.
func remaining_ms() -> int:
	return _s.clock.remaining_ms(view.player) if view.is_player() else 0


## The overworld as another perspective sees it ({} unless may_view): a replay
## keeps the turn's start for every view it offers.
func observe_as(v: Perspective) -> Dictionary:
	return _s.observe(v) if may_view(v) else {}


func observe_battle(eid: int) -> Dictionary:
	return _s.observe_battle(view, eid)


func inspect_battle(eid: int, squad: int) -> Dictionary:
	return _s.inspect_battle(view, eid, squad)


## Full details of one of the viewer's overworld squads (army window,
## sw-iqz6.2); {} for a squad of an army it may not see in full.
func inspect_army_squad(squad: int) -> Dictionary:
	return _s.inspect_army_squad(view, squad)


## What opponent `p` is shown of this player's OWN squad `squad` (E2Q12);
## {} for a squad that is not the player's.
func inspect_own_as(p: int, eid: int, squad: int) -> Dictionary:
	var own := false
	for sq: Dictionary in observe_battle(eid).get("squads", []):
		if int(sq["id"]) == squad:
			own = int(sq.get("player", -1)) == player
			break
	return _s.inspect_battle(p, eid, squad) if own else {}


func inspect_plot(plot: int, moment: Dictionary = {}) -> Dictionary:
	return _s.inspect_plot(view, plot, moment)


func inspect_feature(fid: int) -> Dictionary:
	return _s.inspect_feature(view, fid)


func battle_summary(eid: int) -> Dictionary:
	return _s.battle_summary(player, eid)


func battle_relation(eid: int, a: int, other: int) -> Array:
	return _s.battle_relation(view, eid, a, other)


func playback() -> Dictionary:
	return _s.playback(view)


## A battle as it stood at playback frame `frame` (observe_battle's form).
func playback_moment(eid: int, frame: int) -> Dictionary:
	return _s.playback_moment(view, eid, frame)


func playback_inspect(eid: int, frame: int, squad: int) -> Dictionary:
	return _s.playback_inspect(view, eid, frame, squad)


func playback_relation(eid: int, frame: int, a: int, b: int) -> Array:
	return _s.playback_relation(view, eid, frame, a, b)


func reaction_opportunities() -> Array:
	return _s.reaction_opportunities(player)


func telegraphs(eid: int) -> Array:
	return _s.telegraphs(player, eid)


func reserves(eid: int) -> Array:
	return _s.reserves(player, eid)


func arrival(eid: int) -> Dictionary:
	return _s.arrival(player, eid)


func reach(cid: int) -> Dictionary:
	return _s.reach(player, cid)


func activity_offers(cid: int) -> Array:
	return _s.activity_offers(player, cid)


func path(cid: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	return _s.path(player, cid, to, via)


func route_takes(cid: int, route: PackedInt64Array) -> Dictionary:
	return _s.route_takes(player, cid, route)


func convoy_reach(did: int) -> Dictionary:
	return _s.convoy_reach(player, did)


func convoy_path(did: int, to: int, via: PackedInt64Array = PackedInt64Array()) -> PackedInt64Array:
	return _s.convoy_path(player, did, to, via)


func forecast_battle(eid: int, orders: Array) -> Dictionary:
	return _s.forecast_battle(player, eid, orders)


func forecast_job(eid: int, orders: Array) -> Callable:
	return _s.forecast_job(player, eid, orders)


## The movement cost of each plot as the player knows it (fog: the last
## seen terrain).
func known_costs() -> PackedInt64Array:
	return OverworldVision.known_costs(_s.state, view)


## The cost of entering a plot the player has seen a move into (playback).
func move_cost(plot: int) -> int:
	return _s.state.move_cost(plot)


func dialogue_view(id: String) -> Dictionary:
	return _s.dialogue_view(id)


## Where a dialogue stands: "" (not begun), a node ID, or Dialogue.END.
func dialogue_state(id: String) -> String:
	return String(_s.state.dialogues.get(id, ""))


# --- the player's own units and the public map -------------------------------------

## The player's own living commander: {"id", "plot"}; {} for anyone else's.
func own_commander(cid: int) -> Dictionary:
	var c := _s.state.commanders
	if cid < 0 or not c.is_alive(cid) or c.get_value(cid, &"player") != player:
		return {}
	return {"id": cid, "plot": int(c.get_value(cid, &"plot"))}


## The player's own convoy (detachment): {"id", "plot"}; {} for anyone else's.
func own_detachment(did: int) -> Dictionary:
	var d := _s.state.detachments
	var row := d.row_of(did) if did >= 0 else -1
	if row < 0 or d.player[row] != player:
		return {}
	return {"id": did, "plot": int(d.get_value(did, &"plot"))}


## A map site (feature): {"id", "plot", "name"}, or {} when there is none.
## Sites are on the public map.
func feature(fid: int) -> Dictionary:
	var f := _s.state.features
	var row := f.row_of(fid) if fid >= 0 else -1
	if row < 0:
		return {}
	return {"id": fid, "plot": int(f.plot[row]), "name": String(_s.rules.hf_names[f.tmpl[row]])}


# --- battles ------------------------------------------------------------------------

## Whether battle `eid` is running and the player may see it: fights in it,
## has squads arriving in it (they place before Reveal), or watches as no
## one player.
func has_battle(eid: int) -> bool:
	var b: OverworldBattle = _s.battles.get(eid)
	if b == null:
		return false
	return not view.is_player() or b.state.players.has(player) or not _s.arrival(player, eid).is_empty()


## The running battles the player may see, in engagement order.
func battle_ids() -> PackedInt64Array:
	var out := PackedInt64Array()
	var ids: Array = _s.battles.keys()
	ids.sort()
	for eid: int in ids:
		if has_battle(eid):
			out.append(eid)
	return out


## A battle's rules with the ground as the player knows it, or null.
func battle_rules(eid: int) -> BattleRules:
	if not has_battle(eid):
		return null
	return KnownGround.rules((_s.battles[eid] as OverworldBattle).state, player)


# --- commands (the player filled in; each returns why not, or "") -----------------

func set_route(cid: int, plots: PackedInt64Array) -> String:
	return _s.set_route(player, cid, plots)


func set_convoy_route(did: int, plots: PackedInt64Array) -> String:
	return _s.set_convoy_route(player, did, plots)


func set_supply_line(fid: int, plot: int, commander: int = -1) -> String:
	return _s.set_supply_line(player, fid, plot, commander)


func set_output(fid: int, option: int) -> String:
	return _s.set_output(player, fid, option)


func rally(did: int, plot: int, commander: int = -1) -> String:
	return _s.rally(player, did, plot, commander)


func set_owner_action(fid: int, action: String, option: String = "") -> String:
	return _s.set_owner_action(player, fid, action, option)


func cancel_owner_buy(fid: int, index: int) -> String:
	return _s.cancel_owner_buy(player, fid, index)


func set_activity(cid: int, activity: String, option: String = "") -> String:
	return _s.set_activity(player, cid, activity, option)


func set_battleforce(cid: int, preset: String, squads: PackedInt64Array = PackedInt64Array(), lead: bool = true) -> String:
	return _s.set_battleforce(player, cid, preset, squads, lead)


func transfer_squad(squad: int, to_commander: int) -> String:
	return _s.transfer_squad(player, squad, to_commander)


func reinforce(cid: int, squad: int, place: Dictionary = {}) -> String:
	return _s.reinforce(player, cid, squad, place)


func submit_battle_orders(eid: int, orders: Array) -> PackedStringArray:
	return _s.submit_battle_orders(player, eid, orders)


func submit_battle_deployment(eid: int, placements: Array) -> PackedStringArray:
	return _s.submit_battle_deployment(player, eid, placements)


func submit_arrival(eid: int, placements: Array) -> PackedStringArray:
	return _s.submit_arrival(player, eid, placements)


func submit_reaction(eid: int, squad: int, reaction: String, trigger: int) -> String:
	return _s.submit_reaction(player, eid, squad, reaction, trigger)


func dialogue_begin(id: String) -> String:
	return _s.dialogue_begin(player, id)


func dialogue_pick(id: String, choice: int) -> String:
	return _s.dialogue_pick(player, id, choice)
