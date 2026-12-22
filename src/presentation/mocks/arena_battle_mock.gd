extends RefCounted
## Mock: the Creature Arena battle step (sw-l1su.52) after four turns of a
## Double: both lineups with HP, the orders for the next turn, the field.
## Render with `hx godot mock res://src/presentation/mocks/arena_battle_mock.gd`.

const RECRUIT := preload("res://src/presentation/mocks/arena_recruit_mock.gd")


static func build() -> Control:
	return RECRUIT.build(true)
