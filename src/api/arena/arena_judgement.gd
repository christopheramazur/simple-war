class_name ArenaJudgement
extends RefCounted
## Creature Arena judgement (sw-l1su.60, docs/design/arena/06): how a
## creature turns its handler's order into what it does this turn. The
## handler is the commander, the creature a one-unit squad, and its SIMPL
## pools, archetype and training decide how well the order is carried out.
##
## 1. Obedience (Morale). The order's danger is how much worse the place it
##    sends the creature is than where it stands: each foe that could reach
##    it, doubled when that foe's element is strong against it, halved when
##    resisted, less half the danger where it stands now and the cover of
##    allies near it; plus its wounds. That is set against its
##    nerve: archetype boldness + training + (Morale % - 52) / 2, plus the
##    format's clock late in a match (clock_nerve). Over its nerve
##    it balks, by archetype: holds, withdraws, or (press) goes on anyway. A
##    wilful creature (training 2 or less, a bold archetype) drops a passive
##    order to go for a foe near its reach. A drilled one (training 4+) with
##    Morale at 60% or more and danger well under its nerve goes above and
##    beyond: it acts on the optimal reading, with no error. A handler who
##    repeats an order the creature balked at adds insist_nerve a time.
## 2. Intent (optimal). Its archetype's doctrine with perfect information:
##    the target (best element matchup per HP left, nearer first), the band
##    it fights from (percent of its reach), whether to run, and whether
##    this is the turn for its maneuver.
## 3. Judgement. The same calculation on what it believes. Instinct: every
##    distance reads off by e, up to its base error before its first volley,
##    then the extra error of a fraying Instinct (Neutral and above: none).
##    Prowess: it picks among the K best targets, K from fire discipline x
##    Prowess efficacy (the sim's focus rule), keeping last turn's target
##    while it is still among them. Stamina: below run_floor_pct it
##    will not run (unless reckless), and maneuvers cost it.
##
## The result is an ordinary script entry (orders are the battle's inputs,
## so a replay needs no judgement) and a reading the UI shows. Draws are a
## hash of seed, turn, creature and purpose: one match, one set of judgements.
##
## It decides from its seat's BattleView (sw-4upn.2), never the whole match:
## the foes it weighs, aims at and fears are the ones the seat knows of, so
## an unseen foe's true position cannot steer it (sw-5e4v). It changes
## nothing: the match keeps the readings and insistence (ArenaHandler.remember
## says what they become, ArenaMatch._apply keeps them).

## The judgement's tuning: today's values. The arena package's
## judgement template carries each one as data (War Data edits it there); a
## package that leaves one out plays these. Keys: turn_s, closing_m (how far a
## foe can close in a turn), run_floor_pct (Stamina share below which it will
## not run), cover_m (allies this close cover an order's place), morale_neutral_pct,
## wilful_training / wilful_boldness / wilful_reach_m, beyond_training /
## beyond_morale_pct, insist_nerve (per repeated balked order), cornered_m (a
## fall back gaining less is cornered, sw-l1su.72).
const DEFAULTS := {
	"turn_s": 3.0, "closing_m": 8.0, "run_floor_pct": 40, "cover_m": 14.0,
	"morale_neutral_pct": 52, "wilful_training": 2, "wilful_boldness": 60, "wilful_reach_m": 6.0,
	"beyond_training": 4, "beyond_morale_pct": 60, "insist_nerve": 15, "cornered_m": 8.0,
}
## Order kinds that send a creature at a foe.
const ATTACKING: Array[String] = [ArenaMatch.AUTO, ArenaMatch.ATTACK, ArenaMatch.ADVANCE]
## The arena's handlers order these kinds (ArenaMatch constants).
const PASSIVE: Array[String] = [ArenaMatch.HOLD, ArenaMatch.MOVE, ArenaMatch.HIGH_GROUND, ArenaMatch.GUARD, ArenaMatch.FALL_BACK]

## The SIMPL pools in BattleSquads order, as the reading names them.
const POOL_NAMES: Array[String] = ["stamina", "instinct", "morale", "prowess", "legend"]

static var _table_cache: Dictionary = {}


