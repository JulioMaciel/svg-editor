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
signal pointer_double_clicked(cell: Vector2i)  # left button double-click, in place of pointer_pressed for that press
signal pointer_dragged(cell: Vector2i)
signal pointer_released(cell: Vector2i)
signal pointer_hovered(cell: Vector2i)     # per-motion: fires on every move so proximity hover re-picks continuously
signal secondary_pressed(cell: Vector2i)
signal pointer_scrolled(delta: int)        # wheel while has_shape_preview()/has_dup_scale_preview()/has_line_preview() is true; delta = +1 up / -1 down
signal middle_clicked(at: Vector2, alt: bool)  # middle button pressed+released with no pan drag; at = global screen pos, alt = Alt held
signal hover_changed(kind: int, id: int)   # the element under the cursor changed (set_hover) -- the Layers panel lights its row
signal face_picked(fid: int)               # face pick mode: a left press landed on this shape (TargetPick); nothing else is emitted for it
signal face_pick_cancelled                 # face pick mode: a right press -- the shell disarms the pick

const BASE_CELL_PX := 24.0  # default on-screen px per cell; overridable via set_base_cell_px()
const MIN_ZOOM := 0.001
const MAX_ZOOM := 64.0
const WHEEL_ZOOM_STEP := 1.1  # zoom factor of one wheel notch
const SIDE_BUTTON_NOTCHES := 5  # a side mouse button (4 in / 5 out) zooms this many wheel notches
const VERTEX_RADIUS := 3.5
const VERTEX_RADIUS_SELECTED := 5.0
const GRADIENT_HANDLE_RADIUS := 6.0  # p0 (circle) / p1 (square) axis handles
const GRADIENT_HANDLE_DIM_ALPHA := 0.2  # each handle's own alpha when cursor is far
const GRADIENT_HANDLE_APPROACH_RADIUS := 40.0  # px: cursor distance where a handle starts solidifying
const PICK_TOL := 9.0
const GRADIENT_PICK_TOL := 14.0  # bigger than PICK_TOL — gradient handles are otherwise fiddly to land a click on
const MIDDLE_CLICK_MOVE_TOL := 4.0  # px moved during a middle-button press before it counts as a pan drag, not a click
const ALIGN_TOL := 8.0  # screen px within which a dragged vertex's x/y magnet-snaps to a candidate's
const HOVER_EDGE_WIDTH := 6.0  # floor for a hovered edge's on-screen width — markedly thicker than its own outline width
const TILING_GHOST_ALPHA := 0.28  # opacity of the 8 wrapped tile copies in seamless-tiling preview
const CURVE_FLATNESS_PX := 0.2  # max screen-px deviation a sampled curve may have from the true bezier — see _curve_steps
const CURVE_STEPS_MIN := 3
const CURVE_STEPS_MAX := 64
const DECIMAL_GRID_MIN_PX := 4.0  # on-screen spacing below which the 0.1-cell sub-grid is not drawn -- see decimal_grid_drawn

var _doc: AssetDocument
var _selection: SelectionModel
var _edit_focus_vertices: Dictionary = {}  # vertex id -> true; union of the Layers panel's currently-selected layers/shapes/groups (empty = no restriction, everything in scope)
var _texture_library: TextureLibrary  # marker-color -> recipe lookup; null = no textured faces
var _texture_baker: TextureBaker
var _gradient_baker: GradientBaker
## App-only viewing aid, set by editor_shell whenever the Layers panel's right-click-the-eye popup
## (ui/preview_alpha_popup.gd) changes a layer's or shape's preview alpha -- dims that one element's
## on-canvas render so a reference image underneath shows through. Absent key = 1.0 (no override).
## Session-only (never Settings-persisted) and never read by any exporter/baker -- it's a live-draw
## dim, not a LayerData/FaceData model property. Cleared on every document switch (clear_preview_alpha,
## called by editor_shell._refresh_for_document) since layer/face ids restart from 0/1 in every new
## AssetDocument -- a stale entry would otherwise silently re-apply to an unrelated element.
var _layer_preview_alpha: Dictionary[int, float] = {}
var _face_preview_alpha: Dictionary[int, float] = {}
var _textured_gradient_baker := TexturedGradientBaker.new()  # gradient-tint-over-texture composite, see features/textured_gradient_baker.gd
var _inner_edge_gradient_baker := InnerEdgeGradientBaker.new()  # INNER_EDGE raster bake, see features/inner_edge_gradient_baker.gd
var _vertex_color_baker := VertexColorBaker.new()  # mesh-vertex-color fill raster bake, see features/vertex_color_baker.gd
var _textured_vertex_color_baker := TexturedVertexColorBaker.new()  # vertex-color-tint-over-texture composite, see features/textured_vertex_color_baker.gd
## Per-face boundary polygon cache, `face id -> {sig, world, idx, rings, serial}`. A redraw runs on
## every mouse-motion event of every drag (see CLAUDE.md "The per-frame draw path must stay
## linear"), and building a curve-sampled face polygon is expensive twice over: sampling every
## bowed side, and the CPU ear-clipping triangulation `draw_colored_polygon` does internally on
## EVERY call (quadratic in the point count). Neither depends on pan, and the sample count is
## quantized (`_quantized_unit`) so ordinary zoom notches don't change it either — and since the art
## is drawn in WORLD space (see `_art_layer`), a curve-handle drag only rebuilds the ONE face whose
## `_face_signature` actually changed and nothing is ever re-projected. `serial` is the
## `_art_serial` the entry was last validated under (see `_face_entry_trusted`). Cleared on every
## document switch (face ids restart per AssetDocument) and pruned when a face is deleted.
var _face_poly_cache: Dictionary[int, Dictionary] = {}
## A face's resolved outline band(s) (FaceOutline.resolve), `face id -> {sig, world, idx}` where
## world/idx are ARRAYS (one entry per band -- a pinched loop or an INSIDE
## outline on a thin shape can legitimately produce several). Deliberately a THIRD cache, not a slot
## in `_face_poly_cache`: that one's points are traced by hover/selection/boundary-edge drawing,
## which must keep tracing the face's own plain loop, and an outline entry has a different shape
## entirely (N bands vs one loop). Each
## `world[i]` is already bridged (SvgFlatten.bridged_polygon) so a band's own hole (an annulus,
## e.g. a CENTER outline) draws as a real cutout. See .claude/docs/SHAPE_OUTLINES.md and
## `_outline_signature` for what is and is NOT in the cache key -- notably not outline_color, so a
## colour-only edit re-uses the geometry at zero cost. Same lifecycle as `_face_poly_cache`: cleared
## on document switch, pruned when a face is deleted.
var _outline_poly_cache: Dictionary[int, Dictionary] = {}
## A Line's resolved outline band(s) (FaceOutline.resolve_open), `line id -> {sig, world, idx}` --
## `_outline_poly_cache`'s shape verbatim, one band array per entry. Keyed by LINE
## id, a separate id space from face id, so this cannot share `_outline_poly_cache` (see
## .claude/docs/LINES.md). A Line has no separate "plain points" cache the way a face's fill does
## (`_face_poly_cache`): its hover/selection outline traces the CHAIN skeleton, computed fresh from
## `_line_world_points` -- bounded to the currently hovered/selected lines only (not every visible
## line every frame, unlike a face's fill points, which every visible face needs regardless of
## selection state), so caching it would buy nothing. Same lifecycle as `_outline_poly_cache`: cleared
## on document switch, pruned when a line is deleted.
var _line_poly_cache: Dictionary[int, Dictionary] = {}
## The SVG twin of `_face_poly_cache`, keyed by SvgNode id instead of face id, with the identical
## geometry-signature invalidation. Separate rather than shared because node
## ids and face ids come from different stores and would collide. Same lifecycle: cleared on every
## document switch, pruned when a node is deleted.
var _svg_poly_cache: Dictionary[int, Dictionary] = {}
## SVG node ids the last art pass actually filled -- the overlay outlines only these, so a node that
## is hidden, clipped away or merely still cached from an earlier frame never gets a highlight.
var _svg_drawn: Dictionary[int, bool] = {}
## The SVG kind's selection, injected by the shell the same way `_selection` is. Null for a canvas
## that was never given one (unit tests); the draw path simply skips highlighting then.
var _svg_selection: SvgSelection = null
## The SVG Filter panel's "Isolate" toggle -- ids listed here (the non-matches) are dimmed to
## SVG_FILTER_DIM in _draw_svg_tree. App-only view state, the same _face_preview_alpha precedent: no
## document field, no undo entry, excluded from export, cleared on every document switch.
const SVG_FILTER_DIM := 0.15
var _svg_filter_dim: Dictionary[int, bool] = {}
## The grid Filter panel's "Isolate" toggle -- face ids listed here (the non-matches) are dimmed to
## GRID_FILTER_DIM in _draw_faces_and_edges. App-only view state, the exact SVG_FILTER_DIM precedent
## above: no document field, no undo entry, excluded from export, cleared on every document switch.
## A SEPARATE channel from _face_preview_alpha -- that one is the Layers panel's own per-row preview
## alpha (CLAUDE.md "Layers panel per-row preview alpha"), a user-set value the filter must not
## clobber; the two multiply together in the draw path instead (see _draw_faces_and_edges).
const GRID_FILTER_DIM := 0.15
var _face_filter_dim: Dictionary[int, bool] = {}
## Focus Bench (.claude/docs/FOCUS_BENCH.md): while `_focus_dim_on`, every face NOT in `_focus_keep` draws at `_focus_dim_alpha`
## (Lines too). App-only view state, the _face_filter_dim precedent: its own channel so it multiplies with the others.
var _focus_keep: Dictionary[int, bool] = {}
var _focus_dim_alpha: float = 1.0
var _focus_dim_on: bool = false
## Focus Bench: shapes suggested for removal, outlined and filled red over the art (`set_warn_faces`).
var _warn_faces: Array[int] = []
## When true a resize never re-fits a bounded doc (Focus Bench frames its own view and syncs two panes).
var keep_view_on_resize: bool = false
## The live whole-shape-rewrite ghost, shared by ShapeSubtract (.claude/docs/SUBTRACT.md) and
## ShapeSimplify (.claude/docs/SIMPLIFY.md): the planned result regions, drawn as ghosts while
## either panel is open, and the real target faces they replace. ONE channel rather than one per
## feature, because the op pages that arm it are mutually exclusive by construction -- only
## one ghost can ever be armed. App-only view
## state, the exact GRID_FILTER_DIM precedent above: no document field, no undo entry, excluded
## from export, cleared on every document switch. A SEPARATE channel from _face_filter_dim -- the
## same reasoning that keeps _face_filter_dim out of _face_preview_alpha: the two panels are
## mutually exclusive, but reusing one channel would let either clobber the other's state.
##
## `_ghost_hidden` is a hard SKIP, not a dim: the ghost paints its replacement over the same
## pixels, so dimming the original would show both at once.
var _ghost_armed := false
var _ghost_rings: Array[PackedVector2Array] = []
var _ghost_colors := PackedColorArray()
var _ghost_hidden: Dictionary[int, bool] = {}
## ShapeSimplify's own IN-PLACE variant (.claude/docs/SIMPLIFY.md): the ghost draws each replaced
## face's ring at that face's own paint-order slot inside `_draw_faces_and_edges` (`_ghost_by_fid`
## maps a hidden fid to its ring index into `_ghost_rings`/`_ghost_indices`/`_ghost_colors`, all
## reused from the shared channel above), rather than as a separate translucent overlay pass --
## true z-order for free, and opaque like the real fill it stands in for. `_ghost_outlines` (each
## ring's UNbridged outer + holes) and the survivor dot arrays are the thin preview line + marker
## dots `_draw_shape_ghost` draws on top in this mode; Subtract's own translucent-overlay look is
## unchanged (it never sets this flag).
var _ghost_in_place := false
var _ghost_by_fid: Dictionary[int, int] = {}
## The Layer Outline panel's live preview (.claude/docs/LAYER_OUTLINES.md "The settings panel"): layer id ->
## indices into `_ghost_rings`/`_ghost_indices`/`_ghost_colors`, back to front, drawn at the BACK of that
## layer's face loop in `_draw_faces_and_edges` -- the exact z-slot `LayerOutline.apply` sends the real outline
## shapes to, so the art paints over the rim like the real thing. The layer's current outline faces are
## `_ghost_hidden` while it is armed. Reset by every other ghost setter.
var _ghost_layer_back: Dictionary[int, PackedInt32Array] = {}
## A selection's silhouette preview (`set_outline_selection_ghost`): the face the outline goes directly BEHIND, and the
## indices into `_ghost_rings` drawn there -- the slot `OutlineSilhouette.apply` mints the real shapes at. -1 = none.
var _ghost_behind_fid := -1
var _ghost_behind_rings := PackedInt32Array()
var _ghost_outlines: Array[PackedVector2Array] = []
## True when `_ghost_outlines` are OPEN polylines (Subtract Z draws only the edges a trim creates, not
## whole rings), drawn without closing back to their first point.
var _ghost_outlines_open := false
var _ghost_dots_smooth := PackedVector2Array()
var _ghost_dots_corner := PackedVector2Array()
## The whole-ASSET variant of the ghost (Fit Canvas, .claude/docs/FIT_CANVAS.md). `_ghost_exclusive`
## makes the rings the ONLY art the canvas draws -- the ghost is the finished asset at its new size,
## so the original geometry (fills, edges, handles, reference image) must not show under or over it.
## `_ghost_indices` are the rings' triangle lists, computed ONCE by the planner: a whole-document
## ghost is not "small" the way a Subtract/Simplify one is, so it must not pay ear clipping per redraw
## (CLAUDE.md "Face polygons are tessellated and triangulated once"). `_ghost_frame` is the target
## export frame in cells, outlined so the new canvas is visible around the art.
var _ghost_exclusive := false
var _ghost_indices: Array[PackedInt32Array] = []
var _ghost_frame := Rect2i()
## Mirror Shape's axis (.claude/docs/MIRROR.md), a dashed world-space segment drawn over an in-place
## ghost; equal ends mean none. Rides on the ghost channel: `clear_shape_ghost` drops it too.
var _ghost_axis_a := Vector2.ZERO
var _ghost_axis_b := Vector2.ZERO
## Similar Colors panel highlight: ids from checked (or hovered) suggestion groups, outlined over
## the art -- see _draw_svg_color_highlight. App-only view state, no document field, no undo entry,
## cleared on every document switch.
var _svg_color_highlight := PackedInt32Array()
var _show_svg_anchors := false
var _base_cell_px := BASE_CELL_PX
var _pan := Vector2(60, 60)
var _zoom := 1.0
var _cursor_cell := Vector2i.ZERO
var _cursor_screen := Vector2.ZERO
var _panning := false
var _dragging := false
var _middle_press_screen := Vector2.ZERO
var _middle_moved := false
var _middle_alt := false  # Alt was held when the middle button went down (or comes up) -- a different gesture

# Hover + mode (set by the active tool / shell; drive highlight drawing).
var _hover_kind := Picker.NONE
var _hover_id := -1
var _hover_preview_v: Dictionary[int, bool] = {}
var _hover_preview_e: Dictionary[int, bool] = {}
var _hover_preview_f: Dictionary[int, bool] = {}
## SVG-Nodes panel row hover -- the SVG kind's counterpart of `_hover_preview_f`. A single id since
## an SVG node has no separate connected-component notion; a hovered group highlights its whole
## subtree instead (see _draw_svg_tree), so no wider set needs collecting here.
var _svg_hover_id := -1
var _show_vertices := true
## ShapeSimplify's own preview aid (.claude/docs/SIMPLIFY.md): while its panel is open, the amber
## selected-face/edge/line outline is suppressed so the in-place ghost's own thin preview line and
## survivor dots are what the user actually reads, rather than an amber outline racing the ghost for
## attention on the very shape being previewed. Hover is untouched -- gates ONLY the `selected` half
## of `_draw_faces_and_edges`' face/Line outline, `_draw_one_edge`'s highlight, and the selected
## edges' pinned curve handles (`curve_handle_scope_ids`). App-only view
## state, cleared by the caller (editor_shell) on every panel close/Apply/Cancel/Esc/document switch
## the same way `_ghost_armed` itself is, not reset in `set_document` here.
var _selection_outline_hidden := false
var _tiling_preview := false  # draw 8 faint wrapped copies of the art around the tile (seam check)

# Tile Grid overlay: bold guide lines at every _tile_grid_scale cells (default off — a view
# preference, not document data; independent of the seamless-tiling preview above).
var _tile_grid_on := false
var _tile_grid_scale := SettingsKeys.DEFAULT_TILE_GRID_SCALE

# Tool-driven overlays (set by the active tool; drawn here).
var _box_active := false
## World (fractional cell) space, not cells: the grid tools set these from whole cells, but the SVG
## select tool marquees in float space. Storing floats serves both.
var _box_a := Vector2.ZERO
var _box_b := Vector2.ZERO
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

# Line preview: the Line tool's in-progress open-path ghost (chain points, grid-space, plus the
# outline fields that resolve them to a band via FaceOutline.resolve_open), drawn before the Line is
# committed. See .claude/docs/LINES.md.
var _line_preview := false
var _line_pts: PackedVector2Array = PackedVector2Array()
var _line_preview_width := 1.0
var _line_preview_join := FaceData.OutlineJoin.MITER
var _line_preview_cap := LineData.LineCap.BUTT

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
# Edges whose handle(s) stay shown/grabbable no matter what the cursor is over -- the current EDGE
# selection, pushed by EditTool. Hovering some *other* curve swaps `_handle_edge_id` out from under
# a selected edge, so pinning the selection separately is what keeps its handles on screen.
var _handle_pinned_ids: Array[int] = []

# Gradient handle overlay: the one face (if any) whose gradient axis handles are shown/grabbable
# right now — set by the Paint tool while hovering/dragging a gradient-filled face.
var _gradient_handle_face_id := -1
# Both persisted via Settings, seeded by editor_shell from the Gradient panel's own two checkboxes
# (see ui/gradient_panel.gd) -- rest alpha and whether cursor approach may override it, see
# _gradient_handle_approach_alpha.
var _gradient_handles_fully_transparent := false
var _gradient_handles_transparent_on_approach := false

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

# Handle alignment guide overlay: the same Figma-style smart-snap idea as above, scoped to a single
# curve bend handle or gradient axis handle drag (EditTool.Mode.CURVE / GradientHandleTool) -- see
# HandleAlign.snap. Candidates are raw world points (other handles of the same kind in the same
# shape), not vertex ids, since a curve/gradient handle position isn't a VertexStore entry -- no
# own-shape/outside color split either, candidates are already pre-scoped to "same shape."
var _handle_align_has_x := false
var _handle_align_x := 0.0
var _handle_align_has_y := false
var _handle_align_y := 0.0
var _handle_align_highlight: Array[Vector2] = []

# View Options panel prefs (user display toggles, independent of tool/mode; persisted via Settings
# in editor_shell — CanvasView itself never touches Settings, same convention as _tile_grid_on).
var _pref_grid := true
var _pref_edges := true
var _show_edge_wire := false  # tool-driven half of edge_wire_visible(), AND-gated with _pref_edges
var _wire_path_count := 0  # wireframe polylines the last art pass recorded (test seam, view_wire_path_count)
var _pref_seams := false  # false: the wireframe dims compound seams (set_pref_seams)
var _wire_seam_count := 0  # dimmed seam polylines the last art pass recorded (test seam, view_wire_seam_count)
var _wire_seams: Dictionary[int, PackedInt32Array] = {}  # _wire_seam_sides' result, cached per _wire_seams_serial
var _wire_seams_serial := -1
var _pref_curve_handles := true
var _pref_vertices := false  # AND-gated with the tool-driven _show_vertices above
var _pref_decimal_grid := true  # AND-gated with _decimal_grid_capable below, same idiom

# Decimal sub-grid: pushed by editor_shell after every tool/mode switch (same idiom as
# set_show_vertices) -- true iff Edit tool is active in Vertex/Edge/Face/Shape mode (Curve excluded,
# its handles always snap to 0.1 unconditionally already). The overlay/drag-precision itself is
# gated further by the user's persisted View Options toggle -- see decimal_grid_visible().
var _decimal_grid_capable := false

# Stray geometry no shape owns (OrphanScan) -- vertex/edge id -> true, refreshed by editor_shell after
# every model change. Drawn red over everything else, but only while `_orphan_highlight_capable`
# (pushed with the tool/mode: Edit tool in Vertex or Edge mode), so it never clutters the art modes.
var _orphan_vertices: Dictionary[int, bool] = {}
var _orphan_edges: Dictionary[int, bool] = {}
var _orphan_highlight_capable := false

## The canvas draws in five retained layers, children of this control in paint order, so a change
## repaints only what it touches:
##   _backdrop_layer -- screen space: background, grid, decimal grid, reference image.
##   _art_layer      -- WORLD space (grid cells): every fill -- faces, outlines, Lines, SVG nodes,
##                      tiling ghosts, the in-place and whole-asset ghosts. Its node transform IS the
##                      view (position = pan, scale = px per cell), so a pan or a zoom notch only moves
##                      it: nothing is re-recorded, re-projected or re-submitted. It re-records when
##                      the art itself may have changed (any `queue_redraw()` on this control), when
##                      the curve sample unit changes (`_sync_art_view`), or when the view leaves the
##                      region it was recorded for (`_art_cull`).
##   _outline_layer  -- screen space: hover/selection outlines and edge highlights.
##   _handles_layer  -- screen space: every vertex handle, minus hover styling -- it repaints on a
##                      selection/view/document change but NOT on a hover, which in Vertex mode on a
##                      big asset meant thousands of handles per mouse move.
##   _overlay_layer  -- screen space: the hovered handle, curve/gradient handles, previews, guides --
##                      everything that follows the cursor.
## `queue_redraw()` on this control keeps its old meaning ("anything may have changed") and repaints
## all of them -- this control's own `_draw()` draws nothing, it only fans the request out. Pan/zoom go
## through `_queue_view_redraw()`, selection/focus/tool state through `_queue_overlay_redraw()` and
## cursor/hover through `_queue_hover_redraw()`, the paths that skip the art.
var _backdrop_layer: _Layer
var _art_layer: _Layer
var _outline_layer: _Layer
var _handles_layer: _Layer
var _overlay_layer: _Layer
## The layer the current draw pass targets: every `_ci.draw_*` call in this file lands on it. Only
## valid inside one of the `_draw_*_pass` functions.
var _ci: CanvasItem = self
## Bumped on every full invalidation and every sample-unit change: a cache entry stamped with the
## current serial was validated since the last possible geometry change, so the overlay may trust it
## without recomputing its signature (`_face_entry_trusted`).
var _art_serial := 0
## World rect the art layer was last recorded for (faces whose corners miss it were skipped). Wider
## than `_cull_rect` so ordinary panning/zooming stays inside it -- see `_art_view_valid`.
var _art_cull := Rect2()
## The curve sample unit (screen px per cell, a power of two) every tessellation cache is keyed on
## -- see `_quantized_unit`. Sticky: it follows zoom IN at once (finer samples), but zooming OUT
## keeps the finer tessellation until the zoom has dropped `SAMPLE_UNIT_SLACK`x below it, so a
## wheel sweep back and forth does not re-tessellate every face at every doubling.
var _sample_unit := 0.0
const SAMPLE_UNIT_SLACK := 4.0
## The selection's highlight paths (see `_ensure_selection_highlight`): world-space polylines with
## their bboxes, colours and SCREEN-px widths, valid while `_hl_key` matches. `_sel_rev` counts
## selection changes (SelectionModel has no revision of its own).
var _hl_paths: Array[PackedVector2Array] = []
var _hl_boxes: Array[Rect2] = []
var _hl_colors := PackedColorArray()
var _hl_widths := PackedFloat32Array()
var _hl_key := Vector4i(-1, -1, -1, -1)
var _sel_rev := 0
## The hovered faces' compound seam edges (`_hover_seam_edges`), valid while `_hover_seams_key`
## ([art serial, sorted hovered ids]) matches.
var _hover_seams: Dictionary[int, bool] = {}
var _hover_seams_key: Array = []
## FACE PICK MODE (.claude/docs/TARGET_PICK.md): while armed the canvas takes a left press as "this shape is
## the target" and emits `face_picked` INSTEAD of `pointer_pressed`, so no tool ever sees the gesture
## (ToolController would clear the selection on a miss, EditTool would select/drag or fill an enclosed
## loop). `_pick_swallow_release` owes the press its release even after the mode ended on that press, and
## `_pick_latch_until_msec` swallows the second press of a fast double-click for the same reason.
## App-only view state, cleared by set_document.
const PICK_DOUBLE_CLICK_LATCH_MSEC := 500
var _face_pick_mode := false
var _pick_swallow_release := false
var _pick_latch_until_msec := 0
## The target shape(s) of an armed op, outlined green over the art (`set_target_faces`): a list because
## Subtract's cutter is a whole compound. `_target_seams` is their compound seam edges, valid while
## `_target_seams_key` ([art serial, ids]) matches -- `_hover_seams`' own idiom.
var _target_faces: Array[int] = []
var _target_seams: Dictionary[int, bool] = {}
var _target_seams_key: Array = []
## Per-face bake polygon (see `_bake_polygon`), `face id -> {sig, pts}`.
var _bake_poly_cache: Dictionary[int, Dictionary] = {}
const BAKE_SAMPLE_UNIT := 64.0
var _edge_pts_cache: Dictionary[int, PackedVector2Array] = {}
var _edge_pts_serial := -1
## Vertex-handle gate cache (see `_vertex_gate`) and the edit-focus revision it is keyed on.
var _vtx_gate: Dictionary[int, bool] = {}
var _vtx_locked: Dictionary = {}
var _vtx_gate_key := Vector3i(-1, -1, -1)
var _focus_rev := 0


