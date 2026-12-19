class_name CaptureSim
extends BattleSim
## The capture runner's recorder (sw-tho3.9, U1 B9): a BattleSim that keeps
## every turn it executes as an OverworldSession.record_turn record (the
## format ContextView.show_playback draws), per battle, and takes truth at
## the frames asked for. Whatever drives the battle (a BattleSession, a
## WorkshopRun, an OverworldSession's battles) runs on it unchanged: the
## driver's own tick hook still runs first, every tick.
##
## Read-only: recording and truth only read the state, so the state hash is
## the same as on a plain BattleSim (tested).
##
## Frame k of a turn is the state after k ticks of it, before the turn
## resolves (frame 0 its start, orders applied), as in playback.

## Battle (BattleState.id) -> Array of record_turn records, in turn order.
## Each also has "first_tick" (the state's tick at the turn's start).
var turns: Dictionary = {}
## Battle -> {Vector2i(turn index, frame): true}: where to take truth.
var want: Dictionary = {}
## The perspectives to take truth for (a player not in the battle is
## skipped).
var views: Array[Perspective] = [Perspective.omniscient()]
## Also take WorkshopDebug frames (the control render's overlay), one per
## view: a player's overlay shows only what that player sees (sw-tho3.20).
var debug: bool = false
## Battle -> {Vector2i(turn index, frame): {"probe": {view key: BattleProbe
## snapshot}, "obs": {view key: BattleProjection.observe}, "debug":
## {view key: WorkshopDebug frame as that view sees it} (when debug)}}.
var truth: Dictionary = {}

var _inside: bool = false
var _routes: BattleRoute
var _bid: int = 0
var _ti: int = 0
var _k: int = 0


func execute_turn(state: BattleState) -> void:
	if _inside:  # record_turn runs the turn on this sim: the real Execute
		super(state)
		return
	_inside = true
	var list: Array = turns.get(state.id, [])
	_bid = state.id
	_ti = list.size()
	_k = 0
	var first := state.tick
	var ticks := state.rules.ticks_per_turn
	_take(state, 0)
	var outer := tick_hook
	tick_hook = func(st: BattleState) -> void:
		if outer.is_valid():
			outer.call(st)
		_k += 1
		if _k <= ticks:
			_take(st, _k)
	var rec := OverworldSession.record_turn(self, state)
	tick_hook = outer
	rec["first_tick"] = first
	list.append(rec)
	turns[state.id] = list
	_inside = false


func _take(st: BattleState, frame: int) -> void:
	var key := Vector2i(_ti, frame)
	if not (want.get(_bid, {}) as Dictionary).has(key):
		return
	var probes := {}
	var obs := {}
	var shown: Array[Perspective] = []
	for v in views:
		if v.is_player() and not st.players.has(v.player):
			continue
		shown.append(v)
		probes[v.key()] = BattleProbe.snapshot(st, v)
		obs[v.key()] = BattleProjection.observe(st, v)
	var entry := {"probe": probes, "obs": obs}
	if debug:
		if _routes == null:
			_routes = BattleRoute.new()
		var dbg := {}
		for v in shown:
			dbg[v.key()] = WorkshopDebug.capture(st, _routes, v)
		entry["debug"] = dbg
	var per: Dictionary = truth.get(_bid, {})
	per[key] = entry
	truth[_bid] = per