## The creature's reading of order `want` this turn. Keys:
## "entry": the script entry to give the battle ({} for none);
## "obey": "obeys", "balks", "wilful", "beyond" or "cornered"; "act": the order kind it
## carries out; "target": the foe it goes for ("" none);
## "danger", "nerve": the obedience check; "optimal", "judged": {"band": [min,
## max] m or [], "dist": m to its target, "run": bool, "maneuver": bool};
## "error_pct" (signed) and "error_cap_pct": its distance error this turn;
## "precision_pm", "picked_rank", "candidates": its target choice;
## "maneuver", "evolution": ability IDs it uses ("" none); "pools": the four
## live SIMPL shares (percent) and Legend; "say": a line for the turn notes
## ("" none); "why": short lines that explain the reading.
static func judge(v: BattleView, key: String, want: Dictionary) -> Dictionary:
	var st := v.state()
	var sq := st.squads
	var r := v.rules()
	var row := v.row_of(key)
	var kind := String(want.get("type", ArenaMatch.AUTO))
	# The handler's call on its maneuver (sw-l1su.98): true now, false never,
	# null its own judgement.
	var told: Variant = want.get("maneuver") if want.get("maneuver") is bool else null
	var rd := {"key": key, "order": kind, "entry": {}, "obey": "obeys", "act": kind, "target": "",
		"danger": 0, "nerve": 0, "optimal": {}, "judged": {}, "error_pct": 0, "error_cap_pct": 0,
		"precision_pm": 1000, "picked_rank": 0, "candidates": 0, "maneuver": "", "evolution": "",
		"pools": {}, "say": "", "why": PackedStringArray(), "archetype": "", "archetype_name": ""}
	if row < 0 or not sq.is_active(row):
		return rd
	var t := BattleCatalog.arena().loader.templates
	var info: Dictionary = r.creature_of.get(sq.tmpl[row], {})
	var arch := ArenaCreatures.archetype_of(t, {"archetype": info.get("archetype", "")})
	var jt := _table(t)
	var g: Dictionary = info.get("simpl", ArenaCreatures.grades({}))
	var training := clampi(int(info.get("training", ArenaCreatures.MID_GRADE)), 1, 5)
	rd["archetype"] = String(info.get("archetype", ""))
	rd["archetype_name"] = String(arch.get("name", ""))
	var pools := {}
	for p in POOL_NAMES.size():
		pools[POOL_NAMES[p]] = 100 * Pools.value(st, row, p) / maxi(Pools.capacity(st, row, p), 1)
	rd["pools"] = pools
	var me := v.pos(key)
	var my_el := String(info.get("element", ""))
	var reach := float(sq.reach[row]) / Fixed.ONE
	var speeds := _speeds(r, sq.tmpl[row])
	var walk_turn: float = speeds[0] * _kf(jt, "turn_s")
	var foes := _foes(v, my_el)
	var why: PackedStringArray = rd["why"]

	# ---- Instinct: this turn's distance error (before or after its first volley).
	var gi := int(g.get("instinct", 3)) - 1
	var fired := sq.fired_tick[row] >= 0
	var cap := 0
	if jt.is_empty():
		cap = 0
	elif not fired:
		cap = int(jt["instinct_error_pct"][gi])
	else:
		var n := Pools.neutral(st, row, BattleSquads.INSTINCT)
		var deficit := maxi(n - Pools.value(st, row, BattleSquads.INSTINCT), 0) * 1000 / maxi(n, 1)
		cap = int(jt["fray_error_pct"][gi]) * deficit / 1000
	var e := 0
	if cap > 0:
		e = _roll(v.seed_value, v.turn + 1, key, "range") % (2 * cap + 1) - cap

	# ---- Morale: obedience. The danger of the place the order sends it.
	var bold := int(arch.get("boldness", 50))
	var insist := v.insistence(key) if v.last_order(key) == order_key(want) else 0
	var nerve := bold + (int(jt["training_nerve"][training - 1]) if not jt.is_empty() else 0) + (int(pools["morale"]) - _ki(jt, "morale_neutral_pct")) / 2 + _ki(jt, "insist_nerve") * insist
	var dest := _destination(v, key, kind, want, foes, me, _stand_m(arch, reach))
	var allies := _allies(v, key)
	var danger := maxi(_danger(dest, foes, jt) - _danger(me, foes, jt) / 2 - _cover(dest, allies, jt), 0) + _wounds(v, key, jt)
	var clock := clock_nerve(v)
	nerve += clock
	rd["danger"] = danger
	rd["nerve"] = nerve
	rd["insist"] = insist
	if clock > 0:
		why.append("The clock: +%d nerve (turn %d)." % [clock, v.turn + 1])
	if insist > 0:
		why.append("Insisted on %d time%s: +%d nerve." % [insist, "" if insist == 1 else "s", _ki(jt, "insist_nerve") * insist])
	var act := kind
	var balk := String(arch.get("balk", "hold"))
	var near := _nearest(foes, me)
	if kind in PASSIVE and training <= _ki(jt, "wilful_training") and (bold >= _ki(jt, "wilful_boldness") or balk == "press") \
			and not near.is_empty() and me.distance_to(near["pos"]) <= reach + _kf(jt, "wilful_reach_m"):
		rd["obey"] = "wilful"
		act = ArenaMatch.ATTACK
		want = {"type": ArenaMatch.ATTACK, "target": near["key"]}
		rd["say"] = "%s ignores the order and goes for %s." % [v.name_of(key), v.name_of(near["key"])]
		why.append("Wilful: training %d, and %s is within reach." % [training, v.name_of(near["key"])])
	elif kind != ArenaMatch.FALL_BACK and danger > nerve and balk == "withdraw" and _cornered(st, row, me, jt):
		# Cornered (sw-l1su.72): its back is to the edge, so it turns and fights.
		rd["obey"] = "cornered"
		why.append("Cornered: danger %d is over its nerve %d, but there is nowhere left to fall back to." % [danger, nerve])
	elif kind != ArenaMatch.FALL_BACK and danger > nerve and balk != "press":
		rd["obey"] = "balks"
		act = ArenaMatch.FALL_BACK if balk == "withdraw" else ArenaMatch.HOLD
		rd["say"] = "%s balks at the order (danger %d, nerve %d) and %s." % [v.name_of(key), danger, nerve,
			"withdraws" if act == ArenaMatch.FALL_BACK else "holds its ground"]
		why.append("Balks: danger %d is over its nerve %d." % [danger, nerve])
	elif training >= _ki(jt, "beyond_training") and int(pools["morale"]) >= _ki(jt, "beyond_morale_pct") and danger <= nerve - int(jt.get("beyond_margin", 30)):
		rd["obey"] = "beyond"
		e = 0
		why.append("Above and beyond: drilled, in good heart, and the danger is well under its nerve.")
	else:
		why.append("Obeys: danger %d, nerve %d." % [danger, nerve])
	rd["act"] = act
	rd["error_pct"] = e
	rd["error_cap_pct"] = cap
	if cap > 0 and rd["obey"] != "beyond":
		why.append("%s: reads distances %+d%% (up to ±%d%%)." % ["Fraying Instinct" if fired else "First volley", e, cap])

	# ---- Intent and judgement for an attacking order.
	var entry := {}
	var maneuver_due := [false, false]  # optimal, judged
	var band_pct: Array = arch.get("band_pct", [])
	var gait := String(arch.get("gait", "steady"))
	var use := String(arch.get("maneuver_use", ""))
	var winded := int(pools["stamina"]) < _ki(jt, "run_floor_pct") and gait != "reckless"
	if act in ATTACKING:
		var pick := _pick(v, key, row, want, foes, me, g, jt, rd)
		if pick.is_empty():
			entry = v.order(key, {"type": ArenaMatch.ADVANCE if act == ArenaMatch.ADVANCE else ArenaMatch.HOLD})
		else:
			rd["target"] = pick["key"]
			var d: float = me.distance_to(pick["pos"])
			var f := (100.0 + float(e)) / 100.0
			var band := []
			var stand := band
			if band_pct.size() == 2:
				band = [reach * float(band_pct[0]) / 100.0, reach * float(band_pct[1]) / 100.0]
				stand = [band[0] / f, band[1] / f]
			# Underground with Burrow Strike ready (sw-l1su.119): it closes to
			# the strike's reach instead of keeping its band.
			var close := ArenaAI.closing_reach(v, key)
			if close > 0.0:
				band = [0.0, close]
				stand = band
			var gap_true := d - (float(band[1]) if not band.is_empty() else reach)
			var gap_seen := d * f - (float(band[1]) if not band.is_empty() else reach)
			var fire := _under_fire(foes, me, reach, jt)
			var opt_run := not winded and _runs(gait, gap_true, walk_turn, fire)
			var seen_run := not winded and _runs(gait, gap_seen, walk_turn, fire)
			maneuver_due = [_maneuver_due(use, gap_true, d, band, foes, me, speeds, jt, 1.0),
				_maneuver_due(use, gap_seen, d, band, foes, me, speeds, jt, f)]
			rd["optimal"] = {"band": _round_band(band), "dist": snappedf(d, 0.1), "run": opt_run, "maneuver": maneuver_due[0]}
			rd["judged"] = {"band": _round_band(stand), "dist": snappedf(d * f, 0.1), "run": seen_run, "maneuver": maneuver_due[1]}
			entry = _attack_entry(v, key, act, pick, me, d, stand)
			if not entry.is_empty() and seen_run and String(entry.get("type", "")) in ["attack", "attack_move"]:
				entry["run"] = true
			if not band.is_empty():
				why.append("Fights from %d-%d m; reads %s at %d m (really %d m), so stands %d-%d m off." % [roundi(band[0]),
					roundi(band[1]), v.name_of(pick["key"]), roundi(d * f), roundi(d), roundi(stand[0]), roundi(stand[1])])
			else:
				why.append("Closes to bite range on %s, %d m off (reads %d m)." % [v.name_of(pick["key"]), roundi(d), roundi(d * f)])
			if winded:
				why.append("Too winded to run (Stamina %d%%)." % int(pools["stamina"]))
			elif seen_run != opt_run:
				why.append("Misjudges the gap: %s when it should %s." % ["runs" if seen_run else "walks", "run" if opt_run else "walk"])
	else:
		entry = v.order(key, want if act == kind else {"type": act})
		var d0 := me.distance_to(near["pos"]) if not near.is_empty() else INF
		var f0 := (100.0 + float(e)) / 100.0
		maneuver_due = [_maneuver_due(use, INF, d0, [], foes, me, speeds, jt, 1.0) if use in ["dodge", "brace", "dash_out"] else false,
			_maneuver_due(use, INF, d0, [], foes, me, speeds, jt, f0) if use in ["dodge", "brace", "dash_out"] else false]
		rd["optimal"] = {"band": [], "dist": snappedf(d0, 0.1) if d0 < INF else -1.0, "run": false, "maneuver": maneuver_due[0]}
		rd["judged"] = {"band": [], "dist": snappedf(d0 * f0, 0.1) if d0 < INF else -1.0, "run": false, "maneuver": maneuver_due[1]}

	# ---- Maneuver (Stamina) and evolution (Legend).
	if not entry.is_empty():
		var man := String(arch.get("maneuver", ""))
		if told != null and not man.is_empty():
			if not told:
				why.append("Holds back its %s: ordered." % _ability_name(t, man))
			elif _usable(st, v.sid(key), man) and _add_ability(v, entry, man):
				rd["maneuver"] = man
				why.append("Uses %s now: ordered." % _ability_name(t, man))
			else:
				why.append("Cannot use %s now." % _ability_name(t, man))
		elif maneuver_due[1] and _usable(st, v.sid(key), man):
			if _add_ability(v, entry, man):
				rd["maneuver"] = man
				why.append("Uses %s now." % _ability_name(t, man))
		elif maneuver_due[0] and not maneuver_due[1] and not man.is_empty():
			why.append("Misses the moment for %s." % _ability_name(t, man))
		var evo := String(arch.get("evolution", ""))
		if Pools.band(st, row, BattleSquads.LEGEND) == Pools.SURGING and _usable(st, v.sid(key), evo):
			if _add_ability(v, entry, evo):
				rd["evolution"] = evo
				var line := "%s evolves: %s!" % [v.name_of(key), _ability_name(t, evo)]
				rd["say"] = line if String(rd["say"]).is_empty() else "%s %s" % [rd["say"], line]
	# ---- Reading shots (sw-l1su.81): trained enough, it may sidestep them.
	if not entry.is_empty() and not jt.is_empty() and training >= int(jt.get("dodge_min_training", 99)):
		entry["dodge"] = true
	# ---- Conditional triggers (sw-l1su.83): passed on as given; BattleOrders
	# checks them against its trigger slots. A point aim is metres here.
	# An empty slot ({}: a picker set to no reaction, sw-l1su.116) is dropped.
	if not entry.is_empty() and want.get("when") is Array and not (want["when"] as Array).is_empty():
		var w := _when_entry(want["when"])
		if not w.is_empty():
			entry["when"] = w
	rd["entry"] = entry
	return rd


