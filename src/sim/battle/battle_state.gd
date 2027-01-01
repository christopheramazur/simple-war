class_name BattleState
extends SimContext
## One battle: tables, compiled rules, zones, scores and the pressure ledger.
## GDD 02 §2.4-2.5, 04 §4.2.

var rules: BattleRules
var units: BattleUnits
var squads: BattleSquads
var effects: BattleEffects
var abilities: BattleAbilities
## Turns resolved so far.
var turn: int = 0
## True from the build of a battle whose scenario deployment is open until
## Reveal applies the placements (BattleDeploy). While set, players see no
## enemy squad. Saved, and hashed only while set (so a battle with no
## deployment step hashes as before).
var deploying: bool = false
## True from the build of a battle with team sheets until its preview ends
## (ArenaPreview, sw-l1su.11): Turn 1 has not started. Saved, and hashed only
## while set.
var previewing: bool = false
## Creature Arena moves revealed on first use (ArenaPreview.reveal_move): squad
## ID -> PackedStringArray of move IDs, in the order used. Hashed and saved only
## when non-empty.
var revealed_moves: Dictionary = {}
## Squad IDs a scenario placed locked (sw-tdz): BattleDeploy refuses their
## placements. Set when the battle is built from the rules, so it is not
## saved (a save rebuilds the battle first).
var pinned: Dictionary = {}
## Player IDs in this battle, ascending.
var players: PackedInt64Array = PackedInt64Array()
## Zone runtime (index = rules zone index). owner 0 = nobody.
var zone_owner: PackedInt64Array = PackedInt64Array()
var zone_amount: PackedInt64Array = PackedInt64Array()
## 1 = locked (scripted objectives): no influence, no score.
var zone_locked: PackedByteArray = PackedByteArray()
## Scripted reveals (trigger reveal_area): [player, x, y, radius, expires_turn]
## in fixed point; expires_turn -1 = permanent. Squads inside count as seen by
## the player while the reveal lasts (VisionSystem).
var reveals: Array = []
## Trigger variables and fire counts (Triggers).
var vars: Dictionary = {}
## Player-configured auto-off rules (R8Q2): player -> {ability id -> {"turns":
## int, 0 = none; "band": int index into DataSchema.BANDS, -1 = none}}. Match
## inputs: hashed and saved. The data band stays the fallback default.
var auto_off_rules: Dictionary = {}
var fired: Dictionary = {}
## player -> Victory Points from zones (Influence score).
var influence: Dictionary = {}
## player -> enemy Value destroyed (Value score).
var value_score: Dictionary = {}
## "squad_id|pool|source" -> net fixed points (R6Q3). Read by analytics and
## Legend consequence selection.
var ledger: Dictionary = {}
## Registry pools past the five SIMPL columns (sw-l1su.3, arena 02 G-4,
## G-5): owner key ("s<squad id>" or "p<player>", Pools.owner_key) ->
## PackedInt64Array of the values then the capacities, one each per registry
## pool (BattleRules.pool_ids); only kept pools are written. Hashed and saved
## only when non-empty, so a battle without registry pools hashes as before,
## and an older save restores it empty. Pools owns every write.
var pool_store: Dictionary = {}
## Judged engagement bands (sw-l1su.59): squad id -> PackedInt64Array
## [min, max] (fixed metres, -1 = none) from the squad's current order,
## overriding its behaviour's keep_distance. BattleOrders owns every write;
## hashed and saved only when non-empty, so battles without them hash as
## before.
var order_keep: Dictionary = {}
## Pending casts (approach-then-cast, sw-l1su.100): squad id ->
## PackedInt64Array [ability index, target squad id (-1 none), x, y (fixed)]
## for an ordered ability use flagged "approach" that was out of range when
## given; Abilities.tick_pending fires it the first tick it is in range.
## BattleOrders and Abilities own every write; hashed and saved only when
## non-empty, so battles without them hash as before.
var pending_casts: Dictionary = {}
## Wards (sw-l1su.80, the ward effect op): instance ID -> the weight it can
## still absorb, set the first time a shot strikes it. ProjectileSystem owns
## every write; hashed and saved only when non-empty.
var ward_hp: Dictionary = {}
## A creature's fired moves (sw-mg7p, ArenaMoveFire owns every write): squad ID
## -> ArenaMoveFire.STRIDE ints per fire move (the tick it may fire again, the
## points spent). Hashed and saved only when non-empty.
var move_state: Dictionary = {}
## Conditional orders (sw-l1su.83, ArenaTriggers): squad ID -> its order's
## triggers, ArenaTriggers.TRIGGER_STRIDE ints each. BattleOrders sets them
## with the order, ArenaTriggers spends them; hashed and saved only when
## non-empty.
var order_when: Dictionary = {}
## Orders waiting behind the current one (OrderChain): squad ID -> orders
## ({type, x, y, ...} raw fixed), next first. BattleOrders and OrderChain own
## every write; hashed and saved only when non-empty.
var order_queue: Dictionary = {}
## The corners a squad's anchor walked, nearest first (momentum model): squad ID
## -> PackedInt64Array [x, y, ...] fixed, as far back as the squad can stretch.
## SquadLayout owns every write; hashed and saved only when non-empty.
var trails: Dictionary = {}
## Unit ID -> where the other parts of its body are (UnitBodies); only units of
## several parts are in it.
var bodies: Dictionary = {}
## Simulated projectiles (ProjectileSystem, sw-l1su.65; ruleset
## fire.resolution "projectile"): the shots in flight, SHOTS_STRIDE ints
## each (see ProjectileSystem); each unit's next point in its spread pattern
## (unit ID -> n); and every living unit's position at the end of the last
## tick (unit ID -> [x, y] fixed), for leading moving targets. All empty
## under the accumulator, so those battles save and hash as before.
var shots: PackedInt64Array = PackedInt64Array()
## Each handler's deploy arc radius (player -> fixed metres; sw-l1su.68),
## from its command grade (BattleSwitch.set_command). Empty: the format's.
var deploy_arc: Dictionary = {}
## The battle field record (ArenaField, sw-l1su.23): weather index, its last
## turn, schedule step and a queued change. ArenaField owns every write
## (replacing the dictionary, never writing in place); hashed and saved only
## when non-empty, so battles without weather hash as before.
var field: Dictionary = {}
var aim_n: Dictionary = {}
var prev_pos: Dictionary = {}
## Friends each squad can't see (FireLanes.look, lane discipline): squad ID ->
## {friend squad ID: what it remembers}. FireLanes owns every write (replacing
## the dictionary); hashed and saved only when non-empty.
var lanes_unseen: Dictionary = {}
## Where the units stand as this tick's fire pass begins (derived, never saved).
var _near := UnitGrid.new()
var _near_tick: int = -1
## Runtime terrain overlay (sw-l1su.5, arena 05 R1.2-R1.5): cell index ->
## [group, feature, under, hp, expire_tick]. One record per cell. The base
## map (BattleRules.terrain as compiled) is never saved; the effective grid
## is that map with these records applied, and is derived, not saved.
var terrain_overlay: Dictionary = {}
## Bumped by every terrain change (R1.5). Hashed and saved while nonzero, so a
## battle that never changes terrain hashes as before.
var terrain_epoch: int = 0
## The terrain epoch at which every squad's route leg was last checked
## against the terrain (movement pass). Legs are stale while it differs from
## terrain_epoch. Hashed and saved with the epoch.
var legs_epoch: int = 0
## What each player knows of the field (GDD 02 §2.16 Fog of war), null in a
## battle without fog. Saved and hashed.
var fog: BattleFog = null
## Empty while running; set once the battle ends.
var result: Dictionary = {}
## Hits queued this tick for HealthSystem (Health.STRIDE ints each). Filled by
## combat and drained in the same phase, so it is empty at every tick
## boundary: never hashed or saved.
var damage_queue: PackedInt64Array = PackedInt64Array()
## Derived caches rebuilt by EffectSystem at the start of every tick (never
## hashed or saved): squad ID / unit ID -> {stat: Array[StatModifier]},
## stat -> {squad ID: {unit ID (-1 for squad scope): true}} of restoring
## modifiers, and hook events listened to.
var squad_mods: Dictionary = {}
var unit_mods: Dictionary = {}
var mod_restores: Dictionary = {}
## stat -> true for every stat an active modifier touches (squad or unit, or a
## restore): lets Stats reads of any other stat return their base at once.
## Written only with the modifier lists above (EffectSystem does both); a test
## that writes those lists by hand must write this too.
var mod_stats: Dictionary = {}
var fx_listening: Dictionary = {}
## Locks held this tick (sw-l1su.22): squad ID -> bits (1 << DataSchema.LOCKS
## index), from the "lock" effects of active instances. Derived like the
## modifier lists (EffectSystem._rebuild), never hashed or saved.
var locks: Dictionary = {}
## Whether last tick had modifiers (maxima must return to base when they end).
var fx_had_mods: bool = false
## Derived cache, rebuilt every tick by Centroids: squad row -> unit rows.
## Not state: never hashed or saved.
var squad_units: Dictionary = {}
## Presentation trace (sw-aba), off unless a viewer asks: when `trace_shots`,
## combat appends every shot (SHOT_STRIDE: tick, shooter unit, victim unit,
## hit 0/1, covered 0/1: the victim's queued damage already reached its HP
## when the shot was fired, so it was doomed) to `shot_trace`, and health
## every hit applied (HIT_STRIDE: tick,
## victim unit, damage dealt to HP and temp HP, by unit) to `hit_trace`.
## Write-only for the sim: never read by a system, hashed or saved.
var trace_shots: bool = false
var shot_trace: PackedInt64Array = PackedInt64Array()
var hit_trace: PackedInt64Array = PackedInt64Array()
## And, under simulated projectiles, every flight when it ends (FLIGHT_STRIDE:
## launch tick, end tick, shooter unit, from x, from y, to x, to y (fixed),
## victim unit or -1, lobbed 0/1, area radius (fixed), metres per tick (fixed,
## 0 instant), covered 0/1, how it ended (END_*), player).
var flight_trace: PackedInt64Array = PackedInt64Array()
const SHOT_STRIDE: int = 5
const HIT_STRIDE: int = 4
const FLIGHT_STRIDE: int = 14
enum { END_HIT, END_MISS, END_WALL, END_WARD, END_MET, END_ALOFT }


