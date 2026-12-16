class_name BaseThing
extends RefCounted

signal changed(value: int)

static func make(n: int) -> BaseThing:
	return BaseThing.new()
