class_name ShellToolRouter
extends RefCounted
## Routes a toolbar button (and the Add-shape / Dup+Scale tool signals) to the tool or Edit mode it activates: the button tables, the
## one-shape-selected check that Vertex / Edge / Curve mode entry needs, and the Dup+Scale hand-back. A friend of EditorShell.

const BTN_TO_TOOL: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_TRIANGLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_DIAMOND: ToolController.Id.ADD,
	ToolBar.Btn.ADD_HEXAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_OCTAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CIRCLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CAPSULE: ToolController.Id.ADD,
	ToolBar.Btn.REFERENCE: ToolController.Id.REFERENCE,
	ToolBar.Btn.LINE: ToolController.Id.LINE,
	ToolBar.Btn.DUP_SCALE: ToolController.Id.DUP_SCALE,
	ToolBar.Btn.SVG_SELECT: ToolController.Id.SVG_SELECT,
	ToolBar.Btn.SVG_NODE: ToolController.Id.SVG_NODE,
	ToolBar.Btn.SVG_PEN: ToolController.Id.SVG_PEN,
}

const BTN_TO_MODE: Dictionary[int, int] = {
	ToolBar.Btn.VERTEX: EditTool.Mode.VERTEX,
	ToolBar.Btn.EDGE: EditTool.Mode.EDGE,
	ToolBar.Btn.FACE: EditTool.Mode.FACE,
	ToolBar.Btn.SHAPE: EditTool.Mode.SHAPE,
	ToolBar.Btn.CURVE: EditTool.Mode.CURVE,
	ToolBar.Btn.LAYER: EditTool.Mode.LAYER,
	ToolBar.Btn.OUTLINE: EditTool.Mode.OUTLINE,
}

## Which ShapeTypes.Type each Add-shape toolbar button drops -- all 7 buttons share Id.ADD
## (_BTN_TO_TOOL above), so _on_toolbar/_current_btn disambiguate via this table.
const BTN_TO_SHAPE: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ShapeTypes.Type.SQUARE,
	ToolBar.Btn.ADD_TRIANGLE: ShapeTypes.Type.TRIANGLE,
	ToolBar.Btn.ADD_DIAMOND: ShapeTypes.Type.DIAMOND,
	ToolBar.Btn.ADD_HEXAGON: ShapeTypes.Type.HEXAGON,
	ToolBar.Btn.ADD_OCTAGON: ShapeTypes.Type.OCTAGON,
	ToolBar.Btn.ADD_CIRCLE: ShapeTypes.Type.CIRCLE,
	ToolBar.Btn.ADD_CAPSULE: ShapeTypes.Type.CAPSULE,
}

var dup_scale_return_btn := -1  # toolbar button active right before Dup+Scale was picked, restored on commit

var _shell: EditorShell


func _init(owner: EditorShell) -> void:
	_shell = owner


## Right-click on Add Square: pops the Diamond / Hexagon / Octagon picker; a pick arrives on `_on_shape_picked`.
func open_shape_picker(global_rect: Rect2) -> void:
	_shell._shape_picker_popup.open_near(global_rect)


## A shape-picker pick reuses `_on_toolbar`'s Btn.ADD_* handling via `_BTN_TO_SHAPE`'s reverse lookup
## (`_add_btn_for_shape`).
func on_shape_picked(shape_type: int) -> void:
	on_toolbar(BTN_TO_SHAPE.find_key(shape_type))


## Right-click on Add Capsule: activates it with the vertical orientation (`_on_toolbar` resets it to horizontal, so this
## sets it back afterwards).
func on_add_capsule_vertical() -> void:
	on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	_shell._tools.add_tool().set_capsule_vertical(true)


## AddShapeTool changed shape (one of the 5 dedicated buttons was picked) — persist it, so the next
## boot resumes with the same shape ready to drop.
func on_add_shape_type_changed(t: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, t)


## AddShapeTool dropped a shape: selects its Layers row so the edit focus lands on the new shape before the hand-off to
## Vertex mode (`ToolController._on_shape_added`, connected first; `LayersService.pick_row_whole`).
func on_shape_created(face_id: int, layer_id: int) -> void:
	_shell._layers_svc.pick_row_whole(layer_id, {"seed_id": face_id}, false)


## DuplicateScaleTool committed: selects the new geometry and returns to the tool / mode active before Dup+Scale was
## picked.
func on_dup_scale_duplicated(ids: Dictionary) -> void:
	_shell._ctx.select_result(ids)
	var return_btn := dup_scale_return_btn
	if return_btn == -1 or is_dup_scale_btn(return_btn):
		return_btn = ToolBar.Btn.VERTEX
	on_toolbar(return_btn)


