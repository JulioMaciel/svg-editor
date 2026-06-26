class_name EditTool
extends Tool
## Polygon2D-style direct manipulation with four sub-modes (Vertex/Edge/Face/Shape). Grab-on-press:
## pressing a target drags it; a click that doesn't move just selects (Shift = add/toggle); pressing
## empty space starts a box-select. In Vertex mode, pressing an EDGE inserts a vertex there and
## immediately drags it (one undo); right-click dissolves a vertex. Edges/faces follow their
## vertices, so dragging deforms the shape.

enum Mode { VERTEX, EDGE, FACE, SHAPE }
enum { IDLE, MOVE, BOX }

var mode: int = Mode.VERTEX

var _state := IDLE
var _press_cell := Vector2i.ZERO
var _change_open := false
var _move_vertices: Array[int] = []
var _orig_pos: Dictionary[int, Vector2i] = {}


func set_mode(m: int) -> void:
	mode = m
	if ctx.canvas != null:
		ctx.canvas.clear_hover()


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_select_box()
		ctx.canvas.clear_hover()
	_state = IDLE


## Esc — end the current gesture in place (commit what's there; stop the box-select).
func cancel() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_select_box()
		ctx.canvas.clear_hover()
	if _state == MOVE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


func on_hover(cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	var hit := _pick()
	ctx.canvas.set_hover(hit["kind"], hit["id"])
	# Vertex mode over an edge: a press inserts a vertex at `cell` — preview that point.
	if mode == Mode.VERTEX and hit["kind"] == SelectionModel.Kind.EDGE:
		ctx.canvas.set_insert_preview(cell)
	else:
		ctx.canvas.clear_insert_preview()


func on_pressed(cell: Vector2i, additive: bool) -> void:
	_press_cell = cell
	_change_open = false
	if ctx.canvas != null:
		ctx.canvas.clear_insert_preview()  # the press commits it; drop the ghost during the gesture
	var hit := _pick()
	var kind: int = hit["kind"]
	var id: int = hit["id"]

	if kind == Picker.NONE:
		if not additive:
			ctx.selection.clear()
		_state = BOX
		ctx.canvas.set_select_box(cell, cell)
		return

	# Vertex mode: pressing an edge inserts a vertex and immediately drags it (one undo).
	if mode == Mode.VERTEX and kind == SelectionModel.Kind.EDGE:
		ctx.begin_change()
		_change_open = true
		var v := TopologyOps.insert_vertex_on_edge(ctx.doc, id, cell)
		ctx.selection.select_only(SelectionModel.Kind.VERTEX, v)
		_move_vertices = [v]
		_orig_pos = {v: ctx.doc.vertices.get_pos(v)}
		_state = MOVE
		ctx.doc.emit_changed()
		DebugLog.line("[edit] insert v%d on e%d" % [v, id])
		return

	_select_target(kind, id, additive)
	_begin_move_from_selection()


func on_dragged(cell: Vector2i) -> void:
	if _state == MOVE:
		var delta := cell - _press_cell
		if Input.is_key_pressed(KEY_SHIFT):
			delta = _constrain(delta)  # cardinal / 45° lock
		if delta == Vector2i.ZERO:
			return
		if not _change_open:
			ctx.begin_change()
			_change_open = true
		for vid in _move_vertices:
			ctx.doc.vertices.set_pos(vid, _orig_pos[vid] + delta)
		ctx.doc.emit_changed()
	elif _state == BOX:
		ctx.canvas.set_select_box(_press_cell, cell)


func on_released(_cell: Vector2i) -> void:
	if _state == MOVE:
		if _change_open:
			ctx.end_change()
	elif _state == BOX:
		_apply_box(_cell)
		ctx.canvas.clear_select_box()
	_state = IDLE
	_change_open = false


func on_secondary(_cell: Vector2i) -> void:
	if mode != Mode.VERTEX or ctx.canvas == null:
		return
	var hit := ctx.canvas.pick_at_cursor_mode(Mode.VERTEX)
	if hit["kind"] == SelectionModel.Kind.VERTEX:
		ctx.begin_change()
		TopologyOps.dissolve_vertex(ctx.doc, hit["id"])
		ctx.selection.clear()
		ctx.end_change()
		DebugLog.line("[edit] dissolve v%d" % hit["id"])


func _pick() -> Dictionary:
	if ctx.canvas == null:
		return {"kind": Picker.NONE, "id": -1}
	return ctx.canvas.pick_at_cursor_mode(mode)


func _select_target(kind: int, id: int, additive: bool) -> void:
	if mode == Mode.SHAPE:
		var comp := TopologyOps.connected_component(ctx.doc, kind, id)
		if not additive:
			ctx.selection.clear()
		for v in comp["vertices"]:
			ctx.selection.add(SelectionModel.Kind.VERTEX, int(v))
		for e in comp["edges"]:
			ctx.selection.add(SelectionModel.Kind.EDGE, int(e))
		for f in comp["faces"]:
			ctx.selection.add(SelectionModel.Kind.FACE, int(f))
		return
	if additive:
		ctx.selection.toggle(kind, id)
	elif not ctx.selection.has(kind, id):
		ctx.selection.select_only(kind, id)


func _begin_move_from_selection() -> void:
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
	_state = MOVE if not _move_vertices.is_empty() else IDLE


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


## Locks a move delta to the nearest of the 8 cardinal/diagonal directions (Shift while dragging).
func _constrain(d: Vector2i) -> Vector2i:
	var ax := absi(d.x)
	var ay := absi(d.y)
	if ax > ay * 2:
		return Vector2i(d.x, 0)
	if ay > ax * 2:
		return Vector2i(0, d.y)
	var m := mini(ax, ay)
	return Vector2i(signi(d.x) * m, signi(d.y) * m)
