class_name ShortcutActions
## The registry of every rebindable keyboard action: stable StringName ids, their factory-default
## key combos, human labels, grouping, and display order. Pure data + free functions (no state, no
## UI) — the single source of truth shared by ShortcutMap (resolve/persist), the editor shell
## (dispatch), and the shortcuts dialog (rows). A "combo" is an int: a keycode OR'd with KEY_MASK_*
## modifier bits (e.g. KEY_S | KEY_MASK_CTRL), the same value InputEventKey.get_keycode_with_modifiers()
## returns and OS.get_keycode_string() renders ("Ctrl+S").

# --- Action ids -------------------------------------------------------------
const FILE_NEW := &"file_new"
const FILE_OPEN := &"file_open"
const FILE_SAVE := &"file_save"
const FILE_SAVE_AS := &"file_save_as"
const FILE_EXPORT := &"file_export"
const FILE_PREVIOUS_ASSET := &"file_previous_asset"
## Ctrl+Shift+V: parse SVG markup from the OS clipboard into an SVG-kind asset (into the open grid asset's active layer
## when a grid asset is open, `SvgGridPaste`). Deliberately its own
## action rather than a branch inside REF_PASTE, which already arbitrates three separate in-process
## clipboards (geometry, painting, curve) before it ever reaches the OS one.
const SVG_PASTE := &"svg_paste"
## Ctrl+Alt+V: SVG_PASTE straight to a grid asset -- the SVG source is stored but never opened, and
## the SvgGridPipeline conversion is what lands on the canvas (see ShellSvgImport.paste_as_grid).
const SVG_PASTE_AS_GRID := &"svg_paste_as_grid"
## The "Open SVG" file-bar button: reads a real .svg file off disk into a brand-new SVG-kind asset.
const SVG_OPEN_FILE := &"svg_open_file"
const EDIT_UNDO := &"edit_undo"
const EDIT_REDO := &"edit_redo"
const REF_PASTE := &"ref_paste"
const SEL_COPY := &"sel_copy"
const SEL_DUPLICATE := &"sel_duplicate"
const SEL_MAKE_SHAPE := &"sel_make_shape"
const SEL_SPLIT_FACE := &"sel_split_face"
const SEL_MAKE_HOLE := &"sel_make_hole"
const SEL_RELEASE_HOLE := &"sel_release_hole"
const SEL_HULL_SHAPES := &"sel_hull_shapes"
const SEL_BRIDGE_SHAPES := &"sel_bridge_shapes"
const SEL_GROW_SHAPES := &"sel_grow_shapes"
const TOOL_ADD_SQUARE := &"tool_add_square"
const TOOL_ADD_TRIANGLE := &"tool_add_triangle"
const TOOL_ADD_DIAMOND := &"tool_add_diamond"
const TOOL_ADD_HEXAGON := &"tool_add_hexagon"
const TOOL_ADD_OCTAGON := &"tool_add_octagon"
const TOOL_ADD_CIRCLE := &"tool_add_circle"
const TOOL_ADD_CAPSULE := &"tool_add_capsule"
const MODE_VERTEX := &"mode_vertex"
const MODE_EDGE := &"mode_edge"
const MODE_FACE := &"mode_face"
const MODE_SHAPE := &"mode_shape"
const MODE_CURVE := &"mode_curve"
const MODE_LAYER := &"mode_layer"
## The Outline mode (select shapes / layers to set and edit their outline); the non-numpad 0.
const MODE_OUTLINE := &"mode_outline"
const CURVE_CYCLE_KIND := &"curve_cycle_kind"
const TOOL_PAINT := &"tool_paint"
const TOOL_GRADIENT := &"tool_gradient"
const TOOL_PATTERN := &"tool_pattern"
const TOOL_REFERENCE := &"tool_reference"
const TOOL_LINE := &"tool_line"
const MIRROR_SHAPE_LEFT_TO_RIGHT := &"mirror_shape_left_to_right"
const MIRROR_SHAPE_RIGHT_TO_LEFT := &"mirror_shape_right_to_left"
const MIRROR_SHAPE_TOP_TO_BOTTOM := &"mirror_shape_top_to_bottom"
const MIRROR_SHAPE_BOTTOM_TO_TOP := &"mirror_shape_bottom_to_top"
const FLIP_SHAPE_HORIZONTAL := &"flip_shape_horizontal"
const FLIP_SHAPE_VERTICAL := &"flip_shape_vertical"
const MIRROR_CURVE_LEFT_TO_RIGHT := &"mirror_curve_left_to_right"
const MIRROR_CURVE_RIGHT_TO_LEFT := &"mirror_curve_right_to_left"
const MIRROR_CURVE_TOP_TO_BOTTOM := &"mirror_curve_top_to_bottom"
const MIRROR_CURVE_BOTTOM_TO_TOP := &"mirror_curve_bottom_to_top"
const TOOL_DUP_SCALE := &"tool_dup_scale"
const VIEW_TILING := &"view_tiling"
const VIEW_SHOW_VERTICES := &"view_show_vertices"
const VIEW_SHOW_EDGES := &"view_show_edges"
const VIEW_SHOW_CURVE_HANDLES := &"view_show_curve_handles"
const VIEW_SHOW_TILE_GRID := &"view_show_tile_grid"
const VIEW_GRADIENT_ANGLE_SNAP := &"view_gradient_angle_snap"
const VIEW_SHOW_DECIMAL_GRID := &"view_show_decimal_grid"
const VIEW_CENTER := &"view_center"
const VIEW_FIT := &"view_fit"
const VIEW_FRAME_SELECTION := &"view_frame_selection"
const VIEW_ZOOM_IN := &"view_zoom_in"
const VIEW_ZOOM_OUT := &"view_zoom_out"
const VIEW_SHOW_GRID := &"view_show_grid"
const VIEW_SHOW_SEAMS := &"view_show_seams"
const SEL_ALL := &"sel_all"
const SEL_DELETE := &"sel_delete"
const SEL_BRING_TO_FRONT := &"sel_bring_to_front"
const SEL_BRING_FORWARD := &"sel_bring_forward"
const SEL_SEND_BACKWARD := &"sel_send_backward"
const SEL_SEND_TO_BACK := &"sel_send_to_back"
const GESTURE_CANCEL := &"gesture_cancel"
const GESTURE_CONFIRM := &"gesture_confirm"
const NUDGE_LEFT := &"nudge_left"
const NUDGE_RIGHT := &"nudge_right"
const NUDGE_UP := &"nudge_up"
const NUDGE_DOWN := &"nudge_down"


