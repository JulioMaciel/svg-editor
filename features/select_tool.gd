class_name SelectTool
extends Tool
## Selection + move tool. Click picks the topmost entity (shift-click toggles multi-select);
## clicking empty space starts a grid-snapped box-select. Dragging a selection moves all its
## vertices (edges/faces follow, since they reference vertex ids). The undo snapshot is pushed
## lazily on the first real movement, so a plain click never pollutes history.

enum { IDLE, MOVE, BOX }

var _mode := IDLE
var _press_cell := Vector2i.ZERO
var _moved := false
var _move_vertices: Array[int] = []
var _orig_pos: Dictionary[int, Vector2i] = {}


func on_pressed(cell: Vector2i, additive: bool) -> void:
	_press_cell = cell
	var hit := ctx.canvas.pick_at_cursor()
	var kind: int = hit["kind"]
	if kind == Picker.NONE:
		if not additive:
			ctx.selection.clear()
		_mode = BOX
		ctx.canvas.set_select_box(cell, cell)
		return
	var id: int = hit["id"]
	if additive:
		ctx.selection.toggle(kind, id)
	elif not ctx.selection.has(kind, id):
		ctx.selection.select_only(kind, id)
	_begin_move()


func on_dragged(cell: Vector2i) -> void:
	if _mode == MOVE:
		var delta := cell - _press_cell
		if delta == Vector2i.ZERO:
			return
		if not _moved:
			ctx.begin_change()
			_moved = true
		for id in _move_vertices:
			ctx.doc.vertices.set_pos(id, _orig_pos[id] + delta)
		ctx.doc.emit_changed()
	elif _mode == BOX:
		ctx.canvas.set_select_box(_press_cell, cell)


func on_released(cell: Vector2i) -> void:
	if _mode == MOVE:
		if _moved:
			ctx.end_change()
	elif _mode == BOX:
		_apply_box(cell)
		ctx.canvas.clear_select_box()
	_mode = IDLE
	_moved = false


func deactivate() -> void:
	ctx.canvas.clear_select_box()
	_mode = IDLE


func _begin_move() -> void:
	_move_vertices.clear()
	_orig_pos.clear()
	var vset: Dictionary[int, bool] = {}
	for vid in ctx.selection.of_kind(SelectionModel.Kind.VERTEX):
		vset[vid] = true
	for eid in ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var e := ctx.doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	for fid in ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := ctx.doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	for vid in vset:
		var id := int(vid)
		_move_vertices.append(id)
		_orig_pos[id] = ctx.doc.vertices.get_pos(id)
	_mode = MOVE if not _move_vertices.is_empty() else IDLE


func _apply_box(end_cell: Vector2i) -> void:
	for vid in ctx.doc.vertices.ids():
		if _in_rect(ctx.doc.vertices.get_pos(vid), _press_cell, end_cell):
			ctx.selection.add(SelectionModel.Kind.VERTEX, vid)
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			var e := ctx.doc.edges.get_edge(eid)
			if _in_rect(ctx.doc.vertices.get_pos(e.a), _press_cell, end_cell) and _in_rect(ctx.doc.vertices.get_pos(e.b), _press_cell, end_cell):
				ctx.selection.add(SelectionModel.Kind.EDGE, eid)
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if _loop_in_rect(ctx.doc.faces.get_face(fid).loop, _press_cell, end_cell):
				ctx.selection.add(SelectionModel.Kind.FACE, fid)


func _loop_in_rect(loop: PackedInt32Array, a: Vector2i, b: Vector2i) -> bool:
	for v in loop:
		if not _in_rect(ctx.doc.vertices.get_pos(int(v)), a, b):
			return false
	return not loop.is_empty()


func _in_rect(p: Vector2i, a: Vector2i, b: Vector2i) -> bool:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	return p.x >= lo.x and p.x <= hi.x and p.y >= lo.y and p.y <= hi.y
