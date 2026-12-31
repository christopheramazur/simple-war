class_name WorkshopGridPanel
extends VBoxContainer
## The workshop's Grid tab (sw-ln92.2): runs a WorkshopGrid, one cell a frame
## so the screen stays alive, and lists what each measured. A row opens its
## cell as a scenario.

signal cell_opened(path: String)

var grid: WorkshopGrid
var rows: Array[Dictionary] = []
var running: bool = false
var _pick: OptionButton
var _doc: Label
var _run: Button
var _progress: Label
var _table: Tree


func _init() -> void:
	name = "Grid"
	_pick = ToolUi.picker(BehaviourWorkshop._tr("workshop.grid.pick"), BehaviourWorkshop._tr("workshop.grid.none"))
	for p in WorkshopGrid.list():
		ToolUi.add_file(_pick, p)
	_pick.item_selected.connect(func(i: int) -> void: show_grid(ToolUi.id_at(_pick, i)))
	add_child(_pick)
	_doc = ToolUi.hint("")
	add_child(_doc)
	_run = Button.new()
	_run.name = "RunGrid"
	_run.pressed.connect(toggle_run)
	add_child(_run)
	_progress = UiTheme.label("", "SmallLabel", true)
	add_child(_progress)
	_table = Tree.new()
	_table.name = "Table"
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table.hide_root = true
	_table.column_titles_visible = true
	_table.select_mode = Tree.SELECT_ROW
	_table.item_selected.connect(func() -> void: open_row(_table.get_selected().get_index()))
	add_child(_table)
	add_child(ToolUi.hint(BehaviourWorkshop._tr("workshop.grid.hint")))
	show_grid(ToolUi.selected_id(_pick))


func show_grid(path: String) -> void:
	running = false
	rows = []
	grid = WorkshopGrid.load_file(path) if not path.is_empty() else null
	_doc.text = "" if grid == null else grid.doc if grid.is_valid() else "\n".join(grid.errors)
	_table.clear()
	_table.create_item()
	if grid != null and grid.is_valid():
		var heads: Array = grid.axes.keys() + Array(grid.measures()) + [BehaviourWorkshop._tr("workshop.grid.hash")]
		_table.columns = heads.size()
		for i in heads.size():
			_table.set_column_title(i, heads[i])
			_table.set_column_custom_minimum_width(i, 64)
	_say()


func toggle_run() -> void:
	if grid == null or not grid.is_valid():
		return
	if not running and rows.size() == grid.cells.size():
		show_grid(grid.path)
	running = not running
	_say()


func _process(_delta: float) -> void:
	if running:
		run_next()


## Runs the next cell and adds its row.
func run_next() -> void:
	var r := grid.run_cell(grid.cells.keys()[rows.size()])
	rows.append(r)
	var item := _table.create_item(_table.get_root())
	var texts: Array = grid.axes.keys().map(func(a: String) -> String: return JsonText.of(r["axes"][a]))
	for m in grid.measures():
		texts.append("-" if r["values"].get(m) == null else JSON.stringify(r["values"][m]))
	texts.append(String(r["hash"]).left(12))
	for i in texts.size():
		item.set_text(i, texts[i])
		item.set_tooltip_text(i, r["cell"] if r["error"] == "" else r["error"])
		if not r["passed"]:
			item.set_custom_color(i, DebugMarks.color(DebugMarks.of("spacing")["pair"]))
	if rows.size() == grid.cells.size():
		running = false
	_say()


func open_row(i: int) -> void:
	if i >= 0 and i < rows.size():
		cell_opened.emit("%s#%s" % [grid.path, rows[i]["cell"]])


func _say() -> void:
	var n := grid.cells.size() if grid != null else 0
	_run.disabled = n == 0
	_run.text = BehaviourWorkshop._tr("workshop.grid.stop") if running else BehaviourWorkshop._tr("workshop.grid.run").format({"n": n})
	_progress.text = BehaviourWorkshop._tr("workshop.grid.progress").format({"done": rows.size(), "n": n}) if n > 0 else ""
