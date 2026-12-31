class_name BattleDriver
extends RefCounted
## Plays one BattleSession for a human seat (sw-4upn.9): the other seats are
## ProfileControllers, and end_turn runs the battle on to the human's next
## decision. The battle screen run standalone (F6) uses it the way the war
## room uses MatchDriver; it hands the screen only the session's public API.

var human: int = 1
var _s: BattleSession
var _ai: Dictionary = {}


## A fresh battle of `scenario` from the core package (null if it fails;
## BattleSession.last_error says why).
static func start(scenario: String, seed_value: int, human_seat: int) -> BattleDriver:
	var l := WorkshopRun.loader_for("core")
	var s := BattleSession.create(l.templates, l.data_hash, scenario, seed_value)
	if s == null:
		return null
	var d := BattleDriver.new()
	d._s = s
	d.human = human_seat
	for p: int in s.players():
		if p != human_seat:
			var c := ProfileController.new(p, {}, seed_value)
			d._ai[p] = c
	return d


## The session (its public Game API) for the human's seat.
func battle_session() -> BattleSession:
	return _s


## The human is done with this window: the AI seats order (deploying first
## on turn 1) and react, every seat readies, and the battle runs until the
## next turn's Planning, a reaction window with an opportunity of the
## human's, or the end.
func end_turn() -> void:
	var start_turn := _s.state.turn
	var guard := 0
	while not _s.is_over() and guard < 8:
		guard += 1
		match _s.clock.phase:
			PulseClock.Phase.PLANNING:
				for p: int in _ai:
					var c: ProfileController = _ai[p]
					c.set_battle_rules(_s.known_rules(p))
					if _s.state.deploying and c.has_method("deploy"):
						var placements: Array = c.call("deploy", _s.observe(p))
						if not placements.is_empty():
							_s.submit_deployment(p, placements)
					_s.submit_orders(p, c.orders(_s.observe(p)))
			PulseClock.Phase.REACTION:
				for p: int in _ai:
					for re: Dictionary in (_ai[p] as ProfileController).reactions(_s.reaction_opportunities(p)):
						_s.submit_reaction(p, re["squad"], re["reaction"], re["trigger"])
			PulseClock.Phase.INTERMISSION:
				pass
			_:
				break
		for p: int in _s.players():
			_s.ready(p)
		if _s.clock.phase == PulseClock.Phase.REACTION and not _s.reaction_opportunities(human).is_empty():
			break
		if _s.clock.phase == PulseClock.Phase.PLANNING and _s.state.turn != start_turn:
			break