func _init(context_id: int, battle_rules: BattleRules, seed_value: int = 0) -> void:
	super(context_id, &"battle", seed_value)
	rules = battle_rules
	# Shared with this state: a runtime terrain change copies the rules first
	# (set_terrain), so no other holder sees it (sw-l1su.5).
	rules.terrain_shared = true
	units = BattleUnits.new()
	squads = BattleSquads.new()
	effects = BattleEffects.new()
	abilities = BattleAbilities.new()
	add_table(units)
	add_table(squads)
	add_table(effects)
	add_table(abilities)
	zone_owner.resize(rules.zone_ids.size())
	zone_amount.resize(rules.zone_ids.size())
	zone_locked = rules.zn_locked.duplicate()
	for side in rules.sides:
		players.append(side["player"])
		influence[side["player"]] = 0
		value_score[side["player"]] = 0
	players.sort()
	Pools.init_handlers(self)
	if rules.fog != null:
		fog = BattleFog.open(self)


func is_over() -> bool:
	return not result.is_empty()


func record_flow(squad_id: int, pool: int, source: StringName, amount: int) -> void:
	if amount == 0:
		return
	var key := "%d|%d|%s" % [squad_id, pool, source]
	ledger[key] = int(ledger.get(key, 0)) + amount


## A handler (player-scoped) pool's flow; its ledger key starts "P<player>"
## so it never mixes with a squad's (02 §3.2).
func record_player_flow(player: int, pool: int, source: StringName, amount: int) -> void:
	if amount == 0:
		return
	var key := "P%d|%d|%s" % [player, pool, source]
	ledger[key] = int(ledger.get(key, 0)) + amount