## One retained draw layer (see `_backdrop_layer`): a plain Node2D child whose `_draw` hands itself
## back to the canvas's pass function, so all drawing code stays in CanvasView and writes to `_ci`.
class _Layer extends Node2D:
	var pass_fn: Callable

	func _init(fn: Callable) -> void:
		pass_fn = fn

	func _draw() -> void:
		pass_fn.call(self)


func _init() -> void:
	_backdrop_layer = _Layer.new(_draw_backdrop_pass)
	_art_layer = _Layer.new(_draw_art_pass)
	_outline_layer = _Layer.new(_draw_outline_pass)
	_handles_layer = _Layer.new(_draw_handles_pass)
	_overlay_layer = _Layer.new(_draw_overlay_pass)
	for layer: _Layer in [_backdrop_layer, _art_layer, _outline_layer, _handles_layer, _overlay_layer]:
		add_child(layer, false, INTERNAL_MODE_FRONT)


func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED  # so a textured face's UVs (which can run past 1.0) tile


## Wires a TextureLibrary + TextureBaker so a painted face whose fill matches a registered marker
## color renders the recipe's baked procedural pattern instead of a flat fill — see CLAUDE.md
## "Texturized colors". Redraws once a background bake lands (TextureBaker.baked) -- this ALSO
## covers TexturedGradientBaker/TexturedVertexColorBaker now (2026-08-19 (9)): both compose
## synchronously off `TextureBaker.get_texture`'s own cache, so once the underlying neutral pattern
## bake this signal announces lands, the very next redraw naturally re-polls and composites, same
## frame -- neither needs its own separate `baked` signal/redraw wiring any more.
func set_texture_resolver(library: TextureLibrary, baker: TextureBaker) -> void:
	if _texture_baker != null and _texture_baker.baked.is_connected(_on_texture_baked):
		_texture_baker.baked.disconnect(_on_texture_baked)
	_texture_library = library
	_texture_baker = baker
	if _texture_baker != null:
		_texture_baker.baked.connect(_on_texture_baked)
	_textured_gradient_baker.set_baker(baker)
	_textured_vertex_color_baker.set_baker(baker)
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


## See _layer_preview_alpha's doc -- forwarded from editor_shell's PreviewAlphaPopup handler.
func set_layer_preview_alpha(layer_id: int, alpha: float) -> void:
	if is_equal_approx(alpha, 1.0):
		_layer_preview_alpha.erase(layer_id)
	else:
		_layer_preview_alpha[layer_id] = alpha
	queue_redraw()


## See _face_preview_alpha's doc -- forwarded from editor_shell's PreviewAlphaPopup handler.
func set_face_preview_alpha(face_id: int, alpha: float) -> void:
	if is_equal_approx(alpha, 1.0):
		_face_preview_alpha.erase(face_id)
	else:
		_face_preview_alpha[face_id] = alpha
	queue_redraw()


## Seeds PreviewAlphaPopup's starting slider position -- CanvasView is the sole source of truth for
## the current value (LayersPanel only mirrors it for eye-icon drawing, see its own doc).
func get_layer_preview_alpha(layer_id: int) -> float:
	return _layer_preview_alpha.get(layer_id, 1.0)


func get_face_preview_alpha(face_id: int) -> float:
	return _face_preview_alpha.get(face_id, 1.0)


## Clears both preview-alpha maps -- called whenever the shell adopts a new document (see
## editor_shell._refresh_for_document). Layer/face ids restart from 0/1 in every new AssetDocument
## (LayerStore/FaceStore each own an independent _next_id counter), so a stale entry keyed by a
## small id would otherwise silently re-apply to an unrelated element in the newly opened asset.
func clear_preview_alpha() -> void:
	_layer_preview_alpha.clear()
	_face_preview_alpha.clear()


## Dims every id in `ids` (the SVG Filter panel's non-matches) while Isolate is on -- see
## SVG_FILTER_DIM's doc comment. `ids` replaces whatever was set before.
func set_svg_filter_dim(ids: PackedInt32Array) -> void:
	_svg_filter_dim.clear()
	for id in ids:
		_svg_filter_dim[id] = true
	queue_redraw()


func clear_svg_filter_dim() -> void:
	if _svg_filter_dim.is_empty():
		return
	_svg_filter_dim.clear()
	queue_redraw()


## Dims every id in `ids` (the grid Filter panel's non-matches) while Isolate is on -- see
## GRID_FILTER_DIM's doc comment. `ids` replaces whatever was set before.
func set_face_filter_dim(ids: PackedInt32Array) -> void:
	_face_filter_dim.clear()
	for id in ids:
		_face_filter_dim[id] = true
	queue_redraw()


## Focus Bench: draws every face outside `keep` (and every Line) at `alpha` -- the focus shapes stay fully visible.
func set_focus_dim(keep: PackedInt32Array, alpha: float) -> void:
	_focus_keep.clear()
	for id in keep:
		_focus_keep[id] = true
	_focus_dim_alpha = clampf(alpha, 0.0, 1.0)
	_focus_dim_on = true
	queue_redraw()


func clear_focus_dim() -> void:
	if not _focus_dim_on:
		return
	_focus_dim_on = false
	_focus_keep.clear()
	queue_redraw()


## Test seam: whether the Focus Bench dim is armed, and the alpha a face outside the focus draws at.
func focus_dim_alpha() -> float:
	return _focus_dim_alpha if _focus_dim_on else 1.0


## Focus Bench: outlines `fids` red over the art (shapes suggested for removal). Replaces whatever was set before.
func set_warn_faces(fids: Array[int]) -> void:
	if fids == _warn_faces:
		return
	_warn_faces.assign(fids)
	_queue_overlay_redraw()


func clear_warn_faces() -> void:
	if _warn_faces.is_empty():
		return
	_warn_faces = []
	_queue_overlay_redraw()


## Test seam: the shapes currently outlined red.
func warn_faces() -> Array[int]:
	return _warn_faces


func clear_face_filter_dim() -> void:
	if _face_filter_dim.is_empty():
		return
	_face_filter_dim.clear()
	queue_redraw()


## Arms the shape-replacement ghost, shared by every grid op that previews a whole-shape rewrite
## before committing it (ShapeSubtract, ShapeSimplify). `rings` is one ALREADY-BRIDGED world-space
## polygon per planned region, index-parallel
## (a plain ring, or an outline-style keyhole of its outer + holes),
## with `colors`. `outlines`, when given, are the TRUE rings (outers and holes, unbridged) the thin line
## traces instead of each keyholed ring -- which would draw its bridge slit. `hidden_fids` are the real
## target faces whose whole per-face draw is skipped for the duration. Needs its own queue_redraw() -- the canvas otherwise repaints only off
## `_doc.changed` (see set_document), which a preview never emits.
func set_shape_ghost(rings: Array[PackedVector2Array], colors: PackedColorArray, hidden_fids: PackedInt32Array,
		outlines: Array[PackedVector2Array] = []) -> void:
	_ghost_armed = true
	_ghost_exclusive = false  # one shared channel -- a per-shape ghost ends any whole-asset one
	_ghost_in_place = false
	_ghost_rings = rings
	_ghost_colors = colors
	_ghost_hidden.clear()
	for fid in hidden_fids:
		_ghost_hidden[fid] = true
	_ghost_by_fid.clear()
	_clear_ghost_slots()
	_ghost_outlines = outlines
	_ghost_outlines_open = false
	_ghost_dots_smooth = PackedVector2Array()
	_ghost_dots_corner = PackedVector2Array()
	queue_redraw()


## ShapeSimplify's own IN-PLACE variant of `set_shape_ghost` (see `_ghost_in_place`'s own doc
## comment): each ring draws at its real face's own paint-order slot inside `_draw_faces_and_edges`
## instead of as a separate translucent pass, so a back shape's ghost can never paint over a front
## shape's real fill. `rings`/`colors`/`indices` are index-parallel to `ring_fids` (each ring's own
## fid, `indices` its pre-triangulated fill), `hidden_fids` the real faces to hard-skip (a ring's own
## fid), `outlines` the unbridged rings the thin
## preview line traces, and `dots_smooth`/`dots_corner` every survivor's world position for the
## preview's own marker dots. `outlines_open` draws `outlines` as open polylines rather than
## closed rings.
func set_shape_ghost_in_place(rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], ring_fids: PackedInt32Array, hidden_fids: PackedInt32Array,
		outlines: Array[PackedVector2Array], dots_smooth: PackedVector2Array,
		dots_corner: PackedVector2Array, outlines_open: bool = false) -> void:
	_ghost_armed = true
	_ghost_exclusive = false
	_ghost_in_place = true
	_ghost_rings = rings
	_ghost_colors = colors
	_ghost_indices = indices
	_ghost_by_fid.clear()
	_clear_ghost_slots()
	for i in ring_fids.size():
		_ghost_by_fid[int(ring_fids[i])] = i
	_ghost_hidden.clear()
	for fid in hidden_fids:
		_ghost_hidden[fid] = true
	_ghost_outlines = outlines
	_ghost_outlines_open = outlines_open
	_ghost_dots_smooth = dots_smooth
	_ghost_dots_corner = dots_corner
	_ghost_axis_a = Vector2.ZERO
	_ghost_axis_b = Vector2.ZERO
	queue_redraw()


## Drops the layer-back and the behind-a-face ghost slots (every ghost setter resets both).
func _clear_ghost_slots() -> void:
	_ghost_layer_back.clear()
	_ghost_behind_fid = -1
	_ghost_behind_rings = PackedInt32Array()


## The Layer Outline preview (see `_ghost_layer_back`): `rings`/`colors`/`indices` are index-parallel and
## already back to front (outermost ring first, `OutlineGhost.build`'s order), world-space outlines with
## their own pre-triangulated fills; `hidden_fids` are the layer's current outline faces, skipped while the
## ghost stands in for them. An in-place ghost, so `_draw_shape_ghost` only adds its (empty) outlines.
func set_layer_outline_ghost(layer_id: int, rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], hidden_fids: PackedInt32Array) -> void:
	_ghost_armed = true
	_ghost_exclusive = false
	_ghost_in_place = true
	_ghost_rings = rings
	_ghost_colors = colors
	_ghost_indices = indices
	_ghost_by_fid.clear()
	_ghost_hidden.clear()
	for fid in hidden_fids:
		_ghost_hidden[fid] = true
	_ghost_outlines = []
	_ghost_outlines_open = false
	_ghost_dots_smooth = PackedVector2Array()
	_ghost_dots_corner = PackedVector2Array()
	_ghost_axis_a = Vector2.ZERO
	_ghost_axis_b = Vector2.ZERO
	var back := PackedInt32Array()
	for i in rings.size():
		back.append(i)
	_clear_ghost_slots()
	_ghost_layer_back = {layer_id: back}
	queue_redraw()


## A selection's silhouette preview: `rings`/`colors`/`indices` as `set_layer_outline_ghost` takes them (back to front, the
## outermost ring first), drawn directly BEHIND the face `anchor_fid` -- exactly where `OutlineSilhouette.apply` places the
## real shapes -- or, with no anchor (-1: a Lines-only selection), at the back of `host_layer`. Nothing is hidden: a
## selection's silhouette replaces no existing shape.
func set_outline_selection_ghost(anchor_fid: int, host_layer: int, rings: Array[PackedVector2Array],
		colors: PackedColorArray, indices: Array[PackedInt32Array]) -> void:
	set_layer_outline_ghost(host_layer, rings, colors, indices, PackedInt32Array())
	if anchor_fid == -1:
		return
	_ghost_behind_rings = _ghost_layer_back.get(host_layer, PackedInt32Array())
	_ghost_behind_fid = anchor_fid
	_ghost_layer_back.clear()


## Adds Mirror Shape's axis (world space, `a` to `b`) to the armed in-place ghost -- set it AFTER
## `set_shape_ghost_in_place`, which resets it.
func set_ghost_axis(a: Vector2, b: Vector2) -> void:
	_ghost_axis_a = a
	_ghost_axis_b = b
	_queue_overlay_redraw()


## Test seam: the armed ghost axis as [a, b].
func ghost_axis() -> PackedVector2Array:
	return PackedVector2Array([_ghost_axis_a, _ghost_axis_b])


## Arms the whole-asset ghost (see `_ghost_exclusive`): `rings` are flat world-space polygons in TRUE
## paint order with their own alpha baked into `colors`, `indices` their precomputed triangle lists,
## `frame` the target export frame in cells. Shares the one ghost channel, so `clear_shape_ghost`
## disarms it and `has_shape_ghost` sees it.
func set_asset_ghost(rings: Array[PackedVector2Array], colors: PackedColorArray,
		indices: Array[PackedInt32Array], frame: Rect2i) -> void:
	_ghost_armed = true
	_ghost_exclusive = true
	_ghost_in_place = false
	_ghost_rings = rings
	_ghost_colors = colors
	_ghost_indices = indices
	_ghost_frame = frame
	_ghost_hidden.clear()
	_clear_ghost_slots()
	queue_redraw()


func clear_shape_ghost() -> void:
	if not _ghost_armed:
		return
	_ghost_armed = false
	_ghost_exclusive = false
	_ghost_in_place = false
	_ghost_rings = []
	_ghost_colors = PackedColorArray()
	_ghost_indices = []
	_ghost_frame = Rect2i()
	_ghost_hidden.clear()
	_ghost_by_fid.clear()
	_clear_ghost_slots()
	_ghost_outlines = []
	_ghost_outlines_open = false
	_ghost_dots_smooth = PackedVector2Array()
	_ghost_dots_corner = PackedVector2Array()
	_ghost_axis_a = Vector2.ZERO
	_ghost_axis_b = Vector2.ZERO
	queue_redraw()


## Test seam, has_dup_scale_preview()'s own convention.
func has_shape_ghost() -> bool:
	return _ghost_armed


## Arms the Similar Colors panel's outline highlight (see _draw_svg_color_highlight) -- an
## empty array clears it. Replaces whatever was set before.
func set_svg_color_highlight(ids: PackedInt32Array) -> void:
	_svg_color_highlight = ids
	_queue_overlay_redraw()


func clear_svg_color_highlight() -> void:
	if _svg_color_highlight.is_empty():
		return
	_svg_color_highlight = PackedInt32Array()
	_queue_overlay_redraw()


## Arms or disarms FACE PICK MODE (see `_face_pick_mode`): a crosshair, and the next left press on a shape
## is a pick. Hover is cleared both ways -- the tools' own hover must not linger under the pick's.
func set_face_pick_mode(on: bool) -> void:
	if on == _face_pick_mode:
		return
	_face_pick_mode = on
	mouse_default_cursor_shape = Control.CURSOR_CROSS if on else Control.CURSOR_ARROW
	clear_hover_preview()
	clear_hover()


func is_face_pick_mode() -> bool:
	return _face_pick_mode


## Outlines `fids` in the TARGET colour over the art -- the main shape of an armed op. An empty list
## clears it. Replaces whatever was set before.
func set_target_faces(fids: Array[int]) -> void:
	if fids == _target_faces:
		return
	_target_faces.assign(fids)
	_queue_overlay_redraw()


func clear_target_faces() -> void:
	if _target_faces.is_empty():
		return
	_target_faces = []
	_queue_overlay_redraw()


## Test seam: the shapes currently outlined as the target.
func target_faces() -> Array[int]:
	return _target_faces


func set_document(doc: AssetDocument) -> void:
	if _doc != null and _doc.changed.is_connected(_on_doc_changed):
		_doc.changed.disconnect(_on_doc_changed)
	_doc = doc
	set_face_pick_mode(false)  # a pick is scoped to the document it was armed against, face ids restart
	_pick_swallow_release = false
	_target_faces = []
	_face_poly_cache.clear()  # face ids restart from 1 in every AssetDocument — a stale entry would draw the wrong shape
	_bake_poly_cache.clear()
	_outline_poly_cache.clear()  # same reason
	_line_poly_cache.clear()  # line ids restart from 1 too -- same reason
	_svg_poly_cache.clear()  # same reason: SvgNode ids restart per document too
	_svg_filter_dim.clear()  # SvgNode ids restart per document too, same reason as the caches above
	_svg_color_highlight = PackedInt32Array()  # same reason -- ids restart per document too
	_face_filter_dim.clear()  # face ids restart from 1 in every AssetDocument too, same reason
	_focus_keep.clear()  # same reason
	_focus_dim_on = false
	_warn_faces = []
	_ghost_armed = false  # a ghost plan is scoped to the document it was armed against
	_ghost_exclusive = false
	_ghost_in_place = false
	_ghost_rings = []
	_ghost_colors = PackedColorArray()
	_ghost_indices = []
	_ghost_frame = Rect2i()
	_ghost_hidden.clear()
	_ghost_by_fid.clear()
	_clear_ghost_slots()
	_ghost_outlines = []
	_ghost_outlines_open = false
	_ghost_dots_smooth = PackedVector2Array()
	_ghost_dots_corner = PackedVector2Array()
	_ghost_axis_a = Vector2.ZERO
	_ghost_axis_b = Vector2.ZERO
	_orphan_vertices.clear()  # vertex/edge ids restart per document too -- the shell re-pushes the new doc's scan
	_orphan_edges.clear()
	_art_serial += 1  # every cached polygon and highlight path belongs to the old document
	_svg_drawn.clear()
	if _doc != null:
		_doc.changed.connect(_on_doc_changed)
	queue_redraw()


## Every document mutation: the geometry may have moved, so no cached polygon may be trusted without
## re-checking its signature (`_face_entry_trusted`) -- bumped here, synchronously, rather than only
## when the deferred redraw lands, so an overlay repaint that happens to run first cannot read one.
func _on_doc_changed() -> void:
	_art_serial += 1
	queue_redraw()


## Injects the SVG kind's node selection, so the art pass can outline what is picked. Mirrors
## set_selection; both are set once by EditorShell.
func set_svg_selection(sel: SvgSelection) -> void:
	if _svg_selection != null and _svg_selection.changed.is_connected(_queue_overlay_redraw):
		_svg_selection.changed.disconnect(_queue_overlay_redraw)
	_svg_selection = sel
	if _svg_selection != null:
		_svg_selection.changed.connect(_queue_overlay_redraw)  # outlines only -- see _draw_svg_overlays
	queue_redraw()


func set_selection(sel: SelectionModel) -> void:
	if _selection != null and _selection.changed.is_connected(_on_selection_changed):
		_selection.changed.disconnect(_on_selection_changed)
	_selection = sel
	if _selection != null:
		# Selection draws nothing into the art (outlines, edge highlights and handles are all the
		# overlay's), so a click never re-records it.
		_selection.changed.connect(_on_selection_changed)
	queue_redraw()


## The Layers panel's current selection, resolved into every vertex of every selected layer/shape/
## Line, unioned together (`LayerRowsController.on_panel_selection_changed` recomputes and calls this on
## every LayersPanel.panel_selection_changed) -- vertex handles, the Edge/Curve wireframe
## (`_wire_in_focus`) and, via `is_in_edit_scope`, edit interaction are scoped to this set; empty
## means nothing is selected in the panel, so there's no restriction at all (see
## `_vertex_in_edit_scope`). A shape row contributes the shape itself, never the cluster of shapes
## sharing a vertex with it (`PanelSelection.resolve`).
func set_edit_focus(vertex_ids: Array[int]) -> void:
	var next: Dictionary[int, bool] = {}
	for vid in vertex_ids:
		next[vid] = true
	var changed := not _same_keys(next, _edit_focus_vertices)
	_edit_focus_vertices = next
	_focus_rev += 1
	_focus_redraw(changed)


## Read counterpart of set_edit_focus -- EditorShell captures this into each undo entry so a restore
## can put the same focus scope back (and, just as importantly, overwrite ids the restore killed).
func edit_focus_ids() -> Array[int]:
	var out: Array[int] = []
	for vid in _edit_focus_vertices:
		out.append(int(vid))
	return out


func clear_edit_focus() -> void:
	if _edit_focus_vertices.is_empty():
		return
	_edit_focus_vertices.clear()
	_focus_rev += 1
	_focus_redraw(true)


## Keeps a freshly-minted vertex (e.g. Vertex/Edge mode's edge-split insert) inside the active edit
## focus -- `_edit_focus_vertices` is a snapshot resolved before the insert, so it wouldn't otherwise
## know the new id belongs to the same focused shape. No-op when focus is empty (unrestricted --
## adding one id there would wrongly narrow scope down to just it).
func add_edit_focus_vertex(vid: int) -> void:
	if _edit_focus_vertices.is_empty():
		return
	var added := not _edit_focus_vertices.has(vid)
	_edit_focus_vertices[vid] = true
	_focus_rev += 1
	_focus_redraw(added)


## Repaints after the edit focus moved: always the screen-space layers (handles, outlines), and the ART
## too when it reads the focus -- the wireframe records only the in-focus shapes (`_wire_in_focus`) -- and
## the id set really changed. Full `queue_redraw()` because the art is the state's reader (the
## retained-layer rule, CANVAS_PERFORMANCE.md); without the wireframe a Vertex-mode pick never re-records it.
func _focus_redraw(changed: bool) -> void:
	if changed and edge_wire_visible():
		queue_redraw()
	else:
		_queue_overlay_redraw()


