class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look): Add / Line (create) | Vertex /
## Edge / Face / Shape / Curve (edit modes) | Paint (recolor) / Gradient (gradient fill) | Reference —
## one active at a time, as tall glyph+label toggle buttons. Emits action_selected(btn) on click;
## set_active(btn) reflects a change made elsewhere (keyboard / auto-switch after Add) without
## re-emitting. Tool order refined from polygon_2d_plus's left island.

signal action_selected(btn: int)
signal center_view_pressed                        ## click on Center -> recenter camera on the artwork
signal grid_scale_requested(up: bool)              ## Grid Scale Up/Down button pressed
signal mirror_shape_requested(dir: int)            ## a Mirror Shape button pressed (TopologyOps.MirrorShapeDir)
signal mirror_edge_curves_requested(dir: int)      ## a Copy Curve button pressed (TopologyOps.MirrorShapeDir)
signal make_shape_requested                        ## Make Shape button pressed (needs >=3 vertices selected)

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

# Which ShortcutActions id drives each Mirror Shape button's keycap (parallel to BTN_ACTION -- these
# buttons aren't part of the Btn enum/ButtonGroup, so they're keyed by TopologyOps.MirrorShapeDir).
const MIRROR_SHAPE_ACTION := {
	TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT,
	TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT: ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT,
	TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM: ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM,
	TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP: ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP,
}

# Which ShortcutActions id drives each Copy-Curve button's keycap (parallel to MIRROR_SHAPE_ACTION,
# same TopologyOps.MirrorShapeDir keys -- these buttons only copy curve data, never move geometry).
const MIRROR_CURVE_ACTION := {
	TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT,
	TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT: ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT,
	TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM: ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM,
	TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP: ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP,
}

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _center_view_btn: ToolButton
var _grid_scale_up_btn: ToolButton
var _grid_scale_down_btn: ToolButton
var _mirror_shape_btns: Dictionary[int, ToolButton] = {}
var _mirror_curve_btns: Dictionary[int, ToolButton] = {}
var _make_shape_btn: ToolButton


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
	var make_shape := ToolButton.new()
	make_shape.setup(ToolButton.Glyph.MAKE_SHAPE, "Make Shape", PackedStringArray(["Ctrl+Shift+F"]),
		"Make Shape from Selection · needs 3+ vertices selected (Vertex mode) · copies them into a brand-new shape, connected in angle-around-centroid order")
	make_shape.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	make_shape.disabled = true  # shell enables it once 3+ vertices are selected, see set_make_shape_enabled
	make_shape.pressed.connect(func() -> void: make_shape_requested.emit())
	vb.add_child(make_shape)
	_make_shape_btn = make_shape
	var mirror_shape_row := HBoxContainer.new()
	mirror_shape_row.add_theme_constant_override(&"separation", 4)
	_add_mirror_shape_btn(mirror_shape_row, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT,
		"Mirror Left to Right · Shape or Face mode only, needs a shape selected · mirrors the selection's left half onto its right half, replacing the right side's vertices")
	_add_mirror_shape_btn(mirror_shape_row, TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT,
		"Mirror Right to Left · Shape or Face mode only, needs a shape selected · mirrors the selection's right half onto its left half, replacing the left side's vertices")
	_add_mirror_shape_btn(mirror_shape_row, TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM,
		"Mirror Top to Bottom · Shape or Face mode only, needs a shape selected · mirrors the selection's top half onto its bottom half, replacing the bottom side's vertices")
	_add_mirror_shape_btn(mirror_shape_row, TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP,
		"Mirror Bottom to Top · Shape or Face mode only, needs a shape selected · mirrors the selection's bottom half onto its top half, replacing the top side's vertices")
	vb.add_child(mirror_shape_row)
	var mirror_curve_row := HBoxContainer.new()
	mirror_curve_row.add_theme_constant_override(&"separation", 4)
	_add_mirror_curve_btn(mirror_curve_row, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT,
		"Copy Curve Left to Right · Edge mode only, needs 2+ pairs of edges selected · copies each selected left-side edge's curve onto its already-existing mirrored right-side edge, flipped")
	_add_mirror_curve_btn(mirror_curve_row, TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT,
		"Copy Curve Right to Left · Edge mode only, needs 2+ pairs of edges selected · copies each selected right-side edge's curve onto its already-existing mirrored left-side edge, flipped")
	_add_mirror_curve_btn(mirror_curve_row, TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM,
		"Copy Curve Top to Bottom · Edge mode only, needs 2+ pairs of edges selected · copies each selected top-side edge's curve onto its already-existing mirrored bottom-side edge, flipped")
	_add_mirror_curve_btn(mirror_curve_row, TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP,
		"Copy Curve Bottom to Top · Edge mode only, needs 2+ pairs of edges selected · copies each selected bottom-side edge's curve onto its already-existing mirrored top-side edge, flipped")
	vb.add_child(mirror_curve_row)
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