## A handler pool's ledger, as ledger_of.
func ledger_of_player(player: int, pool: int) -> Array:
	return _ledger_with("P%d|%d|" % [player, pool])


## One squad pool's ledger: [{"source": String, "amount": int (fixed)}], the
## net flow per source over the battle, sorted by source (sw-1jy.6). Read-only.
func ledger_of(squad_id: int, pool: int) -> Array:
	return _ledger_with("%d|%d|" % [squad_id, pool])


func _ledger_with(prefix: String) -> Array:
	var out := []
	for k: String in ledger:
		if k.begins_with(prefix):
			out.append({"source": k.substr(prefix.length()), "amount": int(ledger[k])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["source"]) < String(b["source"]))
	return out


## Makes this state an exact copy of `src` (same rules, same ID): the saved
## state plus the derived caches and traces a snapshot leaves out, so a turn
## run on the copy gives the same result as on `src` (sw-kd5). Nothing is
## shared with `src` afterwards except the rules and the turn log's events.
func copy_from(src: BattleState) -> void:
	restore(src.snapshot())
	turn_log = src.turn_log.duplicate()
	pinned = src.pinned.duplicate(true)
	damage_queue = src.damage_queue.duplicate()
	squad_mods = src.squad_mods.duplicate(true)
	unit_mods = src.unit_mods.duplicate(true)
	mod_restores = src.mod_restores.duplicate(true)
	mod_stats = src.mod_stats.duplicate()
	fx_listening = src.fx_listening.duplicate(true)
	locks = src.locks.duplicate()
	fx_had_mods = src.fx_had_mods
	squad_units = src.squad_units.duplicate(true)
	fog = src.fog.fork() if src.fog != null else null
	trace_shots = src.trace_shots
	shot_trace = src.shot_trace.duplicate()
	hit_trace = src.hit_trace.duplicate()
	flight_trace = src.flight_trace.duplicate()