## Whether `a` and `b` hold exactly the same keys.
static func _same_keys(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a:
		if not b.has(k):
			return false
	return true


func get_zoom() -> float:
	return _zoom


## Sets zoom directly, with no screen-anchor pivot (pan is left exactly as-is) — unlike
## `zoom_at`'s mouse-wheel pivot-and-reflow. Used when a bounded (tile_period>0) canvas's grid
## itself is resized: the document's content was already rescaled by the same ratio, so keeping pan
## unchanged and just compensating zoom preserves the on-screen appearance/panel size exactly.
func set_zoom(z: float) -> void:
	_zoom = clampf(z, MIN_ZOOM, MAX_ZOOM)
	_queue_view_redraw()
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
	_queue_view_redraw()


## The world (grid-cell) point at the centre of this control -- with `get_zoom`, the whole view in a form that survives a
## pane resize (Focus Bench syncs its two canvases through it, `set_view_center`).
func view_center_cell() -> Vector2:
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return Vector2.ZERO
	return (size * 0.5 - _pan) / unit


## Puts world point `center_cell` at the centre of this control at `zoom`; emits `view_changed` once.
func set_view_center(center_cell: Vector2, zoom: float) -> void:
	_zoom = clampf(zoom, MIN_ZOOM, MAX_ZOOM)
	_pan = size * 0.5 - center_cell * _base_cell_px * _zoom
	_queue_view_redraw()
	view_changed.emit()


## Frames world rectangle `world_rect` (grid cells) in `host_size`, padded by `margin_cells` on every side: the tighter
## axis wins, the rect ends up centred. A degenerate rect frames a nominal span instead.
func frame_rect(host_size: Vector2, world_rect: Rect2, margin_cells: float = 1.0) -> void:
	if _base_cell_px <= 0.0 or host_size.x <= 0.0 or host_size.y <= 0.0:
		return
	var span := world_rect.grow(maxf(margin_cells, 0.0)).size
	span = Vector2(maxf(span.x, 1.0), maxf(span.y, 1.0))
	_zoom = clampf(minf(host_size.x / (span.x * _base_cell_px), host_size.y / (span.y * _base_cell_px)),
		MIN_ZOOM, MAX_ZOOM)
	_pan_to_bounds_center(host_size, world_rect)
	_queue_view_redraw()
	view_changed.emit()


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
	_queue_view_redraw()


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
## the doc's actual content bounding box (ExportBounds.compute — already padded for outline width/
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
	_queue_view_redraw()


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
		if not keep_view_on_resize:
			fit_to_available(size)
		_queue_view_redraw()  # a freeform doc keeps its pan/zoom, but the visible rect still grew or shrank


func cursor_cell() -> Vector2i:
	return _cursor_cell


## The cursor position in continuous grid-space (cells, fractional) — used by bucket-fill so the
## fill point is the real click location, not the snapped cell (which can land on an edge/corner).
func cursor_world() -> Vector2:
	return _screen_to_world(_cursor_screen)


## Test seam: the world-space (grid cells, fractional) point under an arbitrary screen position.
func view_screen_to_world(screen: Vector2) -> Vector2:
	return _screen_to_world(screen)


## Test seam: places the cursor at a world (fractional cell) point, so a tool that reads
## cursor_world() -- which every float-space tool does -- can be driven headlessly.
func set_cursor_world_for_test(world: Vector2) -> void:
	_cursor_screen = _world_screen(world)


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
## corners, or curve-sampled per `_doc.curved_faces`). Passing the face's own id exercises the real
## draw path's `_face_poly_cache` (that's what `tools/bench_draw.gd` times); the default -1 samples
## fresh, which is what an assertion about the geometry itself wants.
func view_face_points(f: FaceData, fid: int = -1) -> PackedVector2Array:
	return _face_points(f, fid)


## Test seam: the screen-space outline band(s) `_draw_face_outline` would fill for `f` right now,
## going through the real `_outline_poly_cache` (so a test can assert on invalidation, exactly like
## `view_face_points` for the fill). One entry per resolved band; empty if `f` has no outline. `group`
## is a compound's members outlined together with `f` as anchor (`CompoundOutline`).
func view_outline_points(f: FaceData, fid: int, group: Array = []) -> Array:
	if not f.has_outline():
		return []
	return _project_list(_outline_entry(f, fid, group)["world"])


## Test seam: `view_outline_points`'s Line twin, going through the real `_line_poly_cache`.
func view_line_points(l: LineData, lid: int) -> Array:
	if not l.has_outline():
		return []
	return _project_list(_line_entry(l, lid)["world"])


## Test seam: the screen-space CHAIN skeleton (not the band) `lid`'s hover/selection outline would
## trace right now -- see `_draw_faces_and_edges`'s own "loop, not outline" comment.
func view_line_skeleton_points(l: LineData) -> PackedVector2Array:
	return _project_world(_line_world_points(l))


## Test seam: the screen-space polygons `_draw_svg_tree` would fill for SVG node `id` right now,
## going through the real cache (so a test can assert on invalidation, not just geometry). Empty for
## an unknown id or a document that is not the SVG kind.
func view_svg_polygons(id: int) -> Array:
	if _doc == null or not _doc.is_svg():
		return []
	var tree := _doc.svg
	var node := tree.get_node(id)
	if node == null:
		return []
	# Sourced from draw_list rather than world_transform alone so the clip state matches what the
	# real art pass would use -- a node clipped away entirely draws nothing and must report nothing.
	for entry in tree.draw_list():
		if int(entry["id"]) == id:
			return _project_list(_svg_entry(node, entry["xform"], id,
				entry.get("clip", [] as Array[PackedVector2Array]),
				bool(entry.get("clipped", false)))["world"])
	return []


## Test seam: how many nodes currently hold a cached tessellation -- lets a test observe pruning and
## cache reuse, which is otherwise invisible.
func view_svg_cache_size() -> int:
	return _svg_poly_cache.size()


# --- Tool overlay setters ---------------------------------------------------
## The entity to highlight under the cursor (kind = SelectionModel.Kind or Picker.NONE).
func set_hover(kind: int, id: int) -> void:
	if kind == _hover_kind and id == _hover_id:
		return
	_hover_kind = kind
	_hover_id = id
	_queue_hover_redraw()
	hover_changed.emit(kind, id)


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
	_queue_hover_redraw()


func clear_hover_preview() -> void:
	if _hover_preview_v.is_empty() and _hover_preview_e.is_empty() and _hover_preview_f.is_empty():
		return
	_hover_preview_v.clear()
	_hover_preview_e.clear()
	_hover_preview_f.clear()
	_queue_hover_redraw()


## SVG kind's twin of set_hover_preview/clear_hover_preview -- used by the SVG-Nodes panel's own
## rows. `id` is highlighted directly in `_draw_svg_tree`; a hovered group's whole subtree is
## resolved there too (SvgTree.is_ancestor_of), so this stays a single id.
func set_svg_hover(id: int) -> void:
	if _svg_hover_id == id:
		return
	_svg_hover_id = id
	_queue_hover_redraw()


func clear_svg_hover() -> void:
	if _svg_hover_id == -1:
		return
	_svg_hover_id = -1
	_queue_hover_redraw()


## Ghost marker at `pos` previewing the vertex a press would insert (Vertex mode over an edge) --
## an integer grid point normally, or a 0.1-aligned fractional one in decimal-grid mode.
func set_insert_preview(pos: Vector2) -> void:
	if _insert_preview and pos == _insert_pos:
		return
	_insert_preview = true
	_insert_pos = pos
	_queue_hover_redraw()


func clear_insert_preview() -> void:
	if not _insert_preview:
		return
	_insert_preview = false
	_queue_hover_redraw()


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
	_queue_hover_redraw()


func clear_shape_preview() -> void:
	if not _shape_preview:
		return
	_shape_preview = false
	_shape_corners = []
	_shape_sampled_pts = PackedVector2Array()
	_queue_hover_redraw()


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
	_queue_hover_redraw()


func clear_dup_scale_preview() -> void:
	if not _dup_scale_preview:
		return
	_dup_scale_preview = false
	_dup_scale_faces = []
	_dup_scale_edges = []
	_queue_hover_redraw()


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
	_queue_hover_redraw()


func clear_fill_preview() -> void:
	if not _fill_preview:
		return
	_fill_preview = false
	_fill_loop = []
	_queue_hover_redraw()


## Test seam for the fill preview.
func has_fill_preview() -> bool:
	return _fill_preview


## The Line tool's in-progress open-path ghost: `chain_pts` is the chain (grid-space) for the points
## placed so far plus the current hover cell as a provisional last point -- resolved through the
## SAME FaceOutline.resolve_open a committed Line draws/bakes with, so the preview always matches
## exactly what `TopologyOps.add_line` would commit.
func set_line_preview(chain_pts: PackedVector2Array, width: float, join: int, cap: int) -> void:
	_line_preview = true
	_line_pts = chain_pts
	_line_preview_width = width
	_line_preview_join = join
	_line_preview_cap = cap
	_queue_hover_redraw()


func clear_line_preview() -> void:
	if not _line_preview:
		return
	_line_preview = false
	_line_pts = PackedVector2Array()
	_queue_hover_redraw()


## Test seam for the pen-tool line preview.
func has_line_preview() -> bool:
	return _line_preview


## ReferenceTool's crop-selection overlay (cell-space sub-rect of the reference's current
## placement): dims the rest of the image and outlines the portion that would be kept.
func set_crop_preview(rect: Rect2) -> void:
	_crop_preview = true
	_crop_rect = rect
	_queue_hover_redraw()


func clear_crop_preview() -> void:
	if not _crop_preview:
		return
	_crop_preview = false
	_queue_hover_redraw()


## Test seam for the reference-image crop preview.
func has_crop_preview() -> bool:
	return _crop_preview


## The one edge whose bezier handle(s) should be drawn/grabbable right now (-1 for none). Set by
## the active tool on hover/selection change in Edge/Curve mode.
func set_curve_handles(edge_id: int) -> void:
	if edge_id == _handle_edge_id:
		return
	_handle_edge_id = edge_id
	_queue_hover_redraw()


## The edges whose handle(s) are shown/grabbable regardless of what the cursor is over (the current
## EDGE selection). Additive to `set_curve_handles`'s hover-driven edge — never replaces it.
func set_curve_handle_pins(edge_ids: Array[int]) -> void:
	if edge_ids == _handle_pinned_ids:
		return
	_handle_pinned_ids = edge_ids.duplicate()
	_queue_overlay_redraw()


func clear_curve_handles() -> void:
	set_curve_handles(-1)
	set_curve_handle_pins([] as Array[int])


## Test seam: which edge (if any) currently has its handle(s) shown.
func curve_handle_edge_id() -> int:
	return _handle_edge_id


## Every edge with handles on screen right now: the hovered/fallback one first, then each pinned
## (selected) one, deduped. Doubles as the hit-test scope a press grabs from — anything the user
## can SEE a handle for is grabbable, so a selected edge's handle stays usable while the cursor
## passes over some other curve.
##
## The pinned (selected) half is dropped while `_selection_outline_hidden` is on: those handles are a
## selection affordance like the amber outline, they trace the OLD geometry right over Simplify's
## ghost, and with a whole converted asset selected they were ~3k handle pairs costing ~200ms per
## redraw. Dropped HERE rather than only in the draw pass so what is grabbable still matches what
## is visible.
func curve_handle_scope_ids() -> Array[int]:
	var out: Array[int] = []
	if _handle_edge_id != -1:
		out.append(_handle_edge_id)
	if _selection_outline_hidden:
		return out
	for eid in _handle_pinned_ids:
		if eid != _handle_edge_id:
			out.append(eid)
	return out


## The one face whose gradient axis handles should be drawn/grabbable right now (-1 for none).
## Set by the Paint tool on hover while its gradient brush is active.
func set_gradient_handles(face_id: int) -> void:
	if face_id == _gradient_handle_face_id:
		return
	_gradient_handle_face_id = face_id
	_queue_overlay_redraw()


func clear_gradient_handles() -> void:
	set_gradient_handles(-1)


## Gradient panel's "fully transparent" checkbox: rest alpha is 0.0 instead of the dimmed default.
func set_gradient_handles_fully_transparent(on: bool) -> void:
	_gradient_handles_fully_transparent = on
	_queue_overlay_redraw()


## Gradient panel's "stay transparent on approach" checkbox: cursor proximity no longer solidifies
## the handles -- they hold at rest alpha regardless of distance.
func set_gradient_handles_transparent_on_approach(on: bool) -> void:
	_gradient_handles_transparent_on_approach = on
	_queue_overlay_redraw()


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
	_queue_hover_redraw()


func clear_alignment_guides() -> void:
	if not _align_has_x and not _align_has_y and _align_highlight.is_empty() and _align_highlight_outside.is_empty():
		return
	_align_has_x = false
	_align_has_y = false
	_align_highlight = []
	_align_highlight_outside = []
	_queue_hover_redraw()


## Test seams for the alignment-guide overlay.
func has_alignment_guide_x() -> bool:
	return _align_has_x


func alignment_guide_x() -> float:
	return _align_x


func alignment_guide_x_outside() -> bool:
	return _align_x_outside


func has_alignment_guide_y() -> bool:
	return _align_has_y


func alignment_guide_y_outside() -> bool:
	return _align_y_outside


func alignment_highlight_vertices() -> Array[int]:
	return _align_highlight


func alignment_highlight_outside_vertices() -> Array[int]:
	return _align_highlight_outside


## Handle alignment guide overlay (see HandleAlign.snap) -- fed every drag frame by EditTool's
## Curve-mode handle drag or GradientHandleTool's axis-handle drag with the best x/y magnet match (if
## any) against other handles of the same kind in the same shape, plus every such handle lying on the
## matched line(s) for the highlight ring.
func set_handle_alignment_guides(has_x: bool, x: float, has_y: bool, y: float, highlighted: Array[Vector2]) -> void:
	if has_x == _handle_align_has_x and is_equal_approx(x, _handle_align_x) \
			and has_y == _handle_align_has_y and is_equal_approx(y, _handle_align_y) \
			and highlighted == _handle_align_highlight:
		return
	_handle_align_has_x = has_x
	_handle_align_x = x
	_handle_align_has_y = has_y
	_handle_align_y = y
	_handle_align_highlight = highlighted
	_queue_hover_redraw()


func clear_handle_alignment_guides() -> void:
	if not _handle_align_has_x and not _handle_align_has_y and _handle_align_highlight.is_empty():
		return
	_handle_align_has_x = false
	_handle_align_has_y = false
	_handle_align_highlight = []
	_queue_hover_redraw()


## Whether vertex handles are drawn (hidden in Face mode to reduce clutter).
func set_show_vertices(show_handles: bool) -> void:
	if show_handles == _show_vertices:
		return
	_show_vertices = show_handles
	_queue_overlay_redraw()


## See `_selection_outline_hidden`'s own doc comment.
func set_selection_outline_hidden(on: bool) -> void:
	if on == _selection_outline_hidden:
		return
	_selection_outline_hidden = on
	_queue_overlay_redraw()


func selection_outline_hidden() -> bool:
	return _selection_outline_hidden


## View Options panel prefs — user display toggles, independent of the active tool/mode.
func set_pref_grid(on: bool) -> void:
	if on == _pref_grid:
		return
	_pref_grid = on
	_backdrop_layer.queue_redraw()


func is_pref_grid() -> bool:
	return _pref_grid


func set_pref_edges(on: bool) -> void:
	if on == _pref_edges:
		return
	_pref_edges = on
	queue_redraw()  # the art pass records the edge wireframe (edge_wire_visible)


func is_pref_edges() -> bool:
	return _pref_edges


## View Options "Seams": on, a compound's seams (the cut lines its hole-free pieces share,
## .claude/docs/COMPOUND_SHAPES.md) draw in the edge wireframe like any edge; off, dimmed
## (COLOR_EDGE_WIRE_SEAM), so the wireframe reads as the shapes' outlines.
func set_pref_seams(on: bool) -> void:
	if on == _pref_seams:
		return
	_pref_seams = on
	queue_redraw()  # the art pass records the wireframe


func is_pref_seams() -> bool:
	return _pref_seams


func set_pref_curve_handles(on: bool) -> void:
	if on == _pref_curve_handles:
		return
	_pref_curve_handles = on
	_queue_overlay_redraw()


func is_pref_curve_handles() -> bool:
	return _pref_curve_handles


func set_pref_vertices(on: bool) -> void:
	if on == _pref_vertices:
		return
	_pref_vertices = on
	_queue_overlay_redraw()


func is_pref_vertices() -> bool:
	return _pref_vertices


func set_pref_decimal_grid(on: bool) -> void:
	if on == _pref_decimal_grid:
		return
	_pref_decimal_grid = on
	_backdrop_layer.queue_redraw()


func is_pref_decimal_grid() -> bool:
	return _pref_decimal_grid


## Pushed by editor_shell after every tool/mode switch -- see set_show_vertices for the identical idiom.
func set_decimal_grid_capable(on: bool) -> void:
	if on == _decimal_grid_capable:
		return
	_decimal_grid_capable = on
	_backdrop_layer.queue_redraw()


## Whether the 0.1-cell dotted sub-grid should be showing right now: capable mode + the user's
## persisted View Options toggle -- shows on hover, before any drag starts, so the user gets
## feedback ahead of pressing.
func decimal_grid_visible() -> bool:
	return _decimal_grid_capable and _pref_decimal_grid


## Whether `_draw_decimal_grid` actually draws this frame: visible, AND its 0.1-cell lines are at
## least DECIMAL_GRID_MIN_PX apart on screen. Zoomed out on a big asset they were far under a pixel
## apart -- on a 1293x734-cell converted SVG that was ~18k full-height DASHED lines per redraw, ~150ms
## of every frame in any Edit mode (2026-09-23), all of it indistinguishable grey noise. Drawing only;
## the 0.1 snapping `decimal_grid_visible` also gates is untouched.
func decimal_grid_drawn() -> bool:
	return decimal_grid_visible() and _base_cell_px * _zoom * 0.1 >= DECIMAL_GRID_MIN_PX


## Pushes the latest OrphanScan result (`{"edges", "vertices"}` id arrays) -- editor_shell calls this
## after every model change, undo/redo included, so the red marks always describe the document as it
## is now.
func set_orphans(found: Dictionary) -> void:
	var had := not _orphan_vertices.is_empty() or not _orphan_edges.is_empty()
	_orphan_vertices.clear()
	_orphan_edges.clear()
	for vid in found["vertices"]:
		_orphan_vertices[int(vid)] = true
	for eid in found["edges"]:
		_orphan_edges[int(eid)] = true
	if had or not _orphan_vertices.is_empty() or not _orphan_edges.is_empty():
		_queue_overlay_redraw()


## Pushed by editor_shell after every tool/mode switch (see set_show_vertices for the idiom): true iff
## the Edit tool is in Vertex or Edge mode -- the two modes where the user can act on a stray point or
## edge, so the only two where the red marks are drawn.
func set_orphan_highlight_capable(on: bool) -> void:
	if on == _orphan_highlight_capable:
		return
	_orphan_highlight_capable = on
	_queue_overlay_redraw()


func orphan_vertex_ids() -> Array[int]:
	return _orphan_vertices.keys()


func orphan_edge_ids() -> Array[int]:
	return _orphan_edges.keys()


## Whether stray geometry is being drawn right now: something to show AND a mode that shows it.
func orphans_highlighted() -> bool:
	return _orphan_highlight_capable and (not _orphan_vertices.is_empty() or not _orphan_edges.is_empty())


## Combines the tool-driven auto-show (_show_vertices) with the user's manual View Options
## override (AND-gate: the pref can only suppress, never force vertices on outside Vertex mode).
func vertices_visible() -> bool:
	return _show_vertices and _pref_vertices



## Whether hovered/selected edges highlight: the user's View Options "Edges" pref alone, in every
## tool/mode. An edge has no outline of its own, so the edges themselves draw only as the wireframe
## (`edge_wire_visible`).
func edges_visible() -> bool:
	return _pref_edges


## Pushed by editor_shell after every tool/mode switch (see set_show_vertices for the idiom): true iff
## the Edit tool is in Edge or Curve mode -- the modes that pick edges, so the only ones where the
## wireframe is drawn.
func set_show_edge_wire(on: bool) -> void:
	if on == _show_edge_wire:
		return
	_show_edge_wire = on
	queue_redraw()  # the art pass records the wireframe


## Whether every visible edge draws as a thin wireframe over the art: a mode that picks edges AND the
## View Options "Edges" pref (AND-gate, same as vertices_visible).
func edge_wire_visible() -> bool:
	return _show_edge_wire and _pref_edges


## Test seam: how many wireframe polylines the last art pass recorded.
func view_wire_path_count() -> int:
	return _wire_path_count


## Test seam: how many of those were dimmed compound seams.
func view_wire_seam_count() -> int:
	return _wire_seam_count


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
	_queue_overlay_redraw()


func is_tile_grid() -> bool:
	return _tile_grid_on


func tile_grid_scale() -> int:
	return _tile_grid_scale


## Float-space marquee, for a tool working in fractional cells (the SVG select tool).
func set_select_box_world(a: Vector2, b: Vector2) -> void:
	_box_active = true
	_box_a = a
	_box_b = b
	_queue_hover_redraw()


func clear_select_box() -> void:
	_box_active = false
	_queue_hover_redraw()


## Whether the reference-image placement handles are drawn (Reference tool active).
func set_reference_edit(on: bool) -> void:
	if on == _reference_edit:
		return
	_reference_edit = on
	_queue_overlay_redraw()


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
			_middle_alt = mb.alt_pressed
		else:
			_panning = false
			if not _middle_moved:
				middle_clicked.emit(get_global_mouse_position(), _middle_alt or mb.alt_pressed)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		if has_shape_preview() or has_dup_scale_preview() or has_line_preview():
			pointer_scrolled.emit(1)  # Alt+scroll fine-step is polled inside the tool itself
		else:
			zoom_at(mb.position, WHEEL_ZOOM_STEP)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		if has_shape_preview() or has_dup_scale_preview() or has_line_preview():
			pointer_scrolled.emit(-1)  # Alt+scroll fine-step is polled inside the tool itself
		else:
			zoom_at(mb.position, 1.0 / WHEEL_ZOOM_STEP)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_XBUTTON1 or mb.button_index == MOUSE_BUTTON_XBUTTON2:
		if mb.pressed:  # always a zoom: unlike the wheel it never feeds a tool preview
			var notches := SIDE_BUTTON_NOTCHES if mb.button_index == MOUSE_BUTTON_XBUTTON1 else -SIDE_BUTTON_NOTCHES
			zoom_at(mb.position, pow(WHEEL_ZOOM_STEP, notches))
		accept_event()
		return
	if (_face_pick_mode or _pick_swallow_release or Time.get_ticks_msec() < _pick_latch_until_msec) \
			and _handle_pick_button(mb):
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		secondary_pressed.emit(_cell_at(mb.position))
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(mb.position)
		if mb.pressed:
			_dragging = true
			if mb.double_click:
				pointer_double_clicked.emit(cell)
			else:
				pointer_pressed.emit(cell, mb.shift_pressed)
		else:
			_dragging = false
			pointer_released.emit(cell)
		accept_event()


## Face pick mode's share of `_handle_button` (middle button and wheel were already handled, so pan and
## zoom keep working). A left press is the pick -- a shape under the cursor emits `face_picked`, a miss
## emits nothing and stays armed; a right press cancels; either way the press and its release never reach
## the tools. Also swallows the release a pick press still owes and the second press of a fast
## double-click that lands just after the mode ended. Returns true when it consumed `mb`.
func _handle_pick_button(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if not mb.pressed:
			if _face_pick_mode or _pick_swallow_release:
				_pick_swallow_release = false
				accept_event()
				return true
			return false
		if not _face_pick_mode:
			if not mb.double_click:
				return false
			_pick_swallow_release = true  # the second click of a pick's double-click: eat it and its release
			accept_event()
			return true
		_pick_swallow_release = true
		_pick_latch_until_msec = Time.get_ticks_msec() + PICK_DOUBLE_CLICK_LATCH_MSEC
		var fid := _face_under_cursor()
		if fid != -1:
			face_picked.emit(fid)
		accept_event()
		return true
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _face_pick_mode:
		face_pick_cancelled.emit()
		accept_event()
		return true
	return false


## The topmost visible, unlocked shape under the cursor, or -1 -- what a pick lands on.
func _face_under_cursor() -> int:
	if _doc == null or _doc.is_svg():
		return -1
	return Picker.topmost_face(_doc, _cursor_screen, _pan, _zoom, _base_cell_px)


func _handle_motion(mm: InputEventMouseMotion) -> void:
	_cursor_screen = mm.position
	if _panning:
		_pan += mm.relative
		if mm.position.distance_to(_middle_press_screen) > MIDDLE_CLICK_MOVE_TOL:
			_middle_moved = true
		_queue_view_redraw()
		view_changed.emit()
		return
	var cell := _cell_at(mm.position)
	if cell != _cursor_cell:
		_cursor_cell = cell
		cursor_moved.emit(cell)
		_queue_hover_redraw()
	if _face_pick_mode:
		# The tools hear nothing while armed: hover is the shape a click would pick.
		var hit := _face_under_cursor()
		set_hover(SelectionModel.Kind.FACE if hit != -1 else Picker.NONE, hit)
		return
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


## `_visible_world_rect` grown by a FULL viewport on every side -- the world rect a face's own corner
## positions must miss entirely before the draw path skips it. The margin is what makes the test safe
## on a curved face: a bow is anchored to its chord's endpoints and bulges by its control offsets, so
## only an offset exceeding a whole screen's width could pull geometry into view from outside this
## rect, which is not a shape anyone authors. Cheap on purpose -- the whole point is to reject a face
## using its loop's vertex positions alone (~3 us/1000 faces), before `_face_signature` walks its
## edges (~20x that) and before anything is tessellated, triangulated or submitted. Matters only on
## very large assets: a pasted-and-converted SVG can hold 1447 faces / 15.6k edges, where drawing
## every one of them regardless of the viewport is most of the frame.
func _cull_rect() -> Rect2:
	var r := _visible_world_rect()
	return r.grow_individual(r.size.x, r.size.y, r.size.x, r.size.y)


## Whether `loop`'s own corner bbox overlaps `rect` -- the cull test above. Loop vertices only: no
## edge lookups, no curve sampling, one dictionary read per corner.
func _loop_intersects(loop: PackedInt32Array, rect: Rect2) -> bool:
	if loop.is_empty():
		return true  # nothing to test against; let the normal path reject it
	var verts := _doc.vertices
	var p := verts.get_pos(int(loop[0]))
	var min_x := p.x
	var max_x := p.x
	var min_y := p.y
	var max_y := p.y
	for i in range(1, loop.size()):
		p = verts.get_pos(int(loop[i]))
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	var end := rect.position + rect.size
	return max_x >= rect.position.x and min_x <= end.x and max_y >= rect.position.y and min_y <= end.y


## `_loop_intersects` for a lone edge: its two endpoints' bbox against the same padded rect.
func _edge_intersects(e: EdgeData, rect: Rect2) -> bool:
	var pa := _doc.vertices.get_pos(e.a)
	var pb := _doc.vertices.get_pos(e.b)
	var end := rect.position + rect.size
	return maxf(pa.x, pb.x) >= rect.position.x and minf(pa.x, pb.x) <= end.x \
		and maxf(pa.y, pb.y) >= rect.position.y and minf(pa.y, pb.y) <= end.y


## Test seam: the world-space rect currently visible (see _visible_world_rect).
func view_visible_world_rect() -> Rect2:
	return _visible_world_rect()


## Test seam: whether face `fid` survives the draw path's viewport cull (see `_cull_rect`). The art
## layer records a superset of this (`_art_record_rect`), so a face passing it is always drawn.
func view_face_is_drawn(fid: int) -> bool:
	var f := _doc.faces.get_face(fid)
	return f != null and _loop_intersects(f.loop, _cull_rect())


## The world rect an art recording covers: the visible rect grown by TWO viewports on every side, one
## more than `_cull_rect` needs, so the recording stays valid through panning up to a viewport and
## zooming out ~1.6x before `_art_view_valid` asks for a new one.
func _art_record_rect() -> Rect2:
	var r := _visible_world_rect()
	return r.grow_individual(r.size.x * 2.0, r.size.y * 2.0, r.size.x * 2.0, r.size.y * 2.0)


## Whether the current art recording still covers the view: everything `_cull_rect` would draw now
## lies inside what was recorded.
func _art_view_valid() -> bool:
	return _art_cull.has_area() and _art_cull.encloses(_cull_rect())


## Test seam: whether a pan/zoom since the last art recording forces a new one.
func view_art_needs_record() -> bool:
	return not _art_view_valid()


## Sets the on-screen pixels-per-cell at zoom 1.0 (Settings-driven; default BASE_CELL_PX).
func set_base_cell_px(px: float) -> void:
	_base_cell_px = px
	_sync_art_view()
	queue_redraw()


## Zooms toward `screen`, keeping the world point under it fixed. Public so it's unit-testable.
func zoom_at(screen: Vector2, factor: float) -> void:
	var unit := _base_cell_px * _zoom
	var world := Vector2.ZERO
	if unit > 0.0:
		world = (screen - _pan) / unit
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_pan = screen - world * (_base_cell_px * _zoom)
	_queue_view_redraw()
	view_changed.emit()


# --- Rendering --------------------------------------------------------------
## A full invalidation ("anything may have changed" -- every `queue_redraw()` on this control): the
## art re-records and the other two layers repaint. Draws nothing itself; see `_backdrop_layer`.
func _draw() -> void:
	_art_serial += 1
	_sync_art_view()
	_backdrop_layer.queue_redraw()
	_art_layer.queue_redraw()
	_queue_overlay_redraw()


## Pan or zoom changed: moves the art layer, repaints the two screen-space layers, and re-records the
## art only if the sample unit changed or the view left the recorded region.
func _queue_view_redraw() -> void:
	if _sync_art_view():
		_art_layer.queue_redraw()
	_backdrop_layer.queue_redraw()
	_queue_overlay_redraw()


## Only the screen-space layers depend on what changed (selection, edit focus, a view option).
func _queue_overlay_redraw() -> void:
	_outline_layer.queue_redraw()
	_handles_layer.queue_redraw()
	_overlay_layer.queue_redraw()


## Only what follows the cursor changed (hover, the cursor cell, a tool's preview or guide): the
## vertex handles stay as they are.
func _queue_hover_redraw() -> void:
	_outline_layer.queue_redraw()
	_overlay_layer.queue_redraw()


## Points the art layer's transform at the current view and advances the sticky sample unit (see
## `_sample_unit`). Returns whether the art must be re-recorded: a new sample unit (every cached
## tessellation is keyed on it, so the serial moves too) or a view outside `_art_cull`.
func _sync_art_view() -> bool:
	var unit := _base_cell_px * _zoom
	_art_layer.position = _pan
	_art_layer.scale = Vector2(unit, unit)
	var q := _pow2_unit()
	var resample := _sample_unit <= 0.0 or q > _sample_unit or q * SAMPLE_UNIT_SLACK < _sample_unit
	if resample:
		_sample_unit = q
		_art_serial += 1
	return resample or not _art_view_valid()


## Backdrop pass (screen space): background, grid, reference image. See `_backdrop_layer`.
func _draw_backdrop_pass(layer: CanvasItem) -> void:
	_ci = layer
	_ci.draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_CANVAS_BG, true)
	if _doc != null:
		_draw_grid()
		_draw_decimal_grid()
		if not _ghost_exclusive:
			_draw_reference_image()
	_ci = self


## Art pass (WORLD space -- the layer's own transform maps cells to pixels): every fill, in paint
## order. Faces whose corners miss `_art_record_rect` are skipped; the rect is kept in `_art_cull` so
## a later pan/zoom knows whether this recording still covers the view.
func _draw_art_pass(layer: CanvasItem) -> void:
	_ci = layer
	_art_cull = _art_record_rect()
	if _doc != null:
		if _ghost_exclusive:
			# Fit Canvas's preview IS the asset: nothing else may draw under or over it.
			_draw_asset_ghost()
		else:
			_draw_tiling_ghosts()
			# The two asset kinds have entirely different geometry models, so they get entirely
			# different art passes. See .claude/docs/SVG_ASSETS.md.
			if _doc.is_svg():
				_draw_svg_tree()
			else:
				_draw_faces_and_edges()
	_ci = self


## Overlay pass (screen space): everything drawn over the art. Kind-agnostic apart from the first
## step, which outlines whatever is hovered/selected in the document's own model.
## Outline pass (screen space, over the art): whatever is hovered/selected in the document's own
## model, plus the SVG kind's node-tool anchors and panel highlights.
func _draw_outline_pass(layer: CanvasItem) -> void:
	_ci = layer
	if _doc != null and not _ghost_exclusive:
		if _doc.is_svg():
			_draw_svg_overlays()
		else:
			_draw_face_overlays()
		_draw_svg_anchors()
		_draw_svg_color_highlight()
	_ci = self


## Handles pass (screen space): every vertex handle, hover styling aside -- see `_handles_layer`.
func _draw_handles_pass(layer: CanvasItem) -> void:
	_ci = layer
	if _doc != null and not _ghost_exclusive:
		_draw_vertices()
	_ci = self


## Overlay pass (screen space): everything drawn over the handles -- the hovered handle, stray
## geometry, curve/gradient handles, tool previews, guides.
func _draw_overlay_pass(layer: CanvasItem) -> void:
	_ci = layer
	if _doc != null:
		if _ghost_exclusive:
			_draw_asset_ghost_frame()
		else:
			_draw_overlay_items()
	_ci = self


func _draw_overlay_items() -> void:
	_draw_hovered_vertices()
	_draw_orphans()
	_draw_curve_handles()
	_draw_gradient_handles()
	_draw_insert_preview()
	_draw_shape_preview()
	_draw_fill_preview()
	_draw_line_preview()
	_draw_dup_scale_preview()
	_draw_shape_ghost()
	_draw_select_box()
	_draw_tile_grid()
	_draw_reference_handles()
	_draw_crop_preview()
	_draw_alignment_guides()
	_draw_handle_alignment_guides()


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
			_ci.draw_line(Vector2(x, _pan.y), Vector2(x, _pan.y + extent), color, 1.0)
			_ci.draw_line(Vector2(_pan.x, y), Vector2(_pan.x + extent, y), color, 1.0)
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
		_ci.draw_line(Vector2(x, 0.0), Vector2(x, size.y), color_v, 1.0)
	for j in range(y0, y1 + 1):
		var color_h := ThemeProvider.COLOR_GRID
		if j == 0:
			color_h = ThemeProvider.COLOR_GRID_AXIS
		elif j % 8 == 0:
			color_h = ThemeProvider.COLOR_GRID_MAJOR
		var y := _pan.y + j * unit
		_ci.draw_line(Vector2(0.0, y), Vector2(size.x, y), color_h, 1.0)


## 0.1-cell dotted sub-grid, drawn between the real integer grid lines (never on top of them — k
## runs 1..9, skipping the 0/10 offsets _draw_grid already covers). Mirrors _draw_grid's own two
## branches (bounded tile_period vs. freeform bounded by _visible_world_rect()).
func _draw_decimal_grid() -> void:
	if not decimal_grid_drawn():
		return
	var unit := _base_cell_px * _zoom
	var sub := unit * 0.1
	if _doc.tile_period > 0:
		var n := _doc.tile_period
		var extent := n * unit
		for i in range(n):
			for k in range(1, 10):
				var x := _pan.x + i * unit + k * sub
				_ci.draw_dashed_line(Vector2(x, _pan.y), Vector2(x, _pan.y + extent), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
				var y := _pan.y + i * unit + k * sub
				_ci.draw_dashed_line(Vector2(_pan.x, y), Vector2(_pan.x + extent, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
		return
	var rect := _visible_world_rect()
	var x0 := floori(rect.position.x)
	var x1 := ceili(rect.position.x + rect.size.x)
	var y0 := floori(rect.position.y)
	var y1 := ceili(rect.position.y + rect.size.y)
	for i in range(x0, x1):
		for k in range(1, 10):
			var x := _pan.x + i * unit + k * sub
			_ci.draw_dashed_line(Vector2(x, 0.0), Vector2(x, size.y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)
	for j in range(y0, y1):
		for k in range(1, 10):
			var y := _pan.y + j * unit + k * sub
			_ci.draw_dashed_line(Vector2(0.0, y), Vector2(size.x, y), ThemeProvider.COLOR_GRID_DECIMAL, 1.0, 3.0)


## The pasted tracing-aid image, scaled/positioned by its fractional-cell rect. Sits above the grid,
## below all art (faces/edges/vertices) and the tiling-ghost preview.
func _draw_reference_image() -> void:
	var ref := _doc.reference
	if ref.is_empty() or not ref.visible or ref.texture == null:
		return
	var unit := _base_cell_px * _zoom
	var top_left := _pan + ref.rect.position * unit
	var screen_size := ref.rect.size * unit
	_ci.draw_texture_rect(ref.texture, Rect2(top_left, screen_size), false, Color(1.0, 1.0, 1.0, ref.opacity))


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
	_ci.draw_rect(r, ThemeProvider.COLOR_VERTEX_HOVER, false, 1.5)
	var corners: Array[Vector2] = [r.position, r.position + Vector2(r.size.x, 0.0),
		r.position + r.size, r.position + Vector2(0.0, r.size.y)]
	for corner in corners:
		_ci.draw_rect(Rect2(corner - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), ThemeProvider.COLOR_VERTEX_HOVER, true)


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
	_ci.draw_rect(full_r, Color(0.0, 0.0, 0.0, 0.55), true)
	var crop_r := Rect2(_pan + _crop_rect.position * unit, _crop_rect.size * unit)
	if ref.rect.size.x > 0.0 and ref.rect.size.y > 0.0:
		var frac_pos := (_crop_rect.position - ref.rect.position) / ref.rect.size
		var frac_size := _crop_rect.size / ref.rect.size
		var tex_size := Vector2(ref.texture.get_size())
		var src := Rect2(frac_pos * tex_size, frac_size * tex_size)
		_ci.draw_texture_rect_region(ref.texture, crop_r, src, Color(1.0, 1.0, 1.0, ref.opacity))
	_ci.draw_rect(crop_r, ThemeProvider.COLOR_VERTEX_HOVER, false, 2.0)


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
			if f.has_holes():
				for p: Vector2 in _face_entry_trusted(f, fid)["world"]:
					pts.append(p + offset_v)
				_draw_indexed_polygon(_face_indices(fid, pts), pts, _ghost(f.fill))
				continue
			for vid in f.loop:
				pts.append(_doc.vertices.get_pos(vid) + offset_v)  # world space: this is the art pass
			if pts.size() >= 3:
				_ci.draw_colored_polygon(pts, _ghost(f.fill))


func _ghost(c: Color) -> Color:
	return Color(c.r, c.g, c.b, c.a * TILING_GHOST_ALPHA)


## The grid kind's art: per layer, in back-to-front paint order, every face's fill then its own
## outline, in FaceStore's z-order, then that layer's Lines. WORLD space -- this runs in the art pass
## (see `_art_layer`), recorded once and moved by the layer's transform on pan/zoom. Nothing here
## depends on hover or selection: those are the overlay's (`_draw_face_overlays`), which is what
## lets a hover, a click or a wheel notch skip this whole walk.
func _draw_faces_and_edges() -> void:
	var cull := _art_cull
	# A compound's pieces sharing one outline draw ONE band, at the group's frontmost member
	# (CompoundOutline -- the grouping AtlasBoundarySampler bakes with).
	var outline_plan := CompoundOutline.plan(_doc)
	var outline_anchor_of: Dictionary = outline_plan["anchor_of"]
	var outline_members: Dictionary = outline_plan["members"]
	var wire := edge_wire_visible()
	var wire_paths: Array[PackedVector2Array] = []
	var wire_colors := PackedColorArray()
	# With "Seams" off, a compound's seams leave the face rings and draw once each, dimmed.
	var no_seams: Dictionary[int, PackedInt32Array] = {}
	var seam_sides: Dictionary[int, PackedInt32Array] = _wire_seam_sides() if wire and not _pref_seams else no_seams
	var seams_drawn: Dictionary[Vector4, bool] = {}
	var seam_count := 0
	for layer_id in _doc.layers.order():
		if not _doc.layers.is_visible(layer_id):
			continue
		var layer_opacity := _layer_draw_opacity(layer_id)
		var wire_color := Color(ThemeProvider.COLOR_EDGE_WIRE, ThemeProvider.COLOR_EDGE_WIRE.a * layer_opacity)
		var seam_color := Color(ThemeProvider.COLOR_EDGE_WIRE_SEAM,
			ThemeProvider.COLOR_EDGE_WIRE_SEAM.a * layer_opacity)
		# The Layer Outline preview sits behind every face of its layer (see `_ghost_layer_back`).
		if _ghost_layer_back.has(layer_id):
			for ring_i in _ghost_layer_back[layer_id]:
				_draw_ghost_ring(ring_i, layer_opacity)
		for fid in _doc.faces.ids_in_layer(layer_id):
			var f := _doc.faces.get_face(fid)
			if fid == _ghost_behind_fid:
				for ring_i in _ghost_behind_rings:  # a selection's silhouette: directly behind its backmost shape
					_draw_ghost_ring(ring_i, layer_opacity)
			if f.hidden:
				continue
			if _ghost_hidden.has(fid):
				# An armed ghost draws this face's replacement instead -- see set_shape_ghost. The
				# IN-PLACE variant (ShapeSimplify) draws its ring right here, at this face's own
				# paint-order slot, so it can never sit over or under a DIFFERENT face the way a
				# separate translucent overlay pass would; f.hidden/layer-visibility were already
				# checked above, which is what keeps a hidden shape from getting a ghost at all.
				if _ghost_in_place and _ghost_by_fid.has(fid):
					_draw_ghost_ring_in_place(fid, layer_opacity)
				continue
			# Shape-level preview alpha dims the fill only -- a "see through the fill" viewing aid.
			var face_dim: float = layer_opacity * _face_preview_alpha.get(fid, 1.0)
			if _face_filter_dim.has(fid):
				face_dim *= GRID_FILTER_DIM
			if _focus_dim_on and not _focus_keep.has(fid):
				face_dim *= _focus_dim_alpha
			var outline_anchor: int = outline_anchor_of.get(fid, -1)
			if not _loop_intersects(f.loop, cull):
				# Far off-screen: skip before the far pricier signature/tessellation below -- except a
				# compound's outline anchor, whose one band also outlines siblings that may be on screen.
				if outline_anchor == fid:
					_draw_face_outline(f, fid, face_dim, outline_members[fid])
				continue
			var entry := _face_entry(f, fid)
			var pts: PackedVector2Array = entry["world"]
			if pts.size() < 3:
				continue
			_draw_face_fill(f, pts, fid, face_dim)
			if f.has_outline():
				if outline_anchor == -1:
					_draw_face_outline(f, fid, face_dim)
				elif outline_anchor == fid:
					_draw_face_outline(f, fid, face_dim, outline_members[fid])
			if wire and _wire_in_focus(f.loop):
				# A face's outline rings trace its edges' own samples, so they ARE its edges -- minus
				# its seams while those are dimmed (`_face_outline_paths`, the hover outline's own split).
				var own_seams: PackedInt32Array = seam_sides.get(fid, PackedInt32Array())
				for path: PackedVector2Array in _wire_outline_paths(fid, entry, own_seams):
					wire_paths.append(path)
					wire_colors.append(wire_color)
				for path: PackedVector2Array in _seam_wire_paths(own_seams, seams_drawn):
					wire_paths.append(path)
					wire_colors.append(seam_color)
					seam_count += 1
		# Every Line of this layer draws ABOVE every one of its faces (.claude/docs/LINES.md) -- the
		# draw-order ruling `AtlasBoundarySampler`'s own line pass (appended after every face entry)
		# must agree with, since PolygonSdf.nearest_polygon_index resolves the same topmost-wins way.
		for lid in _doc.lines.ids_in_layer(layer_id):
			var l := _doc.lines.get_line(lid)
			if l == null or l.hidden:
				continue
			if not _loop_intersects(l.chain, cull):
				continue  # _loop_intersects is a plain corner-bbox test -- works unchanged for an open chain
			if l.has_outline():
				_draw_line_outline(l, lid, layer_opacity * (_focus_dim_alpha if _focus_dim_on else 1.0))
			if wire and _wire_in_focus(l.chain):
				wire_paths.append(_line_world_points(l))
				wire_colors.append(wire_color)
	# The wireframe sits over every layer's art, like the selection outlines drawn over it. A negative
	# width is a 1-px line at any zoom, though this layer is scaled to world space.
	for i in wire_paths.size():
		if wire_paths[i].size() >= 2:
			_ci.draw_polyline(wire_paths[i], wire_colors[i], -1.0)
	_wire_path_count = wire_paths.size()
	_wire_seam_count = seam_count
	_prune_face_poly_cache()
	_prune_outline_poly_cache()
	_prune_line_poly_cache()


## Whether a face's loop or a Line's chain draws its wireframe hairline: always without a Layers-panel edit
## focus, else only when EVERY vertex of it is in the focus -- the picked shape, never one that merely shares
## a corner with it. The selection is deliberately not an input (it would make every click re-record the art);
## a face selected outside the focus is still outlined by the overlay. See `_focus_redraw`.
func _wire_in_focus(ids: PackedInt32Array) -> bool:
	if _edit_focus_vertices.is_empty():
		return true
	for v in ids:
		if not _edit_focus_vertices.has(v):
			return false
	return true


## A layer's opacity as drawn: its real `opacity` times the app-only preview alpha.
func _layer_draw_opacity(layer_id: int) -> float:
	return _doc.layers.get_opacity(layer_id) * _layer_preview_alpha.get(layer_id, 1.0)


## Every compound seam among the faces the art pass draws, per face (`_compound_seam_sides` over them,
## so a seam against a hidden piece is an outline) -- recomputed only when the art changed, not on
## every re-recording of the art pass.
func _wire_seam_sides() -> Dictionary[int, PackedInt32Array]:
	if _wire_seams_serial == _art_serial:
		return _wire_seams
	_wire_seams_serial = _art_serial
	var fids: Array[int] = []
	for layer_id in _doc.layers.order():
		if not _doc.layers.is_visible(layer_id):
			continue
		for fid in _doc.faces.ids_in_layer(layer_id):
			if not _doc.faces.get_face(fid).hidden:
				fids.append(fid)
	_wire_seams = _compound_seam_sides(fids)
	return _wire_seams


## Face `fid`'s wireframe outline: its closed rings, or with `own_seams` (its seam sides' edges) the
## runs of its other sides (`_face_outline_paths`), kept on the face's polygon entry until the face or
## its seams change -- building the runs walks every side's samples, too much to redo on every
## re-record of a drag over a converted asset's many-piece silhouette.
func _wire_outline_paths(fid: int, entry: Dictionary, own_seams: PackedInt32Array) -> Array[PackedVector2Array]:
	var seams: Dictionary[int, bool] = {}
	if own_seams.is_empty():
		return _face_outline_paths(fid, entry, seams)
	if entry.get("wire_seams", PackedInt32Array()) != own_seams:
		for eid in own_seams:
			seams[eid] = true
		entry["wire_seams"] = own_seams
		entry["wire_paths"] = _face_outline_paths(fid, entry, seams)
	return entry["wire_paths"]


## The seam edges `own_seams` as wireframe paths, each position pair once however many pieces run along
## it (`drawn`) -- the two twins of a seam would otherwise stack their alpha.
func _seam_wire_paths(own_seams: PackedInt32Array, drawn: Dictionary[Vector4, bool]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for eid in own_seams:
		var e := _doc.edges.get_edge(eid)
		var pa := _doc.vertices.get_pos(e.a)
		var pb := _doc.vertices.get_pos(e.b)
		if pb.x < pa.x or (pb.x == pa.x and pb.y < pa.y):
			var t := pa
			pa = pb
			pb = t
		var key := Vector4(pa.x, pa.y, pb.x, pb.y)
		if drawn.has(key):
			continue
		drawn[key] = true
		out.append(_edge_world_points_cached(eid, e))
	return out


## The grid kind's hover/selection overlay, drawn OVER all art in screen space: the hovered face's
## tint + outline, each selected face's outline, each hovered/selected edge, each hovered/selected
## Line's skeleton. Walks only the hovered and selected ids -- never the whole document -- so a
## hover or a click costs what it highlights. Outlines are drawn from the cached WORLD polygons
## through a view transform (`_begin_world`), so nothing is re-projected point by point either.
func _draw_face_overlays() -> void:
	var cull := _cull_rect()
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return
	var hovered: Dictionary[int, bool] = _hover_preview_f.duplicate()
	if _hover_kind == SelectionModel.Kind.FACE and _hover_id != -1:
		hovered[_hover_id] = true
	var seams := _hover_seam_edges(hovered)
	_begin_world()
	if not _target_faces.is_empty():
		# The armed op's target, under hover and selection so those still read over it.
		var target_seams := _target_seam_edges()
		for fid in _target_faces:
			var entry := _overlay_face_entry(fid, cull)
			if entry.is_empty():
				continue
			_draw_indexed_polygon(entry["idx"], entry["world"], ThemeProvider.COLOR_TARGET_FILL)
			for path in _face_outline_paths(fid, entry, target_seams):
				_ci.draw_polyline(path, ThemeProvider.COLOR_TARGET, 3.0 / unit)
	if not _warn_faces.is_empty():
		# Focus Bench's removal suggestions: red fill + outline, under hover and selection like the target.
		for fid in _warn_faces:
			var entry := _overlay_face_entry(fid, cull)
			if entry.is_empty():
				continue
			_draw_indexed_polygon(entry["idx"], entry["world"], ThemeProvider.COLOR_WARN_FILL)
			for path in _face_outline_paths(fid, entry, {}):
				_ci.draw_polyline(path, ThemeProvider.COLOR_ORPHAN, 3.0 / unit)
	for fid in hovered:
		var entry := _overlay_face_entry(fid, cull)
		if entry.is_empty():
			continue
		_draw_indexed_polygon(entry["idx"], entry["world"], ThemeProvider.COLOR_FACE_HOVER)
		for path in _face_outline_paths(fid, entry, seams):
			_ci.draw_polyline(path, ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0 / unit)
	_ensure_selection_highlight()
	for i in _hl_paths.size():
		if cull.intersects(_hl_boxes[i]):
			_ci.draw_polyline(_hl_paths[i], _hl_colors[i], _hl_widths[i] / unit)
	_end_world()
	if edges_visible():
		_draw_edge_highlights(cull, seams)
	_draw_line_overlays(cull)


## `_compound_seam_edges` of the hovered faces, cached until the hover set or the art moves -- a
## hover redraw runs on every mouse motion, and a whole hovered compound can be thousands of sides.
func _hover_seam_edges(hovered: Dictionary[int, bool]) -> Dictionary[int, bool]:
	var ids: Array[int] = []
	for fid in hovered:
		ids.append(fid)
	ids.sort()
	var key := [_art_serial, ids]
	if key != _hover_seams_key:
		_hover_seams_key = key
		_hover_seams = _compound_seam_edges(ids)
	return _hover_seams


## `_compound_seam_edges` of the target shapes, cached until they or the art move.
func _target_seam_edges() -> Dictionary[int, bool]:
	var ids: Array[int] = []
	ids.assign(_target_faces)
	ids.sort()
	var key := [_art_serial, ids]
	if key != _target_seams_key:
		_target_seams_key = key
		_target_seams = _compound_seam_edges(ids)
	return _target_seams


## `fid`'s cached polygon for an overlay outline, or `{}` when the face draws nothing right now
## (gone, hidden, on a hidden layer, replaced by an armed ghost, off-screen, degenerate) -- the same
## gates the art pass applies before drawing it. An empty `cull` skips the off-screen test.
func _overlay_face_entry(fid: int, cull: Rect2 = Rect2()) -> Dictionary:
	var f := _doc.faces.get_face(fid)
	if f == null or f.hidden or _ghost_hidden.has(fid) or not _doc.layers.is_visible(f.layer):
		return {}
	if cull.has_area() and not _loop_intersects(f.loop, cull):
		return {}
	var entry := _face_entry_trusted(f, fid)
	if (entry["world"] as PackedVector2Array).size() < 3:
		return {}
	return entry


## Builds the selection's highlight paths (`_hl_paths`) unless the ones cached are still current:
## each selected, visible face's outline, then every selected, visible edge (`_draw_one_edge`'s
## look), all in WORLD space with their widths in screen px. An edge is walked along its face's own
## loop, so a run of consecutive same-coloured edges joins into ONE polyline -- a fully selected
## shape is one or two draw calls, not one per edge -- and an edge two selected faces share is drawn
## once. Rebuilt only when the selection, the outline/edge view options or the art serial moved: a
## zoom notch or a hover over a 1000-element selection re-submits these paths as they are, where it
## used to re-sample and re-test every selected edge on every frame (~11 ms for a 139-shape asset).
## A compound shape selected whole outlines its silhouette only: the cut lines its pieces share
## (`_compound_seam_edges`) are skipped by both the face outlines and the edge chains.
func _ensure_selection_highlight() -> void:
	var key := Vector4i(_art_serial, _sel_rev, 1 if _selection_outline_hidden else 0, 1 if edges_visible() else 0)
	if key == _hl_key:
		return
	_hl_key = key
	_hl_paths.clear()
	_hl_boxes.clear()
	_hl_colors = PackedColorArray()
	_hl_widths = PackedFloat32Array()
	if _selection_outline_hidden or _selection == null or _selection.is_empty():
		return
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	var seams := _compound_seam_edges(faces)
	for fid in faces:
		var entry := _overlay_face_entry(fid)
		if entry.is_empty():
			continue
		for ring: PackedVector2Array in _face_outline_paths(fid, entry, seams):
			_add_highlight_path(ring, ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 2.0)
	if not edges_visible():
		return
	var covered: Dictionary[int, bool] = {}
	for fid in faces:
		if _overlay_face_entry(fid).is_empty():
			continue  # the face draws nothing, so neither do its edges
		for loop in _doc.faces.get_face(fid).rings():
			var n := loop.size()
			var chain := PackedVector2Array()
			var chain_color := Color()
			for i in n:
				var va := int(loop[i])
				var eid := _doc.edges.find_between(va, int(loop[(i + 1) % n]))
				if eid == -1 or covered.has(eid) or not _selection.has(SelectionModel.Kind.EDGE, eid):
					chain = _flush_highlight_chain(chain, chain_color)
					continue
				covered[eid] = true
				if seams.has(eid):
					chain = _flush_highlight_chain(chain, chain_color)
					continue
				var e := _doc.edges.get_edge(eid)
				if e.hidden or not _doc.layers.is_visible(e.layer):
					chain = _flush_highlight_chain(chain, chain_color)
					continue  # a face-bounded edge is visible with its (visible) face, bar its own flags
				var color := _edge_highlight_draw_color(e)
				var seg := _edge_world_points_cached(eid, e)
				if e.a != va:
					seg = seg.duplicate()  # never reverse the cached samples in place
					seg.reverse()
				if chain.is_empty() or color != chain_color or not chain[chain.size() - 1].is_equal_approx(seg[0]):
					chain = _flush_highlight_chain(chain, chain_color)
					chain = seg.duplicate()
					chain_color = color
				else:
					chain.append_array(seg.slice(1))
			_flush_highlight_chain(chain, chain_color)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		if covered.has(eid) or not TopologyOps.edge_visible(_doc, eid):
			continue
		var e := _doc.edges.get_edge(eid)
		_add_highlight_path(_edge_world_points_cached(eid, e), _edge_highlight_draw_color(e), 3.0)


## `_edge_world_points(e)` for edge `eid`, sampled once per `_art_serial` -- a selection change
## rebuilds the highlight paths, but the edges themselves have not moved, so the second shape added
## to a selection does not re-sample the first one's edges. Callers must not mutate the result.
func _edge_world_points_cached(eid: int, e: EdgeData) -> PackedVector2Array:
	if _edge_pts_serial != _art_serial:
		_edge_pts_cache.clear()
		_edge_pts_serial = _art_serial
	if not _edge_pts_cache.has(eid):
		_edge_pts_cache[eid] = _edge_world_points(e)
	return _edge_pts_cache[eid]


## A selected edge's highlight colour as drawn: `edge_highlight_color` times its layer's opacity.
func _edge_highlight_draw_color(e: EdgeData) -> Color:
	var base := edge_highlight_color(e, true)
	return Color(base.r, base.g, base.b, base.a * _layer_draw_opacity(e.layer))


## Stores a non-empty edge chain as one highlight path and hands back an empty chain to start over.
func _flush_highlight_chain(chain: PackedVector2Array, color: Color) -> PackedVector2Array:
	if chain.size() >= 2:
		_add_highlight_path(chain, color, 3.0)
	return PackedVector2Array()


func _add_highlight_path(pts: PackedVector2Array, color: Color, width_px: float) -> void:
	_hl_paths.append(pts)
	_hl_boxes.append(_bbox_of(pts))
	_hl_colors.append(color)
	_hl_widths.append(width_px)


## The edges of the straight sides two faces of ONE compound shape share, among `fids` -- the cut
## lines a holed region was split along (.claude/docs/COMPOUND_SHAPES.md), which trace no outline of
## the shape, so a hover or selection outline leaves them out. A side counts when another face of the
## same compound in `fids` runs the same two positions the other way (pieces meet by POSITION, each
## with its own vertices and edge). Only pieces that are both in `fids` count -- a lone selected piece
## still outlines its own cut sides. Empty, after one pass over `fids`, when none is a compound part.
func _compound_seam_edges(fids: Array[int]) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	var by_face := _compound_seam_sides(fids)
	for fid in by_face:
		for eid in by_face[fid]:
			out[eid] = true
	return out


## `_compound_seam_edges` per face: face id -> the edges of its seam sides, in loop order (only faces
## that have one). Positions are matched first and an edge resolved only for a side with a twin, so a
## whole converted silhouette -- thousands of sides, the wireframe's case (`_wire_seam_sides`) -- costs
## little more than reading its vertex positions once.
func _compound_seam_sides(fids: Array[int]) -> Dictionary[int, PackedInt32Array]:
	var out: Dictionary[int, PackedInt32Array] = {}
	var roots: Dictionary[int, bool] = {}
	for fid in fids:
		var f := _doc.faces.get_face(fid)
		if f != null and f.part_of != -1:
			roots[f.part_of] = true
	if roots.is_empty():
		return out
	# Compound primary -> {Vector4(from, to): Vector2i(face, side index)}.
	var by_root: Dictionary[int, Dictionary] = {}
	var members: Array[int] = []
	var positions: Array[PackedVector2Array] = []  # parallel to `members`, read once
	for fid in fids:
		var f := _doc.faces.get_face(fid)
		if f == null:
			continue
		var root := f.part_of if f.part_of != -1 else fid
		if not roots.has(root):
			continue
		if not by_root.has(root):
			by_root[root] = {}
		var sides: Dictionary = by_root[root]
		var n := f.loop.size()
		var pos := PackedVector2Array()
		pos.resize(n)
		for i in n:
			pos[i] = _doc.vertices.get_pos(int(f.loop[i]))
		for i in n:
			var pa := pos[i]
			var pb := pos[(i + 1) % n]
			sides[Vector4(pa.x, pa.y, pb.x, pb.y)] = Vector2i(fid, i)
		members.append(fid)
		positions.append(pos)
	for m in members.size():
		var fid := members[m]
		var f := _doc.faces.get_face(fid)
		var sides: Dictionary = by_root[f.part_of if f.part_of != -1 else fid]
		var pos := positions[m]
		var n := pos.size()
		var found := PackedInt32Array()
		for i in n:
			var pa := pos[i]
			var pb := pos[(i + 1) % n]
			var twin: Vector2i = sides.get(Vector4(pb.x, pb.y, pa.x, pa.y), Vector2i(-1, -1))
			if twin.x == -1 or twin.x == fid:
				continue
			var eid := _straight_side_edge(f.loop, i)
			var tf := _doc.faces.get_face(twin.x)
			if eid != -1 and _straight_side_edge(tf.loop, twin.y) != -1:
				found.append(eid)
		if not found.is_empty():
			out[fid] = found
	return out


## The edge of side `i` of `loop` when it is STRAIGHT, else -1 (a seam is a straight cut line).
func _straight_side_edge(loop: PackedInt32Array, i: int) -> int:
	var eid := _doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % loop.size()]))
	if eid == -1 or _doc.edges.get_edge(eid).is_curved():
		return -1
	return eid


## `fid`'s outline as polylines in WORLD space: its cached rings (`_entry_outline_rings`), each closed,
## when none of its sides is in `seams`; otherwise the runs of its other sides, each traced from its
## own edge's samples, so a compound's shared cut lines are left out.
func _face_outline_paths(fid: int, entry: Dictionary, seams: Dictionary[int, bool]) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var loop := _doc.faces.get_face(fid).loop
	var n := loop.size()
	var eids := PackedInt32Array()
	var cut_at := -1
	if not seams.is_empty():
		for i in n:
			var eid := _doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
			eids.append(eid)
			if cut_at == -1 and seams.has(eid):
				cut_at = i
	if cut_at == -1:
		for ring: PackedVector2Array in _entry_outline_rings(entry):
			if ring.size() >= 2:
				var closed := ring.duplicate()
				closed.append(ring[0])
				out.append(closed)
		return out
	var chain := PackedVector2Array()
	for k in range(1, n + 1):  # from just past a seam, so every run is contiguous
		var i := (cut_at + k) % n
		var eid := eids[i]
		if seams.has(eid):
			if chain.size() >= 2:
				out.append(chain)
			chain = PackedVector2Array()
			continue
		var va := int(loop[i])
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([_doc.vertices.get_pos(va), _doc.vertices.get_pos(int(loop[(i + 1) % n]))])
		else:
			var e := _doc.edges.get_edge(eid)
			seg = _edge_world_points_cached(eid, e)
			if e.a != va:
				seg = seg.duplicate()  # never reverse the cached samples in place
				seg.reverse()
		if chain.is_empty():
			chain = seg.duplicate()
		else:
			chain.append_array(seg.slice(1))
	if chain.size() >= 2:
		out.append(chain)
	return out


## Selection changed: only the overlay repaints, and the cached highlight paths are stale.
func _on_selection_changed() -> void:
	_sel_rev += 1
	_queue_overlay_redraw()


## Highlights every HOVERED edge (see `_draw_one_edge`) -- a selected one is part of the cached
## selection paths (`_ensure_selection_highlight`). An edge answers visibility with its faces
## (TopologyOps.edge_visible), exactly like picking does. `seams` (the hovered compound's shared cut
## lines, `_hover_seam_edges`) are left out.
func _draw_edge_highlights(cull: Rect2, seams: Dictionary[int, bool] = {}) -> void:
	var ids: Dictionary[int, bool] = _hover_preview_e.duplicate()
	if _hover_kind == SelectionModel.Kind.EDGE and _hover_id != -1:
		ids[_hover_id] = true
	for eid in ids:
		var e := _doc.edges.get_edge(eid)
		if e == null or seams.has(eid) or not _edge_intersects(e, cull) or not TopologyOps.edge_visible(_doc, eid):
			continue
		_draw_one_edge(e, eid, _layer_draw_opacity(e.layer))


## A hovered/selected Line's outline traces its CHAIN skeleton, not the resolved band -- the same
## "loop, not outline" rule a face's own hover/selection outline follows.
func _draw_line_overlays(cull: Rect2) -> void:
	var hovered_lid := _hover_id if _hover_kind == SelectionModel.Kind.LINE else -1
	var ids: Array[int] = []
	if hovered_lid != -1:
		ids.append(hovered_lid)
	var selected: Array[int] = []
	if not _selection_outline_hidden and _selection != null:
		selected = _selection.of_kind(SelectionModel.Kind.LINE)
	for lid in selected:
		if lid != hovered_lid:
			ids.append(lid)
	for lid in ids:
		var l := _doc.lines.get_line(lid)
		if l == null or l.hidden or not _doc.layers.is_visible(l.layer) or not _loop_intersects(l.chain, cull):
			continue
		var skel := _project_world(_line_world_points(l))
		if lid == hovered_lid:
			_ci.draw_polyline(skel, ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0)
		if selected.has(lid):
			_ci.draw_polyline(skel, ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 2.0)


## Switches the current layer's following draws to WORLD coordinates (the art layer's own mapping)
## -- for an overlay that reuses cached world polygons instead of projecting them point by point.
## Line widths passed while it is on are in cells, so divide a pixel width by the unit.
func _begin_world() -> void:
	var unit := _base_cell_px * _zoom
	_ci.draw_set_transform(_pan, 0.0, Vector2(unit, unit))


func _end_world() -> void:
	_ci.draw_set_transform(Vector2.ZERO)


## Traces each closed ring in `rings` (world space, under `_begin_world`).
func _draw_world_outline(rings: Array, color: Color, width: float, closed: bool = true) -> void:
	for ring: PackedVector2Array in rings:
		if ring.size() < 2:
			continue
		if not closed:
			_ci.draw_polyline(ring, color, width)
			continue
		var loop := ring.duplicate()
		loop.append(ring[0])
		_ci.draw_polyline(loop, color, width)


## `draw_colored_polygon`'s cached equivalent, and the reason `_face_poly_cache` stores a
## triangulation at all: `draw_colored_polygon` re-triangulates its polygon on the CPU on EVERY
## call (RenderingServer.canvas_item_add_polygon -> Geometry2D.triangulate_polygon, ear clipping,
## quadratic in the point count), which on a curve-sampled face is the single most expensive thing
## in a redraw — and `_draw` runs on every motion event of every drag. This submits the same
## triangles directly, reusing the indices cached alongside the face's own points. Same
## `canvas_item_add_triangle_array` idiom `_draw_linear_gradient_fill` already uses; a one-entry
## `colors` array is the engine's own "one flat color for every vertex" form.
func _draw_face_polygon(fid: int, pts: PackedVector2Array, color: Color,
		uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
	_draw_indexed_polygon(_face_indices(fid, pts), pts, color, uvs, tex)


## The shared submit step behind every cached polygon fill, grid faces and SVG nodes alike: hand
## RenderingServer a triangle list we already have indices for. Never route a filled polygon through
## `draw_colored_polygon` -- it re-runs ear clipping on the CPU on EVERY call (see CLAUDE.md "Face
## polygons are tessellated and triangulated once").
func _draw_indexed_polygon(idx: PackedInt32Array, pts: PackedVector2Array, color: Color,
		uvs: PackedVector2Array = PackedVector2Array(), tex: Texture2D = null) -> void:
	if idx.is_empty():
		return  # degenerate/self-intersecting: draw_colored_polygon would have failed the same way
	var tex_rid := tex.get_rid() if tex != null else RID()
	RenderingServer.canvas_item_add_triangle_array(_ci.get_canvas_item(), idx, pts,
		PackedColorArray([color]), uvs, PackedInt32Array(), PackedFloat32Array(), tex_rid)


## If `f.pattern_recipe` is linked: the recipe's pattern, tinted OVER by whichever tint the face
## currently has (gradient wins over vertex-color wins over flat, same priority the no-texture case
## below uses) — gradient tint (`TexturedGradientBaker`) and vertex-color tint
## (`TexturedVertexColorBaker`) are both genuine per-pixel spatial composites, flat tint is the
## recipe's own shader-uniform bake, unchanged from before texture became an independent overlay
## (see CLAUDE.md "Hand-painted texture fill"). Else, if `f.fill` matches a registered
## TextureLibrary marker color, that recipe's baked procedural pattern (implicit, unlinked,
## Texturized colors' own separate feature). Else the face's own tint alone: `f.gradient`'s pattern,
## vertex-color's own fill, or flat `f.fill`. Every pattern branch falls back to the flat/gradient/
## vertex-color tint while its bake is still in flight, or if a linked recipe id no longer resolves
## (deleted from another session).
func _draw_face_fill(f: FaceData, pts: PackedVector2Array, fid: int, dim: float = 1.0) -> void:
	var vcolors := _face_vertex_colors(f)
	if f.pattern_recipe != -1 and _texture_library != null and _texture_baker != null:
		var linked: TextureRecipe = _texture_library.get_recipe(f.pattern_recipe)
		if linked != null:
			if f.gradient != null:
				var poly := _bake_polygon(f, fid)
				var bbox := _bbox_of(poly)
				var ctex := _textured_gradient_baker.get_texture(fid, linked, f.gradient, bbox, poly, float(_doc.px_per_cell))
				if ctex != null:
					_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _bbox_uvs(pts, bbox), ctex)
					return
			elif not vcolors.is_empty():
				var vctex := _textured_vertex_color_baker.get_texture(fid, _doc, f, linked)
				if vctex != null:
					var vcbbox := _textured_vertex_color_baker.get_bbox(fid, _doc, f)
					_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _bbox_uvs(pts, vcbbox), vctex)
					return
			else:
				var ltex := _texture_baker.get_texture(linked, f.fill)
				if ltex != null:
					_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _face_uvs(pts, linked), ltex)
					return
		_draw_face_tint_fallback(f, pts, fid, dim)
		return
	if f.gradient != null and _gradient_baker != null:
		if f.gradient.kind == FaceGradient.Kind.LINEAR:
			_draw_linear_gradient_fill(pts, f.gradient, dim, _holed_tris(f, fid, pts))
		elif f.gradient.kind == FaceGradient.Kind.INNER_EDGE:
			var ipoly := _bake_polygon(f, fid)
			var ibbox := _bbox_of(ipoly)
			var itex := _inner_edge_gradient_baker.get_texture(fid, f.gradient, ibbox, ipoly, float(_doc.px_per_cell))
			if itex != null:
				_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _bbox_uvs(pts, ibbox), itex)
		else:
			var gtex := _gradient_baker.get_texture(fid, f.gradient)
			_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _gradient_uvs(pts, f.gradient), gtex)
		return
	if not vcolors.is_empty():
		_draw_vertex_color_fill(pts, f, fid, dim)
		return
	var recipe: TextureRecipe = _texture_library.recipe_for_color(f.fill) if _texture_library != null else null
	if recipe == null or _texture_baker == null:
		_draw_face_polygon(fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var tex := _texture_baker.get_texture(recipe)
	if tex == null:
		_draw_face_polygon(fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _face_uvs(pts, recipe), tex)


## Fallback while a linked-texture bake is still in flight (or its recipe id no longer resolves):
## draw the face's own tint alone, same "what it'll look like once flat, minus the texture" idiom
## the old single-branch code always fell back to. Also the editor-preview landing spot for the
## vertex-color + linked-texture combo (see _draw_face_fill above).
func _draw_face_tint_fallback(f: FaceData, pts: PackedVector2Array, fid: int, dim: float) -> void:
	if f.gradient != null and _gradient_baker != null:
		if f.gradient.kind == FaceGradient.Kind.LINEAR:
			_draw_linear_gradient_fill(pts, f.gradient, dim, _holed_tris(f, fid, pts))
		elif f.gradient.kind == FaceGradient.Kind.INNER_EDGE:
			var ipoly := _bake_polygon(f, fid)
			var ibbox := _bbox_of(ipoly)
			var itex := _inner_edge_gradient_baker.get_texture(fid, f.gradient, ibbox, ipoly, float(_doc.px_per_cell))
			if itex != null:
				_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _bbox_uvs(pts, ibbox), itex)
		else:
			var gtex := _gradient_baker.get_texture(fid, f.gradient)
			_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _gradient_uvs(pts, f.gradient), gtex)
		return
	var vcolors := _face_vertex_colors(f)
	if not vcolors.is_empty():
		_draw_vertex_color_fill(pts, f, fid, dim)
		return
	_draw_face_polygon(fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))


