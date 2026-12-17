+++
id = "main-scene"
order = 15
fixed = false
+++
## 1. Main scene
`res://src/presentation/main_menu/main_menu.tscn`: Story (the Angelfall slice, `src/presentation/angelfall/angelfall.tscn`, M4) Skirmish against an AI controller profile on a skirmish map, Creature Arena (`src/presentation/arena/creature_arena.tscn`: recruit a lineup of creatures, then fight an AI handler turn by turn), the Map editor (the War Data screen on its Maps tab), or the arena workshop (Tools): the behaviour workshop listing only the arena scenarios (`component` "arena"). Options (display and turn playback, saved in `user://settings.cfg`) open from the menu and the war room. The replay viewer, the war room demo and the battle screen (`src/presentation/battle/battle_screen.tscn`: one battle on a BattleSession against the AI; the war room hosts the same screen for its battles) run standalone (F6).