## A new state that is an exact copy of this one (copy_from).
func clone() -> BattleState:
	var c := BattleState.new(id, rules)
	c.copy_from(self)
	return c


## Effective terrain feature of a cell: its overlay record's feature, or the
## base map's (sw-l1su.5).
func effective_feature(cell: int) -> int:
	if terrain_overlay.has(cell):
		return int((terrain_overlay[cell] as Array)[1])
	return rules.terrain[cell]


## Places an overlay record on a cell (replacing any record there), bumps the
## terrain epoch and updates the effective grid, the route caches of every
## class whose costs change, and the line-of-sight field (rebuilt lazily, at
## the first query after a batch of changes). Arena 05 R1.2, R1.4, R1.5.
func set_terrain(cell: int, group: int, feature: int, under: int, hp: int = 0, expire_tick: int = -1) -> void:
	var rec := [group, feature, under, hp, expire_tick]
	if terrain_overlay.has(cell) and terrain_overlay[cell] == rec:
		return
	terrain_overlay[cell] = rec
	_write_terrain(PackedInt64Array([cell]), PackedInt64Array([feature]))
	terrain_epoch += 1


## Sets the hit points of the overlay record on a cell (ArenaTerrain damage,
## sw-l1su.25). Not a terrain change: the grid is the same, so the epoch does
## not move and no route leg is checked again. The record is replaced, not
## written in place, so a copy of the overlay never shares it.
func set_terrain_hp(cell: int, hp: int) -> void:
	if not terrain_overlay.has(cell):
		return
	var rec: Array = (terrain_overlay[cell] as Array).duplicate()
	rec[3] = hp
	terrain_overlay[cell] = rec


