class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, and undo hooks. Tools call begin_change() before a mutation and end_change()
## after, so they stay decoupled from History and the shell. `model_changed` lets the shell refresh
## status/layers without the tools knowing about UI.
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
var canvas: CanvasView
var history: History
var active_layer: int = 0
var color: Color = Color.WHITE
var active_paint_kind: int = FaceData.PaintKind.FLAT  # which Paint-column accordion section is currently open — written only by editor_shell, read only by TextureWorkspace; no Tool consumes this anymore
var pattern_recipe: int = -1  # hand-painted-texture recipe armed by clicking a row in the Textures dock while the Texture section is open — see PaintApply.apply_texture
var gradient_kind: int = FaceGradient.Kind.LINEAR  # which kind (Linear/Radial) "Set to Gradient" applies next — stops are never templated/remembered, PaintApply.apply_gradient always rebuilds them fresh from `color` (start) and black (end) on every apply
var gradient_angle_snap: bool = true  # while dragging a gradient's p1 handle, snap its angle around p0 to 15°
var dup_scale_free: bool = false  # forced by ToolController.set_active: Snap (false, rounds to grid) vs Free (true, genuinely off-grid) placement for DuplicateScaleTool


## Push a pre-change undo snapshot. Call once, before the first mutation of an action.
func begin_change() -> void:
	if history != null and doc != null:
		history.push(doc.snapshot())


## Signal that the model changed: redraw the canvas and refresh dependent UI. Also re-derives every
## Border face's geometry from its (possibly just-moved) parent (TopologyOps.resync_borders) --
## there's no single vertex-mutation choke point to hook instead (EditTool drag, nudge, mirror/flip,
## grid scale, and alignment snap all write straight to VertexStore), so this is a full re-derive
## pass, not an incremental one. See .claude/docs/BORDER_SHAPES.md.
func end_change() -> void:
	if doc != null:
		TopologyOps.resync_borders(doc)
		doc.emit_changed()
	model_changed.emit()


## Mid-drag equivalent of end_change() for tools that emit doc.changed on every motion event
## instead of once on release -- also resyncs Border geometry every tick (see end_change's own doc
## comment) so a Border visibly follows its parent live, not just once the drag/edit finishes.
func emit_live_change() -> void:
	if doc == null:
		return
	TopologyOps.resync_borders(doc)
	doc.emit_changed()
