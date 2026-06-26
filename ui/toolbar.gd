class_name ToolBar
extends PanelContainer
## Floating left tool island, overlaid on the top-left of the canvas: Add (create) | Vertex / Edge /
## Face / Shape (edit modes) | Paint (recolor) — one active at a time, as tall glyph+label toggle
## buttons. Emits action_selected(btn) on click; set_active(btn) reflects a change made elsewhere
## (keyboard / auto-switch after Add) without re-emitting. Refined from polygon_2d_plus's left island.

signal action_selected(btn: int)

enum Btn { ADD, VERTEX, EDGE, FACE, SHAPE, PAINT, REFERENCE }

const MARGIN := 12.0

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}


func _ready() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	# Float at the top-left of the parent (the canvas host) rather than stretch.
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	_add(vb, Btn.ADD, ToolButton.Glyph.ADD, "Add", PackedStringArray(["A"]), "Add (A)")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["S"]), "Shape (S)")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]), "Paint (G) · color picker (GG)")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.REFERENCE, ToolButton.Glyph.REFERENCE, "Ref", PackedStringArray(["R"]), "Reference image (R) · Ctrl+V to paste")

	set_active(Btn.VERTEX)
	_apply_float_layout.call_deferred()


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func _add(vb: VBoxContainer, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = _group
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b


# Size the island to its content and pin it to the top-left corner (the parent is a plain Control,
# not a container, so the rect is set explicitly — mirrors the addon's island sizing).
func _apply_float_layout() -> void:
	var min_size := get_combined_minimum_size()
	offset_left = MARGIN
	offset_top = MARGIN
	offset_right = MARGIN + min_size.x
	offset_bottom = MARGIN + min_size.y
