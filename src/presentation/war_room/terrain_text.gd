class_name TerrainText
extends RefCounted
## What a battle terrain feature does, in words, from the compiled rules
## (BattleRules: the feature table the simulation reads), never from the
## data alone, so the words are what the game does (sw-l1su.92). Used by the
## battlefield legend's tooltips and a creature's ground tag.


## Tooltip for feature `fi` of `r`: {title, text}. `label` is its name.
static func describe(r: BattleRules, fi: int, label: String) -> Dictionary:
	var bits := PackedStringArray()
	if fi < 0 or r == null or fi >= r.feature_ids.size():
		return {"title": label, "text": ""}
	var cost := r.f_cost_default(fi)
	if r.f_impassable[fi] == 1 or cost == 0:
		bits.append("Nothing can walk through it.")
	elif cost > 100:
		bits.append("Slow going: crossing it takes %d%% of the normal time." % cost)
	elif cost < 100:
		bits.append("Fast going: crossing it takes %d%% of the normal time." % cost)
	else:
		bits.append("Open going: normal speed.")
	var spread := _profile_spread(r, fi)
	if not spread.is_empty():
		bits.append(spread)
	var los := int(r.f_blocks_los[fi])
	if los > BattleRules.LOS_DEPTH:
		bits.append("Blocks sight and shots.")
	elif los > 0:
		bits.append("Thins sight: %d cells of it in a row block a line of sight." % (BattleRules.LOS_DEPTH + 1))
	if int(r.f_cover_evasion[fi]) > 0:
		bits.append("Cover: a unit in it takes %d%% less damage from each hit." % int(r.f_cover_evasion[fi]))
	if int(r.f_concealment[fi]) > 0:
		bits.append("Concealment: a unit in it is %d%% harder to spot." % int(r.f_concealment[fi]))
	if int(r.f_hp[fi]) > 0:
		var then := ""
		var b := int(r.f_breaks_to[fi])
		if b >= 0 and b < r.feature_ids.size():
			then = ", then becomes %s" % String(r.feature_ids[b]).replace("_", " ")
		bits.append("Breaks after %d damage%s." % [int(r.f_hp[fi]), then])
	if int(r.f_life_turns[fi]) > 0:
		bits.append("Lasts %d turns once made." % int(r.f_life_turns[fi]))
	return {"title": label, "text": " ".join(bits)}


## "Some bodies cross it at 60-170%." when movement profiles differ on it.
static func _profile_spread(r: BattleRules, fi: int) -> String:
	var n := r.feature_ids.size()
	if n <= 0 or r.mv_cost.size() < n * 2:
		return ""
	var lo := 1 << 30
	var hi := -1
	for p in r.mv_cost.size() / n:
		var c := int(r.mv_cost[p * n + fi])
		lo = mini(lo, c)
		hi = maxi(hi, c)
	if hi <= lo:
		return ""
	return "Bodies differ here: from %s to %s of the normal time." % [_pct(lo), _pct(hi)]


static func _pct(c: int) -> String:
	return "impassable" if c == 0 else "%d%%" % c


## A short tag for cell `i` of `r` showing feature `fi` (placed terrain
## included, as the caller reads it): "Mud · L2" (sw-l1su.92). `names`:
## feature id -> name.
static func cell_tag(r: BattleRules, fi: int, i: int, names: Dictionary) -> String:
	if r == null or i < 0 or i >= r.width * r.height:
		return ""
	var id := String(r.feature_ids[fi]) if fi >= 0 and fi < r.feature_ids.size() else ""
	var out := String(names.get(id, id.replace("_", " ").capitalize()))
	if r.elevation and i < r.elev.size() and int(r.elev[i]) > 0:
		out += " · L%d" % int(r.elev[i])
	return out


## Whether cell `i` showing feature `fi` changes nothing for whoever stands
## there: level, normal speed for every body, no cover, nothing hidden.
static func plain(r: BattleRules, fi: int, i: int) -> bool:
	if r.elevation and i < r.elev.size() and int(r.elev[i]) > 0:
		return false
	if fi < 0:
		return true
	var n := r.feature_ids.size()
	for p in r.mv_cost.size() / n:
		if int(r.mv_cost[p * n + fi]) != 100:
			return false
	return r.f_cost_default(fi) == 100 and r.f_impassable[fi] == 0 and int(r.f_blocks_los[fi]) == 0 \
		and int(r.f_cover_evasion[fi]) == 0 and int(r.f_concealment[fi]) == 0


## Feature id -> display name, for every feature template.
static func names_of(t: TemplateTable) -> Dictionary:
	var out := {}
	for id in t.ids():
		if t.kind_of(id) == "feature":
			out[id] = String(t.values_of(id).get("name", id))
	return out
