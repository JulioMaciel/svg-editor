class_name ToolController
extends RefCounted
## Owns the tools (one EditTool with a sub-mode, AddShapeTool, GradientHandleTool, ReferenceTool,
## LineTool), connects to the canvas pointer/hover/right-click signals once, and routes events to
## the active tool. Emits `changed` when the active tool or edit mode changes so the shell can
## refresh the toolbar + canvas. The SRP coordinator between canvas input and tools.
##
## GRADIENT is the sole survivor of the old PAINT/GRADIENT/PATTERN click-to-paint family (see
## CLAUDE.md's Paint column standing decision) — narrowed to just GradientHandleTool's on-canvas
## axis-handle editing; converting a face's paint kind is a one-shot PaintApply call from the Paint
## column now, not a tool.
## DUP_SCALE resets ToolContext.dup_scale_free to false (Snap: rounds every vertex to the grid) on
## every activation; DupScalePanel's "Decimal Grid" checkbox flips it live via DuplicateScaleTool
## .set_free() for Free (genuinely off-grid placement, no rounding at all) — see
## TopologyOps._snap_positions.

## SVG_SELECT is the SVG asset kind's own tool; every other id here speaks points/edges/faces and
## is inert against an SVG document (see .claude/docs/SVG_ASSETS.md).
enum Id { EDIT, ADD, GRADIENT, REFERENCE, LINE, DUP_SCALE, SVG_SELECT, SVG_NODE, SVG_PEN }

signal changed

var _ctx: ToolContext
var _edit: EditTool
var _add: AddShapeTool
var _gradient_handle: GradientHandleTool
var _reference: ReferenceTool
var _line: LineTool
var _dup_scale: DuplicateScaleTool
var _svg_select: SvgSelectTool
var _svg_node: SvgNodeTool
var _svg_pen: SvgPenTool
var _active: Tool
var _active_id := Id.EDIT


func _init(ctx: ToolContext) -> void:
	_ctx = ctx
	_edit = EditTool.new(ctx)
	_add = AddShapeTool.new(ctx)
	_gradient_handle = GradientHandleTool.new(ctx)
	_reference = ReferenceTool.new(ctx)
	_line = LineTool.new(ctx)
	_dup_scale = DuplicateScaleTool.new(ctx)
	_svg_select = SvgSelectTool.new(ctx)
	_svg_node = SvgNodeTool.new(ctx)
	_svg_pen = SvgPenTool.new(ctx)
	_active = _edit
	_add.shape_added.connect(_on_shape_added)


func connect_canvas(canvas: CanvasView) -> void:
	canvas.pointer_pressed.connect(_on_pressed)
	canvas.pointer_double_clicked.connect(_on_double_pressed)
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
		Id.GRADIENT:
			_active = _gradient_handle
		Id.REFERENCE:
			_active = _reference
		Id.LINE:
			_active = _line
		Id.DUP_SCALE:
			_active = _dup_scale
			_ctx.dup_scale_free = false
		Id.SVG_SELECT:
			_active = _svg_select
		Id.SVG_NODE:
			_active = _svg_node
		Id.SVG_PEN:
			_active = _svg_pen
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


## The selection unit of the Edit tool's mode: the six classic modes are their own unit, Outline mode resolves to Shape
## (or Layer, `set_outline_layers`). Every selection rule in the shell reads this; the Mode bar reads `ui_edit_mode`.
func edit_mode() -> int:
	return _edit.unit()


## The Edit tool's mode as the Mode bar shows it (OUTLINE stays OUTLINE).
func ui_edit_mode() -> int:
	return _edit.mode


## Whether the Edit tool is in Outline mode (the Mode bar's button), whichever pick unit it resolves to.
func in_outline_mode() -> bool:
	return _active_id == Id.EDIT and _edit.mode == EditTool.Mode.OUTLINE


## Outline mode picks whole layers (true) or whole shapes (false) -- the Outline page's Shape | Layer switch.
func set_outline_layers(on: bool) -> void:
	_edit.outline_layers = on


## The EditTool instance, so the shell can call mode-specific actions (e.g. cycle_curve_kind()).
func edit_tool() -> EditTool:
	return _edit


## The GradientHandleTool instance, so the shell can listen for gradient_target_changed.
func gradient_handle_tool() -> GradientHandleTool:
	return _gradient_handle


## The ReferenceTool instance, so the shell can start a crop gesture from the panel's Crop button.
func reference_tool() -> ReferenceTool:
	return _reference


## The DuplicateScaleTool instance, so the shell can connect its `duplicated` signal.
func dup_scale_tool() -> DuplicateScaleTool:
	return _dup_scale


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


func _on_shape_added(_face_id: int, _layer_id: int) -> void:
	set_edit_mode(EditTool.Mode.VERTEX)


## Clicking empty canvas deselects, same as Esc's step 2 -- checked here (not per-tool) so it
## covers every tool AND the no-tool-active state, not just EditTool's own mode-scoped clear.
func _on_pressed(cell: Vector2i, additive: bool) -> void:
	if not additive and not _ctx.selection.is_empty() and _ctx.canvas != null:
		var hit := _ctx.canvas.pick_at_cursor()
		if hit["kind"] == Picker.NONE:
			_ctx.selection.clear()
	if _active != null:
		_active.on_pressed(cell, additive)


func _on_double_pressed(cell: Vector2i) -> void:
	if _active != null:
		_active.on_double_pressed(cell)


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
