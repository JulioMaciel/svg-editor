class_name ToolBar
extends PanelContainer
## Top strip: Add (create) | Vertex / Edge / Face / Shape (edit modes) | Paint (recolor) — one
## active at a time. Emits action_selected(btn) on click; set_active(btn) reflects a change made
## elsewhere (keyboard / auto-switch after Add) without re-emitting.

signal action_selected(btn: int)

enum Btn { ADD, VERTEX, EDGE, FACE, SHAPE, PAINT }

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}


func _ready() -> void:
	var hb := HBoxContainer.new()
	add_child(hb)
	_add(hb, Btn.ADD, "Add (A)")
	hb.add_child(VSeparator.new())
	_add(hb, Btn.VERTEX, "Vertex (V)")
	_add(hb, Btn.EDGE, "Edge (E)")
	_add(hb, Btn.FACE, "Face (F)")
	_add(hb, Btn.SHAPE, "Shape (S)")
	hb.add_child(VSeparator.new())
	_add(hb, Btn.PAINT, "Paint (B)")
	set_active(Btn.VERTEX)


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func _add(hb: HBoxContainer, btn: int, label: String) -> void:
	var b := Button.new()
	b.text = label
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	hb.add_child(b)
	_buttons[btn] = b
