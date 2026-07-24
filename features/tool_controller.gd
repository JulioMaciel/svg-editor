class_name ToolController
extends RefCounted
## Owns the tools (one EditTool with a sub-mode, AddShapeTool, PaintTool, ReferenceTool, LineTool),
## connects to the canvas pointer/hover/right-click signals once, and routes events to the active
## tool. Emits `changed` when the active tool or edit mode changes so the shell can refresh the
## toolbar + canvas. The SRP coordinator between canvas input and tools.
##
## PAINT and GRADIENT both route to the *same* PaintTool instance — flat-vs-gradient is
## ToolContext.paint_mode, not a separate tool class (mirrors EditTool's own sub-modes) — set_active
## forces the right paint_mode before activating so PaintTool.activate() sees it immediately.
## DUP_SCALE and DUP_SCALE_FREE are the same pairing again, this time over DuplicateScaleTool:
## ToolContext.dup_scale_best_fit picks Snap (independent per-vertex rounding) vs. Free
## (center-anchored rounding) — see TopologyOps._snap_positions.

enum Id { EDIT, ADD, PAINT, GRADIENT, PATTERN, REFERENCE, LINE, MIRROR_REGION, DUP_SCALE, DUP_SCALE_FREE, LIGHT }

signal changed

var _ctx: ToolContext
var _edit: EditTool
var _add: AddShapeTool
var _paint: PaintTool
var _reference: ReferenceTool
var _line: LineTool
var _mirror_region: MirrorRegionTool
var _dup_scale: DuplicateScaleTool
var _light: LightTool
var _active: Tool
var _active_id := Id.EDIT


func _init(ctx: ToolContext) -> void:
	_ctx = ctx
	_edit = EditTool.new(ctx)
	_add = AddShapeTool.new(ctx)
	_paint = PaintTool.new(ctx)
	_reference = ReferenceTool.new(ctx)
	_line = LineTool.new(ctx)
	_mirror_region = MirrorRegionTool.new(ctx)
	_dup_scale = DuplicateScaleTool.new(ctx)
	_light = LightTool.new(ctx)
	_active = _edit
	_add.shape_added.connect(_on_shape_added)


func connect_canvas(canvas: CanvasView) -> void:
	canvas.pointer_pressed.connect(_on_pressed)
	canvas.pointer_dragged.connect(_on_dragged)
	canvas.pointer_released.connect(_on_released)
	canvas.pointer_hovered.connect(_on_hover)
	canvas.secondary_pressed.connect(_on_secondary)
	canvas.pointer_scrolled.connect(_on_scrolled)


func set_active(id: int) -> void:
	if _active != null:
		_active.deactivate()
	match id:
		Id.ADD:
			_active = _add
		Id.PAINT:
			_active = _paint
			_ctx.paint_mode = PaintTool.PaintMode.FLAT
		Id.GRADIENT:
			_active = _paint
			_ctx.paint_mode = PaintTool.PaintMode.GRADIENT
		Id.PATTERN:
			_active = _paint
			_ctx.paint_mode = PaintTool.PaintMode.PATTERN
		Id.REFERENCE:
			_active = _reference
		Id.LINE:
			_active = _line
		Id.MIRROR_REGION:
			_active = _mirror_region
		Id.DUP_SCALE:
			_active = _dup_scale
			_ctx.dup_scale_best_fit = false
		Id.DUP_SCALE_FREE:
			_active = _dup_scale
			_ctx.dup_scale_best_fit = true
		Id.LIGHT:
			_active = _light
		_:
			_active = _edit
	_active_id = id
	_active.activate()
	changed.emit()


func set_edit_mode(m: int) -> void:
	_edit.set_mode(m)
	if _active != _edit:
		if _active != null:
			_active.deactivate()
		_active = _edit
		_active_id = Id.EDIT
		_edit.activate()
	changed.emit()


func active_id() -> int:
	return _active_id


## The AddShapeTool instance, so the shell can set/cycle its shape type from outside.
func add_tool() -> AddShapeTool:
	return _add


## The LineTool instance — currently unused by the shell, kept for parity with add_tool().
func line_tool() -> LineTool:
	return _line


func edit_mode() -> int:
	return _edit.mode


## The EditTool instance, so the shell can call mode-specific actions (e.g. cycle_curve_kind()).
func edit_tool() -> EditTool:
	return _edit


## The PaintTool instance, so the shell can listen for stop_color_edit_requested.
func paint_tool() -> PaintTool:
	return _paint


## The MirrorRegionTool instance, so the shell can clear the region on toolbar toggle-off.
func mirror_region_tool() -> MirrorRegionTool:
	return _mirror_region


## The DuplicateScaleTool instance, so the shell can connect its `duplicated` signal.
func dup_scale_tool() -> DuplicateScaleTool:
	return _dup_scale


## The LightTool instance, so the shell can call mode-specific actions (mirrors edit_tool()).
func light_tool() -> LightTool:
	return _light


## Deactivates the current tool and sets active_id to -1 (no tool selected).
func deactivate_all() -> void:
	if _active != null:
		_active.deactivate()
		_active = null
	_active_id = -1
	changed.emit()


## Returns true if the active tool had an in-progress gesture to cancel.
func cancel_active() -> bool:
	if _active != null:
		return _active.cancel()
	return false


## Enter: commit whatever in-progress action the active tool supports (e.g. LineTool's chain).
func confirm_active() -> void:
	if _active != null:
		_active.confirm()


func _on_shape_added() -> void:
	set_edit_mode(EditTool.Mode.VERTEX)


func _on_pressed(cell: Vector2i, additive: bool) -> void:
	if _active != null:
		_active.on_pressed(cell, additive)


func _on_dragged(cell: Vector2i) -> void:
	if _active != null:
		_active.on_dragged(cell)


func _on_released(cell: Vector2i) -> void:
	if _active != null:
		_active.on_released(cell)


func _on_hover(cell: Vector2i) -> void:
	if _active != null:
		_active.on_hover(cell)


func _on_secondary(cell: Vector2i) -> void:
	if _active != null:
		_active.on_secondary(cell)


func _on_scrolled(delta: int) -> void:
	if _active != null:
		_active.on_scroll(delta)
