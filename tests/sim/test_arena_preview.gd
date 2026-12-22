extends GutTest
## Team preview, picks, leads and moves revealed on first use (sw-l1su.11;
## arena 01 §1.2, §2.3, §2.4, build step 6, gaps G1 and G2). Tests B1 (the
## preview hides moves and stats; a used move shows), B2 (lead selection, the
## timeout default, replays) and B3 (preview validation). Also: creatures
## compile into one-unit squads after the core templates, so core battles hash
## as before with the arena package loaded.

const ONE := Fixed.ONE
const BENCH := BattleSquads.BENCH

static var _loader: PackageLoader
static var _core: PackageLoader


func _l() -> PackageLoader:
	if _loader == null:
		_loader = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core", "res://data/packages/arena"]))
	return _loader


func _core_only() -> PackageLoader:
	if _core == null:
		_core = PackageLoader.load_dirs(PackedStringArray(["res://data/packages/core"]))
	return _core


func _session(scenario: String = "arena_team_2v2", config: ClockConfig = null) -> BattleSession:
	var s := BattleSession.create(_l().templates, _l().data_hash, scenario, 11, config)
	assert_not_null(s, "the team scenario compiles")
	return s


func _timed() -> ClockConfig:
	var c := ClockConfig.new()
	c.untimed = false
	return c


func _card(obs: Dictionary, player: int, creature: String) -> Dictionary:
	for t: Dictionary in obs["teams"]:
		if t["player"] == player:
			for c: Dictionary in t["cards"]:
				if c["creature"] == creature:
					return c
	return {}


func _team(obs: Dictionary, player: int) -> Dictionary:
	for t: Dictionary in obs["teams"]:
		if t["player"] == player:
			return t
	return {}


## creature ID -> slot of `player`'s team creatures.
func _slots(s: BattleSession, player: int) -> Dictionary:
	var out := {}
	var by := ArenaPreview.squads_of(s.state, player)
	for cid: String in by:
		out[cid] = s.state.squads.slot[s.state.squads.row_of(by[cid])]
	return out


func _sid(s: BattleSession, player: int, creature: String) -> int:
	return ArenaPreview.squads_of(s.state, player)[creature]


func _events(s: BattleSession, type: StringName) -> Array:
	var out := []
	for e in s.state.turn_log:
		if e.type == type:
			out.append(e.data)
	return out


func _finish_turn(s: BattleSession) -> void:
	for _i in 6:
		s.ready(1)
		s.ready(2)
		if s.phase_name() == "PLANNING" or s.is_over():
			break


# --- creatures as squads (G1) ---------------------------------------------------

## A creature is a one-unit squad template with its own hp and Value, after
## every core squad and unit (no core index moves).
func test_creatures_compile_after_the_core_templates() -> void:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	assert_true(r.is_valid(), "; ".join(r.errors))
	var core := BattleRules.compile(_core_only().templates, "duel_crossroads")
	var st := r.squad_index("cindermole")
	assert_true(st >= core.squad_ids.size(), "creature squads follow the core squads")
	for i in core.squad_ids.size():
		assert_eq(r.squad_ids[i], core.squad_ids[i], "core squad index %d unchanged" % i)
	for i in core.unit_ids.size():
		assert_eq(r.unit_ids[i], core.unit_ids[i], "core unit index %d unchanged" % i)
	assert_eq(r.sq_members[st].size(), 1, "one unit")
	assert_eq(r.ut_hp[r.sq_members[st][0]], 60 * ONE, "the creature's hp")
	assert_eq(r.sq_value[st], 4, "the creature's Value")
	assert_eq(r.creature_of[st]["element"], "ember")
	assert_eq(r.creature_of[st]["strike"], "cinder_puff", "the first damaging move")
	assert_eq(r.creature_of[r.squad_index("tidewisp")]["strike"], "tide_lash")


