class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look): Add / Line (create) | Vertex /
## Edge / Face / Shape / Curve (edit modes) | arrange/grid actions — one active at a time (mode
## buttons), as tall glyph+label toggle buttons. Emits action_selected(btn) on click; set_active(btn)
## reflects a change made elsewhere (keyboard / auto-switch after Add) without re-emitting. Tool
## order refined from polygon_2d_plus's left island. The Reference tool has no toolbar button of its
## own anymore -- its activation button lives in ReferencePanel instead (see ReferencePanel doc
## comment); Btn.REFERENCE stays a real ShortcutActions-backed id (default key R) for the keyboard
## path and editor_shell's _BTN_TO_TOOL lookup, just with no grid slot here -- same story for
## Btn.PAINT/GRADIENT/PATTERN now: the painting-tools reorg moved their buttons into PaintPanel (see
## ui/paint_panel.gd), but the enum values/ShortcutActions/dispatch stay real, just with no button
## slot in THIS panel anymore. PaintPanel's Gradient/Pattern/Paint buttons share this panel's own
## _group (see button_group()) so the whole app still has exactly one active tool at a time, visually
## enforced by one ButtonGroup resource spanning both Controls.

signal action_selected(btn: int)
signal center_view_pressed                        ## click on Center -> recenter camera on the artwork
signal grid_scale_requested(up: bool)              ## Grid Scale Up/Down button pressed
signal decimal_grid_toggled(on: bool)              ## Decimal sub-grid button clicked (persistent toggle, not momentary)
signal mirror_shape_menu_requested(global_rect: Rect2)  ## Mirror Shape button pressed -- shell opens DirectionPickerPopup near global_rect
signal flip_shape_menu_requested(global_rect: Rect2)  ## Flip Shape button pressed -- shell opens DirectionPickerPopup near global_rect
signal mirror_curve_menu_requested(global_rect: Rect2)  ## Copy Curve button pressed -- shell opens DirectionPickerPopup near global_rect
signal make_shape_requested                        ## Make Shape button pressed (needs >=3 vertices selected)
signal merge_vertices_requested                     ## Merge Vertices button pressed (needs >=2 vertices selected)
signal add_shape_menu_requested(global_rect: Rect2)  ## right-click on Add Square -- shell opens ShapePickerPopup near global_rect
signal add_capsule_vertical_requested                ## right-click on Add Capsule -- places the alternate (vertical) orientation instead

enum Btn { ADD_SQUARE, ADD_TRIANGLE, ADD_DIAMOND, ADD_HEXAGON, ADD_OCTAGON, ADD_CIRCLE, ADD_CAPSULE, VERTEX, EDGE, FACE, SHAPE, CURVE, PAINT, GRADIENT, PATTERN, REFERENCE, LINE, DUP_SCALE, DUP_SCALE_FREE }

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD_SQUARE: ShortcutActions.TOOL_ADD_SQUARE,
	Btn.ADD_TRIANGLE: ShortcutActions.TOOL_ADD_TRIANGLE,
	Btn.ADD_DIAMOND: ShortcutActions.TOOL_ADD_DIAMOND,
	Btn.ADD_HEXAGON: ShortcutActions.TOOL_ADD_HEXAGON,
	Btn.ADD_OCTAGON: ShortcutActions.TOOL_ADD_OCTAGON,
	Btn.ADD_CIRCLE: ShortcutActions.TOOL_ADD_CIRCLE,
	Btn.ADD_CAPSULE: ShortcutActions.TOOL_ADD_CAPSULE,
	Btn.VERTEX: ShortcutActions.MODE_VERTEX,
	Btn.EDGE: ShortcutActions.MODE_EDGE,
	Btn.FACE: ShortcutActions.MODE_FACE,
	Btn.SHAPE: ShortcutActions.MODE_SHAPE,
	Btn.CURVE: ShortcutActions.MODE_CURVE,
	Btn.LINE: ShortcutActions.TOOL_LINE,
	Btn.DUP_SCALE: ShortcutActions.TOOL_DUP_SCALE,
	Btn.DUP_SCALE_FREE: ShortcutActions.TOOL_DUP_SCALE_FREE,
}

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _center_view_btn: ToolButton
var _grid_scale_up_btn: ToolButton
var _grid_scale_down_btn: ToolButton
var _decimal_grid_btn: ToolButton
var _mirror_shape_trigger_btn: ToolButton
var _flip_shape_trigger_btn: ToolButton
var _mirror_curve_trigger_btn: ToolButton
var _make_shape_btn: ToolButton
var _merge_vertices_btn: ToolButton


