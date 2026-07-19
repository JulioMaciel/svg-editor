class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, active border style (resolved to stroke_color/width), and undo hooks. Tools
## call begin_change() before a mutation and end_change() after, so they stay decoupled from
## History and the shell. `model_changed` lets the shell refresh status/layers without the tools
## knowing about UI.

signal model_changed
signal gradient_template_changed  ## "paint next" gradient template's kind/stops changed

var doc: AssetDocument
var selection: SelectionModel
var canvas: CanvasView
var history: History
var active_layer: int = 0
var color: Color = Color.WHITE
var paint_mode: int = PaintTool.PaintMode.FLAT  # FLAT/GRADIENT — which brush PaintTool applies to a face
var gradient: FaceGradient = FaceGradient.make_default(FaceGradient.Kind.LINEAR, [
	FaceGradient.Stop.new(0.0, SettingsKeys.DEFAULT_PAINT_COLOR),
	FaceGradient.Stop.new(1.0, Color(SettingsKeys.DEFAULT_PAINT_COLOR.r, SettingsKeys.DEFAULT_PAINT_COLOR.g, SettingsKeys.DEFAULT_PAINT_COLOR.b, 0.0)),
], Rect2())  # "current gradient" template — geometry unused until applied to a face; kind+stops only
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
var vertex_half_snap: bool = false  # allow a vertex drag to land on a half-cell position (doc must be elevated, see TopologyOps.elevate_half_cell)
var mirror_region: Rect2i = Rect2i()  # effective Mirror-mode region (empty: off); kept in sync by the shell


## Push a pre-change undo snapshot. Call once, before the first mutation of an action.
func begin_change() -> void:
	if history != null and doc != null:
		history.push(doc.snapshot())


## Signal that the model changed: redraw the canvas and refresh dependent UI.
func end_change() -> void:
	if doc != null:
		doc.emit_changed()
	model_changed.emit()


## Refreshes the "paint next" gradient template's kind/stops from a just-committed face gradient,
## so the toolbar preview (and the next painted face) reflects whatever gradient content the user
## most recently touched, on-canvas edits included -- geometry (p0/p1) stays the template's own,
## since it's unused until applied to a face.
func sync_gradient_template(fg: FaceGradient) -> void:
	gradient.kind = fg.kind
	var out: Array[FaceGradient.Stop] = []
	for s in fg.stops:
		out.append(s.clone())
	gradient.stops = out
	gradient_template_changed.emit()


## Mid-drag equivalent of end_change() for tools that emit doc.changed on every motion event
## instead of once on release. While Mirror mode is on, re-symmetrizes (idempotent) before
## redrawing, so the slave half tracks the drag live instead of only catching up at commit. Reads
## `doc.mirror_region` directly rather than the cached `mirror_region` above — the cache only
## refreshes on _after_model_change (which doesn't fire mid-drag), so a live region resize/move
## (MirrorRegionTool) would otherwise re-mirror against stale pre-drag bounds.
func emit_live_change() -> void:
	if doc == null:
		return
	if doc.mirror_active():
		TopologyOps.mirror_across_axis(doc, true, doc.mirror_region)
	doc.emit_changed()
