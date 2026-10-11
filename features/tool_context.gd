class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, and undo hooks. Tools call begin_change() before a mutation and end_change()
## after, so they stay decoupled from History and the shell. `model_changed` lets the shell refresh
## status/layers without the tools knowing about UI.
##
## Three undo contracts live here, see .claude/docs/UNDO.md:
##   begin_change() + end_change() -- anything that moves a vertex, retypes an edge or repaints a
##       face; end_change() re-derives Shape Instances / Instances and refreshes the UI.
##   record_change()               -- a metadata-only mutation the caller finalizes itself.
##   neither                       -- rejected/no-op edits, and app-only view aids that never touch
##                                    the document at all.
##
## No outline state lives here — a shape's outline is set explicitly via the Layers panel's "Set
## Outline" action (TopologyOps.apply_outline_style), never auto-linked at creation time, so there's
## nothing for AddShapeTool/LineTool to read off this context anymore. See CLAUDE.md "Outline styles".

signal model_changed
## Fires when a plain (non-additive) click on empty canvas space clears `selection` -- lets the
## shell also drop the Layers panel's own persistent multi-select, which `selection.changed` alone
## can't distinguish from the panel's own clicks (those clear `selection` themselves as a side
## effect of setting their own selection, so mirroring on every `selection.changed` would fight it).
signal deselected_empty_click

var doc: AssetDocument
var selection: SelectionModel
## Which SvgNodes/anchors are selected while an SVG-model document is open. Null for a headless
## ToolContext that never got one; a grid document simply never reads it. See SvgSelection.
var svg_selection: SvgSelection = null
## Virtual store key of the active asset (e.g. "props/chair", no extension); the shell owns when it changes.
var asset_key := ""
var canvas: CanvasView
var history: History
var active_layer: int = 0
var color: Color = Color.WHITE
var pattern_recipe: int = -1  # hand-painted-texture recipe armed by clicking a row in the Textures column — see PaintApply.apply_texture
var gradient_kind: int = FaceGradient.Kind.LINEAR  # which kind (Linear/Radial) "Set to Gradient" applies next — stops are never templated/remembered, PaintApply.apply_gradient always rebuilds them fresh from `color` (start) and black (end) on every apply
var gradient_angle_snap: bool = true  # while dragging a gradient's p1 handle, snap its angle around p0 to handle_angle_snap_deg -- toggled by GradientSnapPanel (bottom dock, Gradient tool only)
var curve_angle_snap: bool = false  # while dragging a curve bend handle, snap its angle around its own anchor to handle_angle_snap_deg instead of the usual unconditional decimal-grid rounding -- toggled by CurveKindPanel (bottom dock, Curve mode only); opt-in, since the decimal-grid-always behavior is a deliberate standing decision (CLAUDE.md "Decimal (0.1) sub-grid")
var curve_handle_decimal_grid: bool = true  # while dragging a curve bend handle, round it to the nearest 0.1 cell -- toggled by CurveKindPanel's "Snap Handle Grid" checkbox, on by default (the long-standing unconditional behavior). Ignored while curve_angle_snap is on, which replaces grid rounding with angle rounding entirely.
var handle_angle_snap_deg: float = 15.0  # the increment gradient_angle_snap/curve_angle_snap round to -- shared, adjustable via the angle picker in the bottom dock (ChainSelectAnglePanel.set_handle_angle_snap_deg)
var chain_select_angle_deg: float = 45.0  # EditTool.on_double_pressed's corner-turn threshold -- user-adjustable via ChainSelectAnglePanel
var curve_default_kind: int = EdgeData.CurveKind.QUAD  # EdgeData.CurveKind a fresh bend settles into once the drag is released -- picked by CurveKindPanel, persisted as SettingsKeys.UI_CURVE_DEFAULT_KIND. Only QUAD (one midpoint handle, the long-standing behavior) or CUBIC (two endpoint handles) is ever stored here; STRAIGHT is not a meaningful thing for a *new* bend to become.
var dup_scale_free: bool = false  # reset false by ToolController.set_active, live-toggled by DupScalePanel's Decimal Grid checkbox via DuplicateScaleTool.set_free(): Snap (false, rounds to grid) vs Free (true, genuinely off-grid) placement
## Outline sticky defaults -- what a fresh Outline (applied to a face with none yet) starts as, and
## what ShapeOutlinePanel shows with nothing selected. Picked by ShapeOutlinePanel, persisted as the matching
## SettingsKeys.UI_OUTLINE_DEFAULT_* keys, same 3-touch-point pattern as curve_default_kind above.
## See .claude/docs/SHAPE_OUTLINES.md.
var outline_default_width_px: float = 5.0  # export pixels, not cells: a cell is a different size in every asset (`px_per_cell`), a pixel is what the art is judged in. `px_to_cells` converts at use.
var outline_default_align: int = FaceData.OutlineAlign.OUTSIDE
var outline_default_join: int = FaceData.OutlineJoin.MITER
var outline_default_color: Color = Color.BLACK
## Line sticky defaults -- LineTool's own twin of the four above, minus align (a Line is always
## CENTER, see LineData's own class doc) plus cap (meaningless on a face's closed outline). See
## .claude/docs/LINES.md.
var line_default_width_px: float = 5.0  # export pixels, like outline_default_width_px
var line_default_join: int = FaceData.OutlineJoin.MITER
var line_default_cap: int = LineData.LineCap.BUTT
var line_default_color: Color = Color.BLACK
## Set once by EditorShell (_setup_tools). Returns an opaque Dictionary of restorable UI state --
## selection ids, canvas edit focus, active layer, Layers-panel row highlight -- stored ALONGSIDE the
## document snapshot in every history entry, so undoing a delete brings the shape back selected and
## focused instead of dropping the user's place. Kept out of AssetDocument deliberately: none of it
## is persisted art, and putting it in to_json() would mean a FORMAT_VERSION bump plus writing
## session UI state into every saved asset. Tools never see or set this -- they just call
## begin_change() as before; left unset (unit tests, any headless ToolContext) entries carry an empty
## "ui" dict and restore behaves exactly as it did before. See .claude/docs/UNDO.md.
var ui_state_provider: Callable = Callable()
## The inverse of `ui_state_provider`: puts a captured dict back, dropping every id the document no longer has.
## Op pages that restore a snapshot mid-change (Fit) run it BEFORE end_change(), as the undo path does.
var ui_state_applier: Callable = Callable()

