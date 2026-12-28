extends SceneTree
## Stranded-detachment soak (sw-c5p9, the sw-f7ud repro): every player on
## skirmish_great_cross is a profile_utility AI, played for 80 overworld turns
## per seed with HeadlessOverworld at full speed. At the end it counts the
## detachments left standing without a job:
##   - halted: a caravan that stopped short (no destination, not a garrison),
##     not engaged, still holding squads. These are the stranded garrisons
##     sw-c5p9 item (1) describes.
##   - garrisons: detachments in the garrison band still holding squads.
##   - commanders_alive: per player, how many commanders remain.
## It also plays one turn at a time and tallies the convoy events by reason
## (convoy_halted reasons, convoy_delivered), so a change in the halted count
## can be traced to the halts that moved. It counts the guard battles (sw-rji8):
## won (a player took the hex) and lost, with the reason of each (annihilation
## or turn_limit, the guard holding the hex to the end). It also marks a convoy as retargeted
## when its destination commander changes while it still holds squads (the
## army_full and commander_lost retargets), and counts how many commander_lost
## halts were of convoys that had been retargeted.
## sw-yqd6: for every guard battle it prints the attacker squads and Value fielded
## after the battleforce cap, the guard Value and the cap, read when the battle
## starts (the state the turn built), with its outcome; then totals by outcome.
## Run with
## `hx godot run res://src/tools/stranded_soak.gd`.

const MAP := "skirmish_great_cross"
const PROFILE := "profile_utility"
const TURNS := 80
const SEEDS := [1, 2]


