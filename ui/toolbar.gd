class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look): Add / Line (create) | Vertex /
## Edge / Face / Shape / Curve (edit modes) | Paint (recolor) / Gradient (gradient fill) | Reference —
## one active at a time, as tall glyph+label toggle buttons. Keyboard shortcuts are an app action, not
## a tool, so it's tucked into one gear "More" menu at the foot of the column rather than sitting as
## another flat peer button. Emits action_selected(btn) on click; set_active(btn) reflects a change
## made elsewhere (keyboard / auto-switch after Add) without re-emitting. Tool order refined from
## polygon_2d_plus's left island.

signal action_selected(btn: int)
signal settings_requested
signal center_view_pressed                        ## click on Center -> recenter camera on the artwork
signal grid_scale_requested(up: bool)              ## Grid Scale Up/Down button pressed

enum Btn { ADD_SQUARE, ADD_TRIANGLE, ADD_DIAMOND, ADD_HEXAGON, ADD_OCTAGON, VERTEX, EDGE, FACE, SHAPE, CURVE, PAINT, GRADIENT_LINEAR, GRADIENT_RADIAL, PATTERN, REFERENCE, LINE, MIRROR_REGION, DUP_SCALE, DUP_SCALE_FREE }

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD_SQUARE: ShortcutActions.TOOL_ADD_SQUARE,
	Btn.ADD_TRIANGLE: ShortcutActions.TOOL_ADD_TRIANGLE,
	Btn.ADD_DIAMOND: ShortcutActions.TOOL_ADD_DIAMOND,
	Btn.ADD_HEXAGON: ShortcutActions.TOOL_ADD_HEXAGON,
	Btn.ADD_OCTAGON: ShortcutActions.TOOL_ADD_OCTAGON,
	Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	Btn.EDGE: ShortcutActions.MODE_EDGE,
	Btn.FACE: ShortcutActions.MODE_FACE,
	Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	Btn.CURVE: ShortcutActions.MODE_CURVE,
	Btn.PAINT: ShortcutActions.TOOL_PAINT,
	Btn.GRADIENT_LINEAR: ShortcutActions.TOOL_GRADIENT_LINEAR,
	Btn.GRADIENT_RADIAL: ShortcutActions.TOOL_GRADIENT_RADIAL,
	Btn.PATTERN: ShortcutActions.TOOL_PATTERN,
	Btn.REFERENCE: ShortcutActions.TOOL_REFERENCE,
	Btn.LINE: ShortcutActions.TOOL_LINE,
	Btn.MIRROR_REGION: ShortcutActions.TOOL_MIRROR_REGION,
	Btn.DUP_SCALE: ShortcutActions.TOOL_DUP_SCALE,
	Btn.DUP_SCALE_FREE: ShortcutActions.TOOL_DUP_SCALE_FREE,
}

enum MoreMenu { SHORTCUTS }

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _center_view_btn: ToolButton
var _grid_scale_down_btn: ToolButton
var _more_menu := PopupMenu.new()
var _more_anchor_rect := Rect2()