## Removes the overlay record on a cell: the cell shows its base feature again
## (its record's `under`). Bumps the epoch (sw-l1su.5).
func clear_terrain(cell: int) -> void:
	if not terrain_overlay.has(cell):
		return
	var under := int((terrain_overlay[cell] as Array)[2])
	terrain_overlay.erase(cell)
	_write_terrain(PackedInt64Array([cell]), PackedInt64Array([under]))
	terrain_epoch += 1


## Writes features into the effective grid. Writes only the cells that change.
## A battle sharing its rules with another holder writes a private copy
## (BattleRules.terrain_copy). Drops the route caches of the route classes whose
## costs change, and the line-of-sight field and cache.
func _write_terrain(cells: PackedInt64Array, features: PackedInt64Array) -> void:
	var changed := PackedInt64Array()
	for i in cells.size():
		if rules.terrain[cells[i]] != features[i]:
			changed.append(i)
	if changed.is_empty():
		return
	var classes := PackedInt64Array()
	for cls in rules.rt_cost.size():
		var costs: PackedInt32Array = rules.rt_cost[cls]
		for i in changed:
			if costs[rules.terrain[cells[i]]] != costs[features[i]]:
				classes.append(cls)
				break
	if rules.terrain_shared:
		rules = rules.terrain_copy()
	rules.terrain_changed = true
	var lines := false
	for i in changed:
		lines = lines or rules.f_blocks_los[rules.terrain[cells[i]]] != rules.f_blocks_los[features[i]]
		rules.terrain[cells[i]] = features[i]
	if fog != null:
		var at := PackedInt64Array()
		for i in changed:
			at.append(cells[i])
		fog.changed(rules, at, lines)
	rules.routes.invalidate(classes)
	rules.los_dist = PackedByteArray()
	rules.los_cache = PackedInt64Array()


## Brings the effective grid in line with a restored overlay: the cells of the
## old overlay go back to their record's `under` unless the new overlay sets
## them, and the new overlay's features are written. Cells the overlay never
## touched (for example, painted directly by a test) are left alone.
func _restore_terrain(old_overlay: Dictionary, new_overlay: Dictionary) -> void:
	var cells := PackedInt64Array()
	var feats := PackedInt64Array()
	for c: int in old_overlay:
		if not new_overlay.has(c):
			cells.append(c)
			feats.append(int((old_overlay[c] as Array)[2]))
	for c: int in new_overlay:
		cells.append(c)
		feats.append(int((new_overlay[c] as Array)[1]))
	_write_terrain(cells, feats)


func _snapshot_extra(snap: Dictionary) -> void:
	snap["battle"] = {
		"turn": turn, "players": players.duplicate(),
		"zone_owner": zone_owner.duplicate(), "zone_amount": zone_amount.duplicate(),
		"influence": influence.duplicate(), "value_score": value_score.duplicate(),
		"ledger": ledger.duplicate(), "result": result.duplicate(true),
		"zone_locked": zone_locked.duplicate(), "vars": vars.duplicate(), "fired": fired.duplicate(),
		"auto_off_rules": auto_off_rules.duplicate(true), "reveals": reveals.duplicate(true),
		"fx_had_mods": fx_had_mods,
	}
	snap["battle"]["caches"] = _caches_data()
	if deploying:
		snap["battle"]["deploying"] = true
	if previewing:
		snap["battle"]["previewing"] = true
	if not revealed_moves.is_empty():
		snap["battle"]["revealed_moves"] = revealed_moves.duplicate(true)
	if not pool_store.is_empty():
		snap["battle"]["pool_store"] = pool_store.duplicate(true)
	if not order_keep.is_empty():
		snap["battle"]["order_keep"] = order_keep.duplicate(true)
	if not pending_casts.is_empty():
		snap["battle"]["pending_casts"] = pending_casts.duplicate(true)
	if not ward_hp.is_empty():
		snap["battle"]["ward_hp"] = ward_hp.duplicate()
	if not move_state.is_empty():
		snap["battle"]["move_state"] = move_state.duplicate(true)
	if not order_when.is_empty():
		snap["battle"]["order_when"] = order_when.duplicate(true)
	if not order_queue.is_empty():
		snap["battle"]["order_queue"] = order_queue.duplicate(true)
	if not trails.is_empty():
		snap["battle"]["trails"] = trails.duplicate(true)
	if not bodies.is_empty():
		snap["battle"]["bodies"] = bodies.duplicate(true)
	if not deploy_arc.is_empty():
		snap["battle"]["deploy_arc"] = deploy_arc.duplicate()
	if not field.is_empty():
		snap["battle"]["field"] = field.duplicate(true)
	if not shots.is_empty() or not aim_n.is_empty() or not prev_pos.is_empty():
		snap["battle"]["projectiles"] = {"shots": shots.duplicate(), "aim_n": aim_n.duplicate(), "prev": prev_pos.duplicate(true)}
	if not lanes_unseen.is_empty():
		snap["battle"]["lanes_unseen"] = lanes_unseen.duplicate(true)
	if terrain_epoch > 0:
		snap["battle"]["terrain"] = {"epoch": terrain_epoch, "legs": legs_epoch, "overlay": terrain_overlay.duplicate(true)}
	if fog != null:
		snap["battle"]["fog"] = fog.save()