## A core battle hashes the same with the arena package loaded.
func test_core_battles_stay_hash_equal() -> void:
	var a := BattleSession.create(_core_only().templates, _core_only().data_hash, "duel_crossroads", 7)
	var b := BattleSession.create(_l().templates, _l().data_hash, "duel_crossroads", 7)
	assert_eq(a.state.state_hash(), b.state.state_hash(), "at the start")
	for s: BattleSession in [a, b]:
		_finish_turn(s)
		_finish_turn(s)
	assert_eq(a.state.state_hash(), b.state.state_hash(), "after two turns")
	assert_eq(a.phase_name(), "PLANNING", "a core battle has no preview")


## Team sheets fill the sides in roster order; the battle opens in the preview
## with every creature on the bench; orders wait for Turn 1.
func test_teams_fill_the_sides_and_open_the_preview() -> void:
	var s := _session()
	assert_eq(s.phase_name(), "PREVIEW")
	assert_true(s.state.previewing)
	var slots := _slots(s, 1)
	assert_eq(slots.size(), 4, "every team creature is built")
	for cid: String in slots:
		assert_eq(slots[cid], BENCH, "%s waits on the bench" % cid)
	assert_eq(s.observe(1)["phase"], "PREVIEW")
	var errs := s.submit_orders(1, [{"squad": _sid(s, 1, "cindermole"), "type": "hold"}])
	assert_false(errs.is_empty(), "no orders in the preview")
	errs = s.submit_handler(1, [{"type": "forfeit"}])
	assert_false(errs.is_empty(), "no handler commands in the preview")


# --- B1: the preview hides moves and stats; a used move shows -------------------

func test_b1_preview_shows_names_elements_value_not_moves_or_stats() -> void:
	var s := _session()
	var obs := s.observe(2)
	var theirs := _team(obs, 1)
	assert_eq(theirs["count"], 4, "how many creatures the opponent brings")
	var c := _card(obs, 1, "cindermole")
	assert_eq(c["name"], "Cindermole")
	assert_eq(c["element"], "ember")
	assert_eq(c["value"], 4)
	assert_eq(c["moves"], [], "the opponent's moves are hidden")
	for key in ["hp_max", "hp_lost", "squad", "slot", "revealed"]:
		assert_false(c.has(key), "no '%s' on an opponent's card" % key)
	for sq: Dictionary in obs["squads"]:
		assert_eq(sq["player"], 2, "no opponent squad is shown in the preview")
	var mine := _card(obs, 2, "shellguard")
	assert_eq(mine["moves"], ["burrow_strike", "mend_pulse"], "own moves all show")
	assert_true(mine.has("hp_max"), "own stats show")


## After the preview, a creature that fires uses its strike move: the move shows
## on its card for the opponent from then on.
func test_b1_a_used_move_is_revealed() -> void:
	var s := _session()
	s.ready(1)
	s.ready(2)
	assert_eq(s.phase_name(), "PLANNING", "Turn 1 starts")
	var mine := _sid(s, 1, "cindermole")
	var target := _sid(s, 2, "shellguard")
	var fired := false
	var trow := s.state.squads.row_of(target)
	for _t in 8:
		# Attack-move on the target's ground (sw-l1su.30): with elevation on,
		# the arena field's hill hides the two sides' stands from each other,
		# so the lead closes until it sees the target, then fires.
		s.submit_orders(1, [{"squad": mine, "type": "attack_move", "x": s.state.squads.cx[trow], "y": s.state.squads.cy[trow]}])
		_finish_turn(s)
		for e: Dictionary in _events(s, &"squad_fired"):
			if e["squad"] == mine:
				fired = true
		if fired or s.is_over():
			break
	assert_true(fired, "the lead fires within a few turns")
	var c := _card(s.observe(2), 1, "cindermole")
	assert_eq(c["moves"], ["cinder_puff"], "the used move shows; the other stays hidden")
	assert_eq(_card(s.observe(1), 1, "cindermole")["revealed"], ["cinder_puff"])
	assert_eq(_card(s.observe(2), 1, "mossbound")["moves"], [], "a benched creature that never fired shows nothing")


# --- B2: lead selection ---------------------------------------------------------

