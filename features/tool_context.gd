class_name ToolContext
extends RefCounted
## Shared context handed to every tool: the document, selection, canvas, active layer, current
## paint fill color, active border style (resolved to stroke_color/width), and undo hooks. Tools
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
var border_style: int = -1  # BorderStyleLibrary id new edges link to (-1: none)
var stroke_color: Color = Color.WHITE  # resolved from border_style; kept in sync by the shell
var width: int = 2  # resolved from border_style; kept in sync by the shell
var roughness: float = 0.0  # resolved from border_style; kept in sync by the shell
var bowing: float = 0.0  # resolved from border_style; kept in sync by the shell
var sketch_passes: int = 1  # resolved from border_style; kept in sync by the shell
var curve_snap: bool = false  # while dragging a bezier handle, round its position to the grid


## Push a pre-change undo snapshot. Call once, before the first mutation of an action.
func begin_change() -> void:
	if history != null and doc != null:
		history.push(doc.snapshot())


## Signal that the model changed: redraw the canvas and refresh dependent UI.
func end_change() -> void:
	if doc != null:
		doc.emit_changed()
	model_changed.emit()