func _initialize() -> void:
	var halted_total := 0
	var reasons_total := {}
	var retargets_total := 0
	var guard_won_total := 0
	var guard_held_total := 0
	var hold_gates_total := {}
	var fielded_totals := {}  # sw-yqd6: outcome -> {n, att, guard, ge2x} over every guard battle
	UtilityBattle.tracing = true  # sw-d682: each attacker squad's decision, per turn
	for seed_value: int in SEEDS:
		var s := MatchDriver.play_session(MAP, seed_value)
		if s == null:
			print("stranded_soak: no session (%s)" % OverworldSession.last_error)
			quit(1)
			return
		var controllers := MatchDriver.opponents(s, 0, PROFILE, seed_value)
		# sw-5f5u: the think-time limit reads the wall clock, so on a busy machine it
		# forfeited different AIs at different turns and the same seed gave different
		# tallies. The soak runs with it off; the fault lines below stay empty.
		for p: int in controllers:
			(controllers[p] as ProfileController).enforce_think_limit = false
		var reasons := {}
		var last_reason := {}
		var delivered := 0
		var retargeted := {}
		var retargets := 0
		var lost_retargeted := 0
		var guard_battle := {}
		var guard_won := 0
		var guard_held := 0
		var guard_reasons := {}
		var guard_logs := {}
		var decisions := {}  # sw-d682: engagement -> the decision dictionaries of its squads
		var hold_gates := {}  # sw-d682: attacker holds in lost turn-limit battles, by gate
		var fielded := {}  # sw-yqd6: guard engagement -> what each side fielded when it started
		for turn in range(TURNS):
			var before := _dests(s)
			HeadlessOverworld.play(s, controllers, turn + 1)
			# The decisions made this turn come before the state lines of the same turn.
			for item: Array in UtilityBattle.take_trace():
				var deid := int(item[0])
				var dec: Dictionary = item[1]
				var dl: Array = decisions.get(deid, [])
				dl.append(dec)
				decisions[deid] = dl
				var dlines: Array = guard_logs.get(deid, [])
				dlines.append(_decision_line(dec))
				guard_logs[deid] = dlines
			_log_guard_turns(s, guard_battle, guard_logs, turn + 1)
			var after := _dests(s)
			for did: int in before:
				if after.has(did) and int(after[did]) != int(before[did]):
					retargeted[did] = true
					retargets += 1
			for e: SimEvent in s.last_events:
				# Guard battles (sw-rji8): a battle whose engagement has the
				# GUARD kind; won = a player took the hex, else the guard held.
				if e.type == &"battle_started":
					var beid := int(e.data.get("engagement", -1))
					var kinds := int(s.state.engagements.get_value(beid, &"kinds"))
					guard_battle[beid] = kinds if (kinds & OverworldEngagements.GUARD) != 0 else -1
					if int(guard_battle[beid]) >= 0:
						fielded[beid] = _fielded(s, beid, int(e.data.get("plot", -1)), turn + 1)
				elif e.type == &"battle_resolved" and int(guard_battle.get(int(e.data.get("engagement", -1)), -1)) >= 0:
					var won := int(e.data.get("winner", 0)) > 0
					if won:
						guard_won += 1
					else:
						guard_held += 1
					var reason := str(e.data.get("reason", "?"))
					if reason == "turn_limit" and not won:  # sw-d682: lost battles only, as the bead asks
						# The guard held to the end: print what each side did, turn by turn.
						for line: String in guard_logs.get(int(e.data.get("engagement", -1)), []):
							print("stranded_soak seed=%d %s" % [seed_value, line])
						# The attacker's holds, by the gate or score that made each (sw-d682).
						for dec: Dictionary in decisions.get(int(e.data.get("engagement", -1)), []):
							if int(dec["p"]) != UtilityBattle.NEUTRAL and String(dec["final"]) == "hold":
								var gk := "%s/%s" % ["leader" if bool(dec["leader"]) else "follower", String(dec["why"])]
								hold_gates[gk] = int(hold_gates.get(gk, 0)) + 1
					var key := "%s/%s/k%d" % ["won" if won else "lost", reason, int(guard_battle[int(e.data.get("engagement", -1))])]
					guard_reasons[key] = int(guard_reasons.get(key, 0)) + 1
					var feid := int(e.data.get("engagement", -1))
					if fielded.has(feid):
						var fl: Dictionary = fielded[feid]
						print("stranded_soak seed=%d fielded %s outcome=%s reason=%s" % [seed_value, _fielded_text(fl), "won" if won else "lost", reason])
						_tally_fielded(fielded_totals, "won" if won else "lost", fl)
						fielded.erase(feid)
				if e.type == &"convoy_halted":
					var r := str(e.data.get("reason", "?"))
					var did := int(e.data.get("detachment", -1))
					reasons[r] = int(reasons.get(r, 0)) + 1
					reasons_total[r] = int(reasons_total.get(r, 0)) + 1
					last_reason[did] = r
					if r == "commander_lost" and retargeted.has(did):
						lost_retargeted += 1
				elif e.type == &"convoy_delivered":
					delivered += 1
		for feid: int in fielded:  # sw-yqd6: guard battles still running after the last turn
			print("stranded_soak seed=%d fielded %s outcome=open" % [seed_value, _fielded_text(fielded[feid])])
		for p: int in controllers:  # sw-5f5u: a think-time forfeit (A2Q1) is wall-clock, so it shows here
			var c: ProfileController = controllers[p]
			print("stranded_soak seed=%d player=%d fault=%s fault_turn=%d max_think_ms=%.1f" % [seed_value, p, c.fault, c.fault_turn, c.max_think_us / 1000.0])
		var t := _tally(s, last_reason, retargeted)
		halted_total += int(t["halted"])
		retargets_total += retargets
		print("stranded_soak seed=%d turns=%d players=%s halted=%d halted_squads=%d garrisons=%d detachments=%d commanders_alive=%s" % [
			seed_value, s.turns_resolved(), str(s.players()), t["halted"], t["halted_squads"],
			t["garrisons"], t["detachments"], str(t["commanders_alive"])])
		print("stranded_soak seed=%d convoy_halted_by_reason=%s convoy_delivered=%d" % [seed_value, str(reasons), delivered])
		print("stranded_soak seed=%d standing_halted_by_last_reason=%s" % [seed_value, str(t["halted_by_reason"])])
		print("stranded_soak seed=%d guard_battles won=%d lost=%d" % [seed_value, guard_won, guard_held])
		print("stranded_soak seed=%d guard_battle_reasons=%s" % [seed_value, str(guard_reasons)])
		print("stranded_soak seed=%d attacker_holds_in_lost_turn_limit=%s" % [seed_value, str(hold_gates)])
		for gk: String in hold_gates:
			hold_gates_total[gk] = int(hold_gates_total.get(gk, 0)) + int(hold_gates[gk])
		guard_won_total += guard_won
		guard_held_total += guard_held
		print("stranded_soak seed=%d retargets=%d retargeted_convoys=%d commander_lost_halts_of_retargeted=%d standing_commander_lost_of_retargeted=%d" % [
			seed_value, retargets, retargeted.size(), lost_retargeted, t["lost_retargeted"]])
	print("stranded_soak convoy_halted_by_reason_total=%s" % str(reasons_total))
	print("stranded_soak retargets_total=%d" % retargets_total)
	print("stranded_soak total halted=%d" % halted_total)
	print("stranded_soak attacker_holds_total=%s" % str(hold_gates_total))
	print("stranded_soak guard_battles_total won=%d lost=%d" % [guard_won_total, guard_held_total])
	print("stranded_soak fielded_by_outcome=%s" % str(fielded_totals))  # sw-yqd6
	quit(0)


