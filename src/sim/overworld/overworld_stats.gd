class_name OverworldStats
extends RefCounted
## Effective overworld stats (GDD 04 §4.2, U1Q26, U1Q27): the one reader of
## a commander's, band's or feature's sight, survey range, movement points
## and claim radius. Vision, movement budgets, convoy planning and glimpses
## call it, never the raw columns.
##   - What it adds up: the template base (for a band, its kind's, with the
##     map's overrides applied by OverworldRules); for sight, the vantage of
##     the features on the hex it looks from; then the band's payload
##     (sw-63wt.3): the contributions of its squads and equipped items, in
##     squad-ID order, for the stats its kind lists in payload_stats, capped
##     by the kind's caps. A garrison has no payload.
##   - What it returns: {"value": int, "terms": [{"source", "name",
##     "amount"}]}, the terms for tooltips; payload terms carry
##     "payload": true. Integer only, deterministic.
##   - Band kinds: a detachment's `band` column, or, when -1 (older saves,
##     rows spawned without one), derived: a caravan if it has a
##     destination or a supply line, else a garrison.

const COMMANDER: StringName = &"commander"
const BAND: StringName = &"band"
const FEATURE: StringName = &"feature"
const SIGHT: String = "sight"
const MOVEMENT: String = "movement_points"
## Hexes beyond sight at which landmarks are made out (OverworldSurvey).
const SURVEY: String = "survey"
## Hexes around its path in which a commander takes unowned sites.
const CLAIM: String = "claim"


## The band kind (OverworldRules band index) of detachment row `row`.
static func band_of(s: OverworldState, row: int) -> int:
	var d := s.detachments
	if d.band[row] >= 0:
		return d.band[row]
	if d.dest_plot[row] >= 0 or d.dest_commander[row] >= 0 or d.line[row] >= 0:
		return s.rules.band_caravan
	return s.rules.band_garrison


static func is_garrison(s: OverworldState, row: int) -> bool:
	return band_of(s, row) == s.rules.band_garrison


static func is_caravan(s: OverworldState, row: int) -> bool:
	return band_of(s, row) == s.rules.band_caravan


## Sight radius in hexes of a commander, band (detachment ID) or feature
## (feature ID). A feature's counts only while it is owned; the caller
## checks that. {} for an unknown kind or a gone entity.
static func sight(s: OverworldState, kind: StringName, id: int) -> Dictionary:
	return stat(s, SIGHT, kind, id)


## Hexes beyond its sight at which it makes out the ground and landmarks.
static func survey(s: OverworldState, kind: StringName, id: int) -> Dictionary:
	return stat(s, SURVEY, kind, id)


## Movement points per turn of a commander (its template's, before any
## banked points) or band. `as_band` >= 0 asks what a detachment would have
## as that kind (a garrison being sent off moves as a caravan).
static func movement(s: OverworldState, kind: StringName, id: int, as_band: int = -1) -> Dictionary:
	return stat(s, MOVEMENT, kind, id, as_band)


## Any stat of any kind: {} for a gone entity or a stat the kind lacks.
static func stat(s: OverworldState, which: String, kind: StringName, id: int, as_band: int = -1) -> Dictionary:
	var r := s.rules
	match kind:
		COMMANDER:
			var row := s.commanders.row_of(id)
			if row < 0:
				return {}
			var t := s.commanders.tmpl[row]
			var column := _commander_column(r, which)
			return {} if column.is_empty() else _with_ground(s, s.commanders.plot[row], which,
				_base(r.commander_ids[t], r.cm_names[t], column[t]))
		BAND:
			var row := s.detachments.row_of(id)
			if row < 0:
				return {}
			var b := as_band if as_band >= 0 else band_of(s, row)
			var column := _band_column(r, which)
			return {} if column.is_empty() else _with_payload(s, row, b, which, _with_ground(s, s.detachments.plot[row], which,
				_base(r.band_ids[b], r.bd_names[b], column[b])))
		FEATURE:
			var row := s.features.row_of(id)
			if row < 0:
				return {}
			var t := s.features.tmpl[row]
			var column := _feature_column(r, which)
			return {} if column.is_empty() else _with_ground(s, s.features.plot[row], which,
				_base(r.feature_ids[t], r.hf_names[t], column[t]))
	return {}