var selecting_for_move: bool = false  # true only for the instant EditTool.on_pressed's _select_target call is populating `selection` right before arming a MOVE drag -- lets the shell's gradient-auto-switch (PaintController.on_selection_changed) skip stealing the active tool for a canvas click/drag select (it would otherwise hand on_dragged/on_released to GradientHandleTool instead, silently cancelling the move, or yank the user out of Shape/Vertex/etc. mode the instant they drop a gradient-tinted shape). A canvas selection never gets the auto-switch, dropped or not -- only a selection made some other way (e.g. a Layers panel row's right-click "Select Shape") still auto-shows gradient handles.


## Push a pre-change undo entry for a mutation the caller finalizes ITSELF -- no resync pair, no
## doc.emit_changed(), no model_changed, so it needs NO paired end_change(). For a change that
## provably cannot alter derived geometry (the Layers panel's metadata edits: name, side tags, color
## tag, visibility/lock, tint_target, use_parent_name, component_master) AND whose handler already
## owns its own refresh. Two reasons those can't just use the begin/end pair: end_change()'s
## model_changed drives EditorShell._after_model_change -> LayersService.refresh() SYNCHRONOUSLY, and
## several of these handlers fire mid-press on a panel row's eye icon, where freeing the row kills
## the in-flight press (exactly what LayersService.refresh_deferred exists to avoid); and the resync pair
## would be pure waste, since none of these fields feed Shape Instance / Instance geometry.
func record_change() -> void:
	if history != null and doc != null:
		history.push(make_entry())


## The restorable UI state right now (empty for a headless context), as stored in every history entry.
func capture_ui() -> Dictionary:
	return ui_state_provider.call() if ui_state_provider.is_valid() else {}


func apply_ui(ui: Dictionary) -> void:
	if ui_state_applier.is_valid():
		ui_state_applier.call(ui)