## Whether a fall back from where it stands (`me`, m) would gain less than
## cornered_m: the field's edge is behind it (sw-l1su.72).
static func _cornered(st: BattleState, row: int, me: Vector2, jt: Dictionary) -> bool:
	var p := BattleOrders.fall_back_point(st, row)
	return me.distance_to(Vector2(p[0], p[1]) / float(Fixed.ONE)) < _kf(jt, "cornered_m")


## The nerve the format's clock adds this turn (sw-l1su.72): nerve_per_turn
## for every turn from from_turn on (0 before it, or with no clock).
static func clock_nerve(v: BattleView) -> int:
	var t := BattleCatalog.arena().loader.templates
	if not t.has(v.format_id):
		return 0
	var c: Dictionary = t.values_of(v.format_id).get("clock", {})
	if c.is_empty():
		return 0
	return maxi(v.turn + 1 - int(c["from_turn"]) + 1, 0) * int(c.get("nerve_per_turn", 0))


## The order as insistence compares it: its kind and target ("" none).
static func order_key(want: Dictionary) -> String:
	return "%s|%s" % [String(want.get("type", ArenaMatch.AUTO)), String(want.get("target", ""))]


## A judgement knob as a float (metres, seconds): the package's value, else DEFAULTS.
static func _kf(jt: Dictionary, key: String) -> float:
	return float(jt.get(key, DEFAULTS[key]))