## The fire pass begins: units have moved since whoever asked before.
func drop_near() -> void:
	_near_tick = -1


## The grid of this tick's fight, built for the first who asks. Nothing moves
## between the fire pass and the shots it launches, except what an effect or a
## creature's move shoves.
func units_near() -> UnitGrid:
	if _near_tick != tick:
		_near.build(self)
		_near_tick = tick
	return _near


func _restore_extra(snap: Dictionary) -> void:
	var b: Dictionary = snap["battle"]
	turn = b["turn"]
	players = (b["players"] as PackedInt64Array).duplicate()
	zone_owner = (b["zone_owner"] as PackedInt64Array).duplicate()
	zone_amount = (b["zone_amount"] as PackedInt64Array).duplicate()
	influence = (b["influence"] as Dictionary).duplicate()
	value_score = (b["value_score"] as Dictionary).duplicate()
	ledger = (b["ledger"] as Dictionary).duplicate()
	result = (b["result"] as Dictionary).duplicate(true)
	deploying = bool(b.get("deploying", false))
	previewing = bool(b.get("previewing", false))
	revealed_moves = (b.get("revealed_moves", {}) as Dictionary).duplicate(true)
	zone_locked = (b.get("zone_locked", rules.zn_locked) as PackedByteArray).duplicate()
	vars = (b.get("vars", {}) as Dictionary).duplicate()
	fired = (b.get("fired", {}) as Dictionary).duplicate()
	auto_off_rules = (b.get("auto_off_rules", {}) as Dictionary).duplicate(true)
	reveals = (b.get("reveals", []) as Array).duplicate(true)
	pool_store = (b.get("pool_store", {}) as Dictionary).duplicate(true)
	order_keep = (b.get("order_keep", {}) as Dictionary).duplicate(true)
	pending_casts = (b.get("pending_casts", {}) as Dictionary).duplicate(true)
	ward_hp = (b.get("ward_hp", {}) as Dictionary).duplicate()
	move_state = (b.get("move_state", {}) as Dictionary).duplicate(true)
	order_when = (b.get("order_when", {}) as Dictionary).duplicate(true)
	order_queue = (b.get("order_queue", {}) as Dictionary).duplicate(true)
	trails = (b.get("trails", {}) as Dictionary).duplicate(true)
	bodies = (b.get("bodies", {}) as Dictionary).duplicate(true)
	deploy_arc = (b.get("deploy_arc", {}) as Dictionary).duplicate()
	field = (b.get("field", {}) as Dictionary).duplicate(true)
	var pj: Dictionary = b.get("projectiles", {})
	shots = (pj.get("shots", PackedInt64Array()) as PackedInt64Array).duplicate()
	aim_n = (pj.get("aim_n", {}) as Dictionary).duplicate()
	prev_pos = (pj.get("prev", {}) as Dictionary).duplicate(true)
	lanes_unseen = (b.get("lanes_unseen", {}) as Dictionary).duplicate(true)
	_near_tick = -1
	var old_overlay := terrain_overlay
	var terr: Dictionary = b.get("terrain", {})
	terrain_epoch = int(terr.get("epoch", 0))
	legs_epoch = int(terr.get("legs", 0))
	terrain_overlay = (terr.get("overlay", {}) as Dictionary).duplicate(true)
	_restore_terrain(old_overlay, terrain_overlay)
	fog = BattleFog.restore(rules, b["fog"]) if b.has("fog") else null
	# Not hashed, but EffectSystem reads it on the next tick: a restore that
	# lost it would skip returning maxima to base (sw-tho3.7).
	fx_had_mods = bool(b.get("fx_had_mods", false))
	_restore_caches(b.get("caches", {}))


