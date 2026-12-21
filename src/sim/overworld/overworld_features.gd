class_name OverworldFeatures
extends SoaTable
## One row per feature on a plot (GDD 02 §2.9). Features come from map
## generation, player activity and natural events, so they spawn and despawn
## during play. A plot holds at most one of each feature template.
## Files that write its columns (linted by tests/sim/test_column_writers.gd):
## Writers: convoys.gd, overworld_battles.gd, overworld_movement.gd, overworld_turn.gd, triggers.gd

var plot := PackedInt64Array()   ## plot index (row * width + col)
var tmpl := PackedInt64Array()   ## OverworldRules feature index
var owner := PackedInt64Array()  ## controlling player, 0 = neutral
## 1 = its guard was beaten (the feature stays unguarded).
var cleared := PackedInt64Array()
## Selected production option (index into its `produces`).
var output := PackedInt64Array()
## Turns of production towards the next squad.
var progress := PackedInt64Array()
## Turn a dispersed guard returns on (-1 = not dispersed).
var returns := PackedInt64Array()


func _init() -> void:
	super(&"hex_feature")
	declare(&"plot", 0)
	declare(&"tmpl", 0)
	declare(&"owner", 0)
	# 1 = its guard was beaten: the feature is unguarded from then on.
	declare(&"cleared", 0)
	declare(&"output", 0)
	declare(&"progress", 0)
	declare(&"returns", -1)


# --- owned rows: a derived cache ---------------------------------------------
# A large map has over 100,000 features and a handful with an owner, and sight
# asks for those on every step a commander takes.

var _owned := PackedInt64Array()
var _owned_known: bool = false


## Rows with an owner, ascending. Read-only.
func owned_rows() -> PackedInt64Array:
	if not _owned_known:
		_owned_known = true
		_owned = PackedInt64Array()
		for row in owner.size():
			if owner[row] > 0:
				_owned.append(row)
	return _owned


func spawn(values: Dictionary = {}) -> int:
	if int(values.get(&"owner", values.get("owner", 0))) != 0:
		_owned_known = false
	return super(values)


func spawn_many(n: int, values: Dictionary) -> int:
	_owned_known = false
	return super(n, values)


func despawn(id: int) -> bool:
	_owned_known = false
	return super(id)


func set_value(id: int, column: StringName, value: int) -> void:
	if column == &"owner":
		_owned_known = false
	super(id, column, value)


func restore(snap: Dictionary) -> void:
	_owned_known = false
	super(snap)