## A judgement knob as an int (percent, grade, nerve): the package's value, else DEFAULTS.
static func _ki(jt: Dictionary, key: String) -> int:
	return int(jt.get(key, DEFAULTS[key]))


## A knob of the package's judgement table as an int, for the presentation (grade notes).
static func int_knob(key: String) -> int:
	return _ki(_table(BattleCatalog.arena().loader.templates), key)


## The judgement table, read once per template table.
static func _table(t: TemplateTable) -> Dictionary:
	var k := t.get_instance_id()
	if not _table_cache.has(k):
		_table_cache = {k: ArenaCreatures.judgement(t)}
	return _table_cache[k]


## [walk, run] base speeds (m/s) of a creature squad template's unit.
static func _speeds(r: BattleRules, st: int) -> Array:
	var members: PackedInt64Array = r.sq_members[st]
	if members.is_empty():
		return [3.0, 6.0]
	var prof := r.ut_movement[members[0]]
	return [float(r.mv_walk_s[prof]) / Fixed.ONE, float(r.mv_run_s[prof]) / Fixed.ONE]


## The foes on the field the seat knows of (BattleView.foes_on_field): [{"key", "pos", "reach" (m), "mult" (permille: its
## element against ours), "hp", "hp_max", "el"}], in lineup order.
static func _foes(v: BattleView, my_el: String) -> Array:
	var out := []
	var sq := v.state().squads
	var r := v.rules()
	for c: Dictionary in v.foes_on_field():
		var row := v.row_of(c["key"])
		var el := String(r.creature_of.get(sq.tmpl[row], {}).get("element", ""))
		out.append({"key": c["key"], "pos": v.pos(c["key"]), "reach": float(sq.reach[row]) / Fixed.ONE,
			"mult": ArenaFormula.type_multiplier(r.arena_chart, el, my_el), "hp": int(c["hp"]),
			"hp_max": int(c["hp_max"]), "el": el})
	return out


