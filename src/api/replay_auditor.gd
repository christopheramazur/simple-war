class_name ReplayAuditor
extends RefCounted
## Headless auditor for ranked results (GDD 04 §4.6, sw-5x6.4). It re-simulates
## a recorded match from its inputs on the current content (MatchReplay), so a
## claimed result can be checked against what the replay actually does:
## every turn's state hash must reproduce, the content hash must match, and the
## claim's turns, seed and data_hash must agree with the replay.
## Transport-free: the serverless service decides which results to audit
## (sampled or disputed) and calls these functions.

## Re-simulates the recording in `folder`. Returns
## {ok: bool, reason: String, turns: int, seed: int, data_hash: String,
##  diverged_turn: int}. `reason` is "" when the replay is clean.
static func audit(folder: String) -> Dictionary:
	var out := {"ok": false, "reason": "", "turns": 0, "seed": 0, "data_hash": "", "diverged_turn": -1}
	var r := MatchReplay.open(folder)
	if r == null:
		out["reason"] = "unopenable: " + MatchReplay.last_error
		return out
	out["seed"] = r.session.seed_value
	out["data_hash"] = r.session.data_hash
	while r.step():
		pass
	out["turns"] = r.turns()
	out["diverged_turn"] = r.diverged_turn
	if r.diverged_turn >= 0:
		out["reason"] = "turn %d did not reproduce its recorded hash" % r.diverged_turn
	elif not r.at_end():
		out["reason"] = "the recording ends before its last turn resolves"
	else:
		out["ok"] = true
	return out


## Compares a submitted result (ResultsService keys: turns, seed, data_hash)
## with an audit() report. Returns "" when they agree, else the first mismatch.
static func check_claim(claim: Dictionary, report: Dictionary) -> String:
	if not report.get("ok", false):
		return "replay failed: %s" % report.get("reason", "")
	if int(claim.get("turns", -1)) != int(report["turns"]):
		return "turns differ: claimed %s, replay %d" % [claim.get("turns", "?"), report["turns"]]
	if int(claim.get("seed", -1)) != int(report["seed"]):
		return "seed differs: claimed %s, replay %d" % [claim.get("seed", "?"), report["seed"]]
	if String(claim.get("data_hash", "")) != String(report["data_hash"]):
		return "data_hash differs from the replay's content"
	return ""


## Deterministic sample: whether the match `match_id` is picked for audit at
## `permille` per thousand (0-1000). Anyone can recompute the same choice from
## the id, so the sample cannot be steered by the submitter.
static func sampled(match_id: String, permille: int) -> bool:
	if permille <= 0:
		return false
	if permille >= 1000:
		return true
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(match_id.to_utf8_buffer())
	var d := h.finish()
	var n := (d[0] << 24) | (d[1] << 16) | (d[2] << 8) | d[3]
	return n % 1000 < permille
