class_name ToolBar
extends PanelContainer
## Floating left tool island, overlaid on the top-left of the canvas: Add (create) | Vertex / Edge /
## Face / Shape (edit modes) | Paint (recolor) — one active at a time, as tall glyph+label toggle
## buttons. Emits action_selected(btn) on click; set_active(btn) reflects a change made elsewhere
## (keyboard / auto-switch after Add) without re-emitting. Refined from polygon_2d_plus's left island.

signal action_selected(btn: int)
signal settings_requested
signal add_options_requested(global_rect: Rect2)  ## right-click on Add -> open the shape picker

enum Btn { ADD, VERTEX, EDGE, FACE, SHAPE, CURVE, PAINT, REFERENCE }

const MARGIN := 12.0

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD: ShortcutActions.TOOL_ADD,
	Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	Btn.EDGE: ShortcutActions.MODE_EDGE,
	Btn.FACE: ShortcutActions.MODE_FACE,
	Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	Btn.CURVE: ShortcutActions.MODE_CURVE,
	Btn.PAINT: ShortcutActions.TOOL_PAINT,
	Btn.REFERENCE: ShortcutActions.TOOL_REFERENCE,
}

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

	_add(vb, Btn.ADD, ToolButton.Glyph.ADD, "Add", PackedStringArray(["A"]), "Add (A) · cycle shape (AA) · right-click for shape picker")
	(_buttons[Btn.ADD] as ToolButton).secondary_pressed.connect(func() -> void: add_options_requested.emit((_buttons[Btn.ADD] as ToolButton).get_global_rect()))
	vb.add_child(HSeparator.new())
	_add(vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["4"]), "Shape (4)")
	_add(vb, Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", PackedStringArray(["5"]), "Curve (5) · cycle kind (C)")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]), "Paint (G) · color picker (GG)")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.REFERENCE, ToolButton.Glyph.REFERENCE, "Ref", PackedStringArray(["R"]), "Reference image (R) · Ctrl+V to paste")

	vb.add_child(HSeparator.new())
	var gear := ToolButton.new()
	gear.setup(ToolButton.Glyph.SETTINGS, "Keys", PackedStringArray(), "Edit keyboard shortcuts")
	gear.toggle_mode = false  # momentary action, not a tool toggle (kept out of the ButtonGroup)
	gear.pressed.connect(func() -> void: settings_requested.emit())
	vb.add_child(gear)

	set_active(Btn.VERTEX)
	_apply_float_layout.call_deferred()


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


## Morphs the Add button's glyph to the shape (ShapeTypes.Type) that's about to be dropped.
func set_add_shape_glyph(shape_type: int) -> void:
	if _buttons.has(Btn.ADD):
		(_buttons[Btn.ADD] as ToolButton).set_shape_glyph(shape_type)


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			var tb := _buttons[btn] as ToolButton
			tb.set_keys(shortcuts.display_strings(BTN_ACTION[btn]))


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
