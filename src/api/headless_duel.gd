class_name HeadlessDuel
extends RefCounted
## Plays a battle to the end through the Game API with one controller per
## player, at full speed and without presentation (R6Q24, R7Q14).
## A controller is any object with `orders(observation) -> Array` and
## `reactions(opportunities) -> Array` of {"squad","reaction","trigger"}.

## Plays until the battle ends or `max_turns` pass, or (stop_turn >= 0)
## until planning for turn stop_turn begins. Returns the session.
static func play(session: BattleSession, controllers: Dictionary, max_turns: int = 50, stop_turn: int = -1) -> BattleSession:
	for p in session.players():
		if controllers[p].has_method("set_battle_rules"):
			controllers[p].set_battle_rules(session.state.rules)
	var guard := 0
	while not session.is_over() and guard < max_turns * 4:
		guard += 1
		if session.state.previewing:
			# An arena team preview (sw-l1su.36): every seat readies, so each
			# side's default pick applies and Turn 1 starts.
			for p in session.players():
				session.ready(p)
			continue
		match session.clock.phase:
			PulseClock.Phase.PLANNING:
				if stop_turn >= 0 and session.state.turn + 1 >= stop_turn:
					break
				for p in session.players():
					if controllers[p].has_method("deploy") and session.state.deploying:
						var placements: Array = controllers[p].deploy(session.observe(p))
						if not placements.is_empty():  # none: the automatic places (no log entry)
							session.submit_deployment(p, placements)
				for p in session.players():
					session.submit_orders(p, controllers[p].orders(session.observe(p)))
				for p in session.players():
					session.ready(p)
			PulseClock.Phase.REACTION:
				for p in session.players():
					for re: Dictionary in controllers[p].reactions(session.reaction_opportunities(p)):
						session.submit_reaction(p, re["squad"], re["reaction"], re["trigger"])
				for p in session.players():
					session.ready(p)
			PulseClock.Phase.INTERMISSION:
				for p in session.players():
					session.ready(p)
			_:
				break
	return session
