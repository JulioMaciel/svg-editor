class_name CanvasView
extends Control
## The drawing surface: renders the grid, faces, edges, and vertices of the active AssetDocument,
## and translates mouse input into grid-cell events for the active tool (emitted as signals). It
## owns only the VIEW state (pan + zoom); the document and selection are injected. Pure rendering
## + input routing — no editing logic lives here (that's in the tools, which connect to the
## pointer_* signals and read the cursor cell).

signal cursor_moved(cell: Vector2i)        # cell-granular: fires only when the snapped cell changes (status bar)
signal view_changed
signal pointer_pressed(cell: Vector2i, additive: bool)
signal pointer_dragged(cell: Vector2i)
signal pointer_released(cell: Vector2i)
signal pointer_hovered(cell: Vector2i)     # per-motion: fires on every move so proximity hover re-picks continuously
signal secondary_pressed(cell: Vector2i)
signal pointer_scrolled(delta: int)        # wheel while has_shape_preview()/has_dup_scale_preview() is true; delta = +1 up / -1 down
signal middle_clicked(at: Vector2)         # middle button pressed+released with no pan drag; at = global screen pos
signal grid_scale_requested(up: bool)      # Ctrl+Wheel Up/Down; up = true (finer) / false (coarser)
signal decimal_grid_requested(show: bool)  # Alt+Wheel Up/Down; show = true (up) / false (down)

const BASE_CELL_PX := 24.0  # default on-screen px per cell; overridable via set_base_cell_px()
const MIN_ZOOM := 0.001
const MAX_ZOOM := 8.0
const VERTEX_RADIUS := 3.5
const VERTEX_RADIUS_SELECTED := 5.0
const GRADIENT_HANDLE_RADIUS := 6.0  # p0 (circle) / p1 (square) axis handles
const PICK_TOL := 9.0
const GRADIENT_PICK_TOL := 14.0  # bigger than PICK_TOL — gradient handles are otherwise fiddly to land a click on
const MIDDLE_CLICK_MOVE_TOL := 4.0  # px moved during a middle-button press before it counts as a pan drag, not a click
const ALIGN_TOL := 8.0  # screen px within which a dragged vertex's x/y magnet-snaps to a candidate's
const HOVER_EDGE_WIDTH := 6.0  # floor for a hovered edge's on-screen width — markedly thicker than its own stroke width
const HALO_MARGIN_RATIO := 0.4  # selected/hovered halo's extra width as a fraction of the real stroke's own on-screen width
const TILING_GHOST_ALPHA := 0.28  # opacity of the 8 wrapped tile copies in seamless-tiling preview

var _doc: AssetDocument
var _selection: SelectionModel
var _edit_focus_vertices: Dictionary = {}  # vertex id -> true; union of the Layers panel's currently-selected layers/shapes/groups (empty = no restriction, everything in scope)
var _texture_library: TextureLibrary  # marker-color -> recipe lookup; null = no textured faces
var _texture_baker: TextureBaker
var _gradient_baker: GradientBaker
var _base_cell_px := BASE_CELL_PX
var _pan := Vector2(60, 60)
var _zoom := 1.0
var _cursor_cell := Vector2i.ZERO
var _cursor_screen := Vector2.ZERO
var _panning := false
var _dragging := false
var _middle_press_screen := Vector2.ZERO
var _middle_moved := false

# Hover + mode (set by the active tool / shell; drive highlight drawing).
var _hover_kind := Picker.NONE
var _hover_id := -1
var _hover_preview_v: Dictionary[int, bool] = {}
var _hover_preview_e: Dictionary[int, bool] = {}
var _hover_preview_f: Dictionary[int, bool] = {}
var _show_vertices := true
var _show_edge_readonly_tint := false  # AND-gated with _pref_decimal_grid, Edge/Curve mode only -- see set_show_edge_readonly_tint
var _tiling_preview := false  # draw 8 faint wrapped copies of the art around the tile (seam check)

# Tile Grid overlay: bold guide lines at every _tile_grid_scale cells (default off — a view
# preference, not document data; independent of the seamless-tiling preview above).
var _tile_grid_on := false
var _tile_grid_scale := SettingsKeys.DEFAULT_TILE_GRID_SCALE

# Tool-driven overlays (set by the active tool; drawn here).
var _box_active := false
var _box_a := Vector2i.ZERO
var _box_b := Vector2i.ZERO
var _reference_edit := false  # Reference tool active: draw the placement-rect handles

# Insert-point preview: a ghost of the vertex a press would add (Vertex mode hovering an edge).
# Normally an integer grid point; a 0.1-aligned fractional one in decimal-grid mode.
var _insert_preview := false
var _insert_pos := Vector2.ZERO

# Shape preview: a ghost of the square the Add tool would drop at the cursor (corner cells).
var _shape_preview := false
var _shape_corners: Array[Vector2i] = []
var _shape_sampled_pts: PackedVector2Array = PackedVector2Array()

# Fill preview: a ghost of the enclosed loop a click would fill (Face mode over empty enclosed space).
var _fill_preview := false
var _fill_loop: Array[Vector2] = []

# Line preview: the pen tool's in-progress open-polyline chain (placed points + a rubber-band
# segment to the cursor), drawn before the chain is committed.
var _line_preview := false
var _line_cells: Array[Vector2i] = []
var _line_cursor := Vector2i.ZERO

# Crop preview: ReferenceTool's pending crop selection (cell-space sub-rect of the reference's
# current placement), drawn while cropping is in progress.
var _crop_preview := false
var _crop_rect := Rect2()

# Duplicate & Scale preview: the scaled/inset ghost of the selection's connected shape, fed by
# DuplicateScaleTool as the gesture's shrink amount/mode change. Fractional grid-space (generally
# non-integer once scaled), unlike the Add tool's integer-cell shape preview above.
var _dup_scale_preview := false
var _dup_scale_faces: Array[PackedVector2Array] = []
var _dup_scale_edges: Array[PackedVector2Array] = []
var _dup_scale_mode := 0

# Curve handle overlay: the one edge (if any) whose bezier handle(s) are shown/grabbable right
# now — the hovered edge in Edge/Curve mode, or the lone selected edge so handles stay visible
# while the cursor travels off the chord toward the handle itself.
var _handle_edge_id := -1

# Gradient handle overlay: the one face (if any) whose gradient axis handles are shown/grabbable
# right now — set by the Paint tool while hovering/dragging a gradient-filled face.
var _gradient_handle_face_id := -1

# Alignment guide overlay: Figma-style smart snap guides drawn while EditTool drags a vertex/edge/
# face/shape selection (Vertex/Edge/Face/Shape modes only — Curve mode's bend-handle drag never sets
# this). x and y matches are independent: a drag can match only x, only y, both, or neither -- each
# axis also carries its own "outside" flag (the matched candidate belongs to a different shape than
# the one being dragged, vs. the dragged shape's own other vertices), so the vertical and horizontal
# guide lines can render in different colors when their matches come from different kinds of source.
var _align_has_x := false
var _align_x := 0.0
var _align_x_outside := false
var _align_has_y := false
var _align_y := 0.0
var _align_y_outside := false
var _align_highlight: Array[int] = []           # matched candidates that share the dragged shape
var _align_highlight_outside: Array[int] = []   # matched candidates from a different shape

# View Options panel prefs (user display toggles, independent of tool/mode; persisted via Settings
# in editor_shell — CanvasView itself never touches Settings, same convention as _tile_grid_on).
var _pref_grid := true
var _pref_edges := true
var _pref_curve_handles := true
var _pref_vertices := false  # AND-gated with the tool-driven _show_vertices above
# ToolBar toggle (Alt+Wheel Up/Down or the Decimal button), not a View Options panel pref, but same
# persisted-in-editor_shell idiom as the four above.
var _pref_decimal_grid := false


func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # so a textured face's UVs (which can run past 1.0) tile


## Wires a TextureLibrary + TextureBaker so a painted face whose fill matches a registered marker
## color renders the recipe's baked procedural pattern instead of a flat fill — see CLAUDE.md
## "Texturized colors". Redraws once a background bake lands (TextureBaker.baked).
func set_texture_resolver(library: TextureLibrary, baker: TextureBaker) -> void:
	if _texture_baker != null and _texture_baker.baked.is_connected(_on_texture_baked):
		_texture_baker.baked.disconnect(_on_texture_baked)
	_texture_library = library
	_texture_baker = baker
	if _texture_baker != null:
		_texture_baker.baked.connect(_on_texture_baked)
	queue_redraw()


func _on_texture_baked(_recipe_id: int) -> void:
	queue_redraw()


## Wires a GradientBaker so a gradient-filled face renders its native GradientTexture2D pattern.
## Redraws once a texture's Image lands (GradientBaker.changed).
func set_gradient_baker(baker: GradientBaker) -> void:
	if _gradient_baker != null and _gradient_baker.changed.is_connected(_on_gradient_baked):
		_gradient_baker.changed.disconnect(_on_gradient_baked)
	_gradient_baker = baker
	if _gradient_baker != null:
		_gradient_baker.changed.connect(_on_gradient_baked)
	queue_redraw()


func _on_gradient_baked() -> void:
	queue_redraw()


func set_document(doc: AssetDocument) -> void:
	if _doc != null and _doc.changed.is_connected(queue_redraw):
		_doc.changed.disconnect(queue_redraw)
	_doc = doc
	if _doc != null:
		_doc.changed.connect(queue_redraw)
	queue_redraw()


func set_selection(sel: SelectionModel) -> void:
	if _selection != null and _selection.changed.is_connected(queue_redraw):
		_selection.changed.disconnect(queue_redraw)
	_selection = sel
	if _selection != null:
		_selection.changed.connect(queue_redraw)
	queue_redraw()


## The Layers panel's current selection, resolved into every vertex touched by every selected
## layer/shape/group, unioned together (`editor_shell._on_panel_selection_changed` recomputes and
## calls this on every LayersPanel.panel_selection_changed) -- vertex handles (and, via
## `is_in_edit_scope`, edit interaction) are scoped to this set; empty means nothing is selected in
## the panel, so there's no restriction at all (see `_vertex_in_edit_scope`).
func set_edit_focus(vertex_ids: Array[int]) -> void:
	_edit_focus_vertices.clear()
	for vid in vertex_ids:
		_edit_focus_vertices[vid] = true
	queue_redraw()


func clear_edit_focus() -> void:
	if _edit_focus_vertices.is_empty():
		return
	_edit_focus_vertices.clear()
	queue_redraw()


## Keeps a freshly-minted vertex (e.g. Vertex/Edge mode's edge-split insert) inside the active edit
## focus -- `_edit_focus_vertices` is a snapshot resolved before the insert, so it wouldn't otherwise
## know the new id belongs to the same focused shape. No-op when focus is empty (unrestricted --
## adding one id there would wrongly narrow scope down to just it).
func add_edit_focus_vertex(vid: int) -> void:
	if _edit_focus_vertices.is_empty():
		return
	_edit_focus_vertices[vid] = true
	queue_redraw()


func get_zoom() -> float:
	return _zoom


## Sets zoom directly, with no screen-anchor pivot (pan is left exactly as-is) — unlike
## `zoom_at`'s mouse-wheel pivot-and-reflow. Used when a bounded (tile_period>0) canvas's grid
## itself is resized: the document's content was already rescaled by the same ratio, so keeping pan
## unchanged and just compensating zoom preserves the on-screen appearance/panel size exactly.
func set_zoom(z: float) -> void:
	_zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)
	queue_redraw()
	view_changed.emit()


## Centers the grid within `host_size` — pan was a fixed Vector2(60, 60) before, leaving a dead gap
## on any side where the host wasn't exactly grid-sized. Public (not just called from
## fit_to_available below) since the shell also needs it after a non-geometric change (a new
## tile_period/px-per-cell setting), where this control's own size hasn't changed so
## NOTIFICATION_RESIZED never fires. No-ops for a freeform (infinite) doc — there's no "whole grid"
## to center. Equivalent to (but kept separate from) center_on_content below: ExportBounds.compute
## returns exactly [0,tile_period]^2 for a bounded doc, the same square this centers on directly.
func center_pan(host_size: Vector2) -> void:
	if _doc == null or _doc.is_freeform():
		return
	var grid_px := float(_doc.tile_period) * _base_cell_px * _zoom
	_pan = (host_size - Vector2(grid_px, grid_px)) * 0.5
	queue_redraw()


func _pan_to_bounds_center(host_size: Vector2, bounds: Rect2) -> void:
	var center_cell := bounds.position + bounds.size * 0.5
	var unit := _base_cell_px * _zoom
	_pan = host_size * 0.5 - center_cell * unit


## Recenters pan only (current zoom untouched) on the doc's content bounding box
## (ExportBounds.compute) — the manual "Center View" toolbar action. Works uniformly for bounded and
## freeform docs: ExportBounds returns the exact [0,tile_period]^2 square for a bounded doc, matching
## center_pan's own result there.
func center_on_content(host_size: Vector2) -> void:
	if _doc == null:
		return
	_pan_to_bounds_center(host_size, Rect2(ExportBounds.compute(_doc)))
	queue_redraw()


## Fits zoom to `host_size` (the square-est the grid can be: the smaller of width/height) and
## centers pan within it — the combined "make the grid fill whatever space is available" step,
## also used standalone by _notification below. No-ops for a freeform (infinite) doc: there's no
## "whole extent" to refit, so a window resize must never yank a freeform doc's pan/zoom around
## (see frame_default_view for that doc's one-time initial framing instead).
func fit_to_available(host_size: Vector2) -> void:
	if _doc == null or _doc.is_freeform() or _base_cell_px <= 0.0:
		return
	var available := minf(host_size.x, host_size.y)
	if available <= 0.0:
		return
	set_zoom(available / float(_doc.tile_period * _base_cell_px))
	center_pan(host_size)


## Nominal on-screen span (world cells) a freeform doc's initial view frames when it has no real
## geometry yet (a fresh blank doc) — ExportBounds' own EMPTY_FALLBACK_CELLS is just a deterministic
## 1x1 placeholder, not a usable framing size. Real content always frames to its own actual extent
## instead (see frame_default_view below), so this is purely the blank-doc starting point.
const DEFAULT_INFINITE_VIEW_CELLS := 32

## Establishes the initial pan/zoom for a just-adopted document — the one-time counterpart to
## fit_to_available's continuous resize self-heal. A bounded (tile_period>0) doc fits its exact
## extent exactly as before; a freeform doc has no fixed "whole extent", so this instead fits zoom to
## the doc's actual content bounding box (ExportBounds.compute — already padded for stroke width/
## slack, same region the manual center_on_content button centers on), UNIONED with a visible
## reference image's own placement rect if one is set: the reference is deliberately excluded from
## ExportBounds (it's a tracing guide, never exported — see ReferenceImage), but it's still real
## on-screen content the initial framing must cover, and it's often bigger than the vector art traced
## from it so far. So a large asset (or a reference bigger than the art) opens zoomed out to fit and
## a small one opens zoomed in, rather than every freeform doc opening at the same fixed nominal zoom
## regardless of its real size. A proper "contain" fit: each axis' own required zoom is computed
## independently (content width against host width, content height against host height) and the
## tighter of the two wins — pairing content's largest dimension against host's smallest (as an
## earlier version of this did) only happens to work for square content; for non-square content
## (e.g. a 70x87-cell asset) it mismatches axes and under/over-fits one side. Call once per doc-adopt
## (_refresh_for_document), never from a resize handler — resizing must never jump a freeform doc's
## pan/zoom around.
func frame_default_view(host_size: Vector2) -> void:
	if _doc == null or _base_cell_px <= 0.0:
		return
	if not _doc.is_freeform():
		fit_to_available(host_size)
		return
	if host_size.x <= 0.0 or host_size.y <= 0.0:
		return
	var bounds := Rect2(ExportBounds.compute(_doc))
	var has_content := not _doc.vertices.ids().is_empty()
	var has_reference := _doc.reference.visible and not _doc.reference.is_empty()
	if has_reference:
		bounds = bounds.merge(_doc.reference.rect) if has_content else _doc.reference.rect
	var extent := Vector2(DEFAULT_INFINITE_VIEW_CELLS, DEFAULT_INFINITE_VIEW_CELLS)
	if has_content or has_reference:
		extent = bounds.size
	var zoom_x := host_size.x / (extent.x * _base_cell_px)
	var zoom_y := host_size.y / (extent.y * _base_cell_px)
	set_zoom(minf(zoom_x, zoom_y))
	_pan_to_bounds_center(host_size, bounds)
	queue_redraw()