func _ready() -> void:
	_group.allow_unpress = true
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	add_child(vb)

	var add_shape_grid := VBoxContainer.new()
	add_shape_grid.add_theme_constant_override(&"separation", 4)
	var add_shape_row1 := HBoxContainer.new()
	add_shape_row1.add_theme_constant_override(&"separation", 4)
	var add_shape_row2 := HBoxContainer.new()
	add_shape_row2.add_theme_constant_override(&"separation", 4)
	_add_shape_btn(add_shape_row1, Btn.ADD_SQUARE, ShapeTypes.Type.SQUARE, PackedStringArray(["Q"]),
		"Add Square (Q) · right-click for more shapes", true)
	_add_shape_btn(add_shape_row1, Btn.ADD_TRIANGLE, ShapeTypes.Type.TRIANGLE, PackedStringArray(),
		"Add Triangle", false)
	_add_shape_btn(add_shape_row2, Btn.ADD_CIRCLE, ShapeTypes.Type.CIRCLE, PackedStringArray(),
		"Add Circle", false)
	_add_shape_btn(add_shape_row2, Btn.ADD_CAPSULE, ShapeTypes.Type.CAPSULE, PackedStringArray(),
		"Add Capsule · right-click for vertical orientation", false)
	for b in [Btn.ADD_SQUARE, Btn.ADD_TRIANGLE, Btn.ADD_CIRCLE, Btn.ADD_CAPSULE]:
		var tb := _buttons[b] as ToolButton
		tb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_shape_grid.add_child(add_shape_row1)
	add_shape_grid.add_child(add_shape_row2)
	vb.add_child(add_shape_grid)
	_add(vb, Btn.LINE, ToolButton.Glyph.LINE, "Line", PackedStringArray(["L"]), "Line (L) · click to place points, click the last point/Enter to finish, right-click undoes a point, Esc cancels")
	vb.add_child(HSeparator.new())
	_add(vb, Btn.VERTEX, ToolButton.Glyph.VERTEX, "Vertex", PackedStringArray(["1"]), "Vertex (1)")
	_add(vb, Btn.EDGE, ToolButton.Glyph.EDGE, "Edge", PackedStringArray(["2"]), "Edge (2)")
	_add(vb, Btn.FACE, ToolButton.Glyph.FACE, "Face", PackedStringArray(["3"]), "Face (3)")
	_add(vb, Btn.SHAPE, ToolButton.Glyph.SHAPE, "Shape", PackedStringArray(["4"]), "Shape (4)")
	_add(vb, Btn.CURVE, ToolButton.Glyph.CURVE, "Curve", PackedStringArray(["5"]), "Curve (5) · cycle kind (C)")
	var make_shape := ToolButton.new()
	make_shape.setup(ToolButton.Glyph.MAKE_SHAPE, "Make Shape", PackedStringArray(["Ctrl+Shift+F"]),
		"Make Shape from Selection · needs 3+ vertices selected (Vertex mode) · copies them into a brand-new shape, connected in angle-around-centroid order")
	make_shape.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	make_shape.disabled = true  # shell enables it once 3+ vertices are selected, see set_make_shape_enabled
	make_shape.pressed.connect(func() -> void: make_shape_requested.emit())
	vb.add_child(make_shape)
	_make_shape_btn = make_shape
	var merge_vertices := ToolButton.new()
	merge_vertices.setup(ToolButton.Glyph.MERGE_VERTICES, "Merge", PackedStringArray(),
		"Merge Vertices · needs 2+ vertices selected (Vertex mode) · merges them into one at their averaged position, keeping the shape closed")
	merge_vertices.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	merge_vertices.disabled = true  # shell enables it once 2+ vertices are selected, see set_merge_vertices_enabled
	merge_vertices.pressed.connect(func() -> void: merge_vertices_requested.emit())
	vb.add_child(merge_vertices)
	_merge_vertices_btn = merge_vertices
	var mirror_shape_trigger := ToolButton.new()
	mirror_shape_trigger.setup(ToolButton.Glyph.MIRROR_SHAPE_MENU, "Mirror Shape", PackedStringArray(),
		"Mirror Shape · Shape or Face mode only, needs a shape selected · pick a direction to mirror one half of the selection onto the other, replacing that side's vertices")
	mirror_shape_trigger.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	mirror_shape_trigger.disabled = true  # shell enables it once Shape/Face mode + a selection, see set_mirror_shape_enabled
	mirror_shape_trigger.pressed.connect(func() -> void: mirror_shape_menu_requested.emit(mirror_shape_trigger.get_global_rect()))
	vb.add_child(mirror_shape_trigger)
	_mirror_shape_trigger_btn = mirror_shape_trigger
	var flip_shape_trigger := ToolButton.new()
	flip_shape_trigger.setup(ToolButton.Glyph.FLIP_MENU, "Flip Shape", PackedStringArray(),
		"Flip Shape · Shape or Face mode only, needs a shape selected · pick an axis to flip the selection in place, mirroring its vertex positions and curve bows about its own bounding-box center")
	flip_shape_trigger.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	flip_shape_trigger.disabled = true  # shell enables it once Shape/Face mode + a selection, see set_flip_shape_enabled
	flip_shape_trigger.pressed.connect(func() -> void: flip_shape_menu_requested.emit(flip_shape_trigger.get_global_rect()))
	vb.add_child(flip_shape_trigger)
	_flip_shape_trigger_btn = flip_shape_trigger
	var mirror_curve_trigger := ToolButton.new()
	mirror_curve_trigger.setup(ToolButton.Glyph.MIRROR_CURVE_MENU, "Copy Curve", PackedStringArray(),
		"Copy Curve · Edge or Curve mode only, needs 2+ edges selected · pick a direction to copy each selected keep-side edge's curve onto its already-existing mirrored counterpart, flipped")
	mirror_curve_trigger.toggle_mode = false
	mirror_curve_trigger.disabled = true  # shell enables it once Edge/Curve mode + 2+ edges selected, see set_mirror_curve_enabled
	mirror_curve_trigger.pressed.connect(func() -> void: mirror_curve_menu_requested.emit(mirror_curve_trigger.get_global_rect()))
	vb.add_child(mirror_curve_trigger)
	_mirror_curve_trigger_btn = mirror_curve_trigger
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
	_grid_scale_up_btn = grid_scale_up
	_grid_scale_down_btn = grid_scale_down
	var decimal_grid_btn := ToolButton.new()
	decimal_grid_btn.setup(ToolButton.Glyph.DECIMAL_GRID, "Decimal", PackedStringArray(),
		"Toggle decimal (0.1) sub-grid · Alt+Wheel Up/Down · dotted lines between whole cells; any off-grid vertex/edge renders read-only-colored while this is off")
	decimal_grid_btn.toggled.connect(func(on: bool) -> void: decimal_grid_toggled.emit(on))
	vb.add_child(decimal_grid_btn)
	_decimal_grid_btn = decimal_grid_btn
	vb.add_child(HSeparator.new())
	var center_view := ToolButton.new()
	center_view.setup(ToolButton.Glyph.CENTER_VIEW, "Center", PackedStringArray(),
		"Center the view on the artwork (keeps current zoom)")
	center_view.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	center_view.pressed.connect(func() -> void: center_view_pressed.emit())
	vb.add_child(center_view)
	_center_view_btn = center_view

	_add(vb, Btn.DUP_SCALE, ToolButton.Glyph.DUP_SCALE, "Dup Snap", PackedStringArray(),
		"Duplicate & Scale · Snap · mouse-only, no default key · duplicates the selection's shape around its own center, rounding each new vertex independently to the grid · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")
	_add(vb, Btn.DUP_SCALE_FREE, ToolButton.Glyph.DUP_SCALE_FREE, "Dup Free", PackedStringArray(),
		"Duplicate & Scale · Free · mouse-only, no default key · same gesture as Snap, but rounds the whole shape as one unit around its center instead of each vertex independently -- keeps proportions/symmetry closer to the exact scaled shape · scroll to shrink, scroll back past 0 to grow bigger (Alt+scroll for decimal steps), right-click toggles Uniform/Inset scaling, Enter or click the grid to commit, Esc cancels")

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(spacer)
	# No button starts pressed -- editor_shell's own boot sequence (_setup_tools -> deactivate_all
	# -> _refresh_tool_ui) is the single source of truth for the toolbar's initial pressed state.


