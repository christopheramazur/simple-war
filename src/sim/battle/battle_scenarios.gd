class_name BattleScenarios
extends RefCounted
## Compiles one battle scenario into BattleRules (GDD 03 §3.2): its tick rate,
## deployment mode, terrain (through BattleTerrains), zones, sides and their
## deployment areas, placed squads, and victory conditions. Writes only the
## rules it is given; BattleRules stays the facade.


static func compile(r: BattleRules, t: TemplateTable, sc: Dictionary) -> void:
	r.ticks_per_turn = Timing.at_least_one(sc["turn_s"], r.tps, "scenario turn_s", r.errors)
	r.deployment_open = sc.get("deployment", "open") != "fixed"
	if not BattleTerrains.compile_terrain(r, t, sc):
		return
	for rect: Dictionary in sc.get("terrain", []):
		BattleTerrains.fill(r.terrain, r.facing, r.width, r.height, rect, r.feature_ids.find(rect["feature"]), 0)
	for z: Dictionary in sc.get("zones", []):
		r.zone_ids.append(z["id"])
		r.zn_names.append(String(z.get("name", String(z["id"]).capitalize())))
		r.zn_x.append(DataSchema.to_fixed(z["x"]))
		r.zn_y.append(DataSchema.to_fixed(z["y"]))
		r.zn_radius.append(DataSchema.to_fixed(z["radius"]))
		r.zn_decay.append(int(z.get("decay", 10)))
		r.zn_threshold.append(int(z.get("threshold", 10)))
		r.zn_buffer.append(int(z.get("buffer", 10)))
		r.zn_vp.append(int(z.get("vp", 1)))
		r.zn_locked.append(1 if z.get("locked", false) else 0)
	for s: Dictionary in sc["sides"]:
		var d: Dictionary = s["deploy"]
		var squads := PackedInt64Array()
		for sid: String in s["squads"]:
			squads.append(r.squad_index(sid))
		r.sides.append({
			"player": int(s["player"]),
			"facing": int(s.get("facing", 0)) & Fixed.ANGLE_MASK,
			"deploy": PackedInt64Array([DataSchema.to_fixed(d["x"]), DataSchema.to_fixed(d["y"]), DataSchema.to_fixed(d["w"]), DataSchema.to_fixed(d["h"])]),
			"squads": squads,
			"placed": [],
		})
	compile_teams(r, sc.get("teams", []))
	compile_placed(r, sc.get("placed", []))
	var vic: Dictionary = sc["victory"]
	r.turn_limit = int(vic.get("turn_limit", 10))
	r.primary_influence = vic.get("primary", "influence") == "influence"
	r.primary_count_hp = r.primary_count_hp or vic.get("primary", "influence") == "count_then_hp"
	r.score_target = int(vic.get("score_target", 0))
	r.annihilation = vic.get("annihilation", true)
	r.withdrawal = vic.get("withdrawal", true)
	r.loser_hook = (sc.get("end_hooks", {}) as Dictionary).get("loser", "scatter")


## Scenario `placed` (sw-tdz, U1Q31): {side, squad, x, y, facing?, locked?}
## puts a squad of its side at a point. That is its automatic place, which
## the player may move in the deployment step unless `locked`. Refused: a
## side the scenario doesn't have, a squad its side doesn't list, a squad
## placed twice on one side, a point outside its side's area or with no cell
## the squad can enter there, and two entries on one cell. `facing` defaults
## to the side's. Called after the sides and the terrain are compiled.
static func compile_placed(r: BattleRules, list: Array) -> void:
	var cells := {}
	var seen := {}
	for p: Dictionary in list:
		var pl := int(p["side"])
		var what := "scenario '%s': placed squad '%s' on side %d" % [r.scenario_id, p["squad"], pl]
		var si := -1
		for i in r.sides.size():
			if int(r.sides[i]["player"]) == pl:
				si = i
		if si < 0:
			r.errors.append("%s: no side has player %d" % [what, pl])
			continue
		var side := r.sides[si]
		var st := r.squad_index(p["squad"])
		if not (side["squads"] as PackedInt64Array).has(st):
			r.errors.append("%s: the side does not list it" % what)
			continue
		var key := "%d|%d" % [pl, st]
		if seen.has(key):
			r.errors.append("%s: squad placed twice" % what)
			continue
		seen[key] = true
		var x := DataSchema.to_fixed(p["x"])
		var y := DataSchema.to_fixed(p["y"])
		var rect := side["deploy"] as PackedInt64Array
		if x < rect[0] or y < rect[1] or x > rect[0] + rect[2] or y > rect[1] + rect[3]:
			r.errors.append("%s: outside its side's deployment area" % what)
			continue
		if BattleDeploy.open_point_in(r, st, x, y, rect).is_empty():
			r.errors.append("%s: no cell the squad can enter in its side's area" % what)
			continue
		var cell := "%d,%d" % [Fixed.to_int_floor(x), Fixed.to_int_floor(y)]
		if cells.has(cell):
			r.errors.append("scenario '%s': two placed squads on cell %s" % [r.scenario_id, cell])
			continue
		cells[cell] = true
		(side["placed"] as Array).append({
			"squad": st, "x": x, "y": y,
			"facing": int(p.get("facing", side["facing"])) & Fixed.ANGLE_MASK,
			"locked": bool(p.get("locked", false)),
		})


