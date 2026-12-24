extends RefCounted
## Mock: the Creature Arena recruit window (sw-l1su.52) with Cindermole
## chosen and a lineup of three for a Double. Render with
## `hx godot mock res://src/presentation/mocks/arena_recruit_mock.gd`.
## arena_battle_mock.gd shows the battle step (build(true)).

const SCENE := "res://src/presentation/arena/creature_arena.tscn"


static func build(battle: bool = false) -> Control:
	var a: CreatureArena = load(SCENE).instantiate()
	a.custom_minimum_size = Vector2(1280, 720)
	a.ready.connect(func() -> void:
		a.seed_value = 5
		a.set_format("format_2v2")
		for id: String in ["cindermole", "tidewisp", "mossbound"]:
			a.recruit(id)
		a.select("cindermole")
		if battle:
			a.start_battle()
			for i in 4:
				a.battle.fight_turn()
				a.battle.finish_playback()
			a.battle.hide_end())
	return a