## Display order (also the canonical id list). Grouped by category() into headers in the dialog.
static func order() -> Array[StringName]:
	return [
		FILE_NEW, FILE_OPEN, FILE_SAVE, FILE_SAVE_AS, FILE_EXPORT, FILE_PREVIOUS_ASSET, SVG_PASTE, SVG_PASTE_AS_GRID, SVG_OPEN_FILE,
		EDIT_UNDO, EDIT_REDO, SEL_COPY, REF_PASTE, SEL_DUPLICATE, SEL_ALL, SEL_MAKE_SHAPE, SEL_SPLIT_FACE, SEL_MAKE_HOLE, SEL_RELEASE_HOLE, SEL_HULL_SHAPES, SEL_BRIDGE_SHAPES, SEL_GROW_SHAPES, SEL_DELETE,
		SEL_BRING_TO_FRONT, SEL_BRING_FORWARD, SEL_SEND_BACKWARD, SEL_SEND_TO_BACK,
		TOOL_ADD_SQUARE, TOOL_ADD_TRIANGLE, TOOL_ADD_DIAMOND, TOOL_ADD_HEXAGON, TOOL_ADD_OCTAGON, TOOL_ADD_CIRCLE, TOOL_ADD_CAPSULE, MODE_VERTEX, MODE_EDGE, MODE_FACE, MODE_SHAPE, MODE_CURVE, MODE_LAYER, MODE_OUTLINE, CURVE_CYCLE_KIND, TOOL_PAINT, TOOL_GRADIENT, TOOL_PATTERN, TOOL_REFERENCE, TOOL_LINE, MIRROR_SHAPE_LEFT_TO_RIGHT, MIRROR_SHAPE_RIGHT_TO_LEFT, MIRROR_SHAPE_TOP_TO_BOTTOM, MIRROR_SHAPE_BOTTOM_TO_TOP, FLIP_SHAPE_HORIZONTAL, FLIP_SHAPE_VERTICAL, MIRROR_CURVE_LEFT_TO_RIGHT, MIRROR_CURVE_RIGHT_TO_LEFT, MIRROR_CURVE_TOP_TO_BOTTOM, MIRROR_CURVE_BOTTOM_TO_TOP, TOOL_DUP_SCALE,
		VIEW_TILING, VIEW_SHOW_VERTICES, VIEW_SHOW_EDGES, VIEW_SHOW_CURVE_HANDLES, VIEW_SHOW_TILE_GRID, VIEW_GRADIENT_ANGLE_SNAP, VIEW_SHOW_DECIMAL_GRID, VIEW_CENTER, VIEW_FIT, VIEW_FRAME_SELECTION, VIEW_ZOOM_IN, VIEW_ZOOM_OUT, VIEW_SHOW_GRID, VIEW_SHOW_SEAMS,
		GESTURE_CANCEL, GESTURE_CONFIRM, NUDGE_LEFT, NUDGE_RIGHT, NUDGE_UP, NUDGE_DOWN,
	]