## The rules column holding a kind's base values (empty = it has no such stat).
static func _commander_column(r: OverworldRules, which: String) -> PackedInt64Array:
	match which:
		SIGHT: return r.cm_sight
		SURVEY: return r.cm_survey
		MOVEMENT: return r.cm_mp
		CLAIM: return r.cm_claim
	return PackedInt64Array()


static func _band_column(r: OverworldRules, which: String) -> PackedInt64Array:
	match which:
		SIGHT: return r.bd_sight
		SURVEY: return r.bd_survey
		MOVEMENT: return r.bd_mp
	return PackedInt64Array()


static func _feature_column(r: OverworldRules, which: String) -> PackedInt64Array:
	match which:
		SIGHT: return r.hf_sight
		SURVEY: return r.hf_survey
	return PackedInt64Array()


## The value alone (0 for an unknown kind or a gone entity).
static func sight_of(s: OverworldState, kind: StringName, id: int) -> int:
	return int(sight(s, kind, id).get("value", 0))


static func movement_of(s: OverworldState, kind: StringName, id: int, as_band: int = -1) -> int:
	return int(movement(s, kind, id, as_band).get("value", 0))


static func survey_of(s: OverworldState, kind: StringName, id: int) -> int:
	return int(survey(s, kind, id).get("value", 0))


static func claim_of(s: OverworldState, commander_id: int) -> int:
	return int(stat(s, CLAIM, COMMANDER, commander_id).get("value", 0))


## Payload of detachment row `row` as band kind `band`, for one stat:
## {"value": capped sum, "terms": [...]}. Zero for a stat the kind does not
## list or a zero cap, so a garrison (no payload_stats) is unaffected.
static func payload(s: OverworldState, row: int, band: int, which: String) -> Dictionary:
	var r := s.rules
	var out := {"value": 0, "terms": []}
	var si := OverworldRules.BAND_STATS.find(which)
	if si < 0 or not r.bd_payload_stats[band].has(which):
		return out
	var cap := r.bd_caps[band][si]
	if cap <= 0:
		return out
	var terms: Array = out["terms"]
	var total := 0
	var did := s.detachments.id_at(row)
	for sid in Detachments.squads_of(s, did):
		var sq := s.squads.tmpl[s.squads.row_of(sid)]
		var amount := r.sq_ow[sq][si]
		if amount > 0:
			terms.append({"source": r.squad_ids[sq], "name": r.sq_names[sq], "amount": amount, "payload": true})
			total += amount
		for iid in WarChest.on_squad(s, sid):
			var irow := s.items.row_of(iid)
			var t := s.items.tmpl[irow]
			var per := r.it_ow[t][si] * s.items.qty[irow]
			if per > 0:
				terms.append({"source": r.item_ids[t], "name": r.it_names[t], "amount": per, "payload": true})
				total += per
	out["value"] = mini(total, cap)
	return out


## High ground: whoever looks from plot p sees further by the vantage of each
## feature there. Terms carry "ground": true.
static func _with_ground(s: OverworldState, p: int, which: String, base: Dictionary) -> Dictionary:
	if which != SIGHT:
		return base
	var r := s.rules
	for row in s.features_at(p):
		var t := s.features.tmpl[row]
		var more := r.hf_vantage[t]
		if more > 0:
			(base["terms"] as Array).append({"source": r.feature_ids[t], "name": r.hf_names[t], "amount": more, "ground": true})
			base["value"] = int(base["value"]) + more
	return base


static func _with_payload(s: OverworldState, row: int, band: int, which: String, base: Dictionary) -> Dictionary:
	var p := payload(s, row, band, which)
	if (p["terms"] as Array).is_empty():
		return base
	base["value"] = int(base["value"]) + int(p["value"])
	(base["terms"] as Array).append_array(p["terms"])
	return base


static func _base(source: String, name: String, amount: int) -> Dictionary:
	return {"value": amount, "terms": [{"source": source, "name": name, "amount": amount}]}
