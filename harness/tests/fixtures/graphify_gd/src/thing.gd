class_name Thing
extends BaseThing

const Helper = preload("res://src/base_thing.gd")
enum Kind { SMALL, LARGE }

var owner_thing: BaseThing

class Part extends RefCounted:
	func spin() -> void:
		pass

func run(other: BaseThing) -> int:
	helper_step()
	self.helper_step()
	BaseThing.make(2)
	print("built-ins are skipped")
	return Kind.SMALL

func helper_step() -> void:
	changed.emit(1)