## Factory defaults — mirrors the bindings that were hardcoded in editor_shell. Fresh copy per call
## so callers can mutate the result without corrupting the registry.
static func defaults() -> Dictionary[StringName, PackedInt32Array]:
	var d: Dictionary[StringName, PackedInt32Array] = {}
	d[FILE_NEW] = PackedInt32Array([KEY_N | KEY_MASK_CTRL])
	d[FILE_OPEN] = PackedInt32Array([KEY_O | KEY_MASK_CTRL])
	d[FILE_SAVE] = PackedInt32Array([KEY_S | KEY_MASK_CTRL])
	d[FILE_SAVE_AS] = PackedInt32Array([KEY_S | KEY_MASK_CTRL | KEY_MASK_SHIFT])
	d[FILE_EXPORT] = PackedInt32Array([KEY_E | KEY_MASK_CTRL])
	d[FILE_PREVIOUS_ASSET] = PackedInt32Array([KEY_TAB | KEY_MASK_CTRL])
	d[SVG_PASTE] = PackedInt32Array([KEY_V | KEY_MASK_CTRL | KEY_MASK_SHIFT])
	d[SVG_PASTE_AS_GRID] = PackedInt32Array([KEY_V | KEY_MASK_CTRL | KEY_MASK_ALT])
	d[SVG_OPEN_FILE] = PackedInt32Array([KEY_O | KEY_MASK_CTRL | KEY_MASK_SHIFT])
	d[EDIT_UNDO] = PackedInt32Array([KEY_Z | KEY_MASK_CTRL])
	d[EDIT_REDO] = PackedInt32Array([KEY_Z | KEY_MASK_CTRL | KEY_MASK_SHIFT, KEY_Y | KEY_MASK_CTRL])
	d[REF_PASTE] = PackedInt32Array([KEY_V | KEY_MASK_CTRL])
	d[SEL_COPY] = PackedInt32Array([KEY_C | KEY_MASK_CTRL])
	d[SEL_DUPLICATE] = PackedInt32Array([KEY_D | KEY_MASK_CTRL])
	d[SEL_MAKE_SHAPE] = PackedInt32Array([KEY_F | KEY_MASK_CTRL | KEY_MASK_SHIFT])
	d[SEL_SPLIT_FACE] = PackedInt32Array()
	d[SEL_MAKE_HOLE] = PackedInt32Array()
	d[SEL_RELEASE_HOLE] = PackedInt32Array()
	d[SEL_HULL_SHAPES] = PackedInt32Array()
	d[SEL_BRIDGE_SHAPES] = PackedInt32Array()
	d[SEL_GROW_SHAPES] = PackedInt32Array()
	d[TOOL_ADD_SQUARE] = PackedInt32Array([KEY_Q])
	d[TOOL_ADD_TRIANGLE] = PackedInt32Array()
	d[TOOL_ADD_DIAMOND] = PackedInt32Array()
	d[TOOL_ADD_HEXAGON] = PackedInt32Array()
	d[TOOL_ADD_OCTAGON] = PackedInt32Array()
	d[TOOL_ADD_CIRCLE] = PackedInt32Array()
	d[TOOL_ADD_CAPSULE] = PackedInt32Array()
	d[MODE_VERTEX] = PackedInt32Array([KEY_1])
	d[MODE_EDGE] = PackedInt32Array([KEY_2])
	d[MODE_FACE] = PackedInt32Array([KEY_3])
	d[MODE_SHAPE] = PackedInt32Array([KEY_4])
	d[MODE_CURVE] = PackedInt32Array([KEY_5])
	d[MODE_LAYER] = PackedInt32Array([KEY_6])
	d[MODE_OUTLINE] = PackedInt32Array([KEY_0])  # the non-numpad 0; KP_0 stays free
	d[CURVE_CYCLE_KIND] = PackedInt32Array([KEY_0 | KEY_MASK_SHIFT])  # bare 0 is Outline mode
	d[TOOL_PAINT] = PackedInt32Array([KEY_G])
	d[TOOL_GRADIENT] = PackedInt32Array([KEY_G | KEY_MASK_CTRL])
	d[TOOL_PATTERN] = PackedInt32Array([KEY_G | KEY_MASK_ALT])
	d[TOOL_REFERENCE] = PackedInt32Array()
	d[TOOL_LINE] = PackedInt32Array([KEY_E])
	d[MIRROR_SHAPE_LEFT_TO_RIGHT] = PackedInt32Array()
	d[MIRROR_SHAPE_RIGHT_TO_LEFT] = PackedInt32Array()
	d[MIRROR_SHAPE_TOP_TO_BOTTOM] = PackedInt32Array()
	d[MIRROR_SHAPE_BOTTOM_TO_TOP] = PackedInt32Array()
	d[FLIP_SHAPE_HORIZONTAL] = PackedInt32Array()
	d[FLIP_SHAPE_VERTICAL] = PackedInt32Array()
	d[MIRROR_CURVE_LEFT_TO_RIGHT] = PackedInt32Array()
	d[MIRROR_CURVE_RIGHT_TO_LEFT] = PackedInt32Array()
	d[MIRROR_CURVE_TOP_TO_BOTTOM] = PackedInt32Array()
	d[MIRROR_CURVE_BOTTOM_TO_TOP] = PackedInt32Array()
	d[TOOL_DUP_SCALE] = PackedInt32Array()
	d[VIEW_TILING] = PackedInt32Array([KEY_T])
	d[VIEW_SHOW_VERTICES] = PackedInt32Array([KEY_1 | KEY_MASK_ALT])
	d[VIEW_SHOW_EDGES] = PackedInt32Array([KEY_2 | KEY_MASK_ALT])
	d[VIEW_SHOW_CURVE_HANDLES] = PackedInt32Array([KEY_5 | KEY_MASK_ALT])
	d[VIEW_SHOW_TILE_GRID] = PackedInt32Array()
	d[VIEW_GRADIENT_ANGLE_SNAP] = PackedInt32Array()  # no default key — mouse-only, click GradientSnapPanel's checkbox (bottom dock, Gradient tool only)
	d[VIEW_SHOW_DECIMAL_GRID] = PackedInt32Array([KEY_3 | KEY_MASK_ALT])
	d[VIEW_CENTER] = PackedInt32Array([KEY_C])
	d[VIEW_FIT] = PackedInt32Array([KEY_0 | KEY_MASK_CTRL])
	d[VIEW_FRAME_SELECTION] = PackedInt32Array([KEY_F])
	d[VIEW_ZOOM_IN] = PackedInt32Array([KEY_EQUAL | KEY_MASK_CTRL, KEY_KP_ADD | KEY_MASK_CTRL])
	d[VIEW_ZOOM_OUT] = PackedInt32Array([KEY_MINUS | KEY_MASK_CTRL, KEY_KP_SUBTRACT | KEY_MASK_CTRL])
	d[VIEW_SHOW_GRID] = PackedInt32Array([KEY_4 | KEY_MASK_ALT])
	d[VIEW_SHOW_SEAMS] = PackedInt32Array([KEY_6 | KEY_MASK_ALT])
	d[SEL_ALL] = PackedInt32Array([KEY_A | KEY_MASK_CTRL])
	d[SEL_DELETE] = PackedInt32Array([KEY_DELETE, KEY_BACKSPACE])
	d[SEL_BRING_TO_FRONT] = PackedInt32Array([KEY_HOME])
	d[SEL_BRING_FORWARD] = PackedInt32Array([KEY_PAGEUP])
	d[SEL_SEND_BACKWARD] = PackedInt32Array([KEY_PAGEDOWN])
	d[SEL_SEND_TO_BACK] = PackedInt32Array([KEY_END])
	d[GESTURE_CANCEL] = PackedInt32Array([KEY_ESCAPE])
	d[GESTURE_CONFIRM] = PackedInt32Array([KEY_ENTER, KEY_KP_ENTER])
	d[NUDGE_LEFT] = PackedInt32Array([KEY_A, KEY_A | KEY_MASK_SHIFT, KEY_LEFT, KEY_LEFT | KEY_MASK_SHIFT])
	d[NUDGE_RIGHT] = PackedInt32Array([KEY_D, KEY_D | KEY_MASK_SHIFT, KEY_RIGHT, KEY_RIGHT | KEY_MASK_SHIFT])
	d[NUDGE_UP] = PackedInt32Array([KEY_W, KEY_W | KEY_MASK_SHIFT, KEY_UP, KEY_UP | KEY_MASK_SHIFT])
	d[NUDGE_DOWN] = PackedInt32Array([KEY_S, KEY_S | KEY_MASK_SHIFT, KEY_DOWN, KEY_DOWN | KEY_MASK_SHIFT])
	return d