static func _nearest(foes: Array, at: Vector2) -> Dictionary:
	var best := {}
	for f: Dictionary in foes:
		if best.is_empty() or at.distance_squared_to(f["pos"]) < at.distance_squared_to(best["pos"]):
			best = f
	return best


## How far from its target it means to fight (m): its band's middle, else
## its reach.
static func _stand_m(arch: Dictionary, reach: float) -> float:
	var b: Array = arch.get("band_pct", [])
	return reach * float(int(b[0]) + int(b[1])) / 200.0 if b.size() == 2 else reach


## Where order `kind` sends the creature this turn (for its danger): an
## attack stands `stand_m` short of its target, on the line from it.
static func _destination(v: BattleView, key: String, kind: String, want: Dictionary, foes: Array, me: Vector2, stand_m: float) -> Vector2:
	match kind:
		ArenaMatch.HOLD, ArenaMatch.FALL_BACK:
			return me
		ArenaMatch.MOVE:
			return Vector2(float(want.get("x", me.x)), float(want.get("y", me.y)))
		ArenaMatch.HIGH_GROUND:
			var top := v.high_ground(key)
			return top if top.x >= 0.0 else me
		ArenaMatch.GUARD:
			var ward := String(want.get("target", ""))
			return v.pos(ward) if v.knows(ward) else me
		ArenaMatch.USE:
			# Where it closes in to (its stand point), else where it is.
			var use: Dictionary = want.get("ability", {}) if want.get("ability") is Dictionary else {}
			return v.use_check(key, use)["stand"]
	var target := String(want.get("target", ""))
	var at := me
	if kind == ArenaMatch.ATTACK and v.knows(target):
		at = v.pos(target)
	else:
		var near := _nearest(foes, me)
		if near.is_empty():
			return me
		at = near["pos"]
	var d := me.distance_to(at)
	return me if d <= stand_m else at + (me - at) / d * stand_m