func is_dup_scale_btn(btn: int) -> bool:
	return btn == ToolBar.Btn.DUP_SCALE


func on_toolbar(btn: int) -> void:
	if is_dup_scale_btn(btn):
		if _shell._selection.is_empty():
			DebugLog.line("[dup-scale] refused: nothing selected")
			return  # nothing selected to duplicate -- ignore the click rather than activate an inert tool
		var cur := current_btn()
		if not is_dup_scale_btn(cur):
			dup_scale_return_btn = cur  # remember what was active so commit can hand back to it
	if BTN_TO_SHAPE.has(btn):
		_shell._tools.add_tool().set_shape_type(BTN_TO_SHAPE[btn])
		_shell._tools.add_tool().set_capsule_vertical(false)  # a plain left click always places the default (horizontal) orientation
	match btn:
		ToolBar.Btn.PAINT:
			_shell._paint.apply_flat()
			return
		ToolBar.Btn.GRADIENT:
			_shell._paint.apply_gradient()
			return
		ToolBar.Btn.PATTERN:
			_shell._paint.apply_texture()
			return
	if BTN_TO_TOOL.has(btn):
		_shell._tools.set_active(BTN_TO_TOOL[btn])
	elif BTN_TO_MODE.has(btn):
		var mode: int = BTN_TO_MODE[btn]
		if _shell._tools.active_id() == ToolController.Id.EDIT and _shell._tools.ui_edit_mode() == mode:
			_shell._tools.deactivate_all()  # re-clicking the active mode turns editing off, not a no-op
		else:
			# Vertex / Edge / Curve edit fine-grained elements: a leftover whole-shape selection would draw its golden outline
			# over the handles. Face / Shape / Layer keep the selection (shape granularity).
			if mode == EditTool.Mode.VERTEX or mode == EditTool.Mode.EDGE or mode == EditTool.Mode.CURVE:
				# One whole shape selected goes through `LayersSelection.select_shape` (the `_on_shape_created` path), so its row stays
				# highlighted and the edit focus scopes to that shape. Ambiguous selections just clear.
				var shape := single_selected_shape()
				if shape[0] != -1:
					_shell._layers_svc.pick_row_whole(shape[0], {"seed_id": shape[1]}, mode != EditTool.Mode.VERTEX)
				else:
					_shell._selection.clear()
			_shell._tools.set_edit_mode(mode)


## [layer_id, seed_id] of the one connected shape the selected faces form, or [-1, -1] (no face, or several shapes). The
## seed is the face the selection grew from (`SelectionModel.face_anchor`), else the first: the edit focus is that shape
## ALONE.
func single_selected_shape() -> Array[int]:
	var faces := _shell._selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		return [-1, -1]
	var anchor := _shell._selection.face_anchor()
	var seed_id: int = anchor if anchor != -1 else faces[0]
	var comp := TopologyQueries.connected_component(_shell._doc, SelectionModel.Kind.FACE, seed_id)
	var comp_faces: Dictionary[int, bool] = {}
	for f in (comp["faces"] as Array[int]):
		comp_faces[int(f)] = true
	for f in faces:
		if not comp_faces.has(int(f)):
			return [-1, -1]
	var face := _shell._doc.faces.get_face(seed_id)
	return [face.layer, seed_id]


## Which Add-shape toolbar button matches AddShapeTool's current shape_type -- since all 5 Add
## buttons share Id.ADD, _current_btn() can't disambiguate via a blind find_key.
func add_btn_for_shape() -> int:
	return BTN_TO_SHAPE.find_key(_shell._tools.add_tool().shape_type)


## Inverse of `_on_toolbar`'s tables: the toolbar button for the active tool (or the Edit tool's mode). Id.GRADIENT is
## guarded explicitly: Flat / Gradient / Texture are momentary actions with no pressed state.
func current_btn() -> int:
	var id := _shell._tools.active_id()
	if id == -1:
		return -1
	if id == ToolController.Id.EDIT:
		var mode_btn: int = BTN_TO_MODE.find_key(_shell._tools.ui_edit_mode())
		return mode_btn
	if id == ToolController.Id.ADD:
		return add_btn_for_shape()
	if id == ToolController.Id.GRADIENT:
		return -1
	var tool_btn: int = BTN_TO_TOOL.find_key(id)
	return tool_btn