## Self-heals zoom/pan whenever this control's OWN rect changes size — not wired through the
## host's `resized` signal, which was racy: a parent/sibling layout pass (a DockSection resolving
## its persisted expand/collapse state, a multi-step OS window resize) could fire that signal
## before this control's own anchor-propagated resize had actually landed, so `size` read there
## was sometimes still the stale pre-resize value, badly desyncing pan from the zoom just computed
## off the host's already-current size — reported as the grid rendering blank, or parked in a far
## corner. NOTIFICATION_RESIZED has no such race: it fires on THIS control exactly when ITS OWN
## `size` has already been updated, so reading `size` here is always authoritative.
func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		fit_to_available(size)


func cursor_cell() -> Vector2i:
	return _cursor_cell


## The cursor position in continuous grid-space (cells, fractional) — used by bucket-fill so the
## fill point is the real click location, not the snapped cell (which can land on an edge/corner).
func cursor_world() -> Vector2:
	return _screen_to_world(_cursor_screen)


## Test seam: the world-space (grid cells, fractional) point under an arbitrary screen position.
func view_screen_to_world(screen: Vector2) -> Vector2:
	return _screen_to_world(screen)


## PICK_TOL (screen px) converted to fractional grid cells at the current zoom — used by tools
## that hit-test in cell-space (e.g. ReferenceTool's corner-handle grab).
func world_pick_tol() -> float:
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return 0.0
	return PICK_TOL / unit


## ALIGN_TOL (screen px) converted to fractional grid cells at the current zoom — the on/off
## threshold for EditTool's smart-align magnet snap and its "which candidates lie on the matched
## guide" highlight query alike.
func world_align_tol() -> float:
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return 0.0
	return ALIGN_TOL / unit


## Hit-tests the entity under the last cursor position (vertex > edge > face). Tools call this on
## a click. Returns {"kind": SelectionModel.Kind, "id": int} or kind == Picker.NONE.
func pick_at_cursor() -> Dictionary:
	if _doc == null:
		return {"kind": Picker.NONE, "id": -1}
	return Picker.pick(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, PICK_TOL)


## Disambiguation fallback for pick_at_cursor() returning NONE -- see Picker.pick_sole_shape.
func pick_at_cursor_sole_shape() -> Dictionary:
	if _doc == null:
		return {"kind": Picker.NONE, "id": -1}
	return Picker.pick_sole_shape(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, PICK_TOL)


## Mode-aware variant (mode = EditTool.Mode / Picker.MODE_*). Tools call this so picking matches
## the active edit mode (e.g. Vertex mode targets vertices then edges-for-insert, ignoring faces).
func pick_at_cursor_mode(mode: int) -> Dictionary:
	if _doc == null:
		return {"kind": Picker.NONE, "id": -1}
	return Picker.pick_for_mode(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, PICK_TOL, mode)


## Same as pick_at_cursor_mode, but restricted to candidates already inside the current edit scope
## (is_in_edit_scope) -- so the Layers panel's focused shape wins picking priority over out-of-scope
## geometry that's geometrically closer or visually on top of it (e.g. a focused shape's vertex
## sitting inside another shape's face). Returns NONE, not a fallback, whenever there's no active
## focus/selection to prioritize (nothing would be filtered anyway) or nothing in-scope is within
## tolerance -- EditTool._pick() falls back to the unrestricted pick_at_cursor_mode in that case.
func pick_at_cursor_mode_scoped(mode: int) -> Dictionary:
	if _doc == null:
		return {"kind": Picker.NONE, "id": -1}
	if _edit_focus_vertices.is_empty() and (_selection == null or _selection.is_empty()):
		return {"kind": Picker.NONE, "id": -1}
	return Picker.pick_for_mode(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, PICK_TOL, mode,
		func(kind: int, id: int) -> bool: return is_in_edit_scope(kind, id))


## Hit-tests the last cursor position against the bezier handle(s) of `scope_edge_ids` only.
## Returns `{"edge_id": int, "handle_idx": int}` (edge_id == -1 if none in range).
func pick_curve_handle_at_cursor(scope_edge_ids: Array[int]) -> Dictionary:
	if _doc == null:
		return {"edge_id": -1, "handle_idx": -1}
	return Picker.nearest_curve_handle(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, PICK_TOL, scope_edge_ids)


## Hit-tests the last cursor position against `face_id`'s gradient axis handle(s) only.
## Returns `{"handle_idx": int}` (-1 if none in range).
func pick_gradient_handle_at_cursor(face_id: int) -> Dictionary:
	if _doc == null:
		return {"handle_idx": -1}
	return Picker.nearest_gradient_handle(_doc, _cursor_screen, _pan, _zoom, _base_cell_px, GRADIENT_PICK_TOL, face_id)


## Test seam: position the cursor (screen px) so pick_at_cursor* can be driven headlessly.
func set_cursor_for_test(screen: Vector2) -> void:
	_cursor_screen = screen


## Maps a grid cell to a screen position under the current view (used by tests + tools).
func view_cell_to_screen(cell: Vector2i) -> Vector2:
	return _cell_screen(cell)


## Test seam: the screen-space boundary points `_draw_faces` would use for `f` right now (straight
## corners, or curve-sampled per `_doc.curved_faces`).
func view_face_points(f: FaceData) -> PackedVector2Array:
	return _face_points(f)


# --- Tool overlay setters ---------------------------------------------------
## The entity to highlight under the cursor (kind = SelectionModel.Kind or Picker.NONE).
func set_hover(kind: int, id: int) -> void:
	if kind == _hover_kind and id == _hover_id:
		return
	_hover_kind = kind
	_hover_id = id
	queue_redraw()


func clear_hover() -> void:
	set_hover(Picker.NONE, -1)
	clear_insert_preview()
	clear_fill_preview()


## Highlights a whole connected_component-shaped {"vertices","edges","faces"} group with the same
## per-element hover styling `_hover_kind`/`_hover_id` already draws for a single hovered element —
## used by the Layers panel's shape rows to preview a shape on canvas without changing selection.
func set_hover_preview(comp: Dictionary) -> void:
	_hover_preview_v.clear()
	_hover_preview_e.clear()
	_hover_preview_f.clear()
	for v in comp.get("vertices", []):
		_hover_preview_v[int(v)] = true
	for e in comp.get("edges", []):
		_hover_preview_e[int(e)] = true
	for f in comp.get("faces", []):
		_hover_preview_f[int(f)] = true
	queue_redraw()


func clear_hover_preview() -> void:
	if _hover_preview_v.is_empty() and _hover_preview_e.is_empty() and _hover_preview_f.is_empty():
		return
	_hover_preview_v.clear()
	_hover_preview_e.clear()
	_hover_preview_f.clear()
	queue_redraw()


## Ghost marker at `pos` previewing the vertex a press would insert (Vertex mode over an edge) --
## an integer grid point normally, or a 0.1-aligned fractional one in decimal-grid mode.
func set_insert_preview(pos: Vector2) -> void:
	if _insert_preview and pos == _insert_pos:
		return
	_insert_preview = true
	_insert_pos = pos
	queue_redraw()


func clear_insert_preview() -> void:
	if not _insert_preview:
		return
	_insert_preview = false
	queue_redraw()


## Test seams for the insert-point preview.
func has_insert_preview() -> bool:
	return _insert_preview


func insert_preview_pos() -> Vector2:
	return _insert_pos


## Ghost of the shape the Add tool would create (corner cells); the tool feeds these as the cursor
## moves so placement is previewed before the click. `sampled_pts`, if non-empty, is a closed
## fractional grid-space polyline (e.g. Circle's sampled bezier arcs, ShapeTypes.circle_preview_points)
## drawn instead of the straight `corners` polygon -- corner dots still mark `corners` either way, so
## a curved shape's real future vertices stay visible even while its outline previews round.
func set_shape_preview(corners: Array[Vector2i], sampled_pts: PackedVector2Array = PackedVector2Array()) -> void:
	if _shape_preview and corners == _shape_corners and sampled_pts == _shape_sampled_pts:
		return
	_shape_preview = true
	_shape_corners = corners
	_shape_sampled_pts = sampled_pts
	queue_redraw()


func clear_shape_preview() -> void:
	if not _shape_preview:
		return
	_shape_preview = false
	_shape_corners = []
	_shape_sampled_pts = PackedVector2Array()
	queue_redraw()


## Test seam for the add-square preview.
func has_shape_preview() -> bool:
	return _shape_preview


## Ghost of DuplicateScaleTool's scaled/inset duplicate — fractional grid-space polygons (one per
## target face loop) and polylines (one per target edge not already drawn as part of a face outline)
## — see TopologyOps.preview_scaled_geometry. `mode` (TopologyOps.ScaleMode) picks the outline color
## so Uniform vs. Inset is visible without extra UI.
func set_dup_scale_preview(faces: Array[PackedVector2Array], edges: Array[PackedVector2Array], mode: int) -> void:
	_dup_scale_preview = true
	_dup_scale_faces = faces
	_dup_scale_edges = edges
	_dup_scale_mode = mode
	queue_redraw()


func clear_dup_scale_preview() -> void:
	if not _dup_scale_preview:
		return
	_dup_scale_preview = false
	_dup_scale_faces = []
	_dup_scale_edges = []
	queue_redraw()


## Test seam for the Duplicate & Scale preview — also gates wheel routing (see _handle_button),
## same convention as has_shape_preview().
func has_dup_scale_preview() -> bool:
	return _dup_scale_preview


## Ghost fill of the enclosed loop a click would fill (Face mode hovering empty enclosed space); the
## tool feeds the loop's corner cells as the cursor moves so the fill region is previewed.
func set_fill_preview(loop: Array[Vector2]) -> void:
	if _fill_preview and loop == _fill_loop:
		return
	_fill_preview = true
	_fill_loop = loop
	queue_redraw()


func clear_fill_preview() -> void:
	if not _fill_preview:
		return
	_fill_preview = false
	_fill_loop = []
	queue_redraw()


## Test seam for the fill preview.
func has_fill_preview() -> bool:
	return _fill_preview


## The pen tool's in-progress chain: `cells` are the points placed so far, `cursor` is the current
## hover cell (drawn as a rubber-band segment from the last placed point).
func set_line_preview(cells: Array[Vector2i], cursor: Vector2i) -> void:
	_line_preview = true
	_line_cells = cells
	_line_cursor = cursor
	queue_redraw()


func clear_line_preview() -> void:
	if not _line_preview:
		return
	_line_preview = false
	_line_cells = []
	queue_redraw()


## Test seam for the pen-tool line preview.
func has_line_preview() -> bool:
	return _line_preview


## ReferenceTool's crop-selection overlay (cell-space sub-rect of the reference's current
## placement): dims the rest of the image and outlines the portion that would be kept.
func set_crop_preview(rect: Rect2) -> void:
	_crop_preview = true
	_crop_rect = rect
	queue_redraw()


func clear_crop_preview() -> void:
	if not _crop_preview:
		return
	_crop_preview = false
	queue_redraw()


## Test seam for the reference-image crop preview.
func has_crop_preview() -> bool:
	return _crop_preview


## The one edge whose bezier handle(s) should be drawn/grabbable right now (-1 for none). Set by
## the active tool on hover/selection change in Edge/Curve mode.
func set_curve_handles(edge_id: int) -> void:
	if edge_id == _handle_edge_id:
		return
	_handle_edge_id = edge_id
	queue_redraw()


func clear_curve_handles() -> void:
	set_curve_handles(-1)


## Test seam: which edge (if any) currently has its handle(s) shown.
func curve_handle_edge_id() -> int:
	return _handle_edge_id


## The one face whose gradient axis handles should be drawn/grabbable right now (-1 for none).
## Set by the Paint tool on hover while its gradient brush is active.
func set_gradient_handles(face_id: int) -> void:
	if face_id == _gradient_handle_face_id:
		return
	_gradient_handle_face_id = face_id
	queue_redraw()


func clear_gradient_handles() -> void:
	set_gradient_handles(-1)


## Test seam: which face (if any) currently has its gradient handles shown.
func gradient_handle_face_id() -> int:
	return _gradient_handle_face_id


## Figma-style smart-align guide overlay — EditTool feeds this every drag frame with the best x/y
## snap match (if any) against its candidate scope, an "outside" flag per axis (the matched
## candidate belongs to a different shape than the one being dragged, vs. the dragged shape's own
## other vertices — lets the vertical/horizontal guide render in different colors independently),
## and every candidate vertex id that lies on the matched line(s) (not just the nearest — several
## can share an x/y), split the same same-shape/outside way.
func set_alignment_guides(has_x: bool, x: float, x_outside: bool, has_y: bool, y: float, y_outside: bool,
		highlighted: Array[int], highlighted_outside: Array[int]) -> void:
	if has_x == _align_has_x and is_equal_approx(x, _align_x) and x_outside == _align_x_outside \
			and has_y == _align_has_y and is_equal_approx(y, _align_y) and y_outside == _align_y_outside \
			and highlighted == _align_highlight and highlighted_outside == _align_highlight_outside:
		return
	_align_has_x = has_x
	_align_x = x
	_align_x_outside = x_outside
	_align_has_y = has_y
	_align_y = y
	_align_y_outside = y_outside
	_align_highlight = highlighted
	_align_highlight_outside = highlighted_outside
	queue_redraw()


func clear_alignment_guides() -> void:
	if not _align_has_x and not _align_has_y and _align_highlight.is_empty() and _align_highlight_outside.is_empty():
		return
	_align_has_x = false
	_align_has_y = false
	_align_highlight = []
	_align_highlight_outside = []
	queue_redraw()


## Test seams for the alignment-guide overlay.
func has_alignment_guide_x() -> bool:
	return _align_has_x


func alignment_guide_x() -> float:
	return _align_x


func alignment_guide_x_outside() -> bool:
	return _align_x_outside


func has_alignment_guide_y() -> bool:
	return _align_has_y


func alignment_guide_y() -> float:
	return _align_y


func alignment_guide_y_outside() -> bool:
	return _align_y_outside


func alignment_highlight_vertices() -> Array[int]:
	return _align_highlight


func alignment_highlight_outside_vertices() -> Array[int]:
	return _align_highlight_outside


## Whether vertex handles are drawn (hidden in Face mode to reduce clutter).
func set_show_vertices(show_handles: bool) -> void:
	if show_handles == _show_vertices:
		return
	_show_vertices = show_handles
	queue_redraw()


## Whether an off-grid edge's stroke is swapped for the muted read-only tint -- Edge/Curve mode
## only (the modes where the drag lock is actually relevant), same "editing affordance, not part of
## the art" gating vertices already get from set_show_vertices. Outside those modes an off-grid edge
## just renders its real stroke like any other edge, even if it's technically drag-locked.
func set_show_edge_readonly_tint(show: bool) -> void:
	if show == _show_edge_readonly_tint:
		return
	_show_edge_readonly_tint = show
	queue_redraw()


## View Options panel prefs — user display toggles, independent of the active tool/mode.
func set_pref_grid(on: bool) -> void:
	if on == _pref_grid:
		return
	_pref_grid = on
	queue_redraw()


func is_pref_grid() -> bool:
	return _pref_grid


func set_pref_edges(on: bool) -> void:
	if on == _pref_edges:
		return
	_pref_edges = on
	queue_redraw()


func is_pref_edges() -> bool:
	return _pref_edges


func set_pref_curve_handles(on: bool) -> void:
	if on == _pref_curve_handles:
		return
	_pref_curve_handles = on
	queue_redraw()


func is_pref_curve_handles() -> bool:
	return _pref_curve_handles


func set_pref_vertices(on: bool) -> void:
	if on == _pref_vertices:
		return
	_pref_vertices = on
	queue_redraw()


func is_pref_vertices() -> bool:
	return _pref_vertices


## ToolBar Decimal button / Alt+Wheel — the 0.1-cell dotted sub-grid overlay.
func set_pref_decimal_grid(on: bool) -> void:
	if on == _pref_decimal_grid:
		return
	_pref_decimal_grid = on
	queue_redraw()


func is_pref_decimal_grid() -> bool:
	return _pref_decimal_grid


## Combines the tool-driven auto-show (_show_vertices) with the user's manual View Options
## override (AND-gate: the pref can only suppress, never force vertices on outside Vertex mode).
func vertices_visible() -> bool:
	return _show_vertices and _pref_vertices


## Edge strokes are the outline of the final asset (not a pure editing affordance like vertex
## handles) — always drawn regardless of tool/mode, gated only by the user's manual View Options
## "Edges" pref. Reverses the old tool-driven Edge/Curve-mode-only gate, which hid an applied
## outline style's actual stroke in every other mode (Face/Shape mode included) — see CLAUDE.md.
func edges_visible() -> bool:
	return _pref_edges