## Whether `f` has any explicit per-vertex paint override -- see VertexStore.set_color. Empty
## (inactive) means "render exactly as before this feature," the non-breaking guarantee this
## feature relies on. Non-empty returns one color per f.loop entry, in order, falling back to the
## face's own flat fill for any corner without its own override.
func _face_vertex_colors(f: FaceData) -> PackedColorArray:
	var any := false
	var out := PackedColorArray()
	for vid in f.loop:
		var iv := int(vid)
		if _doc.vertices.has_color(iv):
			any = true
			out.append(_doc.vertices.get_color(iv))
		else:
			out.append(f.fill)
	return out if any else PackedColorArray()


## Mesh-vertex-color style fill: draws the baked `VertexColorBaker` raster for this face. That baker
## works in a translation-invariant LOCAL frame (2026-08-19 (7)) -- moving the whole shape (the
## common Shape/Face-mode drag) is a cache HIT, no rebake, only `get_bbox` reads the shape's current
## world position (cheap, every call) to place the already-baked texture correctly. See
## VertexColorBaker's own header comment for the full history: this replaced two earlier, narrower
## fixes ((5) cheap redraw-frequency key, (6) internally-computed zoom-stable bbox) that each solved
## one reported symptom without fixing the actual world-space-baking design flaw underneath.
func _draw_vertex_color_fill(pts: PackedVector2Array, f: FaceData, fid: int, dim: float) -> void:
	var tex := _vertex_color_baker.get_texture(fid, _doc, f)
	if tex == null:
		_draw_face_polygon(fid, pts, Color(f.fill.r, f.fill.g, f.fill.b, f.fill.a * dim))
		return
	var bbox := _vertex_color_baker.get_bbox(fid, _doc, f)
	_draw_face_polygon(fid, pts, Color(1.0, 1.0, 1.0, dim), _bbox_uvs(pts, bbox), tex)