func _ready() -> void:
	_group.allow_unpress = true
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	var add_row1 := HBoxContainer.new()
	add_row1.add_theme_constant_override(&"separation", 4)
	_add_shape_btn(add_row1, Btn.ADD_SQUARE, ShapeTypes.Type.SQUARE, PackedStringArray(["A"]), "Add Square (A)")
	_add_shape_btn(add_row1, Btn.ADD_TRIANGLE, ShapeTypes.Type.TRIANGLE, PackedStringArray(["W"]), "Add Triangle (W)")
	_add_shape_btn(add_row1, Btn.ADD_DIAMOND, ShapeTypes.Type.DIAMOND, PackedStringArray(["Q"]), "Add Diamond (Q)")
	for b1 in [_buttons[Btn.ADD_SQUARE], _buttons[Btn.ADD_TRIANGLE], _buttons[Btn.ADD_DIAMOND]]:
		var tb1 := b1 as ToolButton
		tb1.custom_minimum_size = Vector2(ToolButton.BTN_SIZE.x / 3.0 - 3.0, 36.0)
		tb1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(add_row1)
	var add_row2 := HBoxContainer.new()
	add_row2.add_theme_constant_override(&"separation", 4)
	_add_shape_btn(add_row2, Btn.ADD_HEXAGON, ShapeTypes.Type.HEXAGON, PackedStringArray(["J"]), "Add Hexagon (J)")
	_add_shape_btn(add_row2, Btn.ADD_OCTAGON, ShapeTypes.Type.OCTAGON, PackedStringArray(["O"]), "Add Octagon (O)")
	for b2 in [_buttons[Btn.ADD_HEXAGON], _buttons[Btn.ADD_OCTAGON]]:
		var tb2 := b2 as ToolButton
		tb2.custom_minimum_size = Vector2(ToolButton.BTN_SIZE.x * 0.5 - 2.0, 36.0)
		tb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(add_row2)
	_add(vb, Btn.LINE, ToolButton.Glyph.LINE, "Line", PackedStringArray(["L"]), "Line (L) · click to place points, click the last point/Enter to finish, right-click undoes a point, Esc cancels")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["4"]), "Shape (4)")
	_add(vb, Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", PackedStringArray(["5"]), "Curve (5) · cycle kind (C)")
	var grid_scale_row := HBoxContainer.new()
	grid_scale_row.add_theme_constant_override(&"separation", 4)
	var grid_scale_up := ToolButton.new()
	grid_scale_up.setup(ToolButton.Glyph.GRID_SCALE_UP, "Grid+", PackedStringArray(),
		"Scale canvas grid up · Ctrl+Wheel Up · doubles the grid resolution (halves cell size), geometry unchanged")
	grid_scale_up.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	grid_scale_up.pressed.connect(func() -> void: grid_scale_requested.emit(true))
	grid_scale_row.add_child(grid_scale_up)
	var grid_scale_down := ToolButton.new()
	grid_scale_down.setup(ToolButton.Glyph.GRID_SCALE_DOWN, "Grid-", PackedStringArray(),
		"Scale canvas grid down · Ctrl+Wheel Down · halves the grid resolution (doubles cell size) · disabled when any geometry doesn't align to the coarser grid")
	grid_scale_down.toggle_mode = false
	grid_scale_down.pressed.connect(func() -> void: grid_scale_requested.emit(false))
	grid_scale_row.add_child(grid_scale_down)
	for gb in [grid_scale_up, grid_scale_down]:
		gb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(grid_scale_row)
	_grid_scale_down_btn = grid_scale_down
	vb.add_child(HSeparator.new())
	_add(vb, Btn.PAINT, ToolButton.Glyph.PAINT, "Paint", PackedStringArray(["G", "GG"]), "Paint (G) · double-tap for Gradient (GG) · middle-click to recolor")
	_add(vb, Btn.GRADIENT_LINEAR, ToolButton.Glyph.GRADIENT_LINEAR, "Linear", PackedStringArray(["U"]), "Gradient Linear (U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	_add(vb, Btn.GRADIENT_RADIAL, ToolButton.Glyph.GRADIENT_RADIAL, "Radial", PackedStringArray(["Shift+U"]), "Gradient Radial (Shift+U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	_add(vb, Btn.PATTERN, ToolButton.Glyph.PATTERN, "Texture", PackedStringArray(["P"]), "Hand-painted texture (P) · pick a recipe in the Textures dock, then click a face to paint it tinted with the current color")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.REFERENCE, ToolButton.Glyph.REFERENCE, "Ref", PackedStringArray(["R"]), "Reference image (R) · Ctrl+V to paste")
	vb.add_child(HSeparator.new())
	var center_view := ToolButton.new()
	center_view.setup(ToolButton.Glyph.CENTER_VIEW, "Center", PackedStringArray(),
		"Center the view on the artwork (keeps current zoom)")
	center_view.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	center_view.pressed.connect(func() -> void: center_view_pressed.emit())
	vb.add_child(center_view)
	_center_view_btn = center_view

	_add(vb, Btn.MIRROR_REGION, ToolButton.Glyph.MIRROR, "Mirror", PackedStringArray(["M"]),
		"Mirror (M) · drag to draw a region, drag corner/edge handles to resize, drag the body to move · right-click or click this button again to clear (clearing turns mirroring off; Esc won't) · only geometry fully inside the region mirrors, left half authored, right half follows")
	var dup_scale_row := HBoxContainer.new()
	dup_scale_row.add_theme_constant_override(&"separation", 4)
	_add(dup_scale_row, Btn.DUP_SCALE, ToolButton.Glyph.DUP_SCALE, "Snap", PackedStringArray(["D"]),
		"Duplicate & Scale · Snap (D) · duplicates the selection's shape around its own center, rounding each new vertex independently to the grid · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")
	_add(dup_scale_row, Btn.DUP_SCALE_FREE, ToolButton.Glyph.DUP_SCALE_FREE, "Free", PackedStringArray(["Shift+D"]),
		"Duplicate & Scale · Free (Shift+D) · same gesture as Snap, but rounds the whole shape as one unit around its center instead of each vertex independently -- keeps proportions/symmetry closer to the exact scaled shape · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")
	# Half-width, expand-fill siblings so the pair splits one row instead of stacking -- setup()
	# otherwise gives every ToolButton a hard 96px-wide minimum.
	for b in [_buttons[Btn.DUP_SCALE], _buttons[Btn.DUP_SCALE_FREE]]:
		var tb := b as ToolButton
		tb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(dup_scale_row)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)

	vb.add_child(HSeparator.new())
	var gear := ToolButton.new()
	gear.setup(ToolButton.Glyph.SETTINGS, "More", PackedStringArray(), "Keyboard shortcuts")
	gear.toggle_mode = false  # momentary action, not a tool toggle (kept out of the ButtonGroup)
	gear.pressed.connect(func() -> void: _open_more_menu(gear))
	vb.add_child(gear)
	_more_menu.add_item("Keyboard shortcuts…", MoreMenu.SHORTCUTS)
	_more_menu.id_pressed.connect(_on_more_menu_id_pressed)
	add_child(_more_menu)
	# No button starts pressed -- editor_shell's own boot sequence (_setup_tools -> deactivate_all
	# -> _refresh_tool_ui) is the single source of truth for the toolbar's initial pressed state.


func set_active(btn: int) -> void:
	if _buttons.has(btn):
		_buttons[btn].button_pressed = true


func clear_active() -> void:
	var pressed := _group.get_pressed_button()
	if pressed != null:
		pressed.button_pressed = false


## Greys out the Grid Scale Down button when TopologyOps.can_scale_grid_down(doc) is false (would
## round/lose geometry) — shell calls this after every model change and on doc load/switch.
func set_grid_scale_down_enabled(enabled: bool) -> void:
	if _grid_scale_down_btn != null:
		_grid_scale_down_btn.disabled = not enabled


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind).
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			var tb := _buttons[btn] as ToolButton
			tb.set_keys(shortcuts.display_strings(BTN_ACTION[btn]))
	if _center_view_btn != null:
		_center_view_btn.set_keys(shortcuts.display_strings(ShortcutActions.VIEW_CENTER))


## Keyboard shortcuts is an app action, not a tool — collapsed into one gear-triggered menu instead
## of sitting as another flat momentary button as a peer of the tool toggles above it.
func _open_more_menu(anchor: ToolButton) -> void:
	_more_anchor_rect = anchor.get_global_rect()
	var rect := _more_anchor_rect
	_more_menu.position = Vector2i(rect.position.x + rect.size.x, rect.position.y)
	_more_menu.popup()


func _on_more_menu_id_pressed(id: int) -> void:
	match id:
		MoreMenu.SHORTCUTS:
			settings_requested.emit()


func _add(vb: Node, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = _group
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b


## One of the 5 Add-shape buttons: same idiom as _add(), but no fixed Glyph icon or label -- the
## glyph is the ShapeTypes polygon itself (ToolButton.set_shape_glyph), sized small to fit 5 across.
func _add_shape_btn(row: Node, btn: int, shape_type: int, keys: PackedStringArray, tip: String) -> void:
	_add(row, btn, ToolButton.Glyph.ADD, "", keys, tip)
	(_buttons[btn] as ToolButton).set_shape_glyph(shape_type)