## The effect-derived caches (EffectSystem._rebuild, _add) as plain data. They
## are not hashed, and they are not rebuilt on restore: they hold what the last
## tick's effect pass left, which the turn's later steps may have changed (so a
## rebuild here would give other values). A restore that lost them plays the
## next turn differently: an ability's cooldown misses a modifier (sw-yvwn).
func _caches_data() -> Dictionary:
	return {"squad_mods": _mods_data(squad_mods), "unit_mods": _mods_data(unit_mods),
		"mod_restores": mod_restores.duplicate(true), "mod_stats": mod_stats.duplicate(),
		"fx_listening": fx_listening.duplicate(true), "locks": locks.duplicate()}


func _restore_caches(c: Dictionary) -> void:
	squad_mods = _mods_from(c.get("squad_mods", {}))
	unit_mods = _mods_from(c.get("unit_mods", {}))
	mod_restores = (c.get("mod_restores", {}) as Dictionary).duplicate(true)
	mod_stats = (c.get("mod_stats", {}) as Dictionary).duplicate()
	fx_listening = (c.get("fx_listening", {}) as Dictionary).duplicate(true)
	locks = (c.get("locks", {}) as Dictionary).duplicate()


## {key: {stat: [modifier]}} as {key: {stat: [[stat, kind, amount, source]]}}.
static func _mods_data(store: Dictionary) -> Dictionary:
	var out := {}
	for key in store:
		var by_stat := {}
		for stat in store[key]:
			var rows := []
			for m: StatModifier in store[key][stat]:
				rows.append([m.stat, int(m.kind), m.amount, m.source])
			by_stat[stat] = rows
		out[key] = by_stat
	return out


static func _mods_from(data: Dictionary) -> Dictionary:
	var out := {}
	for key in data:
		var by_stat := {}
		for stat in data[key]:
			var list := []
			for row: Array in data[key][stat]:
				list.append(StatModifier.make(row[0], row[1], row[2], row[3]))
			by_stat[stat] = list
		out[key] = by_stat
	return out