static func label(action: StringName) -> String:
	match action:
		FILE_NEW: return "New document"
		FILE_OPEN: return "Import .svgart file"
		FILE_SAVE: return "Save"
		FILE_SAVE_AS: return "Save a copy"
		FILE_EXPORT: return "Export now"
		FILE_PREVIOUS_ASSET: return "Previous asset"
		SVG_PASTE: return "Paste SVG from clipboard"
		SVG_PASTE_AS_GRID: return "Paste SVG or an image from the clipboard as a grid asset"
		SVG_OPEN_FILE: return "Open .svg file"
		EDIT_UNDO: return "Undo"
		EDIT_REDO: return "Redo"
		REF_PASTE: return "Paste"
		SEL_COPY: return "Copy"
		SEL_DUPLICATE: return "Duplicate selection"
		SEL_MAKE_SHAPE: return "Make shape from selected vertices"
		SEL_SPLIT_FACE: return "Split shape between selected vertices"
		SEL_MAKE_HOLE: return "Make Hole"
		SEL_RELEASE_HOLE: return "Release Holes"
		SEL_HULL_SHAPES: return "Hull selected shapes into one"
		SEL_BRIDGE_SHAPES: return "Bridge two shapes across the gap between the picked corners"
		SEL_GROW_SHAPES: return "Open Grow: pick the shape that grows over the selected shapes touching it"
		SEL_DELETE: return "Delete selection"
		SEL_BRING_TO_FRONT: return "Bring to front"
		SEL_BRING_FORWARD: return "Bring forward"
		SEL_SEND_BACKWARD: return "Send backward"
		SEL_SEND_TO_BACK: return "Send to back"
		TOOL_ADD_SQUARE: return "Add Square"
		TOOL_ADD_TRIANGLE: return "Add Triangle"
		TOOL_ADD_DIAMOND: return "Add Diamond"
		TOOL_ADD_HEXAGON: return "Add Hexagon"
		TOOL_ADD_OCTAGON: return "Add Octagon"
		TOOL_ADD_CIRCLE: return "Add Circle"
		TOOL_ADD_CAPSULE: return "Add Capsule"
		MODE_VERTEX: return "Vertex mode"
		MODE_EDGE: return "Edge mode"
		MODE_FACE: return "Face mode"
		MODE_SHAPE: return "Shape mode"
		MODE_CURVE: return "Curve mode"
		MODE_LAYER: return "Layer mode"
		MODE_OUTLINE: return "Outline mode"
		CURVE_CYCLE_KIND: return "Cycle curve kind"
		TOOL_PAINT: return "Set to Flat"
		TOOL_GRADIENT: return "Set to Gradient"
		TOOL_PATTERN: return "Set to Texture"
		TOOL_REFERENCE: return "Reference tool"
		TOOL_LINE: return "Line (pen) tool"
		MIRROR_SHAPE_LEFT_TO_RIGHT: return "Mirror shape left → right"
		MIRROR_SHAPE_RIGHT_TO_LEFT: return "Mirror shape right → left"
		MIRROR_SHAPE_TOP_TO_BOTTOM: return "Mirror shape top → bottom"
		MIRROR_SHAPE_BOTTOM_TO_TOP: return "Mirror shape bottom → top"
		FLIP_SHAPE_HORIZONTAL: return "Flip shape horizontal"
		FLIP_SHAPE_VERTICAL: return "Flip shape vertical"
		MIRROR_CURVE_LEFT_TO_RIGHT: return "Copy curve left → right"
		MIRROR_CURVE_RIGHT_TO_LEFT: return "Copy curve right → left"
		MIRROR_CURVE_TOP_TO_BOTTOM: return "Copy curve top → bottom"
		MIRROR_CURVE_BOTTOM_TO_TOP: return "Copy curve bottom → top"
		TOOL_DUP_SCALE: return "Duplicate & Scale tool"
		VIEW_TILING: return "Toggle tiling preview"
		VIEW_SHOW_VERTICES: return "Show vertex handles"
		VIEW_SHOW_EDGES: return "Show edges"
		VIEW_SHOW_CURVE_HANDLES: return "Show curve handles"
		VIEW_SHOW_TILE_GRID: return "Show tile-boundary guides"
		VIEW_GRADIENT_ANGLE_SNAP: return "Snap gradient handle angle"
		VIEW_SHOW_DECIMAL_GRID: return "Show decimal sub-grid"
		VIEW_CENTER: return "Center view on artwork"
		VIEW_FIT: return "Fit view to artwork"
		VIEW_FRAME_SELECTION: return "Frame selection"
		VIEW_ZOOM_IN: return "Zoom in"
		VIEW_ZOOM_OUT: return "Zoom out"
		VIEW_SHOW_GRID: return "Show grid"
		VIEW_SHOW_SEAMS: return "Show seams"
		SEL_ALL: return "Select all (in the current Edit mode)"
		GESTURE_CANCEL: return "Cancel gesture"
		GESTURE_CONFIRM: return "Confirm gesture"
		NUDGE_LEFT: return "Nudge left"
		NUDGE_RIGHT: return "Nudge right"
		NUDGE_UP: return "Nudge up"
		NUDGE_DOWN: return "Nudge down"
	return String(action)


