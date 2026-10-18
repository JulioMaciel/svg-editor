class_name ToolBar
extends PanelContainer
## Docked left tool column (matches the right dock's flat panel look): Add / Line (create) | arrange/
## grid actions — one active at a time, as tall glyph+label toggle buttons. The Vertex / Edge / Face /
## Shape / Curve / Layer edit-mode buttons no longer live here: they are the strip docked on top of
## the canvas, ModeBar (ui/mode_bar.gd), which joins this panel's own _group (see button_group())
## so exactly one tool is still active app-wide. Emits action_selected(btn) on click; set_active(btn)
## reflects a change made elsewhere (keyboard / auto-switch after Add) without re-emitting. Tool
## order refined from polygon_2d_plus's left island. The Reference tool has no toolbar button of its
## own anymore -- its activation button lives in ReferencePanel instead (see ReferencePanel doc
## comment); Btn.REFERENCE stays a real ShortcutActions-backed id (default key R) for the keyboard
## path and ShellToolRouter.BTN_TO_TOOL lookup, just with no grid slot here -- same story for
## Btn.PAINT/GRADIENT/PATTERN now: the painting-tools reorg moved their buttons into PaintPanel (see
## ui/paint_panel.gd), but the enum values/ShortcutActions/dispatch stay real, just with no button
## slot in THIS panel anymore. PaintPanel's Gradient/Pattern/Paint buttons share this panel's own
## _group (see button_group()) so the whole app still has exactly one active tool at a time, visually
## enforced by one ButtonGroup resource spanning both Controls.

signal action_selected(btn: int)
signal center_view_pressed                        ## click on Center -> recenter camera on the artwork
signal fit_toggled(on: bool, global_rect: Rect2)   ## Fit button toggled -- shell shows/hides FitCanvasPanel (see .claude/docs/FIT_CANVAS.md)
signal mirror_shape_menu_requested(global_rect: Rect2)  ## Mirror Shape button pressed -- shell opens DirectionPickerPopup near global_rect
signal flip_shape_menu_requested(global_rect: Rect2)  ## Flip Shape button pressed -- shell opens DirectionPickerPopup near global_rect
signal make_shape_requested                        ## Make Shape button pressed (needs >=3 vertices selected)
signal split_requested                              ## Split button pressed (needs exactly 2 non-adjacent vertices of one shape)
signal make_hole_requested                          ## Make Hole button pressed (Face/Shape mode: each selected shape becomes a hole of the shape beneath it)
signal release_hole_requested                       ## Release Hole button pressed (each hole under the selection becomes a shape again)
signal select_by_color_requested                  ## Select by Color button pressed -- shell expands the selection to every shape sharing a selected solid fill
signal focus_bench_requested                      ## Focus Bench button pressed -- shell opens the before/after bench over the canvas panel (FOCUS_BENCH.md)
signal hull_toggled(on: bool, global_rect: Rect2)   ## Hull button toggled -- shell shows/hides TargetPickPanel for Hull (see .claude/docs/TARGET_PICK.md)
signal hull_mode_toggled                            ## right-click on Hull -- shell flips its sticky "also delete the originals" mode
signal bridge_toggled(on: bool, global_rect: Rect2)  ## Bridge button toggled -- shell shows/hides TargetPickPanel for Bridge (see .claude/docs/TARGET_PICK.md)
signal grow_toggled(on: bool, global_rect: Rect2)   ## Grow button toggled -- shell shows/hides TargetPickPanel for Grow (see .claude/docs/TARGET_PICK.md)
signal grow_mode_toggled                            ## right-click on Grow -- shell flips its sticky "also delete the others" mode
signal add_shape_menu_requested(global_rect: Rect2)  ## right-click on Add Square -- shell opens ShapePickerPopup near global_rect
signal add_capsule_vertical_requested                ## right-click on Add Capsule -- places the alternate (vertical) orientation instead
signal svg_filter_toggled(on: bool, global_rect: Rect2)  ## SVG Filter button toggled -- shell shows/hides SvgFilterPanel near global_rect
signal svg_colors_toggled(on: bool, global_rect: Rect2)  ## SVG Colors button toggled -- shell shows/hides SvgColorsPanel near global_rect
signal grid_filter_toggled(on: bool, global_rect: Rect2)  ## Grid Filter button toggled -- shell shows/hides GridFilterPanel (see .claude/docs/FILTER.md)
signal subtract_toggled(on: bool, global_rect: Rect2)  ## Subtract button toggled -- shell shows/hides ShapeSubtractPanel (see .claude/docs/SUBTRACT.md)
signal subtract_z_toggled(on: bool, global_rect: Rect2)  ## Subtract Z button toggled -- the same panel in trim-by-paint-order mode
signal simplify_toggled(on: bool, global_rect: Rect2)  ## Simplify button toggled -- shell shows/hides ShapeSimplifyPanel (see .claude/docs/SIMPLIFY.md)

