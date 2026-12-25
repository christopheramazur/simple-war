class_name SimEvent
extends RefCounted
## One simulation event. Systems write events; they never call each other or
## touch another context's state. GDD 04 §4.3, R6Q19.

## Event type, e.g. &"entity_spawned", &"transfer_requested".
var type: StringName
## Payload. Values must be ints, StringNames, Strings or nested Arrays /
## Dictionaries of those (no floats), so events hash and serialise identically.
var data: Dictionary
## ID of the context that produced the event (0 = the bus itself).
var source: int = 0
## Emission order within (source, channel). Assigned by the producer.
var seq: int = 0
## Sim tick of the source context when emitted.
var tick: int = 0
## When inside its tick, in the context's own unit, for contexts that resolve
## a tick along a timeline (the overworld: movement points spent, or
## OverworldTurn.AFTER_MOVEMENT). 0 otherwise. For playback only.
var at: int = 0


func _init(event_type: StringName = &"", payload: Dictionary = {}) -> void:
	type = event_type
	data = payload


func to_dict() -> Dictionary:
	return {"type": type, "data": data, "source": source, "seq": seq, "tick": tick, "at": at}


static func from_dict(d: Dictionary) -> SimEvent:
	var e := SimEvent.new(d["type"], d["data"])
	e.source = d["source"]
	e.seq = d["seq"]
	e.tick = d["tick"]
	e.at = int(d.get("at", 0))
	return e