## The shared exclusive-tool ButtonGroup -- PaintPanel's Gradient/Pattern/Paint buttons join this
## same resource (a ButtonGroup is a Resource, shareable across Controls in different parents) so
## the whole app keeps exactly one active tool at a time without any cross-panel bookkeeping: Godot's
## native ButtonGroup auto-unpresses whichever button was pressed, regardless of which Control holds
## it. clear_active() below already reads _group.get_pressed_button(), so it keeps working unmodified
## even when the pressed button lives in PaintPanel instead of here.
func button_group() -> ButtonGroup:
	return _group


func set_active(btn: int) -> void:
	var b := btn
	if b == Btn.ADD_DIAMOND or b == Btn.ADD_HEXAGON or b == Btn.ADD_OCTAGON:
		b = Btn.ADD_SQUARE  # Square/Triangle/Circle/Capsule are real grid buttons -- Diamond/Hexagon/Octagon (popup-only) fall back to lighting Square
	if _buttons.has(b):
		_buttons[b].button_pressed = true


func clear_active() -> void:
	var pressed := _group.get_pressed_button()
	if pressed != null:
		pressed.button_pressed = false


## Greys out the Grid Scale Down button when TopologyOps.can_scale_grid_down(doc) is false (would
## round/lose geometry) — shell calls this after every model change and on doc load/switch.
func set_grid_scale_down_enabled(enabled: bool) -> void:
	if _grid_scale_down_btn != null:
		_grid_scale_down_btn.disabled = not enabled


