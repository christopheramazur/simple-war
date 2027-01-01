class_name Mf1Switches
extends RefCounted
## The ruleset switches of Round MF1 (GDD 02 §2.16; sw-ln92.1). Each keeps
## today's behaviour until its prompt is built and prompt 11 (sw-ln92.10)
## changes the defaults. Systems read the compiled BattleRules field, never
## the ruleset.
##
## A value nobody has built yet is refused when the rules compile: a switch
## that silently did nothing would make every comparison with it a lie. The
## session that builds a value moves it out of UNBUILT.

const MOVEMENT_MODELS: Array[String] = ["anchor", "momentum"]
const AIM_MODELS: Array[String] = ["pattern", "persistent", "offsets"]

## "field=value" -> the bead that builds it.
const UNBUILT: Dictionary = {
	"coordination.enabled=true": "sw-ln92.9",
}


## What a value needs beside it: "set", other fields at these values, and
## "fill", objects whose numbers must be there. The rules refuse the value
## without them; a tool that offers the switch sets them along with it
## (WorkshopTuning.with_needs).
const NEEDS: Dictionary = {
	"fire.aim_model=persistent": {"set": {"fire.resolution": "projectile"}, "fill": ["fire.aim"]},
	"fire.aim_model=offsets": {"set": {"fire.resolution": "projectile"}, "fill": ["fire.aim", "fire.offsets"]},
	"fire.friendly_fire=true": {"set": {"fire.resolution": "projectile"}, "fill": ["fire.round_m"]},
	"fire.lane_discipline=true": {"set": {"fire.resolution": "projectile", "fire.friendly_fire": true, "fire.aim_model": "persistent"},
		"fill": ["fire.round_m", "fire.aim", "fire.lanes"]},
	"fire.squad_lanes=true": {"set": {"fire.resolution": "projectile", "fire.friendly_fire": true, "fire.aim_model": "persistent",
			"fire.lane_discipline": true, "movement.model": "momentum"},
		"fill": ["fire.round_m", "fire.aim", "fire.lanes", "fire.arrange", "movement"]},
	"movement.model=momentum": {"fill": ["movement"]},
	"bodies.blocking=true": {"set": {"movement.model": "momentum"}, "fill": ["movement", "bodies"]},
}


## Reads the switches of ruleset values `rs` into `r`.
static func compile(r: BattleRules, rs: Dictionary) -> void:
	var fire: Dictionary = rs.get("fire", {})
	r.movement_model = MOVEMENT_MODELS.find(_text(r, "movement.model", rs.get("movement", {}), "model", MOVEMENT_MODELS[0]))
	r.motion = MotionRules.compile(r, rs.get("movement", {})) if r.movement_model == 1 else null
	r.aim_model = AIM_MODELS.find(_text(r, "fire.aim_model", fire, "aim_model", AIM_MODELS[0]))
	r.aim = AimRules.compile(r, fire, rs.get("pool_defaults", {})) if r.aim_model >= 1 else null
	r.offsets = AimOffsets.compile(r, fire) if r.aim_model == 2 else null
	r.bodies_block = _flag(r, "bodies.blocking", rs.get("bodies", {}), "blocking")
	r.bodies = BodyRules.compile(r, rs)
	r.friendly_fire = _flag(r, "fire.friendly_fire", fire, "friendly_fire")
	r.round_size = DataSchema.to_fixed(fire.get("round_m", 0))
	if r.friendly_fire and str(fire.get("resolution", "")) != "projectile":
		r.errors.append("ruleset: fire.friendly_fire needs fire.resolution projectile")
	r.lane_discipline = _flag(r, "fire.lane_discipline", fire, "lane_discipline")
	r.lanes = LaneRules.compile(r, fire) if r.lane_discipline else null
	r.squad_lanes = SquadLaneRules.compile(r, fire) if _flag(r, "fire.squad_lanes", fire, "squad_lanes") else null
	r.coordination = _flag(r, "coordination.enabled", rs.get("coordination", {}), "enabled")


static func _text(r: BattleRules, field: String, d: Dictionary, key: String, fallback: String) -> String:
	var v := str(d.get(key, fallback))
	_check(r, field, v)
	return v


static func _flag(r: BattleRules, field: String, d: Dictionary, key: String) -> bool:
	var v := bool(d.get(key, false))
	_check(r, field, str(v))
	return v


static func _check(r: BattleRules, field: String, value: String) -> void:
	var bead: String = UNBUILT.get("%s=%s" % [field, value], "")
	if not bead.is_empty():
		r.errors.append("ruleset %s: '%s' is not built yet (%s)" % [field, value, bead])