## sw-yqd6: the attacker squads and Value deployed in guard battle eid, and the
## guard Value on its plot, read right after the turn that built the battle
## (turn). finish_unopposed is the only place guards disperse, and it never
## starts a battle, so guard_at(plot) still lists the build-time guards here.
## Attacker strength is the build-time alive count, since the battle first runs
## on the next turn. The cap is the map's battleforce cap (value 0 = none).
static func _fielded(s: OverworldSession, eid: int, plot: int, turn: int) -> Dictionary:
	var st := s.state
	var r := st.rules
	var sids := OverworldBattleforce.deployed_in(st, eid)
	var value := 0
	for sid: int in sids:
		value += OverworldBattleforce.strength(st, st.squads.row_of(sid))
	var guards := st.guard_at(plot)
	var guard_value := 0
	for gname: String in guards:
		guard_value += r.sq_value[r.squad_ids.find(gname)]
	return {"eid": eid, "turn": turn, "plot": plot, "squads": sids.size(), "value": value,
		"guards": guards.size(), "guard_value": guard_value,
		"cap_squads": r.bf_cap_squads, "cap_value": r.bf_cap_value}


## One line of a guard battle's fielded snapshot, for the log.
static func _fielded_text(fl: Dictionary) -> String:
	return "eid=%d turn=%d plot=%d attackers=%d attacker_value=%d guards=%d guard_value=%d cap_squads=%d cap_value=%d" % [
		int(fl["eid"]), int(fl["turn"]), int(fl["plot"]), int(fl["squads"]), int(fl["value"]),
		int(fl["guards"]), int(fl["guard_value"]), int(fl["cap_squads"]), int(fl["cap_value"])]


## Adds one resolved guard battle to the totals of its outcome: count, attacker
## Value, guard Value, and how many had attacker Value at least twice the guard's.
static func _tally_fielded(totals: Dictionary, outcome: String, fl: Dictionary) -> void:
	var tot: Dictionary = totals.get(outcome, {"n": 0, "att": 0, "guard": 0, "ge2x": 0})
	tot["n"] = int(tot["n"]) + 1
	tot["att"] = int(tot["att"]) + int(fl["value"])
	tot["guard"] = int(tot["guard"]) + int(fl["guard_value"])
	if int(fl["value"]) >= 2 * int(fl["guard_value"]):
		tot["ge2x"] = int(tot["ge2x"]) + 1
	totals[outcome] = tot


