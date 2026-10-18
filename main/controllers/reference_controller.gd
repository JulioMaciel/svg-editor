class_name ReferenceController
extends Node
## The tracing reference image's panel and edits (.claude/docs/REFERENCE_IMAGE.md): paste from the clipboard, opacity, scale, Move /
## Crop toggles into the Reference tool, move to origin, clear. Each discrete edit is one undo step; the opacity slider's
## drag collapses to one on release. Reads the document through `ToolContext`.

signal dirtied
signal toolbar_requested(btn: int)  ## the panel's Move / Crop toggles and its activate request -> the shell's `ShellToolRouter.on_toolbar`

const DEFAULT_FIT_CELLS := 32  # fit size for a pasted image on a freeform doc (no content bbox to center against)
const SCALE_STEP := 1.1  # per-click grow/shrink factor for the scale buttons

var panel: ReferencePanel  ## the shell wraps it in a DockSection
var tools: ToolController  ## set by the shell's `_setup_tools`

var _ctx: ToolContext
var _opacity_orig := -1.0  # <0: no opacity gesture in flight


func attach_ui(ctx: ToolContext) -> void:
	_ctx = ctx
	panel = ReferencePanel.new()
	panel.opacity_changed.connect(_on_opacity)
	panel.opacity_committed.connect(_on_opacity_committed)
	panel.scale_requested.connect(_on_scale)
	panel.move_toggled.connect(_on_move_toggled)
	panel.crop_toggled.connect(_on_crop_toggled)
	panel.move_to_origin_requested.connect(_on_move_to_origin)
	panel.clear_requested.connect(_on_clear)
	panel.activate_requested.connect(func() -> void: toolbar_requested.emit(ToolBar.Btn.REFERENCE))


func refresh() -> void:
	var ref := _ctx.doc.reference
	panel.set_state(ref.opacity, not ref.is_empty())


## Move / Crop mirror the tool's state; every path that can change the tool or end a crop ends here, so callers never
## guess what to force. Move stays lit after an Esc / Enter that ends a crop without leaving the tool (drag = move again).
func sync_toggles() -> void:
	var ref_tool := tools.reference_tool()
	var ref_active := tools.active_id() == ToolController.Id.REFERENCE
	panel.set_move_active(ref_active and not ref_tool.is_cropping())
	panel.set_crop_active(ref_tool.is_cropping())


## Undo / redo / document switch: a half-finished opacity drag must not rewind onto the restored document.
func cancel_live() -> void:
	_opacity_orig = -1.0


## Ctrl+V with an image on the OS clipboard: replaces the reference, one undo step. No-op without an image.
func paste_image() -> void:
	if not DisplayServer.clipboard_has_image():
		return
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		return
	_ctx.begin_change()
	var fit_cells := _ctx.doc.tile_period if _ctx.doc.tile_period > 0 else DEFAULT_FIT_CELLS
	_ctx.doc.reference.set_from_image(img, fit_cells)
	_ctx.end_change()
	DebugLog.line("[reference] pasted %dx%d image" % [img.get_width(), img.get_height()])


## Live drag tick: repaint only. The opacity IS persisted, so the gesture takes one undo entry on release
## (`_on_opacity_committed`); `_opacity_orig` latches the pre-drag value on the first tick.
func _on_opacity(v: float) -> void:
	if _opacity_orig < 0.0:
		_opacity_orig = _ctx.doc.reference.opacity
	_ctx.doc.reference.opacity = v
	_ctx.doc.emit_changed()


## Rewind-then-push (the same idiom as `LayerRowsController.on_opacity_committed`): a whole drag is one undo step.
func _on_opacity_committed(v: float) -> void:
	var ref := _ctx.doc.reference
	var orig := _opacity_orig if _opacity_orig >= 0.0 else ref.opacity
	_opacity_orig = -1.0
	if ref.is_empty():
		return
	ref.opacity = orig
	if is_equal_approx(v, orig):
		_ctx.doc.emit_changed()
		return  # a no-op costs no undo step
	_ctx.record_change()
	ref.opacity = v
	_ctx.doc.emit_changed()
	dirtied.emit()


## Grows / shrinks the rect by SCALE_STEP around its center (`big`: the 10th power), floored at ReferenceTool.MIN_SIZE.
## With `scale_drawing`, the document's geometry scales by the same factor around the same center, in the same undo step.
func _on_scale(up: bool, big: bool, scale_drawing: bool) -> void:
	var doc := _ctx.doc
	if doc.reference.is_empty():
		return
	var rect := doc.reference.rect
	var step := pow(SCALE_STEP, 10.0) if big else SCALE_STEP
	var factor := step if up else 1.0 / step
	var new_size := rect.size * factor
	if not up:
		new_size = Vector2(maxf(new_size.x, ReferenceTool.MIN_SIZE), maxf(new_size.y, ReferenceTool.MIN_SIZE))
	var center := rect.position + rect.size * 0.5
	_ctx.begin_change()
	doc.reference.rect = Rect2(center - new_size * 0.5, new_size)
	if scale_drawing:
		ScaleOps.scale_document_around(doc, center, factor)
	_ctx.end_change()


## On: enters the Reference tool (a canvas drag then moves / resizes the image). Off: leaves the tool, like Esc's last step.
func _on_move_toggled(on: bool) -> void:
	if not on:
		tools.deactivate_all()
		sync_toggles()
		return
	if _ctx.doc.reference.is_empty():
		panel.set_move_active(false)  # nothing to move -- revert the toggle
		return
	toolbar_requested.emit(ToolBar.Btn.REFERENCE)
	sync_toggles()


## On: enters the Reference tool and starts its crop selection. Off: applies the pending selection, like Enter
## (`ReferenceTool.confirm` owns its undo step and is a no-op when nothing was being cropped).
func _on_crop_toggled(on: bool) -> void:
	if not on:
		tools.reference_tool().confirm()
		sync_toggles()
		return
	if _ctx.doc.reference.is_empty():
		panel.set_crop_active(false)  # nothing to crop -- revert the toggle
		return
	toolbar_requested.emit(ToolBar.Btn.REFERENCE)
	tools.reference_tool().start_crop()
	sync_toggles()


## Snaps the rect's top-left back to (0, 0), keeping its size -- a crop never re-centers the placement.
func _on_move_to_origin() -> void:
	var ref := _ctx.doc.reference
	if ref.is_empty() or ref.rect.position == Vector2.ZERO:
		return
	_ctx.begin_change()
	ref.rect = Rect2(Vector2.ZERO, ref.rect.size)
	_ctx.end_change()


func _on_clear() -> void:
	if _ctx.doc.reference.is_empty():
		return
	_ctx.begin_change()
	_ctx.doc.reference = ReferenceImage.new()
	_ctx.end_change()
