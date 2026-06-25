class_name ToolBar
extends PanelContainer
## Top tool strip: Select / Pen / Face / Paint toggle buttons (one active at a time). Emits
## tool_selected(id) on click; set_active(id) reflects a tool change made elsewhere (e.g. a
## keyboard shortcut) without re-emitting.

signal tool_selected(id: int)

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}


func _ready() -> void:
	var hb := HBoxContainer.new()
	add_child(hb)
	_add(hb, ToolController.Id.SELECT, "Select  (V)")
	_add(hb, ToolController.Id.PEN, "Pen  (P)")
	_add(hb, ToolController.Id.FACE, "Face  (F)")
	_add(hb, ToolController.Id.PAINT, "Paint  (B)")
	set_active(ToolController.Id.SELECT)


func set_active(id: int) -> void:
	if _buttons.has(id):
		_buttons[id].button_pressed = true


func _add(hb: HBoxContainer, id: int, label: String) -> void:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE  # keep keyboard shortcuts working after a click
	b.pressed.connect(func() -> void: tool_selected.emit(id))
	hb.add_child(b)
	_buttons[id] = b
