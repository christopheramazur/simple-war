class_name OverworldSessionPersistence
extends RefCounted
## The session's saves and replays (sw-4upn.16, R8Q5). Static functions on
## an OverworldSession, which owns all the state.


static func save(s: OverworldSession) -> PackedByteArray:
	assert(s.clock.phase != PulseClock.Phase.EXECUTE, "OverworldSession.save: not during execute")
	var events := []
	for e in s.last_events:
		events.append(e.to_dict())
	var data := {
		"version": OverworldSession.SAVE_VERSION, "map": s.map_id, "seed": s.seed_value, "data_hash": s.data_hash,
		"clock_config": _saved_config(s), "inputs": s.input_log.duplicate(true),
		"hashes": s.turn_hashes.duplicate(), "state": s.state.snapshot(), "clock": s.clock.snapshot(),
		"last_events": events, "sight_log": s.state.sight_log.to_data(), "hash": s.state_hash_hex(),
		"battles": _battles_dict(s), "next_context": s._next_context,
		"opportunities": s._opportunities.duplicate(true), "telegraphs": s._telegraphs.duplicate(true), "band_history": s._band_history.duplicate(true),
	}
	return var_to_bytes(data).compress(FileAccess.COMPRESSION_GZIP)


static func load_save(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> OverworldSession:
	OverworldSession.last_error = ""
	var data: Variant = _decode(bytes)
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("version")) != TYPE_INT:
		OverworldSession.last_error = "unreadable save"
		return null
	if data["version"] != OverworldSession.SAVE_VERSION:
		OverworldSession.last_error = BattleSession.version_error(data["version"], OverworldSession.SAVE_VERSION)
		return null
	if data["data_hash"] != hash_hex:
		OverworldSession.last_error = "content differs from the save's (different mods or version)"
		return null
	var r := OverworldRules.compile(templates, data["map"], hash_hex)
	var s := OverworldSession.new()
	s._setup(templates, r, data["map"], data["seed"], hash_hex, OverworldSession._config_from(data["clock_config"]))
	s.state.restore(data["state"])
	s.clock.restore(data["clock"])
	s.input_log = data["inputs"]
	s.turn_hashes = data["hashes"]
	for e: Dictionary in data["last_events"]:
		s.last_events.append(SimEvent.from_dict(e))
	s.state.sight_log = OverworldSightLog.from_data(data.get("sight_log", {}))
	var bd: Dictionary = data.get("battles", {})
	for eid: int in bd:
		var b := OverworldBattles.from_dict(templates, hash_hex, bd[eid])
		if not (bd[eid] as Dictionary).has("arrivals") and s.clock.phase == PulseClock.Phase.PLANNING:
			OverworldBattles.plan_arrivals(s.state, b)  # a save from before C12
		s.battles[eid] = b
		s.bus.register_context(b.state)
	s._next_context = data.get("next_context", 100)
	s._opportunities = data.get("opportunities", {})
	s._telegraphs = data.get("telegraphs", {})
	s._band_history = data.get("band_history", {})
	if s.state_hash_hex() != data["hash"]:
		OverworldSession.last_error = "the saved state does not match its hash"
		return null
	return s


## The clock config as created (reaction_enabled as allowed, not as this
## turn has it).
static func _saved_config(s: OverworldSession) -> Dictionary:
	var d := OverworldSession._config_dict(s.clock.config)
	d["reaction_enabled"] = s._reactions_allowed
	return d


static func _battles_dict(s: OverworldSession) -> Dictionary:
	var out := {}
	for eid: int in s.battles:
		out[eid] = OverworldBattles.to_dict(s.battles[eid])
	return out


static func rebuild(bytes: PackedByteArray, templates: TemplateTable, hash_hex: String) -> OverworldSession:
	OverworldSession.last_error = ""
	var data: Variant = _decode(bytes)
	if typeof(data) != TYPE_DICTIONARY or data.get("data_hash") != hash_hex:
		OverworldSession.last_error = "unreadable save or different content"
		return null
	var s := OverworldSession.create(templates, hash_hex, data["map"], data["seed"], OverworldSession._config_from(data["clock_config"]))
	if s == null:
		return null
	s._expected = data["hashes"]
	s.replay_inputs(data["inputs"])
	s._expected = PackedStringArray()
	if s._diverged > 0:
		OverworldSession.last_error = "turn %d did not reproduce its recorded hash" % s._diverged
		return null
	if s.turn_hashes.size() != (data["hashes"] as PackedStringArray).size() or s.state_hash_hex() != data["hash"]:
		OverworldSession.last_error = "inputs did not reproduce the saved state"
		return null
	return s