## Face `f`'s boundary as the raster bakes see it (INNER_EDGE gradient, textured gradient): the
## curves sampled at a FIXED `BAKE_SAMPLE_UNIT` rather than the zoom-driven `_quantized_unit`. Both
## bakers key their cache on this polygon, so the drawn one -- re-sampled whenever zoom crosses a
## doubling -- re-baked every such face from scratch at each crossing (~80 ms on `human`). Cached per
## face like `_face_entry`, on the zoom-free signature.
func _bake_polygon(f: FaceData, fid: int) -> PackedVector2Array:
	var sig := _face_signature(f)
	if _doc.curved_faces:
		sig[0] = BAKE_SAMPLE_UNIT
	var entry: Dictionary = _bake_poly_cache.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = {"sig": sig, "pts": _face_world_points(f, BAKE_SAMPLE_UNIT)}
		_bake_poly_cache[fid] = entry
	return entry["pts"]


## Bounding box of a WORLD-space polygon -- the rect a linked-texture gradient composite, an
## INNER_EDGE gradient or a vertex-colour raster is baked into. Taken straight from the cached
## world polygon, never round-tripped through screen space: that round trip's float noise changed
## with every zoom notch, and both bakers key their cache on this rect and polygon, so each notch
## re-baked every such face from scratch.
func _bbox_of(pts: PackedVector2Array) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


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
## the shared edge is an internal mesh edge, not a seam between primitives. `pts` is WORLD space
## (the art pass).
func _draw_linear_gradient_fill(pts: PackedVector2Array, fg: FaceGradient, dim: float,
		tris: PackedInt32Array = PackedInt32Array()) -> void:
	var gradient := fg.to_gradient()
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	if tris.is_empty():
		_append_linear_regions(verts, colors, indices, fg.clip_linear_regions(pts), fg, gradient, dim)
	else:
		# A holed face (its `pts` are bridged, HOLES.md): clip each cached triangle, so the hole stays cut out.
		for k in range(0, tris.size() - 2, 3):
			var tri := PackedVector2Array([pts[tris[k]], pts[tris[k + 1]], pts[tris[k + 2]]])
			_append_linear_regions(verts, colors, indices, fg.clip_linear_regions(tri), fg, gradient, dim)
	if indices.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_ci.get_canvas_item(), indices, verts, colors)