enum Btn { ADD_SQUARE, ADD_TRIANGLE, ADD_DIAMOND, ADD_HEXAGON, ADD_OCTAGON, ADD_CIRCLE, ADD_CAPSULE, VERTEX, EDGE, FACE, SHAPE, CURVE, LAYER, OUTLINE, PAINT, GRADIENT, PATTERN, REFERENCE, LINE, DUP_SCALE, SVG_SELECT, SVG_NODE, SVG_PEN }

# Which ShortcutActions id drives each button's keycaps (so a rebind refreshes the right badge).
const BTN_ACTION := {
	Btn.ADD_SQUARE: ShortcutActions.TOOL_ADD_SQUARE,
	Btn.ADD_TRIANGLE: ShortcutActions.TOOL_ADD_TRIANGLE,
	Btn.ADD_DIAMOND: ShortcutActions.TOOL_ADD_DIAMOND,
	Btn.ADD_HEXAGON: ShortcutActions.TOOL_ADD_HEXAGON,
	Btn.ADD_OCTAGON: ShortcutActions.TOOL_ADD_OCTAGON,
	Btn.ADD_CIRCLE: ShortcutActions.TOOL_ADD_CIRCLE,
	Btn.ADD_CAPSULE: ShortcutActions.TOOL_ADD_CAPSULE,
	Btn.LINE: ShortcutActions.TOOL_LINE,
	Btn.DUP_SCALE: ShortcutActions.TOOL_DUP_SCALE,
}

var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _center_view_btn: ToolButton
var _fit_btn: ToolButton
var _mirror_shape_trigger_btn: ToolButton
var _flip_shape_trigger_btn: ToolButton
var _make_shape_btn: ToolButton
var _split_btn: ToolButton
var _make_hole_btn: ToolButton
var _release_hole_btn: ToolButton
var _select_by_color_btn: ToolButton
var _focus_bench_btn: ToolButton
var _hull_btn: ToolButton
var _bridge_btn: ToolButton
var _grow_btn: ToolButton
var _svg_filter_btn: ToolButton
var _svg_colors_btn: ToolButton
var _grid_filter_btn: ToolButton
var _subtract_btn: ToolButton
var _subtract_z_btn: ToolButton
var _simplify_btn: ToolButton
## The two kind-scoped tool columns -- see _ready and set_kind.
var _grid_group: VBoxContainer
var _svg_group: VBoxContainer
## The view-pref toggle grid pinned to the bottom of the column, shown for both kinds. Built at
## declaration (its own _init() builds the buttons) so the shell can wire it before this panel's _ready().
var _view_options := ViewOptionsPanel.new()