func test_b2_leads_take_slots_in_order_at_their_stands() -> void:
	var s := _session()
	assert_eq(s.submit_picks(1, {"lead": ["mossbound", "cindermole"]}), PackedStringArray())
	s.ready(1)
	assert_eq(s.phase_name(), "PREVIEW", "the preview waits for both handlers")
	s.ready(2)
	assert_eq(s.phase_name(), "PLANNING")
	var slots := _slots(s, 1)
	assert_eq(slots["mossbound"], 1, "the first lead is slot 1")
	assert_eq(slots["cindermole"], 2)
	assert_eq(slots["tidewisp"], BENCH)
	assert_eq(slots["shellguard"], BENCH)
	var row := s.state.squads.row_of(_sid(s, 1, "mossbound"))
	assert_eq(s.state.squads.cx[row], 18 * ONE + ONE / 2, "the lead stands on slot 1's stand (18, 30 on arena_vale)")
	assert_eq(s.state.squads.cy[row], 30 * ONE + ONE / 2)
	# Player 2 did not pick: the default is the first two in roster order, on
	# the mirrored stands.
	var theirs := _slots(s, 2)
	assert_eq(theirs["shellguard"], 1)
	assert_eq(theirs["mossbound"], 2)
	var row2 := s.state.squads.row_of(_sid(s, 2, "shellguard"))
	assert_eq(s.state.squads.cx[row2], 101 * ONE + ONE / 2, "side 2 takes the half-turn")
	assert_eq(s.state.squads.cy[row2], 49 * ONE + ONE / 2)
	var picks := _events(s, &"preview_pick")
	assert_eq(picks.size(), 2, "both picks become public at the end")
	assert_false(picks[0]["default"])
	assert_true(picks[1]["default"])


## On timeout the default applies: the first `active` creatures in roster order.
func test_b2_timeout_default_is_roster_order() -> void:
	var s := _session("arena_team_2v2", _timed())
	assert_eq(s.observe(1)["remaining_ms"], 60000, "the format's preview timer")
	s.advance(59999)
	assert_eq(s.phase_name(), "PREVIEW")
	s.advance(1)
	assert_eq(s.phase_name(), "PLANNING", "the timer ends the preview")
	var slots := _slots(s, 1)
	assert_eq(slots["cindermole"], 1)
	assert_eq(slots["tidewisp"], 2)
	var defaults := s.input_log.filter(func(i: Dictionary) -> bool: return i["kind"] == "preview_default")
	assert_eq(defaults.size(), 2, "each default is logged")


## Picks are hidden until the preview ends; the save and the rebuilt replay
## give the same starting slots and hash.
func test_b2_picks_are_hidden_saved_and_replayed() -> void:
	var s := _session()
	s.submit_picks(1, {"lead": ["shellguard", "tidewisp"]})
	s.ready(1)
	var obs := s.observe(2)
	assert_eq(_events(s, &"preview_pick"), [], "no pick is public in the preview")
	for c: Dictionary in _team(obs, 1)["cards"]:
		assert_false(c.has("slot"), "no slot shows for the opponent")
	var mid := s.save()
	var loaded := BattleSession.load_save(mid, _l().templates, _l().data_hash)
	assert_not_null(loaded, BattleSession.last_error)
	assert_eq(loaded.phase_name(), "PREVIEW")
	for x: BattleSession in [s, loaded]:
		x.submit_picks(2, {"lead": ["tidewisp", "cindermole"]})
		x.ready(2)
	assert_eq(loaded.state.state_hash(), s.state.state_hash(), "the loaded save ends the preview alike")
	_finish_turn(s)
	var rebuilt := BattleSession.rebuild(s.save(), _l().templates, _l().data_hash)
	assert_not_null(rebuilt, BattleSession.last_error)
	assert_eq(rebuilt.state.state_hash(), s.state.state_hash())
	assert_eq(_slots(rebuilt, 1)["shellguard"], 1)
	assert_eq(_slots(rebuilt, 2)["tidewisp"], 1)


# --- B3: preview validation -----------------------------------------------------