## Danger at `at`: each foe that could reach it this turn, weighted by its
## element against the creature (danger_per_foe x multiplier).
static func _danger(at: Vector2, foes: Array, jt: Dictionary) -> int:
	var per := int(jt.get("danger_per_foe", 30))
	var sum := 0
	for f: Dictionary in foes:
		if at.distance_to(f["pos"]) <= float(f["reach"]) + _kf(jt, "closing_m"):
			sum += per * int(f["mult"]) / 1000
	return sum


## Positions of the creature's allies on the field.
static func _allies(v: BattleView, key: String) -> Array:
	var out := []
	for c: Dictionary in v.own_on_field():
		if c["key"] != key:
			out.append(v.pos(c["key"]))
	return out


## Cover at `at`: danger_cover_per_ally for each ally within cover_m.
static func _cover(at: Vector2, allies: Array, jt: Dictionary) -> int:
	var n := 0
	for p: Vector2 in allies:
		if at.distance_to(p) <= _kf(jt, "cover_m"):
			n += 1
	return n * int(jt.get("danger_cover_per_ally", 0))


static func _wounds(v: BattleView, key: String, jt: Dictionary) -> int:
	var c := v.creature(key)
	var lost := 100 - 100 * int(c["hp"]) / maxi(int(c["hp_max"]), 1)
	return int(jt.get("danger_per_10pct_hp_lost", 4)) * lost / 10