func _append_linear_regions(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		regions: Dictionary, fg: FaceGradient, gradient: Gradient, dim: float) -> void:
	_append_flat_triangles(verts, colors, indices, regions["before"], fg.stops[0].color, dim)
	_append_gradient_triangles(verts, colors, indices, regions["band"], fg, gradient, dim)
	_append_flat_triangles(verts, colors, indices, regions["after"], fg.stops[fg.stops.size() - 1].color, dim)


## The cached triangles a holed face's linear gradient is clipped through; empty (clip the ring itself) otherwise.
func _holed_tris(f: FaceData, fid: int, pts: PackedVector2Array) -> PackedInt32Array:
	return _face_indices(fid, pts) if f.has_holes() else PackedInt32Array()


## Triangulates `region` (world space) and appends its triangles to the shared `verts`/`colors`/
## `indices` batch, every vertex the same flat `color` (dim-multiplied alpha).
func _append_flat_triangles(verts: PackedVector2Array, colors: PackedColorArray, indices: PackedInt32Array,
		region: PackedVector2Array, color: Color, dim: float) -> void:
	if region.size() < 3:
		return
	var tris := Geometry2D.triangulate_polygon(region)
	if tris.is_empty():
		return
	var base := verts.size()
	var c := Color(color.r, color.g, color.b, color.a * dim)
	verts.append_array(region)
	for p in region:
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
	verts.append_array(region)
	for p in region:
		var c := gradient.sample(fg.axis_t(p))
		colors.append(Color(c.r, c.g, c.b, c.a * dim))
	for idx in tris:
		indices.append(base + idx)


## UV per (world-space) boundary point, in source-pixel units divided by the recipe's tiling period
## — matches ShaderCodegen.library_shader's `pixel_uv / tiling` convention so the editor preview and
## the game render the pattern at the same scale regardless of pan/zoom.
func _face_uvs(pts: PackedVector2Array, recipe: TextureRecipe) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	var px_per_cell := float(_doc.px_per_cell)
	var tiling := maxf(recipe.tiling, 0.0001)
	for p in pts:
		uvs.append((p * px_per_cell) / tiling)
	return uvs


## UV per (world-space) boundary point for a gradient fill — each point projected through the
## gradient's own axis/center-radius math.
func _gradient_uvs(pts: PackedVector2Array, fg: FaceGradient) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(fg.uv_for(p))
	return uvs


## Plain 0..1 UV across `bbox` for world-space `pts` -- used for a TexturedGradientBaker composite,
## since tiling/gradient are already baked into that image at its own resolution; no need for
## _face_uvs' tiled-pattern math on top.
func _bbox_uvs(pts: PackedVector2Array, bbox: Rect2) -> PackedVector2Array:
	var uvs := PackedVector2Array()
	var sx := 1.0 / bbox.size.x if bbox.size.x > 0.0 else 0.0
	var sy := 1.0 / bbox.size.y if bbox.size.y > 0.0 else 0.0
	for p in pts:
		uvs.append(Vector2((p.x - bbox.position.x) * sx, (p.y - bbox.position.y) * sy))
	return uvs


## An edge has no visible outline of its own -- every visible outline comes from a face's own fill or outline, or a
## ribbon-shape line (see CLAUDE.md). This draws
## only the selection/hover highlight, so an edge stays locatable while editing (Edge/Curve mode has
## no other way to see or confirm a click landed on it, and the face-selection overlay in
## `_draw_faces_and_edges` only fires for a whole-FACE selection, never an individual edge).
## The highlight color `_draw_one_edge` paints an edge with, before the layer-opacity multiply.
## A selected CUBIC edge gets its own deeper orange so the two curve approaches (one midpoint
## handle vs two endpoint handles) are distinguishable on canvas at a glance; STRAIGHT and QUAD
## share the ordinary selection amber, and hover is one cyan for every kind. Static and split out
## from the draw call purely so it's unit-testable without a draw pass.
static func edge_highlight_color(e: EdgeData, selected: bool) -> Color:
	if not selected:
		return ThemeProvider.COLOR_EDGE_HOVER
	if e.curve == EdgeData.CurveKind.CUBIC:
		return ThemeProvider.COLOR_EDGE_SELECTED_CUBIC
	return ThemeProvider.COLOR_EDGE_SELECTED


func _draw_one_edge(e: EdgeData, eid: int, layer_opacity: float) -> void:
	if e.hidden:
		return
	var selected := not _selection_outline_hidden and _selection != null \
		and _selection.has(SelectionModel.Kind.EDGE, eid)
	var hovered := (_hover_kind == SelectionModel.Kind.EDGE and _hover_id == eid) or _hover_preview_e.has(eid)
	if not selected and not hovered:
		return
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	var a := _world_screen(pa)
	var b := _world_screen(pb)
	var base_color := edge_highlight_color(e, selected)
	var color := Color(base_color.r, base_color.g, base_color.b, base_color.a * layer_opacity)
	var width := 3.0 if selected else HOVER_EDGE_WIDTH
	if e.is_curved():
		_ci.draw_polyline(_curve_screen_points(e), color, width)
	else:
		_ci.draw_line(a, b, color, width)


## Whether vertex `vid`'s handle may draw at all -- on a visible layer, inside the edit scope, and
## not Component-locked (instance geometry is self-healing every resync tick, see
## .claude/docs/COMPONENTS.md, so its handle is never drawn -- grabbing it would only get silently
## reverted next tick; EditTool gates the pick itself the same way). None of that depends on the view
## or the hover, so each answer is kept until the document, the selection or the edit focus moves
## (`_sync_vertex_gates`): a hover or a wheel notch in Vertex mode re-asks nothing. Filled lazily, for
## the vertices actually on screen, so a drag on a huge zoomed-in asset still gates only those.
func _vertex_gate(vid: int) -> bool:
	if _vtx_gate.has(vid):
		return _vtx_gate[vid]
	if _vtx_locked.is_empty():
		# ONE sweep for the lock set rather than a per-vertex predicate: each of the three underlying
		# queries is a linear scan, which made a per-vertex loop quadratic.
		_vtx_locked = {"set": ShapeComponentOps.instance_locked_vertices(_doc)}
	var locked: Dictionary = _vtx_locked["set"]
	var ok := _vertex_on_visible_layer(vid) and _vertex_in_edit_scope(vid) and not locked.has(vid)
	_vtx_gate[vid] = ok
	return ok


## Drops every cached `_vertex_gate` answer once what they depend on has moved.
func _sync_vertex_gates() -> void:
	var key := Vector3i(_art_serial, _sel_rev, _focus_rev)
	if key == _vtx_gate_key:
		return
	_vtx_gate_key = key
	_vtx_gate.clear()
	_vtx_locked = {}


func _draw_vertices() -> void:
	if not vertices_visible():
		return
	_sync_vertex_gates()
	var unit := _base_cell_px * _zoom
	# A handle is a fixed few px wide however far out the zoom is, so unlike a face this culls
	# against the plain visible rect (grown by one handle's own reach), not a padded one -- there is
	# no curve bulge to account for. Tested FIRST: it is a pure arithmetic reject, where each of the
	# gates below it costs a dictionary walk or more, once per vertex on a 15.6k-vertex asset.
	var view := _visible_world_rect().grow((VERTEX_RADIUS + 8.0) / (_base_cell_px * _zoom))
	for vid in _doc.vertices.ids():
		var world := _doc.vertices.get_pos(vid)
		if not view.has_point(world):
			continue
		if not _vertex_gate(vid):
			continue
		_draw_vertex_handle(vid, _pan + world * unit, false)


## One vertex handle at screen point `p`: its dot (selection-coloured), a ring when it sits off the
## whole-cell grid, and -- `hovered` -- a glow plus a slightly bigger dot.
func _draw_vertex_handle(vid: int, p: Vector2, hovered: bool) -> void:
	var selected := _selection != null and _selection.has(SelectionModel.Kind.VERTEX, vid)
	var r := VERTEX_RADIUS
	var color := ThemeProvider.COLOR_VERTEX_SELECTED if selected else ThemeProvider.COLOR_VERTEX
	if hovered:
		_ci.draw_circle(p, r + 6.0, ThemeProvider.COLOR_VERTEX_HOVER_GLOW)
		_ci.draw_arc(p, r + 4.0, 0.0, TAU, 28, ThemeProvider.COLOR_VERTEX_HOVER, 2.0)
		r += 1.0
	if _doc.vertices.is_decimal(vid):
		_ci.draw_arc(p, r + 2.0, 0.0, TAU, 20, ThemeProvider.COLOR_VERTEX_DECIMAL, 1.0)
	_ci.draw_circle(p, r, color)


## The hovered handle(s) -- the hovered vertex and a Layers-panel row's hover preview -- redrawn in
## the overlay over their plain `_handles_layer` twin, so moving the cursor never repaints the rest.
func _draw_hovered_vertices() -> void:
	if not vertices_visible():
		return
	var ids: Dictionary[int, bool] = _hover_preview_v.duplicate()
	if _hover_kind == SelectionModel.Kind.VERTEX and _hover_id != -1:
		ids[_hover_id] = true
	if ids.is_empty():
		return
	_sync_vertex_gates()
	var view := _visible_world_rect().grow((VERTEX_RADIUS + 8.0) / (_base_cell_px * _zoom))
	for vid in ids:
		if not _doc.vertices.has(vid):
			continue
		var world := _doc.vertices.get_pos(vid)
		if view.has_point(world) and _vertex_gate(vid):
			_draw_vertex_handle(vid, _world_screen(world), true)


## Stray edges (a red line) and vertices (a red dot with a glow) -- see OrphanScan. Drawn regardless of
## the vertex View Option, edit scope, layer visibility and Component locks: a broken element is a
## diagnostic, and the whole point is that it is not attached to anything that would scope or hide it.
## A selected stray vertex keeps its blue selection ring so a click still visibly registers.
func _draw_orphans() -> void:
	if not orphans_highlighted():
		return
	for eid in _orphan_edges:
		var e := _doc.edges.get_edge(eid)
		if e == null:
			continue
		if e.is_curved():
			_ci.draw_polyline(_curve_screen_points(e), ThemeProvider.COLOR_ORPHAN, 3.0)
		else:
			_ci.draw_line(_world_screen(_doc.vertices.get_pos(e.a)), _world_screen(_doc.vertices.get_pos(e.b)), ThemeProvider.COLOR_ORPHAN, 3.0)
	var view := _visible_world_rect().grow((VERTEX_RADIUS + 8.0) / (_base_cell_px * _zoom))
	for vid in _orphan_vertices:
		if not _doc.vertices.has(vid):
			continue
		var world := _doc.vertices.get_pos(vid)
		if not view.has_point(world):
			continue
		var p := _world_screen(world)
		_ci.draw_circle(p, VERTEX_RADIUS + 6.0, ThemeProvider.COLOR_ORPHAN_GLOW)
		_ci.draw_circle(p, VERTEX_RADIUS + 1.0, ThemeProvider.COLOR_ORPHAN)
		if _selection != null and _selection.has(SelectionModel.Kind.VERTEX, vid):
			_ci.draw_arc(p, VERTEX_RADIUS + 3.5, 0.0, TAU, 20, ThemeProvider.COLOR_VERTEX_SELECTED, 2.0)


## Public wrapper for `_vertex_on_visible_layer` -- lets EditTool exclude a hidden shape's vertex
## from smart-alignment-guide candidates (drag/align-preview must ignore hidden geometry the same
## way rendering already does).
func vertex_visible(vid: int) -> bool:
	return _vertex_on_visible_layer(vid)


## A vertex has no layer of its own -- see TopologyOps.vertex_visible, the shared predicate every
## pick/selection path answers this with.
func _vertex_on_visible_layer(vid: int) -> bool:
	return TopologyOps.vertex_visible(_doc, vid)


## Which vertex handles are shown: everything, when the Layers panel has nothing selected
## (`_edit_focus_vertices` empty -- no restriction at all); otherwise the UNION of `_edit_focus_vertices`
## (every vertex of whatever's selected in the Layers panel -- a shape's OWN vertices, a layer's, a Line's;
## kept in sync by `LayerRowsController.on_panel_selection_changed`) with whatever `_selection` currently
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
			for ring in f.rings():
				for v in ring:
					if not _edit_focus_vertices.has(int(v)):
						whole_in_focus = false
						break
				if not whole_in_focus:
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
	for ring in f.rings():
		for v in ring:
			if not _vertex_in_selection(int(v)):
				return false
	return true


## Bezier handle(s) for every edge in `curve_handle_scope_ids()` -- the hover-driven one from
## `set_curve_handles` plus the pinned selection from `set_curve_handle_pins` (empty: nothing to
## draw). Per handle: a guide line from its own anchor (chord-midpoint, or `a`/`b` for CUBIC's two
## slots) to the handle, plus a dot at the handle -- one pair per entry in
## `EdgeData.handle_points()`, so this scales to however many extra "force" handles (see CLAUDE.md
## "Multi-handle curved edges") the edge has, not just the primary 1 (QUAD)/2 (CUBIC). Extra
## handles draw in a distinct color from the primary.
func _draw_curve_handles() -> void:
	if not _pref_curve_handles:
		return
	for eid in curve_handle_scope_ids():
		_draw_curve_handles_for(eid)


func _draw_curve_handles_for(edge_id: int) -> void:
	var e := _doc.edges.get_edge(edge_id)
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
		_ci.draw_line(_world_screen(anchors[i]), _world_screen(pts[i]), line_color, 1.0)
		_ci.draw_circle(_world_screen(pts[i]), 4.0, dot_color)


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
	# The whole axis (line + both handles) sits near-transparent until the cursor approaches
	# either end, then solidifies together -- keeps it from competing with the fill underneath
	# while resting, without approaching one end leaving the line or other end looking abandoned.
	var approach := maxf(_gradient_handle_approach_alpha(p0_screen), _gradient_handle_approach_alpha(p1_screen))
	var line_color := ThemeProvider.COLOR_GRADIENT_HANDLE_LINE
	line_color.a *= approach
	_ci.draw_line(p0_screen, p1_screen, line_color, 1.5)
	if fg.kind == FaceGradient.Kind.RADIAL:
		_ci.draw_arc(p0_screen, p0_screen.distance_to(p1_screen), 0.0, TAU, 32, ThemeProvider.COLOR_GRADIENT_RADIUS_GUIDE, 1.0)
	# p0 (origin — "move the whole axis") is a circle; p1 (direction + radius — "resize/rotate") is
	# a square, mirroring how Figma's own on-canvas gradient handles differentiate the two roles.
	var handle_color := ThemeProvider.COLOR_GRADIENT_HANDLE
	handle_color.a *= approach
	_ci.draw_circle(p0_screen, GRADIENT_HANDLE_RADIUS, handle_color)
	_ci.draw_rect(Rect2(p1_screen - Vector2(GRADIENT_HANDLE_RADIUS, GRADIENT_HANDLE_RADIUS), Vector2(GRADIENT_HANDLE_RADIUS, GRADIENT_HANDLE_RADIUS) * 2.0), handle_color, true)


## Dim-to-solid alpha for one gradient axis handle: rest alpha (`GRADIENT_HANDLE_DIM_ALPHA`, or 0.0
## if the Gradient panel's "fully transparent" checkbox is on) ramping to 1.0 as `_cursor_screen`
## closes in over `GRADIENT_HANDLE_APPROACH_RADIUS` px -- unless "stay transparent on approach" is
## also on, which pins the result at rest alpha regardless of cursor distance.
func _gradient_handle_approach_alpha(handle_screen: Vector2) -> float:
	var rest_alpha := 0.0 if _gradient_handles_fully_transparent else GRADIENT_HANDLE_DIM_ALPHA
	if _gradient_handles_transparent_on_approach:
		return rest_alpha
	var dist := _cursor_screen.distance_to(handle_screen)
	var t := 1.0 - clampf(dist / GRADIENT_HANDLE_APPROACH_RADIUS, 0.0, 1.0)
	return lerpf(rest_alpha, 1.0, t)