func _ready() -> void:
	_group.allow_unpress = true
	# Two sibling groups, exactly one shown at a time (see set_kind): everything below is the GRID
	# kind's column, built into `vb` unchanged; the SVG kind's own short column is appended after it.
	# Grouping them rather than toggling individual buttons is what keeps the hand-placed HSeparators
	# from being orphaned when the other kind's tools are hidden.
	var outer := VBoxContainer.new()
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(outer)
	var vb := VBoxContainer.new()
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override(&"separation", 6)
	outer.add_child(vb)
	_grid_group = vb
	_svg_group = _build_svg_group()
	_svg_group.size_flags_vertical = Control.SIZE_EXPAND_FILL  # (the grid column's own spacer does this for it)
	outer.add_child(_svg_group)
	outer.add_child(HSeparator.new())
	outer.add_child(_view_options)

	var add_shape_grid := VBoxContainer.new()
	add_shape_grid.add_theme_constant_override(&"separation", 4)
	var add_shape_row1 := HBoxContainer.new()
	add_shape_row1.add_theme_constant_override(&"separation", 4)
	var add_shape_row2 := HBoxContainer.new()
	add_shape_row2.add_theme_constant_override(&"separation", 4)
	_add_shape_btn(add_shape_row1, Btn.ADD_SQUARE, ShapeTypes.Type.SQUARE, PackedStringArray(["Q"]),
		RichTooltip.title("Square") + "\nRight-click for more shapes", true)
	_add_shape_btn(add_shape_row1, Btn.ADD_TRIANGLE, ShapeTypes.Type.TRIANGLE, PackedStringArray(),
		RichTooltip.title("Triangle"), false)
	_add_shape_btn(add_shape_row2, Btn.ADD_CIRCLE, ShapeTypes.Type.CIRCLE, PackedStringArray(),
		RichTooltip.title("Circle"), false)
	_add_shape_btn(add_shape_row2, Btn.ADD_CAPSULE, ShapeTypes.Type.CAPSULE, PackedStringArray(),
		RichTooltip.title("Capsule") + "\nRight-click for vertical orientation", false)
	for b in [Btn.ADD_SQUARE, Btn.ADD_TRIANGLE, Btn.ADD_CIRCLE, Btn.ADD_CAPSULE]:
		var tb := _buttons[b] as ToolButton
		tb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_shape_grid.add_child(add_shape_row1)
	add_shape_grid.add_child(add_shape_row2)
	vb.add_child(add_shape_grid)
	var line_tip := "Click to place points\n%s to finish\n%s undoes last point\n%s cancels" % [
		RichTooltip.key("Click last point / Enter"), RichTooltip.key("Right-click"), RichTooltip.key("Esc")]
	_add(vb, Btn.LINE, ToolButton.Glyph.LINE, "Line", PackedStringArray(["L"]), line_tip)
	vb.add_child(HSeparator.new())
	var make_shape := ToolButton.new()
	make_shape.setup(ToolButton.Glyph.MAKE_SHAPE, "Make Shape", PackedStringArray(["Ctrl+Shift+F"]),
		RichTooltip.req("Needs 3+ vertices (Vertex mode)") + "\nBuilds a new shape, ordered around their centroid")
	make_shape.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	make_shape.disabled = true  # shell enables it once 3+ vertices are selected, see set_make_shape_enabled
	make_shape.pressed.connect(func() -> void: make_shape_requested.emit())
	vb.add_child(make_shape)
	_make_shape_btn = make_shape
	var split := ToolButton.new()
	split.setup(ToolButton.Glyph.SPLIT, "Split", PackedStringArray(),
		RichTooltip.req("Needs 2 non-adjacent vertices of one shape (Vertex mode)") + "\nCuts the shape in two along a straight line between them")
	split.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	split.disabled = true  # shell enables it once a legal 2-vertex cut is selected, see set_split_enabled
	split.pressed.connect(func() -> void: split_requested.emit())
	vb.add_child(split)
	_split_btn = split
	# Make / Release Hole share one half-width row (the Subtract / Z idiom): inverse actions on the same shapes.
	var hole_row := HBoxContainer.new()
	hole_row.add_theme_constant_override(&"separation", 4)
	var make_hole := ToolButton.new()
	make_hole.setup(ToolButton.Glyph.MAKE_HOLE, "Hole", PackedStringArray(),
		RichTooltip.title("Make Hole") + "
" + RichTooltip.req("Face or Shape mode, a shape selected") + "
Each selected shape becomes a hole of the shape directly beneath it that fully encloses it
Refused (with the reason on the status line) when nothing beneath encloses it")
	make_hole.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	make_hole.disabled = true  # shell enables it once Face/Shape mode + a selection, see set_make_hole_enabled
	make_hole.pressed.connect(func() -> void: make_hole_requested.emit())
	hole_row.add_child(make_hole)
	_make_hole_btn = make_hole
	var release_hole := ToolButton.new()
	release_hole.setup(ToolButton.Glyph.RELEASE_HOLE, "Release", PackedStringArray(),
		RichTooltip.title("Release Hole") + "
" + RichTooltip.req("A shape with holes selected, or a vertex / edge on a hole") + "
Each hole becomes a shape of its own again, right above the shape it was cut from")
	release_hole.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	release_hole.disabled = true  # shell enables it once the selection touches a hole, see set_release_hole_enabled
	release_hole.pressed.connect(func() -> void: release_hole_requested.emit())
	hole_row.add_child(release_hole)
	_release_hole_btn = release_hole
	for hb in [make_hole, release_hole]:
		hb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(hole_row)
	var hull := ToolButton.new()
	hull.setup(ToolButton.Glyph.HULL, "Hull", PackedStringArray(), _hull_tip(true))
	hull.set_variant(true)  # Hull's default mode replaces the originals (the shell pushes the stored one)
	# An overlay toggle like Grow's (open/closed state), outside the exclusive tool group.
	hull.disabled = true  # shell enables it once Face/Shape mode + a selected shape, see set_hull_enabled
	hull.toggled.connect(func(on: bool) -> void: hull_toggled.emit(on, hull.get_global_rect()))
	_wire_right_click_mode(hull, hull_mode_toggled)
	vb.add_child(hull)
	_hull_btn = hull
	var bridge := ToolButton.new()
	bridge.setup(ToolButton.Glyph.BRIDGE, "Bridge", PackedStringArray(),
		RichTooltip.req("Needs 4 vertices: the gap's 2 corners on each of 2 shapes (Vertex mode)") + "
Opens a panel: pick which shape keeps its name and paint, and the two join into one, filling only the gap between them")
	# An overlay toggle like Grow's and Hull's (open/closed state), outside the exclusive tool group.
	bridge.disabled = true  # shell enables it once the picked corners are 2 on each of 2 shapes, see set_bridge_enabled
	bridge.toggled.connect(func(on: bool) -> void: bridge_toggled.emit(on, bridge.get_global_rect()))
	vb.add_child(bridge)
	_bridge_btn = bridge
	var grow := ToolButton.new()
	grow.setup(ToolButton.Glyph.GROW, "Grow", PackedStringArray(), _grow_tip(false))
	# An overlay toggle (open/closed state), built outside _add() so it never joins the exclusive tool
	# group -- the TargetPickPanel it opens is a page of the bottom dock, see TARGET_PICK.md.
	grow.disabled = true  # shell enables it once Face/Shape mode + a selected shape, see set_grow_enabled
	grow.toggled.connect(func(on: bool) -> void: grow_toggled.emit(on, grow.get_global_rect()))
	_wire_right_click_mode(grow, grow_mode_toggled)
	vb.add_child(grow)
	_grow_btn = grow
	var mirror_shape_trigger := ToolButton.new()
	mirror_shape_trigger.setup(ToolButton.Glyph.MIRROR_SHAPE_MENU, "Mirror Shape", PackedStringArray(),
		RichTooltip.req("Shape/Face mode, needs a selection") + "\nPick a direction to mirror one half onto the other")
	mirror_shape_trigger.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	mirror_shape_trigger.disabled = true  # shell enables it once Shape/Face mode + a selection, see set_mirror_shape_enabled
	mirror_shape_trigger.pressed.connect(func() -> void: mirror_shape_menu_requested.emit(mirror_shape_trigger.get_global_rect()))
	vb.add_child(mirror_shape_trigger)
	_mirror_shape_trigger_btn = mirror_shape_trigger
	var flip_shape_trigger := ToolButton.new()
	flip_shape_trigger.setup(ToolButton.Glyph.FLIP_MENU, "Flip Shape", PackedStringArray(),
		RichTooltip.req("Shape/Face/Layer mode, needs a selection") + "\nPick an axis to flip in place")
	flip_shape_trigger.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	flip_shape_trigger.disabled = true  # shell enables it once Shape/Face/Layer mode + a selection, see set_flip_shape_enabled
	flip_shape_trigger.pressed.connect(func() -> void: flip_shape_menu_requested.emit(flip_shape_trigger.get_global_rect()))
	vb.add_child(flip_shape_trigger)
	_flip_shape_trigger_btn = flip_shape_trigger
	# A persistent op-page toggle, joining Filter/Subtract/Simplify in the dock's
	# mutually-exclusive page slot -- see .claude/docs/FIT_CANVAS.md. It keeps the old wheel-driven
	# Scale button's slot and glyph but is a different tool: it opens FitCanvasPanel. Built outside
	# _add() so it never joins the exclusive tool ButtonGroup -- pressing it must not unpress the
	# active edit mode. toggle_mode stays true (setup()'s default): open/closed state.
	var fit_btn := ToolButton.new()
	fit_btn.setup(ToolButton.Glyph.RESIZE, "Fit", PackedStringArray(),
		RichTooltip.title("Fit Canvas") + "\nResizes the whole asset onto a smaller power-of-two frame (8, 16, 32 ...), previewed live before Apply\nVertices the smaller frame cannot show are simplified away")
	fit_btn.toggled.connect(func(on: bool) -> void: fit_toggled.emit(on, fit_btn.get_global_rect()))
	fit_btn.disabled = true  # shell enables it once the asset offers a smaller frame, see set_fit_enabled
	vb.add_child(fit_btn)
	_fit_btn = fit_btn
	vb.add_child(HSeparator.new())
	var center_view := ToolButton.new()
	center_view.setup(ToolButton.Glyph.CENTER_VIEW, "Center", PackedStringArray(),
		"Center view on artwork\nKeeps current zoom")
	center_view.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	center_view.pressed.connect(func() -> void: center_view_pressed.emit())
	vb.add_child(center_view)
	_center_view_btn = center_view

	var dup_scale_gesture := "%s to resize (%s: decimal steps)\n%s: Uniform/Inset\n%s/click to commit, %s cancels" % [
		RichTooltip.key("Scroll"), RichTooltip.key("Alt"), RichTooltip.key("Right-click"), RichTooltip.key("Enter"), RichTooltip.key("Esc")]
	_add(vb, Btn.DUP_SCALE, ToolButton.Glyph.DUP_SCALE, "Dup Scale", PackedStringArray(),
		RichTooltip.req("Mouse-only") + "\nDuplicates around center, previewed live -- see the Decimal Grid panel for placement options\n" + dup_scale_gesture)

	vb.add_child(HSeparator.new())
	# PERSISTENT overlay toggle, not a tool-mode button -- built outside _add() for the same reason
	# the SVG kind's own Filter button is (see _build_svg_group): it must not join the exclusive
	# _group, which would unpress whichever tool mode is active the moment it opens. See
	# .claude/docs/FILTER.md.
	var grid_filter := ToolButton.new()
	grid_filter.setup(ToolButton.Glyph.FILTER, "Filter", PackedStringArray(),
		RichTooltip.title("Filter") + "
Narrows the face selection live by fill colour, area, vertex count, layer, role or side
Starts from the current selection, or the whole document if nothing is selected")
	grid_filter.toggled.connect(func(on: bool) -> void: grid_filter_toggled.emit(on, grid_filter.get_global_rect()))
	vb.add_child(grid_filter)
	_grid_filter_btn = grid_filter
	var select_by_color := ToolButton.new()
	select_by_color.setup(ToolButton.Glyph.SELECT_BY_COLOR, "Select by Color", PackedStringArray(),
		RichTooltip.req("Shape/Face mode, a solid-painted shape selected") + "\nAdds every other visible shape painted with the same solid color as the selection\nGradient, texture and vertex-colored shapes are ignored")
	select_by_color.toggle_mode = false  # momentary action, not a persistent tool/overlay toggle
	select_by_color.disabled = true  # shell enables it once Shape/Face mode + a solid-painted shape, see set_select_by_color_enabled
	select_by_color.pressed.connect(func() -> void: select_by_color_requested.emit())
	vb.add_child(select_by_color)
	_select_by_color_btn = select_by_color
	var focus_bench := ToolButton.new()
	focus_bench.setup(ToolButton.Glyph.FOCUS, "Focus Bench", PackedStringArray(),
		RichTooltip.req("A grid asset with shapes") + "\nWalks the asset's shapes in similarity groups (colour + size), a few at a time\nBefore | After preview for Select, Simplify, Hull, Grow, Bridge, Subtract and Outline")
	focus_bench.toggle_mode = false  # momentary: opens a workspace, not a persistent tool
	focus_bench.disabled = true  # shell enables it once the document has shapes, see set_focus_bench_enabled
	focus_bench.pressed.connect(func() -> void: focus_bench_requested.emit())
	vb.add_child(focus_bench)
	_focus_bench_btn = focus_bench
	# PERSISTENT overlay toggles, joining Filter as a mutually-exclusive pair in the dock's page slot
	# -- see .claude/docs/SUBTRACT.md. Also built outside _add() for the same
	# reason as its two neighbours. The two share one half-width row (the SVG group's overlay_row
	# idiom): same panel, same preview, same Apply -- they differ only in WHICH shapes cut which.
	var subtract_row := HBoxContainer.new()
	subtract_row.add_theme_constant_override(&"separation", 4)
	var subtract := ToolButton.new()
	subtract.setup(ToolButton.Glyph.SUBTRACT, "Subtract", PackedStringArray(),
		RichTooltip.req("Needs 2+ shapes selected (Face or Shape mode)") + "
Removes the front-most selected shape's area from the others, previewed live before Apply
Curved edges are kept -- the result is refit back to curves")
	subtract.toggled.connect(func(on: bool) -> void: subtract_toggled.emit(on, subtract.get_global_rect()))
	subtract.disabled = true  # shell enables it once 2+ legal shapes are selected, see set_subtract_enabled
	subtract_row.add_child(subtract)
	_subtract_btn = subtract
	var subtract_z := ToolButton.new()
	subtract_z.setup(ToolButton.Glyph.SUBTRACT_Z, "Z", PackedStringArray(),
		RichTooltip.req("2+ shapes selected (Face or Shape mode), or nothing selected for the whole asset") + "
Every shape loses what the shapes IN FRONT of it cover
The art looks the same -- only the hidden overdraw underneath is removed")
	subtract_z.toggled.connect(func(on: bool) -> void: subtract_z_toggled.emit(on, subtract_z.get_global_rect()))
	subtract_z.disabled = true  # shell enables it with its own gate, see set_subtract_enabled
	subtract_row.add_child(subtract_z)
	_subtract_z_btn = subtract_z
	for cb in [subtract, subtract_z]:
		cb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(subtract_row)
	# A persistent op-page toggle, joining Filter/Subtract in the same
	# mutually-exclusive page slot -- see .claude/docs/SIMPLIFY.md. Built outside _add() for the same
	# reason as its neighbours: joining the exclusive tool ButtonGroup would unpress the
	# active edit mode. The editor's one vertex optimizer: the SVG column has none of its own.
	var simplify := ToolButton.new()
	simplify.setup(ToolButton.Glyph.DECIMAL_GRID, "Simplify", PackedStringArray(),
		RichTooltip.req("Selected shapes (Face, Shape or Layer mode), or nothing selected for the whole asset") + "
Reduces each shape's vertex count, previewed live before Apply
The detail moves into curved edges, and every shape keeps its name, tags and paint")
	simplify.toggled.connect(func(on: bool) -> void: simplify_toggled.emit(on, simplify.get_global_rect()))
	simplify.disabled = true  # shell enables it once a legal shape is selected, see set_simplify_enabled
	vb.add_child(simplify)
	_simplify_btn = simplify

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
## The SVG asset kind's tool column. Short by design: an SVG node tree has no vertex/edge/face
## distinction to switch between, so there is one selection tool rather than six modes.
##
## Reuses existing ToolButton glyphs rather than adding new ones -- SHAPE reads as "pick a whole
## object", which is exactly what this does.
func _build_svg_group() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override(&"separation", 6)
	vb.visible = false
	_add(vb, Btn.SVG_SELECT, ToolButton.Glyph.SHAPE, "Select",
		PackedStringArray(), RichTooltip.title("Select") + "
Click a shape to pick it, drag to move,
drag empty space to marquee")
	_add(vb, Btn.SVG_NODE, ToolButton.Glyph.VERTEX, "Nodes",
		PackedStringArray(), RichTooltip.title("Edit nodes") + "
Drag anchors and their handles
Double-click a segment to add an anchor
Right-click an anchor to remove it")
	_add(vb, Btn.SVG_PEN, ToolButton.Glyph.LINE, "Pen",
		PackedStringArray(), RichTooltip.title("Pen") + "
Click for a corner, drag for a curve
Click the first anchor to close
Enter finishes, Esc discards")
	vb.add_child(HSeparator.new())

	# No optimizing buttons here (user rule, 2026-09-28): an SVG asset is optimized only after
	# conversion, on its grid copy (Simplify / Filter / Fit) -- see .claude/docs/SIMPLIFY.md.
	#
	# Filter / Colors -- both PERSISTENT overlay toggles, so toggle_mode stays true: pressed means
	# "the matching dock page is open". Built outside _add() -- neither may join the exclusive
	# _group, which would unpress whichever tool mode is active the moment either opens. They share
	# one row as two half-width buttons.
	var overlay_row := HBoxContainer.new()
	overlay_row.add_theme_constant_override(&"separation", 4)
	var svg_filter := ToolButton.new()
	svg_filter.setup(ToolButton.Glyph.FILTER, "Filter", PackedStringArray(),
		RichTooltip.title("Filter") + "
Narrows the SVG selection live by fill/outline colour, area or anchor count
Starts from the current selection, or the whole document if nothing is selected")
	svg_filter.toggled.connect(func(on: bool) -> void: svg_filter_toggled.emit(on, svg_filter.get_global_rect()))
	overlay_row.add_child(svg_filter)
	_svg_filter_btn = svg_filter
	var svg_colors := ToolButton.new()
	svg_colors.setup(ToolButton.Glyph.PALETTE, "Colors", PackedStringArray(),
		RichTooltip.title("Similar Colors") + "
Suggests groups of shapes with near-identical fill colours to repaint together
Starts from the current selection, or the whole document if nothing is selected")
	svg_colors.toggled.connect(func(on: bool) -> void: svg_colors_toggled.emit(on, svg_colors.get_global_rect()))
	overlay_row.add_child(svg_colors)
	_svg_colors_btn = svg_colors
	for cb in [svg_filter, svg_colors]:
		cb.custom_minimum_size.x = ToolButton.BTN_SIZE.x * 0.5 - 2.0
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(overlay_row)
	return vb


## Shows the tool column that matches the open document's kind and hides the other. Called from
## EditorShell._apply_document_kind.
func set_kind(is_svg: bool) -> void:
	if _grid_group != null:
		_grid_group.visible = not is_svg
	if _svg_group != null:
		_svg_group.visible = is_svg


func button_group() -> ButtonGroup:
	return _group


## The view-pref toggle grid at the bottom of the column; the shell seeds and listens to it.
func view_options() -> ViewOptionsPanel:
	return _view_options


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


## Greys out the Fit button -- shell calls this whenever the document changes: it is enabled only
## while the asset offers a smaller power-of-two frame (FitCanvas.ladder non-empty). No selection or
## mode gate, unlike its sibling op pages: a fit resizes the whole asset.
func set_fit_enabled(enabled: bool) -> void:
	if _fit_btn != null:
		_fit_btn.disabled = not enabled


## Resyncs the Fit button's pressed state without emitting `fit_toggled` -- same contract as
## set_simplify_pressed/set_subtract_pressed. Shell calls it when the panel opens or closes from
## somewhere other than the button itself (Esc, a sibling overlay opening, a doc-kind switch).
func set_fit_pressed(on: bool) -> void:
	if _fit_btn != null:
		_fit_btn.set_pressed_state(on)


## Greys out the Mirror Shape trigger button -- shell calls this on every mode switch/selection
## change, enabled only in Shape mode with something selected.
func set_mirror_shape_enabled(enabled: bool) -> void:
	if _mirror_shape_trigger_btn != null:
		_mirror_shape_trigger_btn.disabled = not enabled


## Greys out the Flip Shape trigger button -- shell calls this on every mode switch/selection
## change, enabled only in Shape, Face or Layer mode with something selected (one mode wider than
## Mirror Shape's set_mirror_shape_enabled -- see OpScope.face_shape_layer_mode for why).
func set_flip_shape_enabled(enabled: bool) -> void:
	if _flip_shape_trigger_btn != null:
		_flip_shape_trigger_btn.disabled = not enabled


## Greys out the Make Shape button -- shell calls this on every selection change, enabled only
## once 3+ vertices are selected.
func set_make_shape_enabled(enabled: bool) -> void:
	if _make_shape_btn != null:
		_make_shape_btn.disabled = not enabled


## Greys out the Split button -- shell calls this on every selection change, enabled only in Vertex
## mode when exactly 2 non-adjacent vertices of one shape are selected (see
## VertexEdgeOps.split_candidate_face).
func set_split_enabled(enabled: bool) -> void:
	if _split_btn != null:
		_split_btn.disabled = not enabled


## Greys out the Make Hole button -- shell calls this on every selection change, enabled only in Face or Shape
## mode with a shape selected (the reason a pick has no encloser is reported on click, FaceHoles.plan_make).
func set_make_hole_enabled(enabled: bool) -> void:
	if _make_hole_btn != null:
		_make_hole_btn.disabled = not enabled


## Greys out the Release Hole button -- enabled while the selection touches a hole (FaceHoles.touched_holes).
func set_release_hole_enabled(enabled: bool) -> void:
	if _release_hole_btn != null:
		_release_hole_btn.disabled = not enabled


## Enables the Focus Bench button: the open document is a grid asset with at least one shape (`FocusBenchController.refusal`).
## `why` (the gate's refusal text) is shown in the tooltip while the button is greyed out.
func set_focus_bench_enabled(enabled: bool, why: String = "") -> void:
	if _focus_bench_btn != null:
		_focus_bench_btn.disabled = not enabled
		_focus_bench_btn.set_blocked("" if enabled else why)


func focus_bench_button() -> ToolButton:
	return _focus_bench_btn


## Greys out the Select by Color button -- shell calls this on every selection change, enabled only in Face or
## Shape mode with a solid-painted shape selected (SelectByColor.refusal).
func set_select_by_color_enabled(enabled: bool, why: String = "") -> void:
	if _select_by_color_btn != null:
		_select_by_color_btn.disabled = not enabled
		_select_by_color_btn.set_blocked("" if enabled else why)


## Greys out the Hull button -- shell calls this on every selection change, enabled only in Face or
## Shape mode with a shape selected. The finer legality lives in the panel's refusal line
## (HullOps.hull_refusal needs the target, which is only picked once the panel is open).
func set_hull_enabled(enabled: bool) -> void:
	if _hull_btn != null:
		_hull_btn.disabled = not enabled


## Shows Hull's sticky right-click mode: the hollow-dots glyph variant and the tooltip's ON/OFF line.
## The shell owns the mode (persisted in Settings); this only reflects it.
func set_hull_delete(on: bool) -> void:
	if _hull_btn != null:
		_hull_btn.set_variant(on)
		_hull_btn.set_tip(_hull_tip(on))


func _hull_tip(delete_originals: bool) -> String:
	var what := "Replaces them with one shape wrapped around all of them, gaps filled" if delete_originals \
		else "Adds one shape wrapped around all of them, behind them: the gaps fill, the originals stay"
	return RichTooltip.req("Needs shapes selected (Face or Shape mode)") + "\n" \
		+ "Opens a panel: pick the shape the hull takes its paint from\n" + what + "\n" \
		+ _delete_mode_line("the originals", delete_originals)

## Greys out the Bridge button -- shell calls this on every selection change, enabled only in Vertex
## mode when the picked corners are the gap's 2 on each of 2 shapes (the cheap ShapeBridge.pair); the
## geometry's legality is the panel's report.
func set_bridge_enabled(enabled: bool) -> void:
	if _bridge_btn != null:
		_bridge_btn.disabled = not enabled


## Greys out the Grow button -- shell calls this on every selection change, enabled only in Face or Shape
## mode with a shape selected. The finer legality lives in the panel's refusal line (the plan needs a
## target, which is only picked once the panel is open).
func set_grow_enabled(enabled: bool) -> void:
	if _grow_btn != null:
		_grow_btn.disabled = not enabled


## Resyncs which target-op button reads as open, without emitting any `*_toggled` -- same contract as
## set_subtract_pressed. `op` is a TargetOps.Op, or -1 for none; the others are always unpressed, since
## one TargetPickPanel cannot be open for two ops at once.
func set_target_op_pressed(op: int) -> void:
	if _grow_btn != null:
		_grow_btn.set_pressed_state(op == TargetOps.Op.GROW)
	if _hull_btn != null:
		_hull_btn.set_pressed_state(op == TargetOps.Op.HULL)
	if _bridge_btn != null:
		_bridge_btn.set_pressed_state(op == TargetOps.Op.BRIDGE)


## Shows Grow's sticky right-click mode: the dashed-square glyph variant and the tooltip's ON/OFF line.
## The shell owns the mode (persisted in Settings); this only reflects it.
func set_grow_delete(on: bool) -> void:
	if _grow_btn != null:
		_grow_btn.set_variant(on)
		_grow_btn.set_tip(_grow_tip(on))


func _grow_tip(delete_others: bool) -> String:
	return RichTooltip.req("Needs shapes selected (Face or Shape mode)") + "\n" \
		+ "Opens a panel: pick the shape that grows, and it grows over the selected shapes touching it at shared or coincident vertices\n" \
		+ _delete_mode_line("the others", delete_others)


## The tooltip line of a sticky right-click "also delete" mode (Grow, Hull).
func _delete_mode_line(what: String, on: bool) -> String:
	return "%s: also delete %s (%s)" % [RichTooltip.key("Right-click"), what, "ON" if on else "OFF"]


## A sticky right-click mode on a momentary action button (Grow, Hull): a right-click emits `toggled`
## and never runs the action. A disabled button still gets gui_input, so the mode can be armed before
## anything is selected.
func _wire_right_click_mode(btn: ToolButton, mode_toggled: Signal) -> void:
	btn.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			mode_toggled.emit()
			btn.accept_event())


## Resyncs the Filter button's pressed state without emitting `svg_filter_toggled` -- the shell calls
## this when IT closes the panel (document switch, kind change), not the user clicking the button.
func set_svg_filter_pressed(on: bool) -> void:
	if _svg_filter_btn != null:
		_svg_filter_btn.set_pressed_state(on)


## Resyncs the Colors button's pressed state without emitting `svg_colors_toggled` -- the shell calls
## this when IT closes the panel (document switch, kind change, opening Filter), not the user
## clicking the button.
func set_svg_colors_pressed(on: bool) -> void:
	if _svg_colors_btn != null:
		_svg_colors_btn.set_pressed_state(on)


## Resyncs the grid Filter button's pressed state without emitting `grid_filter_toggled` -- the
## shell calls this when IT closes the panel (document switch, kind change), not the user clicking
## the button. Same contract as set_svg_filter_pressed.
func set_grid_filter_pressed(on: bool) -> void:
	if _grid_filter_btn != null:
		_grid_filter_btn.set_pressed_state(on)



## Greys out the two Subtract buttons -- shell calls this from the same selection/mode/document
## cascade Hull's own gate uses, since this op is scoped by the SELECTION. `z_enabled` (defaults to
## `enabled`) is Subtract Z's own gate: with nothing selected it covers the whole asset while plain
## Subtract, which needs a front-most pick, stays grey. The finer legality still lives in the panel's
## own refusal line (ShapeSubtract.refusal/refusal_z), which can say WHY an otherwise-legal-looking
## selection is not cuttable -- something a greyed-out button cannot.
func set_subtract_enabled(enabled: bool, z_enabled: bool = enabled) -> void:
	if _subtract_btn != null:
		_subtract_btn.disabled = not enabled
	if _subtract_z_btn != null:
		_subtract_z_btn.disabled = not z_enabled


## Resyncs the Subtract buttons' pressed state without emitting either `*_toggled` -- same contract
## as set_grid_filter_pressed. `z` picks WHICH of the two reads as open; the
## other is always unpressed, since one panel cannot be in both modes at once.
func set_subtract_pressed(on: bool, z: bool = false) -> void:
	if _subtract_btn != null:
		_subtract_btn.set_pressed_state(on and not z)
	if _subtract_z_btn != null:
		_subtract_z_btn.set_pressed_state(on and z)


## Greys out the Simplify button -- shell calls this from the same selection/mode/document cascade
## Subtract's own gate uses. The finer legality still lives in the panel's own refusal line
## (ShapeSimplify.refusal), which can say WHY an otherwise-legal-looking selection cannot be
## simplified -- something a greyed-out button cannot.
func set_simplify_enabled(enabled: bool) -> void:
	if _simplify_btn != null:
		_simplify_btn.disabled = not enabled


## Resyncs the Simplify button's pressed state without emitting `simplify_toggled` -- same contract
## as set_grid_filter_pressed/set_subtract_pressed.
func set_simplify_pressed(on: bool) -> void:
	if _simplify_btn != null:
		_simplify_btn.set_pressed_state(on)


## Repaint each tool button's shortcut keycaps from the live bindings (after a rebind). The Mirror
## Shape/Flip Shape trigger buttons have no single combo of their own -- each opens a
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
	if _make_shape_btn != null:
		_make_shape_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_MAKE_SHAPE))
	if _split_btn != null:
		_split_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_SPLIT_FACE))
	if _make_hole_btn != null:
		_make_hole_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_MAKE_HOLE))
	if _release_hole_btn != null:
		_release_hole_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_RELEASE_HOLE))
	if _hull_btn != null:
		_hull_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_HULL_SHAPES))
	if _bridge_btn != null:
		_bridge_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_BRIDGE_SHAPES))
	if _grow_btn != null:
		_grow_btn.set_keys(shortcuts.display_strings(ShortcutActions.SEL_GROW_SHAPES))
	if _mirror_shape_trigger_btn != null:
		_mirror_shape_trigger_btn.set_dir_mod(_shared_family_modifier(shortcuts, {
			ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT: PackedInt32Array([KEY_RIGHT]),
			ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT: PackedInt32Array([KEY_LEFT]),
			ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM: PackedInt32Array([KEY_DOWN]),
			ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP: PackedInt32Array([KEY_UP]),
		}))
	if _flip_shape_trigger_btn != null:
		# Flip has only 2 (symmetric) directions, not 4 -- either arrow of the matching axis counts,
		# unlike Mirror Shape's one-specific-arrow-per-action mapping above. (The MIRROR_CURVE_*
		# family has no trigger button of its own any more -- the Curve panel's own Copy/Paste
		# replaced it -- so those 4 actions are keyboard-only now, with no badge to refresh.)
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