## Prowess: the target it goes for. An ATTACK on a foe on the field keeps
## the handler's choice. Otherwise the foes are ranked by the creature's
## targeting preferences (sw-l1su.71, ArenaMatch.rank_foes), or with none by
## matchup per HP left, nearer first, and it picks among the first K (the sim's focus rule:
## q = fire discipline x Prowess efficacy; K = 1 + (1 - q)(n - 1)).
static func _pick(v: BattleView, key: String, row: int, want: Dictionary, foes: Array, me: Vector2,
		g: Dictionary, jt: Dictionary, rd: Dictionary) -> Dictionary:
	if foes.is_empty():
		return {}
	var named := String(want.get("target", ""))
	if String(want.get("type", "")) == ArenaMatch.ATTACK:
		for f: Dictionary in foes:
			if f["key"] == named:
				return f
	# A foe still landing from the bench within reach is fought first
	# (sw-l1su.79, the handler doctrine's targeting.landing_within_m): it
	# cannot answer yet and takes the landing bonus.
	var lander := ArenaAI.landing_target(v, key)
	if not lander.is_empty():
		for f: Dictionary in foes:
			if f["key"] == lander:
				(rd["why"] as PackedStringArray).append("Goes for %s while it is still landing." % v.name_of(lander))
				return f
	var my_el := String(v.rules().creature_of.get(v.state().squads.tmpl[row], {}).get("element", ""))
	var ranked := foes.duplicate()
	if not v.prefers(key).is_empty():
		# Its own targeting preferences (sw-l1su.71) rank the foes.
		var order := v.rank_foes(key)
		ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return order.find(String(a["key"])) < order.find(String(b["key"])))
	else:
		var scores := {}
		for f: Dictionary in ranked:
			var mult := ArenaFormula.type_multiplier(v.rules().arena_chart, my_el, String(f["el"]))
			scores[f["key"]] = float(mult) / maxf(float(f["hp"]), 1.0) / (1.0 + me.distance_to(f["pos"]) / 30.0)
		ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return scores[a["key"]] > scores[b["key"]] or (scores[a["key"]] == scores[b["key"]] and String(a["key"]) < String(b["key"])))
	var st := v.state()
	var disc := int(jt["discipline_pct"][int(g.get("prowess", 3)) - 1]) * 10 if not jt.is_empty() else 1000
	var eff := Pools.efficacy(st, row, BattleSquads.PROWESS, 0, Pools.headroom(st, row, BattleSquads.PROWESS))
	var q := clampi(Fixed.mul(disc, eff), 0, 1000)
	var n := ranked.size()
	var k := 1 + roundi(float((1000 - q) * (n - 1)) / 1000.0)
	var i := _roll(v.seed_value, v.turn + 1, key, "target") % k if k > 1 else 0
	# It sticks with last turn's target while that one is still among its K.
	var last := String(v.reading(key).get("target", ""))
	for j in k:
		if ranked[j]["key"] == last:
			i = j
	rd["precision_pm"] = q
	rd["candidates"] = n
	rd["picked_rank"] = i
	if i > 0:
		(rd["why"] as PackedStringArray).append("Imprecise (precision %d%%): goes for its #%d choice, %s." % [q / 10, i + 1, v.name_of(ranked[i]["key"])])
	return ranked[i]


## Whether any foe that out-ranges it can hit it this turn.
static func _under_fire(foes: Array, me: Vector2, reach: float, jt: Dictionary) -> bool:
	for f: Dictionary in foes:
		if float(f["reach"]) > reach and me.distance_to(f["pos"]) <= float(f["reach"]) + _kf(jt, "closing_m"):
			return true
	return false


## Gait: whether it runs to close `gap` (m to where it wants to stand).
static func _runs(gait: String, gap: float, walk_turn: float, under_fire: bool) -> bool:
	match gait:
		"reckless":
			return true
		"sprint":
			return gap > walk_turn or (under_fire and gap > 0.0)
		"cruise":
			return under_fire and gap > walk_turn
	return false


## Whether this is the turn for its maneuver, as `use` reads it, with every
## distance scaled by `f` (1.0: the optimal reading). `gap` is the distance
## to where it wants to stand, `d` to its target or nearest foe.
static func _maneuver_due(use: String, gap: float, d: float, band: Array, foes: Array, me: Vector2, speeds: Array, jt: Dictionary, f: float) -> bool:
	var walk: float = speeds[0]
	var runs: float = speeds[1]
	match use:
		"dodge":
			for x: Dictionary in foes:
				if me.distance_to(x["pos"]) * f <= float(x["reach"]) + _kf(jt, "closing_m") * 0.5:
					return true
		"brace":
			for x: Dictionary in foes:
				if me.distance_to(x["pos"]) * f <= float(x["reach"]) + 3.0:
					return true
		"dash_out":
			var lo: float = band[0] if not band.is_empty() else 12.0
			for x: Dictionary in foes:
				if me.distance_to(x["pos"]) * f < lo:
					return true
		"dash_in":
			var turn := _kf(jt, "turn_s")
			return gap > walk * turn * 0.9 and gap <= walk * (turn + 1.6)
		"charge":
			return gap > 3.0 and gap <= runs * 4.0
	return false


