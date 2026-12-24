class_name ElementChartEdit
extends RefCounted
## Edits to an element chart's rows (Creature Arena, 04 §3.3) made from the
## grid on the War Data Template tab (sw-4upn.14). A cell is one attacking
## element (a row) against one defending element; the chart stores it as a
## percent of neutral (DataSchema.CHART_VALUES). A defender a row does not
## name is neutral, so a cell set to 100 drops its entry, which is how the
## shipped chart is written. These functions edit the dictionary they are
## given and nothing else; the panel writes the text and PackageEditor checks
## the whole package.

const NEUTRAL := 100


## The value of one cell: the row's entry, or neutral when it is not named.
static func cell(values: Dictionary, attack: String, defender: String) -> int:
	var row := _row(values, attack)
	if row.is_empty():
		return NEUTRAL
	var against: Variant = row.get("against")
	if typeof(against) != TYPE_DICTIONARY:
		return NEUTRAL
	return int((against as Dictionary).get(defender, NEUTRAL))


## Sets one cell in place: adds the attacker's row if it has none, and drops
## the entry when the value is neutral. Returns "" or why it was refused (then
## nothing has changed).
static func set_cell(values: Dictionary, attack: String, defender: String, value: int) -> String:
	if not DataSchema.CHART_VALUES.has(value):
		return "a chart value is 0, 50, 100 or 200, not %d" % value
	var rows: Variant = values.get("rows")
	if typeof(rows) != TYPE_ARRAY:
		return "the chart has no rows list"
	var row := _row(values, attack)
	if row.is_empty():
		row = {"attack": attack, "against": {}}
		(rows as Array).append(row)
	var against: Variant = row.get("against")
	if typeof(against) != TYPE_DICTIONARY:
		against = {}
		row["against"] = against
	if value == NEUTRAL:
		(against as Dictionary).erase(defender)
	else:
		(against as Dictionary)[defender] = value
	return ""


## The chart row for an attacker, in place, or {} when there is none.
static func _row(values: Dictionary, attack: String) -> Dictionary:
	var rows: Variant = values.get("rows", [])
	if typeof(rows) == TYPE_ARRAY:
		for r: Variant in rows:
			if typeof(r) == TYPE_DICTIONARY and str((r as Dictionary).get("attack", "")) == attack:
				return r as Dictionary
	return {}
