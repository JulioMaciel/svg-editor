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
var curve_snap: bool = false  # while dragging a bezier handle, round its position to the grid
var gradient_angle_snap: bool = true  # while dragging a gradient's p1 handle, snap its angle around p0 to 15°
var decimal_grid: bool = false  # while on, EditTool drags snap to 0.1-cell steps and off-grid vertices/edges are no longer move-locked
var dup_scale_free: bool = false  # forced by ToolController.set_active: Snap (false, rounds to grid) vs Free (true, genuinely off-grid) placement for DuplicateScaleTool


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
## instead of once on release.
func emit_live_change() -> void:
	if doc == null:
		return
	doc.emit_changed()
