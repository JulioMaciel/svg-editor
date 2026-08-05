class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, active outline style (resolved to stroke_color/width), and undo hooks. Tools
## call begin_change() before a mutation and end_change() after, so they stay decoupled from
## History and the shell. `model_changed` lets the shell refresh status/layers without the tools
## knowing about UI.

signal model_changed

var doc: AssetDocument
var selection: SelectionModel
var canvas: CanvasView
var history: History
var active_layer: int = 0
var color: Color = Color.WHITE
var paint_mode: int = PaintTool.PaintMode.FLAT  # FLAT/GRADIENT/PATTERN — which brush PaintTool applies to a face
var pattern_recipe: int = -1  # hand-painted-texture recipe PATTERN mode links a painted face to (-1: none picked yet)
var gradient_kind: int = FaceGradient.Kind.LINEAR  # which kind (Linear/Radial) the Gradient brush paints next — stops are never templated/remembered, PaintTool always rebuilds them fresh from `color` (start) and black (end) on every paint
var outline_style: int = -1  # OutlineStyleLibrary id new edges link to (-1: none)
var stroke_color: Color = Color.WHITE  # resolved from outline_style; kept in sync by the shell
var width: int = 2  # resolved from outline_style; kept in sync by the shell
var roughness: float = 0.0  # resolved from outline_style; kept in sync by the shell
var bowing: float = 0.0  # resolved from outline_style; kept in sync by the shell
var sketch_passes: int = 1  # resolved from outline_style; kept in sync by the shell
var dash_length: float = 0.0  # resolved from outline_style; kept in sync by the shell
var dash_gap: float = 0.0  # resolved from outline_style; kept in sync by the shell
var cap: int = StrokeRibbon.Cap.ROUND  # resolved from outline_style; kept in sync by the shell
var join: int = StrokeRibbon.Join.ROUND  # resolved from outline_style; kept in sync by the shell
var line_count: int = 1  # resolved from outline_style; kept in sync by the shell
var line_gap: float = 0.0  # resolved from outline_style; kept in sync by the shell
var curve_snap: bool = false  # while dragging a bezier handle, round its position to the grid
var decimal_grid: bool = false  # while on, EditTool drags snap to 0.1-cell steps and off-grid vertices/edges are no longer move-locked
var dup_scale_free: bool = false  # forced by ToolController.set_active: Snap (false, rounds to grid) vs Free (true, genuinely off-grid) placement for DuplicateScaleTool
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