## Greys out the Mirror Shape trigger button -- shell calls this on every mode switch/selection
## change, enabled only in Shape mode with something selected.
func set_mirror_shape_enabled(enabled: bool) -> void:
	if _mirror_shape_trigger_btn != null:
		_mirror_shape_trigger_btn.disabled = not enabled


## Greys out the Flip Shape trigger button -- shell calls this on every mode switch/selection
## change, enabled only in Shape or Face mode with something selected (same predicate as Mirror
## Shape's set_mirror_shape_enabled -- see editor_shell._mirror_shape_mode_active, shared by both).
func set_flip_shape_enabled(enabled: bool) -> void:
	if _flip_shape_trigger_btn != null:
		_flip_shape_trigger_btn.disabled = not enabled


## Greys out the Copy Curve trigger button -- shell calls this on every mode switch/selection
## change, enabled only in Edge or Curve mode with 2+ edges selected.
func set_mirror_curve_enabled(enabled: bool) -> void:
	if _mirror_curve_trigger_btn != null:
		_mirror_curve_trigger_btn.disabled = not enabled


## Greys out the Make Shape button -- shell calls this on every selection change, enabled only
## once 3+ vertices are selected.
func set_make_shape_enabled(enabled: bool) -> void:
	if _make_shape_btn != null:
		_make_shape_btn.disabled = not enabled


## Greys out the Merge Vertices button -- shell calls this on every selection change, enabled only
## once 2+ vertices are selected.
func set_merge_vertices_enabled(enabled: bool) -> void:
	if _merge_vertices_btn != null:
		_merge_vertices_btn.disabled = not enabled


## Silently resyncs the Decimal button's pressed state (e.g. after an Alt+Wheel gesture) without
## re-emitting decimal_grid_toggled.
func set_decimal_grid_state(on: bool) -> void:
	if _decimal_grid_btn != null:
		_decimal_grid_btn.set_pressed_state(on)


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind). The Mirror
## Shape/Copy Curve/Flip Shape trigger buttons have no single combo of their own -- each opens a
## popup of independently rebindable directional actions -- but when every action of a family
## shares one modifier on its matching arrow key(s) (e.g. Shift for Mirror Shape, Ctrl for Flip
## Shape -- user-bound via the Settings dialog, no family ships a default binding), the trigger
## button shows a combined "modifier + compass" badge for that instead (see ToolButton.set_dir_mod).
## Same popup-only story for Btn.ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON -- they're still real
## ShortcutActions ids (rebindable, dispatched by editor_shell), just no toolbar button of their
## own, so the has()-guard below skips them same as it does the trigger buttons.
func refresh_keycaps(shortcuts: ShortcutMap) -> void:
	for btn in BTN_ACTION:
		if _buttons.has(btn):
			var tb := _buttons[btn] as ToolButton
			tb.set_keys(shortcuts.display_strings(BTN_ACTION[btn]))
	if _center_view_btn != null:
		_center_view_btn.set_keys(shortcuts.display_strings(ShortcutActions.VIEW_CENTER))
	if _grid_scale_up_btn != null:
		_grid_scale_up_btn.set_keys(shortcuts.display_strings(ShortcutActions.GRID_SCALE_UP))
	if _grid_scale_down_btn != null:
		_grid_scale_down_btn.set_keys(shortcuts.display_strings(ShortcutActions.GRID_SCALE_DOWN))
	if _make_shape_btn != null:
		_make_shape_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_MAKE_SHAPE))
	if _merge_vertices_btn != null:
		_merge_vertices_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_MERGE_VERTICES))
	if _decimal_grid_btn != null:
		_decimal_grid_btn.set_keys(shortcuts.display_strings(ShortcutActions.VIEW_TOGGLE_DECIMAL_GRID))
	if _mirror_shape_trigger_btn != null:
		_mirror_shape_trigger_btn.set_dir_mod(_shared_family_modifier(shortcuts, {
			ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT: PackedInt32Array([KEY_RIGHT]),
			ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT: PackedInt32Array([KEY_LEFT]),
			ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM: PackedInt32Array([KEY_DOWN]),
			ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP: PackedInt32Array([KEY_UP]),
		}))
	if _mirror_curve_trigger_btn != null:
		_mirror_curve_trigger_btn.set_dir_mod(_shared_family_modifier(shortcuts, {
			ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT: PackedInt32Array([KEY_RIGHT]),
			ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT: PackedInt32Array([KEY_LEFT]),
			ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM: PackedInt32Array([KEY_DOWN]),
			ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP: PackedInt32Array([KEY_UP]),
		}))
	if _flip_shape_trigger_btn != null:
		# Flip has only 2 (symmetric) directions, not 4 -- either arrow of the matching axis counts,
		# unlike Mirror Shape/Copy Curve's one-specific-arrow-per-action mapping above.
		_flip_shape_trigger_btn.set_dir_mod(_shared_family_modifier(shortcuts, {
			ShortcutActions.FLIP_SHAPE_HORIZONTAL: PackedInt32Array([KEY_LEFT, KEY_RIGHT]),
			ShortcutActions.FLIP_SHAPE_VERTICAL: PackedInt32Array([KEY_UP, KEY_DOWN]),
		}))


