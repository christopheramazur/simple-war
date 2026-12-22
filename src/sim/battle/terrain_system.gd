class_name TerrainSystem
extends SimSystem
## Runs first every tick (arena 05 R9.1, sw-l1su.25): overlay records that
## expire, then demolition (ArenaTerrain.tick). Does nothing while the
## overlay is empty, so a battle without runtime terrain is unchanged.


func system_name() -> StringName:
	return &"terrain"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	if not state.terrain_overlay.is_empty():
		ArenaTerrain.tick(state)