func test_b3_team_and_pick_validation() -> void:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	var team := PackedStringArray(["cindermole", "tidewisp", "mossbound", "shellguard"])
	assert_eq(ArenaPreview.team_error(r, team), "")
	assert_string_contains(ArenaPreview.team_error(r, PackedStringArray(["cindermole"])), "below")
	assert_string_contains(ArenaPreview.team_error(r, PackedStringArray(["cindermole", "cindermole"])), "twice")
	assert_string_contains(ArenaPreview.team_error(r, PackedStringArray(["cindermole", "rifle_squad"])), "not a creature")
	assert_eq(ArenaPreview.pick_error(r, team, {"lead": ["tidewisp", "cindermole"]}), "")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"lead": ["cindermole", "cindermole"]}), "twice")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"lead": ["cindermole", "voltrill"]}), "not in the roster")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"lead": ["cindermole"]}), "needs 2")
	assert_string_contains(ArenaPreview.pick_error(r, team, {}), "missing")
	assert_string_contains(ArenaPreview.pick_error(r, team, []), "object")
	assert_string_contains(ArenaPreview.pick_error(r, team,
		{"roster": ["cindermole", "tidewisp"], "lead": ["cindermole", "tidewisp"]}), "no pick")
	assert_eq(ArenaPreview.default_pick(r, team)["lead"], PackedStringArray(["cindermole", "tidewisp"]))


## With picking on, the roster is chosen and a lead must come from it; a
## creature left out of the roster leaves the battle.
func test_b3_pick_formats_choose_the_roster() -> void:
	var r := BattleRules.compile(_l().templates, "arena_team_2v2", _l().data_hash)
	r.preview_pick = true
	r.format_roster = 3
	var team := PackedStringArray(["cindermole", "tidewisp", "mossbound", "shellguard"])
	assert_eq(ArenaPreview.pick_error(r, team, {"roster": ["shellguard", "tidewisp", "cindermole"], "lead": ["tidewisp", "shellguard"]}), "")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"lead": ["tidewisp", "shellguard"]}), "roster is missing")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"roster": ["shellguard", "tidewisp"], "lead": ["tidewisp", "shellguard"]}), "needs 3")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"roster": ["shellguard", "tidewisp", "cindermole"], "lead": ["tidewisp", "mossbound"]}), "not in the roster")
	assert_string_contains(ArenaPreview.pick_error(r, team, {"roster": ["shellguard", "voltrill", "cindermole"], "lead": ["shellguard", "cindermole"]}), "not in the team")
	assert_eq(ArenaPreview.default_pick(r, team)["roster"], PackedStringArray(["cindermole", "tidewisp", "mossbound"]))


## A refused pick is refused whole and the default applies at the end, unless
## a valid pick follows it.
func test_b3_a_refused_pick_gets_the_default() -> void:
	var s := _session()
	s.submit_picks(1, {"lead": ["mossbound", "shellguard"]})
	var errs := s.submit_picks(1, {"lead": ["mossbound", "mossbound"]})
	assert_false(errs.is_empty(), "a duplicate lead is refused")
	s.ready(1)
	s.ready(2)
	var slots := _slots(s, 1)
	assert_eq(slots["cindermole"], 1, "the refused handler gets the default")
	assert_eq(slots["tidewisp"], 2)
	assert_eq(slots["mossbound"], BENCH)
	assert_true(s.submit_picks(1, {"lead": ["cindermole", "tidewisp"]}).size() > 0, "no picks after the preview")


## Scenario-level team errors refuse the battle.
func test_b3_a_bad_team_refuses_the_battle() -> void:
	var r := BattleRules.new()
	r.scenario_id = "t"
	r.format_id = "format_2v2"
	r.format_active = 2
	r.format_brought = 6
	r.sides.append({"player": 1, "facing": 0, "squads": PackedInt64Array(), "placed": []})
	BattleScenarios.compile_teams(r, [{"player": 1, "team": ["cindermole"]}, {"player": 3, "team": []}])
	assert_eq(r.errors.size(), 2, "; ".join(r.errors))
	var nf := BattleRules.new()
	nf.scenario_id = "t"
	BattleScenarios.compile_teams(nf, [{"player": 1, "team": ["cindermole"]}])
	assert_string_contains(nf.errors[0], "need a format")
