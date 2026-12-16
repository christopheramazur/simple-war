class_name ConfirmWindow
extends UiWindow
## A confirm for a destructive or costly action (GDD 08 §8.5, sw-nlv4.9):
## a heading, what will happen, and two pinned buttons. Cancel has the focus;
## the other names the action ("Delete save"), never "Yes". Esc cancels.
## Holds no state: it emits `confirmed` and the screen that asked acts.

signal confirmed


## Opens the confirm over `over`'s screen and returns it.
static func ask(over: Node, title: String, text: String, action: String) -> ConfirmWindow:
	var w := ConfirmWindow.new()
	w.name = "Confirm"
	w.id = &"confirm"
	var col := w.dialog(440)
	col.add_child(UiTheme.label(title, "HeadingLabel"))
	var said := UiTheme.label(text, "", true)
	said.name = "Text"
	col.add_child(said)
	w.focus_target = w.add_action(w.tr("menu.cancel"), w.close, "Cancel")
	w.add_action(action, w._confirm, "Confirm")
	UiRoot.of(over).open(w)
	return w


## Closes first, so focus set by whoever acts on `confirmed` stays put.
func _confirm() -> void:
	close()
	confirmed.emit()
