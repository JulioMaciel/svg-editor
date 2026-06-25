class_name ToolController
extends RefCounted
## Owns the editing tools and the active one, connects to the canvas pointer signals once, and
## routes events to the active tool. The shell switches tools via set_active() and the canvas/UI
## never need to know which concrete tool is live (SRP).

enum Id { SELECT, PEN, FACE, PAINT }

signal tool_changed(id: int)

var _tools: Dictionary[int, Tool] = {}
var _active: Tool
var _active_id: int = Id.SELECT


func _init(ctx: ToolContext) -> void:
	_tools[Id.SELECT] = SelectTool.new(ctx)
	_tools[Id.PEN] = PenTool.new(ctx)
	_tools[Id.FACE] = FaceTool.new(ctx)
	_tools[Id.PAINT] = PaintTool.new(ctx)
	_active = _tools[Id.SELECT]


func connect_canvas(canvas: CanvasView) -> void:
	canvas.pointer_pressed.connect(_on_pressed)
	canvas.pointer_dragged.connect(_on_dragged)
	canvas.pointer_released.connect(_on_released)


func set_active(id: int) -> void:
	if not _tools.has(id):
		return
	if _active != null:
		_active.deactivate()
	_active = _tools[id]
	_active_id = id
	_active.activate()
	tool_changed.emit(id)
	DebugLog.line("[tool] active=%d" % id)


func active_id() -> int:
	return _active_id


func cancel_active() -> void:
	if _active != null:
		_active.cancel()


func _on_pressed(cell: Vector2i, additive: bool) -> void:
	if _active != null:
		_active.on_pressed(cell, additive)


func _on_dragged(cell: Vector2i) -> void:
	if _active != null:
		_active.on_dragged(cell)


func _on_released(cell: Vector2i) -> void:
	if _active != null:
		_active.on_released(cell)
