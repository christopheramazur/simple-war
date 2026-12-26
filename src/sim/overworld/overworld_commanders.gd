class_name OverworldCommanders
extends SoaTable
## One row per commander on the overworld (GDD 02 §2.3, §2.9).
## Files that write its columns (linted by tests/sim/test_column_writers.gd):
## Writers: overworld_activities.gd, overworld_movement.gd, overworld_orders.gd, triggers.gd

var player := PackedInt64Array()      ## owning player
var tmpl := PackedInt64Array()        ## OverworldRules commander index
var plot := PackedInt64Array()        ## current plot
## Movement points banked last turn, usable this turn only (R6Q11).
var banked := PackedInt64Array()
## Engagement ID the commander is held in, -1 = free to move.
var engagement := PackedInt64Array()
## Plot the commander stepped onto its battle tile from (sw-2080.1, U1Q36):
## the zone a late-joining side gets is the edge on that side. -1 = none.
var entry := PackedInt64Array()


func _init() -> void:
	super(&"commander")
	for c: StringName in [&"player", &"tmpl", &"plot", &"banked"]:
		declare(c, 0)
	declare(&"engagement", -1)
	declare(&"entry", -1)