## Scenario `sc` with team sheets from outside it (sw-l1su.47): each sheet
## ({"player", "team", "loadouts"?}) replaces its side's squads and the
## scenario's own team for that player; the other teams stay. A copy.
static func with_team_sheets(sc: Dictionary, sheets: Array) -> Dictionary:
	var out := sc.duplicate(true)
	var players := {}
	for sheet: Variant in sheets:
		if sheet is Dictionary and (sheet as Dictionary).has("player"):
			players[int(sheet["player"])] = true
	for side: Dictionary in out.get("sides", []):
		if players.has(int(side["player"])):
			side["squads"] = []
	var teams := []
	for entry: Dictionary in out.get("teams", []):
		if not players.has(int(entry["player"])):
			teams.append(entry)
	teams.append_array(sheets.duplicate(true))
	out["teams"] = teams
	return out


## Scenario `teams` (sw-l1su.11; arena 01 §3.2, §3.5, gap G1): each team sheet
## fills its side's squads with its creatures, in roster order. The battle
## then opens with the format's preview (ArenaPreview). Refused: teams without
## a format, a team whose player has no side, a side with both squads and a
## team, two teams for one side, and a team ArenaPreview.team_error refuses.
static func compile_teams(r: BattleRules, list: Array) -> void:
	if list.is_empty():
		return
	if r.format_id.is_empty():
		r.errors.append("scenario '%s': teams need a format" % r.scenario_id)
		return
	for entry: Dictionary in list:
		var pl := int(entry["player"])
		var what := "scenario '%s': team of player %d" % [r.scenario_id, pl]
		var side: Dictionary = {}
		for sd in r.sides:
			if int(sd["player"]) == pl:
				side = sd
		if side.is_empty():
			r.errors.append("%s: no side has that player" % what)
			continue
		if not (side["squads"] as PackedInt64Array).is_empty() or r.teams.has(pl):
			r.errors.append("%s: the side already lists squads or a team" % what)
			continue
		var team := PackedStringArray(entry["team"])
		var err := ArenaPreview.team_error(r, team)
		if not err.is_empty():
			r.errors.append("%s: %s" % [what, err])
			continue
		var loadouts: Array = []
		var bad := ""
		var raw: Variant = entry.get("loadouts", [])
		if typeof(raw) != TYPE_ARRAY or (raw as Array).size() > team.size():
			bad = "loadouts: one list per creature at most"
		else:
			for i in (raw as Array).size():
				var lo := PackedStringArray(raw[i]) if typeof(raw[i]) in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] else PackedStringArray()
				var why := Abilities.loadout_error(r, r.squad_index(team[i]), lo) if not lo.is_empty() else ""
				if not why.is_empty():
					bad = "loadouts[%d]: %s" % [i, why]
					break
				loadouts.append(lo)
		if not bad.is_empty():
			r.errors.append("%s: %s" % [what, bad])
			continue
		r.teams[pl] = team
		if not loadouts.is_empty():
			r.team_loadouts[pl] = loadouts
			side["loadouts"] = loadouts
		var squads := PackedInt64Array()
		for cid in team:
			squads.append(r.squad_index(cid))
		side["squads"] = squads
