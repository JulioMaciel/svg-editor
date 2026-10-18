class_name FocusHandback
extends RefCounted
## Gives the keyboard back to the canvas. Godot keeps a LineEdit / SpinBox / slider focused after you edit it, so
## digits, WASD and Del then go into the widget instead of switching modes, nudging or deleting. `attach` hooks
## every widget the tree ever adds (the UI is code-built, so there is no single place to patch): Enter
## ends a text edit, Esc (main window only -- a dialog keeps its own Esc) leaves the field without also clearing
## the selection, and releasing a slider drag lets go of it. A press on the canvas drops focus too (CanvasInput).


static func attach(tree: SceneTree) -> void:
	if not tree.node_added.is_connected(wire):
		tree.node_added.connect(wire)


static func wire(node: Node) -> void:
	if node is LineEdit:
		var edit := node as LineEdit
		if edit.get_parent() is SpinBox:
			edit.select_all_on_focus = true  # a click into a number field selects it, so typing replaces the value
		edit.text_submitted.connect(func(_text: String) -> void: edit.release_focus())
		edit.gui_input.connect(func(event: InputEvent) -> void: _on_edit_input(edit, event))
	elif node is Slider:
		var slider := node as Slider
		slider.drag_ended.connect(func(_changed: bool) -> void: slider.release_focus())


static func _on_edit_input(edit: LineEdit, event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.keycode != KEY_ESCAPE:
		return
	if edit.get_window() != edit.get_tree().root:
		return
	edit.release_focus()
	edit.accept_event()