## A hollow ghost handle with a "+" at the cell where a press would drop a new vertex — shown while
## hovering an edge in Vertex mode, so the insert point is previewed before committing.
func _draw_insert_preview() -> void:
	if not _insert_preview:
		return
	var p := _world_screen(_insert_pos)
	var r := VERTEX_RADIUS_SELECTED + 1.0
	_ci.draw_circle(p, r + 3.0, ThemeProvider.COLOR_VERTEX_HOVER_GLOW)
	_ci.draw_arc(p, r, 0.0, TAU, 28, ThemeProvider.COLOR_VERTEX_HOVER, 2.0)
	var s := 3.0
	_ci.draw_line(p - Vector2(s, 0.0), p + Vector2(s, 0.0), ThemeProvider.COLOR_VERTEX_HOVER, 1.5)
	_ci.draw_line(p - Vector2(0.0, s), p + Vector2(0.0, s), ThemeProvider.COLOR_VERTEX_HOVER, 1.5)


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
	_ci.draw_colored_polygon(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
	var loop := pts.duplicate()
	loop.append(pts[0])
	_ci.draw_polyline(loop, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)
	for c in _shape_corners:
		_ci.draw_circle(_cell_screen(c), 2.5, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE)


## A faint-filled, accent-outlined ghost of the loop a click would fill in Face mode — shown while
## hovering empty space enclosed by edges, so the fill region is previewed before committing.
func _draw_fill_preview() -> void:
	if not _fill_preview or _fill_loop.size() < 3:
		return
	var pts := PackedVector2Array()
	for c in _fill_loop:
		pts.append(_world_screen(c))
	_ci.draw_colored_polygon(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
	var loop := pts.duplicate()
	loop.append(pts[0])
	_ci.draw_polyline(loop, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)


## The Line tool's in-progress open-path ghost -- resolves the chain through FaceOutline.resolve_open
## (the same function a committed Line draws/bakes with) and fills+outlines each resulting band, the
## `_draw_shape_preview` idiom. Uncached (draw_colored_polygon, not the triangle-array indexed path
## `_draw_line_outline` uses) since this is one single live-dragged object, not a redraw sweep over
## every Line in the document -- the same tradeoff `_draw_shape_preview`'s own ghost already makes.
func _draw_line_preview() -> void:
	if not _line_preview or _line_pts.size() < 2:
		return
	var res := FaceOutline.resolve_open(_line_pts, _line_preview_width, _line_preview_join, _line_preview_cap)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	for i in outers.size():
		var bridged: PackedVector2Array = SvgFlatten.bridged_polygon(outers[i], hole_lists[i])
		if bridged.size() < 3:
			continue
		var pts := PackedVector2Array()
		for p in bridged:
			pts.append(_world_screen(p))
		_ci.draw_colored_polygon(pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
		var loop := pts.duplicate()
		loop.append(pts[0])
		_ci.draw_polyline(loop, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5)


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
		_ci.draw_colored_polygon(screen_pts, ThemeProvider.COLOR_SHAPE_PREVIEW_FILL)
		var closed := screen_pts.duplicate()
		closed.append(screen_pts[0])
		_ci.draw_polyline(closed, line_color, 1.5)
	for edge_pts in _dup_scale_edges:
		if edge_pts.size() < 2:
			continue
		var screen_line := PackedVector2Array()
		for p in edge_pts:
			screen_line.append(_world_screen(p))
		_ci.draw_polyline(screen_line, line_color, 1.5)


## The IN-PLACE ghost's own fill (see `_ghost_in_place`'s doc comment): submits ring `ring_i`'s
## pre-triangulated fill at THIS face's own paint-order slot in `_draw_faces_and_edges`, opaque
## (times layer opacity) like the real fill it stands in for -- never `draw_colored_polygon`, which
## would re-triangulate every ring on every redraw (CLAUDE.md "Face polygons are tessellated and
## triangulated once").
func _draw_ghost_ring_in_place(fid: int, layer_opacity: float) -> void:
	_draw_ghost_ring(_ghost_by_fid[fid], layer_opacity)


## Ring `ring_i` of the armed ghost, drawn from its pre-triangulated fill -- the in-place ghost's face
## stand-in and the Layer Outline preview's back-of-layer rings both.
func _draw_ghost_ring(ring_i: int, layer_opacity: float) -> void:
	var ring: PackedVector2Array = _ghost_rings[ring_i] if ring_i < _ghost_rings.size() else PackedVector2Array()
	if ring.size() < 3:
		return
	var idx := _ghost_indices[ring_i] if ring_i < _ghost_indices.size() else PackedInt32Array()
	var color: Color = _ghost_colors[ring_i] if ring_i < _ghost_colors.size() else ThemeProvider.COLOR_SHAPE_PREVIEW_FILL
	color.a *= layer_opacity
	_draw_indexed_polygon(idx, ring, color)  # world space: this is the art pass


## Ghost of a planned whole-shape rewrite. Subtract's own look (unchanged): one filled polygon +
## outline per already-bridged region ring, translucent and tinted by the source face's own fill,
## uncached like _draw_dup_scale_preview/_draw_line_preview -- this is one debounced whole-operation
## ghost rebuilt from scratch on every panel tick, and these rings have no face ids yet, so caching by
## id is impossible. ShapeSimplify's own IN-PLACE mode already drew its opaque fill inline in
## `_draw_faces_and_edges` (`_draw_ghost_ring_in_place`) -- this only adds its thin preview outline
## (traced from the UNbridged `_ghost_outlines`, not the bridged fill rings, so a bridge's keyhole
## channel is never drawn as a seam) plus a dot per survivor: a circle for a smooth one, a small
## square for a corner, so the reduced result's own vertex count and placement read at a glance
## without the amber selection outline (suppressed separately, see `_selection_outline_hidden`)
## fighting for attention on the very shape being previewed.
func _draw_shape_ghost() -> void:
	if not _ghost_armed:
		return
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return
	if _ghost_in_place:
		_begin_world()
		_draw_world_outline(_ghost_outlines, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5 / unit,
			not _ghost_outlines_open)
		_end_world()
		for p in _ghost_dots_smooth:
			_ci.draw_circle(_world_screen(p), 3.0, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE)
		for p in _ghost_dots_corner:
			var s := _world_screen(p)
			_ci.draw_rect(Rect2(s - Vector2(3.0, 3.0), Vector2(6.0, 6.0)), ThemeProvider.COLOR_SHAPE_PREVIEW_LINE)
		if _ghost_axis_a != _ghost_axis_b:
			_ci.draw_dashed_line(_world_screen(_ghost_axis_a), _world_screen(_ghost_axis_b),
				ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5, 6.0)
		return
	_begin_world()
	for i in _ghost_rings.size():
		var ring := _ghost_rings[i]
		if ring.size() < 3:
			continue
		var fill_color: Color = _ghost_colors[i] if i < _ghost_colors.size() else ThemeProvider.COLOR_SHAPE_PREVIEW_FILL
		fill_color.a = 0.55
		_ci.draw_colored_polygon(ring, fill_color)
		if _ghost_outlines.is_empty():
			_draw_world_outline([ring], ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5 / unit)
	if not _ghost_outlines.is_empty():
		_draw_world_outline(_ghost_outlines, ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, 1.5 / unit)
	_end_world()


## The whole-asset ghost (see `_ghost_exclusive`): every ring submitted in WORLD space (the art pass)
## through the shared indexed path with the planner's own triangle lists, so pan and zoom cost
## nothing. Its target export frame is the overlay's (`_draw_asset_ghost_frame`).
func _draw_asset_ghost() -> void:
	for i in _ghost_rings.size():
		var idx := _ghost_indices[i] if i < _ghost_indices.size() else PackedInt32Array()
		var color: Color = _ghost_colors[i] if i < _ghost_colors.size() else ThemeProvider.COLOR_SHAPE_PREVIEW_FILL
		_draw_indexed_polygon(idx, _ghost_rings[i], color)


## The whole-asset ghost's target export frame, outlined over it (overlay pass, screen space).
func _draw_asset_ghost_frame() -> void:
	if _ghost_frame.size.x > 0 and _ghost_frame.size.y > 0:
		var a := _world_screen(Vector2(_ghost_frame.position))
		var b := _world_screen(Vector2(_ghost_frame.position + _ghost_frame.size))
		_ci.draw_rect(Rect2(a, b - a), ThemeProvider.COLOR_SHAPE_PREVIEW_LINE, false, 1.5)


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
		_ci.draw_dashed_line(Vector2(sx, 0.0), Vector2(sx, size.y), col_x, 1.0, 4.0)
	if _align_has_y:
		var col_y := ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE if _align_y_outside else ThemeProvider.COLOR_ALIGN_GUIDE
		var sy := _world_screen(Vector2(0.0, _align_y)).y
		_ci.draw_dashed_line(Vector2(0.0, sy), Vector2(size.x, sy), col_y, 1.0, 4.0)
	for vid in _align_highlight:
		_draw_align_highlight(vid, ThemeProvider.COLOR_ALIGN_GUIDE)
	for vid in _align_highlight_outside:
		_draw_align_highlight(vid, ThemeProvider.COLOR_ALIGN_GUIDE_OUTSIDE)


func _draw_align_highlight(vid: int, col: Color) -> void:
	if not _doc.vertices.has(vid):
		return
	var p := _world_screen(_doc.vertices.get_pos(vid))
	_ci.draw_circle(p, VERTEX_RADIUS_SELECTED + 3.0, Color(col, 0.28))
	_ci.draw_arc(p, VERTEX_RADIUS_SELECTED + 1.0, 0.0, TAU, 28, col, 2.0)


## Same dashed-guide-line + highlight-ring drawing as _draw_alignment_guides, for a curve/gradient
## handle drag's own alignment magnet (see HandleAlign.snap) -- always COLOR_ALIGN_GUIDE, no
## own-shape/outside split, since candidates are already pre-scoped to "same kind, same shape."
func _draw_handle_alignment_guides() -> void:
	if not _handle_align_has_x and not _handle_align_has_y:
		return
	if _handle_align_has_x:
		var sx := _world_screen(Vector2(_handle_align_x, 0.0)).x
		_ci.draw_dashed_line(Vector2(sx, 0.0), Vector2(sx, size.y), ThemeProvider.COLOR_ALIGN_GUIDE, 1.0, 4.0)
	if _handle_align_has_y:
		var sy := _world_screen(Vector2(0.0, _handle_align_y)).y
		_ci.draw_dashed_line(Vector2(0.0, sy), Vector2(size.x, sy), ThemeProvider.COLOR_ALIGN_GUIDE, 1.0, 4.0)
	for p in _handle_align_highlight:
		var sp := _world_screen(p)
		_ci.draw_circle(sp, VERTEX_RADIUS_SELECTED + 3.0, Color(ThemeProvider.COLOR_ALIGN_GUIDE, 0.28))
		_ci.draw_arc(sp, VERTEX_RADIUS_SELECTED + 1.0, 0.0, TAU, 28, ThemeProvider.COLOR_ALIGN_GUIDE, 2.0)


## Bold subdivision lines at every _tile_grid_scale cells (skips 0/n -- those already coincide
## with the existing axis outline lines), so every in-game tile boundary is visible on the canvas.
func _draw_tile_grid() -> void:
	if not _tile_grid_on or _tile_grid_scale <= 0:
		return
	if _doc.tile_period > 0:
		var n := _doc.tile_period
		var i := _tile_grid_scale
		while i < n:
			var top := _cell_screen(Vector2i(i, 0))
			var bottom := _cell_screen(Vector2i(i, n))
			_ci.draw_line(top, bottom, ThemeProvider.COLOR_TILE_GRID, 2.0)
			var left := _cell_screen(Vector2i(0, i))
			var right := _cell_screen(Vector2i(n, i))
			_ci.draw_line(left, right, ThemeProvider.COLOR_TILE_GRID, 2.0)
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
		_ci.draw_line(Vector2(x, 0.0), Vector2(x, size.y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		vi += _tile_grid_scale
	var hj := y0
	while hj <= y1:
		var y := _pan.y + hj * unit
		_ci.draw_line(Vector2(0.0, y), Vector2(size.x, y), ThemeProvider.COLOR_TILE_GRID, 2.0)
		hj += _tile_grid_scale


func _draw_select_box() -> void:
	if not _box_active:
		return
	var pa := _world_screen(_box_a)
	var pb := _world_screen(_box_b)
	var r := Rect2(pa, pb - pa).abs()
	_ci.draw_rect(r, ThemeProvider.COLOR_SELECT_BOX, true)
	_ci.draw_rect(r, ThemeProvider.COLOR_SELECT_BOX_BORDER, false, 1.0)


## Face `f`'s cached boundary polygon, `{sig, world, idx, rings, serial}`, rebuilt only when its
## `_face_signature` changed: WORLD-space points (its corners straight, or — when
## `_doc.curved_faces` is on — its boundary walked edge-by-edge so a curved side bulges the fill to
## match its outline), their triangulation, and the outline rings (see `_entry_outline_rings`).
##
## A dense curve sample (thousands of points on a heavily-refit boundary, e.g. Subtract Z's chained-
## boolean output -- .claude/docs/SUBTRACT.md) can come back genuinely self-intersecting at sample
## resolution even though the authored curve isn't; `Geometry2D.triangulate_polygon` then returns
## EMPTY, and `_draw_indexed_polygon`'s `idx.is_empty()` guard makes that face's FILL silently
## invisible while its edges/outline (which never go through this triangulation) keep drawing fine
## -- a shape that looks like it "lost its color" while its boundary still traces correctly. Real
## bug, 2026-09-19, hit by Subtract Z on the hood layer of a real converted asset (one region alone
## ~60k cells², the main body). On a direct-triangulation failure `FillTriangulator.ring` returns the
## PLANARIZED boundary instead: `merge_polygons(ring, ring)` resolves the self-crossing under the same
## nonzero rule SVG fill already implies, deterministically, and each resulting piece is guaranteed
## simple so it triangulates on its own. Pieces are concatenated into one flat point array with each
## piece's own triangle indices offset to match, so the rest of the draw path never needs to know a
## fallback happened.
func _face_entry(f: FaceData, fid: int) -> Dictionary:
	var sig := _face_signature(f)
	var entry: Dictionary = _face_poly_cache.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		# `rings` (outline rings) comes back empty when `world` itself is the one ring.
		var filled := FillTriangulator.holed(_face_world_points(f), _hole_world_points(f))
		entry = {"sig": sig, "world": filled["world"], "idx": filled["idx"], "rings": filled["rings"]}
		_face_poly_cache[fid] = entry
	entry["serial"] = _art_serial
	return entry


## `_face_entry`, minus the signature walk when the entry was already validated since the last full
## invalidation (`_art_serial`) -- nothing that changes face geometry can happen without one, since
## every document mutation redraws the whole canvas. The art pass validates every face it draws, so
## an overlay redraw (hover, selection, a zoom notch) reads its outlines for free.
func _face_entry_trusted(f: FaceData, fid: int) -> Dictionary:
	var entry: Dictionary = _face_poly_cache.get(fid, {})
	if not entry.is_empty() and int(entry.get("serial", -1)) == _art_serial:
		return entry
	return _face_entry(f, fid)


## The closed outlines to trace for a face entry (selection / hover): `[world]` -- one ring, the whole
## polygon -- for every face that triangulated directly, which is nearly all of them. A face that fell
## back to `FillTriangulator.planarized` has one ring per piece (plus one per hole) instead: its `world`
## is the pieces' points concatenated for the FILL's sake, so tracing it as one polyline draws a long
## straight line from each piece's last point to the next piece's first, and back to the very first
## one (real bug, 2026-09-20, `hair/path_007` of a converted asset -- a 2-crossing self-overlap; the
## stray lines also MOVED with zoom, since curve sample counts reshuffle which piece Clipper emits
## first).
func _entry_outline_rings(entry: Dictionary) -> Array:
	var rings: Array = entry["rings"]
	return [entry["world"]] if rings.is_empty() else rings


## Test seam: face `f`'s boundary in SCREEN space under the current view. Pass the face's own id to
## go through `_face_poly_cache` (what `tools/bench_draw.gd` times); -1 samples it fresh.
func _face_points(f: FaceData, fid: int = -1) -> PackedVector2Array:
	if fid == -1:
		return _project_world(_face_world_points(f))
	return _project_world(_face_entry(f, fid)["world"])


## Test seam: `_entry_outline_rings` for face `fid`, projected to screen -- call after
## `_face_points(f, fid)`, which fills the cache entry this reads.
func _face_outline_rings(fid: int, pts: PackedVector2Array) -> Array[PackedVector2Array]:
	var entry: Dictionary = _face_poly_cache.get(fid, {})
	if entry.is_empty() or (entry["rings"] as Array).is_empty():
		return [pts]
	var out: Array[PackedVector2Array] = []
	for ring: PackedVector2Array in entry["rings"]:
		out.append(_project_world(ring))
	return out


## The triangulation for the polygon `_face_entry(f, fid)` last cached — see `_draw_face_polygon`
## for why this is cached rather than left to `draw_colored_polygon`. Falls back to triangulating
## `pts` outright for a face that never went through the cache.
func _face_indices(fid: int, pts: PackedVector2Array) -> PackedInt32Array:
	var entry: Dictionary = _face_poly_cache.get(fid, {})
	if entry.is_empty():
		return Geometry2D.triangulate_polygon(pts) if pts.size() >= 3 else PackedInt32Array()
	return entry["idx"]


## Fill draw for `f`'s own painted outline (FaceData.has_outline() already checked by the caller) --
## drawn AFTER the fill (Figma's default outline-over-fill, matching SvgFlatten.node_geometry's own
## append order). Resolves through the same `FaceOutline.resolve_regions` AtlasBoundarySampler bakes
## with, so preview and bake can never disagree about a band. `group` is the compound members
## outlined together with `f` as their anchor (`CompoundOutline`) -- empty for a face that outlines
## alone. World space (the art pass). See .claude/docs/SHAPE_OUTLINES.md.
func _draw_face_outline(f: FaceData, fid: int, dim: float, group: Array = []) -> void:
	var entry := _outline_entry(f, fid, group)
	var idx_list: Array = entry["idx"]
	if idx_list.is_empty():
		return
	var world_list: Array = entry["world"]
	var c := Color(f.outline_color.r, f.outline_color.g, f.outline_color.b, f.outline_color.a * dim)
	for i in idx_list.size():
		_draw_indexed_polygon(idx_list[i], world_list[i], c)


## `f`'s cached drawable outline band(s), rebuilt only when the geometry/width/align/join actually
## changed -- the same invalidation `_face_entry`/`_svg_entry` use, and for the same reason: dragging
## one face's width must not touch any other face's cache. A compound group's band lives in its
## ANCHOR's slot, keyed by every member's own signature.
func _outline_entry(f: FaceData, fid: int, group: Array = []) -> Dictionary:
	var sig := _outline_signature(f, group)
	var entry: Dictionary = _outline_poly_cache.get(fid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_outline_entry(f, group, sig)
		_outline_poly_cache[fid] = entry
	return entry


## Every polygon in `world_list` projected to screen -- the test seams' view of a world-space cache.
func _project_list(world_list: Array) -> Array:
	var out: Array = []
	for world: PackedVector2Array in world_list:
		out.append(_project_world(world))
	return out


## Resolves `f`'s boundary ring -- or, for a compound group, every member's -- to real outline
## geometry (FaceOutline.resolve_regions) and bridges each band's own holes into one simple triangulatable
## polygon (SvgFlatten.bridged_polygon), the same keyhole technique `_build_svg_entry` already uses for
## drawing -- the bake subtracts a band's hole analytically instead (AtlasBoundarySampler._append_outline),
## so the bridge seam here is draw-only and never reaches the export. A band whose bridged polygon fails
## to triangulate (self-crossing) is split via SvgFlatten.planarize first, the same one-shot recovery
## `_build_svg_entry` falls back to, rather than silently drawing nothing for it.
func _build_outline_entry(f: FaceData, group: Array, sig: PackedFloat32Array) -> Dictionary:
	var regions: Array[Dictionary] = []
	if group.is_empty():
		regions.append(RegionBool.make(_face_world_points(f), _hole_world_points(f)))
	else:
		for gid in group:
			var gf := _doc.faces.get_face(int(gid))
			if gf != null:
				regions.append(RegionBool.make(_face_world_points(gf), _hole_world_points(gf)))
	var res := FaceOutline.resolve_regions(regions, f.outline_width, f.outline_align, f.outline_join)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var world: Array = []
	var idx: Array = []
	for i in outers.size():
		var bridged: PackedVector2Array = SvgFlatten.bridged_polygon(outers[i], hole_lists[i])
		var tri := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if tri.is_empty() and bridged.size() >= 3:
			for piece in SvgFlatten.planarize(bridged):
				world.append(piece)
				idx.append(Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array())
		else:
			world.append(bridged)
			idx.append(tri)
	return {"sig": sig, "world": world, "idx": idx}


## Exact (not hashed) fingerprint of everything `_build_outline_entry` reads for `f`: `_face_signature`
## (corner positions, per-side edge id, curve kind, blended control offsets, quantized zoom) plus
## the three outline fields that change the resolved BAND SHAPE -- and, for a compound group, every
## member's id and signature too (after a -1 marker no face signature can start with), so moving any
## piece rebuilds the group's band. `outline_color` is deliberately
## EXCLUDED -- it's applied at draw time in `_draw_face_outline`, not baked into the cached geometry,
## so a colour-only edit (e.g. a live colour-picker drag) re-uses the cached bands at zero Clipper/
## triangulation cost, the same split `_draw_face_fill` already makes between cached points and a
## per-call Color.
func _outline_signature(f: FaceData, group: Array = []) -> PackedFloat32Array:
	var sig := _face_signature(f)
	sig.append(f.outline_width)
	sig.append(float(f.outline_align))
	sig.append(float(f.outline_join))
	if not group.is_empty():
		sig.append(-1.0)
		for gid in group:
			var gf := _doc.faces.get_face(int(gid))
			sig.append(float(gid))
			if gf != null:
				sig.append_array(_face_signature(gf))
	return sig


## Drops cache entries for faces the document no longer has -- the `_outline_poly_cache` twin of
## `_prune_face_poly_cache`, same cheap-skip-while-counts-agree contract.
func _prune_outline_poly_cache() -> void:
	if _outline_poly_cache.size() <= _doc.faces.size():
		return
	for fid: int in _outline_poly_cache.keys():
		if not _doc.faces.has(fid):
			_outline_poly_cache.erase(fid)


## Fill draw for `l`'s own painted outline -- `_draw_face_outline`'s Line twin. A Line has no separate
## fill entry (it IS its outline), so this is its whole visible draw. Resolves through the same
## FaceOutline.resolve_open AtlasBoundarySampler bakes a Line's band with, so preview and bake can
## never disagree. See .claude/docs/LINES.md.
func _draw_line_outline(l: LineData, lid: int, dim: float) -> void:
	var entry := _line_entry(l, lid)
	var idx_list: Array = entry["idx"]
	if idx_list.is_empty():
		return
	var world_list: Array = entry["world"]
	var c := Color(l.outline_color.r, l.outline_color.g, l.outline_color.b, l.outline_color.a * dim)
	for i in idx_list.size():
		_draw_indexed_polygon(idx_list[i], world_list[i], c)


## `l`'s cached drawable outline band(s) -- `_outline_entry`'s Line twin, the identical invalidation
## (rebuild only on a real geometry/width/join/cap change).
func _line_entry(l: LineData, lid: int) -> Dictionary:
	var sig := _line_signature(l)
	var entry: Dictionary = _line_poly_cache.get(lid, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_line_entry(l, sig)
		_line_poly_cache[lid] = entry
	return entry


## Resolves `l`'s chain to real outline geometry (FaceOutline.resolve_open) and bridges each band's
## own holes -- `_build_outline_entry`'s Line twin, the identical keyhole/planarize-fallback recipe.
func _build_line_entry(l: LineData, sig: PackedFloat32Array) -> Dictionary:
	var pts := _line_world_points(l)
	var res := FaceOutline.resolve_open(pts, l.outline_width, l.outline_join, l.outline_cap)
	var outers: Array = res["outers"]
	var hole_lists: Array = res["holes"]
	var world: Array = []
	var idx: Array = []
	for i in outers.size():
		var bridged: PackedVector2Array = SvgFlatten.bridged_polygon(outers[i], hole_lists[i])
		var tri := Geometry2D.triangulate_polygon(bridged) if bridged.size() >= 3 else PackedInt32Array()
		if tri.is_empty() and bridged.size() >= 3:
			for piece in SvgFlatten.planarize(bridged):
				world.append(piece)
				idx.append(Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array())
		else:
			world.append(bridged)
			idx.append(tri)
	return {"sig": sig, "world": world, "idx": idx}


## Exact fingerprint of everything `_build_line_entry` reads for `l`: the quantized zoom, the shared
## open-path geometry fingerprint (`FaceSignature.write_line` -- the same fields `_face_signature`
## gathers, walked without wraparound) plus the three fields that change the resolved BAND SHAPE.
## `outline_color` is deliberately excluded -- applied at draw time, same reasoning `_outline_signature`
## documents.
func _line_signature(l: LineData) -> PackedFloat32Array:
	var curved := _doc.curved_faces
	var sig := PackedFloat32Array()
	sig.resize(1 + FaceSignature.path_slots(l.chain.size()))
	sig[0] = _quantized_unit() if curved else 0.0
	sig.resize(FaceSignature.write_line(_doc, l, curved, sig, 1))
	sig.append(l.outline_width)
	sig.append(float(l.outline_join))
	sig.append(float(l.outline_cap))
	return sig


## Drops cache entries for lines the document no longer has -- `_prune_outline_poly_cache`'s Line twin.
func _prune_line_poly_cache() -> void:
	if _line_poly_cache.size() <= _doc.lines.count():
		return
	for lid: int in _line_poly_cache.keys():
		if not _doc.lines.has(lid):
			_line_poly_cache.erase(lid)


## The art pass for an SVG-model document, the counterpart of `_draw_faces_and_edges`. Walks the
## tree in paint order (SvgTree.draw_list, the same order the atlas bake uses, so what you see is
## what exports) and fills each node's cached, pre-triangulated polygons, in WORLD space.
##
## Geometry comes from SvgFlatten.node_geometry -- the SAME function the bake calls -- so preview
## and export can never disagree about a curve, an outline outline or a hole. Nothing is drawn per
## edge: an SVG node has no separate edge entities, its outline IS its outline. Hover and selection
## are the overlay's (`_draw_svg_overlays`), which reads `_svg_drawn` to outline only what this
## pass actually filled.
func _draw_svg_tree() -> void:
	_svg_drawn.clear()
	var tree := _doc.svg  # the caller only reaches here for an SVG document
	for entry in tree.draw_list():
		var id := int(entry["id"])
		var node := tree.get_node(id)
		if node == null:
			continue
		var dim: float = _face_preview_alpha.get(id, 1.0)
		if _svg_filter_dim.has(id):
			dim *= SVG_FILTER_DIM
		var cached := _svg_entry(node, entry["xform"], id,
			entry.get("clip", [] as Array[PackedVector2Array]), bool(entry.get("clipped", false)))
		_svg_drawn[id] = true
		var world: Array = cached["world"]
		var colors: Array[Color] = cached["colors"]
		var opacity := float(entry["opacity"]) * dim
		for i in world.size():
			var pts: PackedVector2Array = world[i]
			if pts.size() < 3:
				continue
			var c: Color = colors[i]
			_draw_svg_polygon(cached, i, pts, Color(c.r, c.g, c.b, c.a * opacity), node)
	_prune_svg_cache(tree)


## The SVG kind's hover/selection overlay, over all art: the hovered node's (or a hovered group's
## every drawn descendant's) tint + outline, and every selected node's outline -- every piece the
## node draws, so a selected outline-only path shows too. Reads the art pass's cached world polygons
## through a view transform.
func _draw_svg_overlays() -> void:
	var tree := _doc.svg  # the caller only reaches here for an SVG document
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return
	_begin_world()
	if _svg_hover_id != -1:
		for id: int in _svg_drawn:
			if id != _svg_hover_id and not tree.is_ancestor_of(_svg_hover_id, id):
				continue
			var cached: Dictionary = _svg_poly_cache.get(id, {})
			if cached.is_empty():
				continue
			var idx: Array = cached["idx"]
			var world: Array = cached["world"]
			for i in world.size():
				var pts: PackedVector2Array = world[i]
				if pts.size() < 3:
					continue
				_draw_indexed_polygon(idx[i], pts, ThemeProvider.COLOR_FACE_HOVER)
				_draw_world_outline([pts], ThemeProvider.COLOR_FACE_HOVER_OUTLINE, 3.0 / unit)
	if _svg_selection != null:
		for id in _svg_selection.ids():
			var cached: Dictionary = _svg_poly_cache.get(int(id), {}) if _svg_drawn.has(int(id)) else {}
			if not cached.is_empty():
				_draw_world_outline(cached["world"], ThemeProvider.COLOR_FACE_SELECTED_OUTLINE, 1.5 / unit)
	_end_world()


## Anchors and bezier handles for the SVG nodes being edited -- the SVG twin of `_draw_vertices` plus
## `_draw_curve_handles`, drawn only while the node tool is active (set_show_svg_anchors).
##
## Handles appear for SELECTED anchors only, matching SvgNodeTool's own pick order: a path of any
## complexity is unreadable with every handle drawn, and it makes "the visible handle wins" an
## honest rule rather than a hidden one.
func _draw_svg_anchors() -> void:
	if not _show_svg_anchors or _svg_selection == null or _doc.svg == null:
		return
	var ids := _svg_selection.ids()
	if ids.is_empty() and _svg_selection.anchor_node != -1:
		ids = PackedInt32Array([_svg_selection.anchor_node])
	for id in ids:
		var node := _doc.svg.get_node(id)
		if node == null:
			continue
		var xf := _doc.svg.world_transform(id)
		for s in node.subpaths.size():
			var sp := node.subpaths[s]
			for a in sp.size():
				var at := _world_screen(xf * sp.anchors[a])
				var picked := _svg_selection.has_anchor(id, SvgSelection.anchor_key(s, a))
				if picked:
					for out_side in [false, true]:
						var off: Vector2 = sp.out_handles[a] if out_side else sp.in_handles[a]
						if off == Vector2.ZERO:
							continue
						var hp := _world_screen(xf * (sp.anchors[a] + off))
						_ci.draw_line(at, hp, ThemeProvider.COLOR_CURVE_HANDLE_LINE, 1.0)
						_ci.draw_circle(hp, 4.0, ThemeProvider.COLOR_CURVE_HANDLE)
				var r := VERTEX_RADIUS_SELECTED if picked else VERTEX_RADIUS
				var col := ThemeProvider.COLOR_VERTEX_SELECTED if picked else ThemeProvider.COLOR_VERTEX
				_ci.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, true)


## Whether SvgNodeTool's anchor/handle overlay is drawn -- the SVG twin of set_show_vertices.
func set_show_svg_anchors(on: bool) -> void:
	if on == _show_svg_anchors:
		return
	_show_svg_anchors = on
	_queue_overlay_redraw()


## A translucent fill plus a solid outline over every id the Similar Colors panel currently wants
## shown -- the checked groups' own union while nothing is hovered, or a hovered row/chip's ids while
## the pointer is over it (see SvgColorsPanel's own class doc and CanvasView.set_svg_color_highlight).
## Drawn as its own overlay pass so the real art pass stays untouched, reusing that pass's cached
## triangulation (`_svg_poly_cache`, already populated for this frame by the time `_draw()` reaches
## here) instead of re-tessellating. See .claude/docs/SVG_ASSETS.md "Similar Colors".
func _draw_svg_color_highlight() -> void:
	if _svg_color_highlight.is_empty() or _doc == null or not _doc.is_svg():
		return
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return
	var col := ThemeProvider.COLOR_SVG_HIGHLIGHT
	var fill := Color(col.r, col.g, col.b, 0.16)
	_begin_world()
	for id in _svg_color_highlight:
		var cached: Dictionary = _svg_poly_cache.get(int(id), {}) if _svg_drawn.has(int(id)) else {}
		if cached.is_empty():
			continue  # not drawn this frame -- hidden or clipped away
		var world: Array = cached["world"]
		var idx: Array = cached["idx"]
		for i in world.size():
			var pts: PackedVector2Array = world[i]
			if pts.size() < 2:
				continue
			if pts.size() >= 3:
				_draw_indexed_polygon(idx[i], pts, fill)
			_draw_world_outline([pts], col, 2.0 / unit)
	_end_world()



## One of a node's polygons. A gradient-filled one reuses the exact same two paths a grid face uses
## (`_draw_linear_gradient_fill` for LINEAR, a baked GradientBaker texture for RADIAL), so gradients
## look identical across both asset kinds; everything else is a flat cached fill.
func _draw_svg_polygon(cached: Dictionary, i: int, pts: PackedVector2Array, color: Color,
		node: SvgNode) -> void:
	var gradients: Array = cached["gradients"]
	var fg: FaceGradient = gradients[i] if i < gradients.size() else null
	if fg != null and fg.stops.size() >= 2:
		if fg.kind == FaceGradient.Kind.LINEAR:
			_draw_linear_gradient_fill(pts, fg, color.a)
			return
		if _gradient_baker != null:
			# Keyed by node id; a document is only ever one kind, so this never collides with the
			# face ids the grid path keys the same baker by.
			var gtex := _gradient_baker.get_texture(node.id, fg)
			if gtex != null:
				_draw_indexed_polygon((cached["idx"] as Array)[i], pts,
					Color(1.0, 1.0, 1.0, color.a), _gradient_uvs(pts, fg), gtex)
				return
	_draw_indexed_polygon((cached["idx"] as Array)[i], pts, color)


## `node`'s cached drawable polygons (world space), rebuilt only when its own geometry/paint changed
## -- the same invalidation `_face_entry` uses, and for the same reason: dragging one node must not
## re-tessellate the rest of the document.
func _svg_entry(node: SvgNode, xf: Transform2D, id: int,
		clip: Array[PackedVector2Array], clipped: bool) -> Dictionary:
	var sig := _svg_signature(node, xf, clip, clipped)
	var entry: Dictionary = _svg_poly_cache.get(id, {})
	if entry.is_empty() or entry["sig"] != sig:
		entry = _build_svg_entry(node, xf, sig, clip, clipped)
		_svg_poly_cache[id] = entry
	return entry


func _build_svg_entry(node: SvgNode, xf: Transform2D, sig: PackedFloat32Array,
		clip: Array[PackedVector2Array], clipped: bool) -> Dictionary:
	# Clips are passed through so the preview cuts exactly where the bake does -- without them a
	# clipped node drew in full on canvas and baked cut, the one disagreement this draw path claims
	# cannot happen.
	var geo := SvgFlatten.node_geometry(node, xf, 1.0, Vector2.ZERO, _quantized_unit(), clip, clipped)
	var polys: Array[PackedVector2Array] = geo["polygons"]
	var holes: Array = geo["holes"]
	var world: Array = []
	var idx: Array = []
	var colors: Array[Color] = []
	var gradients: Array = []
	for i in polys.size():
		# Holes are bridged into one simple polygon HERE, for drawing only -- the bake subtracts
		# them analytically instead (see SvgFlatten.bridged_polygon).
		var poly := SvgFlatten.bridged_polygon(polys[i], holes[i])
		var tri := Geometry2D.triangulate_polygon(poly) if poly.size() >= 3 else PackedInt32Array()
		var color: Color = (geo["colors"] as Array[Color])[i]
		# Only a FILL carries the node's gradient; an outline is always one flat colour, matching what
		# SvgFlatten emits for the bake (`paint` is invalid for every outline entry).
		var grad: FaceGradient = node.gradient if node.gradient != null and (geo["paint"] as Array[Callable])[i].is_valid() else null
		if tri.is_empty() and poly.size() >= 3:
			# `poly` crosses itself (see SvgFlatten.planarize) -- split into simple pieces that DO
			# triangulate rather than silently drawing nothing for the whole ring. A VALID bridge
			# survives this exactly: its two channel edges run in opposite directions over identical
			# points, so they cancel under the nonzero rule Clipper applies and the holes come back
			# the same size (measured on `maga3_copy`'s 75-hole node: 1129.3 out of 1129.3 cells²).
			var pieces := SvgFlatten.planarize(poly)
			var tris := _triangulate_each(pieces)
			if tris.is_empty():
				# Planarize resolved nothing that ear clipping will take (same node, at the two
				# denser sample counts) -- carve the holes out with Clipper instead of drawing the
				# fill as a hole in the art. Approximate, and only ever the last resort.
				pieces = FillTriangulator.carved_pieces(polys[i], holes[i])
				tris = _triangulate_each(pieces)
			for p in pieces.size():
				world.append(pieces[p])
				idx.append(tris[p] if p < tris.size() else PackedInt32Array())
				colors.append(color)
				gradients.append(grad)
		else:
			world.append(poly)
			idx.append(tri)
			colors.append(color)
			gradients.append(grad)
	return {"sig": sig, "world": world, "idx": idx, "colors": colors, "gradients": gradients,}


## `pieces` triangulated one by one, index-parallel with them -- but EMPTY, rather than a list of
## empty entries, when not ONE of them takes: that is `_build_svg_entry`'s signal that the recovery it
## just ran resolved nothing and the next one is worth paying for.
func _triangulate_each(pieces: Array[PackedVector2Array]) -> Array[PackedInt32Array]:
	var out: Array[PackedInt32Array] = []
	var any := false
	for piece in pieces:
		var tri := Geometry2D.triangulate_polygon(piece) if piece.size() >= 3 else PackedInt32Array()
		any = any or not tri.is_empty()
		out.append(tri)
	if not any:
		out.clear()
	return out


## Exact (not hashed) fingerprint of everything `_build_svg_entry` reads for `node`: its composed
## transform, every anchor and handle of every subpath, the flags that change how those are turned
## into polygons, and the quantized zoom the curve sample counts come from. Same contract as
## `_face_signature` -- cheap enough to recompute per node per frame, which is what makes a
## single-node edit rebuild exactly one entry.
func _svg_signature(node: SvgNode, xf: Transform2D, clip: Array[PackedVector2Array],
		clipped: bool) -> PackedFloat32Array:
	var sig := PackedFloat32Array()
	sig.append(_quantized_unit())
	# The accumulated clip is part of what the geometry is built from, so moving an ANCESTOR's clip
	# has to invalidate this node too.
	sig.append(1.0 if clipped else 0.0)
	for poly in clip:
		sig.append(float(poly.size()))
		for p in poly:
			sig.append(p.x)
			sig.append(p.y)
	sig.append(xf.x.x)
	sig.append(xf.x.y)
	sig.append(xf.y.x)
	sig.append(xf.y.y)
	sig.append(xf.origin.x)
	sig.append(xf.origin.y)
	sig.append(1.0 if node.fill_none else 0.0)
	sig.append(float(node.fill_rule))
	sig.append(float(node.paint_order))
	sig.append(0.0 if node.stroke_none else node.stroke_width)
	sig.append(float(node.stroke_linejoin))
	sig.append(float(node.stroke_linecap))
	# Paint is part of the signature too: the cache stores resolved colours, not just geometry.
	sig.append(node.fill.r)
	sig.append(node.fill.g)
	sig.append(node.fill.b)
	sig.append(node.fill.a)
	sig.append(node.stroke.r)
	sig.append(node.stroke.g)
	sig.append(node.stroke.b)
	sig.append(node.stroke.a)
	sig.append(1.0 if node.gradient != null else 0.0)
	for sp in node.subpaths:
		sig.append(1.0 if sp.closed else 0.0)
		sig.append(float(sp.size()))
		for i in sp.size():
			sig.append(sp.anchors[i].x)
			sig.append(sp.anchors[i].y)
			sig.append(sp.in_handles[i].x)
			sig.append(sp.in_handles[i].y)
			sig.append(sp.out_handles[i].x)
			sig.append(sp.out_handles[i].y)
	return sig


## Drops `_svg_poly_cache` entries for nodes `tree` no longer has -- the SVG twin of
## `_prune_face_poly_cache`, and skipped entirely while the counts still agree.
func _prune_svg_cache(tree: SvgTree) -> void:
	if tree == null or _svg_poly_cache.size() <= tree.size():
		return
	for id: int in _svg_poly_cache.keys():
		if not tree.has(id):
			_svg_poly_cache.erase(id)


## Drops cache entries for faces the document no longer has. Cheap to skip entirely while the
## counts still agree, which is every frame that isn't right after a delete/undo.
func _prune_face_poly_cache() -> void:
	if _bake_poly_cache.size() > _doc.faces.size():
		for fid: int in _bake_poly_cache.keys():
			if not _doc.faces.has(fid):
				_bake_poly_cache.erase(fid)
	if _face_poly_cache.size() <= _doc.faces.size():
		return
	for fid: int in _face_poly_cache.keys():
		if not _doc.faces.has(fid):
			_face_poly_cache.erase(fid)


## Exact (not hashed — no collision risk) fingerprint of everything `_face_world_points` reads for
## `f`: the shared geometry fingerprint (`FaceSignature`, also the Layers grid thumbnails' key) plus
## the quantized zoom the sample counts come from. Cheap enough to recompute every frame for every
## face — one pass over the loop with no bezier evaluation and no per-point array building, which is
## exactly the work it lets us skip on a hit.
func _face_signature(f: FaceData) -> PackedFloat32Array:
	var curved := _doc.curved_faces
	var sig := PackedFloat32Array()
	sig.resize(1 + FaceSignature.slots(f))
	sig[0] = _quantized_unit() if curved else 0.0
	sig.resize(FaceSignature.write(_doc, f, curved, sig, 1))
	return sig


## World-space (grid cells) twin of `_face_points` — the form the cache stores, since it survives
## pan and (up to a `_quantized_unit` step) zoom untouched.
func _face_world_points(f: FaceData, unit: float = -1.0) -> PackedVector2Array:
	return _ring_world_points(f.loop, unit)


## `_face_world_points` for every hole ring of `f` (HOLES.md), in `f.holes` order -- empty for a hole-free face.
func _hole_world_points(f: FaceData, unit: float = -1.0) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for hole in f.holes:
		out.append(_ring_world_points(hole, unit))
	return out


## One ring of a face (its outer `loop` or a hole): the corners straight, or the boundary walked edge by edge.
func _ring_world_points(ring: PackedInt32Array, unit: float = -1.0) -> PackedVector2Array:
	if not _doc.curved_faces:
		var pts := PackedVector2Array()
		for vid in ring:
			pts.append(Vector2(_doc.vertices.get_pos(vid)))
		return pts
	return _curved_ring_points(ring, unit)


## `_face_world_points`'s open-chain twin, for a Line (.claude/docs/LINES.md).
func _line_world_points(l: LineData) -> PackedVector2Array:
	if not _doc.curved_faces:
		var pts := PackedVector2Array()
		for vid in l.chain:
			pts.append(Vector2(_doc.vertices.get_pos(vid)))
		return pts
	return _curved_line_points(l)


## Applies the current pan/zoom to a world-space polyline in one pass.
func _project_world(world: PackedVector2Array) -> PackedVector2Array:
	var unit := _base_cell_px * _zoom
	var out := PackedVector2Array()
	out.resize(world.size())
	for i in world.size():
		out[i] = _pan + world[i] * unit
	return out


## Walks `f`'s loop, sampling each side's boundary edge (straight chord if none is found) in the
## loop's own direction, and concatenates them into one OPEN world-space polyline — same
## contract as the straight path (N corner-equivalent points, no closing duplicate; `_draw_faces`
## closes it when drawing an outline, and the fill's triangulation auto-closes it). Consecutive
## sides share their joining vertex, so each side after the first skips its first sampled point;
## the last side additionally skips its last (which is loop[0], already the first point emitted).
func _curved_face_points(f: FaceData, unit: float = -1.0) -> PackedVector2Array:
	return _curved_ring_points(f.loop, unit)


## `_curved_face_points` for any ring of a face -- its outer loop or one hole.
func _curved_ring_points(ring: PackedInt32Array, unit: float = -1.0) -> PackedVector2Array:
	var n := ring.size()
	var out := PackedVector2Array()
	for i in n:
		var va := int(ring[i])
		var vb := int(ring[(i + 1) % n])
		var eid := _doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([Vector2(_doc.vertices.get_pos(va)), Vector2(_doc.vertices.get_pos(vb))])
		else:
			var e := _doc.edges.get_edge(eid)
			seg = _edge_world_points(e, unit)
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		var end_idx := seg.size() - 1 if i == n - 1 else seg.size()
		for k in range(start_idx, end_idx):
			out.append(seg[k])
	return out


## `_curved_face_points`'s open-chain twin, for a Line -- `chain.size() - 1` pairs, no wraparound.
func _curved_line_points(l: LineData) -> PackedVector2Array:
	var n := l.chain.size()
	var out := PackedVector2Array()
	for i in n - 1:
		var va := int(l.chain[i])
		var vb := int(l.chain[i + 1])
		var eid := _doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([Vector2(_doc.vertices.get_pos(va)), Vector2(_doc.vertices.get_pos(vb))])
		else:
			var e := _doc.edges.get_edge(eid)
			seg = _edge_world_points(e)
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		for k in range(start_idx, seg.size()):
			out.append(seg[k])
	return out


## World/grid-cell-space points approximating edge `e`'s path — `[pa, pb]` for STRAIGHT, an
## adaptively-sampled curve otherwise (see `_curve_steps`). Used for curved-face-boundary sampling
## (see `_curved_face_points`); an edge has no outline of its own to draw with these points.
func _edge_world_points(e: EdgeData, unit: float = -1.0) -> PackedVector2Array:
	var pa := Vector2(_doc.vertices.get_pos(e.a))
	var pb := Vector2(_doc.vertices.get_pos(e.b))
	if not e.is_curved():
		return PackedVector2Array([pa, pb])
	return e.sample(pa, pb, _curve_steps(e, pa, pb, unit))


## How many segments `e`'s bezier needs to look smooth at the current zoom. Driven by the curve's
## own FLATNESS, not by its chord length: the error of an n-segment polyline approximation of a
## bezier is bounded by max|B''| / (8n^2), and max|B''| is constant (2·|pa - 2c + pb|) for a QUAD
## and 6·max of the two second differences for a CUBIC — so a barely-bowed edge needs a handful of
## segments no matter how long or how zoomed-in it is, where the old chord-length rule spent the
## full 64 on it. Sampled against `_quantized_unit` rather than live zoom so an ordinary wheel notch
## doesn't change the answer and invalidate every cached face polygon (see `_face_signature`).
func _curve_steps(e: EdgeData, pa: Vector2, pb: Vector2, unit: float = -1.0) -> int:
	var c := e.abs_controls(pa, pb)
	var accel := 0.0
	if e.curve == EdgeData.CurveKind.QUAD and c.size() == 1:
		accel = 2.0 * (pa - 2.0 * c[0] + pb).length()
	elif c.size() == 2:
		accel = 6.0 * maxf((pa - 2.0 * c[0] + c[1]).length(), (c[0] - 2.0 * c[1] + pb).length())
	else:
		return CURVE_STEPS_MIN
	accel *= unit if unit > 0.0 else _quantized_unit()
	return clampi(int(ceil(sqrt(accel / (8.0 * CURVE_FLATNESS_PX)))), CURVE_STEPS_MIN, CURVE_STEPS_MAX)


## The screen px per grid cell curve sample counts are computed for -- a power of two at or above the
## live value, so they only change when zoom crosses a doubling: a wheel notch (1.1x) re-uses the
## cached face polygons instead of re-sampling and re-triangulating them, which is what made zooming a
## curve-heavy asset chug. Sticky on the way out (see `_sample_unit`, advanced by `_sync_art_view`).
func _quantized_unit() -> float:
	if _sample_unit <= 0.0:
		_sample_unit = _pow2_unit()
	return _sample_unit


## Screen px per grid cell right now, rounded UP to the next power of two.
func _pow2_unit() -> float:
	var unit := _base_cell_px * _zoom
	if unit <= 0.0:
		return 0.0
	return pow(2.0, ceil(log(unit) / log(2.0)))


## Screen-space polyline approximating curved edge `e` — see `_edge_world_points`.
func _curve_screen_points(e: EdgeData) -> PackedVector2Array:
	return _project_world(_edge_world_points(e))