## Export pixels -> grid cells for the open document (`px_per_cell`): what a sticky outline / Line width in px
## (`outline_default_width_px`) is stored as on a face or Line. Without a document a pixel is a cell.
func px_to_cells(px: float) -> float:
	if doc == null or doc.px_per_cell <= 0:
		return px
	return px / float(doc.px_per_cell)


## Push a pre-change undo entry. Call once, before the first mutation of an action; MUST be paired
## with end_change(). See record_change() for the metadata-only half of the contract.
func begin_change() -> void:
	record_change()


## One history entry: the document snapshot plus whatever UI state the shell wants restored with it.
## Built here rather than in History so that class stays UI-free and its entries stay opaque. Public
## because EditorShell._undo/_redo need the same shape for the `current` state they hand to
## History.undo/redo, not just for the pushes that go through record_change().
func make_entry() -> Dictionary:
	var ui: Dictionary = {}
	if ui_state_provider.is_valid():
		ui = ui_state_provider.call()
	return {"doc": doc.snapshot(), "ui": ui}


## Signal that the model changed: redraw the canvas and refresh dependent UI. Also re-derives every
## Shape Instance's geometry/colors from its master face (ShapeComponentOps.resync_shape_instances)
## and every layer-level Component Instance's geometry/colors from its master
## (ComponentOps.resync_instances) -- there's no single vertex-mutation choke point to hook instead
## (EditTool drag, nudge, mirror/flip, grid scale, and alignment snap all write straight to
## VertexStore), so this is a full re-derive pass, not an incremental one. Shape Instances resync
## FIRST so a layer-level instance cloning a master that holds one picks up its fresh geometry the
## same tick. See .claude/docs/COMPONENTS.md.
func end_change() -> void:
	if doc != null:
		# The resync pair re-derives Shape Instances and Component Instances -- both grid-model
		# concepts with no SVG counterpart, and all no-ops against empty topology stores. Skipped
		# outright rather than run for nothing on every edit of an SVG document.
		if not doc.is_svg():
			ShapeComponentOps.resync_shape_instances(doc)
			ComponentOps.resync_instances(doc)
		doc.emit_changed()
	model_changed.emit()


## Mid-drag equivalent of end_change() for tools that emit doc.changed on every motion event
## instead of once on release -- also resyncs Shape Instance / Component Instance geometry every tick
## (see end_change's own doc comment for ordering) so they visibly follow their source live, not
## just once the drag/edit finishes.
func emit_live_change() -> void:
	if doc == null:
		return
	if doc.is_svg():
		doc.emit_changed()  # see end_change: the resync pair is grid-only
		return
	ShapeComponentOps.resync_shape_instances(doc)
	ComponentOps.resync_instances(doc)
	doc.emit_changed()


## Selects an op's result, a {"vertices","edges","faces"[, "lines"]} dict (the shape ClipboardOps.paste_selection,
## TopologyOps.commit_duplicate_scaled and ShapeMirror.mirror return), and extends the Layers-panel
## edit-focus scope with every new vertex -- a focus snapshot from before the op cannot know ids that
## did not exist yet. ONE select_sets(), never a per-id add() loop: that ran ~6k selection cascades
## on a 243-shape Simplify and overflowed Godot's message queue (2026-09-22).
func select_result(ids: Dictionary) -> void:
	for v in ids.get("vertices", []):
		canvas.add_edit_focus_vertex(int(v))
	selection.select_sets(PackedInt32Array(ids.get("vertices", [])),
		PackedInt32Array(ids.get("edges", [])), PackedInt32Array(ids.get("faces", [])),
		PackedInt32Array(ids.get("lines", [])))


## The additive sibling of `select_result`: UNIONS an op's {"vertices","edges","faces"} result into the current
## selection (one add_sets(), so the face anchor survives) and extends the edit-focus the same way.
func add_result(ids: Dictionary) -> void:
	for v in ids.get("vertices", []):
		canvas.add_edit_focus_vertex(int(v))
	selection.add_sets(PackedInt32Array(ids.get("vertices", [])),
		PackedInt32Array(ids.get("edges", [])), PackedInt32Array(ids.get("faces", [])))