## The script entry for an attacking order on foe `pick`: a banded creature
## outside the band it believes in walks to its stand point (attack-move,
## engagement starts only within reach), else attacks with its band; a
## close one attacks (attack-moves on a foe it cannot see yet).
static func _attack_entry(v: BattleView, key: String, act: String, pick: Dictionary, me: Vector2, d: float, stand: Array) -> Dictionary:
	var at: Vector2 = pick["pos"]
	if stand.is_empty():
		if act == ArenaMatch.ADVANCE:
			return v.checked({"squad": key, "type": "attack_move", "x": roundi(at.x), "y": roundi(at.y)})
		return v.order(key, {"type": ArenaMatch.ATTACK, "target": pick["key"]})
	var keep := [snappedf(float(stand[0]), 0.1), snappedf(maxf(float(stand[1]), float(stand[0]) + 0.5), 0.1)]
	if d <= float(keep[1]):
		# Within its band or inside it: attack, and the band backs it off.
		var e := v.checked({"squad": key, "type": ArenaMatch.ATTACK, "target": pick["key"], "keep": keep}, false)
		if not e.is_empty():
			return e
	# Out of its band (or its foe unseen): to its stand point, in or out.
	var mid := (float(keep[0]) + float(keep[1])) / 2.0
	var p := at + (me - at).normalized() * mid if d > 0.01 else me
	p = p.clamp(Vector2.ZERO, Vector2(v.rules().width - 1, v.rules().height - 1))
	return v.checked({"squad": key, "type": "attack_move", "x": roundi(p.x), "y": roundi(p.y), "keep": keep})


static func _round_band(b: Array) -> Array:
	return [] if b.is_empty() else [snappedf(float(b[0]), 0.1), snappedf(float(b[1]), 0.1)]


## Whether squad `sid` has ability `id` and can use it now.
static func _usable(st: BattleState, sid: int, id: String) -> bool:
	if id.is_empty():
		return false
	var ab := Abilities.index_of(st, id)
	var aid := Abilities.find(st, sid, ab) if ab >= 0 else -1
	return aid >= 0 and Abilities.can_use(st, aid).is_empty()


## Adds self ability `id` to `entry` when the battle would accept it.
static func _add_ability(v: BattleView, entry: Dictionary, id: String) -> bool:
	var with := entry.duplicate(true)
	var list: Array = with.get("abilities", [])
	list.append({"id": id})
	with["abilities"] = list
	if not v.refusal(with).is_empty():
		return false
	entry["abilities"] = list
	return true


static func _ability_name(t: TemplateTable, id: String) -> String:
	return String(t.values_of(id).get("name", id)) if t.has(id) else id


## A draw: FNV-1a over seed, turn, creature and purpose (0 .. 2^31 - 1).
static func _roll(seed_value: int, turn: int, key: String, what: String) -> int:
	var h := 2166136261
	for b in ("%d|%d|%s|%s" % [seed_value, turn, key, what]).to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h & 0x7FFFFFFF


## A command's when list as an order carries it: an ability's point aim in
## fixed metres (sw-l1su.83).
static func _when_entry(w: Array) -> Array:
	var out := []
	for t: Variant in w:
		if t is Dictionary and (t as Dictionary).is_empty():
			continue
		if not t is Dictionary:
			out.append(t)
			continue
		var d := (t as Dictionary).duplicate(true)
		if d.get("ability") is Dictionary:
			var a: Dictionary = d["ability"]
			for k: String in ["x", "y"]:
				if a.has(k) and (typeof(a[k]) == TYPE_FLOAT or typeof(a[k]) == TYPE_INT):
					a[k] = WorkshopScenario.to_fixed(a[k])
		out.append(d)
	return out
