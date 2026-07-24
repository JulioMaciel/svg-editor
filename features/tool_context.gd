class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, active border style (resolved to stroke_color/width), and undo hooks. Tools
## call begin_change() before a mutation and end_change() after, so they stay decoupled from
## History and the shell. `model_changed` lets the shell refresh status/layers without the tools
## knowing about UI.

signal model_changed
## A cheaper live-drag signal than model_changed -- skips the shell's full layers-panel-rebuild +
## dirty-mark + status-refresh bundle, triggering only a re-render of the Preview dock (see
## GamePreviewRenderer's own DEBOUNCE_SEC, which does the actual burst-collapsing). LightTool's
## on_dragged is the sole emitter for v1 -- other live-drag tools (PaintTool's gradient handle,
## MirrorRegionTool) deliberately don't emit this, same reasoning MirrorRegionTool._apply_live's own
## doc comment already gives for skipping a full rebuild on every drag tick.
signal live_preview_requested

var doc: AssetDocument
var selection: SelectionModel
var canvas: CanvasView
var history: History
var active_layer: int = 0
var color: Color = Color.WHITE
var paint_mode: int = PaintTool.PaintMode.FLAT  # FLAT/GRADIENT/PATTERN — which brush PaintTool applies to a face
var pattern_recipe: int = -1  # hand-painted-texture recipe PATTERN mode links a painted face to (-1: none picked yet)
var gradient_kind: int = FaceGradient.Kind.LINEAR  # which kind (Linear/Radial) the Gradient brush paints next — stops are never templated/remembered, PaintTool always rebuilds them fresh from `color` (start) and black (end) on every paint
var border_style: int = -1  # BorderStyleLibrary id new edges link to (-1: none)
var stroke_color: Color = Color.WHITE  # resolved from border_style; kept in sync by the shell
var width: int = 2  # resolved from border_style; kept in sync by the shell
var roughness: float = 0.0  # resolved from border_style; kept in sync by the shell
var bowing: float = 0.0  # resolved from border_style; kept in sync by the shell
var sketch_passes: int = 1  # resolved from border_style; kept in sync by the shell
var dash_length: float = 0.0  # resolved from border_style; kept in sync by the shell
var dash_gap: float = 0.0  # resolved from border_style; kept in sync by the shell
var cap: int = StrokeRibbon.Cap.ROUND  # resolved from border_style; kept in sync by the shell
var join: int = StrokeRibbon.Join.ROUND  # resolved from border_style; kept in sync by the shell
var line_count: int = 1  # resolved from border_style; kept in sync by the shell
var line_gap: float = 0.0  # resolved from border_style; kept in sync by the shell
var curve_snap: bool = false  # while dragging a bezier handle, round its position to the grid
var dup_scale_best_fit: bool = false  # forced by ToolController.set_active: Snap (false) vs Free (true) rounding for DuplicateScaleTool
var vertex_half_snap: bool = false  # allow a vertex drag to land on a half-cell position (doc must be elevated, see TopologyOps.elevate_half_cell)
## The Mirror mode region, in grid cells (empty Rect2i = undrawn). Master = its left half, slave =
## its right half. Transient session-only state (not AssetDocument's) — never saved, not undo/redo-
## tracked, survives tool/asset switches within one running session. Drawn/resized/cleared via
## MirrorRegionTool; clearing it (right-click) is the only way to turn mirroring off.
var mirror_region: Rect2i = Rect2i()


## Push a pre-change undo snapshot. Call once, before the first mutation of an action.
func begin_change() -> void:
	if history != null and doc != null:
		history.push(doc.snapshot())


## Signal that the model changed: redraw the canvas and refresh dependent UI.
func end_change() -> void:
	if doc != null:
		doc.emit_changed()
	model_changed.emit()


## Mid-drag equivalent of end_change() for tools that emit doc.changed on every motion event
## instead of once on release. While Mirror mode is on, re-symmetrizes (idempotent) before
## redrawing, so the slave half tracks the drag live instead of only catching up at commit.
func emit_live_change() -> void:
	if doc == null:
		return
	if mirror_active():
		TopologyOps.mirror_across_axis(doc, true, mirror_region)
	doc.emit_changed()


## Whether Mirror mode is actually enforcing right now — exactly when mirror_region is a
## non-degenerate rectangle. Every visible/behavioral consumer (toolbar, status bar, canvas guide,
## live re-mirror) should read this rather than checking mirror_region directly.
func mirror_active() -> bool:
	return TopologyOps.is_region_valid(mirror_region)