## One line per squad of every guard battle still running after this turn
## (sw-v6e2): the side, position in tiles, living units, HP lost, the order it
## holds, its target, and the distance to the nearest living enemy squad.
## Buffered per engagement; printed only if the battle ends on turn_limit.
static func _log_guard_turns(s: OverworldSession, guard_battle: Dictionary, logs: Dictionary, turn: int) -> void:
	for eid: int in s.battles:
		if int(guard_battle.get(eid, -1)) < 0:
			continue
		var b: OverworldBattle = s.battles[eid]
		var sq := b.state.squads
		var lines: Array = logs.get(eid, [])
		for sid: int in sq.ids():
			var row := sq.row_of(sid)
			var p := int(sq.player[row])
			var nearest := -1
			for oid: int in sq.ids():
				var orow := sq.row_of(oid)
				if orow == row or sq.alive[orow] <= 0 or (int(sq.player[orow]) == p):
					continue
				var d := Fixed.distance(sq.cx[row], sq.cy[row], sq.cx[orow], sq.cy[orow])
				if nearest < 0 or d < nearest:
					nearest = d
			lines.append("t=%d eid=%d sid=%d p=%d pos=(%.1f,%.1f) alive=%d hp_lost=%d/%d order=%s target=%d nearest_enemy=%.1f reach=%.1f%s" % [
				turn, eid, sid, p, float(sq.cx[row]) / Fixed.ONE, float(sq.cy[row]) / Fixed.ONE,
				sq.alive[row], sq.hp_lost[row], sq.hp_max[row],
				str(BattleOrders.TYPES.find_key(sq.order[row])), sq.target[row],
				float(nearest) / Fixed.ONE if nearest >= 0 else -1.0, float(sq.reach[row]) / Fixed.ONE,
				" DESTROYED" if sq.destroyed[row] != 0 else ""])
		logs[eid] = lines


## sw-d682: one line per own squad decision (see UtilityBattle._record): the
## turn, squad, side, leader and safe flags, enemies in sight, the options
## by kind (count:best score), the decision and the gate or score behind it.
static func _decision_line(d: Dictionary) -> String:
	return "ub t=%d sid=%d p=%d leader=%d safe=%d seen=%d mine=%d own=%.1f enemy=%.1f pressing=%d zone=%s enemy_opt=%s fall=%s decided=%s:%.3f why=%s final=%s:%.3f" % [
		int(d["turn"]), int(d["sid"]), int(d["p"]), int(bool(d["leader"])), int(bool(d["safe"])),
		int(d["seen"]), int(d["mine"]), float(d["own"]), float(d["enemy"]), int(bool(d["pressing"])),
		_kind_text(d["zone"]), _kind_text(d["enemy_opt"]), _kind_text(d["fall"]),
		String(d["decided"]), float(d["decided_score"]), String(d["why"]), String(d["final"]), float(d["final_score"])]


## One option kind's count and best score: "0" when there are none.
static func _kind_text(pair: Array) -> String:
	return "0" if int(pair[0]) == 0 else "%d:%.3f" % [int(pair[0]), float(pair[1])]


## Destination commander of every convoy holding squads, by detachment ID.
static func _dests(s: OverworldSession) -> Dictionary:
	var st := s.state
	var d := st.detachments
	var out := {}
	for did in d.ids():
		var row := d.row_of(did)
		if row < 0 or Detachments.squads_of(st, did).is_empty():
			continue
		var dest := int(d.dest_commander[row])
		if dest >= 0:
			out[did] = dest
	return out


## The end-of-run counts for one session.
static func _tally(s: OverworldSession, last_reason: Dictionary, retargeted: Dictionary) -> Dictionary:
	var st := s.state
	var d := st.detachments
	var out := {"detachments": 0, "garrisons": 0, "halted": 0, "halted_squads": 0, "commanders_alive": {},
		"halted_by_reason": {}, "lost_retargeted": 0}
	for did in d.ids():
		var row := d.row_of(did)
		var squads := Detachments.squads_of(st, did).size()
		if squads == 0:
			continue
		out["detachments"] = int(out["detachments"]) + 1
		if OverworldStats.is_garrison(st, row):
			out["garrisons"] = int(out["garrisons"]) + 1
		elif d.engagement[row] < 0 and not Convoys.is_convoy(st, row):
			out["halted"] = int(out["halted"]) + 1
			out["halted_squads"] = int(out["halted_squads"]) + squads
			var hr := str(last_reason.get(did, "none"))
			var by: Dictionary = out["halted_by_reason"]
			by[hr] = int(by.get(hr, 0)) + 1
			if hr == "commander_lost" and retargeted.has(did):
				out["lost_retargeted"] = int(out["lost_retargeted"]) + 1
	var alive: Dictionary = out["commanders_alive"]
	for cid in st.commanders.ids():
		if st.commanders.is_alive(cid):
			var p := int(st.commanders.player[st.commanders.row_of(cid)])
			alive[p] = int(alive.get(p, 0)) + 1
	return out