## Hash includes battle-level state beyond the tables.
func state_hash() -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(super.state_hash())
	h.update(PackedInt64Array([turn]).to_byte_array())
	# The height layer (05 §2.7, sw-l1su.30): static, compiled from the map,
	# so restored from data on load, never saved; hashed only when the
	# ruleset switches elevation on, so flat battles hash as before.
	if not rules.elev.is_empty():
		h.update(rules.elev)
	if zone_owner.size() > 0:
		h.update(zone_owner.to_byte_array())
		h.update(zone_amount.to_byte_array())
	var keys: Array = ledger.keys()
	keys.sort()
	var text := ""
	for k: String in keys:
		text += "%s=%d;" % [k, ledger[k]]
	for p in players:
		text += "P%d:%d:%d;" % [p, influence[p], value_score[p]]
	text += JSON.stringify(result, "", true)
	text += TriggerRules.hash_text(vars, fired)
	if not auto_off_rules.is_empty():
		text += "AO" + JSON.stringify(auto_off_rules, "", true)
	if zone_locked.size() > 0:
		h.update(zone_locked)
	if not reveals.is_empty():
		text += "RV" + JSON.stringify(reveals)
	if deploying:
		text += "DEPLOYING;"
	if previewing:
		text += "PREVIEWING;"
	if not revealed_moves.is_empty():
		var mkeys: Array = revealed_moves.keys()
		mkeys.sort()
		for k: int in mkeys:
			text += "MR%d=%s;" % [k, ",".join(revealed_moves[k])]
	if not pool_store.is_empty():
		var pkeys: Array = pool_store.keys()
		pkeys.sort()
		for k: String in pkeys:
			text += "PS%s=%s;" % [k, ",".join(Array(pool_store[k]).map(func(x: int) -> String: return str(x)))]
	if not order_keep.is_empty():
		var okeys: Array = order_keep.keys()
		okeys.sort()
		for k: int in okeys:
			text += "OK%d=%d,%d;" % [k, order_keep[k][0], order_keep[k][1]]
	if not pending_casts.is_empty():
		var ckeys: Array = pending_casts.keys()
		ckeys.sort()
		for k: int in ckeys:
			text += "PC%d=%s;" % [k, ",".join(Array(pending_casts[k]).map(func(x: int) -> String: return str(x)))]
	if not ward_hp.is_empty():
		var wkeys: Array = ward_hp.keys()
		wkeys.sort()
		for k: int in wkeys:
			text += "WH%d=%d;" % [k, ward_hp[k]]
	if not move_state.is_empty():
		var vkeys: Array = move_state.keys()
		vkeys.sort()
		for k: int in vkeys:
			text += "MV%d=%s;" % [k, ",".join(Array(move_state[k]).map(func(x: int) -> String: return str(x)))]
	if not order_when.is_empty():
		var tkeys: Array = order_when.keys()
		tkeys.sort()
		for k: int in tkeys:
			text += "OW%d=%s;" % [k, ",".join(Array(order_when[k]).map(func(x: int) -> String: return str(x)))]
	if not order_queue.is_empty():
		text += "OQ" + JSON.stringify(order_queue, "", true)
	if not bodies.is_empty():
		var bkeys: Array = bodies.keys()
		bkeys.sort()
		for k: int in bkeys:
			text += "BD%d=%s;" % [k, ",".join(Array(bodies[k]).map(func(x: int) -> String: return str(x)))]
	if not trails.is_empty():
		var lkeys: Array = trails.keys()
		lkeys.sort()
		for k: int in lkeys:
			text += "TR%d=%s;" % [k, ",".join(Array(trails[k]).map(func(x: int) -> String: return str(x)))]
	if not deploy_arc.is_empty():
		var dkeys: Array = deploy_arc.keys()
		dkeys.sort()
		for k: int in dkeys:
			text += "DA%d=%d;" % [k, deploy_arc[k]]
	if not field.is_empty():
		text += "FD" + JSON.stringify(field, "", true)
	if not shots.is_empty() or not aim_n.is_empty() or not prev_pos.is_empty():
		if not shots.is_empty():
			h.update(shots.to_byte_array())
		var akeys: Array = aim_n.keys()
		akeys.sort()
		for k: int in akeys:
			text += "AN%d=%d;" % [k, aim_n[k]]
		var pkeys: Array = prev_pos.keys()
		pkeys.sort()
		for k: int in pkeys:
			text += "PP%d=%d,%d;" % [k, prev_pos[k][0], prev_pos[k][1]]
	if not lanes_unseen.is_empty():
		text += "LU" + JSON.stringify(lanes_unseen, "", true)
	if terrain_epoch > 0:
		text += "TE%d;LE%d;" % [terrain_epoch, legs_epoch]
		var cells: Array = terrain_overlay.keys()
		cells.sort()
		for c: int in cells:
			var rec: Array = terrain_overlay[c]
			text += "T%d:%d:%d:%d:%d:%d;" % [c, rec[0], rec[1], rec[2], rec[3], rec[4]]
	if not text.is_empty():
		h.update(text.to_utf8_buffer())
	if fog != null:
		fog.update_hash(h)
	return h.finish()