static func category(action: StringName) -> String:
	match action:
		FILE_NEW, FILE_OPEN, FILE_SAVE, FILE_SAVE_AS, FILE_EXPORT, FILE_PREVIOUS_ASSET, SVG_PASTE, SVG_PASTE_AS_GRID, SVG_OPEN_FILE:
			return "File"
		EDIT_UNDO, EDIT_REDO, SEL_COPY, REF_PASTE, SEL_DUPLICATE, SEL_ALL, SEL_MAKE_SHAPE, SEL_SPLIT_FACE, SEL_MAKE_HOLE, SEL_RELEASE_HOLE, SEL_HULL_SHAPES, SEL_BRIDGE_SHAPES, SEL_GROW_SHAPES, SEL_DELETE:
			return "Edit"
		SEL_BRING_TO_FRONT, SEL_BRING_FORWARD, SEL_SEND_BACKWARD, SEL_SEND_TO_BACK:
			return "Arrange"
		TOOL_ADD_SQUARE, TOOL_ADD_TRIANGLE, TOOL_ADD_DIAMOND, TOOL_ADD_HEXAGON, TOOL_ADD_OCTAGON, TOOL_ADD_CIRCLE, TOOL_ADD_CAPSULE, MODE_VERTEX, MODE_EDGE, MODE_FACE, MODE_SHAPE, MODE_CURVE, MODE_LAYER, MODE_OUTLINE, CURVE_CYCLE_KIND, TOOL_PAINT, TOOL_GRADIENT, TOOL_PATTERN, TOOL_REFERENCE, TOOL_LINE, MIRROR_SHAPE_LEFT_TO_RIGHT, MIRROR_SHAPE_RIGHT_TO_LEFT, MIRROR_SHAPE_TOP_TO_BOTTOM, MIRROR_SHAPE_BOTTOM_TO_TOP, FLIP_SHAPE_HORIZONTAL, FLIP_SHAPE_VERTICAL, MIRROR_CURVE_LEFT_TO_RIGHT, MIRROR_CURVE_RIGHT_TO_LEFT, MIRROR_CURVE_TOP_TO_BOTTOM, MIRROR_CURVE_BOTTOM_TO_TOP, TOOL_DUP_SCALE:
			return "Tools"
		VIEW_TILING, VIEW_SHOW_VERTICES, VIEW_SHOW_EDGES, VIEW_SHOW_CURVE_HANDLES, VIEW_SHOW_TILE_GRID, VIEW_GRADIENT_ANGLE_SNAP, VIEW_SHOW_DECIMAL_GRID, VIEW_CENTER, VIEW_FIT, VIEW_FRAME_SELECTION, VIEW_ZOOM_IN, VIEW_ZOOM_OUT, VIEW_SHOW_GRID, VIEW_SHOW_SEAMS:
			return "View"
	return "Selection"