static func replay_inputs(s: OverworldSession, inputs: Array) -> void:
	var was := s.locked
	s.locked = false
	_replay(s, inputs)
	s.locked = was


static func _replay(s: OverworldSession, inputs: Array) -> void:
	for i: Dictionary in inputs:
		var p: Variant = i["payload"]
		match i["kind"]:
			"route":
				OverworldSessionInputs.set_route(s, i["player"], p["commander"], p["plots"])
			"activity":
				OverworldSessionInputs.set_activity(s, i["player"], p["commander"], p["activity"], p.get("option", ""))
			"owner_action":
				OverworldSessionInputs.set_owner_action(s, i["player"], p["feature"], p["action"], p.get("option", ""))
			"answer":
				OverworldSessionInputs.answer_offer(s, i["player"], p["feature"], p["choice"])
			"drop":
				OverworldSessionInputs.set_drop_off(s, i["player"], p["commander"], p["step"], p["plot"])
			"output":
				OverworldSessionInputs.set_output(s, i["player"], p["feature"], p["option"])
			"supply":
				OverworldSessionInputs.set_supply_line(s, i["player"], p["feature"], p["plot"], p["commander"])
			"rally":
				OverworldSessionInputs.rally(s, i["player"], p["detachment"], p["plot"], p["commander"])
			"convoy_route":
				OverworldSessionInputs.set_convoy_route(s, i["player"], p["detachment"], p["plots"])
			"equip":
				OverworldSessionInputs.equip(s, i["player"], p["commander"], p["item"], p["squad"], p["count"])
			"unequip":
				OverworldSessionInputs.unequip(s, i["player"], p["commander"], p["item"], p["count"])
			"give":
				OverworldSessionInputs.give_item(s, i["player"], p["from"], p["item"], p["count"], p["to"])
			"take":
				OverworldSessionInputs.take_items(s, i["player"], p["commander"], p["detachment"])
			"transfer":
				OverworldSessionInputs.transfer_squad(s, i["player"], p["squad"], p["to"])
			"battleforce":
				OverworldSessionInputs.set_battleforce(s, i["player"], p["commander"], p["preset"], p["squads"], p["lead"])
			"battle_orders":
				OverworldSessionInputs.submit_battle_orders(s, i["player"], p["engagement"], p["orders"])
			"battle_deploy":
				# A draft for a battle that is gone by now is refused here and
				# never logged, so it leaves no effect on replay.
				OverworldSessionInputs.submit_battle_deployment(s, i["player"], p["engagement"], p["placements"])
			"reinforce":
				OverworldSessionInputs.reinforce(s, i["player"], p["commander"], p["squad"], p.get("place", {}))
			"arrival":
				OverworldSessionInputs.submit_arrival(s, i["player"], p["engagement"], p["placements"])
			"leave":
				OverworldSessionInputs.leave_battle(s, i["player"], p["commander"])
			"reaction":
				OverworldSessionInputs.submit_reaction(s, i["player"], p["engagement"], p["squad"], p["reaction"], p["trigger"])
			"preset":
				OverworldSessionInputs.save_preset(s, i["player"], p["name"], p["prefer"], p["avoid"])
			"dialogue_begin":
				OverworldSessionInputs.dialogue_begin(s, i["player"], p)
			"dialogue":
				OverworldSessionInputs.dialogue_pick(s, i["player"], p["dialogue"], p["choice"])
			"ready":
				OverworldSessionInputs.ready(s, i["player"])
			"advance":
				OverworldSessionInputs.advance(s, p)


static func _decode(bytes: PackedByteArray) -> Variant:
	var raw := bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	if raw.is_empty():
		return null
	return bytes_to_var(raw)