## Seamless-tiling preview: draws 8 faint copies of the art wrapped around the tile (offset by the
## canvas size in each direction) so you can check the seams. View-only state, persists across docs.
func set_tiling_preview(on: bool) -> void:
	if on == _tiling_preview:
		return
	_tiling_preview = on
	queue_redraw()


func toggle_tiling_preview() -> bool:
	set_tiling_preview(not _tiling_preview)
	return _tiling_preview


func is_tiling_preview() -> bool:
	return _tiling_preview


## Tile Grid overlay: bold guide lines at every `tile_cells`-cell interval across the whole
## canvas, so art drawn bigger than one in-game tile shows exactly where it spills past the
## boundary. View-only state, off by default, persists across docs (mirrors set_tiling_preview).
func set_tile_grid(on: bool, tile_cells: int) -> void:
	if on == _tile_grid_on and tile_cells == _tile_grid_scale:
		return
	_tile_grid_on = on
	_tile_grid_scale = tile_cells
	queue_redraw()


func is_tile_grid() -> bool:
	return _tile_grid_on


func tile_grid_scale() -> int:
	return _tile_grid_scale


func set_select_box(a: Vector2i, b: Vector2i) -> void:
	_box_active = true
	_box_a = a
	_box_b = b
	queue_redraw()


func clear_select_box() -> void:
	_box_active = false
	queue_redraw()


## Whether the reference-image placement handles are drawn (Reference tool active).
func set_reference_edit(on: bool) -> void:
	if on == _reference_edit:
		return
	_reference_edit = on
	queue_redraw()


func is_reference_edit() -> bool:
	return _reference_edit


# --- Input ------------------------------------------------------------------
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_handle_button(event)
	elif event is InputEventMouseMotion:
		_handle_motion(event)


func _handle_button(mb: InputEventMouseButton) -> void:
	_cursor_screen = mb.position
	if mb.button_index == MOUSE_BUTTON_MIDDLE:
		if mb.pressed:
			_panning = true
			_middle_press_screen = mb.position
			_middle_moved = false
		else:
			_panning = false
			if not _middle_moved:
				middle_clicked.emit(get_global_mouse_position())
		accept_event()
		return
	if mb.ctrl_pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		grid_scale_requested.emit(true)
		accept_event()
		return
	if mb.ctrl_pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		grid_scale_requested.emit(false)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		if has_shape_preview() or has_dup_scale_preview():
			pointer_scrolled.emit(1)  # Alt+scroll fine-step is polled inside the tool itself
		elif mb.alt_pressed:
			decimal_grid_requested.emit(true)
		else:
			zoom_at(mb.position, 1.1)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		if has_shape_preview() or has_dup_scale_preview():
			pointer_scrolled.emit(-1)  # Alt+scroll fine-step is polled inside the tool itself
		elif mb.alt_pressed:
			decimal_grid_requested.emit(false)
		else:
			zoom_at(mb.position, 1.0 / 1.1)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		secondary_pressed.emit(_cell_at(mb.position))
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(mb.position)
		if mb.pressed:
			_dragging = true
			pointer_pressed.emit(cell, mb.shift_pressed)
		else:
			_dragging = false
			pointer_released.emit(cell)
		accept_event()


func _handle_motion(mm: InputEventMouseMotion) -> void:
	_cursor_screen = mm.position
	if _panning:
		_pan += mm.relative
		if mm.position.distance_to(_middle_press_screen) > MIDDLE_CLICK_MOVE_TOL:
			_middle_moved = true
		queue_redraw()
		view_changed.emit()
		return
	var cell := _cell_at(mm.position)
	if cell != _cursor_cell:
		_cursor_cell = cell
		cursor_moved.emit(cell)
		queue_redraw()
	if _dragging:
		pointer_dragged.emit(cell)
	else:
		# Re-pick on every motion (not just cell changes) — the pick tolerance is finer than a cell,
		# so proximity hover must track sub-cell movement or it misses edges within the current cell.
		pointer_hovered.emit(cell)


func _cell_at(screen: Vector2) -> Vector2i:
	return GridSnapper.screen_to_cell(screen, _pan, _zoom, _base_cell_px)


func _cell_screen(cell: Vector2i) -> Vector2:
	return GridSnapper.cell_to_screen(cell, _pan, _zoom, _base_cell_px)


## Screen position of a fractional grid-space point (e.g. a sampled curve point or a bezier
## control handle, which can sit off-grid) — the `_cell_screen` of `world_to_screen`.
func _world_screen(world: Vector2) -> Vector2:
	return GridSnapper.world_to_screen(world, _pan, _zoom, _base_cell_px)


## Inverse of `_world_screen`/`_cell_screen`: the fractional grid-space point under a screen
## position, given the current pan/zoom.
func _screen_to_world(screen: Vector2) -> Vector2:
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return Vector2.ZERO
	return (screen - _pan) / unit


## The world-space (grid cells) rect currently visible in this control — used by the freeform
## (infinite-canvas) draw branches to know how far to extend grid/tile-grid lines, since there's no
## fixed extent to bound them to.
func _visible_world_rect() -> Rect2:
	var top_left := _screen_to_world(Vector2.ZERO)
	var bottom_right := _screen_to_world(size)
	return Rect2(top_left, bottom_right - top_left)


## Test seam: the world-space rect currently visible (see _visible_world_rect).
func view_visible_world_rect() -> Rect2:
	return _visible_world_rect()


## Sets the on-screen pixels-per-cell at zoom 1.0 (Settings-driven; default BASE_CELL_PX).
func set_base_cell_px(px: float) -> void:
	_base_cell_px = px
	queue_redraw()


## Zooms toward `screen`, keeping the world point under it fixed. Public so it's unit-testable.
func zoom_at(screen: Vector2, factor: float) -> void:
	var unit := _base_cell_px * _zoom
	var world := Vector2.ZERO
	if unit > 0.0:
		world = (screen - _pan) / unit
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_pan = screen - world * (_base_cell_px * _zoom)
	queue_redraw()
	view_changed.emit()


# --- Rendering --------------------------------------------------------------
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_CANVAS_BG, true)
	if _doc == null:
		return
	_draw_grid()
	_draw_decimal_grid()
	_draw_reference_image()
	_draw_tiling_ghosts()
	_draw_faces_and_edges()
	_draw_vertices()
	_draw_curve_handles()
	_draw_gradient_handles()
	_draw_insert_preview()
	_draw_shape_preview()
	_draw_fill_preview()
	_draw_line_preview()
	_draw_dup_scale_preview()
	_draw_select_box()
	_draw_tile_grid()
	_draw_reference_handles()
	_draw_crop_preview()
	_draw_alignment_guides()


func _draw_grid() -> void:
	if not _pref_grid:
		return
	var unit := _base_cell_px * _zoom
	if _doc.tile_period > 0:
		var n := _doc.tile_period
		var extent := n * unit
		for i in range(n + 1):
			var color := ThemeProvider.COLOR_GRID
			if i == 0 or i == n:
				color = ThemeProvider.COLOR_GRID_AXIS
			elif i % 8 == 0:
				color = ThemeProvider.COLOR_GRID_MAJOR
			var x := _pan.x + i * unit
			var y := _pan.y + i * unit
			draw_line(Vector2(x, _pan.y), Vector2(x, _pan.y + extent), color, 1.0)
			draw_line(Vector2(_pan.x, y), Vector2(_pan.x + extent, y), color, 1.0)
		return
	# Freeform (infinite) canvas: no fixed extent to bound the grid to — draw only across whatever
	# world-space rect is currently visible, full-width/height across this control.
	var rect := _visible_world_rect()
	var x0 := floori(rect.position.x)
	var x1 := ceili(rect.position.x + rect.size.x)
	var y0 := floori(rect.position.y)
	var y1 := ceili(rect.position.y + rect.size.y)
	for i in range(x0, x1 + 1):
		var color_v := ThemeProvider.COLOR_GRID
		if i == 0:
			color_v = ThemeProvider.COLOR_GRID_AXIS
		elif i % 8 == 0:
			color_v = ThemeProvider.COLOR_GRID_MAJOR
		var x := _pan.x + i * unit
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), color_v, 1.0)
	for j in range(y0, y1 + 1):
		var color_h := ThemeProvider.COLOR_GRID
		if j == 0:
			color_h = ThemeProvider.COLOR_GRID_AXIS
		elif j % 8 == 0:
			color_h = ThemeProvider.COLOR_GRID_MAJOR
		var y := _pan.y + j * unit
		draw_line(Vector2(0.0, y), Vector2(size.x, y), color_h, 1.0)


