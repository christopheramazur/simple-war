extends SceneTree
## Temporary probe (sw-vs1x, follow-up to sw-d682): why does guard battle
## eid 30064771072 of the stranded soak (seed 2) get no utility orders?
## Plays seed 2 of skirmish_great_cross to turn 64 with profile_utility on
## every seat (as stranded_soak.gd does), and from turn 55 prints per overworld
## turn for the target battle and player 3: whether it is still in s.battles,
## its battle turn and deploying flag, the observation size and turn, the
## traced decisions for it this turn, the controller's fault, its per-
## engagement battle process types, and the result of one manual
## battle_orders call. The think-time limit is left on (the sw-d682 setting) so
## the fault shows; flip enforce_think_limit off to see the healthy run. Run with
## `hx godot run res://src/tools/soak_probe_vs1x.gd --timeout 1800 --tail 300`.

const MAP := "skirmish_great_cross"
const PROFILE := "profile_utility"
const TURNS := 64
const TARGET_EID := 30064771072
const TARGET_P := 3
const FROM_TURN := 55


func _initialize() -> void:
	UtilityBattle.tracing = true
	var s := MatchDriver.play_session(MAP, 2)
	if s == null:
		print("probe: no session (%s)" % OverworldSession.last_error)
		quit(1)
		return
	var controllers := MatchDriver.opponents(s, 0, PROFILE, 2)
	# The sw-d682 soak ran with the think-time limit ON (sw-5f5u turned it off the
	# day after sw-d682 was filed); this variant leaves it on to see the fault.
	var pc: ProfileController = controllers[TARGET_P]
	var seen := false
	var last_fault := {}
	for turn in range(TURNS):
		HeadlessOverworld.play(s, controllers, turn + 1)
		var t := turn + 1
		for p: int in controllers:
			var c: ProfileController = controllers[p]
			if c.fault != String(last_fault.get(p, "")):
				last_fault[p] = c.fault
				print("probe turn=%d player=%d fault=%s fault_turn=%d" % [t, p, c.fault, c.fault_turn])
		for e: SimEvent in s.last_events:
			if int(e.data.get("engagement", -1)) != TARGET_EID:
				continue
			if e.type == &"battle_started":
				seen = true
				print("probe turn=%d battle_started eid=%d plot=%s" % [t, TARGET_EID, str(e.data.get("plot"))])
			elif e.type == &"battle_resolved":
				print("probe turn=%d battle_resolved eid=%d winner=%s reason=%s" % [
					t, TARGET_EID, str(e.data.get("winner")), str(e.data.get("reason"))])
		if t < FROM_TURN or not seen:
			UtilityBattle.take_trace()
			continue
		var trace_lines := 0
		for item: Array in UtilityBattle.take_trace():
			if int(item[0]) == TARGET_EID:
				trace_lines += 1
		if not s.battles.has(TARGET_EID):
			print("probe turn=%d eid=%d NOT in s.battles fault=%s" % [t, TARGET_EID, pc.fault])
			continue
		var b: OverworldBattle = s.battles[TARGET_EID]
		var bo := s.observe_battle(TARGET_P, TARGET_EID)
		var own := 0
		for q: Dictionary in bo.get("squads", []):
			if int(q.get("player", -1)) == TARGET_P and not bool(q.get("destroyed", false)):
				own += 1
		var manual: Array = pc.battle_orders(bo)
		print("probe turn=%d eid=%d battle_turn=%d deploying=%s players=%s ob_empty=%d ob_turn=%d own=%d trace=%d fault=%s fault_turn=%d attention=%d orders_keys=%s manual_orders=%d" % [
			t, TARGET_EID, b.state.turn, b.state.deploying, str(b.state.players),
			1 if bo.is_empty() else 0, int(bo.get("turn", -1)), own, trace_lines,
			pc.fault, pc.fault_turn, pc.attention, str(b.orders.keys()), manual.size()])
		if t == FROM_TURN:  # once per run: the controller's processes and profile
			print("probe controller player=%d battle_section=%s fault=%s" % [
				TARGET_P, JSON.stringify(pc._battle_section), pc.fault])
			for k: int in pc._battles:
				var proc: Object = pc._battles[k]
				var script_name := "none"
				if proc != null and proc.get_script() != null:
					script_name = String(proc.get_script().get_global_name())
				print("probe controller proc turn=%d key=%d class=%s script=%s utility=%d" % [
					t, k, script_name if script_name != "none" else (proc.get_class() if proc != null else "null"),
					script_name, 1 if ProfileController._utility(proc) != null else 0])
	for p: int in controllers:
		var c: ProfileController = controllers[p]
		print("probe end player=%d fault=%s fault_turn=%d max_think_ms=%.1f" % [
			p, c.fault, c.fault_turn, c.max_think_us / 1000.0])
	print("probe done: seed 2 resolved %d turns" % s.turns_resolved())
	quit(0)