## Returns the shared modifier label ("Alt", "Ctrl+Shift", ...) if every action in `expected` is
## bound to exactly one combo whose keycode is one of that action's own allowed arrow keys, all with
## the exact same non-empty modifier mask -- "" if any of that doesn't hold (an action unbound,
## bound to multiple combos, off its allowed arrow(s), mismatched modifiers across the family, or no
## modifier at all). `expected` maps each action to the arrow keycode(s) that count for it -- a
## single entry for a 4-way family like Mirror Shape (one specific arrow per direction), two entries
## (either arrow of the axis) for Flip Shape's 2-way symmetric family.
func _shared_family_modifier(shortcuts: ShortcutMap, expected: Dictionary[StringName, PackedInt32Array]) -> String:
	var mod := -1
	for action: StringName in expected:
		var combos := shortcuts.combos_for(action)
		if combos.size() != 1:
			return ""
		var combo: int = combos[0]
		if not expected[action].has(combo & KEY_CODE_MASK):
			return ""
		var m: int = combo & KEY_MODIFIER_MASK
		if m == 0:
			return ""
		if mod == -1:
			mod = m
		elif mod != m:
			return ""
	var parts := PackedStringArray()
	if mod & KEY_MASK_CTRL:
		parts.append("Ctrl")
	if mod & KEY_MASK_ALT:
		parts.append("Alt")
	if mod & KEY_MASK_SHIFT:
		parts.append("Shift")
	if mod & KEY_MASK_META:
		parts.append("Cmd")
	return "+".join(parts)


func _add(vb: Node, btn: int, glyph: int, label: String, keys: PackedStringArray, tip: String) -> void:
	var b := ToolButton.new()
	b.button_group = _group
	b.setup(glyph, label, keys, tip)
	b.pressed.connect(func() -> void: action_selected.emit(btn))
	vb.add_child(b)
	_buttons[btn] = b


## One of the 4 always-visible Add-shape grid buttons (Square/Triangle/Circle/Capsule): same idiom
## as _add(), but no fixed Glyph icon or label -- the glyph is the ShapeTypes polygon itself
## (ToolButton.set_shape_glyph). Diamond/Hexagon/Octagon don't get a grid slot -- they still live in
## ShapePickerPopup, opened by right-clicking Add Square ONLY (`opens_popup`) -- Triangle/Circle
## don't have a right-click of their own; Capsule's right-click instead places the alternate
## (vertical) orientation, see add_capsule_vertical_requested.
func _add_shape_btn(row: Node, btn: int, shape_type: int, keys: PackedStringArray, tip: String, opens_popup: bool) -> void:
	_add(row, btn, ToolButton.Glyph.ADD, "", keys, tip)
	var b := _buttons[btn] as ToolButton
	b.set_shape_glyph(shape_type)
	if opens_popup:
		b.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				add_shape_menu_requested.emit(b.get_global_rect())
				b.accept_event())
	elif btn == Btn.ADD_CAPSULE:
		b.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				add_capsule_vertical_requested.emit()
				b.accept_event())