## 0.1-cell dotted sub-grid, drawn between the real integer grid lines (never on top of them — k
## runs 1..9, skipping the 0/10 offsets _draw_grid already covers). Mirrors _draw_grid's own two
## branches (bounded tile_period vs. freeform bounded by _visible_world_rect()).
func _draw_decimal_grid() -> void:
	if not _pref_decimal_grid:
		return
	var unit := _base_cell_px * _zoom
	var sub := unit * 0.1
	if _doc.tile_period > 0:
		var n := _doc.tile_period
		var extent := n * unit
		for i in range(n):
			for k in range(1, 10):
				var x := _pan.x + i * unit + k * sub
				draw_dashed_line(Vector2(x, _pan.y), Vector2(x, _pan.y + extent), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
				var y := _pan.y + i * unit + k * sub
				draw_dashed_line(Vector2(_pan.x, y), Vector2(_pan.x + extent, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
		return
	var rect := _visible_world_rect()
	var x0 := floori(rect.position.x)
	var x1 := ceili(rect.position.x + rect.size.x)
	var y0 := floori(rect.position.y)
	var y1 := ceili(rect.position.y + rect.size.y)
	for i in range(x0, x1):
		for k in range(1, 10):
			var x := _pan.x + i * unit + k * sub
			draw_dashed_line(Vector2(x, 0.0), Vector2(x, size.y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
	for j in range(y0, y1):
		for k in range(1, 10):
			var y := _pan.y + j * unit + k * sub
			draw_dashed_line(Vector2(0.0, y), Vector2(size.x, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)


## The pasted tracing-aid image, scaled/positioned by its fractional-cell rect. Sits above the grid,
## below all art (faces/edges/vertices) and the tiling-ghost preview.
func _draw_reference_image() -> void:
	var ref := _doc.reference
	if ref.is_empty() or not ref.visible or ref.texture == null:
		return
	var unit := _base_cell_px * _zoom
	var top_left := _pan + ref.rect.position * unit
	var screen_size := ref.rect.size * unit
	draw_texture_rect(ref.texture, Rect2(top_left, screen_size), false, Color(1.0, 1.0, 1.0, ref.opacity))


## The reference image's placement outline + 4 corner-scale handles — shown only while the
## Reference tool is active.
func _draw_reference_handles() -> void:
	if not _reference_edit:
		return
	var ref := _doc.reference
	if ref.is_empty():
		return
	var unit := _base_cell_px * _zoom
	var top_left := _pan + ref.rect.position * unit
	var screen_size := ref.rect.size * unit
	var r := Rect2(top_left, screen_size)
	draw_rect(r, ThemeProvider.COLOR_VERTEX_HOVER, false, 1.5)
	var corners: Array[Vector2] = [r.position, r.position + Vector2(r.size.x, 0.0),
		r.position + r.size, r.position + Vector2(0.0, r.size.y)]
	for corner in corners:
		draw_rect(Rect2(corner - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), ThemeProvider.COLOR_VERTEX_HOVER, true)


## ReferenceTool's pending crop selection: dims the whole placement, then redraws just the selected
## sub-region of the texture (via its UV) at full opacity inside an outlined rect, so it reads as a
## live "here's what would remain" preview.
func _draw_crop_preview() -> void:
	if not _crop_preview:
		return
	var ref := _doc.reference
	if ref.is_empty() or ref.texture == null:
		return
	var unit := _base_cell_px * _zoom
	var full_r := Rect2(_pan + ref.rect.position * unit, ref.rect.size * unit)
	draw_rect(full_r, Color(0.0, 0.0, 0.0, 0.55), true)
	var crop_r := Rect2(_pan + _crop_rect.position * unit, _crop_rect.size * unit)
	if ref.rect.size.x > 0.0 and ref.rect.size.y > 0.0:
		var frac_pos := (_crop_rect.position - ref.rect.position) / ref.rect.size
		var frac_size := _crop_rect.size / ref.rect.size
		var tex_size := Vector2(ref.texture.get_size())
		var src := Rect2(frac_pos * tex_size, frac_size * tex_size)
		draw_texture_rect_region(ref.texture, crop_r, src, Color(1.0, 1.0, 1.0, ref.opacity))
	draw_rect(crop_r, ThemeProvider.COLOR_VERTEX_HOVER, false, 2.0)


## The 8 wrapped tile copies (faint), drawn behind the real art so the tile-edge seams are visible.
func _draw_tiling_ghosts() -> void:
	if not _tiling_preview or _doc.is_freeform():
		return  # seamless-wrap preview only means anything for a fixed tile_period
	var n := _doc.tile_period
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			_draw_ghost_copy(Vector2i(dx * n, dy * n))


func _draw_ghost_copy(offset: Vector2i) -> void:
	var offset_v := Vector2(offset)
	for layer_id in _doc.layers.order():
		if not _doc.layers.is_visible(layer_id):
			continue
		for fid in _doc.faces.ids_in_layer(layer_id):
			var f := _doc.faces.get_face(fid)
			var pts := PackedVector2Array()
			for vid in f.loop:
				pts.append(_world_screen(_doc.vertices.get_pos(vid) + offset_v))
			if pts.size() >= 3:
				draw_colored_polygon(pts, _ghost(f.fill))
		for eid in _doc.edges.ids_in_layer(layer_id):
			var e := _doc.edges.get_edge(eid)
			var a := _world_screen(_doc.vertices.get_pos(e.a) + offset_v)
			var b := _world_screen(_doc.vertices.get_pos(e.b) + offset_v)
			draw_line(a, b, _ghost(e.stroke), maxf(1.0, e.width * _base_cell_px * _zoom))


func _ghost(c: Color) -> Color:
	return Color(c.r, c.g, c.b, c.a * TILING_GHOST_ALPHA)


## Per layer (in the doc's own front-to-back... er, back-to-front paint order): draws every face's
## fill immediately followed by that face's own boundary-edge strokes, in FaceStore's z-order --
## NOT two flat whole-document passes (the old "_draw_faces() then _draw_edges()", which made every
## edge in the document paint over every face regardless of layer or shape z-order, since the edges
## pass ran globally after the faces pass had already finished). `covered` tracks every boundary
## edge id drawn so far for TWO reasons: (1) two adjacent faces can share the literal same boundary
## edge id (`find_between` dedup, see CLAUDE.md "Universal copy & paste") -- without the skip, that
## shared edge draws once per owning face, double-blending its color/width at every point two
## shapes touch, worst at a corner where several shared edges meet; (2) it's also how the trailing
## standalone-lines pass below knows which edges in the layer are NOT any face's boundary. Standalone
## lines draw last, same "after this layer's faces" relative placement the old flat pass gave every
## edge, just now scoped per layer instead of globally, so a line at least stays behind the NEXT
## layer's faces. A face's boundary-vs-a-different-shape's-boundary relative order, and a standalone
## line vs. a same-layer face's relative order, are unaffected -- FaceStore/EdgeStore keep
## independent z-order arrays with no cross-kind comparison, see CLAUDE.md "Per-shape z-order" /
## "Cross-kind drag is rejected outright".
func _draw_faces_and_edges() -> void:
	for layer_id in _doc.layers.order():
		if not _doc.layers.is_visible(layer_id):
			continue
		var layer_opacity := _doc.layers.get_opacity(layer_id)
		var covered: Dictionary[int, bool] = {}
		for fid in _doc.faces.ids_in_layer(layer_id):
			var f := _doc.faces.get_face(fid)
			if f.hidden:
				continue
			var pts := _face_points(f)
			if pts.size() < 3:
				continue
			_draw_face_fill(f, pts, fid, layer_opacity)
			if (_hover_kind == SelectionModel.Kind.FACE and _hover_id == fid) or _hover_preview_f.has(fid):
				draw_colored_polygon(pts, ThemeProvider.COLOR_FACE_HOVER)
				var hovered_loop: PackedVector2Array = pts.duplicate()
				hovered_loop.append(pts[0])
				draw_polyline(hovered_loop, ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0)
			if _selection != null and _selection.has(SelectionModel.Kind.FACE, fid):
				var closed: PackedVector2Array = pts.duplicate()
				closed.append(pts[0])
				draw_polyline(closed, ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 2.0)
			if edges_visible():
				for eid in TopologyOps.boundary_edge_ids(_doc, fid):
					if covered.has(eid):
						continue  # two adjacent faces can share the same boundary edge id (find_between dedup) -- draw it once
					covered[eid] = true
					var e := _doc.edges.get_edge(eid)
					if e != null:
						_draw_one_edge(e, eid, layer_opacity)
		if edges_visible():
			for eid in _doc.edges.ids_in_layer(layer_id):
				if covered.has(eid):
					continue
				var e := _doc.edges.get_edge(eid)
				if e != null:
					_draw_one_edge(e, eid, layer_opacity)
			_draw_standalone_line_joints(layer_id, layer_opacity)


## The face's gradient pattern (if `f.gradient` is set); else, if `f.pattern_recipe` is linked, the
## hand-painted-texture recipe's pattern tinted by `f.fill`; else, if `f.fill` matches a registered
## TextureLibrary marker color, that recipe's baked procedural pattern (implicit, unlinked); else
## flat `f.fill`. Each pattern branch falls back to the flat fill while its bake is still in
## flight, or if a linked recipe id no longer resolves (deleted from another session). Gradient
## always wins outright; an explicit pattern_recipe link wins over the implicit marker-color match
## below it — an explicit user choice must never be silently reinterpreted by an unrelated color
## coincidence (see CLAUDE.md "Texturized colors").
func _draw_face_fill(f: FaceData, pts: PackedVector2Array, fid: int, dim: float = 1.0) -> void:
	if f.gradient != null and _gradient_baker != null:
		if f.gradient.kind == FaceGradient.Kind.LINEAR:
			_draw_linear_gradient_fill(pts, f.gradient, dim)
		else:
			var gtex := _gradient_baker.get_texture(fid, f.gradient)
			draw_colored_polygon(pts, Color(1.0, 1.0, 1.0, dim), _gradient_uvs(pts, f.gradient), gtex)
		return
	if f.pattern_recipe != -1 and _texture_library != null and _texture_baker != null:
		var linked: TextureRecipe = _texture_library.get_recipe(f.pattern_recipe)
		if linked != null:
			var ltex := _texture_baker.get_texture(linked, f.fill)
			if ltex != null:
				draw_colored_polygon(pts, Color(1.0, 1.0, 1.0, dim), _face_uvs(pts, linked), ltex)
				return
		draw_colored_polygon(pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var recipe: TextureRecipe = _texture_library.recipe_for_color(f.fill) if _texture_library != null else null
	if recipe == null or _texture_baker == null:
		draw_colored_polygon(pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var tex := _texture_baker.get_texture(recipe)
	if tex == null:
		draw_colored_polygon(pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	draw_colored_polygon(pts, Color(1.0, 1.0, 1.0, dim), _face_uvs(pts, recipe), tex)


## LINEAR gradient fill, geometrically clipped at the axis's t=0/t=1 lines (FaceGradient
## .clip_linear_regions) instead of one textured draw over the whole polygon -- see that method's
## own doc comment for why a per-vertex-clamped UV straddling those lines produces a visible,
## zoom-dependent faceted seam. `before`/`after` (if non-degenerate) are flat stops[0]/stops[-1];
## `band` gets a real per-vertex `Gradient.sample(t)` color, safe now since every point in it
## already lies in [0,1]. All three regions are triangulated and submitted as ONE
## `canvas_item_add_triangle_array` call rather than up to 3 separate `draw_colored_polygon` calls
## -- adjacent same-colored polygons drawn as separate primitives can still show a faint seam along
## their shared edge (each primitive's own edge antialiasing is resolved independently), which is
## exactly the thin line the clip boundaries left behind when this was 3 draws. One draw call means
## the shared edge is an internal mesh edge, not a seam between primitives.
func _draw_linear_gradient_fill(pts: PackedVector2Array, fg: FaceGradient, dim: float) -> void:
	var world_pts := PackedVector2Array()
	for p in pts:
		world_pts.append(_screen_to_world(p))
	var regions := fg.clip_linear_regions(world_pts)
	var gradient := fg.to_gradient()
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	_append_flat_triangles(verts, colors, indices, regions["before"], fg.stops[0].color, dim)
	_append_gradient_triangles(verts, colors, indices, regions["band"], fg, gradient, dim)
	_append_flat_triangles(verts, colors, indices, regions["after"], fg.stops[fg.stops.size() - 1].color, dim)
	if indices.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, verts, colors)


## Triangulates `region` (world space) and appends its triangles to the shared `verts`/`colors`/
## `indices` batch, every vertex the same flat `color` (screen-space, dim-multiplied alpha).
func _append_flat_triangles(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		region: PackedVector2Array, color: Color, dim: float) -> void:
	if region.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(region)
	if tris.is_empty():
		return
	var base := verts.size()
	var c := Color(color.r, color.g, color.b, color.a * dim)
	for p in region:
		verts.append(_world_screen(p))
		colors.append(c)
	for idx in tris:
		indices.append(base + idx)


## Same as `_append_flat_triangles`, but each vertex gets its own color from `gradient.sample
## (fg.axis_t(world_point))` instead of one flat color -- `region` (the clipped "band") is already
## provably within [0,1] along the axis, so this per-vertex color is exact and the GPU's own
## per-pixel interpolation across it is safe (a true affine ramp, not a clamped one).
func _append_gradient_triangles(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		region: PackedVector2Array, fg: FaceGradient, gradient: Gradient, dim: float) -> void:
	if region.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(region)
	if tris.is_empty():
		return
	var base := verts.size()
	for p in region:
		verts.append(_world_screen(p))
		var c := gradient.sample(fg.axis_t(p))
		colors.append(Color(c.r, c.g, c.b, c.a * dim))
	for idx in tris:
		indices.append(base + idx)


## UV per boundary point, in source-pixel units divided by the recipe's tiling period — matches
## ShaderCodegen.library_shader's `pixel_uv / tiling` convention so the editor preview and the
## game render the pattern at the same scale regardless of pan/zoom.
func _face_uvs(pts: PackedVector2Array, recipe: TextureRecipe) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	var px_per_cell := float(_doc.px_per_cell)
	var tiling := maxf(recipe.tiling, 0.0001)
	for p in pts:
		uvs.append((_screen_to_world(p) * px_per_cell) / tiling)
	return uvs


## UV per boundary point for a gradient fill — projects each point's world (grid-cell) position
## through the gradient's own axis/center-radius math.
func _gradient_uvs(pts: PackedVector2Array, fg: FaceGradient) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(fg.uv_for(_screen_to_world(p)))
	return uvs


## Pure color/width resolution for one edge's stroke, split out of `_draw_one_edge` so it's
## testable without a live draw context. A shape with no real outline (transparent/zero-width,
## the default since the outline redesign) must stay looking outline-less when neither selected
## nor hovered -- rendering it at rest would contradict the Layers panel's own "no outline"
## swatch for the exact same shape. But selection/hover ARE an editing affordance, not a claim
## about the exported look (same reasoning vertex handles already get) -- Edge/Curve mode has no
## other way to see or confirm a click landed on a not-yet-outlined edge, and the face-selection
## overlay (`_draw_faces_and_edges`) only fires for a whole-FACE selection, never for an
## individual boundary edge selected/hovered in Edge mode. So selection/hover always recolor, but
## ignore the edge's own (possibly stale/huge -- see DEVLOG 2026-08-06 (4)) raw width in favor of
## the same baseline a fresh zero-width edge would get, so a leftover large width can't fabricate
## an oversized stroke. Fixed 2026-08-09 -- see DEVLOG (selecting/hovering a no-outline edge in
## Edge mode used to render nothing at all, since the old gate suppressed hover/select recolor
## outright and only a whole-FACE selection had a fallback indicator).
## An edge "has a real outline" (something to actually preserve/show, as opposed to the outline-
## redesign's transparent/zero-width default) if it has a gradient OR its flat `stroke` is opaque --
## checking `e.stroke` alone used to misjudge a gradient edge as outline-less whenever its FIRST
## STOP was transparent, since `EdgeStore.set_gradient` resyncs `e.stroke` to that stop's color as a
## resolved-cache (see EdgeStore.set_gradient's own comment) -- `e.stroke` is not an independent
## fallback for a gradient edge, the gradient's own stops are the real color. Real bug this caused:
## a transparent-in/opaque-middle/transparent-out gradient (first stop alpha 0) rendered invisible
## the instant the edge was selected/hovered, since the selected/hovered branch below fell back to
## flat `e.stroke` (alpha 0) instead of drawing the gradient at all.
func _edge_has_real_outline(e: EdgeData) -> bool:
	return e.width > 0.0 and (e.gradient != null or e.stroke.a > 0.0)


func _resolve_edge_draw_style(e: EdgeData, layer_opacity: float, selected: bool, hovered: bool, read_only: bool) -> Dictionary:
	var color := e.stroke
	color = Color(color.r, color.g, color.b, color.a * layer_opacity)
	if read_only:
		color = ThemeProvider.COLOR_EDGE_READONLY
	var width := maxf(1.0, e.width * _base_cell_px * _zoom)
	var has_real_outline := _edge_has_real_outline(e)
	if not has_real_outline:
		width = 1.0
	# Halo margin scales with the real stroke's own on-screen width (not a flat +1px) -- a fixed
	# margin reads as a comfortable ring around a thin edge but shrinks to nothing, proportionally,
	# on a thick edge zoomed in close (bug: hover halo on a thick line was razor-thin up close).
	if selected:
		color = ThemeProvider.COLOR_EDGE_SELECTED
		width = maxf(width + maxf(2.0, width * HALO_MARGIN_RATIO), 3.0)
	elif hovered:
		color = ThemeProvider.COLOR_EDGE_HOVER
		width = maxf(width + maxf(4.0, width * HALO_MARGIN_RATIO), HOVER_EDGE_WIDTH)
	return {"color": color, "width": width}


## One edge's stroke -- extracted from the old flat `_draw_edges()` pass so `_draw_faces_and_edges()`
## can call it right after a face's own fill (its boundary edges) or after a layer's faces (its
## standalone lines), instead of a separate whole-document pass. `layer_opacity` is passed in rather
## than re-read, since the caller already has it from its own per-layer loop.
##
## Selected/hovered edge with a real stroke color draws as a HALO, not a flat recolor -- the wider
## highlight-colored pass goes down first, then the edge's own real color/width redraws on top, so
## the actual stroke stays visible "inside" the highlight instead of getting fully hidden by it (bug:
## a selected line's whole body turned solid orange, hiding its real color). An edge with no real
## outline (transparent/zero-width) has nothing to preserve underneath, so it keeps the old flat
## recolor -- that's the only visible indicator selection/hover has for a no-outline edge at all.
func _draw_one_edge(e: EdgeData, eid: int, layer_opacity: float) -> void:
	if e.hidden or e.outline_hidden:
		return
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	var a := _world_screen(pa)
	var b := _world_screen(pb)
	var selected := _selection != null and _selection.has(SelectionModel.Kind.EDGE, eid)
	var hovered := (_hover_kind == SelectionModel.Kind.EDGE and _hover_id == eid) or _hover_preview_e.has(eid)
	var read_only := _show_edge_readonly_tint and TopologyOps.edge_is_off_grid(_doc, eid) and not _pref_decimal_grid
	var style := _resolve_edge_draw_style(e, layer_opacity, selected, hovered, read_only)
	var color: Color = style["color"]
	var width: float = style["width"]
	var has_real_outline := _edge_has_real_outline(e)
	if (selected or hovered) and not read_only and has_real_outline:
		# Halo pass is a flat highlight ring -- no gradient. The real pass on top keeps the edge's
		# own gradient (bug: this used to fall back to flat `e.stroke`, so a gradient stroke visibly
		# flattened out the instant it was selected/hovered, even though it stayed fully visible
		# "inside" the halo otherwise).
		_draw_edge_stroke(e, eid, a, b, color, width, null)
		var real_color := Color(e.stroke.r, e.stroke.g, e.stroke.b, e.stroke.a * layer_opacity)
		var real_width := maxf(1.0, e.width * _base_cell_px * _zoom)
		_draw_edge_stroke(e, eid, a, b, real_color, real_width, e.gradient)
	else:
		# At rest (or no real outline to preserve): a gradient stroke only ever shows in its normal
		# unselected state, same precedent FaceGradient's own selection-override already set.
		var gradient: EdgeGradient = e.gradient if (e.gradient != null and not selected and not hovered and not read_only) else null
		_draw_edge_stroke(e, eid, a, b, color, width, gradient)


## The actual geometry dispatch `_draw_one_edge` used to do inline -- split out so it can be called
## twice (halo pass, then real-color pass) for a selected/hovered edge with a real stroke color.
func _draw_edge_stroke(e: EdgeData, eid: int, a: Vector2, b: Vector2, color: Color, width: float,
		gradient: EdgeGradient) -> void:
	if _edge_needs_ribbon(e):
		_draw_ribbon_edge(e, eid, a, b, color, width, gradient)
	elif e.is_sketchy():
		_draw_sketchy_edge(e, eid, a, b, color, width, gradient)
	elif e.is_curved():
		var pts := _curve_screen_points(e, a.distance_to(b))
		if gradient != null:
			draw_polyline_colors(pts, _edge_gradient_colors(pts, gradient, pts, width), width)
		else:
			draw_polyline(pts, color, width)
	else:
		if gradient != null:
			var pts2 := PackedVector2Array([a, b])
			draw_polyline_colors(pts2, _edge_gradient_colors(pts2, gradient, pts2, width), width)
		else:
			draw_line(a, b, color, width)


## Butt-cap-only tip fade: the fade distance from each sharp corner inward, as a fraction of the
## stroke's own on-screen width -- half the width matches the SQUARE cap's own extension distance
## (StrokeRibbon), a reasonable "proportional to the stroke" default with no extra authored field.
const TIP_FADE_WIDTH_RATIO := 0.5

## Per-point gradient colors for `points` (already in screen space): each point's color follows its
## own LOCAL cross-track offset from the nearest point on `centerline` (the same base polyline/
## dash-segment the stroke geometry was actually built from -- see _draw_ribbon_edge), not a single
## fixed axis. A fixed global axis (the first version of this feature) smeared length-wise on a
## strongly bowed edge instead of banding across the stroke's own width everywhere along it -- see
## DEVLOG. `width_px` is the already-scaled stroke width (screen px). `points === centerline` (the
## plain/sketchy non-ribbon draw paths, which have no width-wise point spread at all) degenerates to
## a constant middle-stop color at every point, same documented fallback as before.
##
## `eg.tip_fade` (Butt-cap-only, see EdgeGradient's own doc comment) blends that cross-track color
## toward the gradient's own first stop the closer a point sits to whichever of `centerline`'s own
## two endpoint VERTICES is nearer, fully faded within `TIP_FADE_WIDTH_RATIO * width_px` of it -- a
## Butt cap has no cap-fan geometry at all (StrokeRibbon leaves `mid` empty there), so its sharp
## corners are just the rail arrays' own first/last points, already covered by this same per-point
## pass with no separate cap-coloring call needed (unlike ROUND/SQUARE, see _cap_gradient_colors).
##
## Straight-line distance to the corner VERTEX, deliberately NOT an arc-length-along-the-centerline
## metric (an earlier version used one, see DEVLOG) -- arc-length only varies along the edge's
## LENGTH, so every point at a given length position got the exact same blend factor regardless of
## its cross-track (width) offset, and the fade's iso-color contours came out as flat horizontal
## bands meeting the centerline's own blend at a sharp vertical ridge -- reported as looking like a
## sharp-cornered "witch hat" (one vertical + two horizontal peaks) instead of a soft round glow.
## Straight-line distance to the actual vertex varies smoothly in every direction at once, producing
## genuinely circular iso-contours centered on the corner.
func _edge_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> PackedColorArray:
	var g := eg.to_gradient()
	var out := PackedColorArray()
	out.resize(points.size())
	var fade_len := width_px * TIP_FADE_WIDTH_RATIO if eg.tip_fade else 0.0
	var tip_color := g.sample(0.0)
	for i in points.size():
		var color := g.sample(_cross_track_t(points[i], centerline, width_px))
		if fade_len > 0.0:
			var factor := clampf(1.0 - _dist_to_nearest_corner(points[i], centerline) / fade_len, 0.0, 1.0)
			if factor > 0.0:
				color = color.lerp(tip_color, factor)
		out[i] = color
	return out


## Straight-line distance from `p` to whichever of `centerline`'s own two endpoints is closer --
## backs `eg.tip_fade` above, see `_edge_gradient_colors`' own doc comment for why this is a
## Euclidean distance-to-vertex, not an arc-length-along-the-path search.
func _dist_to_nearest_corner(p: Vector2, centerline: PackedVector2Array) -> float:
	if centerline.is_empty():
		return 0.0
	return minf(p.distance_to(centerline[0]), p.distance_to(centerline[centerline.size() - 1]))


## Test seam: exposes _dist_to_nearest_corner directly.
func view_edge_gradient_dist_to_nearest_corner(p: Vector2, centerline: PackedVector2Array) -> float:
	return _dist_to_nearest_corner(p, centerline)


## Target chord length per tip_fade subdivision step (px) -- same "~3px per step" density StrokeRibbon
## ._cap_steps uses for round caps, and the identical reasoning: a per-vertex Gouraud blend changes
## fastest right where the underlying color actually changes fastest, and too few steps there shows
## up as a few hard-edged flat-shaded facets instead of a smooth fade.
const _TIP_FADE_STEP_PX := 3.0
const _TIP_FADE_STEPS_MIN := 2
const _TIP_FADE_STEPS_MAX := 24

## Ensures `pts` has genuine intermediate vertices spanning arc-length `[0, d]` from EACH end
## (inserted if not already effectively there) before it's handed to StrokeRibbon.build_strip for a
## tip_fade edge. A single boundary vertex per end (the first version of this fix) stopped the whole
## stroke from turning solid the tip color, but a straight 2-point base still only got ONE quad
## spanning the entire fade region -- the GPU's linear interpolation across that one quad reads as a
## sharp diagonal facet/wedge cut into the stroke, not a smooth fade (reported same day: Butt cap +
## Fade Corners showed hard diagonal lines, same class of "too coarse a fan/quad" bug already fixed
## for round caps via `_cap_steps`). `_tip_fade_steps(d)` scales the subdivision count with the fade
## region's own on-screen length, same reasoning.
func _subdivide_for_tip_fade(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	if pts.size() < 2 or d <= 0.0:
		return pts
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	if total <= 0.0:
		return pts
	var clamped_d := minf(d, total)
	var steps := _tip_fade_steps(clamped_d)
	var out := pts
	for s in range(1, steps + 1):
		var local := clamped_d * float(s) / float(steps)
		out = _insert_at_arc_length(out, local)
		out = _insert_at_arc_length(out, total - local)
	return out


## Subdivision step count for one fade region of length `d` (px) -- mirrors StrokeRibbon._cap_steps'
## own clamp range/reasoning, scaled down since a fade region is typically much shorter than a cap's
## own radius.
func _tip_fade_steps(d: float) -> int:
	return clampi(ceili(d / _TIP_FADE_STEP_PX), _TIP_FADE_STEPS_MIN, _TIP_FADE_STEPS_MAX)


## Inserts one new point at arc-length `d` along `pts` (measured from `pts[0]`), splitting whichever
## segment contains it -- a no-op if `d` would land within 0.01px of an already-existing vertex
## (avoids a degenerate zero-length quad).
func _insert_at_arc_length(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	var cum := 0.0
	for i in pts.size() - 1:
		var seg_len := pts[i].distance_to(pts[i + 1])
		if seg_len <= 0.0:
			continue
		if d <= cum + seg_len + 0.001:
			var local := clampf(d - cum, 0.0, seg_len)
			if local < 0.01 or seg_len - local < 0.01:
				return pts
			var out := PackedVector2Array()
			for j in i + 1:
				out.append(pts[j])
			out.append(pts[i].lerp(pts[i + 1], local / seg_len))
			for j in range(i + 1, pts.size()):
				out.append(pts[j])
			return out
		cum += seg_len
	return pts


## Test seam: exposes _subdivide_for_tip_fade directly.
func view_subdivide_for_tip_fade(pts: PackedVector2Array, d: float) -> PackedVector2Array:
	return _subdivide_for_tip_fade(pts, d)


## Test seam: exposes _tip_fade_steps directly.
func view_tip_fade_steps(d: float) -> int:
	return _tip_fade_steps(d)


## Signed cross-track offset of `p` from the nearest point on polyline `centerline`, mapped to
## 0..1 (0.5 = exactly on the centerline, 0/1 = width_px/2 to either side, clamped beyond that).
func _cross_track_t(p: Vector2, centerline: PackedVector2Array, width_px: float) -> float:
	if centerline.size() < 2 or width_px <= 0.0:
		return 0.5
	var best_d2 := INF
	var best_signed := 0.0
	for i in centerline.size() - 1:
		var seg_a := centerline[i]
		var seg_b := centerline[i + 1]
		var ab := seg_b - seg_a
		var len2 := ab.length_squared()
		if len2 <= 0.0000001:
			continue
		var tt := clampf((p - seg_a).dot(ab) / len2, 0.0, 1.0)
		var closest := seg_a + ab * tt
		var d2 := p.distance_squared_to(closest)
		if d2 < best_d2:
			best_d2 = d2
			var normal := Vector2(-ab.y, ab.x).normalized()
			best_signed = (p - closest).dot(normal)
	return clampf(0.5 + best_signed / width_px, 0.0, 1.0)


func _draw_vertices() -> void:
	if not vertices_visible():
		return
	for vid in _doc.vertices.ids():
		if not _vertex_on_visible_layer(vid):
			continue
		if not _vertex_in_edit_scope(vid):
			continue
		var p := _world_screen(_doc.vertices.get_pos(vid))
		var selected := _selection != null and _selection.has(SelectionModel.Kind.VERTEX, vid)
		var hovered := (_hover_kind == SelectionModel.Kind.VERTEX and _hover_id == vid) or _hover_preview_v.has(vid)
		var r := VERTEX_RADIUS
		var read_only := TopologyOps.vertex_is_off_grid(_doc, vid) and not _pref_decimal_grid
		var color := ThemeProvider.COLOR_VERTEX_SELECTED if selected else (ThemeProvider.COLOR_VERTEX_READONLY if read_only else ThemeProvider.COLOR_VERTEX)
		if hovered:
			draw_circle(p, r + 6.0, ThemeProvider.COLOR_VERTEX_HOVER_GLOW)
			draw_arc(p, r + 4.0, 0.0, TAU, 28, ThemeProvider.COLOR_VERTEX_HOVER, 2.0)
			r += 1.0
		draw_circle(p, r, color)


## A vertex has no layer of its own -- visible if any edge/face using it sits on a visible
## layer and isn't itself per-shape hidden, or if it has no owner at all (orphan vertex, always
## shown).
func _vertex_on_visible_layer(vid: int) -> bool:
	var owners: Array[int] = _doc.edges.using_vertex(vid)
	owners.append_array(_doc.faces.using_vertex(vid))
	if owners.is_empty():
		return true
	for eid in _doc.edges.using_vertex(vid):
		var e := _doc.edges.get_edge(eid)
		if e != null and not e.hidden and _doc.layers.is_visible(e.layer):
			return true
	for fid in _doc.faces.using_vertex(vid):
		var f := _doc.faces.get_face(fid)
		if f != null and not f.hidden and _doc.layers.is_visible(f.layer):
			return true
	return false


## Which vertex handles are shown: everything, when the Layers panel has nothing selected
## (`_edit_focus_vertices` empty -- no restriction at all); otherwise the UNION of `_edit_focus_vertices`
## (every vertex touched by whatever's selected in the Layers panel -- layers, shapes, groups, kept
## in sync by `editor_shell._on_panel_selection_changed`) with whatever `_selection` currently
## touches (a real on-canvas selection, or a Layers panel "Select ..." context menu action).
## Deliberately a union, not a priority chain: selecting one vertex of a focused shape (e.g. to drag
## it) must not hide the rest of that same shape's handles -- see DEVLOG 2026-08-02 (5).
func _vertex_in_edit_scope(vid: int) -> bool:
	if _edit_focus_vertices.is_empty():
		return true
	if _edit_focus_vertices.has(vid):
		return true
	return _selection != null and not _selection.is_empty() and _vertex_in_selection(vid)


func _vertex_in_selection(vid: int) -> bool:
	if _selection.has(SelectionModel.Kind.VERTEX, vid):
		return true
	for eid in _doc.edges.using_vertex(vid):
		if _selection.has(SelectionModel.Kind.EDGE, eid):
			return true
	for fid in _doc.faces.using_vertex(vid):
		if _selection.has(SelectionModel.Kind.FACE, fid):
			return true
	return false


## Whether `kind`/`id` sits inside the current edit scope -- the interaction counterpart to
## `_vertex_in_edit_scope`'s vertex-handle rendering gate, used by EditTool (see edit_tool.gd's
## `_pick()` and box-select) so hover-preview/click/drag/right-click/box-select can't touch a layer
## or shape the Layers panel hasn't selected. Same union: an edge/face is in scope if
## `_edit_focus_vertices` is empty (nothing selected in the panel -- no restriction), or every vertex
## it touches is in that set, or (not priority -- union) `_selection` touches it (directly, or via
## every vertex it has).
func is_in_edit_scope(kind: int, id: int) -> bool:
	match kind:
		SelectionModel.Kind.VERTEX:
			return _vertex_in_edit_scope(id)
		SelectionModel.Kind.EDGE:
			var e := _doc.edges.get_edge(id)
			if e == null:
				return false
			if _edit_focus_vertices.is_empty():
				return true
			if _edit_focus_vertices.has(e.a) and _edit_focus_vertices.has(e.b):
				return true
			return _selection != null and not _selection.is_empty() and (_selection.has(SelectionModel.Kind.EDGE, id) or (_vertex_in_selection(e.a) and _vertex_in_selection(e.b)))
		SelectionModel.Kind.FACE:
			var f := _doc.faces.get_face(id)
			if f == null:
				return false
			if _edit_focus_vertices.is_empty():
				return true
			var whole_in_focus := true
			for v in f.loop:
				if not _edit_focus_vertices.has(int(v)):
					whole_in_focus = false
					break
			if whole_in_focus:
				return true
			return _selection != null and not _selection.is_empty() and _face_in_selection(f, id)
		_:
			return true


## Whether the Layers panel currently has anything selected (edit-focus non-empty). is_in_edit_scope
## has no public way to distinguish "focus is scoping down to specific shapes" from "nothing
## selected, no restriction" — EditTool's alignment-candidate gathering is the one caller that needs
## a DIFFERENT fallback (the active layer, not the whole document) specifically when this is false.
func has_edit_focus() -> bool:
	return not _edit_focus_vertices.is_empty()


func _face_in_selection(f: FaceData, fid: int) -> bool:
	if _selection.has(SelectionModel.Kind.FACE, fid):
		return true
	for v in f.loop:
		if not _vertex_in_selection(int(v)):
			return false
	return true


## Bezier handle(s) for the edge set by `set_curve_handles` (-1: nothing to draw): a guide line
## from each handle's own anchor (chord-midpoint, or `a`/`b` for CUBIC's two slots) to the handle,
## plus a dot at the handle -- one pair per entry in `EdgeData.handle_points()`, so this scales to
## however many extra "force" handles (see CLAUDE.md "Multi-handle curved edges") the edge has, not
## just the primary 1 (QUAD)/2 (CUBIC). Extra handles draw in a distinct color from the primary.
func _draw_curve_handles() -> void:
	if not _pref_curve_handles:
		return
	if _handle_edge_id == -1:
		return
	var e := _doc.edges.get_edge(_handle_edge_id)
	if e == null:
		return
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	var pts := e.handle_points(pa, pb)
	var anchors := e.handle_anchors(pa, pb)
	for i in pts.size():
		var extra := e.handle_is_extra(i)
		var line_color := ThemeProvider.COLOR_CURVE_HANDLE_LINE_EXTRA if extra else ThemeProvider.COLOR_CURVE_HANDLE_LINE
		var dot_color := ThemeProvider.COLOR_CURVE_HANDLE_EXTRA if extra else ThemeProvider.COLOR_CURVE_HANDLE
		draw_line(_world_screen(anchors[i]), _world_screen(pts[i]), line_color, 1.0)
		draw_circle(_world_screen(pts[i]), 4.0, dot_color)


## Gradient axis handle(s) for the face set by `set_gradient_handles` (-1: nothing to draw): a
## guide line from p0 to p1, a dot at each, a faint circle at p0's radius for RADIAL. Stops
## themselves are no longer drawn here — editing them is entirely the floating GradientPanel's job
## now (see ui/gradient_panel.gd), only axis positioning stays on-canvas.
func _draw_gradient_handles() -> void:
	if _gradient_handle_face_id == -1:
		return
	var f := _doc.faces.get_face(_gradient_handle_face_id)
	if f == null or f.gradient == null:
		return
	var fg := f.gradient
	var p0_screen := _world_screen(fg.p0)
	var p1_screen := _world_screen(fg.p1)
	draw_line(p0_screen, p1_screen, ThemeProvider.COLOR_GRADIENT_HANDLE_LINE, 1.5)
	if fg.kind == FaceGradient.Kind.RADIAL:
		draw_arc(p0_screen, p0_screen.distance_to(p1_screen), 0.0, TAU, 32, ThemeProvider.COLOR_GRADIENT_RADIUS_GUIDE, 1.0)
	# p0 (origin — "move the whole axis") is a circle; p1 (direction + radius — "resize/rotate") is
	# a square, mirroring how Figma's own on-canvas gradient handles differentiate the two roles.
	draw_circle(p0_screen, GRADIENT_HANDLE_RADIUS, ThemeProvider.COLOR_GRADIENT_HANDLE)
	draw_rect(Rect2(p1_screen - Vector2(GRADIENT_HANDLE_RADIUS, GRADIENT_HANDLE_RADIUS), Vector2(GRADIENT_HANDLE_RADIUS, GRADIENT_HANDLE_RADIUS) * 2.0), ThemeProvider.COLOR_GRADIENT_HANDLE, true)


## A hollow ghost handle with a "+" at the cell where a press would drop a new vertex — shown while
## hovering an edge in Vertex mode, so the insert point is previewed before committing.
func _draw_insert_preview() -> void:
	if not _insert_preview:
		return
	var p := _world_screen(_insert_pos)
	var r := VERTEX_RADIUS_SELECTED + 1.0
	draw_circle(p, r + 3.0, ThemeProvider.COLOR_VERTEX_HOVER_GLOW)
	draw_arc(p, r, 0.0, TAU, 28, ThemeProvider.COLOR_VERTEX_HOVER, 2.0)
	var s := 3.0
	draw_line(p - Vector2(s, 0.0), p + Vector2(s, 0.0), ThemeProvider.COLOR_VERTEX_HOVER, 1.5)
	draw_line(p - Vector2(0.0, s), p + Vector2(0.0, s), ThemeProvider.COLOR_VERTEX_HOVER, 1.5)


## A faint-filled, accent-outlined ghost of the shape the Add tool will drop, with corner dots that
## echo the vertex handles to come — shown following the cursor while the Add tool is active. When
## `_shape_sampled_pts` is set (Circle), the fill/outline trace those sampled bezier arcs instead of
## the straight corner polygon, while the corner dots keep marking the real future vertex positions.
func _draw_shape_preview() -> void:
	if not _shape_preview or _shape_corners.size() < 3:
		return
	var pts := PackedVector2Array()
	if not _shape_sampled_pts.is_empty():
		for p in _shape_sampled_pts:
			pts.append(_world_screen(p))
	else:
		for c in _shape_corners:
			pts.append(_cell_screen(c))
	draw_colored_polygon(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)
	for c in _shape_corners:
		draw_circle(_cell_screen(c), 2.5, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE)


## A faint-filled, accent-outlined ghost of the loop a click would fill in Face mode — shown while
## hovering empty space enclosed by edges, so the fill region is previewed before committing.
func _draw_fill_preview() -> void:
	if not _fill_preview or _fill_loop.size() < 3:
		return
	var pts := PackedVector2Array()
	for c in _fill_loop:
		pts.append(_world_screen(c))
	draw_colored_polygon(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)


## The pen tool's in-progress open-polyline chain: the placed points (dots + connecting segments)
## plus a rubber-band segment to the cursor — never closed into a loop/fill (it's an open line).
func _draw_line_preview() -> void:
	if not _line_preview or _line_cells.is_empty():
		return
	var pts := PackedVector2Array()
	for c in _line_cells:
		pts.append(_cell_screen(c))
	pts.append(_cell_screen(_line_cursor))
	draw_polyline(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)
	for i in pts.size() - 1:  # skip the rubber-band tip — only placed points get a dot
		draw_circle(pts[i], 2.5, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE)


## DuplicateScaleTool's scaled/inset duplicate ghost: one filled+outlined polygon per target face
## loop, one outlined polyline per target edge not already drawn as part of a face — projected
## through `_world_screen` since scaled positions are generally fractional, unlike every other
## preview here which stays on integer cells. Outline color flips Uniform vs. Inset so the active
## scale mode (right-click to toggle) is visible without extra UI.
func _draw_dup_scale_preview() -> void:
	if not _dup_scale_preview:
		return
	var line_color := ThemeProvider.COLOR_DUP_SCALE_INSET if _dup_scale_mode == TopologyOps.ScaleMode.INSET else ThemeProvider.COLOR_SHAPE_PREVIEW_LINE
	for face_pts in _dup_scale_faces:
		if face_pts.size() < 3:
			continue
		var screen_pts := PackedVector2Array()
		for p in face_pts:
			screen_pts.append(_world_screen(p))
		draw_colored_polygon(screen_pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
		var closed := screen_pts.duplicate()
		closed.append(screen_pts[0])
		draw_polyline(closed, line_color, 1.5)
	for edge_pts in _dup_scale_edges:
		if edge_pts.size() < 2:
			continue
		var screen_line := PackedVector2Array()
		for p in edge_pts:
			screen_line.append(_world_screen(p))
		draw_polyline(screen_line, line_color, 1.5)


## Figma-style dashed full-viewport guide line(s) through the matched x/y, plus a highlight ring on
## every candidate vertex lying on the matched line(s) — drawn last (on top of everything else),
## matching Figma's own always-on-top guide convention. Each axis renders in COLOR_ALIGN_GUIDE when
## its match came from the dragged shape's own geometry, or the darker COLOR_ALIGN_GUIDE_OUTSIDE
## when it came from a different shape — independently, so the vertical and horizontal line can
## show two different colors on the same drag.
func _draw_alignment_guides() -> void:
	if not _align_has_x and not _align_has_y:
		return
	if _align_has_x:
		var col_x := ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE if _align_x_outside else ThemeProvider.COLOR_ALIGN_GUIDE
		var sx := _world_screen(Vector2(_align_x, 0.0)).x
		draw_dashed_line(Vector2(sx, 0.0), Vector2(sx, size.y), col_x, 1.0, 4.0)
	if _align_has_y:
		var col_y := ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE if _align_y_outside else ThemeProvider.COLOR_ALIGN_GUIDE
		var sy := _world_screen(Vector2(0.0, _align_y)).y
		draw_dashed_line(Vector2(0.0, sy), Vector2(size.x, sy), col_y, 1.0, 4.0)
	for vid in _align_highlight:
		_draw_align_highlight(vid, ThemeProvider.COLOR_ALIGN_GUIDE)
	for vid in _align_highlight_outside:
		_draw_align_highlight(vid, ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE)


func _draw_align_highlight(vid: int, col: Color) -> void:
	if not _doc.vertices.has(vid):
		return
	var p := _world_screen(_doc.vertices.get_pos(vid))
	draw_circle(p, VERTEX_RADIUS_SELECTED + 3.0, Color(col, 0.28))
	draw_arc(p, VERTEX_RADIUS_SELECTED + 1.0, 0.0, TAU, 28, col, 2.0)


## Bold subdivision lines at every _tile_grid_scale cells (skips 0/n -- those already coincide
## with the existing axis border lines), so every in-game tile boundary is visible on the canvas.
func _draw_tile_grid() -> void:
	if not _tile_grid_on or _tile_grid_scale <= 0:
		return
	if _doc.tile_period > 0:
		var n := _doc.tile_period
		var i := _tile_grid_scale
		while i < n:
			var top := _cell_screen(Vector2i(i, 0))
			var bottom := _cell_screen(Vector2i(i, n))
			draw_line(top, bottom, ThemeProvider.COLOR_TILE_GRID, 2.0)
			var left := _cell_screen(Vector2i(0, i))
			var right := _cell_screen(Vector2i(n, i))
			draw_line(left, right, ThemeProvider.COLOR_TILE_GRID, 2.0)
			i += _tile_grid_scale
		return
	# Freeform: no fixed extent — subdivision lines span whatever's currently visible instead.
	var unit := _base_cell_px * _zoom
	var rect := _visible_world_rect()
	var x0 := floori(rect.position.x / float(_tile_grid_scale)) * _tile_grid_scale
	var x1 := ceili((rect.position.x + rect.size.x) / float(_tile_grid_scale)) * _tile_grid_scale
	var y0 := floori(rect.position.y / float(_tile_grid_scale)) * _tile_grid_scale
	var y1 := ceili((rect.position.y + rect.size.y) / float(_tile_grid_scale)) * _tile_grid_scale
	var vi := x0
	while vi <= x1:
		var x := _pan.x + vi * unit
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		vi += _tile_grid_scale
	var hj := y0
	while hj <= y1:
		var y := _pan.y + hj * unit
		draw_line(Vector2(0.0, y), Vector2(size.x, y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		hj += _tile_grid_scale


func _draw_select_box() -> void:
	if not _box_active:
		return
	var pa := _cell_screen(_box_a)
	var pb := _cell_screen(_box_b)
	var r := Rect2(pa, pb - pa).abs()
	draw_rect(r, ThemeProvider.COLOR_SELECT_BOX, true)
	draw_rect(r, ThemeProvider.COLOR_SELECT_BOX_BORDER, false, 1.0)


## Screen-space boundary points for face `f`'s fill/outline: its corners straight, or — when
## `_doc.curved_faces` is on — its boundary walked edge-by-edge so a curved side bulges the fill
## to match its stroke.
func _face_points(f: FaceData) -> PackedVector2Array:
	if _doc.curved_faces:
		return _curved_face_points(f)
	var pts := PackedVector2Array()
	for vid in f.loop:
		pts.append(_world_screen(_doc.vertices.get_pos(vid)))
	return pts


## Walks `f`'s loop, sampling each side's boundary edge (straight chord if none is found) in the
## loop's own direction, and concatenates them into one OPEN screen-space polyline — same
## contract as the straight path (N corner-equivalent points, no closing duplicate; `_draw_faces`
## closes it when drawing an outline, and `draw_colored_polygon` auto-closes the fill). Consecutive
## sides share their joining vertex, so each side after the first skips its first sampled point;
## the last side additionally skips its last (which is loop[0], already the first point emitted).
func _curved_face_points(f: FaceData) -> PackedVector2Array:
	var n := f.loop.size()
	var out := PackedVector2Array()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var a_screen := _world_screen(_doc.vertices.get_pos(va))
		var b_screen := _world_screen(_doc.vertices.get_pos(vb))
		var eid := _doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([a_screen, b_screen])
		else:
			var e := _doc.edges.get_edge(eid)
			seg = _curve_screen_points(e, a_screen.distance_to(b_screen))
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		var end_idx := seg.size() - 1 if i == n - 1 else seg.size()
		for k in range(start_idx, end_idx):
			out.append(seg[k])
	return out


## World/grid-cell-space points approximating edge `e`'s path — `[pa, pb]` for STRAIGHT, an
## adaptively-sampled curve otherwise (finely enough for its on-screen chord length `screen_len`
## to look smooth at any zoom without over-sampling tiny edges). Shared base for both the smooth
## draw and the hand-drawn perturbation (SketchStroke), so a sketchy edge wobbles along the same
## chord/curve its solid counterpart would draw.
func _edge_world_points(e: EdgeData, screen_len: float) -> PackedVector2Array:
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	if not e.is_curved():
		return PackedVector2Array([pa, pb])
	var steps := clampi(int(screen_len / 6.0), 8, 64)
	return e.sample(pa, pb, steps)


## Screen-space polyline approximating curved edge `e` — see `_edge_world_points`.
func _curve_screen_points(e: EdgeData, screen_len: float) -> PackedVector2Array:
	var grid_pts := _edge_world_points(e, screen_len)
	var out := PackedVector2Array()
	out.resize(grid_pts.size())
	for i in grid_pts.size():
		out[i] = _world_screen(grid_pts[i])
	return out


## Hand-drawn variant of edge rendering: builds the same base world-space points the solid path
## would use, perturbs them via SketchStroke (seeded by `eid` so the wobble doesn't shift between
## redraws), and draws each returned pass as its own polyline — `sketch_passes > 1` reads as a
## doubled, sketchy stroke.
func _draw_sketchy_edge(e: EdgeData, eid: int, a: Vector2, b: Vector2, color: Color, width: float,
		gradient: EdgeGradient = null) -> void:
	var base := _edge_world_points(e, a.distance_to(b))
	for pass_pts in SketchStroke.passes(base, e.roughness, e.bowing, e.sketch_passes, eid):
		var screen_pts := PackedVector2Array()
		screen_pts.resize(pass_pts.size())
		for i in pass_pts.size():
			screen_pts[i] = _world_screen(pass_pts[i])
		if gradient != null:
			draw_polyline_colors(screen_pts, _edge_gradient_colors(screen_pts, gradient, screen_pts, width), width)
		else:
			draw_polyline(screen_pts, color, width)


## True when `e` needs the (more expensive) ribbon-polygon draw path rather than the plain
## draw_line/draw_polyline/sketchy fast path. Godot's `draw_line`/`draw_polyline` have NO cap/join
## control at all — a plain edge renders as abutting flat-ended quads, closest to `Cap.BUTT` +
## `Join.MITER` (no cap disc, no fill at interior bends), NOT `ROUND`/`ROUND`. `EdgeData`'s own
## default is `ROUND`/`ROUND` though (see `documents/edge_data.gd`), so the overwhelming majority of
## edges in every asset need the ribbon path just to render their (default!) round cap at all — a
## prior version of this check treated ROUND/ROUND as "the engine default, no extra draw needed",
## which was backwards: it silently downgraded every default-styled edge to butt-capped flat quads,
## leaving a visible wedge gap at any shared vertex between two edges meeting at a sharp/reflex angle
## (the cap disc StrokeRibbon._cap_extra would have drawn at each edge's own endpoint never
## happened). Fixed 2026-08-09 — see DEVLOG. SvgExporter already always emits
## `stroke-linecap`/`stroke-linejoin` regardless (see `documents/svg_exporter.gd`), so this also
## brings the live canvas preview in line with what actually exports. Outlines no longer support
## texture patterns (removed — see CLAUDE.md "Outline styles"); textured faces are unrelated and
## still use `_texture_library`/`_texture_baker` (see `_draw_face_fill`).
##
## A gradient edge ALSO always needs the ribbon path, regardless of cap/join/dash — EdgeGradient's
## axis is perpendicular to the stroke (bands ACROSS its width, see documents/edge_gradient.gd), and
## only ribbon geometry actually has width to band across. `draw_line`/`draw_polyline_colors` only
## ever vary color along a polyline's LENGTH, never across its width, so the plain/sketchy/curved
## fast paths' `_edge_gradient_colors(pts, gradient, pts, width)` call (centerline === points, so
## every point's cross-track offset is always exactly 0) always sampled the SAME t=0.5 color for
## every point — the gradient rendered as one flat fill (whatever stop sits at the midpoint) instead
## of a band, on any edge whose cap/join/dash happened to already be plain enough to skip the ribbon
## path (e.g. the common Butt+Miter, no-dash, single-line combo). Real bug: a still-existing shape
## in the library rendered its gradient stroke as solid black because that gradient's t=0.5 sample
## landed inside its middle stops' black plateau.
func _edge_needs_ribbon(e: EdgeData) -> bool:
	return e.gradient != null or e.is_dashed() or e.is_multi_line() or e.cap != StrokeRibbon.Cap.BUTT or e.join != StrokeRibbon.Join.MITER


## Dashed/multi-line stroke rendering: same base-points pipeline as `_draw_sketchy_edge`
## (sketch-perturbed if applicable), then per pass: `line_count` centered parallel offsets
## (StrokeRibbon.offset), each dash-split (DashSplitter.split), each resulting "on" segment filled
## as a cap/join-aware ribbon polygon (StrokeRibbon.build_polygon) — not a plain draw_polyline,
## since Godot's polyline draw has no cap/join control, and cap/join are this style's whole point.
##
## `start_cap`/`end_cap` (from `_joint_cap_overrides`) only ever apply to the FIRST/LAST dash
## sub-segment — an interior dash gap's own ends are real free ends regardless of what the whole
## edge's true endpoint touches, so every other sub-segment keeps drawing `e.cap` normally.
func _draw_ribbon_edge(e: EdgeData, eid: int, a: Vector2, b: Vector2, color: Color, width: float,
		gradient: EdgeGradient = null) -> void:
	var base := _edge_world_points(e, a.distance_to(b))
	var line_count := maxi(1, e.line_count)
	var caps := _joint_cap_overrides(e, eid)
	var start_cap: int = caps[0]
	var end_cap: int = caps[1]
	for pass_pts in SketchStroke.passes(base, e.roughness, e.bowing, e.sketch_passes, eid):
		var screen_pts := PackedVector2Array()
		screen_pts.resize(pass_pts.size())
		for i in pass_pts.size():
			screen_pts[i] = _world_screen(pass_pts[i])
		for k in line_count:
			var offset_dist := (float(k) - float(line_count - 1) * 0.5) * e.line_gap * _zoom
			var offset_pts := StrokeRibbon.offset(screen_pts, offset_dist)
			var dash_segs := DashSplitter.split(offset_pts, e.dash_length * _zoom, e.dash_gap * _zoom)
			for si in dash_segs.size():
				var seg := dash_segs[si]
				var seg_start_cap := start_cap if si == 0 else e.cap
				var seg_end_cap := end_cap if si == dash_segs.size() - 1 else e.cap
				if gradient != null:
					# tip_fade needs a genuine intermediate vertex at the fade boundary -- a straight
					# 2-point seg has only its two endpoint rows, and GPU vertex-color interpolation
					# between two fully-tip-colored rows would paint the WHOLE stroke the tip color,
					# not just its very ends (real bug, see _subdivide_for_tip_fade's own comment).
					var g_seg := _subdivide_for_tip_fade(seg, width * TIP_FADE_WIDTH_RATIO) if gradient.tip_fade else seg
					var strip := StrokeRibbon.build_strip(g_seg, width, e.cap, e.join, seg_start_cap, seg_end_cap)
					var right: PackedVector2Array = strip["right"]
					if right.size() >= 2:
						_draw_gradient_ribbon(strip, gradient, g_seg, width)
					else:
						draw_polyline_colors(g_seg, _edge_gradient_colors(g_seg, gradient, g_seg, width), width)
				else:
					var poly := StrokeRibbon.build_polygon(seg, width, e.cap, e.join, seg_start_cap, seg_end_cap)
					if poly.size() >= 3:
						draw_colored_polygon(poly, color)
					else:
						draw_polyline(seg, color, width)


## `e`'s own (start, end) cap, downgraded to BUTT at whichever end sits on a vertex that exactly one
## OTHER standalone, joint-bridge-ELIGIBLE edge on the same layer also touches -- a genuine mid-chain
## joint (e.g. two lines just welded by "Merge Lines", or any ordinary multi-segment line's interior
## click points), not a real free end. Two independent EdgeData records meeting at a shared vertex
## are still never fused into one ribbon (see StrokeRibbon's own header comment) -- each just stops
## drawing its OWN cap fan there, and `_draw_standalone_line_joints` fills the resulting gap with
## real join geometry instead (`StrokeRibbon.join_bridge`, honoring `e.join` for real -- see that
## function's own doc comment for why a plain cap fan can't do this job: for a flat color the
## overlap is an invisible no-op, but a per-vertex-colored gradient cap (see `_append_gradient_cap`'s
## own doc comment) reads as a solid highlighted "ball", and downgrading to BUTT with nothing to
## replace it left a wedge-shaped GAP on any bent joint instead (two real, sequential regressions
## chased on 2026-08-15 before landing here). Only downgraded when `_joint_bridge_eligible` agrees --
## a dashed/multi-line/hidden/no-real-outline partner has no bridge drawn for it, so downgrading
## would just leave a gap with nothing filling it; that end keeps its own authored cap instead,
## same as a genuine free end. A branch point (3+ standalone edges sharing a vertex) is left alone
## regardless -- which single "continuation" direction to flush/bridge against is ambiguous there.
func _joint_cap_overrides(e: EdgeData, eid: int) -> Array[int]:
	var start_cap: int = e.cap
	var end_cap: int = e.cap
	if TopologyOps.is_standalone_edge(_doc, eid):
		var partner_a := _joint_partner(e.a, e.layer, eid)
		if partner_a != -1:
			var pe_a := _doc.edges.get_edge(partner_a)
			if pe_a != null and _joint_bridge_eligible(e, pe_a):
				start_cap = StrokeRibbon.Cap.BUTT
		var partner_b := _joint_partner(e.b, e.layer, eid)
		if partner_b != -1:
			var pe_b := _doc.edges.get_edge(partner_b)
			if pe_b != null and _joint_bridge_eligible(e, pe_b):
				end_cap = StrokeRibbon.Cap.BUTT
	var out: Array[int] = [start_cap, end_cap]
	return out


## Every standalone edge on `layer` touching `vid` -- see `_joint_cap_overrides`/
## `_draw_standalone_line_joints`.
func _standalone_edges_at(vid: int, layer: int) -> Array[int]:
	var out: Array[int] = []
	for eid in _doc.edges.using_vertex(vid):
		var e := _doc.edges.get_edge(eid)
		if e != null and e.layer == layer and TopologyOps.is_standalone_edge(_doc, eid):
			out.append(eid)
	return out


## How many standalone edges on `layer` touch `vid` -- see `_joint_cap_overrides`.
func _standalone_joint_degree(vid: int, layer: int) -> int:
	return _standalone_edges_at(vid, layer).size()


## The OTHER standalone edge id sharing `vid` with `exclude_eid` on `layer`, or -1 unless the joint
## degree is exactly 2 (a genuine unambiguous mid-chain joint -- see `_joint_cap_overrides`'s branch-
## point note).
func _joint_partner(vid: int, layer: int, exclude_eid: int) -> int:
	var touching := _standalone_edges_at(vid, layer)
	if touching.size() != 2:
		return -1
	for eid in touching:
		if eid != exclude_eid:
			return eid
	return -1


## Whether `_draw_standalone_line_joints` will actually bridge a joint between `e1`/`e2` -- shared by
## `_joint_cap_overrides` (deciding whether it's safe to flush a cap to BUTT: only safe if something
## else is going to fill the resulting gap) and `_draw_joint_bridge` itself. Dashed/multi-line edges
## are excluded -- a solid bridge fill would wrongly paint over a dash gap that's supposed to land
## right at the joint, and multi-line's several parallel offset copies have no single rail pair for
## the bridge math to connect. A hidden/outline-hidden/no-real-outline edge has nothing to bridge.
func _joint_bridge_eligible(e1: EdgeData, e2: EdgeData) -> bool:
	if e1.hidden or e1.outline_hidden or e2.hidden or e2.outline_hidden:
		return false
	if e1.is_dashed() or e2.is_dashed() or e1.is_multi_line() or e2.is_multi_line():
		return false
	return _edge_has_real_outline(e1) and _edge_has_real_outline(e2)


## Fills every genuine mid-chain joint on `layer` (see `_joint_cap_overrides`) with real join
## geometry, once each edges' own BUTT-flushed cap has left the gap between them for this to fill --
## called once per layer, right after that layer's own standalone lines are drawn, so the fill sits
## on top of both adjoining edges' bodies (same per-layer paint-order precedent `_draw_faces_and_edges`
## already established).
func _draw_standalone_line_joints(layer_id: int, layer_opacity: float) -> void:
	var seen: Dictionary[int, bool] = {}
	for eid in _doc.edges.ids_in_layer(layer_id):
		var e := _doc.edges.get_edge(eid)
		if e == null or not TopologyOps.is_standalone_edge(_doc, eid):
			continue
		for vid in [e.a, e.b]:
			if seen.has(vid):
				continue
			seen[vid] = true
			var partner := _joint_partner(vid, layer_id, eid)
			if partner == -1:
				continue
			_draw_joint_bridge(eid, partner, vid, layer_opacity)


## Bridges the gap between two independent standalone edges' own rail corners at their shared vertex
## `vid`, using `StrokeRibbon.join_bridge` (real bevel/round/miter join geometry, honoring `e1.join`)
## instead of either edge's own cap fan -- see `_joint_cap_overrides`'s doc comment for why neither a
## cap fan nor a bare BUTT flush can do this job correctly. Colored per side from each edge's own
## resolved color at that rail (a gradient edge's cross-track color at its extreme t=0/t=1, matching
## exactly what its own right/left rail already renders there -- see `_edge_extreme_color`), lerped
## across the bridge from `e1`'s color to `e2`'s so two differently-styled lines welded together
## still blend instead of hard-cutting.
func _draw_joint_bridge(e1id: int, e2id: int, vid: int, layer_opacity: float) -> void:
	var e1 := _doc.edges.get_edge(e1id)
	var e2 := _doc.edges.get_edge(e2id)
	if e1 == null or e2 == null:
		return
	var batch := _build_joint_bridge_batch(e1, e2, vid, layer_opacity)
	var indices: PackedInt32Array = batch["indices"]
	if indices.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, batch["verts"], batch["colors"])


## Test seam: exposes the assembled {"verts","colors","indices"} triangle batch `_draw_joint_bridge`
## submits, without needing a live canvas_item to draw into (same idiom as
## `view_gradient_ribbon_batch`).
func view_joint_bridge_batch(e1id: int, e2id: int, vid: int, layer_opacity: float = 1.0) -> Dictionary:
	var e1 := _doc.edges.get_edge(e1id)
	var e2 := _doc.edges.get_edge(e2id)
	if e1 == null or e2 == null:
		return {"verts": PackedVector2Array(), "colors": PackedColorArray(), "indices": PackedInt32Array()}
	return _build_joint_bridge_batch(e1, e2, vid, layer_opacity)


## Every point `StrokeRibbon.join_bridge` returns for a given side sits at a CONSTANT radius from
## the shared vertex `vid` (it rotates a fixed-length vector around it, same as `_bend_points`
## always has) -- so each side's own gap is a genuine circular sector centered on `vid`, not a shape
## that also needs closing across to the OTHER side's rail. An earlier version tried to assemble
## both sides into one connected loop (right rail -> left rail directly), which produced a
## self-intersecting bowtie through the vertex and made `Geometry2D.triangulate_polygon` silently
## return empty (real bug, caught by `test_joint_bridge_batch_fills_bent_flat_joint_for_every_join_
## style` failing on every join style). Building each side as its own independent `vid`-anchored fan
## (same shape `_append_gradient_cap` already uses for a real cap) sidesteps the generic
## triangulator entirely -- a fan from a known-convex center never needs one.
##
## Only ONE side ever needs a GAP fan: at any real bend, exactly one side is convex (the two edges'
## rails pull apart, leaving a real gap) and the other is concave (the two edges' own bodies already
## overlap there instead). Fanning both with the SAME gap shape was a real bug (reported with a
## screenshot) -- the concave side's fan drew a spurious hard-edged triangle right on top of the
## overlap. Which side is convex flips with the turn direction, so it's picked per joint via the
## signed turn (see `_joint_turn_sign`).
##
## The concave side gets its OWN, different treatment: for a gradient, the overlap is genuinely
## colored twice (once per edge, from each one's own unrelated local frame) and whichever draws last
## wins outright -- a hard straight cut exactly where the winner's own rail ends. Two closed-form
## attempts at finding "the correct trim corner" (2026-08-15, both reverted) looked right on
## hand-built 90-degree cases and both broke differently on a real shallow-angle asset -- a corner
## formula is fragile exactly where the two rail normals nearly coincide. `_append_joint_concave_blend`
## replaces the whole idea: real polygon clipping (`Geometry2D.intersect_polygons`, robust at any
## angle) finds the true overlap, and a smooth distance-to-each-rail blend colors it -- no corner
## point, nothing that can blow up. Flat color is untouched (still an invisible no-op, gated inside).
func _build_joint_bridge_batch(e1: EdgeData, e2: EdgeData, vid: int, layer_opacity: float) -> Dictionary:
	var empty := {"verts": PackedVector2Array(), "colors": PackedColorArray(), "indices": PackedInt32Array()}
	if not _joint_bridge_eligible(e1, e2):
		return empty
	var dir1 := _standalone_tangent_away_from_vertex(e1, vid)
	var dir2 := _standalone_tangent_away_from_vertex(e2, vid)
	if dir1 == Vector2.ZERO or dir2 == Vector2.ZERO:
		return empty
	var turn := _joint_turn_sign(dir1, dir2)
	if is_zero_approx(turn):
		return empty  # straight-through (or a full reversal) -- no real bend, nothing to fill
	var v_screen := _world_screen(Vector2(_doc.vertices.get_pos(vid)))
	# Same convention as StrokeRibbon._rail's own interior-bend call: `normal_prev` from the segment
	# ARRIVING at the joint (so the incoming direction is `-dir1`, "away from vid" negated), `normal_next`
	# from the segment LEAVING it (`dir2`, already "away from vid").
	var normal_prev := Vector2(dir1.y, -dir1.x).normalized()
	var normal_next := Vector2(-dir2.y, dir2.x).normalized()
	var half1 := maxf(1.0, e1.width * _base_cell_px * _zoom) * 0.5
	var half2 := maxf(1.0, e2.width * _base_cell_px * _zoom) * 0.5
	var half_avg := (half1 + half2) * 0.5
	var join := e1.join
	# The fan's own apex sits AT the shared vertex -- i.e. exactly ON the centerline (cross-track
	# offset 0), not at either rail's extreme -- so it needs the gradient's own t=0.5 sample, same
	# as any other centerline point (`_cross_track_t`'s own 0-offset case). Coloring it with the
	# boundary's extreme color instead was a real bug: on a rim-dark/core-bright gradient (dark at
	# t=0/1, bright at t=0.5, e.g. a glow-style stroke), it painted a dark wedge right over what
	# should have been the bridge's own brightest point, at the very joint the whole feature exists
	# to fix -- reported with a screenshot showing exactly that dark notch surviving after the gap
	# itself was already closed.
	var center_color := _edge_extreme_color(e1, 0.5, layer_opacity).lerp(_edge_extreme_color(e2, 0.5, layer_opacity), 0.5)
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	if turn > 0.0:
		# Convex side: the "right" (-half) offset -- see `_joint_turn_sign`'s own doc comment.
		_append_joint_side_fan(verts, colors, indices, v_screen, center_color,
			v_screen + normal_prev * (-half1), v_screen + normal_next * (-half2),
			StrokeRibbon.join_bridge(v_screen, normal_prev, normal_next, -half_avg, join),
			_edge_extreme_color(e1, 0.0, layer_opacity), _edge_extreme_color(e2, 0.0, layer_opacity))
	else:
		# Convex side: the "left" (+half) offset.
		_append_joint_side_fan(verts, colors, indices, v_screen, center_color,
			v_screen + normal_prev * half1, v_screen + normal_next * half2,
			StrokeRibbon.join_bridge(v_screen, normal_prev, normal_next, half_avg, join),
			_edge_extreme_color(e1, 1.0, layer_opacity), _edge_extreme_color(e2, 1.0, layer_opacity))
	_append_joint_concave_blend(verts, colors, indices, e1, dir1, normal_prev, half1,
		e2, dir2, normal_next, half2, v_screen, vid, layer_opacity)
	if indices.is_empty():
		return empty
	return {"verts": verts, "colors": colors, "indices": indices}


## Fan-triangulates one side's gap (`from_pt` -> `mid`'s own points -> `to_pt`, all at constant
## radius from `center`) into the shared batch -- same shape as `_append_gradient_cap`'s fan.
## `center`'s own color is the gradient's true CENTERLINE sample (see the caller's own comment on
## `center_color` for why); the boundary is linearly blended `color_a` (edge1's own rail-extreme
## color) -> `color_b` (edge2's) instead of `_append_gradient_cap`'s cross-track sampling (there's
## no width to cross-track along the boundary itself -- every point on it is already at the SAME
## cross-track extreme).
func _append_joint_side_fan(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		center: Vector2, center_color: Color, from_pt: Vector2, to_pt: Vector2, mid: PackedVector2Array,
		color_a: Color, color_b: Color) -> void:
	var boundary := PackedVector2Array([from_pt])
	boundary.append_array(mid)
	boundary.append(to_pt)
	var base := verts.size()
	verts.append(center)
	colors.append(center_color)
	for i in boundary.size():
		verts.append(boundary[i])
		colors.append(color_a.lerp(color_b, float(i) / float(maxi(boundary.size() - 1, 1))))
	for i in boundary.size() - 1:
		indices.append(base)
		indices.append(base + 1 + i)
		indices.append(base + 2 + i)


## Sign of the turn from edge1 into edge2 at their shared joint -- positive means the RIGHT
## (-offset, per `StrokeRibbon`'s own `right = _rail(base, -half, ...)` convention) side is convex
## (needs a join fill), negative means the LEFT (+offset) side is; `is_zero_approx` means no real
## bend (straight-through, or an exact 180-degree reversal) at all. `dir1`/`dir2` are each edge's own
## `_standalone_tangent_away_from_vertex` (pointing AWAY from the joint, into that edge's body).
##
## Derivation: let `travel_in = -dir1` (the direction of motion ARRIVING at the joint, from edge1)
## and `travel_out = dir2` (motion LEAVING it, into edge2) -- the same two directions
## `normal_prev`/`normal_next` are built from. For a walker facing `travel_in`, their PHYSICAL right
## hand points along `-perp(travel_in)` where `perp(d) = (-d.y, d.x)` is this file's own normal
## formula (`_seg_normal`) -- i.e. exactly the "right" (-offset) side. On a LEFT turn (walking
## `travel_in` then swinging to `travel_out` the short way counter to `perp`'s own rotation sense),
## the walker's right hand swings WIDE -- that's the convex/outer side; the left hand tucks in and
## overlaps -- concave/inner. `travel_in.cross(travel_out)` (Godot's 2D cross, `a.x*b.y - a.y*b.x`)
## is positive exactly on that same turn (worked out algebraically against `perp()`'s own rotation
## direction, independent of whether the app's coordinate system is Y-up or Y-down -- both `cross()`
## and `perp()` are used consistently throughout this file, so the relationship between their signs
## holds regardless). Substituting `travel_in = -dir1`: `(-dir1).cross(dir2) = -(dir1.cross(dir2))`.
func _joint_turn_sign(dir1: Vector2, dir2: Vector2) -> float:
	return -dir1.cross(dir2)


## Unit tangent of `e`'s own sampled path, pointing AWAY from `vid` into the edge's body (i.e. the
## direction you'd walk leaving the shared joint) -- `Vector2.ZERO` if `e` doesn't actually touch
## `vid` or is degenerate. World-space is fine directly as a direction (pan/zoom is a uniform
## similarity transform, so an angle computed in world space matches screen space exactly); only
## magnitudes (rail offsets) need the screen-space conversion, done separately by the caller.
func _standalone_tangent_away_from_vertex(e: EdgeData, vid: int) -> Vector2:
	if vid != e.a and vid != e.b:
		return Vector2.ZERO
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	var pts := _edge_world_points(e, _world_screen(pa).distance_to(_world_screen(pb)))
	if pts.size() < 2:
		return Vector2.ZERO
	var d := (pts[1] - pts[0]) if vid == e.a else (pts[pts.size() - 2] - pts[pts.size() - 1])
	return d.normalized() if d.length_squared() > 0.0000001 else Vector2.ZERO


## `e`'s own resolved color at cross-track `t` (0.0 = its right rail's extreme, 1.0 = its left
## rail's, same convention `_cross_track_t` uses) -- a gradient edge samples its stops directly
## (matching exactly what its own right/left rail already renders at that extreme, since a rail
## point's cross-track offset is always exactly `+-width/2`, i.e. t=0 or t=1); a flat edge has no
## cross-track variation at all, so both extremes are just its own resolved stroke color.
func _edge_extreme_color(e: EdgeData, t: float, layer_opacity: float) -> Color:
	if e.gradient != null:
		var c := e.gradient.to_gradient().sample(t)
		return Color(c.r, c.g, c.b, c.a * layer_opacity)
	return Color(e.stroke.r, e.stroke.g, e.stroke.b, e.stroke.a * layer_opacity)


## Same as `_edge_extreme_color`, but for an arbitrary POINT `p` instead of a fixed rail extreme --
## sampled in `e`'s own local frame (`anchor`+`tangent`, same convention `_cap_gradient_colors`
## already uses), so it's exactly what `e`'s own body/cap would render at `p` if `e` were drawing
## there alone. Used by `_append_joint_concave_blend` to fade between two edges' own colors instead
## of picking one outright.
func _edge_local_point_color(e: EdgeData, p: Vector2, anchor: Vector2, tangent: Vector2, width_px: float, layer_opacity: float) -> Color:
	if e.gradient != null:
		var c := _cap_gradient_colors(PackedVector2Array([p]), e.gradient, anchor, tangent, width_px)[0]
		return Color(c.r, c.g, c.b, c.a * layer_opacity)
	return Color(e.stroke.r, e.stroke.g, e.stroke.b, e.stroke.a * layer_opacity)


## Two independent standalone edges meeting at a shared vertex are never fused into one ribbon (see
## `StrokeRibbon`'s own header comment) -- each draws its OWN full-width body right up to `vid`, so
## near a shallow-angle joint (where the two centerlines are still close together) their bodies
## don't just touch at one rail, they genuinely overlap over a real 2D area that can extend well past
## either rail -- painter's-algorithm "one wins" is a no-op for flat color (same color either way) but
## a hard, straight-edged cut for a gradient (each edge colors that whole area from its own unrelated
## local frame). Finds the TRUE overlap via `Geometry2D.intersect_polygons` on each edge's own
## FULL-width local rectangle (both rails, not just one side -- an earlier version of this function
## used a single concave-side half-quad, following the same "which side is concave" framing the two
## reverted closed-form attempts used; verified via an actual rendered probe that it was wrong at a
## shallow angle, missing the real near-vertex overlap while spuriously patching a displaced strip
## further down the body instead -- shallow-angle overlap isn't confined to one side at all) and
## colors every point in it as a blend of `e1`'s and `e2`'s own local colors, weighted by a smooth
## "how deep inside each edge's own body" containment (1.0 at that edge's own centerline, fading
## linearly to 0.0 at EITHER of its own rails) rather than distance to one fixed rail line -- this
## stays correct no matter which of an edge's two rails a boundary point actually exits through
## (unlike a single-line distance, which only has one rail to be exact at), so it's continuous with
## whichever edge is the only one still drawing there, at every edge of the intersection region, not
## just one side of it.
func _append_joint_concave_blend(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		e1: EdgeData, dir1: Vector2, normal_prev: Vector2, half1: float,
		e2: EdgeData, dir2: Vector2, normal_next: Vector2, half2: float,
		v_screen: Vector2, vid: int, layer_opacity: float) -> void:
	if e1.gradient == null and e2.gradient == null:
		return  # flat color: the overlap is already an invisible no-op, nothing to smooth
	var len1 := _joint_wedge_length(e1, vid, v_screen, half1, half2)
	var len2 := _joint_wedge_length(e2, vid, v_screen, half1, half2)
	var quad1 := _full_ribbon_quad(v_screen, dir1, normal_prev, half1, len1)
	var quad2 := _full_ribbon_quad(v_screen, dir2, normal_next, half2, len2)
	var pieces := Geometry2D.intersect_polygons(quad1, quad2)
	if pieces.is_empty():
		return
	var width1_px := half1 * 2.0
	var width2_px := half2 * 2.0
	var tangent1 := -dir1  # e1's own forward direction ARRIVING at vid (see `_cap_gradient_colors`'s convention)
	var tangent2 := dir2  # e2's own forward direction LEAVING vid
	for piece: PackedVector2Array in pieces:
		if piece.size() < 3:
			continue
		var tris := Geometry2D.triangulate_polygon(piece)
		if tris.is_empty():
			continue
		var base := verts.size()
		for p in piece:
			var contain1 := clampf(1.0 - absf((p - v_screen).dot(normal_prev)) / half1, 0.0, 1.0)
			var contain2 := clampf(1.0 - absf((p - v_screen).dot(normal_next)) / half2, 0.0, 1.0)
			var denom := contain1 + contain2
			var w := 0.5 if denom <= 0.0000001 else contain2 / denom
			var c1 := _edge_local_point_color(e1, p, v_screen, tangent1, width1_px, layer_opacity)
			var c2 := _edge_local_point_color(e2, p, v_screen, tangent2, width2_px, layer_opacity)
			verts.append(p)
			colors.append(c1.lerp(c2, w))
		for idx in tris:
			indices.append(base + idx)


## `e`'s own full-width ribbon rectangle near the shared joint: `anchor` +/- `half` along `normal`,
## extended `len` along `dir` (away from the joint) -- the region `e`'s own body actually occupies
## there, both rails included (see `_append_joint_concave_blend`'s own doc comment for why the
## concave-only half this used to be was wrong at a shallow angle).
func _full_ribbon_quad(anchor: Vector2, dir: Vector2, normal: Vector2, half: float, len: float) -> PackedVector2Array:
	var near_a := anchor + normal * half
	var near_b := anchor - normal * half
	return PackedVector2Array([near_a, near_b, near_b + dir * len, near_a + dir * len])


## How far `_append_joint_concave_blend` extends edge `e`'s own local wedge along its own tangent,
## away from `vid` -- generous enough to fully contain any realistic overlap (`Geometry2D
## .intersect_polygons` only ever returns the genuine bounded overlap regardless of how far the
## source quads extend, so oversizing this is harmless), but never past `e`'s own real far endpoint --
## there's no real ribbon geometry beyond that to blend against.
func _joint_wedge_length(e: EdgeData, vid: int, v_screen: Vector2, half1: float, half2: float) -> float:
	var generous := maxf(half1, half2) * 12.0
	var other := e.b if vid == e.a else e.a
	if other == vid:
		return generous
	var far_screen := _world_screen(Vector2(_doc.vertices.get_pos(other)))
	return minf(generous, v_screen.distance_to(far_screen))


## Draws one gradient-colored ribbon `strip` (see StrokeRibbon.build_strip) as a run of small LOCAL
## quads (two per centerline segment -- right-to-mid, mid-to-left) + cap fans, batched into ONE
## `RenderingServer.canvas_item_add_triangle_array` call (2026-08-15, was up to N separate
## `draw_polygon()` calls) -- separate primitives are needed for correctness (a single big
## `draw_polygon()` over the whole flattened loop lets Godot's generic triangulator bridge
## geometrically distant vertices with a long diagonal, see the doc comment history below), but each
## one resolves its own edge antialiasing independently, so a shared edge between two draw calls
## isn't the same as a shared edge *within* one primitive -- visible as a thin seam line at every
## quad/fan boundary, worst at a ROUND cap's fan center where up to `StrokeRibbon._ROUND_STEPS`
## thin wedges converge on one point (reported as odd angular "spikes"/notches at a curved gradient
## edge's rounded ends). Exact same class of bug, and exact same fix, as `_draw_linear_gradient_fill`
## already applied to FACE gradients' clipped regions -- see that function's own doc comment.
## Splitting at `strip["mid"]` (not just right-to-left in one quad) matters for any gradient with an
## interior stop that isn't a straight blend between its two endpoint colors -- e.g. transparent at
## both edges, opaque in the middle: right/left alone are both the same (transparent) color, so a
## single right-to-left quad renders that whole gradient as fully invisible, silently dropping the
## middle stop entirely (bug). Sampling the true centerline color too and fanning through it makes
## the interior stop actually show up, not just interpolate straight past it.
func _draw_gradient_ribbon(strip: Dictionary, gradient: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> void:
	var batch := _build_gradient_ribbon_batch(strip, gradient, centerline, width_px)
	var indices: PackedInt32Array = batch["indices"]
	if indices.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, batch["verts"], batch["colors"])


## Test seam: exposes the assembled {"verts","colors","indices"} triangle batch `_draw_gradient_ribbon`
## submits, without needing a live canvas_item to draw into.
func view_gradient_ribbon_batch(strip: Dictionary, gradient: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> Dictionary:
	return _build_gradient_ribbon_batch(strip, gradient, centerline, width_px)


func _build_gradient_ribbon_batch(strip: Dictionary, gradient: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> Dictionary:
	var right: PackedVector2Array = strip["right"]
	var left: PackedVector2Array = strip["left"]
	var mid: PackedVector2Array = strip["mid"]
	var right_c := _edge_gradient_colors(right, gradient, centerline, width_px)
	var left_c := _edge_gradient_colors(left, gradient, centerline, width_px)
	var mid_c := _edge_gradient_colors(mid, gradient, centerline, width_px)
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for i in right.size() - 1:
		_append_gradient_quad(verts, colors, indices, right[i], right[i + 1], mid[i + 1], mid[i],
			right_c[i], right_c[i + 1], mid_c[i + 1], mid_c[i])
		_append_gradient_quad(verts, colors, indices, mid[i], mid[i + 1], left[i + 1], left[i],
			mid_c[i], mid_c[i + 1], left_c[i + 1], left_c[i])
	_append_gradient_cap(verts, colors, indices, centerline[centerline.size() - 1], right[right.size() - 1],
		strip["end_cap"], left[left.size() - 1], gradient, strip["end_tangent"], width_px)
	# NOT strip["start_tangent"] directly: that's StrokeRibbon's own "away from the line" cap-
	# extension convention (base[0]-base[1], pointing backward) -- `_cap_gradient_colors`/
	# `_cross_track_t` both need the FORWARD travel direction (base[1]-base[0]) to agree on which
	# side of the normal is which, so this negates it back. Without this, the start cap's fan
	# colors were left-right mirrored relative to the body's own convention at that end (a real,
	# if visually subtle on a near-symmetric gradient, discontinuity right at the rail junction).
	_append_gradient_cap(verts, colors, indices, centerline[0], left[0],
		strip["start_cap"], right[0], gradient, -(strip["start_tangent"] as Vector2), width_px)
	return {"verts": verts, "colors": colors, "indices": indices}


## Appends one local quad (`a,b,c,d` in fan/strip order, already trivially convex) as two triangles
## to the shared `verts`/`colors`/`indices` batch.
func _append_gradient_quad(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		a: Vector2, b: Vector2, c: Vector2, d: Vector2, ca: Color, cb: Color, cc: Color, cd: Color) -> void:
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(d)
	colors.append(ca)
	colors.append(cb)
	colors.append(cc)
	colors.append(cd)
	indices.append(base)
	indices.append(base + 1)
	indices.append(base + 2)
	indices.append(base)
	indices.append(base + 2)
	indices.append(base + 3)


## Fan-triangulates one cap (empty `mid` -- BUTT -- is a no-op: the two rails already meet flush
## there, nothing extra to fill) around its own centerline endpoint `center`, from `from_pt` through
## `mid`'s own points to `to_pt`, appending to the shared batch instead of drawing directly (see
## `_draw_gradient_ribbon`'s doc comment for why). Each fan triangle is small/local, same reasoning
## as the quads above. Colored via `_cap_gradient_colors` (the cap's own local `tangent` frame), NOT
## `_edge_gradient_colors`'s whole-centerline nearest-point search -- see that function's own doc
## comment for the real bug this fixes (a hard-edged wedge on a tightly-bowed curve's cap, an
## earlier segment of the SAME edge's own bend flipping which segment "wins" partway across the fan).
func _append_gradient_cap(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		center: Vector2, from_pt: Vector2, mid: PackedVector2Array, to_pt: Vector2,
		gradient: EdgeGradient, tangent: Vector2, width_px: float) -> void:
	if mid.is_empty():
		return
	var boundary := PackedVector2Array([from_pt])
	boundary.append_array(mid)
	boundary.append(to_pt)
	var boundary_c := _cap_gradient_colors(boundary, gradient, center, tangent, width_px)
	var center_c := _cap_gradient_colors(PackedVector2Array([center]), gradient, center, tangent, width_px)[0]
	var base := verts.size()
	verts.append(center)
	colors.append(center_c)
	for p in boundary:
		verts.append(p)
	for c in boundary_c:
		colors.append(c)
	for i in boundary.size() - 1:
		indices.append(base)
		indices.append(base + 1 + i)
		indices.append(base + 2 + i)


## Per-point gradient color for one CAP's fan, computed directly against the cap's own local frame
## (`anchor` = the centerline's own endpoint the fan is built around, `tangent` = that endpoint's own
## travel direction) instead of `_edge_gradient_colors`'s whole-centerline nearest-point search.
## Every cap point sits entirely OUTSIDE the centerline's own span (it's on a semicircle of radius
## `width_px/2` around `anchor`), so "which segment of the polyline is nearest" isn't a meaningful
## length-wise question the way it is for a BODY point -- worse, on a tightly-bowed curve where the
## cap radius is comparable to the curve's own bend radius, an EARLIER segment (further back along
## the same edge's bend) can end up geometrically closer to a cap point than `anchor` itself, so the
## search silently flips which segment's normal colors that point partway across the fan -- a sharp
## Voronoi-boundary seam between two unrelated segments' colors, rendering as a hard-edged wedge cut
## into what should be a smoothly curved cap (reported bug, screenshot showed exactly this on a
## thick, moderately curved gradient stroke). Anchoring every cap point to the SAME local frame
## instead guarantees a continuous fan, and matches exactly what `_cross_track_t`'s own search
## already resolves to at the two rail-junction points (`from_pt`/`to_pt`, both exactly `width_px/2`
## from `anchor` along `tangent`'s own perpendicular) -- those are still per-segment-clamped to
## `anchor` there too, so there's no color seam introduced at the body/cap boundary either.
func _cap_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, anchor: Vector2, tangent: Vector2, width_px: float) -> PackedColorArray:
	var g := eg.to_gradient()
	var out := PackedColorArray()
	out.resize(points.size())
	if width_px <= 0.0 or tangent.length_squared() <= 0.0000001:
		for i in points.size():
			out[i] = g.sample(0.5)
		return out
	var normal := Vector2(-tangent.y, tangent.x).normalized()
	for i in points.size():
		var t := clampf(0.5 + (points[i] - anchor).dot(normal) / width_px, 0.0, 1.0)
		out[i] = g.sample(t)
	return out


## Test seam: whether edge `eid` would take the ribbon-polygon draw path right now.
func view_edge_needs_ribbon(eid: int) -> bool:
	var e := _doc.edges.get_edge(eid)
	return e != null and _edge_needs_ribbon(e)


## Test seam: exposes _joint_cap_overrides directly.
func view_joint_cap_overrides(eid: int) -> Array[int]:
	var e := _doc.edges.get_edge(eid)
	if e == null:
		return [StrokeRibbon.Cap.BUTT, StrokeRibbon.Cap.BUTT]
	return _joint_cap_overrides(e, eid)


## Test seam: exposes _edge_gradient_colors directly.
func view_edge_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> PackedColorArray:
	return _edge_gradient_colors(points, eg, centerline, width_px)


## Test seam: exposes _cross_track_t directly.
func view_edge_gradient_cross_track_t(p: Vector2, centerline: PackedVector2Array, width_px: float) -> float:
	return _cross_track_t(p, centerline, width_px)


## Test seam: exposes _cap_gradient_colors directly.
func view_cap_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, anchor: Vector2, tangent: Vector2, width_px: float) -> PackedColorArray:
	return _cap_gradient_colors(points, eg, anchor, tangent, width_px)


## Test seam: the resolved {"color","width"} `eid` would draw with right now, given `selected`/
## `hovered` flags. When `view_edge_uses_halo` is also true for the same args, this is only the
## HALO pass's color/width -- the edge's own real stroke still redraws on top of it (see
## `_draw_one_edge`), so this dictionary alone no longer reflects the whole on-screen result.
func view_resolved_edge_style(eid: int, selected: bool, hovered: bool) -> Dictionary:
	var e := _doc.edges.get_edge(eid)
	var read_only := _show_edge_readonly_tint and TopologyOps.edge_is_off_grid(_doc, eid) and not _pref_decimal_grid
	return _resolve_edge_draw_style(e, _doc.layers.get_opacity(e.layer), selected, hovered, read_only)


## Test seam: true when `eid` draws as a highlight-colored HALO pass plus its own real stroke on
## top, rather than a single flat recolor -- see `_draw_one_edge`'s doc comment. An edge with no
## real outline (transparent/zero-width) has nothing to preserve underneath, so it always stays a
## flat recolor (false here) even while selected/hovered.
func view_edge_uses_halo(eid: int, selected: bool, hovered: bool) -> bool:
	var e := _doc.edges.get_edge(eid)
	var read_only := _show_edge_readonly_tint and TopologyOps.edge_is_off_grid(_doc, eid) and not _pref_decimal_grid
	var has_real_outline := _edge_has_real_outline(e)
	return (selected or hovered) and not read_only and has_real_outline


## Test seam: `eid`'s own real on-screen stroke width, unaffected by selected/hovered -- the
## baseline `view_resolved_edge_style`'s halo width is (proportionally) padded on top of.
func view_edge_real_width(eid: int) -> float:
	var e := _doc.edges.get_edge(eid)
	return maxf(1.0, e.width * _base_cell_px * _zoom)


## Test seam: the gradient that would actually paint `eid`'s pixels right now (the halo ring
## itself never carries one -- see `_draw_one_edge`). null means a flat color paints instead.
func view_edge_effective_gradient(eid: int, selected: bool, hovered: bool) -> EdgeGradient:
	var e := _doc.edges.get_edge(eid)
	if e.gradient == null:
		return null
	var read_only := _show_edge_readonly_tint and TopologyOps.edge_is_off_grid(_doc, eid) and not _pref_decimal_grid
	var has_real_outline := _edge_has_real_outline(e)
	if (selected or hovered) and not read_only and has_real_outline:
		return e.gradient
	return e.gradient if (not selected and not hovered and not read_only) else null
