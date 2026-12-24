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
## can be traced to the halts that moved.
## Run with
## `hx godot run res://src/tools/stranded_soak.gd`.

const MAP := "skirmish_great_cross"
const PROFILE := "profile_utility"
const TURNS := 80
const SEEDS := [1, 2]


func _initialize() -> void:
	var halted_total := 0
	var reasons_total := {}
	for seed_value: int in SEEDS:
		var s := MatchDriver.play_session(MAP, seed_value)
		if s == null:
			print("stranded_soak: no session (%s)" % OverworldSession.last_error)
			quit(1)
			return
		var controllers := MatchDriver.opponents(s, 0, PROFILE, seed_value)
		var reasons := {}
		var last_reason := {}
		var delivered := 0
		for turn in range(TURNS):
			HeadlessOverworld.play(s, controllers, turn + 1)
			for e: SimEvent in s.last_events:
				if e.type == &"convoy_halted":
					var r := str(e.data.get("reason", "?"))
					reasons[r] = int(reasons.get(r, 0)) + 1
					reasons_total[r] = int(reasons_total.get(r, 0)) + 1
					last_reason[int(e.data.get("detachment", -1))] = r
				elif e.type == &"convoy_delivered":
					delivered += 1
		var t := _tally(s, last_reason)
		halted_total += int(t["halted"])
		print("stranded_soak seed=%d turns=%d players=%s halted=%d halted_squads=%d garrisons=%d detachments=%d commanders_alive=%s" % [
			seed_value, s.turns_resolved(), str(s.players()), t["halted"], t["halted_squads"],
			t["garrisons"], t["detachments"], str(t["commanders_alive"])])
		print("stranded_soak seed=%d convoy_halted_by_reason=%s convoy_delivered=%d" % [seed_value, str(reasons), delivered])
		print("stranded_soak seed=%d standing_halted_by_last_reason=%s" % [seed_value, str(t["halted_by_reason"])])
	print("stranded_soak convoy_halted_by_reason_total=%s" % str(reasons_total))
	print("stranded_soak total halted=%d" % halted_total)
	quit(0)


## The end-of-run counts for one session.
static func _tally(s: OverworldSession, last_reason: Dictionary) -> Dictionary:
	var st := s.state
	var d := st.detachments
	var out := {"detachments": 0, "garrisons": 0, "halted": 0, "halted_squads": 0, "commanders_alive": {}, "halted_by_reason": {}}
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
	var alive: Dictionary = out["commanders_alive"]
	for cid in st.commanders.ids():
		if st.commanders.is_alive(cid):
			var p := int(st.commanders.player[st.commanders.row_of(cid)])
			alive[p] = int(alive.get(p, 0)) + 1
	return out
