class_name ArmyWindow
extends UiWindow
## The army window (sw-iqz6.2, GDD 08 §8.3a): every squad of a commander's army
## or of a band (a garrison or a caravan), with its chip, name, units,
## strength and items, and a commander's War Chest. Read-only: orders stay in
## the Selection panel. A squad's Details button, or a right click on its chip,
## opens the squad window over it (WarRoomActions "squad_details"); Esc or a
## right click on the window goes back. Drawn from the data panel
## data/ui/panels/army_window.json over SelectionModel.army.

const WIDTH: float = 460.0

var room: WarRoom
var kind: String = ""
var army_id: int = -1
var panel: UiPanel
var model: Dictionary = {}


func setup(r: WarRoom, of_kind: String, of_id: int) -> ArmyWindow:
	room = r
	kind = of_kind
	army_id = of_id
	id = &"army"
	name = "ArmyWindow"
	var body := dialog(WIDTH)
	close_on_right_click()
	panel = r._data_panel()
	panel.name = "ArmyPanel"
	body.add_child(panel)
	add_action(Words.say("army.close"), close, "Close")
	refresh()
	return self


## Draws the army as the player sees it now.
func refresh() -> void:
	model = SelectionModel.new(room.client, room._obs()).army(kind, army_id)
	if model.is_empty():
		model = {"spec": "army_window", "note": Words.say("army.unknown")}
	panel.show_model(UiPanel.spec("army_window"), model)


## The squads listed, in order.
func squad_ids() -> Array:
	var out := []
	for row: Dictionary in model.get("rows", []):
		out.append(int(row["id"]))
	return out
