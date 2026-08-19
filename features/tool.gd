class_name Tool
extends RefCounted
## Base for editing tools. The ToolController routes canvas pointer events to the active tool's
## handlers; subclasses override the ones they need. `ctx` (ToolContext) carries the document,
## selection, canvas, active layer, color/width, and undo hooks. Subclasses do NOT define _init —
## they inherit this one so `ToolController` can construct them uniformly with the shared context.

var ctx: ToolContext


func _init(context: ToolContext) -> void:
	ctx = context


func activate() -> void:
	pass


func deactivate() -> void:
	pass


## Escape / tool-switch: abandon any in-progress action (e.g. an open pen chain).
## Returns true if there was something to cancel (so the caller can cascade to deselect/tool-switch).
func cancel() -> bool:
	return false


## Enter: commit an in-progress action (e.g. finish the pen tool's open chain).
func confirm() -> void:
	pass


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	pass


## Left-button double-click, in place of on_pressed for that press.
func on_double_pressed(_cell: Vector2i) -> void:
	pass


func on_dragged(_cell: Vector2i) -> void:
	pass


func on_released(_cell: Vector2i) -> void:
	pass


## Cursor moved with no button held — update hover highlight.
func on_hover(_cell: Vector2i) -> void:
	pass


## Right-click (e.g. dissolve a vertex in Vertex mode).
func on_secondary(_cell: Vector2i) -> void:
	pass


## Mouse wheel while the active tool wants scroll instead of canvas zoom (e.g. AddShapeTool
## resizing its preview). delta = +1 for wheel up, -1 for wheel down.
func on_scroll(_delta: int) -> void:
	pass