## Greys out all 4 Mirror Shape buttons -- shell calls this on every mode switch/selection
## change, enabled only in Shape mode with something selected.
func set_mirror_shape_enabled(enabled: bool) -> void:
	for b in _mirror_shape_btns.values():
		b.disabled = not enabled


## Greys out all 4 Copy Curve buttons -- shell calls this on every mode switch/selection change,
## enabled only in Edge mode with 2+ pairs of edges selected.
func set_mirror_curve_enabled(enabled: bool) -> void:
	for b in _mirror_curve_btns.values():
		b.disabled = not enabled


## Greys out the Make Shape button -- shell calls this on every selection change, enabled only
## once 3+ vertices are selected.
func set_make_shape_enabled(enabled: bool) -> void:
	if _make_shape_btn != null:
		_make_shape_btn.disabled = not enabled


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind).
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
	for dir in MIRROR_SHAPE_ACTION:
		if _mirror_shape_btns.has(dir):
			(_mirror_shape_btns[dir] as ToolButton).set_keys(shortcuts.display_strings(MIRROR_SHAPE_ACTION[dir]))
	for dir in MIRROR_CURVE_ACTION:
		if _mirror_curve_btns.has(dir):
			(_mirror_curve_btns[dir] as ToolButton).set_keys(shortcuts.display_strings(MIRROR_CURVE_ACTION[dir]))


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


## One of the 4 Mirror Shape buttons: a momentary action (not a persistent tool, kept out of
## `_group`, no shortcut -- same idiom as Grid Scale Up/Down and Center View), quarter-width so all
## 4 share one row. No text label -- the arrow glyph alone reads clearly at this size. Emits
## `mirror_shape_requested(dir)` on press; the shell gates whether that does anything on Shape/Face
## mode + a non-empty selection (see `set_mirror_shape_enabled`).
func _add_mirror_shape_btn(row: Node, dir: int, tip: String) -> void:
	var b := ToolButton.new()
	b.setup(ToolButton.Glyph.MIRROR_SHAPE, "", PackedStringArray(), tip)
	b.set_mirror_dir(dir)
	b.toggle_mode = false
	# No label to reserve room for -- quarter-width and shorter, same 36px height the icon-only
	# Add-shape row buttons use.
	b.custom_minimum_size = Vector2(ToolButton.BTN_SIZE.x / 4.0 - 3.0, 36.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void: mirror_shape_requested.emit(dir))
	row.add_child(b)
	_mirror_shape_btns[dir] = b


## One of the 4 Copy Curve buttons: same momentary-action idiom as `_add_mirror_shape_btn` (kept
## out of `_group`, no shortcut default, quarter-width so all 4 share one row) -- reuses the
## MIRROR_SHAPE glyph's directional dashed-axis idiom but bows the arrow (Glyph.MIRROR_CURVE), since
## this copies an edge's *curve*, not its position. Emits `mirror_edge_curves_requested(dir)` on
## press; the shell gates whether that does anything on Edge mode + 2+ pairs of edges selected (see
## `set_mirror_curve_enabled`).
func _add_mirror_curve_btn(row: Node, dir: int, tip: String) -> void:
	var b := ToolButton.new()
	b.setup(ToolButton.Glyph.MIRROR_CURVE, "", PackedStringArray(), tip)
	b.set_mirror_dir(dir)
	b.toggle_mode = false
	b.custom_minimum_size = Vector2(ToolButton.BTN_SIZE.x / 4.0 - 3.0, 36.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func() -> void: mirror_edge_curves_requested.emit(dir))
	row.add_child(b)
	_mirror_curve_btns[dir] = b
